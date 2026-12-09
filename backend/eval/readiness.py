"""Probe real dependencies and independent failure modes in a disposable database."""
import os
from pathlib import Path
from secrets import token_urlsafe
from tempfile import TemporaryDirectory
from unittest.mock import patch

from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory import api, inference


def exercise(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    with TestClient(api.app) as client:
        assert client.get("/v1/ready").status_code == 401
        client.headers["Authorization"] = "Bearer " + token

        def check(*missing):
            result = client.get("/v1/ready")
            assert result.status_code == (503 if missing else 200)
            assert result.json() == {k: k not in missing for k in ("database", "extraction", "embedding")}

        check()
        with patch.object(inference, "MODEL_URL", "http://127.0.0.1:1"):
            check("extraction")
        with TemporaryDirectory() as empty, patch.dict(os.environ, VELA_MODELS=str(Path(empty))):
            api.encoder.cache_clear()
            check("embedding")
        with patch.dict(os.environ, VELA_DATABASE_URL="postgresql://localhost:1/postgres"):
            check("database")
        with db.transaction():
            db.execute("DELETE FROM vela_migration WHERE name='001_memory.sql'")
        check("database")
        with db.transaction():
            db.execute("INSERT INTO vela_migration VALUES ('001_memory.sql')")
        check()
        # Simulate a declared migration whose objects were damaged afterwards.
        statuses = []
        for table in ("vocab_example", "vocab_borrow"):
            with db.transaction():
                db.execute(f"ALTER TABLE vela.{table} RENAME TO unavailable_vocab_fixture")
            statuses.append(client.get("/v1/ready").status_code)
            with db.transaction():
                db.execute(f"ALTER TABLE vela.unavailable_vocab_fixture RENAME TO {table}")
            check()
        print("Unavailable example and offer tables:", statuses)
        assert statuses == [503, 503]
        assert db.execute("SELECT count(*) FROM vela.session_receipt").fetchone() == (0,)
        assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone() == (0,)
    print("PASS: authorization, ready, offline model, missing encoder, offline DB, incomplete schema, recovery")


if __name__ == "__main__":
    run(exercise)
