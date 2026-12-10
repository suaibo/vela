"""Owner-facing, content-free dependency checks for an on-demand memory service."""
import math
import os

import psycopg

from .inference import model_ready
from .migrate import migration_files


def database_ready():
    with psycopg.connect(os.environ["VELA_DATABASE_URL"], connect_timeout=2,
                         options="-c statement_timeout=2000") as db:
        applied = {r[0] for r in db.execute("SELECT name FROM public.vela_migration")}
        if applied != {file.name for file in migration_files()}:
            return False
        db.execute("""SELECT e.fact_key, v.embedding <=> v.embedding, s.request_hash, s.submission_digest, s.duration_seconds, s.finished_at, c.request_id, t.term
                      FROM vela.fact_event e JOIN vela.fact_embedding v USING(event_id)
                      CROSS JOIN vela.session_receipt s CROSS JOIN vela.fact_creation c CROSS JOIN vela.taught_term t LIMIT 0""")
        db.execute("""SELECT p.used_sessions, h.planned, e.sentence, e.revision, e.assistant_first, b.fragment, b.saved, r.due_at
                      FROM vela.vocab_progress p CROSS JOIN vela.vocab_practice h
                      CROSS JOIN vela.vocab_example e CROSS JOIN vela.vocab_borrow b
                      CROSS JOIN vela.vocab_review r LIMIT 0""")
        return True


def dependencies(encoder):
    def embedding_ready():
        vector = encoder().encode("query: ready")
        return len(vector) == 384 and all(map(math.isfinite, vector))

    checks = {}
    for name, probe in (("database", database_ready), ("extraction", model_ready), ("embedding", embedding_ready)):
        # A probe failure is observable, but paths, credentials and native/model errors stay local.
        try:
            checks[name] = probe()
        except Exception:
            checks[name] = False
    return checks
