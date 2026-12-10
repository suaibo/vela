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


def transfer():
    from memory.vocab_practice import observe
    from memory.api import Turn
    cases = [
        ("user", "推迟", "短信上写着：It was hard. I kept putting it off.", False),
        ("user", "推迟", "短信上写着：It was hard. As for me, I put it off until Friday.", True),
        ("user", "推迟", "The message reads: “Hello.” I put the annual checkup off.", True),
        ("assistant", "推迟", "The message reads: I kept putting it off.", False),
        ("assistant", "推迟", "I was put off by the price.", False),
        ("user", "推迟", "My exam was put off by a week.", True),
        ("user", "使人反感", "I was put off by the price.", True),
    ]
    for role, meaning, text, expected in cases:
        _, examples = observe([Turn(role=role, text=text, at=datetime.now(timezone.utc))],
                              "put off", meaning=meaning)
        assert bool(examples) == expected, (text, examples)
    print(f"Reading boundaries and selected sense: {len(cases)}/{len(cases)}")


if __name__ == "__main__":
    transfer()
    run(exercise)
