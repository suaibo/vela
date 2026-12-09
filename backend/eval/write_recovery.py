"""Verify rollback, concurrent replay and lost acknowledgement against real PostgreSQL."""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
import os
from secrets import token_urlsafe
from threading import Barrier
from unittest.mock import patch
from uuid import uuid4

import psycopg
from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory import api, ingestion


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
        assert client.get(path + "/receipt").json() == {"saved": 2}
        assert client.get(path + "/receipt", headers={"Authorization": ""}).status_code == 401
        with patch.object(ingestion, "encoder", side_effect=AssertionError("replay ran inference")):
            assert client.put(path, json=body).json() == {"saved": 2}
            changed = dict(body, practice_terms=["at ease"])
            assert client.put(path, json=changed).status_code == 409
        assert counts() == (2, 2, 1, 1)
        print("three concurrent requests, lost acknowledgement, changed input:", counts())


if __name__ == "__main__":
    run(exercise)
