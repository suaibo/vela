"""Check whether an utterance is evidence of the learner using put off to mean postpone."""
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
from uuid import uuid4

from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory.api import app


CASES = [
    ("personal account", "I kept putting it off.", True),
    ("split object", "I put the checkup off until Friday.", True),
    ("reading a textbook", "我在念课本里的例句：I kept putting it off.", False),
    ("reading a message", "The message from Mia reads: I kept putting it off.", False),
    ("deterred by price", "I was put off by the price.", False),
    ("asking the meaning", "Put off 是什么意思？", False),
    ("longer split object", "I had to put the follow-up appointment off.", True),
]


def exercise(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    target = "/v1/vocab/targets/put%20off"
    start = datetime.now(timezone.utc) - timedelta(days=10)
    failures = []
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        client.put(target, json={"meaning_zh": "推迟"}).raise_for_status()
        db.execute("UPDATE vela.vocab_target SET created_at=%s WHERE term='put off'", (start,))
        db.commit()
        for day, (label, utterance, expected) in enumerate(CASES, start=1):
            session = str(uuid4())
            turn = {"role": "user", "text": utterance, "at": (start + timedelta(days=day)).isoformat()}
            client.put("/v1/sessions/" + session, json={"turns": [turn], "practice_terms": ["put off"]}).raise_for_status()
            response = client.get(target + "/examples", params={"limit": 100})
            response.raise_for_status()
            evidence = [e for e in response.json()["items"] if e["session_id"] == session]
            observed = any(e["kind"] == "user_first" and e["role"] == "user" and e["sentence"] == utterance
                           for e in evidence)
            # An excerpt from a narrated quotation may contain only the text
            # after the speaker cue. It still credits the wrong person.
            if not expected:
                observed = any(e["kind"] == "user_first" for e in evidence)
            print(f"{label}: expected {expected}, observed {observed}")
            if observed != expected:
                failures.append(label)
    print(f"Correct decisions: {len(CASES) - len(failures)}/{len(CASES)}")
    assert not failures, failures


if __name__ == "__main__":
    run(exercise)
