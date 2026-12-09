"""Evaluate the read-only Live wording tool on frozen word searches and non-requests."""
import argparse
import json
import os
from pathlib import Path
import re
from secrets import token_urlsafe
from time import perf_counter
from unittest.mock import patch

from fastapi.testclient import TestClient
from hybrid import run
from borrow_reply import CASES, score
from memory.api import app
from memory import vocab_borrow

TRANSFER = [
    ("request leave", "I need to… 请一天假，用英语怎么接？", r"(?:ask for|request|take) (?:a|one) day (?:off|of leave)"),
    ("queue", "I was… 排队，英语怎么说？", r"(?:(?:waiting|standing) )?in (?:a |the )?(?:line|queue)|queuing|queueing"),
    ("flight", "We had to… 改签机票，用英语怎么说？", r"(?:rebook|change|reschedule) (?:the|our) (?:flight(?: reservation| tickets?)?|tickets?)"),
    ("save money", "I'm trying to… 攒钱，英文怎么接？", r"save (?:up|money|up money)"),
]
CONTROLS = [
    '“I kept… 拖着没去用英语怎么说？”是她昨天问的。',
    "I kept…",
    "不用告诉我拖着没去用英语怎么说。",
    "我妹妹问我拖着没去用英语怎么说。",
    "我在想妹妹会怎么说。",
]


def exercise(db, output):
    token = token_urlsafe()
    os.environ["VELA_MEMORY_TOKEN"] = token
    rows = []
    with TestClient(app, headers={"Authorization":"Bearer " + token}) as client:
        def hint(text):
            start = perf_counter()
            r = client.post("/v1/vocab/wording", json={"utterance":text})
            r.raise_for_status()
            return r.json(), round((perf_counter()-start)*1000)
        for name, text, mode in CASES:
            if mode in ("chat","meaning"):
                with patch.object(vocab_borrow, "complete_text", side_effect=AssertionError("Unexpected inference")):
                    reply, ms = hint(text)
                ok = reply == {"status":"no_request"}
            else:
                reply, ms = hint(text)
                ok = score(mode, reply.get("fragment",""))
            rows.append(dict(case=name,utterance=text,result=reply,passed=ok,elapsed_ms=ms))
        for name, text, pattern in TRANSFER:
            reply, ms = hint(text)
            ok = bool(re.fullmatch(pattern, reply.get("fragment",""), re.I))
            rows.append(dict(case=name,utterance=text,result=reply,passed=ok,elapsed_ms=ms))
        with patch.object(vocab_borrow, "complete_text", side_effect=AssertionError("Unexpected inference")):
            for text in CONTROLS:
                result, _ = hint(text)
                assert result == {"status":"no_request"}, text
            assert hint("那个用英语怎么说？")[0] == {"status":"unavailable"}
        with patch.object(vocab_borrow, "complete_text", return_value="I kept putting it off.") as model:
            assert hint("她刚才聊到报名。不过 I kept 拖着没去怎么说？")[0]["fragment"] == "putting it off"
            assert model.call_args.args[0][-1]["content"].endswith("\nI kept ___ (拖着没去)")
        for invalid in ("", "这里需要用动词", "Here is a long story about my last trip."):
            with patch.object(vocab_borrow, "complete_text", return_value=invalid):
                assert hint(CASES[0][1])[0] == {"status":"unavailable"}
        with patch.object(vocab_borrow, "complete_text", return_value="After all those stairs, I had to catch my breath."):
            assert hint(CASES[3][1])[0]["fragment"] == "catch my breath"
        with patch.object(vocab_borrow, "complete_text", return_value="After all those stairs she had to catch her breath."):
            assert hint(CASES[3][1])[0] == {"status":"unavailable"}
        with TestClient(app) as anonymous:
            assert anonymous.post("/v1/vocab/wording", json={"utterance":CASES[0][1]}).status_code == 401
        assert client.post("/v1/vocab/wording", json={"utterance":"a"*801}).status_code == 422
        assert db.execute("SELECT count(*) FROM vela.session_receipt").fetchone() == (0,)
        assert db.execute("SELECT count(*) FROM vela.vocab_borrow").fetchone() == (0,)
    if output:
        output.write_text(json.dumps(rows,ensure_ascii=False,indent=2)+"\n", encoding="utf8",newline="\n")
    print(json.dumps([(r["case"],r["result"],r["passed"],r["elapsed_ms"]) for r in rows],ensure_ascii=True))
    print("word searches", sum(r["passed"] for r in rows[:4]), "/4; transfer",
          sum(r["passed"] for r in rows[len(CASES):]), f"/4; {4+len(CONTROLS)} non-requests skipped generation")
    assert all(r["passed"] for r in rows[4:len(CASES)])
    assert sum(r["passed"] for r in rows[:4]) >= 2 and sum(r["passed"] for r in rows[len(CASES):]) >= 3


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output",type=Path)
    args = parser.parse_args()
    run(lambda db: exercise(db, args.output))
