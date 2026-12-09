"""Single-owner memory API. Conversation text is processed only in RAM."""
from datetime import datetime, timezone
import hashlib
import hmac
import os
from typing import Annotated, Literal
from urllib.error import URLError
from uuid import UUID

import psycopg
from fastapi import Depends, FastAPI, Header, HTTPException
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import AwareDatetime, BaseModel, Field

from .episodes import episode_for
from .clarification import collision_message, review
from .inference import encoder
from .ingestion import SessionConflict, save_session
from .postgres import fact_key, provenance, structured_answer
from .facts import router as facts_router
from .retrieval import hybrid
from .preview import residence_preview
from .readiness import dependencies


def owner(authorization: Annotated[str, Header()] = ""):
    token = os.environ.get("VELA_MEMORY_TOKEN", "")
    if not token or not hmac.compare_digest(authorization.encode(), ("Bearer " + token).encode()):
        raise HTTPException(401, "Memory access denied")


app = FastAPI(dependencies=[Depends(owner)], docs_url=None, redoc_url=None, openapi_url=None)
app.include_router(facts_router)
app.add_middleware(CORSMiddleware, allow_origin_regex=r"http://(?:localhost|127\.0\.0\.1)(?::\d+)?",
                   allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE"],
                   allow_headers=["Authorization", "Content-Type", "If-Match"], expose_headers=["ETag"])


@app.middleware("http")
async def private_response(request, call_next):
    response = await call_next(request)
    response.headers["Cache-Control"] = "no-store"
    return response


@app.exception_handler(RequestValidationError)
async def invalid_request(request, exc):
    return JSONResponse(status_code=422, content={"detail": "Invalid memory request"})


@app.exception_handler(psycopg.OperationalError)
@app.exception_handler(URLError)
@app.exception_handler(TimeoutError)
async def dependency_unavailable(request, exc):
    return JSONResponse(status_code=503, content={"detail": "Memory service temporarily unavailable"})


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


@app.get("/v1/ready")
def readiness():
    checks = dependencies(encoder)
    return JSONResponse(status_code=200 if all(checks.values()) else 503, content=checks)


@app.post("/v1/clarification")
def clarification(body: Session):
    result = review(body.turns)
    if result.message and result.repairs:
        index, turn = max(enumerate(body.turns), key=lambda pair: (pair[1].at, pair[0]))
        repair = result.repairs.get(index)
        if repair and repair.city is None:
            with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as db:
                occupied = db.execute("SELECT 1 FROM vela.latest_revision(%s,%s)",
                                      (fact_key(repair.new, "home_city", None), turn.at)).fetchone()
            if occupied:
                return {"message": collision_message(repair.new, result.chinese)}
    return {"message": result.message}


@app.get("/v1/sessions/{session_id}/receipt")
def session_receipt(session_id: UUID):
    with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as db:
        row = db.execute("SELECT saved,limited_indices FROM vela.session_receipt WHERE session_id=%s",
                         (session_id,)).fetchone()
    if row is None:
        raise HTTPException(404, "No committed receipt")
    return receipt_body(*row)


def receipt_body(saved, limited_indices):
    body = {"saved": saved}
    if limited_indices:
        body.update(limited_turns=len(limited_indices), limited_turn_indices=limited_indices)
    return body


@app.put("/v1/sessions/{session_id}")
def finish(session_id: UUID, body: Session):
    signature = hashlib.sha256(body.model_dump_json().encode()).digest()
    try:
        with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as db:
            receipt = save_session(db, session_id, signature, body.turns, body.practice_terms)
    except SessionConflict as exc:
        raise HTTPException(409, str(exc)) from None
    return receipt_body(*receipt)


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
                "evidence": [{k: row[k] for k in ("source_session", "source", "key", "value", "effective_at") if k in row}
                             for row in ranked]}
    answer, rows = result
    status = "unknown" if answer == "unknown" else "found"
    return {"status": status, "answer": answer, "evidence": [
        {**provenance(source), "key": key, "value": value} for source, key, value in rows]}
