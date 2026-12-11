"""Single-owner vocabulary catalog and study endpoints."""
from datetime import timedelta
import os
import re
from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Header, HTTPException, Query
import psycopg
from psycopg.rows import dict_row
from pydantic import BaseModel, ConfigDict, Field
from .lexicon import conversation_gloss, exam_words
from .vocab_practice import SENTENCES
from .vocab_matching import term_pattern
from .vocab_borrow import wording_hint

router = APIRouter(prefix="/v1/vocab")
SOURCE = "ECDICT ky @ 39cfb967"


class WordingRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    utterance: str = Field(min_length=1, max_length=800)
    context: str = Field(default="", max_length=240)


@router.post("/wording")
def complete_wording(body: WordingRequest):
    return wording_hint(body.utterance, context=body.context)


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


SelfStatus = Literal["queued", "spokenInChat", "naturalized"]


class Target(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    meaning_zh: str = Field(default="", max_length=240)
    phonetic: str = Field(default="", max_length=100)
    example_en: str = Field(default="", max_length=300)
    selected: bool = True
    self_status: SelfStatus = "queued"


def term_key(word):
    key = " ".join(word.lower().replace("’", "'").split())
    if len(key) > 100 or not re.fullmatch(r"[a-z]+(?:['-][a-z]+)*(?: [a-z]+(?:['-][a-z]+)*){0,5}", key):
        raise HTTPException(422, "Expected an English word or a phrase of up to six words")
    return key


def connection():
    return psycopg.connect(os.environ["VELA_DATABASE_URL"], row_factory=dict_row)


def target_item(row):
    return {**row, "source": "kaoyan" if row["term"] in exam_words() else "custom",
            "chat_gloss_zh": conversation_gloss(row["term"], row["meaning_zh"])}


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
    key = term_key(word)
    with connection() as db:
        db.execute("DELETE FROM vela.vocab_borrow WHERE term=%s", (key,))
        db.execute("DELETE FROM vela.vocab_target WHERE term=%s", (key,))
    return {"removed": True}


@router.get("/targets")
def targets(limit: Annotated[int, Query(ge=1, le=100)] = 50,
            after: Annotated[str, Query(max_length=100)] = "",
            q: Annotated[str, Query(max_length=100)] = "", selected: bool | None = None,
            self_status: SelfStatus | None = None):
    needle = q.strip().lower().replace("’", "'")
    with connection() as db:
        rows = db.execute("""SELECT * FROM vela.vocab_progress WHERE term > %s
            AND (strpos(term,%s) > 0 OR strpos(lower(meaning_zh),%s) > 0)
            AND (%s::boolean IS NULL OR selected = %s) AND (%s::text IS NULL OR self_status = %s)
            ORDER BY term LIMIT %s""", (after, needle, needle, selected, selected,
                                         self_status, self_status, limit + 1)).fetchall()
    return {"items": [target_item(r) for r in rows[:limit]],
            "next": rows[limit - 1]["term"] if len(rows) > limit else None}


@router.get("/plan")
def plan():
    with connection() as db:
        rows = db.execute("""SELECT * FROM vela.vocab_progress WHERE selected
                          ORDER BY last_practiced_at ASC NULLS FIRST,
                                   (self_status = 'naturalized'), updated_at DESC, term LIMIT 3""").fetchall()
    return {"items": [target_item(r) for r in rows]}


@router.get("/targets/{word}/practice")
def practice_history(word: str, limit: Annotated[int, Query(ge=1, le=100)] = 25):
    key = term_key(word)
    with connection() as db:
        if not db.execute("SELECT 1 FROM vela.vocab_target WHERE term=%s", (key,)).fetchone():
            raise HTTPException(404, "Unknown vocabulary target")
        rows = db.execute("""SELECT session_id, practiced_at, assistant_mentioned, asked_meaning,
                          repeated, used_in_sentence, assistant_contextual_use, assistant_teaching, planned
                          FROM vela.vocab_practice WHERE term=%s
                          ORDER BY practiced_at DESC, session_id LIMIT %s""", (key, limit)).fetchall()
    return {"items": rows}


@router.get("/targets/{word}/examples")
def examples(word: str, limit: Annotated[int, Query(ge=1, le=100)] = 25, offset: Annotated[int, Query(ge=0)] = 0):
    key = term_key(word)
    with connection() as db:
        if not db.execute("SELECT 1 FROM vela.vocab_target WHERE term=%s", (key,)).fetchone():
            raise HTTPException(404, "Unknown vocabulary target")
        rows = db.execute("""SELECT * FROM vela.vocab_example WHERE term=%s
                          ORDER BY spoken_at DESC,id LIMIT %s OFFSET %s""", (key, limit+1, offset)).fetchall()
    return {"items": rows[:limit], "next_offset": offset+limit if len(rows) > limit else None}


class ExampleEdit(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")
    sentence: str = Field(min_length=1, max_length=240)
    revision: int = Field(ge=1)


@router.patch("/targets/{word}/examples/{example_id}")
def edit_example(word: str, example_id: UUID, body: ExampleEdit):
    term = term_key(word)
    if not SENTENCES.fullmatch(body.sentence) or not term_pattern(term).search(body.sentence):
        raise HTTPException(422, "Expected one sentence containing the expression")
    with connection() as db:
        row = db.execute("""SELECT revision FROM vela.vocab_example WHERE term=%s AND id=%s FOR UPDATE""",
                         (term, example_id)).fetchone()
        if not row:
            raise HTTPException(404, "Unknown vocabulary example")
        if row["revision"] != body.revision:
            raise HTTPException(409, "Example changed on another device")
        return db.execute("""UPDATE vela.vocab_example SET sentence=%s,revision=revision+1
                          WHERE id=%s RETURNING *""", (body.sentence, example_id)).fetchone()


@router.delete("/targets/{word}/examples/{example_id}", status_code=204)
def remove_example(word: str, example_id: UUID, if_match: Annotated[str | None, Header()] = None):
    term = term_key(word)
    with connection() as db:
        if if_match is None:
            db.execute("DELETE FROM vela.vocab_example WHERE term=%s AND id=%s", (term, example_id))
            return
        if not re.fullmatch(r'"[1-9][0-9]{0,9}"', if_match):
            raise HTTPException(422, "Expected one quoted example revision")
        deleted = db.execute("""DELETE FROM vela.vocab_example WHERE term=%s AND id=%s AND revision=%s
                                RETURNING id""", (term, example_id, int(if_match[1:-1]))).fetchone()
        if deleted is None:
            raise HTTPException(409, "Example changed or was removed on another device")


class Review(BaseModel):
    model_config = ConfigDict(extra="forbid")
    rating: Literal["again", "recalled"]
    previous_review: UUID | None = None


@router.get("/borrowed")
def borrowed(session_id: UUID | None = None, limit: Annotated[int, Query(ge=1, le=100)] = 25):
    with connection() as db:
        rows = db.execute("""SELECT * FROM vela.vocab_borrow WHERE NOT saved AND
                          (%s::uuid IS NULL OR session_id=%s) ORDER BY offered_at DESC,id LIMIT %s""",
                          (session_id, session_id, limit)).fetchall()
    return {"items": rows}


@router.get("/targets/{word}/borrowed")
def saved_borrowed(word: str, limit: Annotated[int, Query(ge=1, le=100)] = 25,
                   offset: Annotated[int, Query(ge=0)] = 0):
    key = term_key(word)
    with connection() as db:
        if not db.execute("SELECT 1 FROM vela.vocab_target WHERE term=%s", (key,)).fetchone():
            raise HTTPException(404, "Unknown vocabulary target")
        rows = db.execute("""SELECT id, term, fragment, offered_at, session_id, 'assistant' AS role
                          FROM vela.vocab_borrow WHERE term=%s AND saved
                          ORDER BY offered_at DESC,id LIMIT %s OFFSET %s""", (key, limit+1, offset)).fetchall()
    return {"items": rows[:limit], "next_offset": offset+limit if len(rows) > limit else None}


@router.put("/borrowed/{offer_id}/accept")
def accept_borrowed(offer_id: UUID):
    with connection() as db:
        offer = db.execute("SELECT * FROM vela.vocab_borrow WHERE id=%s FOR UPDATE", (offer_id,)).fetchone()
        if not offer:
            raise HTTPException(404, "Unknown phrase offer")
        if not offer["saved"]:
            key = offer["term"]
            entry = exam_words().get(key, {})
            db.execute("""INSERT INTO vela.vocab_target(term,meaning_zh,phonetic,example_en,selected,self_status)
                          VALUES (%s,%s,%s,'',true,'queued') ON CONFLICT DO NOTHING""",
                       (key, entry.get("meaning_zh", ""), entry.get("phonetic", "")))
            db.execute("UPDATE vela.vocab_borrow SET saved=true WHERE id=%s", (offer_id,))
    return {"term": offer["term"], "saved": True}


@router.delete("/borrowed/{offer_id}", status_code=204)
def dismiss_borrowed(offer_id: UUID):
    with connection() as db:
        db.execute("DELETE FROM vela.vocab_borrow WHERE id=%s", (offer_id,))


@router.get("/review")
def review_queue(limit: Annotated[int, Query(ge=1, le=100)] = 12):
    with connection() as db:
        rows = db.execute("""SELECT p.*, r.review_id AS last_review_id, r.due_at,
                        CASE WHEN r.review_id IS NOT NULL THEN 'due'
                             WHEN p.asked_sessions > 0 AND p.used_sessions = 0 THEN 'asked_meaning'
                             WHEN p.repeated_sessions > 0 AND p.used_sessions = 0 THEN 'repeated'
                             WHEN p.assistant_sessions > 0 AND p.used_sessions = 0 THEN 'heard'
                             WHEN p.used_sessions > 0 THEN 'used_in_chat' ELSE 'new' END AS reason
                        FROM vela.vocab_progress p
                        LEFT JOIN LATERAL (SELECT review_id, due_at FROM vela.vocab_review
                            WHERE term=p.term ORDER BY reviewed_at DESC, review_id DESC LIMIT 1) r ON true
                        WHERE r.due_at IS NULL OR r.due_at <= now()
                        ORDER BY r.due_at ASC NULLS LAST,
                            (p.asked_sessions > 0 AND p.used_sessions = 0) DESC,
                            (p.repeated_sessions > 0 AND p.used_sessions = 0) DESC,
                            (p.assistant_sessions > 0 AND p.used_sessions = 0) DESC, p.term
                        LIMIT %s""", (limit,)).fetchall()
    return {"items": [target_item(r) for r in rows]}


@router.put("/targets/{word}/reviews/{review_id}")
def record_review(word: str, review_id: UUID, body: Review):
    key = term_key(word)
    with connection() as db:
        if not db.execute("SELECT 1 FROM vela.vocab_target WHERE term=%s FOR UPDATE", (key,)).fetchone():
            raise HTTPException(404, "Unknown vocabulary target")
        prior = db.execute("SELECT * FROM vela.vocab_review WHERE term=%s AND review_id=%s",
                           (key, review_id)).fetchone()
        if prior:
            if prior["rating"] != body.rating or prior["previous_review"] != body.previous_review:
                raise HTTPException(409, "Review already submitted with different input")
            return prior
        latest = db.execute("""SELECT review_id, step FROM vela.vocab_review WHERE term=%s
                             ORDER BY reviewed_at DESC, review_id DESC LIMIT 1""", (key,)).fetchone()
        if (latest["review_id"] if latest else None) != body.previous_review:
            raise HTTPException(409, "Review changed on another device")
        intervals = (1, 3, 7, 14, 30)
        step = 0 if body.rating == "again" else min((latest["step"] if latest else 0) + 1, len(intervals))
        delay = timedelta(days=intervals[step - 1]) if step else timedelta(minutes=10)
        return db.execute("""INSERT INTO vela.vocab_review
                          (term,review_id,previous_review,rating,step,reviewed_at,due_at)
                          SELECT %s,%s,%s,%s,%s,at,at + %s FROM (SELECT clock_timestamp() AS at) t
                          RETURNING *""", (key, review_id, body.previous_review, body.rating, step, delay)).fetchone()
