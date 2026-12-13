"""Single-owner memory API. Only bounded vocabulary examples can retain conversational wording."""
from datetime import datetime, timezone
import hashlib
import hmac
import json
import logging
import os
from time import monotonic
from typing import Annotated, Literal
from urllib.error import URLError
from uuid import UUID

import psycopg
from fastapi import Depends, FastAPI, Header, HTTPException, Request, Response
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import AwareDatetime, BaseModel, Field

from .episodes import episode_for, router as episodes_router
from .clarification import review, review_with_history
from .inference import encoder, ModelProtocolError
from .ingestion import SessionConflict, save_session
from .postgres import provenance, structured_answer
from .vocab_recall import usage_example
from .facts import router as facts_router
from .vocab import router as vocab_router
from .retrieval import hybrid
from .preview import residence_preview
from .readiness import dependencies
from .text_norm import normalize_zh


def owner(authorization: Annotated[str, Header()] = ""):
    token = os.environ.get("VELA_MEMORY_TOKEN", "")
    if not token or not hmac.compare_digest(authorization.encode(), ("Bearer " + token).encode()):
        raise HTTPException(401, "Memory access denied")


app = FastAPI(dependencies=[Depends(owner)], docs_url=None, redoc_url=None, openapi_url=None)
app.include_router(facts_router)
app.include_router(vocab_router)
app.include_router(episodes_router)
app.add_middleware(CORSMiddleware, allow_origin_regex=r"http://(?:localhost|127\.0\.0\.1)(?::\d+)?",
                   allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE"],
                   allow_headers=["Authorization", "Content-Type", "If-Match", "Idempotency-Key"],
                   expose_headers=["Location", "ETag", "Vela-Submission-SHA256"])


request_log = logging.getLogger("vela.request")


@app.middleware("http")
async def private_response(request, call_next):
    started = monotonic()
    status = 500
    try:
        response = await call_next(request)
        status = response.status_code
    finally:
        latency = round((monotonic() - started) * 1000)
        if status >= 400 or latency >= 2000:
            route = getattr(request.scope.get("route"), "path", "unmatched")
            method = request.method if request.method in {"GET","POST","PUT","DELETE","PATCH","OPTIONS","HEAD"} else "OTHER"
            request_log.warning(json.dumps({"method": method, "route": route,
                                            "status": status, "latency_ms": latency}))
    response.headers["Cache-Control"] = "no-store"
    return response


@app.exception_handler(RequestValidationError)
async def invalid_request(request, exc):
    if request.method == "POST" and request.url.path == "/v1/facts":
        # Raw inputs and arbitrary client-supplied field names can contain personal data.
        fields = {"field", "subject", "value", "idempotency-key"}
        issues = [{"field": loc if (loc := e["loc"][-1]) in fields else "request", "reason": e["type"]}
                  for e in exc.errors()]
        return JSONResponse(status_code=422, content={"detail": issues})
    return JSONResponse(status_code=422, content={"detail": "Invalid memory request"})


@app.exception_handler(psycopg.OperationalError)
@app.exception_handler(URLError)
@app.exception_handler(TimeoutError)
async def dependency_unavailable(request, exc):
    return JSONResponse(status_code=503, content={"detail": "Memory service temporarily unavailable"})


@app.exception_handler(ModelProtocolError)
async def bad_model_response(request, exc):
    return JSONResponse(status_code=502, content={"detail": "Invalid response from the local model service"})


class Turn(BaseModel):
    role: Literal["user", "assistant"]
    text: str = Field(min_length=1, max_length=12000)
    at: AwareDatetime


class Session(BaseModel):
    turns: list[Turn] = Field(min_length=1, max_length=1500)
    practice_terms: list[Annotated[str, Field(min_length=1, max_length=100)]] = Field(default_factory=list, max_length=200)


class CallTiming(BaseModel):
    finished_at: AwareDatetime
    duration_seconds: int = Field(ge=0, le=86400, strict=True)


class FinishedSession(Session):
    timing: CallTiming | None = None


class ClarificationRequest(Session):
    input_complete: bool = True


class ReceiptLookup(BaseModel):
    sessions: list[UUID] = Field(min_length=1, max_length=64)


class Recall(BaseModel):
    question: str = Field(min_length=1, max_length=1500)
    current_residences: list[Turn] | None = Field(default=None, max_length=32)


@app.get("/v1/ready")
def readiness():
    checks = dependencies(encoder)
    return JSONResponse(status_code=200 if all(checks.values()) else 503, content=checks)


@app.post("/v1/clarification")
def clarification(body: ClarificationRequest):
    result = review(body.turns)
    if result.repairs or result.needs_stored_city:
        with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as db:
            result = review_with_history(db, body.turns)
    message = result.message if body.input_complete or result.is_question else None
    return {"message": message, "is_question": result.is_question}


@app.post("/v1/sessions/receipts")
def committed_receipts(body: ReceiptLookup):
    with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as db:
        rows = db.execute("""
            SELECT session_id, submission_digest, saved, coalesce(cardinality(limited_indices), 0)
            FROM vela.session_receipt
            WHERE session_id = ANY(%s) AND submission_digest IS NOT NULL
        """, (body.sessions,)).fetchall()
    return {"items": [{"session": str(session), "digest": digest.hex(), "saved": saved, "limited_turns": limited}
                      for session, digest, saved, limited in rows]}


@app.get("/v1/sessions/{session_id}/receipt")
def session_receipt(session_id: UUID, response: Response):
    with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as db:
        row = db.execute("SELECT saved,limited_indices,submission_digest FROM vela.session_receipt WHERE session_id=%s",
                         (session_id,)).fetchone()
    if row is None:
        raise HTTPException(404, "No committed receipt")
    saved, indices, digest = row
    if digest is not None:
        response.headers["Vela-Submission-SHA256"] = digest.hex()
    return receipt_body(saved, indices)


def receipt_body(saved, limited_indices):
    body = {"saved": saved}
    if limited_indices:
        body.update(limited_turns=len(limited_indices), limited_turn_indices=limited_indices)
    return body


async def submission_digest(request: Request):
    return hashlib.sha256(await request.body()).digest()


@app.put("/v1/sessions/{session_id}")
def finish(session_id: UUID, body: FinishedSession, digest: Annotated[bytes, Depends(submission_digest)]):
    signature = hashlib.sha256(body.model_dump_json(exclude_none=True).encode()).digest()
    try:
        with psycopg.connect(os.environ["VELA_DATABASE_URL"]) as db:
            receipt = save_session(db, session_id, signature, body.turns, body.practice_terms, digest, timing=body.timing)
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
    question = normalize_zh(question)
    usage = usage_example(db, question, at)
    if usage is not None:
        return usage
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
