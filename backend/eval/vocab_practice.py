"""Check word evidence through actual session saves and an isolated PostgreSQL database."""
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
from uuid import uuid4
from unittest.mock import patch

from fastapi.testclient import TestClient
from hybrid import ROOT, run
from memory.api import app


def check(db):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        for term in ("sustain","adapt","address","delay"):
            client.put("/v1/vocab/targets/" + term, json={}).raise_for_status()
        at = datetime.now(timezone.utc)
        cases = [
            ([("assistant","We can sustain this pace."), ("user","可以呀。")], (1,0,0,0)),
            ([("user","这里 sustain 是什么意思？")], (0,1,0,0)),
            ([("assistant","We can sustain this pace."), ("user","We can sustain this pace.")], (1,0,1,0)),
            ([("assistant","Try saying 'We can sustain this pace'."), ("user","We can sustain this pace.")], (1,0,1,0)),
            ([("user","I sustained my pace through the last mile.")], (0,0,0,1)),
            ([("user","We need sustainability in our office.")], (0,0,0,0)),
            ([("user","She said ‘we can sustain this pace’.")], (0,0,0,0)),
            ([("assistant","Can we sustain this?"), ("user","sustain")], (1,0,1,0)),
            ([("user","How can we sustain our daily practice?"), ("user","We can sustain this habit.")], (0,0,0,1)),
            ([("user","I do not know how to use sustain.")], (0,0,0,0)),
        ]
        for i, (lines, flags) in enumerate(cases):
            sid = str(uuid4())
            payload = {"practice_terms":["Sustain","sustain"], "turns":[
                {"role":role,"text":line,"at":(at + timedelta(seconds=3*i+j)).isoformat()} for j,(role,line) in enumerate(lines)]}
            path = "/v1/sessions/" + sid
            response = client.put(path, json=payload)
            response.raise_for_status()
            assert client.put(path, json=payload).json() == response.json()
            last = client.get("/v1/vocab/targets/sustain/practice").json()["items"][0]
            assert last["session_id"] == sid
            assert tuple(last[k] for k in ("assistant_mentioned","asked_meaning","repeated","used_in_sentence")) == flags, (i,last)
        row = next(r for r in client.get("/v1/vocab/targets").json()["items"] if r["term"] == "sustain")
        assert [row[k] for k in ("planned_sessions","assistant_sessions","asked_sessions","repeated_sessions","used_sessions")] == [10,4,1,3,2]
        assert row["self_status"] == "queued"
        assert {r["term"] for r in client.get("/v1/vocab/plan").json()["items"]} == {"adapt","address","delay"}
        sid = uuid4()
        with patch("memory.ingestion.record_practice", side_effect=RuntimeError("forced exercise failure")):
            with TestClient(app, headers=client.headers, raise_server_exceptions=False) as failed:
                assert failed.put("/v1/sessions/" + str(sid), json=payload).status_code == 500
        assert client.get(f"/v1/sessions/{sid}/receipt").status_code == 404
        assert db.execute("SELECT count(*) FROM vela.vocab_practice").fetchone() == (10,)
        client.delete("/v1/vocab/targets/sustain").raise_for_status()
        assert db.execute("SELECT count(*) FROM vela.vocab_practice").fetchone() == (0,)
        assert client.get("/v1/vocab/targets/sustain/practice").status_code == 404
        print("PASS: 10/10 bilingual practice cases, role, echo, inflection, meaning, replay, rotation, rollback and removal")


if __name__ == "__main__":
    run(check)
