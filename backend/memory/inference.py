"""Local inference for memory extraction and multilingual E5 search."""
import json
from functools import lru_cache
from http.client import HTTPException
import os
from pathlib import Path
from urllib.error import URLError
from urllib.request import ProxyHandler, build_opener, Request

import numpy as np
import onnxruntime as ort
from tokenizers import Tokenizer

from .limits import IncompleteModelOutput, OutputTokenLimit


class ModelProtocolError(RuntimeError):
    """The local model service did not deliver a valid completion envelope."""

LOCAL = build_opener(ProxyHandler({}))
MODEL_URL = os.environ.get("VELA_MODEL_URL", "http://127.0.0.1:56440").rstrip("/")


@lru_cache(maxsize=1)
def encoder():
    return TextEncoder(Path(os.environ["VELA_MODELS"]))


def model_ready():
    with LOCAL.open(MODEL_URL + "/health", timeout=2) as response:
        return json.load(response).get("status") == "ok"


class TextEncoder:
    def __init__(self, directory):
        self.tokenizer = Tokenizer.from_file(str(directory / "e5-tokenizer.json"))
        self.tokenizer.enable_truncation(max_length=512)
        opts = ort.SessionOptions()
        opts.intra_op_num_threads = 2
        self.model = ort.InferenceSession(str(directory / "e5.onnx"), opts,
                                          providers=["CPUExecutionProvider"])

    def encode(self, text):
        tokens = self.tokenizer.encode(text)
        values = {"input_ids": tokens.ids, "attention_mask": tokens.attention_mask,
                  "token_type_ids": tokens.type_ids}
        inputs = {i.name: np.asarray([values[i.name]], dtype=np.int64) for i in self.model.get_inputs()}
        hidden = self.model.run(None, inputs)[0][0]
        pooled = hidden[np.array(tokens.attention_mask, dtype=bool)].mean(axis=0)
        return (pooled / np.linalg.norm(pooled)).tolist()

def complete_text(messages, *, timeout, max_tokens, schema=None, cache_prompt=True):
    payload = {"messages": messages, "temperature": 0, "seed": 17, "max_tokens": max_tokens}
    if not cache_prompt:
        payload["cache_prompt"] = False
    if schema is not None:
        payload["response_format"] = {"type": "json_schema", "json_schema": {
            "name":"response", "strict":True, "schema":schema}}
    req = Request(MODEL_URL + "/v1/chat/completions",
                  data=json.dumps(payload).encode(), headers={"Content-Type": "application/json"})
    try:
        with LOCAL.open(req, timeout=timeout) as response:
            result = json.load(response)
    except (HTTPException, ConnectionError):
        raise URLError("Local model connection interrupted") from None
    except ValueError:
        raise ModelProtocolError("Invalid model response") from None
    choices = result.get("choices") if isinstance(result, dict) else None
    if not isinstance(choices, list) or not choices or not isinstance(choices[0], dict):
        raise ModelProtocolError("Missing model choice")
    choice = choices[0]
    reason = choice.get("finish_reason")
    if reason == "length":
        raise OutputTokenLimit("Structured output exceeded its generation budget")
    if reason == "content_filter":
        raise IncompleteModelOutput("Completion was filtered")
    message = choice.get("message")
    if reason != "stop" or not isinstance(message, dict):
        raise ModelProtocolError("Unexpected completion envelope")
    if message.get("refusal"):
        raise IncompleteModelOutput("Model declined to provide a result")
    content = message.get("content")
    if not isinstance(content, str):
        raise ModelProtocolError("Missing model content")
    return content


def ask(instructions, content, schema):
    content = complete_text([{"role":"system","content":instructions}, {"role":"user","content":content}],
                            schema=schema, timeout=180, max_tokens=384)
    try:
        return json.loads(content)
    except ValueError:
        raise IncompleteModelOutput("Invalid structured output") from None
