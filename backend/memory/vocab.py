"""Single-owner vocabulary catalog and study endpoints."""
import csv
from functools import lru_cache
from pathlib import Path
from typing import Annotated

from fastapi import APIRouter, Query

router = APIRouter(prefix="/v1/vocab")
CATALOG = Path(__file__).parent / "data/kaoyan.csv"
SOURCE = "ECDICT ky @ 39cfb967"


@lru_cache(maxsize=1)
def exam_words():
    with CATALOG.open(encoding="utf8", newline="") as data:
        return {r["word"].casefold(): r for r in csv.DictReader(data)}


@router.get("/catalog")
def catalog(q: Annotated[str, Query(max_length=100)] = "",
            limit: Annotated[int, Query(ge=1, le=100)] = 25,
            offset: Annotated[int, Query(ge=0)] = 0):
    needle = q.strip().casefold()
    matches = [(key, row) for key, row in exam_words().items()
               if needle in key or needle in row["meaning_zh"].casefold()]
    matches.sort(key=lambda pair: (pair[0] != needle, not pair[0].startswith(needle), pair[0]))
    return {"source": SOURCE, "total": len(matches), "items": [r for _, r in matches[offset:offset + limit]],
            "next_offset": offset + limit if offset + limit < len(matches) else None}
