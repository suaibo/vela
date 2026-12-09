"""Submit a valid maximum-length user turn against the real 4K local extraction model."""
from datetime import datetime, timezone
import os
from pathlib import Path
from secrets import token_urlsafe
import sys
from unittest.mock import patch
from uuid import uuid4

from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from hybrid import ROOT, run
from memory import ingestion
from memory.api import app
from memory.limits import OutputTokenLimit


def exercise(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    beginning = "Mae is my current speaking partner. "
    ending = "。Mae lives in Lima."
    padding = "回到那天沿途的花园看看"
    size = 12000 - len(beginning) - len(ending)
    text = beginning + (padding * (size // len(padding) + 1))[:size] + ending
    assert len(text) == 12000
    body = {"turns": [{"role": "user", "text": text, "at": datetime.now(timezone.utc).isoformat()}]}
    with TestClient(app, headers={"Authorization": "Bearer " + token}, raise_server_exceptions=False) as client:
        with patch.object(ingestion, "ask", wraps=ingestion.ask) as ask:
            response = client.put("/v1/sessions/" + str(uuid4()), json=body)
            sizes = [len(call.args[1].encode()) for call in ask.call_args_list]
            print("user turn chars / status / proposal input bytes:", len(text), response.status_code, sizes)
            assert response.status_code == 200 and response.json() == {"saved": 2}
            assert sizes and max(sizes) <= 2048
        proof = client.post("/v1/recall", json={"question": "我现在的口语搭档住哪儿？"}).json()
        assert proof["answer"] == "Lima" and len(proof["evidence"]) == 2
        assert db.execute("SELECT count(*) FROM vela.session_receipt").fetchone() == (1,)
        body["turns"][0].update(text="I might " + "mention my speaking partner " * 300 + "someday.")
        limited = {"saved": 0, "limited_turns": 1, "limited_turn_indices": [0]}
        with patch.object(ingestion, "ask", side_effect=AssertionError("truncated clause sent to model")):
            assert client.put("/v1/sessions/" + str(uuid4()), json=body).json() == limited
        # A model token-limit reply cannot invalidate the independently grounded name and city.
        body["turns"][0].update(text="Tara is my speaking partner. Tara lives in Cork.",
                                at=datetime.now(timezone.utc).isoformat())
        path = "/v1/sessions/" + str(uuid4())
        with patch.object(ingestion, "ask", side_effect=OutputTokenLimit("synthetic limit")):
            limited["saved"] = 2
            assert client.put(path, json=body).json() == limited
            assert client.put(path, json=body).json() == limited
            assert client.get(path + "/receipt").json() == limited
        assert client.post("/v1/recall", json={"question": "我现在的口语搭档住哪儿？"}).json()["answer"] == "Cork"


if __name__ == "__main__":
    run(exercise)
