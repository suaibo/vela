"""Test release model integrity and start a deployment copy with no development directory."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch
from urllib.request import build_opener, ProxyHandler, Request
from uuid import uuid4


BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))
from ops import models


def check_files(root):
    source = root / "source"
    source.mkdir()
    good = b"weights"
    incoming = source / "sample"
    incoming.write_bytes(good)
    asset = models.Asset(incoming.name, len(good), hashlib.sha256(good).hexdigest(), incoming.as_uri())
    dest = root / "models-test"
    with patch.object(models, "ASSETS", (asset,)):
        models.prepare(dest)
        models.verify_models(dest)
        with patch.object(models, "urlopen", side_effect=AssertionError("repeat installation fetched data")):
            models.prepare(dest)
        target = dest / asset.name
        target.write_bytes(b"damaged")
        for corrupt in (b"short", b"1234567", b"more than seven"):
            incoming.write_bytes(corrupt)
            try:
                models.prepare(dest, source)
            except ValueError:
                pass
            else:
                raise AssertionError("Published a corrupt model")
            assert target.read_bytes() == b"damaged" and list(dest.iterdir()) == [target]
        incoming.write_bytes(good)
        models.prepare(dest, source)
        models.verify_models(dest)
    print("PASS: initial fetch, repeat without network, rejected short/wrong/oversize files and repaired copy", flush=True)


def deployment(root, online):
    release = root / "release" / "backend"
    shutil.copytree(BACKEND, release, ignore=shutil.ignore_patterns("eval", "__pycache__"))
    state = root / "owner"
    project = "vela-install-test-" + uuid4().hex[:12]
    directory = state / "models"
    env = {k: v for k, v in os.environ.items()
           if k not in {"VELA_MODELS", "VELA_MEMORY_TOKEN", "POSTGRES_PASSWORD"}}
    python = [sys.executable, "-B"]
    setup = [*python, release / "ops/models.py", directory]
    subprocess.run(setup if online else [*setup, "--from-directory", BACKEND.parent / ".bench-env"], check=True, env=env)
    subprocess.run([*setup, "--verify"], env=env, check=True)
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    launcher = [*python, release / "ops/personal.py", "start", "--state-root", state,
                "--project", project, "--port", str(port)]
    compose = ["docker", "compose", "-p", project, "-f", str(release / "compose.yaml")]
    try:
        subprocess.run(launcher, check=True, env=env, cwd=release.parent)
        config = json.loads((state / project / "client.json").read_text(encoding="utf8"))
        request = Request(config["VELA_MEMORY_URL"] + "/v1/ready",
                          headers={"Authorization": "Bearer " + config["VELA_MEMORY_TOKEN"]})
        with build_opener(ProxyHandler({})).open(request, timeout=12) as result:
            assert json.load(result) == {"database": True, "extraction": True, "embedding": True}
        assert not (release.parent / ".bench-env").exists()
        installed = subprocess.check_output([*compose, "exec", "-T", "api", "python", "-m", "pip",
                                             "--no-cache-dir", "freeze"], env=env, text=True)
        lock = (release / "requirements-linux.lock").read_text(encoding="utf8").splitlines()
        expected = {line for line in lock if line and not line.startswith("#")}
        assert set(installed.splitlines()) == expected, "Installed packages differ from the release lock"
        print(f"PASS: {len(expected)} installed packages match the production image lock", flush=True)
        print("PASS: production files started with prepared assets, no .bench-env, authenticated readiness passed", flush=True)
    finally:
        subprocess.run([*compose, "down", "--volumes", "--rmi", "local"], env=env, check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--deploy", choices=("offline", "online"),
                        help="Start an isolated stack after offline import or a full download of release assets")
    args = parser.parse_args()
    with TemporaryDirectory() as temp:
        check_files(Path(temp))
        if args.deploy:
            deployment(Path(temp), args.deploy == "online")
