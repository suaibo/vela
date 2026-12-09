"""Check whether a learner quoting a dialogue changes their own memory."""
from datetime import timedelta
import os
from secrets import token_urlsafe
from uuid import uuid4

from fastapi.testclient import TestClient

from hybrid import ROOT, run, stamp
from memory.api import app


# Start each conversation with the same previously confirmed partner and city.
# Each row specifies the new factual revisions and people actually introduced in this call.
CASES = [
    ("textbook", 'The page reads, "Welcome back. Marta is my speaking partner. Nina lives in Rome."', {}, []),
    ("Chinese dialogue", "她念道：「今天上课。Marta住在成都。Nina住在巴黎。」", {}, []),
    ("quoted exam", "My cousin wrote, “Good news. I passed my database exam.”", {}, []),
    ("nested quotation", "她读的是「He called it ‘home’. Marta lives in Rome.」", {}, []),
    ("apostrophe inside quote", "The line was 'I don't mind. Marta lives in Rome.'", {}, []),
    ("unfinished quotation", "书里说：“第一天。Nina lives in Rome.", {}, []),
    ("own update after quotation", 'She read, “Good morning. Nina lives in Rome.” Nina lives in Bath.',
     {"nina/home_city": "Bath"}, ["Nina"]),
    ("own update before quotation", "Nina lives in Bath. 教材里写着「先听。Nina lives in Rome.」",
     {"nina/home_city": "Bath"}, ["Nina"]),
    ("real new partner", "她念道：“Hi. Marta is my speaking partner.” Omar is my speaking partner. Omar lives in Lima.",
     {"user/practice_partner": "Omar", "omar/home_city": "Lima"}, ["Omar"]),
    ("ordinary contraction", "I don't teach on Fridays. Nina lives in Bath.",
     {"nina/home_city": "Bath"}, ["Nina"]),
    ("ordinary third person", "Marta lives in Rome.", {"marta/home_city": "Rome"}, ["Marta"]),
]
TRANSFER = [
    ("same style nested", "书里是这样说的：“They call it “home”. Nina lives in Rome.”", {}, []),
    ("quoted name repair", "Nina lives in Bath. 她念道：“Noel lives in Lyon. Sorry, I meant Noelle.”",
     {"nina/home_city": "Bath"}, ["Nina"]),
    ("quoted goal", 'The sample card reads “My speaking goal is to impress the examiner.”', {}, []),
    ("own goal outside quotation", "她说：“我最喜欢聊音乐。” My speaking goal is to describe my work.",
     {"user/speaking_goal": "describe my work"}, []),
]
EXAMPLES = [
    ("own sample", 'My own sentence: “Nina lives in Rome. I put off the checkup.”',
     {"user/used_expression/put off": "put off"}, [], ["put off"]),
    ("own sample labeled afterwards", "「I kept putting it off.」这句是我自己造的句子。",
     {"user/used_expression/put off": "put off"}, [], ["put off"]),
    ("another speaker's sample", 'She wrote, “My own sentence: I put off the checkup.”',
     {}, [], ["put off"]),
    ("unfinished sample", "我来造句：“I put off the checkup.", {}, [], ["put off"]),
]


def evaluate(db, line, expected, people, terms=()):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    at = stamp("2026-01-02")
    seed, session = uuid4(), uuid4()
    turns = [{"role": "user", "at": at.isoformat(), "text": line}]
    cue = {"role": "user", "text": "刚才那个名字说错了。", "at": (at + timedelta(seconds=5)).isoformat()}
    question = {"question": "我现在的口语搭档住哪儿？"}
    partner = expected.get("user/practice_partner", "Nina")
    city_key = partner.lower() + "/home_city"
    city = expected.get(city_key, "Bern")

    with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        client.put(f"/v1/sessions/{seed}", json={"turns": [{"role": "user", "at": stamp("2026-01-01").isoformat(),
                   "text": "Nina is my speaking partner. Nina lives in Bern."}]}).raise_for_status()

        def lookup(current_call):
            payload = {**question, "current_residences": turns} if current_call else question
            reply = client.post("/v1/recall", json=payload)
            reply.raise_for_status()
            result = reply.json()
            actual = [(r["key"], r["value"], r.get("source_session", r.get("source"))) for r in result["evidence"]]
            new_source = "current_call" if current_call else str(session)
            wanted = [(key, value, new_source if key in expected else str(seed))
                      for key, value in [("user/practice_partner", partner), (city_key, city)]]
            return result["answer"] == city and actual == wanted

        preview = lookup(True)
        clarification = client.post("/v1/clarification", json={"turns": [*turns, cue]})
        clarification.raise_for_status()
        prompt = clarification.json()
        candidates = prompt["is_question"] and prompt["message"] == (
            "你指的是哪位" + ("，" + "、".join(people) if people else "") + "？")
        path = f"/v1/sessions/{session}"
        payload = {"turns": [*turns, cue]}
        if terms:
            payload["practice_terms"] = terms
        saved = client.put(path, json=payload)
        saved.raise_for_status()
        replay = client.put(path, json=payload)
        replay.raise_for_status()
        events = db.execute("SELECT fact_key,fact_value FROM vela.fact_event WHERE source_session_id=%s",
                            (session,)).fetchall()
        persisted = (sorted(events) == sorted(expected.items()) and saved.json()["saved"] == len(expected)
                     and replay.json() == saved.json())
        return preview, candidates, persisted, lookup(False)


def check_cases(cases):
    scores = []
    for label, *args in cases:
        run(lambda db: scores.append(evaluate(db, *args)))
        print(label, scores[-1], flush=True)
    print("preview, clarification, stored revisions, later recall:", [sum(v) for v in zip(*scores)],
          "of", len(cases), flush=True)
    assert all(all(row) for row in scores)


if __name__ == "__main__":
    check_cases(CASES)
    check_cases(TRANSFER)
    check_cases(EXAMPLES)
