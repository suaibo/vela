"""Upgrade a populated v7 database and verify old and new receipts through the API."""
from hashlib import sha256
import json
import os
from secrets import token_urlsafe
from unittest.mock import patch
from uuid import uuid4

from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory import api, migrate
from memory.postgres import write_fact


def create_v7():
    old = [p for p in migrate.migration_files() if p.name <= "007_extraction_coverage.sql"]
    assert len(old) == 7
    with patch.object(migrate, "migration_files", return_value=old):
        migrate.migrate()


def check(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    sid, event = uuid4(), uuid4()
    path = f"/v1/sessions/{sid}"
    assert db.execute("SELECT count(*) FROM vela_migration").fetchone() == (7,)
    assert db.execute("""SELECT count(*) FROM information_schema.columns WHERE table_schema='vela'
                         AND table_name='session_receipt' AND column_name='submission_digest'""").fetchone() == (0,)
    start, end = "2026-01-01T10:00:00Z", "2026-01-01T10:00:15Z"
    body = {"turns": [{"role":"user","text":"Tara lives in Cork.","at":start},
                      {"role":"user","text":"My speaking partner had a question.","at":end}], "practice_terms":[]}
    old_hash = sha256(json.dumps(body, ensure_ascii=False, separators=(",", ":")).encode()).digest()
    write_fact(db, event, sid, "Tara", "home_city", "Cork", start, [1.0] + [0.0]*383)
    db.execute("""INSERT INTO vela.session_receipt
                  (session_id,request_hash,saved,started_at,ended_at,user_turns,limited_indices)
                  VALUES (%s,%s,1,%s,%s,2,'{1}')""", (sid, old_hash, start, end))
    db.commit()

    migrate.migrate()
    migrate.migrate()
    assert db.execute("SELECT count(*) FROM vela_migration").fetchone() == (len(migrate.migration_files()),)
    assert db.execute("""SELECT request_hash,submission_digest,limited_indices FROM vela.session_receipt
                         WHERE session_id=%s""", (sid,)).fetchone() == (old_hash, None, [1])
    with TestClient(api.app, headers={"Authorization": "Bearer " + token}) as client:
        old = client.get(path + "/receipt")
        assert old.json() == {"saved": 1, "limited_turns": 1, "limited_turn_indices": [1]}
        assert "Vela-Submission-SHA256" not in old.headers
        assert client.put(path, json=body).json() == old.json()
        assert client.put(path, json=dict(body, practice_terms=["rain check"])).status_code == 409
        answer = client.post("/v1/recall", json={"question": "Where does Tara live?"}).json()
        assert answer["answer"] == "Cork" and answer["evidence"][0]["source_session"] == str(sid)
        new = f"/v1/sessions/{uuid4()}"
        fresh = {"turns": [{"role":"user", "text":"Lena lives in Bonn.", "at":end}]}
        request = client.build_request("PUT", new, json=fresh)
        assert client.send(request).json() == {"saved": 1}
        assert client.get(new + "/receipt").headers["Vela-Submission-SHA256"] == sha256(request.content).hexdigest()
    assert db.execute("""SELECT (SELECT count(*) FROM vela.fact_event),
                                (SELECT count(*) FROM vela.fact_embedding),
                                (SELECT count(*) FROM vela.session_receipt)""").fetchone() == (2, 2, 2)
    print("PASS: populated v7 -> current twice, old partial receipt replay and conflict, source, vectors, new byte proof")


if __name__ == "__main__":
    with patch("hybrid.migrate", side_effect=create_v7):
        run(check)
