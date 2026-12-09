"""Single-owner memory API. Conversation text is processed only in RAM."""
from datetime import datetime, timezone
from functools import lru_cache
import hashlib
import hmac
import os
import re
from pathlib import Path
from typing import Annotated, Literal
from urllib.error import URLError
from uuid import UUID, uuid5

import psycopg
from fastapi import Depends, FastAPI, Header, HTTPException
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import AwareDatetime, BaseModel, Field

from .extraction import extract_updates, suggested_terms
from .episodes import episode_for
from .corrections import correction_updates, reassign_residence
from .clarification import review
from .inference import TextEncoder, ask
from .postgres import fact_key, structured_answer, write_fact
from .retrieval import hybrid
from .preview import residence_preview


def owner(authorization: Annotated[str, Header()] = ""):
    token = os.environ["VELA_MEMORY_TOKEN"]
    if not token or not hmac.compare_digest(authorization.encode(), ("Bearer " + token).encode()):
        raise HTTPException(401, "Memory access denied")


app = FastAPI(dependencies=[Depends(owner)], docs_url=None, redoc_url=None, openapi_url=None)
app.add_middleware(CORSMiddleware, allow_origin_regex=r"http://(?:localhost|127\.0\.0\.1)(?::\d+)?",
                   allow_methods=["GET", "POST", "PUT"], allow_headers=["Authorization", "Content-Type"])


@app.exception_handler(RequestValidationError)
async def invalid_request(request, exc):
    return JSONResponse(status_code=422, content={"detail": "Invalid memory request"})


@app.exception_handler(psycopg.OperationalError)
@app.exception_handler(URLError)
@app.exception_handler(TimeoutError)
async def dependency_unavailable(request, exc):
    return JSONResponse(status_code=503, content={"detail": "Memory service temporarily unavailable"})


@lru_cache(maxsize=1)
def encoder():
    return TextEncoder(Path(os.environ["VELA_MODELS"]))


class Turn(BaseModel):
    role: Literal["user", "assistant"]
    text: str = Field(min_length=1, max_length=12000)
    at: AwareDatetime


class Session(BaseModel):
    turns: list[Turn] = Field(min_length=1, max_length=1500)
    practice_terms: list[Annotated[str, Field(min_length=1, max_length=100)]] = Field(default_factory=list, max_length=200)


class Recall(BaseModel):
    question: str = Field(min_length=1, max_length=1500)
    current_residences: list[Turn] | None = Field(default=None, max_length=32)


@app.post("/v1/clarification")
def clarification(body: Session):
    return {"message": review(body.turns).message}


@app.get("/v1/sessions/{session_id}/receipt")
def session_receipt(session_id: UUID):
    with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as db:
        row = db.execute("SELECT saved FROM vela.session_receipt WHERE session_id=%s",
                         (session_id,)).fetchone()
    if row is None:
        raise HTTPException(404, "No committed receipt")
    return {"saved": row[0]}


@app.put("/v1/sessions/{session_id}")
def finish(session_id: UUID, body: Session):
    signature = hashlib.sha256(body.model_dump_json().encode()).digest()
    with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as db:
        # One personal timeline. Readers can continue using the last committed state.
        db.execute("SELECT pg_advisory_xact_lock(731821)")
        receipt = db.execute("SELECT request_hash,saved FROM vela.session_receipt WHERE session_id=%s",
                             (session_id,)).fetchone()
        if receipt:
            if receipt[0] != signature:
                raise HTTPException(409, "Session already submitted with different input")
            return {"saved": receipt[1]}
        terms = set(body.practice_terms)
        repairs = review(body.turns).repairs
        saved = 0
        for index, turn in sorted(enumerate(body.turns), key=lambda pair: pair[1].at):
            piece = {"role": turn.role, "text": turn.text}
            if turn.role == "assistant":
                for term in suggested_terms([piece]):
                    term = term.casefold()
                    if not re.fullmatch(r"[a-z]+(?:['’-][a-z]+)*(?: [a-z]+(?:['’-][a-z]+)*){0,5}", term):
                        continue
                    db.execute("""INSERT INTO vela.taught_term VALUES (%s,%s,%s)
                                  ON CONFLICT (term) DO UPDATE SET first_taught_at=excluded.first_taught_at,
                                    source_session_id=excluded.source_session_id
                                  WHERE excluded.first_taught_at < vela.taught_term.first_taught_at""",
                               (term, turn.at, session_id))
                continue
            taught = db.execute("""SELECT term FROM vela.taught_term WHERE first_taught_at <= %s
                                   AND strpos(lower(%s), term) > 0""", (turn.at, turn.text)).fetchall()
            plan = db.execute("SELECT fact_value FROM vela.latest_revision('user/practice_date',%s)",
                              (turn.at,)).fetchone()
            if index in repairs:
                r = repairs[index]
                def latest(who):
                    return db.execute("SELECT fact_value FROM vela.latest_revision(%s,%s)",
                                      (fact_key(who, "home_city", None), turn.at)).fetchone()
                updates = reassign_residence(r.new, r.old, r.city, latest)
            else:
                updates = correction_updates(db, turn.text, turn.at, session_id)
            if updates is None:
                updates = extract_updates([piece], turn.at.date().isoformat(), ask, practice_terms=terms.union(t[0] for t in taught),
                                          current_practice_date=plan[0] if plan else None)
            for who, field, value in updates:
                key = fact_key(who, field, value)
                embedding = None if value is None else encoder().encode(
                    f"passage: {who} | {field.replace('_', ' ')} | {value}")
                try:
                    write_fact(db, uuid5(session_id, f"{index}/{key}"), session_id,
                               who, field, value, turn.at, embedding)
                except psycopg.errors.UniqueViolation:
                    raise HTTPException(409, "Conflicting facts at the same instant") from None
                saved += 1
        times = [turn.at for turn in body.turns]
        db.execute("""INSERT INTO vela.session_receipt
                   (session_id,request_hash,saved,started_at,ended_at,user_turns)
                   VALUES (%s,%s,%s,%s,%s,%s)""",
                   (session_id, signature, saved, min(times), max(times), sum(t.role == "user" for t in body.turns)))
    return {"saved": saved}


@app.post("/v1/recall")
def recall(body: Recall):
    with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as db:
        now = datetime.now(timezone.utc)
        if body.current_residences is not None:
            if sum(len(t.text.encode()) for t in body.current_residences) > 6400:
                raise HTTPException(422, "Current-call evidence too large")
            resolved = residence_preview(db, body.question, body.current_residences, now)
            if resolved is not None:
                return resolved
        return recall_at(db, body.question, now)


def recall_at(db, question, at):
    episode = episode_for(db, question, at)
    if episode is not None:
        return episode
    result = structured_answer(db, question, at)
    if result is None:
        ranked = hybrid(db, question, encoder().encode("query: " + question), at)
        return {"status": "candidates" if ranked else "unknown", "answer": None,
                "evidence": [{k: row[k] for k in ("source_session", "key", "value", "effective_at")}
                             for row in ranked]}
    answer, rows = result
    status = "unknown" if answer == "unknown" else "found"
    return {"status": status, "answer": answer, "evidence": [
        {"source_session": str(source), "key": key, "value": value} for source, key, value in rows]}
