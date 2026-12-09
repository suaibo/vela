"""Replay the learner's registration and checkup across distinct saved sessions."""
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
import sys
from uuid import uuid4

from fastapi.testclient import TestClient
from hybrid import ROOT, run
from memory.api import app


CASES = [
    ("registration", True, [
        ("user", "本来想报名，结果又拖到最后一天。"),
        ("assistant", "Thanks for telling me. What made you put it off?"),
        ("user", "Yeah, I put it off. My phone number is private.")],
     [("assistant_use", "What made you put it off?"), ("user_followup", "Yeah, I put it off.")]),
    ("checkup days later", False, [("user", "I finally booked my checkup. I kept putting it off.")],
     [("user_first", "I kept putting it off.")]),
    ("learner opens, Vela responds", True, [("user", "I put off the appointment."),
      ("assistant", "Why did you put it off?")],
     [("user_first", "I put off the appointment."), ("assistant_use", "Why did you put it off?")]),
    ("only asks", True, [("user", "put off 是什么意思？")], []),
    ("reported speech", True, [("user", "My cousin said, “I kept putting it off.”")], []),
    ("different expression", True, [("user", "I kept putting it on.")], []),
    ("assistant teaches, learner repeats", True, [("assistant", "Try saying 'I put it off'."),
      ("user", "I put it off.")], [("user_followup", "I put it off.")]),
    ("earlier cue in same call", True, [("assistant", "Why did you put it off?"),
      ("user", "I was working."), ("assistant", "And then?"), ("user", "I put off the checkup again.")],
     [("assistant_use", "Why did you put it off?"), ("user_after_cue", "I put off the checkup again.")]),
    ("wrong sense", True, [("user", "The smell really put me off my food.")], []),
]


def exercise(db, baseline=False):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    base = "/v1/vocab/targets/put off"
    at = datetime.now(timezone.utc)
    with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        client.put(base, json={"meaning_zh": "推迟"}).raise_for_status()
        # Term belongs to the learner before either historic call takes place.
        db.execute("UPDATE vela.vocab_target SET created_at=%s", (at - timedelta(days=15),))
        db.commit()
        correct = 0
        available = 0
        for i, (name, planned, lines, expected) in enumerate(CASES):
            sid = str(uuid4())
            start = at - timedelta(days=12) + timedelta(days=i*2)
            payload = {"practice_terms": ["put off"] if planned else [], "turns": [
                {"role": role, "text": line, "at": (start + timedelta(seconds=j)).isoformat()}
                for j, (role, line) in enumerate(lines)]}
            path = "/v1/sessions/" + sid
            client.put(path, json=payload).raise_for_status()
            client.put(path, json=payload).raise_for_status()
            response = client.get(base + "/examples")
            if response.is_success:
                available += 1
                rows = [r for r in response.json()["items"] if r["session_id"] == sid]
                actual = [(r["kind"], r["sentence"]) for r in sorted(rows, key=lambda r: r["spoken_at"])]
                correct += actual == expected
                if actual != expected:
                    print(name, actual, "expected", expected)
            if baseline:
                print(name, "legacy flags", db.execute("""SELECT assistant_mentioned, repeated, used_in_sentence
                      FROM vela.vocab_practice WHERE session_id=%s""", (sid,)).fetchone())
            if not baseline and i == 0:
                assert len(rows) == 2 and all(r["topic"] == "报名" for r in rows)
            if not baseline and i == 1:
                row = rows[0]
                assert row["role"] == "user" and row["topic"] == "体检"
                listing = client.get("/v1/vocab/targets").json()["items"][0]
                assert listing["planned_sessions"] == 1 and listing["used_sessions"] == 1
                assert listing["self_status"] == "queued"
        print(f"Exact evidence, order and source: {correct}/{len(CASES)} (endpoint available {available})")
        if baseline:
            return
        assert correct == len(CASES)
        # A positive flag alone cannot prove that adjacent private text stayed out.
        examples = client.get(base + "/examples").json()["items"]
        assert all("phone number" not in r["sentence"] for r in examples)
        item = next(r for r in examples if r["kind"] == "user_first")
        url = base + "/examples/" + item["id"]
        edit = {"sentence": "I put it off until Monday.", "revision": item["revision"]}
        changed = client.patch(url, json=edit)
        changed.raise_for_status()
        assert changed.json()["sentence"] == edit["sentence"]
        assert client.patch(url, json=edit).status_code == 409
        assert client.patch(url, json={"sentence": "Just a story.", "revision": changed.json()["revision"]}).status_code == 422
        client.delete(url).raise_for_status()
        assert all(r["id"] != item["id"] for r in client.get(base + "/examples").json()["items"])
        client.delete(base).raise_for_status()
        assert db.execute("SELECT count(*) FROM vela.vocab_example").fetchone() == (0,)
        print("PASS: private adjacent sentence excluded, read/edit/conflict/removal and target cascade")


if __name__ == "__main__":
    run(lambda db: exercise(db, "--baseline" in sys.argv))
