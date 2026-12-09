"""Verify rollback, concurrent replay and lost acknowledgement against real PostgreSQL."""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from hashlib import sha256
import json
import os
from secrets import token_urlsafe
from threading import Barrier, Event
from unittest.mock import patch
from uuid import uuid4

import psycopg
from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory import api, ingestion
from memory.extraction import extract_updates
from memory.postgres import lock_timeline
from vocab_examples import CASES as WORDING_CASES


def exercise(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    path = "/v1/sessions/" + str(uuid4())
    stamp = datetime.now(timezone.utc).isoformat()
    body = {"turns": [
        {"role": "assistant", "text": "Try saying 'at ease'.", "at": stamp},
        {"role": "user", "text": "Mae lives in Lima. Nina lives in Bern.", "at": stamp},
    ]}

    def counts():
        return db.execute("""SELECT (SELECT count(*) FROM vela.fact_event),
            (SELECT count(*) FROM vela.fact_embedding), (SELECT count(*) FROM vela.taught_term),
            (SELECT count(*) FROM vela.session_receipt)""").fetchone()

    headers = {"Authorization": "Bearer " + token}
    with TestClient(api.app, headers=headers, raise_server_exceptions=False) as client:
        def interrupted(*args):
            # The first fact, embedding and earlier teaching cue are already in the transaction.
            original(*args)
            raise psycopg.OperationalError("simulated interruption")

        original = ingestion.write_fact
        with patch.object(ingestion, "write_fact", side_effect=interrupted) as failed:
            response = client.put(path, json=body)
            assert failed.call_count == 1 and counts() == (0, 0, 0, 0)
            print("rollback after partial write:", response.status_code, counts())
            assert response.status_code == 503

        assert client.get(path + "/receipt").status_code == 404
        gate = Barrier(3)

        def submit(_):
            with TestClient(api.app, headers=headers) as connection:
                gate.wait(timeout=10)
                response = connection.put(path, json=body)
                response.raise_for_status()
                return response.json()

        with ThreadPoolExecutor(max_workers=3) as pool:
            assert list(pool.map(submit, range(3))) == [{"saved": 2}] * 3
        assert counts() == (2, 2, 1, 1)
        # Caller lost the success reply. A separate request uses the committed receipt.
        receipt = client.get(path + "/receipt")
        assert receipt.json() == {"saved": 2}
        original_digest = sha256(client.build_request("PUT", path, json=body).content).hexdigest()
        assert receipt.headers["Vela-Submission-SHA256"] == original_digest
        unauthorized = client.get(path + "/receipt", headers={"Authorization": ""})
        assert unauthorized.status_code == 401 and "Vela-Submission-SHA256" not in unauthorized.headers
        # A differently formatted but semantically equal delivery is still idempotent.
        reformatted = json.dumps(body, indent=2).encode()
        assert sha256(reformatted).hexdigest() != original_digest
        assert client.put(path, content=reformatted, headers={"Content-Type": "application/json"}).json() == receipt.json()
        assert client.get(path + "/receipt").headers["Vela-Submission-SHA256"] == original_digest
        with patch.object(ingestion, "encoder", side_effect=AssertionError("replay ran inference")):
            assert client.put(path, json=body).json() == {"saved": 2}
            changed = dict(body, practice_terms=["at ease"])
            assert client.put(path, json=changed).status_code == 409
        assert counts() == (2, 2, 1, 1)
        print("three concurrent requests, lost acknowledgement, changed input:", counts())

        # A different call is still extracting. Only requests that need to
        # write may wait for its lock. Enforce a short deadline on the probe.
        with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as busy:
            lock_timeline(busy)
            dsn = psycopg.conninfo.make_conninfo(os.environ["VELA_DATABASE_URL"],
                                                 options="-c lock_timeout=350ms")
            with patch.dict(os.environ, VELA_DATABASE_URL=dsn):
                receipt = client.get(path + "/receipt")
                repeated = client.put(path, json=body)
                different = client.put(path, json=changed)
                print("receipt / identical replay / changed replay during another writer:",
                      receipt.status_code, repeated.status_code, different.status_code)
                assert receipt.status_code == repeated.status_code == 200
                assert repeated.json() == receipt.json() == {"saved": 2}
                assert different.status_code == 409
        assert counts() == (2, 2, 1, 1)

        # Pre-migration receipts have no byte-level proof; canonical replay still works.
        db.execute("UPDATE vela.session_receipt SET submission_digest=NULL")
        db.commit()
        legacy = client.get(path + "/receipt")
        assert legacy.json() == {"saved": 2} and "Vela-Submission-SHA256" not in legacy.headers
        assert client.put(path, json=body).json() == legacy.json()


def expression_case_check(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    start = datetime.now(timezone.utc) - timedelta(days=1)
    session = uuid4()
    path = "/v1/sessions/" + str(session)
    sentence = "Can we take a rain check on dinner? 这次是我自己造的句。"
    body = {"practice_terms": ["Rain Check", "RAIN CHECK", "Rain Check"], "turns": [
        {"role": "assistant", "text": "Try saying ‘rain check’.", "at": start.isoformat()},
        {"role": "user", "text": "Rita lives in York. " + sentence, "at": (start + timedelta(minutes=1)).isoformat()},
    ]}
    with TestClient(api.app, headers={"Authorization": "Bearer " + token}, raise_server_exceptions=False) as client:
        response = client.put(path, json=body)
        counts = db.execute("SELECT (SELECT count(*) FROM vela.fact_event), (SELECT count(*) FROM vela.fact_embedding), "
                            "(SELECT count(*) FROM vela.taught_term), (SELECT count(*) FROM vela.session_receipt)").fetchone()
        print("mixed-case deck + taught term: HTTP, facts/vectors/terms/receipts:", response.status_code, counts)
        assert response.status_code == 200 and response.json() == {"saved": 2} and counts == (2, 2, 1, 1)
        assert client.put(path, json=body).json() == client.get(path + "/receipt").json() == response.json()
        second = uuid4()
        second_body = {"turns": [{"role": "user", "text": sentence.upper(), "at": (start + timedelta(hours=1)).isoformat()}],
                       "practice_terms": ["rain check"]}
        assert client.put("/v1/sessions/" + str(second), json=second_body).json() == {"saved": 1}
        history = db.execute("SELECT source_session_id, fact_key, lower(fact_value) FROM vela.fact_event "
                             "WHERE fact_key LIKE 'user/used_expression/%' ORDER BY effective_at").fetchall()
        assert history == [(sid, "user/used_expression/rain check", "rain check") for sid in (session, second)]
        assert client.post("/v1/recall", json={"question": "Where does Rita live?"}).json()["answer"] == "York"

    # A model proposing a different casing must not add a second observation either.
    def propose(*_):
        return {"events": [{"field": "used_expression", "value": "Rain Check", "quote": "take a rain check on dinner"}]}
    updates = extract_updates([{"role": "user", "text": sentence + " My database class was fun."}],
                              start.date().isoformat(), propose, practice_terms=["rain check"])
    assert len(updates) == 1 and updates[0][1:] == ("used_expression", "rain check")


def vocabulary_recovery(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    headers = {"Authorization": "Bearer " + token}
    registration, checkup = map(str, (uuid4(), uuid4()))
    start = datetime.now(timezone.utc) - timedelta(days=3)
    target = "/v1/vocab/targets/put off"
    lookup = "/v1/sessions/receipts"

    def build_body(case, time):
        _, planned, lines, _ = case
        return {"practice_terms": ["put off"] if planned else [], "turns": [
            {"role": role, "text": text, "at": (time + timedelta(seconds=i)).isoformat()}
            for i, (role, text) in enumerate(lines)]}

    with TestClient(api.app, headers=headers) as reader:
        reader.put(target, json={}).raise_for_status()
        db.execute("UPDATE vela.vocab_target SET created_at=%s WHERE term='put off'", (start - timedelta(days=1),))
        db.commit()
        expected = {}
        originals = set()

        def send(session, body):
            with TestClient(api.app, headers=headers) as writer:
                request = writer.build_request("PUT", "/v1/sessions/" + session, json=body)
                response = writer.send(request)
                return response, sha256(request.content).hexdigest()

        def observe():
            response = reader.post(lookup, json={"sessions": [registration, checkup]})
            response.raise_for_status()
            assert response.headers["cache-control"] == "no-store"
            assert {r["session"]: r for r in response.json()["items"]} == expected
            examples = reader.get(target + "/examples")
            examples.raise_for_status()
            rows = [(r["session_id"], r["kind"], r["sentence"]) for r in examples.json()["items"]]
            assert len(rows) == len(originals) and set(rows) == originals

        def accept(session, case, response, digest):
            response.raise_for_status()
            expected[session] = {"session": session, "saved": response.json()["saved"],
                                 "digest": digest, "limited_turns": response.json().get("limited_turns", 0)}
            originals.update((session, kind, sentence) for kind, sentence in case[3])

        accept(registration, WORDING_CASES[0], *send(registration, build_body(WORDING_CASES[0], start)))
        observe()
        later_body = build_body(WORDING_CASES[1], start + timedelta(days=2))
        staged, release = Event(), Event()
        original = ingestion.record_borrowed

        def interrupt_before_commit(*args):
            original(*args)
            staged.set()
            if not release.wait(10):
                raise AssertionError("Timed out waiting for the independent read")
            raise psycopg.OperationalError("synthetic loss before commit")

        with patch.object(ingestion, "record_borrowed", side_effect=interrupt_before_commit):
            with ThreadPoolExecutor(max_workers=1) as pool:
                pending = pool.submit(send, checkup, later_body)
                try:
                    assert staged.wait(15), "The vocabulary write did not reach the end of its transaction"
                    observe()
                finally:
                    release.set()
                assert pending.result()[0].status_code == 503
        observe()
        accept(checkup, WORDING_CASES[1], *send(checkup, later_body))
        observe()
        send(checkup, later_body)[0].raise_for_status()
        observe()
        assert reader.post(lookup, json={"sessions": [checkup]}, headers={"Authorization": ""}).status_code == 401
        for ids in ([], [checkup] * 65):
            assert reader.post(lookup, json={"sessions": ids}).status_code == 422
        db.execute("UPDATE vela.session_receipt SET submission_digest=NULL WHERE session_id=%s", (registration,))
        db.commit()
        del expected[registration]
        observe()
        print("PASS: put off excerpts and receipts before commit, after rollback, retry, replay and legacy digest")


if __name__ == "__main__":
    run(exercise)
    run(expression_case_check)
    run(vocabulary_recovery)
