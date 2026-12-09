"""Check which current-city observations survive a spoken-style transcript."""
import os
from datetime import timedelta
from secrets import token_urlsafe
from uuid import uuid4

from fastapi.testclient import TestClient

from hybrid import ROOT, run, stamp
from memory.api import app


SELF_CASES = [
    ("filler", "user", "uh i live in cardiff and my name sounds wrong in the captions", "Cardiff"),
    ("two words", "user", "i live in buenos aires", "Buenos Aires"),
    ("accent", "user", "um, i live in são paulo", "São Paulo"),
    ("independent clause", "user", "i live in new delhi and i cook every day", "New Delhi"),
    ("unknown", "user", "i live in a small cottage", None),
    ("partial city", "user", "i live in reading books", None),
    ("two possible places", "user", "i live in london or boston", None),
    ("two residences", "user", "i live in boston and i also live in london", None),
    ("conditional", "user", "if i live in cardiff i will need a bike", None),
    ("negative", "user", "i don't live in cardiff anymore", None),
    ("question", "user", "i live in cardiff?", None),
    ("fiction", "user", "i live in cardiff. That's just a made-up example.", None),
    ("reported", "user", "My friend said: I live in Cardiff.", None),
    ("assistant", "assistant", "i live in cardiff", None),
]


def evaluate(db):
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    correct = 0
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        for i, (label, role, text, expected) in enumerate(SELF_CASES):
            prior = db.execute("SELECT fact_value FROM vela.latest_revision('user/home_city', now())").fetchone()
            session = uuid4()
            when = stamp("2026-01-01") + timedelta(minutes=i)
            turns = [{"role": role, "text": text, "at": when.isoformat()}]
            response = client.put(f"/v1/sessions/{session}", json={"turns": turns})
            response.raise_for_status()
            rows = db.execute("SELECT fact_key,fact_value FROM vela.fact_event WHERE source_session_id=%s",
                              (session,)).fetchall()
            current = expected or (prior[0] if prior else "unknown")
            recalled = client.post("/v1/recall", json={"question": "What is my home city?"})
            recalled.raise_for_status()
            ok = rows == ([("user/home_city", expected)] if expected else []) and recalled.json()["answer"] == current
            correct += ok
            print(label, ok)
    print(f"self residence: {correct}/{len(SELF_CASES)}")
    assert correct == len(SELF_CASES)


if __name__ == "__main__":
    run(evaluate)
