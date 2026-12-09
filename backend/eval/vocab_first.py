"""Verify which assistant examples actually introduced a term, including legacy data."""
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
from unittest.mock import patch
from uuid import uuid4

from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory import migrate
from memory.api import app
from vocab_examples import CASES

TARGET = "/v1/vocab/targets/put off"
QUESTION = "搭子先用过哪个短语？"


def owner():
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    return TestClient(app, headers={"Authorization": "Bearer " + token})


def current(db):
    cases = [
        ("registration", CASES[0][2], True),
        ("learner opens", CASES[2][2], False),
        ("learner asked the meaning", [("user", "put off 是什么意思？"), ("assistant", "Why did you put it off?")], False),
        ("assistant taught it", [("assistant", "Try saying 'put it off'. Why did you put it off?")], False),
        ("quoted first", [("assistant", 'He said "I put it off", but why did you put it off?')], False),
        ("unmarked quotation", [("assistant", "Her exact words were I put it off. Why did you put it off?")], False),
        ("same timestamp", CASES[2][2], None),
        ("target added during call", CASES[0][2], None),
    ]
    start = datetime.now(timezone.utc) - timedelta(days=1)
    with owner() as client:
        client.put(TARGET, json={}).raise_for_status()
        db.execute("UPDATE vela.vocab_target SET created_at=%s", (start - timedelta(days=1),))
        db.commit()
        for i, (label, turns, expected) in enumerate(cases):
            date = start + timedelta(minutes=i)
            if label == "target added during call":
                db.execute("UPDATE vela.vocab_target SET created_at=%s", (date + timedelta(milliseconds=5),))
                db.commit()
            sid = str(uuid4())
            if i == 0:
                registration = sid
            client.put("/v1/sessions/" + sid, json={"practice_terms": ["put off"], "turns": [
                {"role": role, "text": line, "at": (date + timedelta(seconds=0 if label == "same timestamp" else j)).isoformat()}
                for j, (role, line) in enumerate(turns)]}).raise_for_status()
            rows = client.get(TARGET + "/examples").json()["items"]
            assistant = [r for r in rows if r["session_id"] == sid and r["kind"] == "assistant_use"]
            assert len(assistant) == 1 and assistant[0]["assistant_first"] is expected, (label, assistant)
            answer = client.post("/v1/recall", json={"question": QUESTION}).json()
            assert answer["answer"] == "put off" and answer["evidence"][0]["source_session"] == registration, label
        reg_row = next(r for r in rows if r["session_id"] == registration and r["role"] == "assistant")
        client.delete(TARGET + "/examples/" + reg_row["id"]).raise_for_status()
        assert client.post("/v1/recall", json={"question": QUESTION}).json()["status"] == "unknown"
    print(f"PASS: {len(cases)} speaker order cases, correct registration source and deletion")


def v14():
    old = [p for p in migrate.migration_files() if p.name <= "014_vocab_borrow.sql"]
    with patch.object(migrate, "migration_files", return_value=old):
        migrate.migrate()


def upgrade(db):
    sid = uuid4()
    with owner() as client:
        client.put(TARGET, json={}).raise_for_status()
        db.execute("INSERT INTO vela.session_receipt(session_id,request_hash,saved) VALUES(%s,%s,0)", (sid, bytes(32)))
        db.execute("""INSERT INTO vela.vocab_practice(term,session_id,practiced_at,assistant_mentioned,
                      asked_meaning,repeated,used_in_sentence) VALUES('put off',%s,now(),true,false,false,false)""", (sid,))
        db.execute("""INSERT INTO vela.vocab_example(term,session_id,spoken_at,role,kind,sentence)
                      VALUES('put off',%s,now(),'assistant','assistant_use','Why did you put it off?')""", (sid,))
        db.commit()
        migrate.migrate()
        migrate.migrate()
        row = client.get(TARGET + "/examples").json()["items"][0]
        assert row["assistant_first"] is None and row["sentence"] == "Why did you put it off?"
        assert client.post("/v1/recall", json={"question": QUESTION}).json()["status"] == "unknown"
        assert client.post("/v1/recall", json={"question": "你在聊天里用过哪个短语？"}).json()["answer"] == "put off"
    print("PASS: populated v14 -> current twice preserves old wording and unknown order")


if __name__ == "__main__":
    run(current)
    with patch("hybrid.migrate", side_effect=v14):
        run(upgrade)
