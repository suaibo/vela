"""Paired retrieval/answer experiment on a frozen extractor output or oracle rows."""

import argparse
import asyncio
from collections import Counter
from datetime import datetime, timezone
import json
import os
from pathlib import Path
from time import perf_counter
from uuid import uuid4

os.environ["GRAPHITI_TELEMETRY_ENABLED"] = "false"
os.environ["EMBEDDING_DIM"] = "384"

import numpy as np
import onnxruntime as ort
import psycopg
from tokenizers import Tokenizer
from graphiti_core import Graphiti
from graphiti_core.driver.falkordb_driver import FalkorDriver
from graphiti_core.edges import EntityEdge
from graphiti_core.embedder.client import EmbedderClient
from graphiti_core.llm_client.config import LLMConfig
from graphiti_core.llm_client.openai_generic_client import OpenAIGenericClient
from graphiti_core.nodes import EntityNode
from graphiti_core.search.search_config_recipes import EDGE_HYBRID_SEARCH_RRF
from graphiti_core.search.search_filters import ComparisonOperator as Op, DateFilter, SearchFilters

from extract import ask, load, save


class Encoder(EmbedderClient):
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

    async def create(self, input_data):
        text = input_data if isinstance(input_data, str) else input_data[0]
        return self.encode("passage: " + text)

    async def create_batch(self, input_data_list):
        return [self.encode("passage: " + text) for text in input_data_list]


def stamp(day):
    return datetime.fromisoformat(day).replace(tzinfo=timezone.utc)


def signature(row):
    return tuple(v.strip().casefold() if isinstance(v, str) else v for v in row)


def extraction_metrics(rows, gold):
    pred, expected = Counter(map(signature, rows)), Counter(map(signature, gold))
    return {"matched": (pred & expected).total(), "predicted": pred.total(), "gold": expected.total(),
            "extra": list((pred - expected).elements()), "missing": list((expected - pred).elements())}


def make_records(rows):
    dates = {s: stamp(d) for s, d, _ in load("sessions.json")}
    records, latest = [], {}
    for row in rows:
        session, subject, field, value = row
        key = (subject.casefold(), field, value if field == "used_expression" else None)
        if key in latest:
            latest.pop(key)["end"] = dates[session]
        if value is None:
            continue
        fact = f"{subject} | {field.replace('_', ' ')} | {value}"
        record = {"row": row, "text": fact, "start": dates[session], "end": None}
        records.append(record)
        latest[key] = record
    return records


async def index(pg, driver, group, encoder, records):
    pg.execute("CREATE TEMP TABLE memory (id int PRIMARY KEY, start_at timestamptz, "
               "end_at timestamptz, embedding vector(384))")
    nodes, graph_ids = {}, {}
    for idx, rec in enumerate(records):
        session, subject, field, value = rec["row"]
        vector = encoder.encode("passage: " + rec["text"])
        pg.execute("INSERT INTO memory VALUES (%s,%s,%s,%s::vector)",
                   (idx, rec["start"], rec["end"], json.dumps(vector)))
        for name in (subject, value):
            if name.casefold() not in nodes:
                node = EntityNode(name=name, group_id=group, name_embedding=encoder.encode("passage: " + name))
                await node.save(driver)
                nodes[name.casefold()] = node.uuid
        edge = EntityEdge(group_id=group, name=field, fact=rec["text"], fact_embedding=vector,
                          source_node_uuid=nodes[subject.casefold()], target_node_uuid=nodes[value.casefold()],
                          created_at=rec["start"], valid_at=rec["start"], invalid_at=rec["end"],
                          attributes={"source_session": session})
        await edge.save(driver)
        graph_ids[edge.uuid] = idx
    return graph_ids


def read_answer(question, texts):
    result = ask("Answer using only the supplied facts. Return the exact value as written, "
                 "or unknown if the subject or relation is unsupported. Follow a chain only "
                 "when every link is present. Do not guess.",
                 json.dumps({"question": question, "facts": texts}, ensure_ascii=False),
                 {"type": "object", "properties": {"answer": {"type": "string"}},
                  "required": ["answer"], "additionalProperties": False})
    return result["answer"]


async def compare(source, directory):
    rows, gold = load(source + ".json"), load("labels.json")
    records = make_records(rows)
    encoder = Encoder(directory)
    group = "vela_" + uuid4().hex
    driver = FalkorDriver(host="127.0.0.1", port=56439, database=group)
    local = LLMConfig(api_key="local", base_url="http://127.0.0.1:56440/v1", model="local")
    # All generation uses the local endpoint. RRF does not use a cross-encoder.
    os.environ["OPENAI_API_KEY"] = "local"
    os.environ["OPENAI_BASE_URL"] = local.base_url
    graph = Graphiti(graph_driver=driver, embedder=encoder, llm_client=OpenAIGenericClient(local))
    outcomes = []
    try:
        await graph.build_indices_and_constraints()
        with psycopg.connect("postgresql://postgres@127.0.0.1:56438/postgres") as pg:
            with pg.transaction():
                pg.execute("SELECT pg_advisory_xact_lock(492008)")
                pg.execute("CREATE EXTENSION IF NOT EXISTS vector")
            ids = await index(pg, driver, group, encoder, records)
            config = EDGE_HYBRID_SEARCH_RRF.model_copy(deep=True)
            config.limit = 3
            for qid, day, question, expected, evidence in load("questions.json"):
                at = stamp(day).replace(hour=23)
                vector = encoder.encode("query: " + question)
                filters = SearchFilters(valid_at=[[DateFilter(date=at, comparison_operator=Op.less_than_equal)]],
                                        invalid_at=[[DateFilter(comparison_operator=Op.is_null)],
                                                    [DateFilter(date=at, comparison_operator=Op.greater_than)]])
                start = perf_counter()
                found = pg.execute("SELECT id FROM memory WHERE start_at <= %s AND "
                                   "(end_at IS NULL OR end_at > %s) ORDER BY embedding <=> %s::vector, id LIMIT 3",
                                   (at, at, json.dumps(vector))).fetchall()
                pg_ms = (perf_counter() - start) * 1000
                start = perf_counter()
                answer = await graph.search_(question, config=config, group_ids=[group], driver=driver,
                                             query_vector=vector, search_filter=filters)
                graph_ms = (perf_counter() - start) * 1000
                for engine, indices, elapsed in [("pgvector", [r[0] for r in found], pg_ms),
                                                 ("graphiti", [ids[e.uuid] for e in answer.edges], graph_ms)]:
                    ranked = [records[i] for i in indices]
                    prediction = read_answer(question, [r["text"] for r in ranked])
                    required = {signature(gold[i]) for i in evidence}
                    seen = {signature(r["row"]) for r in ranked}
                    outcomes.append({"question": qid, "engine": engine, "evidence": [r["row"] for r in ranked],
                                     "retrieval_ms": round(elapsed, 2), "answer": prediction,
                                     "correct": prediction.strip().casefold() == expected.casefold(),
                                     "all_evidence_at_3": required <= seen if required else None})
                print(qid, "finished", flush=True)
    finally:
        await graph.close()
    save("results-" + source + ".json", {"extraction": extraction_metrics(rows, gold), "queries": outcomes})


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", choices=["predicted", "labels"], default="predicted")
    parser.add_argument("--models", type=Path, default=Path(".bench-env"))
    args = parser.parse_args()
    asyncio.run(compare(args.source, args.models))
