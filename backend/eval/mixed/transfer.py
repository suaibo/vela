"""Run frozen synthetic paraphrases through the current writer; grade after inference."""
import argparse
from collections import Counter

from replay_extract import extract_updates
from extract import ask, load, save


def main(output):
    cases = load("transfer.json")
    results = []
    for case, text, expected in cases:
        predicted = extract_updates([{"role": "user", "text": text}], "2027-04-01", ask)
        def count(rows):
            return Counter(tuple(x.casefold() if isinstance(x, str) else x for x in row) for row in rows)
        actual, gold = count(predicted), count(expected)
        results.append(dict(case=case, predicted=predicted, correct=actual == gold,
                            matched=sum((actual & gold).values()), gold=len(expected)))
    save(output, results)
    print("cases", sum(r["correct"] for r in results), "/", len(cases),
          "matched", sum(r["matched"] for r in results), "predictions", sum(len(r["predicted"]) for r in results))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", choices=["transfer-first.json", "transfer-regression.json"])
    main(parser.parse_args().output)
