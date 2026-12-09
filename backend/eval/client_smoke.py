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


def run(voice_probe=None, language="zh", stop_after="cue", wording_probe=None, topic="checkup", frontend_contract=None):
    if "google-free-project" in (voice_probe, wording_probe) and not os.environ.get("GEMINI_API_KEY", "").strip():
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
                if frontend_contract is not None:
                    from frontend_contract import capture
                    capture(f"http://127.0.0.1:{port}", token, frontend_contract)
                    return
                with tempfile.TemporaryDirectory() as folder:
                    config = Path(folder, "test.json")
                    settings = {"VELA_TEST_MEMORY_URL": f"http://127.0.0.1:{port}", "VELA_TEST_MEMORY_TOKEN": token}
                    if voice_probe:
                        settings.update(VELA_VOICE_PROBE=voice_probe, VELA_PROBE_LANGUAGE=language, VELA_STOP_AFTER=stop_after)
                    if wording_probe:
                        settings.update(VELA_WORDING_PROBE=wording_probe, VELA_WORDING_TOPIC=topic)
                    config.write_text(json.dumps(settings), encoding="utf8")
                    targets = ["test/core_services_test.dart", "test/memory_recovery_test.dart", "--name",
                               "Live wording uses only|a shared vocabulary plan stays fixed|personal vocab separates|personal memory saves once|personal backend asks|spoken clarification saves|"
                               r"reopening reconciles|reads a matching receipt|REST fallback binds .* \(new call\)$"]
                    if voice_probe:
                        targets = ["backend/eval/long/live_provider_test.dart"]
                    elif wording_probe:
                        targets = ["backend/eval/wording_live_test.dart"]
                    result = subprocess.run([shutil.which("flutter.bat") or "flutter", "test", "--no-pub",
                                             "--reporter", "expanded", f"--dart-define-from-file={config}",
                                             *targets], cwd=ROOT)
                with psycopg.connect(base + name) as db:
                    if wording_probe:
                        result.check_returncode()
                        receipts = db.execute("SELECT session_id,user_turns FROM vela.session_receipt").fetchall()
                        assert len(receipts) == (4 if wording_probe == "replay" else 1)
                        assert all(users == 3 for _, users in receipts)
                        if wording_probe == "replay":
                            offers = db.execute("SELECT session_id,fragment FROM vela.vocab_borrow").fetchall()
                            assert len(offers) == len(receipts) and {sid for sid, _ in offers} == {sid for sid, _ in receipts}
                        assert not db.execute("SELECT 1 FROM vela.vocab_example WHERE role='user' LIMIT 1").fetchone()
                        print("PASS: synthetic calls saved without crediting the learner for the assistant's expression")
                        return
                    if voice_probe:
                        verify_voice_probe(db, 4 if voice_probe == "replay" and stop_after == "cue" else 1,
                                           language, stop_after)
                        result.check_returncode()
                        return
                    leaked = db.execute("SELECT count(*) FROM vela.taught_term WHERE term='across the meadow'").fetchone()[0]
                    print("Stale reply teaching records:", leaked, flush=True)
                    result.check_returncode()
                    assert leaked == 0
                    assert db.execute("SELECT count(*) FROM vela.session_receipt").fetchone()[0] == 15
                    assert db.execute("""SELECT planned,assistant_mentioned,repeated,used_in_sentence
                                      FROM vela.vocab_practice WHERE term='put off' ORDER BY practiced_at""").fetchall() == [
                        (True, True, True, False), (False, False, False, True)]
                    assert db.execute("""SELECT term, used_sessions, planned_sessions FROM vela.vocab_progress
                                      WHERE term='sustain'""").fetchone() == ("sustain", 1, 1)
                    assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone()[0] == 35
                    assert db.execute("""SELECT e.fact_value, r.saved FROM vela.fact_event e
                        JOIN vela.session_receipt r ON r.session_id=e.source_session_id
                        WHERE e.fact_key='sofia/home_city'""").fetchall() == [("Nantes", 1)]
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
    probes = parser.add_mutually_exclusive_group()
    probes.add_argument("--frontend-contract", type=Path, metavar="OUTPUT",
                        help="Write synthetic frontend request/response examples from a disposable local API")
    probes.add_argument("--voice-probe", choices=("replay", "google-free-project"),
                        help="Test a synthetic cue. Select google-free-project only after verifying free API use.")
    probes.add_argument("--wording-probe", choices=("replay", "google-free-project"),
                        help="Test wording in a synthetic Live conversation. Real mode runs one selected topic.")
    parser.add_argument("--topic", choices=("checkup", "chair", "checkup-short", "chair-short"),
                        help="Select a real wording probe; -short asks entirely in Chinese")
    parser.add_argument("--language", choices=("zh", "en"), default="zh")
    parser.add_argument("--stop-after", choices=("cue", "selection", "correction"), default="cue")
    args = parser.parse_args()
    if args.stop_after != "cue" and not args.voice_probe:
        parser.error("--stop-after requires --voice-probe")
    if args.topic and args.wording_probe != "google-free-project":
        parser.error("--topic selects one Google wording probe; replay exercises both topics")
    run(args.voice_probe, args.language, args.stop_after, args.wording_probe, args.topic or "checkup", args.frontend_contract)
