"""Check same-turn self-corrections through preview, persistence and replay."""
import os
from datetime import timedelta
from secrets import token_urlsafe
from uuid import uuid4

from fastapi.testclient import TestClient

from bench import ROOT, app, run
from hybrid import stamp


CASES = [
    # label, user text, expected owner, expected city
    ("frozen", "Noel lives in Lyon. Sorry, that was Noelle.", "Noelle", "Lyon"),
    ("explicit", "Noel lives in Lyon. Sorry, her name is Della.", "Della", "Lyon"),
    ("mixed", "Noel 住在 Lyon。刚才名字说错了，应该叫 Della。", "Della", "Lyon"),
    ("mandarin", "小林住在成都。刚才名字说错了，应该叫小夏。", "小夏", "成都"),
    ("two people", "Nina lives in Bath. Noel lives in Lyon. Sorry, that was Noelle.", None, None),
    ("city", "Noel lives in Lyon. Sorry, I meant London.", None, None),
    ("ambiguous place", "Milan lives in Rome. Sorry, that was Milano.", None, None),
    ("different spelling", "Noel lives in Lyon. Sorry, that was Dana.", None, None),
    ("unsure", "Noel lives in Lyon. Sorry, that was Noelle, I think.", None, None),
    ("question", "Noel lives in Lyon. Sorry, that was Noelle?", None, None),
    ("reported", "My friend said: Noel lives in Lyon. Sorry, that was Noelle.", None, None),
    ("pronoun", "She lives in Lyon. Sorry, her name is Della.", None, None),
    ("explicit place-like name", "Noel lives in Lyon. Sorry, her name is London.", "London", "Lyon"),
    ("assistant", "Noel lives in Lyon. Sorry, that was Noelle.", None, None),
    ("conflict", "Noel lives in Lyon. Sorry, that was Noelle.", None, None),
]


def exercise(db, client, label, text, owner, city):
    day = stamp("2026-01-01")
    seed_id, session = uuid4(), uuid4()
    seed = "Noel lives in Metz." + (" Noelle lives in York." if label == "conflict" else "")
    def body(role, content, at):
        return [{"role": role, "text": content, "at": at.isoformat()}]
    response = client.put(f"/v1/sessions/{seed_id}", json={"turns": body("user", seed, day)})
    response.raise_for_status()
    turns = body("assistant" if label == "assistant" else "user", text, day + timedelta(days=1))

    # Query the source name and destination, including when the expected change is empty.
    def lookup(name, current=False):
        params = {"question": f"{name}现在住在哪儿？"}
        if current:
            params["current_residences"] = turns
        result = client.post("/v1/recall", json=params)
        result.raise_for_status()
        return result.json()

    target = owner or "Noelle"
    expected = city or ("York" if label == "conflict" else "unknown")
    preview = lookup(target, True)
    source = lookup("Noel", True)
    clarification = client.post("/v1/clarification", json={"turns": [
        *turns, *body("user", "I got one of those names wrong.", day + timedelta(days=1, minutes=1))]})
    clarification.raise_for_status()
    prompt = clarification.json()["message"]
    correct_candidates = prompt == (f"Which person did you mean, {owner}?" if owner else "Which person did you mean?")
    count = db.execute("SELECT count(*) FROM vela.fact_event").fetchone()[0]
    response = client.put(f"/v1/sessions/{session}", json={"turns": turns})
    response.raise_for_status()
    repeat = client.put(f"/v1/sessions/{session}", json={"turns": turns})
    rows = db.execute("SELECT fact_key,fact_value FROM vela.fact_event WHERE source_session_id=%s",
                      (session,)).fetchall()
    stored = lookup(target)
    ok = (preview["answer"] == stored["answer"] == expected and source["answer"] == lookup("Noel")["answer"] == "Metz"
          and count == (2 if label == "conflict" else 1)
          and rows == ([(owner.lower() + "/home_city", city)] if owner else [])
          and repeat.json() == response.json() and response.json()["saved"] == int(owner is not None))
    if owner:
        ok = (ok and preview["evidence"][0]["source"] == "current_call"
              and str(session) == stored["evidence"][0]["source_session"])
    print(label, "facts", ok, "next clarification", correct_candidates, flush=True)
    return ok and correct_candidates


if __name__ == "__main__":
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    results = []
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        for case in CASES:
            run(lambda db: results.append(exercise(db, client, *case)))
    print(f"same-turn name: {sum(results)}/{len(results)}")
    assert all(results)
