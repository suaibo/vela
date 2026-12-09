"""Run two Flutter controller sessions against a real, disposable memory API."""
import json
import os
from pathlib import Path
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from uuid import uuid4

import psycopg
from psycopg import sql

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))
from memory.migrate import migrate


def run():
    base = "postgresql://postgres@127.0.0.1:56438/"
    name = "vela_flutter_test_" + uuid4().hex
    token = secrets.token_urlsafe()
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    with psycopg.connect(base + "postgres", autocommit=True) as admin:
        admin.execute(sql.SQL("CREATE DATABASE {}").format(sql.Identifier(name)))
        try:
            os.environ["VELA_DATABASE_URL"] = base + name
            migrate()
            env = dict(os.environ, VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token,
                       PYTHONDONTWRITEBYTECODE="1")
            server = subprocess.Popen(
                [sys.executable, "-B", "-m", "uvicorn", "memory.api:app", "--app-dir", "backend",
                 "--host", "127.0.0.1", "--port", str(port), "--no-access-log"], cwd=ROOT, env=env)
            try:
                for _ in range(100):
                    if server.poll() is not None:
                        raise RuntimeError("Memory API exited before startup")
                    try:
                        with socket.create_connection(("127.0.0.1", port), timeout=.5):
                            break
                    except OSError:
                        time.sleep(.1)
                else:
                    raise RuntimeError("Memory API startup timed out")
                with tempfile.TemporaryDirectory() as folder:
                    config = Path(folder, "test.json")
                    config.write_text(json.dumps({"VELA_TEST_MEMORY_URL": f"http://127.0.0.1:{port}",
                                                  "VELA_TEST_MEMORY_TOKEN": token}), encoding="utf8")
                    subprocess.run([shutil.which("flutter.bat") or "flutter", "test", "--no-pub",
                                    "--reporter", "expanded", f"--dart-define-from-file={config}",
                                    "test/core_services_test.dart", "test/memory_recovery_test.dart", "--name",
                                    "personal memory saves once|personal backend asks|spoken clarification saves|"
                                    "reads a matching receipt"], cwd=ROOT, check=True)
                with psycopg.connect(base + name) as db:
                    assert db.execute("SELECT count(*) FROM vela.session_receipt").fetchone()[0] == 8
                    assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone()[0] == 31
                    assert db.execute("SELECT fact_value FROM vela.latest_revision('juno/home_city',now())").fetchone() == ("Cork",)
                    for who, row in [("mira", ("York",)), ("mina", None), ("lara", (None,)), ("laura", ("York",)),
                                     ("sara", (None,)), ("sera", ("York",)),
                                     ("della", ("York",)), ("delia", None), ("zane", ("Rome",)),
                                     ("mabel", (None,)), ("mavis", ("York",)), ("otis", ("Rome",))]:
                        assert db.execute("SELECT fact_value FROM vela.latest_revision(%s,now())",
                                          (who + "/home_city",)).fetchone() == row
                    assert db.execute("SELECT fact_value FROM vela.latest_revision('dora/home_city',now())").fetchone() == (None,)
                    assert db.execute("SELECT fact_value FROM vela.latest_revision('doris/home_city',now())").fetchone() == ("Nice",)
                print("PASS: Flutter reads across calls and resolves a name only after confirmation via HTTP")
            finally:
                server.terminate()
                server.wait(timeout=15)
        finally:
            admin.execute(sql.SQL("DROP DATABASE {}").format(sql.Identifier(name)))


if __name__ == "__main__":
    run()
