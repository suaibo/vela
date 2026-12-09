"""Back up a dedicated local Vela Postgres database or restore into a new database."""
import argparse
import hashlib
import hmac
from pathlib import Path
import re
import subprocess


def command(container, executable, database, *options, stream=False):
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", container):
        raise ValueError("Invalid container name")
    if not re.fullmatch(r"[a-zA-Z_][a-zA-Z0-9_]{0,62}", database):
        raise ValueError("Expected a simple database name")
    target = ["--dbname", database] if executable == "pg_restore" else ["--", database]
    return ["docker", "exec", *(["-i"] if stream else []), container,
            executable, "--username=postgres", *options, *target]


def backup(container, database, directory):
    # Fail early if the named database is not a migrated Vela database.
    subprocess.run(command(container, "psql", database, "-XAt", "-v", "ON_ERROR_STOP=1",
                           "-c", "SELECT 1 FROM vela.session_receipt LIMIT 0"),
                   stdout=subprocess.DEVNULL, check=True)
    directory.mkdir(mode=0o700)
    dump = directory / "vela.dump"
    with dump.open("xb") as output:
        subprocess.run(command(container, "pg_dump", database, "--format=custom"), stdout=output, check=True)
    with dump.open("rb") as archive:
        digest = hashlib.file_digest(archive, "sha256").hexdigest()
    # Publishing the digest last keeps an interrupted backup visibly incomplete.
    (directory / "sha256").write_text(digest + "\n", encoding="ascii")


def restore(container, database, directory):
    digest = (directory / "sha256").read_text(encoding="ascii").strip()
    with (directory / "vela.dump").open("rb") as archive:
        if not hmac.compare_digest(hashlib.file_digest(archive, "sha256").hexdigest(), digest):
            raise ValueError("Archive checksum mismatch")
        archive.seek(0)
        # createdb rejects an existing destination. Never perform an in-place restore.
        subprocess.run(command(container, "createdb", database, "--template=template0"), check=True)
        subprocess.run(command(container, "pg_restore", database, "--single-transaction",
                               "--exit-on-error", "--no-owner", "--no-privileges", stream=True),
                       stdin=archive, check=True)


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
