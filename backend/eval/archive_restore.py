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
from ops.archive import backup, command, restore


def contents(db):
    tables = ["vela.fact_event", "vela.fact_embedding", "vela.session_receipt",
              "vela.taught_term", "public.vela_migration", "vela.forgotten_fact"]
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
        expected = contents(db)
        assert [len(rows) for rows in expected.values()] == [5, 4, 2, 1,
            len(list((ROOT / "backend/migrations").glob("*.sql"))), 1]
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
                    assert contents(restored) == expected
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


if __name__ == "__main__":
    run(wrong_schema)
    run(exercise)
