"""Check whether a correction collides with a person from a different session."""
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
from uuid import uuid4

from fastapi.testclient import TestClient

from bench import ROOT, app, run


CASES = [
    ("same_city", -1, "Iris lives in Delft.", True),
    ("other_city", -1, "Iris lives in Bath.", True),
    ("only_relationship", -1, "Iris is my speaking partner.", True),
    ("other_person", -1, "Tara lives in Delft.", False),
    ("later_record", 1, "Iris lives in Bath.", False),
]


def exercise(db, client, label, days, prior, collision):
    at = datetime(2026, 1, 2, tzinfo=timezone.utc)
    seed = {"turns": [{"role": "user", "text": prior, "at": (at + timedelta(days=days)).isoformat()}]}
    client.put(f"/v1/sessions/{uuid4()}", json=seed).raise_for_status()
    turns = []
    def append(role, text):
        turns.append({"role": role, "text": text, "at": (at + timedelta(minutes=len(turns))).isoformat()})
    append("user", "Lars is my speaking partner. Lars lives in Delft. Vera lives in York.")
    for reply in ("I got one of those names wrong.", "Lars.", "His name is Iris."):
        append("user", reply)
        response = client.post("/v1/clarification", json={"turns": turns})
        response.raise_for_status()
        append("assistant", response.json()["message"])

    payload = {"question": "Where does my speaking partner live?"}
    preview = client.post("/v1/recall", json={**payload, "current_residences": turns})
    preview.raise_for_status()
    assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone() == (1,)
    path = f"/v1/sessions/{uuid4()}"
    result = client.put(path, json={"turns": turns})
    result.raise_for_status()
    assert client.put(path, json={"turns": turns}).json() == result.json()
    stored = client.post("/v1/recall", json=payload)
    stored.raise_for_status()

    name = "Lars" if collision else "Iris"
    city = "Bath" if days > 0 else "Delft"
    evidence = [("user/practice_partner", name), (name.lower() + "/home_city", city)]
    def matches(response):
        data = response.json()
        return data["answer"] == city and [(e["key"], e["value"]) for e in data["evidence"]] == evidence

    kept = db.execute("SELECT fact_value FROM vela.latest_revision('lars/home_city', %s)",
                      (at + timedelta(hours=1),)).fetchone()
    checks = [("keep the original name" in turns[-1]["text"]) == collision, matches(preview),
              matches(stored), result.json()["saved"] == (3 if collision else 6),
              kept == ("Delft" if collision else None,)]
    print(label, "reply / preview / saved proof / event count / original person:", checks)
    return all(checks)


if __name__ == "__main__":
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    results = []
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        for case in CASES:
            run(lambda db: results.append(exercise(db, client, *case)))
    print(f"{sum(results)}/{len(results)}")
    assert all(results), "cross-session identity collision was handled inconsistently"
