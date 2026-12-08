"""Recompute headline metrics from the saved per-query observations (stdlib)."""

from collections import Counter
from statistics import median
from extract import load


def describe(title, rows, questions):
    expected = {qid: answer for qid, _, _, answer, _ in questions}
    if Counter(r["question"] for r in rows) != Counter(expected.keys()):
        raise ValueError(f"{title}: missing or duplicate question results")
    hits, supported, abstained, latency = 0, [], 0, []
    for row in rows:
        target = expected[row["question"]]
        correct = row["answer"].strip().casefold() == target.casefold()
        if correct != row["correct"]:
            raise ValueError(f"Inconsistent answer score: {row['question']}")
        hits += correct
        abstained += correct and target == "unknown"
        if "retrieval_ms" in row:
            latency.append(row["retrieval_ms"])
        if row.get("all_evidence_at_3") is not None:
            supported.append(row["all_evidence_at_3"])
    coverage = f"{sum(supported)}/{len(supported)}" if supported else "n/a"
    timing = f"{median(latency):.2f} ms" if latency else "n/a"
    print(f"{title:24} answer {hits}/{len(rows)} | evidence {coverage} | "
          f"unknown {abstained}/{list(expected.values()).count('unknown')} | retrieval {timing}")


if __name__ == "__main__":
    questions = load("questions.json")
    result = load("results-predicted.json")["extraction"]
    print("Extraction:", result["matched"], "matched;", result["predicted"], "predicted;", result["gold"], "gold.")
    for source in ["predicted", "labels"]:
        queries = load(f"results-{source}.json")["queries"]
        for engine in ["pgvector", "graphiti"]:
            describe(f"{source} / {engine}", [r for r in queries if r["engine"] == engine], questions)
    native = load("results-native.json")
    describe("predicted / add_episode", native["queries"], questions)
    print("Native ingestion:", len(native["episodes"]), "episodes;", native["ingestion_calls"], "model requests.")
    revised = load("results-postgres-v2.json")
    counts = revised["extraction"]
    print("Revised extraction:", counts["matched"], "matched;", counts["predicted"], "predicted;", counts["gold"], "gold.")
    for path in ("extract_only", "complete"):
        describe("PostgreSQL / " + path, [r for r in revised["queries"] if r["path"] == path], questions)
