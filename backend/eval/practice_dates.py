"""Time-grounded scheduling and cancellation probes, including delayed local-midnight input."""
from datetime import datetime, timedelta
import os
from secrets import token_urlsafe
from unittest.mock import patch
from uuid import UUID, uuid4

import psycopg
from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory.api import app
from memory.extraction import extract_updates


def changes(text, existing=None):
    updates = extract_updates([{"role": "user", "text": text}], "2026-01-31",
                              lambda *_: {"events": []}, current_practice_date=existing)
    return [v for _, k, v in updates if k == "practice_date"]


CASES = [
    ("We have speaking practice tomorrow.", None, ["2026-02-01"]),
    ("我们的口语练习改到下周二。", None, ["2026-02-03"]),
    ("Our speaking practice is the day after tomorrow.", None, ["2026-02-02"]),
    ("我们今天练口语。", None, ["2026-01-31"]),
    ("Our speaking practice is this Sunday.", None, ["2026-02-01"]),
    ("Our speaking practice is on Monday next week.", None, ["2026-02-02"]),
    ("我们取消了后天的口语练习。", "2026-02-01", []),
    ("We cancelled tomorrow's speaking practice.", "2026-02-01", [None]),
    ("We cancelled our speaking practice next month.", "2026-02-01", []),
    ("We cancelled our speaking practice on February 30.", "2026-02-01", []),
    ("We cancelled our speaking practice next Friday.", "2026-02-01", []),
    ("Our speaking practice is tomorrow or the day after tomorrow.", None, []),
    ("If we have speaking practice tomorrow, I'll bring my notes.", None, []),
    ("她说她取消了明天的口语练习。", "2026-02-01", []),
    ("我们没取消明天的口语练习。", "2026-02-01", []),
    ("Our speaking practice is cancelled.", "2026-02-01", [None]),
    ("We cancelled our speaking practice on Friday, February 1, 2026.", "2026-02-01", []),
    ("I cancelled tomorrow's train but our speaking practice is still on.", "2026-02-01", []),
    ("她说明天我们练口语。", None, []),
    ("我们下下周二练口语。", None, []),
    ("我的口语练习改到2026-02-05。", None, ["2026-02-05"]),
]


def check_idle_turn_queries(client, at):
    execute = psycopg.Connection.execute
    counts = []
    for pairs in (1, 120):
        statements = 0

        def counted(connection, *args, **kwargs):
            nonlocal statements
            statements += 1
            return execute(connection, *args, **kwargs)

        turns = []
        for _ in range(pairs):
            for role, text in (("user", "那盏灯挺好看。"), ("assistant", "What colour was it?")):
                turns.append({"role": role, "at": (at + timedelta(seconds=15*len(turns))).isoformat(), "text": text})
        with patch.object(psycopg.Connection, "execute", counted):
            receipt = client.put("/v1/sessions/" + str(uuid4()), json={"turns": turns})
        receipt.raise_for_status()
        assert receipt.json() == {"saved": 0}
        counts.append(statements)
    print("SQL execute calls for 1 / 120 idle pairs:", counts)
    assert counts[0] > 0 and counts[1] <= counts[0], "Idle turns added database round trips"


def check_schedule_owner(db):
    """Use the same question before/after distractions and check the actual sources."""
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    start = datetime.fromisoformat("2026-01-31T12:00:00+09:00")
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        def submit(text, minutes):
            session = str(uuid4())
            body = {"turns": [{"role": "user", "text": text, "at": (start + timedelta(minutes=minutes)).isoformat()}]}
            result = client.put("/v1/sessions/" + session, json=body)
            result.raise_for_status()
            return session, result.json()["saved"]

        source, saved = submit("Our speaking practice is tomorrow.", 0)
        assert saved == 1
        questions = [
            ("我的口语练习是哪天？", True), ("When is our next speaking practice?", True),
            ("What date is my speaking practice?", True), ("我们哪天练口语？", True),
            ("我妹妹的口语练习是哪天？", False), ("小林的口语练习是哪天？", False),
            ("她哪天练口语？", False), ("我朋友自己哪天练口语？", False),
            ("When is Nina's next speaking practice?", False), ("When is her speaking practice?", False),
            ("When does my roommate have speaking practice?", False), ("When is their speaking practice?", False),
            ("When did I say Nina's speaking practice was?", False),
        ]
        read = []
        for question, own in questions:
            response = client.post("/v1/recall", json={"question": question})
            response.raise_for_status()
            result = response.json()
            correct = ((result["status"] == "found" and result["answer"] == "2026-02-01" and
                        [(e["key"], e["source_session"]) for e in result["evidence"]] == [("user/practice_date", source)])
                       if own else result["status"] == "unknown" and not result["evidence"])
            read.append(correct)
            if not correct:
                print("scope read mismatch", question, result["status"])

        changes = [
            ("我妹妹的口语练习改到后天。", False),
            ("I moved Nina’s speaking practice to the day after tomorrow.", False),
            ("我朋友的口语练习是后天。", False),
            ("我说小林的口语练习改到后天。", False),
            ("我取消了妹妹明天的口语练习。", False),
            ("我的妹妹和我后天一起练口语。", True),
            ("My sister and I have speaking practice the day after tomorrow.", True),
            ("我和妹妹后天一起练口语。", True),
        ]
        writes = []
        for index, (text, own) in enumerate(changes, start=1):
            # Reset the personal plan with a fresh dated fact so each case is independent.
            original, _ = submit("Our speaking practice is tomorrow.", index * 2)
            changed, n = submit(text, index * 2 + 1)
            row = db.execute("SELECT fact_value,source_session_id FROM vela.latest_revision('user/practice_date',now())").fetchone()
            correct = n == int(own) and row == (("2026-02-02", UUID(changed)) if own else ("2026-02-01", UUID(original)))
            writes.append(correct)
            if not correct:
                print("scope write mismatch", text, "saved", n)
        print(f"schedule ownership: reads {sum(read)}/{len(read)}, writes {sum(writes)}/{len(writes)}", flush=True)
        assert all(read) and all(writes)
        for index, question in enumerate(["Do you remember when our next speaking practice is?",
                "What date did we set for speaking practice?", "请提醒我，我的口语练习是哪天？",
                "What date did she choose for speaking practice?"]):
            reply = client.post("/v1/recall", json={"question": question}).json()
            if index == 3:
                assert reply["status"] == "unknown" and not reply["evidence"]
            else:
                assert reply["answer"] == "2026-02-02" and reply["evidence"][0]["source_session"] == changed
        _, saved = submit("I know Nina has speaking practice tomorrow.", 30)
        assert saved == 0
        own, saved = submit("我自己的安排今天不变，口语练习是明天。", 31)
        assert saved == 1
        _, saved = submit("我自己的安排今天不变，妹妹的口语练习是后天。", 32)
        assert saved == 0
        row = db.execute("SELECT fact_value,source_session_id FROM vela.latest_revision('user/practice_date',now())").fetchone()
        assert row == ("2026-02-01", UUID(own))
        print("PASS: indirect questions, explicit personal dates and a report about Nina")


def exercise(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    at = datetime.fromisoformat("2026-01-31T00:10:00+09:00")
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        for i, (text, expected) in enumerate([
            ("We have speaking practice tomorrow.", "2026-02-01"),
            ("我们取消了后天的口语练习。", "2026-02-01"),
            ("我们的口语练习改到下周二。", "2026-02-03"),
            ("我们把下周二的口语练习取消了。", "unknown"),
        ]):
            body = {"turns": [{"role": "user", "at": (at + timedelta(minutes=i)).isoformat(), "text": text}]}
            client.put("/v1/sessions/" + str(uuid4()), json=body).raise_for_status()
            result = client.post("/v1/recall", json={"question": "我的口语练习是哪天？"}).json()
            assert result["answer"] == expected, (i, result)
        assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone() == (3,)
        print("PASS: 4 historical calls using the speaker's local date, 3 state changes")
        late_at = at + timedelta(seconds=30)
        turn = {"role": "user", "at": late_at.isoformat(), "text": "We cancelled tomorrow's speaking practice."}
        receipt = client.put("/v1/sessions/" + str(uuid4()), json={"turns": [turn]})
        receipt.raise_for_status()
        assert receipt.json() == {"saved": 1}
        for when, value in [(at, "2026-02-01"), (late_at, None), (at + timedelta(minutes=2), "2026-02-03")]:
            assert db.execute("SELECT fact_value FROM vela.latest_revision('user/practice_date',%s)",
                              (when,)).fetchone() == (value,)
        print("PASS: late cancellation matched the plan at the original turn")
        check_idle_turn_queries(client, at)


if __name__ == "__main__":
    matched = 0
    for i, (text, existing, expected) in enumerate(CASES):
        result = changes(text, existing)
        if result == expected:
            matched += 1
        else:
            print("mismatch", i + 1, result, "expected", expected)
    print("matched", matched, "/", len(CASES))
    assert matched == len(CASES)
    run(exercise)
    run(check_schedule_owner)
