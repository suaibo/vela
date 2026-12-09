"""Offline exam vocabulary with source attested spelling variants."""
import csv
from functools import lru_cache
from pathlib import Path


@lru_cache(maxsize=1)
def exam_words():
    with (Path(__file__).parent / "data/kaoyan.csv").open(encoding="utf8", newline="") as data:
        return {r["word"].casefold(): r for r in csv.DictReader(data)}


def conversation_gloss(term, meaning):
    """Keep a chosen sense while omitting the catalog's full dictionary entry."""
    entry = exam_words().get(term)
    return "" if entry and meaning == entry["meaning_zh"] else meaning
