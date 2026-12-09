"""Exercise the personal Compose stack using only a disposable project, port and data volume."""
from datetime import datetime, timedelta
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
from tempfile import TemporaryDirectory
from uuid import uuid4

import httpx

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "long"))
from partner_repair import QUESTION, conversation
from ops.personal import exclusive_operation


def exercise(state_root):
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
        def confirm_storage(path, body, expected, name):
            receipt = api.get(path + "/receipt")
            assert receipt.json() == {"saved": expected}
            assert api.put(path, json=body).json() == receipt.json()
            proof = api.post("/v1/recall", json={"question": QUESTION}).json()
            assert proof["answer"] == "Bern"
            assert [(r["key"], r["value"], r["source_session"]) for r in proof["evidence"]] == [
                ("user/practice_partner", name, path.rsplit("/", 1)[1]),
                (name.lower() + "/home_city", "Bern", path.rsplit("/", 1)[1])]
            assert api.post("/v1/recall", json={"question": "Where does Marta live?"}).json()["answer"] == "Lund"

        try:
            personal("start", "--port", str(port))
            client_file = state_root / project / "client.json"
            client = json.loads(client_file.read_text(encoding="utf8"))
            assert set(client) == {"VELA_MEMORY_URL", "VELA_MEMORY_TOKEN"} and client["VELA_MEMORY_URL"] == url
            secret = json.loads((state_root / project / "service.json").read_text(encoding="utf8"))
            assert secret["password"] and secret["password"] not in client_file.read_text(encoding="utf8")
            api.headers["Authorization"] = "Bearer " + client["VELA_MEMORY_TOKEN"]
            with exclusive_operation(state_root / project):
                personal("stop", error="Another start or stop")
            assert api.get("/v1/ready", headers={"Authorization": ""}).status_code == 401
            assert api.get("/v1/ready").json() == {"database": True, "extraction": True, "embedding": True}
            personal("status")
            original = db_id()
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
                for turn in call["turns"]:
                    turn["at"] = (datetime.fromisoformat(turn["at"]) + timedelta(days=index)).isoformat()
                path = "/v1/sessions/" + str(uuid4())
                body = {"turns": call["turns"]}
                assert api.put(path, json=body).json() == {"saved": count}
                confirm_storage(path, body, count, name)
                if index:
                    compose("down")
                else:
                    personal("stop")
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
                    confirm_storage(path, body, count, name)
                    personal("stop", root=other)
                    print("PASS: lost profile and wrong password leave the volume and stopped stack intact", flush=True)
                personal("start")
                assert json.loads(client_file.read_text(encoding="utf8")) == client
                assert (db_id() != original) == bool(index)
                confirm_storage(path, body, count, name)
                print(f"PASS: {'replacement' if index else 'restart'}, partner {name}, {count} observations", flush=True)
        finally:
            # The unique test project owns all resources named in this teardown.
            compose("down", "--volumes", "--rmi", "local")


if __name__ == "__main__":
    with TemporaryDirectory() as profile:
        exercise(Path(profile))
