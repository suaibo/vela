"""Exercise the HTTP application with real local inference and a disposable DB."""
from datetime import datetime, timedelta, timezone
import os
from pathlib import Path
from secrets import token_urlsafe
import sys
from uuid import uuid4

import psycopg
from psycopg import sql
from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from memory.api import app
from memory.migrate import migrate


def run():
    base = "postgresql://postgres@127.0.0.1:56438/"
    name = "vela_test_" + uuid4().hex
    token = token_urlsafe()
    os.environ.update(VELA_DATABASE_URL=base + name, VELA_MEMORY_TOKEN=token,
                      VELA_MODELS=str(Path(".bench-env").resolve()))
    with psycopg.connect(base + "postgres", autocommit=True) as admin:
        admin.execute(sql.SQL("CREATE DATABASE {}").format(sql.Identifier(name)))
        try:
            migrate()
            migrate()
            with TestClient(app) as client:
                assert client.post("/v1/recall", json={"question": "Where?"}).status_code == 401
                client.headers["Authorization"] = "Bearer " + token
                at = datetime.now(timezone.utc) - timedelta(days=2)
                sid = str(uuid4())
                body = {"turns": [{"role": "user", "text": "Mae is my new speaking partner. Mae lives in Lima.",
                                   "at": at.isoformat()}]}
                response = client.put("/v1/sessions/" + sid, json=body)
                assert response.status_code == 200 and response.json()["saved"] == 2, response.text
                assert client.put("/v1/sessions/" + sid, json=body).json() == response.json()
                actual = client.post("/v1/recall", json={"question": "Where does my speaking partner live?"}).json()
                assert actual["answer"] == "Lima" and len(actual["evidence"]) == 2, actual
                assert all(x["source_session"] == sid for x in actual["evidence"])
                recap = client.post("/v1/recall", json={"question": "上次我们聊了什么？"}).json()
                assert recap["status"] == "episode" and recap["episode"]["user_turns"] == 1
                assert recap["episode"]["session"] == sid and len(recap["evidence"]) == 2
                candidates = client.post("/v1/recall", json={"question": "Mae"}).json()
                assert candidates["status"] == "candidates" and candidates["evidence"]
                body["turns"][0]["text"] = "I might live in Seoul."
                assert client.put("/v1/sessions/" + sid, json=body).status_code == 409
                body["turns"][0]["text"] = "Niko is my new speaking partner."
                body["turns"][0]["at"] = (at + timedelta(hours=1)).isoformat()
                assert client.put("/v1/sessions/" + str(uuid4()), json=body).is_success
                assert client.post("/v1/recall", json={"question": "我现在的口语搭档住哪儿？"}).json()["status"] == "unknown"
                # An earlier call arriving later must not become the "last" episode.
                body["turns"][0].update(text="Hello there.", at=(at - timedelta(hours=1)).isoformat())
                assert client.put("/v1/sessions/" + str(uuid4()), json=body).is_success
                recap = client.post("/v1/recall", json={"question": "Recap our last chat"}).json()
                assert [r["value"] for r in recap["evidence"]] == ["Niko"]
                body["turns"][0]["at"] = (at + timedelta(hours=2)).isoformat()
                assert client.put("/v1/sessions/" + str(uuid4()), json=body).is_success
                recap = client.post("/v1/recall", json={"question": "上次我们聊了什么？"}).json()
                assert recap["status"] == "episode" and not recap["evidence"]
                with psycopg.connect(base + name) as db:
                    assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone()[0] == 3
            print("PASS: migrations, authorization, extraction, retry, conflict, temporal join, vector search, abstention")
        finally:
            admin.execute(sql.SQL("DROP DATABASE {}").format(sql.Identifier(name)))


if __name__ == "__main__":
    run()
