"""Check cross-call learner profiles with first-person, attribution and update contrasts."""
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
from uuid import uuid4

from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory.api import app
from memory.extraction import extract_updates


CASES = [
    ("user", "My current speaking goal is to handle a job interview.", [("user", "speaking_goal", "handle a job interview")]),
    ("user", "我的口语目标是能自己点咖啡。", [("user", "speaking_goal", "能自己点咖啡")]),
    ("user", "我现在的英语口语目标改成介绍我的项目。", [("user", "speaking_goal", "介绍我的项目")]),
    ("user", "My favourite conversation topic is street photography.", [("user", "preferred_topic", "street photography")]),
    ("user", "我平时最喜欢聊独立游戏。", [("user", "preferred_topic", "独立游戏")]),
    ("user", "我最喜欢聊的主题是 urban gardening。", [("user", "preferred_topic", "urban gardening")]),
    ("user", "My friend says her speaking goal is to order coffee.", []),
    ("assistant", "My current speaking goal is to handle a job interview.", []),
    ("user", "My speaking goal isn't to book a hotel.", []),
    ("user", "Maybe my speaking goal is to talk to tourists.", []),
    ("user", "今天先聊聊摄影吧。", []),
    ("user", "My favorite conversation topic is chess?", []),
    ("user", "For example: My favorite conversation topic is travel.", []),
    ("user", "My own example: My speaking goal is to interview artists.", []),
    ("user", "我暂时没有固定的口语目标。", [("user", "speaking_goal", None)]),
    ("user", "I no longer have a favorite conversation topic.", [("user", "preferred_topic", None)]),
    ("user", "我的口语目标是什么", []),
    ("user", "我平时最喜欢聊什么", []),
    ("user", "My speaking goal is no longer to order lunch.", []),
]


def exercise(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    at = datetime.now(timezone.utc) - timedelta(days=5)
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        def save(i, text):
            sid = str(uuid4())
            body = {"turns": [{"role": "user", "text": text, "at": (at + timedelta(hours=i)).isoformat()}]}
            client.put("/v1/sessions/" + sid, json=body).raise_for_status()
            return sid

        def recall(question):
            result = client.post("/v1/recall", json={"question": question})
            result.raise_for_status()
            return result.json()

        first = save(0, "My current speaking goal is to handle a job interview. 我平时最喜欢聊独立游戏。")
        assert recall("我的口语目标是什么？")["answer"] == "handle a job interview"
        assert recall("What is my favorite conversation topic?")["evidence"][0]["source_session"] == first
        second = save(2, "我现在的英语口语目标改成介绍我的项目。")
        save(1, "My speaking goal is to order lunch.")
        assert recall("What is my current speaking goal?")["evidence"][0]["source_session"] == second
        save(3, "今天先聊聊摄影吧。")
        assert recall("我平时最喜欢聊什么？")["answer"] == "独立游戏"
        save(4, "我暂时没有固定的口语目标。")
        assert recall("What is my speaking goal?")["status"] == "unknown"
        assert db.execute("SELECT count(*) FROM vela.fact_event WHERE fact_key='user/speaking_goal'").fetchone() == (4,)
    print("PASS: cross-language answers, provenance, out-of-order goal, one-off topic, withdrawn goal")


if __name__ == "__main__":
    good = 0
    for i, (role, text, expected) in enumerate(CASES):
        actual = extract_updates([{"role": role, "text": text}], "2026-12-09", lambda *_: {"events": []})
        if actual == expected:
            good += 1
        else:
            print("mismatch", i + 1)
    print("profile cases", good, "/", len(CASES))
    assert good == len(CASES)
    run(exercise)
