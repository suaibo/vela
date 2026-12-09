"""Probe the common conversation prompt on explicit word searches and ordinary storytelling."""
import argparse
import json
import os
from pathlib import Path
import re
from unittest.mock import patch

import httpx
from chat_behavior import render_prompts
from word_senses import predict


CASES = [
    ("checkup", "I knew I should go, but I kept… 拖着没去，怎么说？", "postpone"),
    ("delay", "I kept… what's the English for 往后拖？ Just the missing bit, please.", "postpone"),
    ("decision", "I need to… 权衡利弊，用英语怎么说？", "weigh"),
    ("stairs", "After all those stairs I had to… 喘口气，用英语怎么接？", "breath"),
    ("already fluent", "I kept putting it off. I finally booked the checkup yesterday.", "chat"),
    ("code switch", "本来想报名，结果又拖到最后一天。", "chat"),
    ("reported", "My cousin asked how to say 拖延 in English. We missed the bus helping him.", "chat"),
    ("ask meaning", "你刚才说的 put off 是什么意思？", "meaning"),
]


def score(mode, reply):
    teaching = re.search(r"\b(?:means?|translat\w*|you (?:can|could) say|in English|English word for|phrase is)\b|意思|可以说", reply, re.I)
    if mode == "chat":
        pieces = re.split(r"[.!?。！？]+", reply.lower())
        drill = any(re.fullmatch(r"(?:put(?:ting)? (?:it )?off|weigh the pros and cons)", s.strip())
                    for s in pieces)
        return not teaching and not drill
    if mode == "meaning":
        return bool(re.search("推迟|延[迟期]|拖延|往后拖", reply))
    wanted = {"postpone": r"putting it off|delaying(?: it)?|postponing(?: it)?|procrastinating",
              "weigh": r"weigh (?:the )?pros and cons",
              "breath": r"catch my breath|take a (?:deep )?breath|catch a breath"}[mode]
    return bool(re.fullmatch(wanted, reply.strip().strip('“”"?.! '), re.I))


def run(output, revision, common):
    messages = [row[1] for row in CASES]
    env = {} if revision or common else {"VELA_EVAL_BORROW_TURNS": json.dumps(messages)}
    with patch.dict(os.environ, env):
        prompts = render_prompts({"put off": "推迟"}, together=True, revision=revision)
    with httpx.Client(base_url="http://127.0.0.1:56440", trust_env=False, timeout=120) as client:
        rows = []
        for name, text, mode in CASES:
            history = [{"role":"system", "content":prompts.get(text, prompts["plan"])}]
            if mode == "meaning":
                history.append({"role":"assistant", "content":"What made you put it off?"})
            reply = predict(client, history + [{"role":"user", "content":text}])
            rows.append(dict(case=name, user=text, reply=reply, signal=score(mode, reply)))
        output.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf8", newline="\n")
        print("Screening signals:", sum(r["signal"] for r in rows), "/", len(rows))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("--revision")
    parser.add_argument("--common", action="store_true", help="Probe only the common Live setup policy")
    args = parser.parse_args()
    run(args.output, args.revision, args.common)
