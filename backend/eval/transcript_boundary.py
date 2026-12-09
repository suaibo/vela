"""Trace synthetic markers in a disposable PostgreSQL container with parameter logging enabled."""
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
import subprocess
from time import sleep
from unittest.mock import patch
from uuid import uuid4

from fastapi.testclient import TestClient
from psycopg.conninfo import make_conninfo

from hybrid import ROOT, run
from memory.api import app


def exercise(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    base = datetime.now(timezone.utc) - timedelta(minutes=3)
    since = datetime.now(timezone.utc) - timedelta(seconds=1)
    canaries = ["synthetic" + uuid4().hex for _ in range(3)]
    texts = [("user", "I was at ease. " + canaries[0]),
             ("assistant", "Try saying 'at ease'. " + canaries[1]),
             ("user", "My own sentence: I was at ease. " + canaries[2])]
    turns = [{"role": who, "text": text, "at": (base + timedelta(seconds=i)).isoformat()}
             for i, (who, text) in enumerate(texts)]
    sid = str(uuid4())
    dsn = make_conninfo(os.environ["VELA_DATABASE_URL"],
                        options="-c log_statement=all -c log_parameter_max_length=-1")
    with patch.dict(os.environ, VELA_DATABASE_URL=dsn), TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        response = client.put("/v1/sessions/" + sid, json={"turns": turns})
        response.raise_for_status()
        assert response.json() == {"saved": 1}
        invalid = client.put("/v1/sessions/" + sid, json={"turns": [dict(turns[0], role=canaries[0])]})
        assert invalid.status_code == 422 and canaries[0] not in invalid.text
    term = db.execute("SELECT term FROM vela.taught_term").fetchall()
    facts = db.execute("SELECT fact_key,fact_value,effective_at FROM vela.fact_event").fetchall()
    assert term == [("at ease",)]
    assert facts == [("user/used_expression/at ease", "at ease", base + timedelta(seconds=2))]
    container = os.environ.get("VELA_TEST_PG_CONTAINER", "vela-repair-pg")
    for _ in range(10):
        sql_log = subprocess.check_output(["docker", "logs", "--since", since.isoformat(), container],
                                          stderr=subprocess.STDOUT)
        if sid.encode() in sql_log:
            break
        sleep(.1)
    assert sid.encode() in sql_log, "Synthetic write was not observable in the database log"
    leaked = [i for i, marker in enumerate(canaries) if marker.encode() in sql_log]
    print("synthetic transcript markers in PostgreSQL log:", len(leaked), "of", len(canaries))
    assert not leaked, "Raw turn marker reached PostgreSQL"
    print("PASS: teaching order, stored fields, validation redaction, parameter-log boundary")


if __name__ == "__main__":
    run(exercise)
