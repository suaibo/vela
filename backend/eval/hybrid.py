"""Paired retrieval evaluation using the frozen mixed-language facts and queries."""
import json
import os
import sys
from datetime import datetime, time, timezone
from pathlib import Path
from uuid import uuid4

import psycopg
from psycopg import sql

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))
from memory.inference import TextEncoder
from memory.migrate import migrate
from memory.postgres import fact_key, nearest, structured_answer, write_fact
from memory.retrieval import hybrid


def load(name):
    return json.loads((ROOT / "backend/eval/mixed" / name).read_text(encoding="utf8"))


def stamp(day):
    return datetime.combine(datetime.fromisoformat(day).date(), time.min, timezone.utc)


def evaluate(db):
    encoder = TextEncoder(ROOT / ".bench-env")
    data = load("sessions.json")
    dates = {sid: stamp(day) for sid, day, _ in data}
    sources = {sid: uuid4() for sid in dates}
    labels = load("labels.json")
    for sid, owner, field, value in load("predicted-postgres-v2.json"):
        v = encoder.encode(f"passage: {owner} | {field.replace('_', ' ')} | {value}") if value else None
        write_fact(db, uuid4(), sources[sid], owner, field, value, dates[sid], v)
    tallies = [0, 0, 0]
    count = 0
    for qid, day, question, _, indices in load("questions.json"):
        if not indices:
            continue
        count += 1
        required = {(str(sources[sid]), fact_key(owner, field, value), value)
                    for sid, owner, field, value in (labels[i] for i in indices)}
        at = stamp(day).replace(hour=23)
        vector = encoder.encode("query: " + question)
        old = {(str(s), k, v) for s, k, v in nearest(db, vector, at)}
        ranked = hybrid(db, question, vector, at)
        new = {(r["source_session"], r["key"], r["value"]) for r in ranked}
        resolved = structured_answer(db, question, at)
        served = {(str(s), k, v) for s, k, v in resolved[1]} if resolved else new
        passed = [int(required <= found) for found in (old, new, served)]
        tallies = [a + b for a, b in zip(tallies, passed)]
        print(qid, passed)
    print("all required sources in top 3: vector / hybrid / production", tallies, "of", count)
    assert tallies[2] == count
    for question in ("How heavy is a neutron star?", "火山熔岩的温度有多高？", "How do I bake sourdough?"):
        at = max(dates.values())
        ranked = hybrid(db, question, encoder.encode("query: " + question), at)
        print("unrelated:", question, [(r["key"], round(r["scores"]["cosine"], 3)) for r in ranked])
        assert not ranked


def run(evaluation=evaluate):
    base = "postgresql://postgres@127.0.0.1:56438/"
    name = "vela_rank_test_" + uuid4().hex
    with psycopg.connect(base + "postgres", autocommit=True) as admin:
        admin.execute(sql.SQL("CREATE DATABASE {}").format(sql.Identifier(name)))
        try:
            os.environ["VELA_DATABASE_URL"] = base + name
            migrate()
            with psycopg.connect(base + name) as db:
                evaluation(db)
        finally:
            admin.execute(sql.SQL("DROP DATABASE {}").format(sql.Identifier(name)))


if __name__ == "__main__":
    run()
