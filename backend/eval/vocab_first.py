"""Verify which assistant examples actually introduced a term, including legacy data."""
from datetime import datetime, timedelta, timezone
import os
import sys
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
        ("attribution with comma", [("assistant", 'He said, “I put it off”, but why did you put it off?')], False),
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


def through(version):
    old = [p for p in migrate.migration_files() if int(p.name[:3]) <= version]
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


def learner_order(db, baseline=False):
    user = ("user", "I kept putting it off.")
    partner = ("assistant", "Why did you put it off?")
    other = ("assistant", "How did it go?")
    cases = [
        ("tied learner delivered first", -1, [(0, user), (0, partner)], "user_order_unknown"),
        ("tied partner delivered first", -1, [(0, partner), (0, user)], "user_order_unknown"),
        ("tied with unrelated partner sentence", -1, [(0, user), (0, other)], "user_first"),
        ("third simultaneous caption", -1, [(0, user), (0, other), (0, partner)], "user_order_unknown"),
        ("earlier cue outside tracking", 1, [(0, partner), (2, user)], "user_order_unknown"),
        ("confirmed cue after tracking begins", 1, [(0, other), (2, partner), (3, user)], "user_followup"),
        ("ordinary checkup", -1, [(0, user), (2, other)], "user_first"),
        ("later use in same call", -1, [(0, partner), (1, ("user", "It's complicated.")),
                                        (2, other), (3, user)], "user_after_cue"),
    ]
    start = datetime.now(timezone.utc) - timedelta(days=1)
    with owner() as client:
        correct = 0
        for label, created, turns, expected in cases:
            client.put(TARGET, json={}).raise_for_status()
            db.execute("UPDATE vela.vocab_target SET created_at=%s", (start + timedelta(seconds=created),))
            db.commit()
            sid = str(uuid4())
            client.put("/v1/sessions/" + sid, json={"practice_terms": ["put off"], "turns": [
                {"role": role, "text": line, "at": (start + timedelta(seconds=offset)).isoformat()}
                for offset, (role, line) in turns]}).raise_for_status()
            rows = [r for r in client.get(TARGET + "/examples").json()["items"] if r["role"] == "user"]
            first = client.post("/v1/recall", json={"question": "我自己先用过哪个短语？"}).json()
            echo = client.post("/v1/recall", json={"question": "Which phrase did I repeat after you?"}).json()
            practice = client.get(TARGET + "/practice").json()["items"][0]
            ok = (len(rows) == 1 and rows[0]["sentence"] == user[1] and rows[0]["kind"] == expected
                  and (first["status"] == "found") == (expected == "user_first")
                  and (echo["status"] == "found") == (expected == "user_followup")
                  and practice["repeated"] == (expected == "user_followup")
                  and practice["used_in_sentence"] == (expected in ("user_first", "user_after_cue")))
            correct += ok
            print(label, [r["kind"] for r in rows], ok)
            client.delete(TARGET).raise_for_status()
    print("learner order:", correct, "/", len(cases))
    if not baseline:
        assert correct == len(cases)


def upgrade_learner_order(db):
    with owner() as client:
        client.put(TARGET, json={}).raise_for_status()
        at = datetime.now(timezone.utc) - timedelta(days=1)
        sources = []
        for keep_later in (False, True):
            sid = uuid4()
            rows = [("assistant", "assistant_use", "Why did you put it off?", at),
                    ("user", "user_first", "I put it off.", at),
                    ("user", "user_followup", "Yeah, I put it off.", at)]
            if keep_later:
                rows.append(("user", "user_after_cue", "I kept putting it off.", at + timedelta(seconds=5)))
            db.execute("INSERT INTO vela.session_receipt(session_id,request_hash,saved) VALUES(%s,%s,0)", (sid, bytes(32)))
            db.execute("""INSERT INTO vela.vocab_practice(term,session_id,practiced_at,assistant_mentioned,
                          asked_meaning,repeated,used_in_sentence) VALUES('put off',%s,%s,true,false,true,true)""", (sid, at))
            ids = []
            for role, kind, sentence, spoken in rows:
                ids.append(db.execute("""INSERT INTO vela.vocab_example(term,session_id,spoken_at,role,kind,sentence)
                         VALUES('put off',%s,%s,%s,%s,%s) RETURNING id""", (sid, spoken, role, kind, sentence)).fetchone()[0])
            sources.append((sid, rows, ids, keep_later))
        db.commit()
        migrate.migrate()
        migrate.migrate()
        for sid, rows, ids, keep_later in sources:
            for (role, kind, sentence, spoken), original_id in zip(rows, ids):
                uncertain = role == "user" and spoken == at
                row = db.execute("SELECT kind,sentence,revision FROM vela.vocab_example WHERE id=%s", (original_id,)).fetchone()
                assert row == ("user_order_unknown" if uncertain else kind, sentence, 2 if uncertain else 1)
            assert db.execute("SELECT repeated,used_in_sentence FROM vela.vocab_practice WHERE session_id=%s",
                              (sid,)).fetchone() == (False, keep_later)
        for question in ("我自己先用过哪个短语？", "Which phrase did I repeat after you?"):
            assert client.post("/v1/recall", json={"question": question}).json()["status"] == "unknown"
    print("PASS: populated v15 upgraded twice, all seven IDs and sentences retained, only supported flags survive")


if __name__ == "__main__" and "--learner-baseline" in sys.argv:
    run(lambda db: learner_order(db, baseline=True))
elif __name__ == "__main__":
    run(current)
    run(learner_order)
    with patch("hybrid.migrate", side_effect=lambda: through(14)):
        run(upgrade)
    with patch("hybrid.migrate", side_effect=lambda: through(15)):
        run(upgrade_learner_order)
