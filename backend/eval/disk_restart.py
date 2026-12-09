"""Rehearse on-demand stop/start and replacement using one exclusively owned test volume."""
from datetime import datetime, timezone
import json
import os
from secrets import token_urlsafe
import subprocess
from time import monotonic, sleep
from uuid import uuid4

from fastapi.testclient import TestClient
import psycopg

from hybrid import ROOT
from memory.api import app
from memory.migrate import migrate


IMAGE = "pgvector/pgvector@sha256:5b07d56d9dff59b4dcfa6bb385f1870c9c4a2f30389bab4444e8d361e0739061"
PGDATA = "/var/lib/postgresql/data"


def docker(*args, env=None):
    return subprocess.check_output(["docker", *args], text=True, env=env).strip()


def rehearse():
    owner = uuid4().hex
    label = "vela.rehearsal=" + owner
    volume = "vela-disk-test-" + owner
    name = "vela-server-test-" + owner
    password, token = token_urlsafe(), token_urlsafe()
    db_env = dict(os.environ, POSTGRES_PASSWORD=password)
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    created = None
    docker("volume", "create", "--label", label, volume)

    def start():
        return docker("run", "--detach", "--pull=never", "--name", name, "--label", label,
                      "--env", "POSTGRES_PASSWORD", "--publish", "127.0.0.1::5432",
                      "--mount", f"type=volume,source={volume},target={PGDATA}", IMAGE, env=db_env)

    def connect(container):
        data = json.loads(docker("inspect", container))[0]
        assert any(m.get("Name") == volume and m["Destination"] == PGDATA for m in data["Mounts"])
        port = data["NetworkSettings"]["Ports"]["5432/tcp"][0]["HostPort"]
        os.environ["VELA_DATABASE_URL"] = f"postgresql://postgres:{password}@127.0.0.1:{port}/postgres"
        deadline = monotonic() + 60
        while True:
            try:
                with psycopg.connect(os.environ["VELA_DATABASE_URL"], connect_timeout=2) as db:
                    assert db.execute("SHOW data_directory").fetchone() == (PGDATA,)
                    return db.execute("SELECT system_identifier FROM pg_control_system()").fetchone()[0]
            except psycopg.OperationalError:
                if monotonic() >= deadline:
                    raise
                sleep(.25)

    try:
        created = start()
        identity = connect(created)
        migrate()
        sid = str(uuid4())
        path = "/v1/sessions/" + sid
        body = {"turns": [{"role": "user", "text": "Mae lives in Lima. Mae is my speaking partner.",
                           "at": datetime.now(timezone.utc).isoformat()}]}
        with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
            assert client.put(path, json=body).json() == {"saved": 2}
            for operation in ("restart", "replace"):
                docker("stop", created)
                if operation == "restart":
                    docker("start", created)
                else:
                    docker("rm", created)
                    created = None
                    created = start()
                assert connect(created) == identity
                assert client.get("/v1/ready").status_code == 200
                assert client.get(path + "/receipt").json() == {"saved": 2}
                assert client.put(path, json=body).json() == {"saved": 2}
                place = client.post("/v1/recall", json={"question": "我现在的口语搭档住哪儿？"}).json()
                assert place["answer"] == "Lima" and len(place["evidence"]) == 2
                with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as db:
                    assert db.execute("SELECT count(*) FROM vela.fact_embedding").fetchone() == (2,)
                    assert db.execute("SELECT count(*) FROM vela.session_receipt").fetchone() == (1,)
                print(operation, "PASS: same cluster, ready, two-hop proof, original vectors and receipt")
    finally:
        if created:
            docker("rm", "--force", created)
        labels = json.loads(docker("volume", "inspect", volume))[0]["Labels"]
        if labels.get("vela.rehearsal") == owner:
            docker("volume", "rm", volume)


if __name__ == "__main__":
    rehearse()
