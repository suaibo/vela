"""Exercise temporal guards through the service writer across separate calls."""
from datetime import timedelta
import os
from secrets import token_urlsafe
import sys
from pathlib import Path
from uuid import uuid4

from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from hybrid import ROOT, run, stamp
from memory.api import app, recall_at


def check(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    at = stamp("2026-01-01")
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        def put(day, text, role="user"):
            sid = uuid4()
            body = {"turns":[{"role":role, "text":text, "at":(at + timedelta(days=day)).isoformat()}]}
            resp = client.put(f"/v1/sessions/{sid}", json=body)
            resp.raise_for_status()
            assert client.put(f"/v1/sessions/{sid}", json=body).json() == resp.json()
            return resp.json()["saved"]

        def city(day, name):
            return recall_at(db, f"Where does {name} live?", at + timedelta(days=day))["answer"]

        assert put(0, "Adele lives in Naples. Adele is my new speaking partner.") == 2
        assert put(1, "Correction: it was Ada, not Adele, who lives in Naples.", "assistant") == 0
        assert put(2, "If it was Ada, not Adele, who lives in Naples, we could visit.") == 0
        assert put(3, "It was Ada, not Adele, who lives in Prague.") == 0
        assert put(4, "It was Ada, not Adele, who lives in Naples.") == 2
        assert city(3, "Adele") == "Naples" and city(4, "Adele") == "unknown" and city(4, "Ada") == "Naples"
        assert recall_at(db, "Where does my current speaking partner live?", at + timedelta(days=4))["answer"] == "unknown"
        assert put(5, "It was Ada, not Adele, who lives in Naples.") == 0
        assert put(6, "Iris lives in Delft.") == 1
        assert put(7, "It was Iris, not Ada, who lives in Naples.") == 0
        assert city(7, "Iris") == "Delft" and city(7, "Ada") == "Naples"
        print("PASS cross-session correction, historical state, retry, speaker, uncertainty, conflicting destination")


if __name__ == "__main__":
    run(check)
