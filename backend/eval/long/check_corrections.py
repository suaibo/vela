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
        assert put(8, "About the person living in Delft, I meant Inez.") == 0
        for day, lines, place, new_owner, expected in [
            (9, ["Milo lives in Bath.", "About the person living in Bath, I meant Mila."], "Bath", "Mila", 3),
            (10, ["Pia lives in Bern. Cleo lives in Bern.", "刚才说住在 Bern 的那个人，我指的是 Pat。"], "unknown", "Pat", 2),
        ]:
            body = {"turns": [{"role": "user", "at": (at + timedelta(days=day, minutes=i)).isoformat(), "text": line}
                              for i, line in enumerate(lines)]}
            resp = client.put(f"/v1/sessions/{uuid4()}", json=body)
            resp.raise_for_status()
            assert resp.json()["saved"] == expected and city(day + 1, new_owner) == place
        assert city(11, "Milo") == "unknown" and city(11, "Cleo") == "Bern"
        # Newer durable history wins over an old preview, and assistant speech
        # cannot overwrite either source. A later user update is ephemeral.
        def peek(day, role, text):
            resp = client.post("/v1/recall", json={"question":"Iris现在住在哪儿？", "current_residences":[
                {"at":(at+timedelta(days=day)).isoformat(), "role":role, "text":text}]})
            resp.raise_for_status()
            return resp.json()
        assert peek(5, "user", "Iris lives in Nice.")["answer"] == "Delft"
        assert peek(12, "assistant", "Iris lives in Nice.")["answer"] == "Delft"
        live = peek(12, "user", "Iris lives in Nice.")
        assert live["answer"] == "Nice" and live["evidence"][0]["source"] == "current_call"
        assert city(13, "Iris") == "Delft"
        # A name-only partner correction cannot attach another call's city
        # to the partner just because the proposed name happens to match.
        turns = []
        path = f"/v1/sessions/{uuid4()}"
        def append(role, text):
            when = at + timedelta(days=14, minutes=len(turns))
            turns.append({"role": role, "text": text, "at": when.isoformat()})
        append("user", "Lars is my speaking partner.")
        for text in ("I got one of those names wrong.", "Lars.", "His name is Iris."):
            append("user", text)
            reply = client.post("/v1/clarification", json={"turns": turns})
            reply.raise_for_status()
            if reply.json()["message"]:
                append("assistant", reply.json()["message"])
        query = {"question": "Where does my current speaking partner live?"}
        assert "keep the original name" in turns[-1]["text"]
        before = client.post("/v1/recall", json={**query, "current_residences": turns}).json()
        assert before["status"] == "unknown" and [e["value"] for e in before["evidence"]] == ["Lars"]
        result = client.put(path, json={"turns": turns})
        result.raise_for_status()
        assert result.json()["saved"] == 1 and city(15, "Iris") == "Delft"
        after = client.post("/v1/recall", json=query).json()
        assert after["status"] == "unknown" and [e["value"] for e in after["evidence"]] == ["Lars"]
        print("PASS cross-session correction, historical state, retry, speaker, uncertainty, conflicting destination")


if __name__ == "__main__":
    run(check)
