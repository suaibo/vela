"""Run the Vela local backend acceptance suite without changing frozen fixtures."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import monotonic

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def read(path):
    return json.loads(path.read_text(encoding="utf8"))


def compare_cases(result, golden, fields):
    expected = {row["case"]: row for row in read(golden)}
    rows = read(result)
    if len(rows) != len(expected) or {row["case"] for row in rows} != set(expected):
        raise ValueError(f"Case list changed: {result.name}")
    for row in rows:
        for field in fields:
            if row[field] != expected[row["case"]][field]:
                raise ValueError(f"{result.name}: {row['case']} differs on {field}")


def run_all(container, *, with_voice_replay=False, with_personal_stack=False):
    flutter = shutil.which("flutter.bat") or shutil.which("flutter")
    if not flutter:
        raise RuntimeError("Flutter SDK not found")
    env = dict(os.environ, VELA_TEST_PG_CONTAINER=container, PYTHONDONTWRITEBYTECODE="1")
    env.pop("PYTHONOPTIMIZE", None)
    started = monotonic()
    passed = []

    def check(name, args, verify=None):
        print(f"\n[{name}]", flush=True)
        subprocess.run(args, cwd=ROOT, env=env, check=True)
        if verify:
            verify()
        passed.append(name)

    python = [sys.executable, "-B"]
    for name in ("readiness", "private_diagnostics", "api_smoke", "offline_pipeline", "hybrid", "residence_grounding", "quoted_facts", "practice_dates", "learner_profile", "feedback_timing",
                 "long/check_corrections", "long/partner_scope", "long/identity_collision", "long/inline_name", "long/spoken_choices", "long/extraction_budget",
                 "long/dense_hour", "write_recovery", "receipt_upgrade", "cross_device_progress", "model_response", "transcript_boundary", "fact_management",
                 "archive_restore", "disk_restart", "vocab_catalog", "vocab_targets", "vocab_practice", "vocab_review", "vocab_examples", "vocab_quotes",
                 "vocab_usage_holdout", "vocab_borrow", "wording_hint", "wording_context", "wording_short", "wording_cache", "vocab_recall", "vocab_first", "client_smoke"):
        check(name, [*python, HERE / (name + ".py")])
    check("hour with full vocabulary shelf", [*python, HERE / "long/dense_hour.py", "--full-shelf"])
    with TemporaryDirectory() as folder:
        dest = Path(folder)
        check("frontend HTTP contract", [*python, HERE / "client_smoke.py", "--frontend-contract", dest / "http.json"])
        for script, args, golden, fields in (
            ("clarification_bench", ["--service"], "clarification-replay.json",
             ("asked_candidates", "correct_state", "stored", "events")),
            ("partner_repair", [], "partner-replay.json",
             ("preview_correct", "saved_correct", "before_save", "after_save")),
            ("partner_repair", ["--without-city"], "partner-no-city-replay.json",
             ("asked_candidates", "preview_correct", "saved_correct", "before_save", "after_save")),
        ):
            output = dest / golden
            check(f"{script} {' '.join(args)}".strip(), [*python, HERE / "long" / (script + ".py"), output, *args],
                  lambda: compare_cases(output, HERE / "long" / golden, fields))

        transfer = dest / "transfer.json"
        check("partner_repair --by-role", [*python, HERE / "long/partner_repair.py",
                                           dest / "partner-role.json", "--by-role"])
        def verify_transfer():
            rows = [p for row in read(transfer) for p in row["probes"]]
            if len(rows) != 6 or not all(p["preview_read_correct"] and p["stored_correct"] for p in rows):
                raise ValueError("Independent name paraphrases failed on preview read or saved fact")
        check("transfer", [*python, HERE / "long/transfer.py", "replay", transfer], verify_transfer)
    check("analyze", [flutter, "analyze", "--no-pub"])
    check("flutter tests", [flutter, "test", "--no-pub", "--reporter", "expanded"])
    check("call release and receipt", [flutter, "test", "--no-pub", HERE / "call_release_test.dart"])
    check("Live vocabulary replay", [flutter, "test", "--no-pub", HERE / "vocab_live_test.dart"])
    check("Live wording tool replay", [*python, HERE / "client_smoke.py", "--wording-probe", "replay"])
    if with_voice_replay:
        for language in ("zh", "en"):
            for stage in ("cue", "selection", "correction"):
                check(f"voice replay {language} {stage}", [
                    *python, HERE / "client_smoke.py", "--voice-probe", "replay",
                    "--language", language, "--stop-after", stage,
                ])
    if with_personal_stack:
        check("model installation and clean startup", [*python, HERE / "model_assets.py", "--deploy", "offline"])
        check("personal stack", [*python, HERE / "personal_stack.py"])
    print(f"\nPASS: {len(passed)} local acceptance groups in {monotonic()-started:.1f}s")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pg-container", default="vela-bench-pg-1208",
                        help="Disposable PostgreSQL container published on localhost:56438")
    parser.add_argument("--with-voice-replay", action="store_true",
                        help="Also exercise all six local voice paths using Windows English and Mandarin voices")
    parser.add_argument("--with-personal-stack", action="store_true",
                        help="Also build and exercise the personal Docker Compose stack on an isolated volume")
    args = parser.parse_args()
    run_all(args.pg_container, with_voice_replay=args.with_voice_replay, with_personal_stack=args.with_personal_stack)
