"""Check real dependency outages against the disposable personal Compose project."""
from datetime import datetime, timezone
from hashlib import sha256
import subprocess
from uuid import uuid4


def check_outages(api, compose, personal):
    marker = "private-test-" + uuid4().hex
    token = api.headers["Authorization"].removeprefix("Bearer ")
    ready = {"database": True, "extraction": True, "embedding": True}
    for service, dependency, name in (("model", "extraction", "Tara"), ("db", "database", "Leah")):
        path = "/v1/sessions/" + str(uuid4())
        request = api.build_request("PUT", path, json={"turns": [{
            "role": "user", "text": f"{name} is my speaking partner. {name} lives in Cork. " + marker,
            "at": datetime.now(timezone.utc).isoformat(),
        }]})
        compose("stop", service)
        health = api.get("/v1/ready")
        assert health.status_code == 503 and health.json() == {**ready, dependency: False}
        assert api.get("/v1/ready", headers={"Authorization": ""}).status_code == 401
        failed = api.send(request)
        assert failed.status_code == 503, f"{dependency} offline: expected HTTP 503, received {failed.status_code}"
        assert marker not in failed.text
        assert api.get(path + "/receipt").status_code == (503 if service == "db" else 404)
        personal("start")
        assert api.get("/v1/ready").json() == ready
        assert api.get(path + "/receipt").status_code == 404
        result = api.send(request)
        result.raise_for_status()
        receipt = api.get(path + "/receipt")
        assert receipt.headers["Vela-Submission-SHA256"] == sha256(request.content).hexdigest()
        assert receipt.json() == api.send(request).json() == result.json()
        assert result.json()["saved"] >= 1
        print(f"PASS: {dependency} outage reported, failed write had no receipt, identical retry committed", flush=True)

    for service in ("api", "db"):
        cid = compose("ps", "-q", service, capture=True)
        logs = subprocess.check_output(["docker", "logs", cid], stderr=subprocess.STDOUT)
        assert logs and marker.encode() not in logs and token.encode() not in logs
    model = compose("ps", "-q", "model", capture=True)
    driver = subprocess.check_output(["docker", "inspect", "--format", "{{.HostConfig.LogConfig.Type}}", model],
                                     text=True).strip()
    assert driver == "none"
    print("PASS: synthetic private phrase and bearer absent from API and database logs; model logging disabled", flush=True)
