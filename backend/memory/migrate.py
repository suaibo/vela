"""Apply Vela migrations to the configured PostgreSQL database."""
import os
from pathlib import Path

import psycopg


def migration_files():
    return sorted((Path(__file__).resolve().parents[1] / "migrations").glob("*.sql"))


def migrate():
    with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as db:
        db.execute("SELECT pg_advisory_xact_lock(731820)")
        db.execute("CREATE TABLE IF NOT EXISTS vela_migration (name text PRIMARY KEY)")
        for file in migration_files():
            if db.execute("SELECT 1 FROM vela_migration WHERE name=%s", (file.name,)).fetchone():
                continue
            sql = file.read_text(encoding="utf-8").strip()
            db.execute(sql.removeprefix("BEGIN;").removesuffix("COMMIT;"))
            db.execute("INSERT INTO vela_migration VALUES (%s)", (file.name,))


if __name__ == "__main__":
    migrate()
