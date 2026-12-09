"""Replay the first clarification as actually spoken, including candidate order."""
from datetime import datetime, timedelta
import os
from secrets import token_urlsafe

from fastapi.testclient import TestClient

from bench import ROOT, app, conversations, export_packets, run
from partner_repair import QUESTION, exercise


# The database always starts with Marta in Lund and Nina in Bern. Only the
# wording spoken by the assistant and the user's answer vary between branches.
CASES = [
    ("exact", None, ["第二个人，她叫 Nia。"], "Nia"),
    ("zh-choice", "你是说 Marta 还是 Nina？", ["第二个人，她叫 Nia。"], "Nia"),
    ("en-choice", "Did you mean Marta or Nina?", ["Nina.", "Her name is Nia."], "Nia"),
    ("reversed", "Do you mean Nina or Marta?", ["第一个，她叫 Nia。"], "Nia"),
    ("no-confirm", "你指的是 Marta 还是 Nina？", ["Nina.", "Nia."], "Nina"),
    ("extra", "Did you mean Marta or Nina or Iris?", ["Nina.", "Her name is Nia."], "Nina"),
    ("omitted", "Did you mean Nina?", ["第一个，她叫 Nia。"], "Nina"),
    ("negated", "你不是说 Marta 还是 Nina？", ["Nina.", "Her name is Nia."], "Nina"),
    ("other-question", "Do Marta or Nina speak French?", ["Nina.", "Her name is Nia."], "Nina"),
]


def dialogue(client, label, spoken, replies):
    turns = conversations()[0]["turns"][:76]
    turns[1] = dict(turns[1], text="Marta lives in Lund. Nina lives in Bern. Nina is my speaking partner.")
    def append(role, text):
        when = datetime.fromisoformat(turns[-1]["at"]) + timedelta(seconds=15)
        turns.append({"role": role, "text": text, "at": when.isoformat()})
    prompts = []
    for i, reply in enumerate(["刚才那个名字说错了。", *replies]):
        append("user", reply)
        result = client.post("/v1/clarification", json={"turns": turns})
        result.raise_for_status()
        prompt = result.json()["message"]
        if label == "exact":
            interim = client.post("/v1/clarification", json={"turns": turns, "input_complete": False})
            interim.raise_for_status()
            if i == 0:
                assert interim.json() == {"message": prompt, "is_question": True}
            else:
                assert "Nia" in prompt
                assert interim.json() == {"message": None, "is_question": False}
        if prompt:
            prompts.append(prompt)
            append("assistant", spoken if i == 0 and spoken else prompt)
    return dict(id=label, turns=turns, questions=[QUESTION], prompts=prompts)


if __name__ == "__main__":
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    outcomes = []
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        calls = []
        run(lambda db: calls.extend(dialogue(client, *case[:3]) for case in CASES))
        packets = export_packets(calls, residence_requests=True)
        for call, (label, _, _, expected) in zip(calls, CASES, strict=True):
            def score(db):
                row = exercise(db, client, call, packets[label][0], (label, "Nina", [], expected, "Bern"))
                events = db.execute("SELECT count(*) FROM vela.fact_event").fetchone()[0]
                ok = (row["preview_correct"] and row["saved_correct"] and row["asked_candidates"]
                      and events == (6 if expected == "Nia" else 3))
                if label == "no-confirm":
                    ok = ok and len(call["prompts"]) == 3 and "对吗" in call["prompts"][-1]
                outcomes.append(ok)
                print(label, ok, "events", events)
            run(score)
    print(f"{sum(outcomes)}/{len(CASES)}")
    assert all(outcomes), "clarification was not bound to the two candidates actually spoken"
