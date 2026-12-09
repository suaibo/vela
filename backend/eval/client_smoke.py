"""Run Flutter sessions against a real, disposable memory API."""
import argparse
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


def verify_voice_probe(db, sessions, language, stop_after):
    receipts = db.execute("SELECT session_id,saved,user_turns FROM vela.session_receipt").fetchall()
    assert len(receipts) == sessions, "Expected one receipt for each completed synthetic call"
    initial = [("marta/home_city", "Lund"), ("nina/home_city", "Bern")]
    old, new, city = ("marta", "mara", "Lund") if language == "zh" else ("nina", "nia", "Bern")
    expected = initial.copy()
    if stop_after == "correction":
        expected += sorted([(old + "/home_city", None), (new + "/home_city", city)])
    turns = {"cue": 2, "selection": 3, "correction": 4}[stop_after]
    for session, saved, users in receipts:
        facts = db.execute("SELECT fact_key,fact_value FROM vela.fact_event WHERE source_session_id=%s ORDER BY effective_at,fact_key",
                           (session,)).fetchall()
        assert (saved, users) == (len(expected), turns) and facts == expected, (
            f"Incorrect facts or user turn count after {stop_after}")
    print(f"PASS: PostgreSQL facts and original sources in {sessions} call(s) ending after {stop_after}")


def run(voice_probe=None, language="zh", stop_after="cue"):
    if voice_probe == "google-free-project" and not os.environ.get("GEMINI_API_KEY", "").strip():
        raise SystemExit("Google probe requires GEMINI_API_KEY from a verified free project; no call started.")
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
            env.pop("GEMINI_API_KEY", None)
            env.pop("GOOGLE_API_KEY", None)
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
                    settings = {"VELA_TEST_MEMORY_URL": f"http://127.0.0.1:{port}", "VELA_TEST_MEMORY_TOKEN": token}
                    if voice_probe:
                        settings.update(VELA_VOICE_PROBE=voice_probe, VELA_PROBE_LANGUAGE=language, VELA_STOP_AFTER=stop_after)
                    config.write_text(json.dumps(settings), encoding="utf8")
                    targets = (["backend/eval/long/live_provider_test.dart"] if voice_probe else
                               ["test/core_services_test.dart", "test/memory_recovery_test.dart", "--name",
                                "Live wording uses only|a shared vocabulary plan stays fixed|personal memory saves once|personal backend asks|spoken clarification saves|"
                                r"reads a matching receipt|REST fallback binds .* \(new call\)$"])
                    result = subprocess.run([shutil.which("flutter.bat") or "flutter", "test", "--no-pub",
                                             "--reporter", "expanded", f"--dart-define-from-file={config}",
                                             *targets], cwd=ROOT)
                with psycopg.connect(base + name) as db:
                    if voice_probe:
                        verify_voice_probe(db, 4 if voice_probe == "replay" and stop_after == "cue" else 1,
                                           language, stop_after)
                        result.check_returncode()
                        return
                    leaked = db.execute("SELECT count(*) FROM vela.taught_term WHERE term='across the meadow'").fetchone()[0]
                    print("Stale reply teaching records:", leaked, flush=True)
                    result.check_returncode()
                    assert leaked == 0
                    assert db.execute("SELECT count(*) FROM vela.session_receipt").fetchone()[0] == 12
                    assert db.execute("""SELECT term, used_sessions, planned_sessions FROM vela.vocab_progress
                                      WHERE term='sustain'""").fetchone() == ("sustain", 1, 1)
                    assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone()[0] == 34
                    recovered = db.execute("""SELECT e.fact_value, r.saved FROM vela.fact_event e
                        JOIN vela.session_receipt r ON r.session_id=e.source_session_id
                        WHERE e.fact_key='kira/home_city'""").fetchall()
                    assert recovered == [("Graz", 1)]
                    speakers = db.execute("""SELECT fact_value,source_session_id FROM vela.fact_event
                                             WHERE fact_key IN ('piers/home_city','tobin/home_city')""").fetchall()
                    assert {value for value, _ in speakers} == {"Riga", "Bonn"} and len({s for _, s in speakers}) == 2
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
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--voice-probe", choices=("replay", "google-free-project"),
                        help="Test a synthetic cue. Select google-free-project only after verifying free API use.")
    parser.add_argument("--language", choices=("zh", "en"), default="zh")
    parser.add_argument("--stop-after", choices=("cue", "selection", "correction"), default="cue")
    args = parser.parse_args()
    if args.stop_after != "cue" and not args.voice_probe:
        parser.error("--stop-after requires --voice-probe")
    run(args.voice_probe, args.language, args.stop_after)
