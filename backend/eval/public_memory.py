"""Measure evidence returned by the personal backend on a fixed LongMemEval sample."""
import argparse
from collections import defaultdict
from datetime import datetime, timedelta, timezone
from hashlib import sha256
import json
import os
from pathlib import Path
from secrets import token_urlsafe
from urllib.request import urlopen
from uuid import NAMESPACE_URL, uuid5

from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory.api import app


REVISION = "98d7416c24c778c2fee6e6f3006e7a073259d48f"
URL = f"https://huggingface.co/datasets/xiaowu0162/longmemeval-cleaned/resolve/{REVISION}/longmemeval_oracle.json"
CHECKSUM = "821a2034d219ab45846873dd14c14f12cfe7776e73527a483f9dac095d38620c"


def sample(content):
    if sha256(content).hexdigest() != CHECKSUM:
        raise ValueError("Unexpected LongMemEval data version")
    buckets = defaultdict(list)
    for row in json.loads(content):
        bucket = "abstention" if row["question_id"].endswith("_abs") else row["question_type"]
        buckets[bucket].append(row)
    if len(buckets) != 7 or min(map(len, buckets.values())) < 2:
        raise ValueError("LongMemEval question strata changed")
    return [row for bucket in sorted(buckets) for row in sorted(
        buckets[bucket], key=lambda item: sha256(item["question_id"].encode()).digest())[:2]]


def at_utc(value):
    return datetime.strptime(value, "%Y/%m/%d (%a) %H:%M").replace(tzinfo=timezone.utc)


def exercise(db, row):
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    mapped = {}
    inputs = zip(row["haystack_dates"], row["haystack_session_ids"], row["haystack_sessions"], strict=True)
    saved = 0
    future = []
    cutoff = at_utc(row["question_date"])
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        def ingest(start, source, messages):
            session = uuid5(NAMESPACE_URL, f"{URL}/{row['question_id']}/{source}")
            mapped[str(session)] = source
            # The writer sees only speaker, original text and chronology.
            turns = [{"role": message["role"], "text": message["content"],
                      "at": (start + timedelta(microseconds=i)).isoformat()}
                     for i, message in enumerate(messages)]
            result = client.put(f"/v1/sessions/{session}", json={"turns": turns})
            result.raise_for_status()
            return result.json()["saved"]

        def recall():
            response = client.post("/v1/recall", json={"question": row["question"]})
            response.raise_for_status()
            result = response.json()
            sources = {mapped[e["source_session"]] for e in result["evidence"] if "source_session" in e}
            return result, sources

        for date, source, messages in sorted(inputs, key=lambda s: at_utc(s[0])):
            start = at_utc(date)
            if start > cutoff:
                future.append((start, source, messages))
            else:
                saved += ingest(start, source, messages)
        recalled, returned = recall()
        eligible = set(mapped.values())
        gold = set(row["answer_session_ids"])
        stored = {mapped[str(s)] for s, in db.execute("SELECT DISTINCT source_session_id FROM vela.fact_event")}
        # Also measure the complete official oracle when timestamps disagree.
        additional = sum(ingest(*item) for item in future)
        full, returned_full = recall() if future else (recalled, returned)
    return {
        "id": row["question_id"], "type": row["question_type"], "abstention": row["question_id"].endswith("_abs"),
        "sessions": len(eligible), "later_sessions_excluded": len(future), "facts": saved,
        "status": recalled["status"], "evidence_rows": len(recalled["evidence"]),
        "eligible_gold_sources": len(gold & eligible),
        "gold_sources": len(gold), "sources_with_any_fact": len(gold & stored), "recalled_gold_sources": len(gold & returned),
        "full_oracle_facts": saved + additional, "full_oracle_status": full["status"],
        "full_oracle_recalled_gold_sources": len(gold & returned_full),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    dataset = parser.add_mutually_exclusive_group(required=True)
    dataset.add_argument("--file", type=Path, help="Use an existing pinned oracle JSON")
    dataset.add_argument("--download", action="store_true", help="Read the pinned public oracle JSON into memory")
    parser.add_argument("--output", type=Path, help="Write only case IDs, counts and statuses")
    args = parser.parse_args()
    if args.file:
        content = args.file.read_bytes()
    else:
        with urlopen(URL, timeout=90) as stream:
            content = stream.read()
    cases = sample(content)
    del content
    rows = []
    for case in cases:
        run(lambda db: rows.append(exercise(db, case)))
        print(json.dumps(rows[-1]), flush=True)
    if args.output:
        args.output.write_text(json.dumps({"revision": REVISION, "cases": rows}, indent=2) + "\n", encoding="utf8")
