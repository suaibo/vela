"""Test a local bilingual similarity cutoff against near-miss wording suggestions."""
from argparse import ArgumentParser
import json
from pathlib import Path

import numpy as np

from hybrid import ROOT
from memory.inference import TextEncoder

# The positives must fit the unfinished English stem. Several negatives capture a
# related topic, a different sense, or the wrong participant in that same situation.
DEVELOPMENT = [
    ("checkup", "拖着没去", "putting off going", "dragging myself there"),
    ("delay", "往后拖", "putting it off", "dragging myself"),
    ("decision", "权衡利弊", "weigh the pros and cons", "ignore the pros and cons"),
    ("stairs", "喘口气", "catch my breath", "hold my breath"),
]
TRANSFER = [
    ("request leave", "请一天假", "take a day off", "give him a day off"),
    ("queue", "排队", "in line", "cutting in line"),
    ("flight", "改签机票", "change our flight reservation", "cancel our flight reservation"),
    ("save money", "攒钱", "save up", "spend my savings"),
]


def evaluate(output):
    encoder = TextEncoder(ROOT / ".bench-env")
    rows = []
    for name, chinese, fitting, wrong in DEVELOPMENT + TRANSFER:
        query = encoder.encode("query: " + chinese)
        def cosine(phrase):
            return float(np.dot(query, encoder.encode("passage: " + phrase)))
        rows.append(dict(case=name, idea=chinese, fitting=fitting, wrong=wrong,
                         fitting_cosine=cosine(fitting), wrong_cosine=cosine(wrong)))

    # Choose the most permissive strict cutoff that rejects all development
    # negatives. Apply that exact cutoff to the other topics without retuning.
    cutoff = max(row["wrong_cosine"] for row in rows[:len(DEVELOPMENT)])
    def metrics(group):
        return {
            "cases": len(group),
            "fitting_ranked_higher": sum(row["fitting_cosine"] > row["wrong_cosine"] for row in group),
            "fitting_accepted": sum(row["fitting_cosine"] > cutoff for row in group),
            "wrong_accepted": sum(row["wrong_cosine"] > cutoff for row in group),
        }
    result = {"cutoff_exclusive": cutoff, "development": metrics(rows[:len(DEVELOPMENT)]),
              "transfer": metrics(rows[len(DEVELOPMENT):]), "rows": rows}
    if output:
        output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf8", newline="\n")
    print(json.dumps({k: v for k, v in result.items() if k != "rows"}))


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    evaluate(parser.parse_args().output)
