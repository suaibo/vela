"""Owner corrections, history and deletion on the same timeline used by conversation writes."""
from datetime import date
import os
import re
from typing import Annotated, Literal
from uuid import UUID, uuid4

from fastapi import APIRouter, Header, HTTPException, Query, Response
import psycopg
from psycopg.rows import dict_row
from pydantic import AwareDatetime, BaseModel, ConfigDict, Field

from .inference import encoder
from .postgres import fact_key, lock_timeline, provenance

router = APIRouter(prefix="/v1/facts")
COLUMNS = "event_id, fact_key, fact_value, effective_at, source_session_id, revises"


class Edit(BaseModel):
    value: Annotated[str, Field(min_length=1, max_length=160)] | None


def entry(row):
    return {"version": row["event_id"], "key": row["fact_key"], "value": row["fact_value"],
            "effective_at": row["effective_at"], **provenance(row["source_session_id"]), "revises": row["revises"]}


def connection():
    return psycopg.connect(os.environ["VELA_DATABASE_URL"], row_factory=dict_row)


def current(db, ref):
    row = db.execute(f"""SELECT {COLUMNS} FROM vela.latest_revision(
                         (SELECT fact_key FROM vela.fact_event WHERE event_id=%s), clock_timestamp())""", (ref,)).fetchone()
    if not row:
        raise HTTPException(404, "Unknown fact")
    return row


@router.get("")
def list_facts(limit: Annotated[int, Query(ge=1, le=100)] = 25, after: UUID | None = None,
               include_withdrawn: bool = False):
    with connection() as db:
        rows = db.execute(f"""SELECT * FROM (
                    SELECT DISTINCT ON (fact_key) {COLUMNS} FROM vela.fact_event
                    WHERE effective_at <= now() ORDER BY fact_key,effective_at DESC
                ) latest WHERE (%s OR fact_value IS NOT NULL) AND (%s::uuid IS NULL OR event_id > %s)
                ORDER BY event_id LIMIT %s""", (include_withdrawn, after, after, limit + 1)).fetchall()
    return {"items": [entry(r) for r in rows[:limit]],
            "next": rows[limit - 1]["event_id"] if len(rows) > limit else None}


@router.get("/{ref}")
def fact(ref: UUID, response: Response):
    with connection() as db:
        row = current(db, ref)
    response.headers["ETag"] = f'"{row["event_id"]}"'
    return entry(row)


@router.get("/{ref}/history")
def history(ref: UUID, limit: Annotated[int, Query(ge=1, le=100)] = 25, before: AwareDatetime | None = None):
    with connection() as db:
        key = current(db, ref)["fact_key"]
        rows = db.execute(f"""SELECT {COLUMNS} FROM vela.fact_event WHERE fact_key=%s
                           AND (%s::timestamptz IS NULL OR effective_at < %s)
                           ORDER BY effective_at DESC LIMIT %s""", (key, before, before, limit + 1)).fetchall()
    return {"items": [entry(r) for r in rows[:limit]],
            "next": rows[limit - 1]["effective_at"] if len(rows) > limit else None}


def editable(db, ref, etag):
    if etag is None:
        raise HTTPException(428, "A current fact version is required")
    lock_timeline(db)
    row = current(db, ref)
    if etag != f'"{row["event_id"]}"':
        raise HTTPException(412, "Fact has changed. Read its current version.")
    return row


def valid_value(field, value):
    if value is None:
        return None
    value = value.strip()
    valid = bool(value) and value.isprintable() and "/" not in value
    if field == "practice_date":
        try:
            valid = date.fromisoformat(value).isoformat() == value
        except ValueError:
            valid = False
    elif field == "feedback_timing":
        valid = value in {"after_chat", "during_chat"}
    elif field == "database_exam":
        valid = value in {"finished", "upcoming"}
    elif field == "used_expression":
        valid = bool(re.fullmatch(r"[a-zA-Z]+(?:['’-][a-zA-Z]+)*(?: [a-zA-Z]+(?:['’-][a-zA-Z]+)*){0,5}", value))
        value = value.casefold()
    elif field not in {"home_city", "practice_partner", "speaking_goal", "preferred_topic"}:
        valid = False
    if not valid:
        raise HTTPException(422, "Invalid value for this kind of fact")
    return value


def revise(db, key, value, at, previous):
    event = uuid4()
    db.execute("""INSERT INTO vela.fact_event(event_id, fact_key, fact_value, effective_at, revises)
                  VALUES (%s,%s,%s,%s,%s)""", (event, key, value, at, previous))
    if value is not None:
        subject, field, *_ = key.split("/")
        vector = encoder().encode(f"passage: {subject} | {field.replace('_', ' ')} | {value}")
        db.execute("INSERT INTO vela.fact_embedding VALUES (%s,%s::vector)", (event, str(vector)))
    return event


class NewFact(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    subject: str = Field(default="user", min_length=1, max_length=60)
    field: Literal["home_city", "practice_partner", "practice_date", "database_exam",
                   "feedback_timing", "speaking_goal", "preferred_topic", "used_expression"]
    value: str = Field(min_length=1, max_length=160)


@router.post("", status_code=201)
def create_fact(body: NewFact, response: Response, idempotency_key: Annotated[UUID | None, Header()] = None):
    subject = body.subject.lower()
    if subject != "user" and (body.field != "home_city" or not all(p.isalpha() for p in subject.split(" "))):
        raise HTTPException(422, {"field": "subject", "reason": "invalid_subject"})
    try:
        value = valid_value(body.field, body.value)
    except HTTPException:
        raise HTTPException(422, {"field": "value", "reason": "invalid_fact_value"}) from None
    key = fact_key(subject, body.field, value)
    with connection() as db:
        lock_timeline(db)
        prior = None
        if idempotency_key is not None:
            prior = db.execute("""SELECT e.event_id, e.fact_key, e.fact_value FROM vela.fact_creation c
                                  LEFT JOIN vela.fact_event e USING (event_id) WHERE c.request_id=%s""",
                               (idempotency_key,)).fetchone()
        if prior:
            if prior["event_id"] is None:
                raise HTTPException(410, "Fact was deleted")
            if (prior["fact_key"], prior["fact_value"]) != (key, value):
                raise HTTPException(409, "Creation ID already used")
            row = current(db, prior["event_id"])
            response.status_code = 200
        else:
            at = db.execute("SELECT clock_timestamp() AS at").fetchone()["at"]
            if db.execute("SELECT 1 FROM vela.latest_revision(%s,%s)", (key, at)).fetchone():
                raise HTTPException(409, "Fact already exists. Edit its current version.")
            event = revise(db, key, value, at, None)
            if idempotency_key is not None:
                db.execute("INSERT INTO vela.fact_creation VALUES (%s,%s)", (idempotency_key, event))
            row = current(db, event)
    response.headers["Location"] = f'/v1/facts/{row["event_id"]}'
    response.headers["ETag"] = f'"{row["event_id"]}"'
    return entry(row)


@router.patch("/{ref}")
def correct_fact(ref: UUID, edit: Edit, response: Response, if_match: Annotated[str | None, Header()] = None):
    with connection() as db:
        row = editable(db, ref, if_match)
        key, previous = row["fact_key"], row["event_id"]
        subject, field, *_ = key.split("/")
        value = valid_value(field, edit.value)
        if value != row["fact_value"]:
            at = db.execute("SELECT clock_timestamp() AS at").fetchone()["at"]
            if field == "used_expression" and value and key != f"{subject}/{field}/{value}":
                new_key = f"{subject}/{field}/{value}"
                if db.execute("SELECT 1 FROM vela.latest_revision(%s,%s) WHERE fact_value IS NOT NULL",
                              (new_key, at)).fetchone():
                    raise HTTPException(409, "Expression already recorded")
                revise(db, key, None, at, previous)
                key = new_key
            row = current(db, revise(db, key, value, at, previous))
    response.headers["ETag"] = f'"{row["event_id"]}"'
    return entry(row)


@router.delete("/{ref}", status_code=204)
def delete_fact(ref: UUID, if_match: Annotated[str | None, Header()] = None):
    with connection() as db:
        row = editable(db, ref, if_match)
        db.execute("""INSERT INTO vela.forgotten_fact VALUES (sha256(convert_to(%s,'UTF8')),clock_timestamp())
                      ON CONFLICT (key_digest) DO UPDATE SET forgotten_at=excluded.forgotten_at""",
                   (row["fact_key"],))
        db.execute("DELETE FROM vela.fact_event WHERE fact_key=%s", (row["fact_key"],))
    return Response(status_code=204)
