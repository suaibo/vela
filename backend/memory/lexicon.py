"""Offline exam vocabulary with source attested spelling variants."""
import csv
from functools import lru_cache
from pathlib import Path


@lru_cache(maxsize=1)
def exam_words():
    with (Path(__file__).parent / "data/kaoyan.csv").open(encoding="utf8", newline="") as data:
        return {r["word"].casefold(): r for r in csv.DictReader(data)}
