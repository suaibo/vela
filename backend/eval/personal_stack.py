"""Exercise the personal Compose stack using only a disposable project, port and data volume."""
from datetime import datetime, timedelta
import json
import os
from pathlib import Path
from secrets import token_urlsafe
import socket
import subprocess
import sys
from uuid import uuid4

import httpx

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "long"))
from partner_repair import QUESTION, conversation


def exercise():
    project = "vela-stack-test-" + uuid4().hex[:12]
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    token = token_urlsafe()
    env = dict(os.environ, POSTGRES_PASSWORD=token_urlsafe(), VELA_MEMORY_TOKEN=token,
               VELA_PORT=str(port), VELA_MODELS=str(HERE.parents[1] / ".bench-env"))
    args = ["docker", "compose", "-p", project, "-f", str(HERE.parent / "compose.yaml")]

    def compose(*cmd, capture=False):
        result = subprocess.run([*args, *cmd], env=env, check=True, text=True,
                                stdout=subprocess.PIPE if capture else None)
        return result.stdout.strip() if capture else None

    def db_id():
        return compose("ps", "-q", "db", capture=True)

    url = f"http://127.0.0.1:{port}"
    with httpx.Client(base_url=url, headers={"Authorization": "Bearer " + token}, trust_env=False, timeout=60) as api:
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
            compose("up", "-d", "--build", "--wait", "--wait-timeout", "210")
            assert api.get("/v1/ready", headers={"Authorization": ""}).status_code == 401
            assert api.get("/v1/ready").json() == {"database": True, "extraction": True, "embedding": True}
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
                compose("down" if index else "stop")
                assert not compose("ps", "-q", "--status", "running", capture=True)
                compose("up", "-d", "--wait", "--wait-timeout", "210")
                assert (db_id() != original) == bool(index)
                confirm_storage(path, body, count, name)
                print(f"PASS: {'replacement' if index else 'restart'}, partner {name}, {count} observations", flush=True)
        finally:
            # The unique test project owns all resources named in this teardown.
            compose("down", "--volumes", "--rmi", "local")


if __name__ == "__main__":
    exercise()
