"""Replay text through the service writer, query historical cutoffs, and time a synthetic hour."""
from collections import Counter
from datetime import timedelta
import json
import os
from secrets import token_urlsafe
from time import perf_counter
from unittest.mock import patch
from uuid import uuid4

from fastapi.testclient import TestClient

from hybrid import ROOT, load, run, stamp
from memory.api import app, recall_at
from memory.inference import ask
from memory.postgres import fact_key


def evaluate(db):
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client, patch(
        "memory.ingestion.ask", wraps=ask
    ) as calls:
        sessions = {}
        for sid, day, dialogue in load("sessions.json"):
            turns = []
            for idx, line in enumerate(dialogue.splitlines()):
                who, text = line.split(": ", 1)
                turns.append({"role": "user" if who == "User" else "assistant", "text": text,
                              "at": (stamp(day) + timedelta(seconds=idx)).isoformat()})
            session = uuid4()
            sessions[session] = sid
            response = client.put(f"/v1/sessions/{session}", json={"turns": turns})
            response.raise_for_status()
        expected = Counter((sid, fact_key(w, f, v), v) for sid, w, f, v in load("labels.json"))
        # The frozen labels count changes. A repeat confirmation remains an
        # observation in production so an out-of-order correction cannot erase it.
        observations = db.execute("SELECT count(*) FROM vela.fact_event").fetchone()[0]
        actual = Counter((sessions[s], k, v) for s, k, v in db.execute("""
            SELECT source_session_id, fact_key, fact_value FROM (
                SELECT *, lag(fact_value) OVER w AS previous, row_number() OVER w AS n
                FROM vela.fact_event WINDOW w AS (PARTITION BY fact_key ORDER BY effective_at)
            ) history WHERE n = 1 OR previous IS DISTINCT FROM fact_value"""))
        print("stored observations (including confirmations):", observations)
        print("original extraction matched/predicted/gold, LLM calls:", sum((expected & actual).values()),
              sum(actual.values()), sum(expected.values()), calls.call_count, flush=True)
        if actual != expected:
            print("missing:", expected - actual, "extra:", actual - expected)
        correct = 0
        for qid, day, question, expected_answer, _ in load("questions.json"):
            result = recall_at(db, question, stamp(day).replace(hour=23))
            answer = result["answer"] or "unknown"
            if result["status"] == "candidates":
                answer = ask("Answer using only the supplied facts. Return the exact value as written, "
                             "or unknown if the subject or relation is unsupported. Follow a chain only "
                             "when every link is present. Do not guess.",
                             json.dumps({"question": question, "facts": result["evidence"]}, ensure_ascii=False),
                             {"type": "object", "properties": {"answer": {"type": "string"}},
                              "required": ["answer"], "additionalProperties": False})["answer"]
            correct += answer.casefold() == expected_answer.casefold()
            print(qid, result["status"], answer, flush=True)
        print("local answers", correct, "/ 12")
        matched = predicted = gold = passed = 0
        for index, (label, text, target) in enumerate(load("transfer.json")):
            session = uuid4()
            when = stamp("2027-04-01") + timedelta(minutes=index)
            response = client.put(f"/v1/sessions/{session}", json={"turns": [
                {"role": "user", "text": text, "at": when.isoformat()}]})
            response.raise_for_status()
            rows = db.execute("SELECT fact_key,fact_value FROM vela.fact_event WHERE source_session_id=%s",
                              (session,)).fetchall()
            observed = Counter((k, v.casefold() if v else v) for k, v in rows)
            wanted = Counter((fact_key(w, f, v), v.casefold() if v else v) for w, f, v in target)
            if observed != wanted:
                print("transfer mismatch:", label, flush=True)
            matched += sum((observed & wanted).values())
            predicted += len(rows)
            gold += len(target)
            passed += observed == wanted
        print("transfer exact/14, matched/predicted/gold:", passed, matched, predicted, gold)
        turns = [{"role": "assistant" if i % 2 else "user", "text": "Let's keep going.",
                  "at": (stamp("2027-01-01") + timedelta(seconds=i * 15)).isoformat()} for i in range(240)]
        turns[4]["text"] = "Mae is my new speaking partner."
        turns[238]["text"] = "Mae lives in Lima."
        calls.reset_mock()
        start = perf_counter()
        response = client.put(f"/v1/sessions/{uuid4()}", json={"turns": turns})
        response.raise_for_status()
        assert response.json()["saved"] == 2 and calls.call_count == 1
        print("synthetic hour, saved, LLM calls, wall seconds:", 2, calls.call_count, round(perf_counter() - start, 2))
        assert expected == actual and correct == 12 and (passed, matched, predicted, gold) == (14, 10, 10, 10)


if __name__ == "__main__":
    run(evaluate)
