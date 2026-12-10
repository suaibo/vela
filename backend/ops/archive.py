"""Back up a dedicated local Vela Postgres database or restore into a new database."""
import argparse
import hashlib
import hmac
from pathlib import Path
import re
import subprocess
from uuid import uuid4


def check_database_name(database):
    if not re.fullmatch(r"[a-zA-Z_][a-zA-Z0-9_]{0,62}", database):
        raise ValueError("Expected a simple database name")


def command(container, executable, database, *options, stream=False):
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", container):
        raise ValueError("Invalid container name")
    check_database_name(database)
    target = ["--dbname", database] if executable == "pg_restore" else ["--", database]
    return ["docker", "exec", *(["-i"] if stream else []), container,
            executable, "--username=postgres", *options, *target]


def check_memory_schema(container, database):
    # A legacy backup can predate the vocabulary tables. A database which
    # declares those migrations must be able to serve the corresponding reads.
    check_vocab = """
        DO $$
        DECLARE applied text[];
        BEGIN
            IF to_regclass('public.vela_migration') IS NULL THEN RETURN; END IF;
            SELECT array_agg(name) INTO applied FROM public.vela_migration;
            IF '009_vocab_target.sql' = ANY(applied) THEN
                PERFORM term, meaning_zh, selected FROM vela.vocab_target LIMIT 0;
            END IF;
            IF '010_vocab_practice.sql' = ANY(applied) THEN
                PERFORM term, session_id, asked_meaning FROM vela.vocab_practice LIMIT 0;
                PERFORM term, used_sessions FROM vela.vocab_progress LIMIT 0;
            END IF;
            IF '011_vocab_review.sql' = ANY(applied) THEN
                PERFORM review_id, previous_review, step, due_at FROM vela.vocab_review LIMIT 0;
            END IF;
            IF '012_vocab_assistant_use.sql' = ANY(applied) THEN
                PERFORM assistant_contextual_use, assistant_teaching FROM vela.vocab_practice LIMIT 0;
                PERFORM assistant_context_sessions, assistant_teaching_sessions FROM vela.vocab_progress LIMIT 0;
            END IF;
            IF '013_vocab_examples.sql' = ANY(applied) THEN
                PERFORM planned FROM vela.vocab_practice LIMIT 0;
                PERFORM term, kind, sentence, revision FROM vela.vocab_example LIMIT 0;
            END IF;
            IF '014_vocab_borrow.sql' = ANY(applied) THEN
                PERFORM term, fragment, offered_at, saved FROM vela.vocab_borrow LIMIT 0;
            END IF;
            IF '015_vocab_assistant_first.sql' = ANY(applied) THEN
                PERFORM assistant_first FROM vela.vocab_example LIMIT 0;
            END IF;
            IF '017_owner_fact_creation.sql' = ANY(applied) THEN
                PERFORM request_id, event_id FROM vela.fact_creation LIMIT 0;
            END IF;
            IF '018_call_timing.sql' = ANY(applied) THEN
                PERFORM finished_at, duration_seconds FROM vela.session_receipt LIMIT 0;
            END IF;
        END $$;
    """
    subprocess.run(command(container, "psql", database, "-XAt", "-v", "ON_ERROR_STOP=1",
                           "-c", "SELECT session_id FROM vela.session_receipt LIMIT 0",
                           "-c", "SELECT fact_key FROM vela.fact_event LIMIT 0",
                           "-c", check_vocab),
                   stdout=subprocess.DEVNULL, check=True)


def backup(container, database, directory):
    check_memory_schema(container, database)
    directory.mkdir(mode=0o700)
    dump = directory / "vela.dump"
    with dump.open("xb") as output:
        subprocess.run(command(container, "pg_dump", database, "--format=custom"), stdout=output, check=True)
    with dump.open("rb") as archive:
        digest = hashlib.file_digest(archive, "sha256").hexdigest()
    # Publishing the digest last keeps an interrupted backup visibly incomplete.
    (directory / "sha256").write_text(digest + "\n", encoding="ascii")


def restore(container, database, directory):
    check_database_name(database)
    digest = (directory / "sha256").read_text(encoding="ascii").strip()
    with (directory / "vela.dump").open("rb") as archive:
        if not hmac.compare_digest(hashlib.file_digest(archive, "sha256").hexdigest(), digest):
            raise ValueError("Archive checksum mismatch")
        archive.seek(0)
        # The destination is a validated simple identifier; preserve its case at rename.
        existing = subprocess.run(command(container, "psql", "postgres", "-XAt", "-v", "ON_ERROR_STOP=1",
                                  "-c", f"SELECT 1 FROM pg_database WHERE datname='{database}'"),
                                  stdout=subprocess.PIPE, check=True)
        if existing.stdout.strip():
            raise FileExistsError(f"Restore destination already exists: {database}")
        staging = "vela_restore_stage_" + uuid4().hex
        subprocess.run(command(container, "createdb", staging, "--template=template0"), check=True)
        try:
            subprocess.run(command(container, "pg_restore", staging, "--single-transaction",
                                   "--exit-on-error", "--no-owner", "--no-privileges", stream=True),
                           stdin=archive, check=True)
            check_memory_schema(container, staging)
            # A competing publisher wins or loses here. Never drop/replace the final name.
            subprocess.run(command(container, "psql", "postgres", "-Xq", "-v", "ON_ERROR_STOP=1",
                                   "-c", f'ALTER DATABASE "{staging}" RENAME TO "{database}"'), check=True)
        except BaseException as error:
            try:
                subprocess.run(command(container, "dropdb", staging, "--if-exists"), check=True)
            except (OSError, subprocess.CalledProcessError) as cleanup_error:
                error.add_note(f"Check temporary database {staging} after reconnecting: {cleanup_error}")
            raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=("backup", "restore"))
    parser.add_argument("database", help="Dedicated source database or a new restore database")
    parser.add_argument("directory", type=Path, help="Private backup directory, created by backup")
    parser.add_argument("--container", default="vela-personal-db")
    args = parser.parse_args()
    (backup if args.operation == "backup" else restore)(args.container, args.database, args.directory)


if __name__ == "__main__":
    main()
