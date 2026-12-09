"""Time a denser synthetic hour and verify snapshot reads and identical replay."""
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
import json
import os
import sys
from secrets import token_urlsafe
from threading import Event
from time import perf_counter
from unittest.mock import patch
from uuid import uuid4

from fastapi.testclient import TestClient

from bench import HERE, ROOT, app, run
from memory import ingestion
from memory.extraction import extract_updates
from memory.lexicon import exam_words


# A fixed spoken-practice workload. The other completed question/answer pairs
# come from the frozen bilingual breakfast, radio, garden, and film dialogues.
RESIDENTS = [("Cleo", "Bath"), ("Noel", "Lyon"), ("Lara", "Leeds"), ("Iris", "Delft"),
             ("Mina", "Bonn"), ("Omar", "Lima"), ("Milo", "Lund"), ("Nora", "Bern")]
EXPRESSIONS = [
    ("rain check", "Can I take a rain check on dinner?"),
    ("call it a day", "I think we should call it a day."),
    ("on the fence", "I'm on the fence about joining the choir."),
    ("keep in touch", "I hope we can keep in touch after the exam."),
    ("save the date", "Please save the date for our class concert."),
    ("under the weather", "My neighbor felt under the weather during the trip."),
    ("out of the blue", "The letter came out of the blue."),
    ("take my time", "I like to take my time at the market."),
]
EVENTS = {
    3: ("Cleo is my new speaking partner.", "user/practice_partner", "Cleo"),
    14: ("我的英语口语目标是介绍我的课程项目。", "user/speaking_goal", "介绍我的课程项目"),
    26: ("My favourite conversation topic is board games.", "user/preferred_topic", "board games"),
    38: ("We moved our speaking practice to January 10.", "user/practice_date", "2026-01-10"),
    53: ("我自己的地址不变，口语练习改到明天。", "user/practice_date", "2026-01-03"),
    68: ("我最喜欢聊独立游戏。", "user/preferred_topic", "独立游戏"),
    80: ("I passed the database exam yesterday!", "user/database_exam", "finished"),
    97: ("我们把口语练习取消了。", "user/practice_date", None),
    101: ("Omar is my new speaking partner.", "user/practice_partner", "Omar"),
    107: ("我现在的英语口语目标改成主持小组讨论。", "user/speaking_goal", "主持小组讨论"),
}
QUESTION = {"question": "我现在的口语搭档住哪儿？"}


def check_expression_routing():
    calls = []
    term = "rain check"
    statement = "Can I take a rain check on dinner? 这次是我自己造的句。"

    def propose(_instructions, content, _schema):
        calls.append(content)
        return {"events": [{"field": "practice_partner", "value": "Sven", "quote": "my speaking partner is Sven"}]}

    def extract(text):
        return set(extract_updates([{"role": "user", "text": text}], "2026-01-02", propose,
                                   practice_terms=[term, "at ease"]))

    usage = ("user", "used_expression", term)
    assert extract(statement) == {usage} and not calls
    assert extract(statement + " Actually my speaking partner is Sven.") == {usage, ("user", "practice_partner", "Sven")}
    assert len(calls) == 1
    assert extract(statement + " What does at ease mean?") == {usage} and len(calls) == 2
    assert extract("What does rain check mean?") == set() and len(calls) == 3


def fixture():
    blocks = json.loads((HERE / "dialogues.json").read_text(encoding="utf8"))["blocks"]
    filler = [pair for block in blocks.values() for pair in block]
    pairs = [list(filler[i % len(filler)]) for i in range(120)]
    gold = Counter()
    for i, (name, city) in enumerate(RESIDENTS):
        pairs[1 + 12*i] = ["Where do your friends live these days?", f"{name} lives in {city}."]
        gold[(name.casefold() + "/home_city", city)] += 1
    for i, (term, example) in enumerate(EXPRESSIONS):
        pairs[7 + 12*i] = [f"Try saying ‘{term}’. Can you use it?", f"{example} 这次是我自己造的句。"]
        gold[("user/used_expression/" + term, term)] += 1
    for i, (utterance, key, value) in EVENTS.items():
        pairs[i] = ["最近有什么变化？", utterance]
        gold[(key, value)] += 1
    start = datetime(2026, 1, 2, tzinfo=timezone.utc)
    turns = []
    for pair in pairs:
        for role, text in zip(("assistant", "user"), pair, strict=True):
            turns.append(dict(role=role, text=text, at=(start + timedelta(seconds=15*len(turns))).isoformat()))
    return {"turns": turns}, gold


def exercise(db):
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    headers = {"Authorization": "Bearer " + token}
    body, expected = fixture()
    session = uuid4()
    path = f"/v1/sessions/{session}"
    started = Event()
    calls = 0
    real_ask = ingestion.ask

    def observe(*args):
        nonlocal calls
        calls += 1
        started.set()
        return real_ask(*args)

    with TestClient(app, headers=headers) as reader, TestClient(app, headers=headers) as writer:
        seed = writer.put("/v1/sessions/" + str(uuid4()), json={"turns": [
            {"role": "user", "text": "Ada lives in Rome. Ada is my speaking partner.", "at": "2026-01-01T12:00:00Z"}]})
        seed.raise_for_status()
        assert seed.json()["saved"] == 2

        with patch.object(ingestion, "ask", side_effect=observe), ThreadPoolExecutor(max_workers=1) as pool:
            began = perf_counter()
            future = pool.submit(writer.put, path, json=body)
            assert started.wait(60), "Writer did not reach inference"
            read_at = perf_counter()
            live = reader.post("/v1/recall", json=QUESTION)
            live.raise_for_status()
            read_ms = (perf_counter() - read_at) * 1000
            assert not future.done() and reader.get(path + "/receipt").status_code == 404
            assert live.json()["answer"] == "Rome"
            saved = future.result()
            save_secs = perf_counter() - began
            saved.raise_for_status()
            before_replay = calls
            replay_at = perf_counter()
            replay = writer.put(path, json=body)
            replay_ms = (perf_counter() - replay_at) * 1000
            replay.raise_for_status()
            assert replay.json() == saved.json() and calls == before_replay

        actual = Counter(db.execute("SELECT fact_key,fact_value FROM vela.fact_event WHERE source_session_id=%s", (session,)))
        print(f"240 turns, exact events {sum((actual & expected).values())}/{sum(expected.values())}, "
              f"stored {sum(actual.values())}, real model calls {calls}", flush=True)
        print(f"save {save_secs:.2f}s, concurrent old-state read {read_ms:.1f}ms, replay {replay_ms:.1f}ms", flush=True)
        assert actual == expected, (expected - actual, actual - expected)
        assert saved.json()["saved"] == sum(expected.values())
        assert reader.get(path + "/receipt").json() == saved.json()
        proof = reader.post("/v1/recall", json=QUESTION).json()
        assert [item["value"] for item in proof["evidence"]] == ["Omar", "Lima"] and proof["answer"] == "Lima"


def full_shelf(db):
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    # The entire catalog and one custom expression belonged to the learner
    # before both synthetic calls. Model context still contains at most three.
    terms = [*exam_words(), "put off"]
    with db.cursor() as cursor:
        cursor.executemany("""INSERT INTO vela.vocab_target
                    (term,meaning_zh,phonetic,example_en,selected,self_status,created_at)
                    VALUES (%s,'','','',true,'queued','2025-12-01')""", [(t,) for t in terms])
    db.commit()
    with TestClient(app, headers={"Authorization":"Bearer " + token}) as client:
        client.put("/v1/sessions/" + str(uuid4()), json={"practice_terms":["put off"], "turns":[
            {"role":"user","text":"本来想报名，结果又拖到最后一天。","at":"2025-12-30T12:00:00Z"},
            {"role":"assistant","text":"What made you put it off?","at":"2025-12-30T12:00:12Z"},
        ]}).raise_for_status()
        body, _ = fixture()
        body["turns"][-1]["text"] = "I finally booked the checkup. I kept putting it off."
        sid = str(uuid4())
        start = perf_counter()
        client.put("/v1/sessions/" + sid, json=body).raise_for_status()
        elapsed = perf_counter() - start
        rows = client.get("/v1/vocab/targets/put off/examples").json()["items"]
        current = [(r["kind"],r["sentence"]) for r in rows if r["session_id"] == sid]
        all_clips = db.execute("SELECT count(*) FROM vela.vocab_example WHERE session_id=%s", (sid,)).fetchone()[0]
        observed = db.execute("SELECT count(*) FROM vela.vocab_practice WHERE session_id=%s", (sid,)).fetchone()[0]
        print(f"{len(terms)} terms, {len(body['turns'])} turns, save {elapsed:.2f}s; "
              f"{observed} observed terms, {all_clips} retained excerpts, prior expression {current}", flush=True)
        assert all_clips == 8 and observed > all_clips
        assert current == [("user_first","I kept putting it off.")]


if __name__ == "__main__":
    check_expression_routing()
    run(full_shelf if "--full-shelf" in sys.argv else exercise)
