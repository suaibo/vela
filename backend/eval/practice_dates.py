"""Time-grounded scheduling and cancellation probes, including delayed local-midnight input."""
from datetime import datetime, timedelta
import os
from secrets import token_urlsafe
from unittest.mock import patch
from uuid import uuid4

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
