"""A diagnostic line must not retain caller-controlled URL parameters, content or credentials."""
import io
import json
import logging
import os
from unittest.mock import patch

from fastapi.testclient import TestClient
from hybrid import run
from memory.api import app


def check(db):
    os.environ["VELA_MEMORY_TOKEN"] = "fixture-owner"
    logger = logging.getLogger("vela.request")
    buffer = io.StringIO()
    sink = logging.StreamHandler(buffer)
    logger.addHandler(sink)
    try:
        with TestClient(app) as client:
            path = "/v1/vocab/targets/private-word/examples?q=private-query"
            response = client.get(path, headers={"Authorization": "Bearer private-token"})
            assert response.status_code == 401
            client.get("/private-unmatched-path")
            with patch("memory.api.dependencies", return_value={"database":False}):
                response = client.get("/v1/ready", headers={"Authorization":"Bearer fixture-owner"})
                assert response.status_code == 503
        rows = [json.loads(line) for line in buffer.getvalue().splitlines()]
        assert [r["status"] for r in rows] == [401, 404, 503], rows
        assert [r["route"] for r in rows] == ["/v1/vocab/targets/{word}/examples", "unmatched", "/v1/ready"]
        assert all(set(r) == {"method","route","status","latency_ms"} and r["latency_ms"] >= 0 for r in rows)
        assert "private-" not in buffer.getvalue() and "fixture-owner" not in buffer.getvalue()
        print("PASS: authentication failure, unknown route, dependency failure; only template and numeric metadata")
    finally:
        logger.removeHandler(sink)


if __name__ == "__main__":
    run(check)
