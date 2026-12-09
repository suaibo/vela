"""Exercise the personal Compose stack using only a disposable project, port and data volume."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
from hashlib import sha256
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import monotonic, sleep
from uuid import uuid4

import httpx

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "long"))
from partner_repair import QUESTION, conversation
from vocab_examples import CASES as VOCAB_CASES
from ops.archive import backup, restore
from ops.personal import exclusive_operation
from service_outages import check_outages


def psql(db_id):
    return ["docker", "exec", "-i", db_id, "psql", "-XqAt", "-v", "ON_ERROR_STOP=1", "-U", "postgres"]


def wait_until(description, check):
    deadline = monotonic() + 30
    while not check():
        if monotonic() >= deadline:
            raise AssertionError(description)
        sleep(0.2)


def stop_during_save(api, request, stop, db_id, api_id):
    # Coordinate through the test database so the production service has no fault switches.
    lock = "FROM pg_locks WHERE locktype='advisory' AND classid=0 AND objid=731821 AND objsubid=1"

    def has_lock(granted):
        sql = f"SELECT EXISTS(SELECT 1 {lock} AND granted={granted})"
        return subprocess.check_output([*psql(db_id), "-c", sql], text=True, timeout=5).strip() == "t"

    def is_draining():
        logs = subprocess.check_output(["docker", "logs", "--tail", "25", api_id],
                                       stderr=subprocess.STDOUT, timeout=5)
        return b"Waiting for connections to close" in logs

    with ThreadPoolExecutor(max_workers=2) as jobs:
        with subprocess.Popen(psql(db_id), stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, text=True) as gate:
            try:
                gate.stdin.write("SELECT pg_advisory_lock(731821);\n")
                gate.stdin.flush()
                wait_until("The test connection never acquired the write lock", lambda: has_lock("true"))
                saving = jobs.submit(api.send, request)
                wait_until("The submitted call never waited for the write lock", lambda: has_lock("false"))
                assert api.get(str(request.url) + "/receipt").status_code == 404
                stopping = jobs.submit(stop, "stop")
                wait_until("The API never started draining the accepted request", is_draining)
                assert not saving.done() and not stopping.done()
            finally:
                gate.stdin.close()
        result = saving.result(timeout=60)
        result.raise_for_status()
        stopping.result(timeout=60)
        return result.json()


def exercise(state_root, outages_only=False):
    project = "vela-stack-test-" + uuid4().hex[:12]
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    env = dict(os.environ, VELA_PORT=str(port), VELA_MODELS=str(HERE.parents[1] / ".bench-env"))
    for key in ("POSTGRES_PASSWORD", "VELA_MEMORY_TOKEN"):
        env.pop(key, None)
    args = ["docker", "compose", "-p", project, "-f", str(HERE.parent / "compose.yaml")]

    def personal(action, *options, root=state_root, error=None, credentials=None):
        cmd = [sys.executable, "-B", str(HERE.parent / "ops/personal.py"), action,
               "--project", project, "--state-root", str(root), *options]
        result = subprocess.run(cmd, env=dict(env, **(credentials or {})), text=True,
                                stdout=subprocess.PIPE if error else None, stderr=subprocess.STDOUT)
        if error:
            assert result.returncode and error in result.stdout, "Expected failure did not occur"
        else:
            result.check_returncode()

    def compose(*cmd, capture=False):
        result = subprocess.run([*args, *cmd], env=env, check=True, text=True,
                                stdout=subprocess.PIPE if capture else None)
        return result.stdout.strip() if capture else None

    def db_id():
        return compose("ps", "-q", "db", capture=True)

    url = f"http://127.0.0.1:{port}"
    with httpx.Client(base_url=url, trust_env=False, timeout=60) as api:
        examples = []
        target = "/v1/vocab/targets/put off"

        def confirm_storage(path, body, expected, name, digest):
            receipt = api.get(path + "/receipt")
            assert receipt.json() == {"saved": expected}
            assert receipt.headers["Vela-Submission-SHA256"] == digest
            items = sorted(api.get(target + "/examples").json()["items"], key=lambda row: row["spoken_at"])
            assert [(r["session_id"], r["kind"], r["sentence"]) for r in items] == examples
            assert items[0]["assistant_first"] is True
            proof = api.post("/v1/recall", json={"question": QUESTION}).json()
            assert proof["answer"] == "Bern"
            assert [(r["key"], r["value"], r["source_session"]) for r in proof["evidence"]] == [
                ("user/practice_partner", name, path.rsplit("/", 1)[1]),
                (name.lower() + "/home_city", "Bern", path.rsplit("/", 1)[1])]
            assert api.post("/v1/recall", json={"question": "Where does Marta live?"}).json()["answer"] == "Lund"
            assert api.put(path, json=body).json() == receipt.json()

        try:
            personal("start", "--port", str(port))
            client_file = state_root / project / "client.json"
            client = json.loads(client_file.read_text(encoding="utf8"))
            assert set(client) == {"VELA_MEMORY_URL", "VELA_MEMORY_TOKEN"} and client["VELA_MEMORY_URL"] == url
            secret = json.loads((state_root / project / "service.json").read_text(encoding="utf8"))
            assert secret["password"] and secret["password"] not in client_file.read_text(encoding="utf8")
            api.headers["Authorization"] = "Bearer " + client["VELA_MEMORY_TOKEN"]
            if outages_only:
                check_outages(api, compose, personal)
                return
            with exclusive_operation(state_root / project):
                personal("stop", error="Another start or stop")
            assert api.get("/v1/ready", headers={"Authorization": ""}).status_code == 401
            assert api.get("/v1/ready").json() == {"database": True, "extraction": True, "embedding": True}
            personal("status")
            original = db_id()
            api.put(target, json={"meaning_zh": "推迟"}).raise_for_status()
            for service in ("db", "model", "api"):
                cid = compose("ps", "-q", service, capture=True)
                bindings = json.loads(subprocess.check_output(
                    ["docker", "inspect", "--format", "{{json .HostConfig.PortBindings}}", cid], text=True))
                if service == "api":
                    assert bindings == {"8000/tcp": [{"HostIp": "127.0.0.1", "HostPort": str(port)}]}
                else:
                    assert not bindings

            for index, (replies, count, name) in enumerate([(["Nina."], 3, "Nina"),
                                                             (["Nina.", "Her name is Nia."], 6, "Nia")]):
                call = conversation(api, ("restore", "Nina", replies, name, "Bern"))
                assert "Marta" in call["prompts"][0] and "Nina" in call["prompts"][0] and "？" in call["prompts"][0]
                turns = call["turns"]
                start = datetime.fromisoformat(turns[0]["at"])
                if not index:
                    # Put the shelf into the historic state assumed by the frozen January calls.
                    seed_shelf = "UPDATE vela.vocab_target SET created_at = '" + (start - timedelta(days=1)).isoformat() + "'"
                    subprocess.run([*psql(original), "-c", seed_shelf], check=True, timeout=5)
                for turn in turns:
                    turn["at"] = (datetime.fromisoformat(turn["at"]) + timedelta(days=2 * index)).isoformat()
                _, planned, lines, expected_examples = VOCAB_CASES[index]
                end = start + timedelta(days=2 * index, hours=1)
                for j, (role, line) in enumerate(lines):
                    turns.append(dict(role=role, text=line, at=(end + timedelta(seconds=j)).isoformat()))
                path = "/v1/sessions/" + str(uuid4())
                sid = path.rsplit("/", 1)[1]
                examples.extend((sid, kind, line) for kind, line in expected_examples)
                body = {"turns": turns, "practice_terms": ["put off"] if planned else []}
                request = api.build_request("PUT", path, json=body)
                digest = sha256(request.content).hexdigest()
                if index:
                    assert api.send(request).json() == {"saved": count}
                    confirm_storage(path, body, count, name, digest)
                    compose("down")
                else:
                    api_id = compose("ps", "-q", "api", capture=True)
                    assert stop_during_save(api, request, personal, original, api_id) == {"saved": count}
                    print("PASS: normal stop drained an in-flight hangup after it was observed waiting for the write lock", flush=True)
                assert not compose("ps", "-q", "--status", "running", capture=True)
                if not index:
                    other = state_root / "lost-profile"
                    personal("start", "--port", str(port), root=other, error="original POSTGRES_PASSWORD")
                    assert not (other / project / "service.json").exists()
                    personal("start", "--port", str(port), root=other, error="non-zero exit status",
                             credentials={"POSTGRES_PASSWORD": "deliberately-wrong", "VELA_MEMORY_TOKEN": "test-only"})
                    assert not any((other / project / f).exists() for f in ("service.json", "client.json"))
                    assert not compose("ps", "-q", "--status", "running", capture=True)
                    personal("start", "--port", str(port), root=other,
                             credentials={"POSTGRES_PASSWORD": secret["password"], "VELA_MEMORY_TOKEN": client["VELA_MEMORY_TOKEN"]})
                    assert json.loads((other / project / "client.json").read_text(encoding="utf8")) == client
                    confirm_storage(path, body, count, name, digest)
                    personal("stop", root=other)
                    print("PASS: lost profile and wrong password leave the volume and stopped stack intact", flush=True)
                personal("start")
                assert json.loads(client_file.read_text(encoding="utf8")) == client
                assert (db_id() != original) == bool(index)
                confirm_storage(path, body, count, name, digest)
                print(f"PASS: original receipt digest and {len(examples)} attributed excerpts survived", flush=True)
                print(f"PASS: {'replacement' if index else 'restart'}, partner {name}, {count} observations", flush=True)

            database = db_id()
            archive = state_root / "backup"
            backup(database, "postgres", archive)
            restore(database, "Vela_Recovered", archive)
            # These two markers make a mistaken connection to the original
            # database distinguishable even when the backup itself is intact.
            def marker(term):
                return "/v1/vocab/targets/" + term

            def verify_target(source_only, restored_only):
                terms = {item["term"] for item in api.get("/v1/vocab/targets").json()["items"]}
                assert ("source-only" in terms, "restored-only" in terms) == (source_only, restored_only)
                assert db_id() == database
                assert json.loads(client_file.read_text(encoding="utf8")) == client
                confirm_storage(path, body, count, name, digest)

            api.put(marker("source-only"), json={}).raise_for_status()
            personal("start", "--database", "Vela_Recovered")
            verify_target(False, False)
            api.put(marker("restored-only"), json={}).raise_for_status()
            personal("stop")
            personal("start")
            verify_target(False, True)
            stable_api = compose("ps", "-q", "api", capture=True)
            subprocess.run(["docker", "exec", database, "createdb", "-U", "postgres", "blank_db"], check=True)
            for invalid in ("missing_db", "blank_db"):
                personal("start", "--database", invalid, error="database check failed")
                assert compose("ps", "-q", "api", capture=True) == stable_api
                verify_target(False, True)
            assert subprocess.check_output([*psql(database), "-d", "blank_db", "-c",
                "SELECT to_regnamespace('vela') IS NULL"], text=True).strip() == "t"
            lost = state_root / "lost-after-cutover"
            credentials = {"POSTGRES_PASSWORD": secret["password"], "VELA_MEMORY_TOKEN": client["VELA_MEMORY_TOKEN"]}
            personal("start", root=lost, credentials=credentials, error="specify --database")
            assert not (lost / project / "service.json").exists()
            verify_target(False, True)
            personal("start", "--database", "postgres")
            verify_target(True, False)
            print("PASS: restored database took over, persisted on restart, rejected bad targets and switched back", flush=True)

            for online in (True, False):
                if not online:
                    personal("stop")
                old = client["VELA_MEMORY_TOKEN"]
                personal("rotate-token")
                client = json.loads(client_file.read_text(encoding="utf8"))
                refreshed = json.loads((state_root / project / "service.json").read_text(encoding="utf8"))
                assert client["VELA_MEMORY_TOKEN"] == refreshed["token"] != old
                assert refreshed["database"] == "postgres" and refreshed["password"] == secret["password"]
                if not online:
                    assert not compose("ps", "-q", "--status", "running", capture=True)
                    assert not compose("ps", "-q", "--all", "api", capture=True)
                    personal("start")
                assert api.get(target + "/examples").status_code == 401
                assert api.put(marker("revoked"), json={}).status_code == 401
                api.headers["Authorization"] = "Bearer " + client["VELA_MEMORY_TOKEN"]
                verify_target(True, False)
                assert "revoked" not in {r["term"] for r in api.get("/v1/vocab/targets").json()["items"]}
            print("PASS: online and offline rotation revoked old reads and writes, preserved data and receipt", flush=True)
            check_outages(api, compose, personal)
        finally:
            # The unique test project owns all resources named in this teardown.
            compose("down", "--volumes", "--rmi", "local")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--outages-only", action="store_true", help="Run only the dependency outage rehearsal")
    with TemporaryDirectory() as profile:
        exercise(Path(profile), parser.parse_args().outages_only)
