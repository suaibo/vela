"""Score two PostgreSQL paths on the frozen questions in an isolated transaction."""

from pathlib import Path
import sys
from uuid import NAMESPACE_URL, uuid5

import psycopg

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from memory.postgres import nearest, structured_answer, write_fact
from check_memory_changes import check_changes
from compare import Encoder, extraction_metrics, read_answer, signature, stamp
from extract import load, save


def evaluate():
    rows = load("predicted-postgres-v2.json")
    days = {session: stamp(day) for session, day, _ in load("sessions.json")}
    gold = load("labels.json")
    encoder = Encoder(Path(".bench-env"))
    outcomes = []
    sources = {}
    with psycopg.connect("postgresql://postgres@127.0.0.1:56438/postgres") as db:
        with db.transaction(force_rollback=True):
            # Refuse an existing schema; this runner never resets a database.
            if db.execute("SELECT to_regnamespace('vela')").fetchone()[0] is not None:
                raise RuntimeError("Use an empty evaluation database.")
            for script in sorted((Path(__file__).resolve().parents[2] / "migrations").glob("*.sql")):
                sql = script.read_text(encoding="utf-8").strip()
                # Transaction ownership stays with this runner.
                db.execute(sql.removeprefix("BEGIN;").removesuffix("COMMIT;"))
            check_changes(db)
            for session, subject, field, value in rows:
                source = uuid5(NAMESPACE_URL, f"vela-fixture/{session}")
                sources[source] = session
                event = uuid5(source, repr((subject, field, value)))
                text = f"{subject} | {field.replace('_', ' ')} | {value}"
                vector = encoder.encode("passage: " + text) if value is not None else None
                write_fact(db, event, source, subject, field, value, days[session], vector)
            for qid, day, question, expected, keys in load("questions.json"):
                at = stamp(day).replace(hour=23)
                vector = encoder.encode("query: " + question)
                ranked = nearest(db, vector, at)
                texts = []
                for _, key, val in ranked:
                    subject, field, *_ = key.split("/")
                    # Match the baseline's surface spelling for the shared reader.
                    owner = next(row[1] for row in rows if row[1].lower() == subject)
                    texts.append(f"{owner} | {field.replace('_', ' ')} | {val}")
                baseline_reader = read_answer(question, texts)
                resolved = structured_answer(db, question, at)
                paths = [("extract_only", baseline_reader, ranked, "vector"),
                         ("complete", *(resolved or (baseline_reader, ranked)), "structured" if resolved else "vector")]
                for path, answer, evidence, method in paths:
                    facts = []
                    for source, key, val in evidence:
                        subject, field, *_ = key.split("/")
                        facts.append([sources[source], subject, field, val])
                    supplied = {signature(row) for row in facts}
                    required = {signature(gold[i]) for i in keys}
                    outcomes.append({"question": qid, "path": path, "method": method, "answer": answer,
                                     "correct": answer.strip().casefold() == expected.casefold(),
                                     "evidence": facts, "all_evidence_at_3": required <= supplied if keys else None})
                print(qid, "finished", flush=True)
    save("results-postgres-transfer-fix.json", {"extraction": extraction_metrics(rows, gold), "queries": outcomes})


if __name__ == "__main__":
    evaluate()
