"""Round-trip a disposable Vela DB through the normal local backup and restore commands."""
from datetime import datetime, timedelta, timezone
from hashlib import sha256
import os
from pathlib import Path
from secrets import token_urlsafe
import subprocess
from tempfile import TemporaryDirectory
from unittest.mock import patch
from uuid import uuid4

from fastapi.testclient import TestClient
import psycopg
from psycopg import sql

from hybrid import ROOT, run
from memory.api import app
from memory import migrate
from ops.archive import backup, command, restore


def contents(db):
    tables = ["vela.fact_event", "vela.fact_embedding", "vela.session_receipt",
              "vela.taught_term", "public.vela_migration", "vela.forgotten_fact",
              "vela.vocab_target", "vela.vocab_practice", "vela.vocab_review", "vela.vocab_example", "vela.vocab_borrow"]
    return {table: db.execute(sql.SQL("SELECT * FROM {} ORDER BY 1").format(
        sql.Identifier(*table.split(".")))).fetchall() for table in tables}


def check_concurrent_destination(container, admin, directory):
    target = "vela_competing_restore_" + uuid4().hex
    staging = None
    competing_oid = None
    invoke = subprocess.run

    def run_with_competitor(args, **kwargs):
        nonlocal staging, competing_oid
        if "pg_restore" in args:
            staging = args[args.index("--dbname") + 1]
        if "psql" in args and any("ALTER DATABASE" in arg for arg in args):
            admin.execute(sql.SQL("CREATE DATABASE {} TEMPLATE template0").format(sql.Identifier(target)))
            competing_oid = admin.execute("SELECT oid FROM pg_database WHERE datname=%s", (target,)).fetchone()
        return invoke(args, **kwargs)

    try:
        with patch("ops.archive.subprocess.run", side_effect=run_with_competitor):
            try:
                restore(container, target, directory)
            except subprocess.CalledProcessError:
                pass
            else:
                raise AssertionError("Competing destination was not protected")
        assert competing_oid and competing_oid == admin.execute(
            "SELECT oid FROM pg_database WHERE datname=%s", (target,)).fetchone()
        assert staging and not admin.execute("SELECT 1 FROM pg_database WHERE datname=%s", (staging,)).fetchone()
        print("PASS: concurrently created destination retained, losing restore removed its staging database")
    finally:
        admin.execute(sql.SQL("DROP DATABASE IF EXISTS {}").format(sql.Identifier(target)))


def exercise(db):
    container = os.environ.get("VELA_TEST_PG_CONTAINER", "vela-repair-pg")
    source = db.info.dbname
    target = "Vela_restored_test_" + uuid4().hex
    dsn = os.environ["VELA_DATABASE_URL"]
    base = dsn.rsplit("/", 1)[0] + "/"
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    now = datetime.now(timezone.utc) - timedelta(days=2)
    path = "/v1/sessions/" + str(uuid4())
    body = {"turns": [
        {"at": now.isoformat(), "role": "assistant", "text": "Try saying 'at ease'."},
        {"at": now.isoformat(), "role": "user",
         "text": "Mae lives in Lima. Mae is my new speaking partner. Our speaking practice is on 2026-01-25."},
        {"at": (now + timedelta(hours=1)).isoformat(), "role": "user",
         "text": "Our speaking practice is cancelled."},
    ]}
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client, TemporaryDirectory() as folder:
        response = client.put(path, json=body)
        response.raise_for_status()
        city_entry = next(f for f in client.get("/v1/facts").json()["items"] if f["key"] == "mae/home_city")
        client.patch("/v1/facts/" + city_entry["version"], headers={"If-Match": f'"{city_entry["version"]}"'},
                     json={"value": "Oslo"}).raise_for_status()
        extra = dict(body["turns"][1], text="Finn lives in Tours.")
        client.put("/v1/sessions/" + str(uuid4()), json={"turns": [extra]}).raise_for_status()
        erased = next(f["version"] for f in client.get("/v1/facts").json()["items"] if f["key"] == "finn/home_city")
        client.delete("/v1/facts/" + erased, headers={"If-Match": f'"{erased}"'}).raise_for_status()
        client.put("/v1/vocab/targets/commute", json={"meaning_zh": "通勤"}).raise_for_status()
        when = datetime.now(timezone.utc) + timedelta(seconds=1)
        vocab_call = "/v1/sessions/" + str(uuid4())
        practice = {"practice_terms": ["commute"], "turns": [
            {"role": role, "text": line, "at": (when + timedelta(seconds=i)).isoformat()}
            for i, (role, line) in enumerate([("assistant", "How long is your commute?"),
                                              ("user", "commute 是什么意思？"), ("assistant", "这里指通勤。"),
                                              ("user", "我想…喘口气，用英语怎么说？"), ("assistant", "Catch my breath?")])]}
        client.put(vocab_call, json=practice).raise_for_status()
        offered, = client.get("/v1/vocab/borrowed", params={"session_id":vocab_call.rsplit("/", 1)[1]}).json()["items"]
        client.put("/v1/vocab/targets/catch my breath", json={"selected":False}).raise_for_status()
        client.put("/v1/vocab/borrowed/" + offered["id"] + "/accept").raise_for_status()
        borrowed_path = "/v1/vocab/targets/catch my breath/borrowed"
        prior_source, = client.get(borrowed_path).json()["items"]
        assert prior_source["session_id"] == offered["session_id"] and prior_source["fragment"] == "Catch my breath"
        review = str(uuid4())
        review_path = "/v1/vocab/targets/commute/reviews/"
        rating = {"rating": "again", "previous_review": None}
        original_review = client.put(review_path + review, json=rating)
        original_review.raise_for_status()
        progress = client.get("/v1/vocab/targets/commute/practice").json()["items"]
        assert len(progress) == 1 and all(progress[0][k] for k in
                ("assistant_contextual_use", "assistant_teaching", "asked_meaning"))
        expected = contents(db)
        assert [len(rows) for rows in expected.values()] == [5, 4, 3, 1,
            len(migrate.migration_files()), 1, 2, 1, 1, 1, 1]
        directory = Path(folder) / "backup"
        backup(container, source, directory)
        try:
            backup(container, source, directory)
        except FileExistsError:
            pass
        else:
            raise AssertionError("Overwrote existing backup")

        # A damaged file must fail before a target is even created.
        digest = directory / "sha256"
        valid = digest.read_bytes()
        digest.write_text("0" * 64)
        try:
            restore(container, target, directory)
        except ValueError as exc:
            assert "checksum" in str(exc)
        else:
            raise AssertionError("Accepted damaged backup")
        digest.write_bytes(valid)
        with psycopg.connect(base + "postgres", autocommit=True) as admin:
            assert not admin.execute("SELECT 1 FROM pg_database WHERE datname=%s", (target,)).fetchone()
            # An invalid archive can have a matching checksum. The failed import
            # must leave the final name available for the user's next attempt.
            bad = Path(folder) / "invalid-export"
            bad.mkdir()
            damaged = b"incomplete fixture archive"
            (bad / "vela.dump").write_bytes(damaged)
            (bad / "sha256").write_text(sha256(damaged).hexdigest(), encoding="ascii")
            def exists(name):
                return bool(admin.execute("SELECT 1 FROM pg_database WHERE datname=%s", (name,)).fetchone())
            invoke = subprocess.run
            visible = []
            imported = set()
            def checked_run(args, **kwargs):
                if "pg_restore" in args:
                    imported.add(args[args.index("--dbname") + 1])
                    visible.append(exists(target))
                return invoke(args, **kwargs)
            try:
                with patch("ops.archive.subprocess.run", side_effect=checked_run):
                    try:
                        restore(container, target, bad)
                    except subprocess.CalledProcessError:
                        pass
                    else:
                        raise AssertionError("Unusable archive was accepted")
                    clean_failure = not any(exists(name) for name in imported | {target})
                    # Count the natural retry even if the previous build left a target behind.
                    try:
                        restore(container, target, directory)
                    except (FileExistsError, subprocess.CalledProcessError):
                        retried = False
                    else:
                        retried = True
                print("target absent during import / clean failure / same-name retry:",
                      bool(visible) and not any(visible), clean_failure, retried, flush=True)
                assert visible == [False, False] and clean_failure and retried
                assert exists(target) and not any(exists(name) for name in imported - {target})
                check_concurrent_destination(container, admin, directory)
                try:
                    restore(container, target, directory)
                except (FileExistsError, subprocess.CalledProcessError):
                    pass
                else:
                    raise AssertionError("Accepted existing target")
                os.environ["VELA_DATABASE_URL"] = base + target
                with psycopg.connect(base + target) as restored:
                    assert contents(restored) == expected
                    for at, goal in [(now, "2026-01-25"), (now + timedelta(hours=1), None)]:
                        assert restored.execute("SELECT fact_value FROM vela.latest_revision('user/practice_date',%s)",
                                                (at,)).fetchone() == (goal,)
                    city = client.post("/v1/recall", json={"question": "我现在的口语搭档住哪儿？"}).json()
                    assert city["answer"] == "Oslo" and city["evidence"][1]["source"] == "owner"
                    assert client.post("/v1/recall", json={"question": "Mae"}).json()["evidence"]
                    assert client.put(path, json=body).json() == response.json()
                    assert client.get("/v1/vocab/targets/commute/practice").json()["items"] == progress
                    assert client.get(borrowed_path).json()["items"] == [prior_source]
                    example = client.get("/v1/vocab/targets/commute/examples").json()["items"][0]
                    assert example["assistant_first"] is True and example["session_id"] == vocab_call.rsplit("/", 1)[1]
                    assert client.get("/v1/vocab/plan").json()["items"][0]["chat_gloss_zh"] == "通勤"
                    assert client.put(review_path + review, json=rating).json() == original_review.json()
                    client.put(vocab_call, json=practice).raise_for_status()
                    assert contents(restored) == expected
                    continued = client.put(review_path + str(uuid4()), json={"rating":"recalled","previous_review":review})
                    continued.raise_for_status()
                    assert continued.json()["step"] == 1
            finally:
                os.environ["VELA_DATABASE_URL"] = dsn
                admin.execute(sql.SQL("DROP DATABASE IF EXISTS {}").format(sql.Identifier(target)))
    print("PASS: full table contents, embedding lookup, history, cancellation, replay, checksum and target isolation")


def wrong_schema(db):
    container = os.environ.get("VELA_TEST_PG_CONTAINER", "vela-repair-pg")
    target = "vela_invalid_restore_" + uuid4().hex
    with TemporaryDirectory() as folder, psycopg.connect(os.environ["VELA_DATABASE_URL"], autocommit=True) as admin:
        directory = Path(folder)
        dump = directory / "vela.dump"
        with dump.open("wb") as output:
            subprocess.run(command(container, "pg_dump", db.info.dbname, "--format=custom",
                                   "--schema-only", "--exclude-schema=vela"), stdout=output, check=True)
        (directory / "sha256").write_text(sha256(dump.read_bytes()).hexdigest(), encoding="ascii")
        try:
            try:
                restore(container, target, directory)
            except subprocess.CalledProcessError:
                pass
            published = admin.execute("SELECT 1 FROM pg_database WHERE datname=%s", (target,)).fetchone()
            print("non-Vela archive rejected before publication:", not published, flush=True)
            assert not published
        finally:
            admin.execute(sql.SQL("DROP DATABASE IF EXISTS {}").format(sql.Identifier(target)))


def vocab_schema_roundtrip(db, *, partial):
    container = os.environ.get("VELA_TEST_PG_CONTAINER", "vela-repair-pg")
    target = "vela_vocab_restore_" + uuid4().hex
    dsn = os.environ["VELA_DATABASE_URL"]
    with TemporaryDirectory() as folder, psycopg.connect(dsn, autocommit=True) as admin:
        directory = Path(folder) / "backup"
        try:
            if partial:
                directory.mkdir()
                dump = directory / "vela.dump"
                with dump.open("wb") as output:
                    subprocess.run(command(container, "pg_dump", db.info.dbname, "--format=custom",
                                           "--exclude-table=vela.vocab_review"), stdout=output, check=True)
                (directory / "sha256").write_text(sha256(dump.read_bytes()).hexdigest(), encoding="ascii")
                try:
                    restore(container, target, directory)
                except subprocess.CalledProcessError:
                    pass
                published = admin.execute("SELECT 1 FROM pg_database WHERE datname=%s", (target,)).fetchone()
                print("v12 archive missing vocabulary reviews published:", bool(published), flush=True)
                assert not published
            else:
                backup(container, db.info.dbname, directory)
                restore(container, target, directory)
                restored_dsn = dsn.rsplit("/", 1)[0] + "/" + target
                with psycopg.connect(restored_dsn) as restored:
                    assert restored.execute("SELECT to_regclass('vela.vocab_review')").fetchone() == (None,)
                    assert restored.execute("SELECT count(*) FROM vela_migration").fetchone() == (8,)
        finally:
            admin.execute(sql.SQL("DROP DATABASE IF EXISTS {}").format(sql.Identifier(target)))


if __name__ == "__main__":
    run(lambda db: vocab_schema_roundtrip(db, partial=True))
    with patch.object(migrate, "migration_files", return_value=[f for f in migrate.migration_files() if f.name < "009"]):
        run(lambda db: vocab_schema_roundtrip(db, partial=False))
    run(wrong_schema)
    run(exercise)
