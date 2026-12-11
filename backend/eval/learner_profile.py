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
    ("user", "请记住，我练口语是为了能用英语聊通勤。", [("user", "speaking_goal", "能用英语聊通勤")]),
    ("user", "我练英语口语是为了和同事聊天。", [("user", "speaking_goal", "和同事聊天")]),
    ("user", "我把口语目标改成了用英语介绍我的项目。", [("user", "speaking_goal", "用英语介绍我的项目")]),
    ("user", "Remember that my speaking goal is to talk about my commute.", [("user", "speaking_goal", "talk about my commute")]),
    ("user", "I've changed my speaking goal to presenting my work.", [("user", "speaking_goal", "presenting my work")]),
    ("user", "请记住，我平时最喜欢聊城市徒步。", [("user", "preferred_topic", "城市徒步")]),
    ("user", "室友说他练口语是为了找工作。", []),
    ("user", "我想把每天刷视频的时间拿来练口语，但是室友睡得早。", []),
    ("user", "我练口语是为了什么", []),
    ("user", "我的口语目标是能不能自己点餐", []),
    ("user", "我把口语目标改成了什么", []),
    ("user", "请记住，我练口语是为了出国，但我还没想好。", []),
    ("user", "我的口语目标是出国但是还没决定。", []),
    ("user", "My speaking goal is to order coffee just for this call.", []),
    ("user", "I've changed my speaking goal to what", []),
    ("user", "Remember that my speaking goal is to speak faster?", []),
    ("user", "例如：我练口语是为了考试。", []),
    ("assistant", "请记住，我练口语是为了能用英语聊通勤。", []),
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
        oldest = save(-24, "请记住，我练口语是为了能用英语聊通勤。")
        updated = save(5, "我把口语目标改成了用英语介绍我的项目。")
        save(4.5, "I've changed my speaking goal to presenting my work.")
        save(6, "室友说他练口语是为了找工作。我的口语目标是出国但是还没决定。")
        checks = [
            ("我现在练口语是为了什么？", "用英语介绍我的项目", updated),
            ("What is my current speaking goal?", "用英语介绍我的项目", updated),
            ("What was my original speaking goal?", "能用英语聊通勤", oldest),
            ("我最初的口语目标是什么？", "能用英语聊通勤", oldest),
            ("我一开始练口语是为了什么？", "能用英语聊通勤", oldest),
        ]
        matched = 0
        for question, answer, source in checks:
            reply = recall(question)
            if (reply["answer"] == answer and len(reply["evidence"]) == 1
                    and reply["evidence"][0]["source_session"] == source):
                matched += 1
        save(7, "I no longer have a speaking goal.")
        matched += int(recall("我的口语目标是什么？")["status"] == "unknown")
        matched += int(recall("What was my original speaking goal?")["answer"] == "能用英语聊通勤")
        print("timeline checks", matched, "/", len(checks) + 2)
        assert matched == len(checks) + 2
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
    run(exercise)
    assert good == len(CASES)
