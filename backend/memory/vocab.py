"""Single-owner vocabulary catalog and study endpoints."""
import os
import re
from typing import Annotated, Literal

from fastapi import APIRouter, HTTPException, Query
import psycopg
from psycopg.rows import dict_row
from pydantic import BaseModel, ConfigDict, Field
from .lexicon import exam_words

router = APIRouter(prefix="/v1/vocab")
SOURCE = "ECDICT ky @ 39cfb967"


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


class Target(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    meaning_zh: str = Field(default="", max_length=240)
    phonetic: str = Field(default="", max_length=100)
    example_en: str = Field(default="", max_length=300)
    selected: bool = True
    self_status: Literal["queued", "spokenInChat", "naturalized"] = "queued"


def term_key(word):
    key = " ".join(word.lower().replace("’", "'").split())
    if len(key) > 100 or not re.fullmatch(r"[a-z]+(?:['-][a-z]+)*(?: [a-z]+(?:['-][a-z]+)*){0,5}", key):
        raise HTTPException(422, "Expected an English word or a phrase of up to six words")
    return key


def connection():
    return psycopg.connect(os.environ["VELA_DATABASE_URL"], row_factory=dict_row)


def target_item(row):
    return {**row, "source": "kaoyan" if row["term"] in exam_words() else "custom"}


@router.put("/targets/{word}")
def put_target(word: str, body: Target):
    key = term_key(word)
    entry = exam_words().get(key, {})
    meaning = body.meaning_zh or entry.get("meaning_zh", "")
    with connection() as db:
        row = db.execute("""INSERT INTO vela.vocab_target (term,meaning_zh,phonetic,example_en,selected,self_status)
                         VALUES (%s,%s,%s,%s,%s,%s) ON CONFLICT (term) DO UPDATE SET
                         (meaning_zh,phonetic,example_en,selected,self_status) =
                         (excluded.meaning_zh,excluded.phonetic,excluded.example_en,excluded.selected,excluded.self_status),
                         updated_at = CASE WHEN (vocab_target.meaning_zh,vocab_target.phonetic,vocab_target.example_en,
                           vocab_target.selected,vocab_target.self_status) IS DISTINCT FROM (excluded.meaning_zh,excluded.phonetic,
                           excluded.example_en,excluded.selected,excluded.self_status) THEN now() ELSE vocab_target.updated_at END
                         RETURNING *""", (key, meaning, body.phonetic or entry.get("phonetic", ""),
                                          body.example_en, body.selected, body.self_status)).fetchone()
    return target_item(row)


@router.delete("/targets/{word}")
def delete_target(word: str):
    with connection() as db:
        db.execute("DELETE FROM vela.vocab_target WHERE term=%s", (term_key(word),))
    return {"removed": True}


@router.get("/targets")
def targets(limit: Annotated[int, Query(ge=1, le=100)] = 50,
            after: Annotated[str, Query(max_length=100)] = ""):
    with connection() as db:
        rows = db.execute("SELECT * FROM vela.vocab_progress WHERE term > %s ORDER BY term LIMIT %s",
                          (after, limit + 1)).fetchall()
    return {"items": [target_item(r) for r in rows[:limit]],
            "next": rows[limit - 1]["term"] if len(rows) > limit else None}


@router.get("/plan")
def plan():
    with connection() as db:
        rows = db.execute("""SELECT * FROM vela.vocab_progress WHERE selected
                          ORDER BY last_practiced_at ASC NULLS FIRST, updated_at DESC, term LIMIT 3""").fetchall()
    return {"items": [target_item(r) for r in rows]}


@router.get("/targets/{word}/practice")
def practice_history(word: str, limit: Annotated[int, Query(ge=1, le=100)] = 25):
    key = term_key(word)
    with connection() as db:
        if not db.execute("SELECT 1 FROM vela.vocab_target WHERE term=%s", (key,)).fetchone():
            raise HTTPException(404, "Unknown vocabulary target")
        rows = db.execute("""SELECT session_id, practiced_at, assistant_mentioned, asked_meaning,
                          repeated, used_in_sentence FROM vela.vocab_practice WHERE term=%s
                          ORDER BY practiced_at DESC, session_id LIMIT %s""", (key, limit)).fetchall()
    return {"items": rows}
