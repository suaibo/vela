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


# These replace only the second question, after the user has selected Nina.
NAME_QUESTIONS = [
    ("possessive", "What's Nina's correct name?", ["Her name is Nia."], "Nia"),
    ("name-for", "What is the right name for Nina?", ["Nia.", "对。"], "Nia"),
    ("zh-name", "Nina 的正确名字是什么？", ["应该叫 Nia。"], "Nia"),
    ("zh-called", "那 Nina 应该叫什么名字？", ["应该叫 Nia。"], "Nia"),
    ("bare-only", "What's Nina's correct name?", ["Nia."], "Nina"),
    ("hesitation", "Nina 的正确名字是什么？", ["Nia.", "对，但我也不确定。"], "Nina"),
    ("wrong-person", "What's Marta's correct name?", ["Her name is Nia."], "Nina"),
    ("name-meaning", "What does Nina's name mean?", ["Her name is Nia."], "Nina"),
    ("two-subjects", "What is the right name for Nina or Marta?", ["Her name is Nia."], "Nina"),
    ("no-subject", "What is the correct name?", ["Her name is Nia."], "Nina"),
    ("quoted", "请翻译：Nina 的正确名字是什么？", ["应该叫 Nia。"], "Nina"),
]

# Only an ordinal referring to the question actually asked selects a person.
# The final column checks the follow-up even when the call ends before a change.
ORDINAL_ANSWERS = [
    ("ordinal-second", "Did you mean Marta or Nina?", ["The second one.", "Her name is Nia."], "Nia", True),
    ("ordinal-reverse", "Do you mean Nina or Marta?", ["I meant the first person.", "应该叫 Nia。"], "Nia", True),
    ("ordinal-only", "你是说 Marta 还是 Nina？", ["The second one."], "Nina", True),
    ("ordinal-bare", "Do you mean Nina or Marta?", ["The first one.", "Nia."], "Nina", True),
    ("ordinal-hesitant", "Did you mean Marta or Nina?", ["Maybe the second one.", "Her name is Nia."], "Nina", False),
    ("ordinal-negated", "Did you mean Marta or Nina?", ["Not the second one.", "Her name is Nia."], "Nina", False),
    ("ordinal-wrong-question", "Did Nina finish second?", ["The second one.", "Her name is Nia."], "Nina", False),
]


def dialogue(client, label, spoken, replies, name_question=None):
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
            override = {0: spoken, 1: name_question}.get(i)
            append("assistant", override or prompt)
    return dict(id=label, turns=turns, questions=[QUESTION], prompts=prompts)


if __name__ == "__main__":
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    outcomes = []
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        calls = []
        def prepare(db):
            calls.extend(dialogue(client, *case[:3]) for case in CASES)
            for label, spoken, replies, _ in NAME_QUESTIONS:
                calls.append(dialogue(client, label, None, ["Nina.", *replies], spoken))
            calls.extend(dialogue(client, *case[:3]) for case in ORDINAL_ANSWERS)
        run(prepare)
        packets = export_packets(calls, residence_requests=True)
        ordinal_prompts = {row[0]: row[4] for row in ORDINAL_ANSWERS}
        cases = CASES + NAME_QUESTIONS + [row[:4] for row in ORDINAL_ANSWERS]
        for call, (label, _, _, expected) in zip(calls, cases, strict=True):
            def score(db):
                row = exercise(db, client, call, packets[label][0], (label, "Nina", [], expected, "Bern"))
                events = db.execute("SELECT count(*) FROM vela.fact_event").fetchone()[0]
                ok = (row["preview_correct"] and row["saved_correct"] and row["asked_candidates"]
                      and events == (6 if expected == "Nia" else 3))
                if label in {"no-confirm", "bare-only", "hesitation"}:
                    ok = ok and len(call["prompts"]) == 3 and "对吗" in call["prompts"][-1]
                if label in ordinal_prompts:
                    prompts = call["prompts"]
                    asks_for_nina = len(prompts) > 1 and "Nina" in prompts[1] and "正确的名字" in prompts[1]
                    ok = ok and asks_for_nina == ordinal_prompts[label]
                other = db.execute("SELECT fact_value FROM vela.latest_revision('marta/home_city',now())").fetchone()
                ok = ok and other == ("Lund",)
                outcomes.append(ok)
                print(label, ok, "events", events)
            run(score)
    split = len(CASES) + len(NAME_QUESTIONS)
    print(f"candidate questions {sum(outcomes[:len(CASES)])}/{len(CASES)}, "
          f"selected person's name {sum(outcomes[len(CASES):split])}/{len(NAME_QUESTIONS)}, "
          f"English ordinal {sum(outcomes[split:])}/{len(ORDINAL_ANSWERS)}")
    assert all(outcomes), "clarification was not bound to the two candidates actually spoken"
