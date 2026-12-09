"""Apply one conversation atomically. Raw turns stay in application memory."""
import re
from uuid import uuid5

import psycopg

from .clarification import confirmed_updates, review
from .corrections import correction_updates
from .extraction import extract_updates, suggested_terms
from .inference import ask, encoder
from .postgres import fact_key, lock_timeline, permitted_updates, write_fact


class SessionConflict(Exception):
    pass


def record_teaching(db, piece, at, session_id, taught):
    for raw_term in suggested_terms([piece]):
        term = raw_term.casefold()
        if not re.fullmatch(r"[a-z]+(?:['’-][a-z]+)*(?: [a-z]+(?:['’-][a-z]+)*){0,5}", term):
            continue
        if term in taught and taught[term] <= at:
            continue
        db.execute("""INSERT INTO vela.taught_term VALUES (%s,%s,%s)
                      ON CONFLICT (term) DO UPDATE SET first_taught_at=excluded.first_taught_at,
                        source_session_id=excluded.source_session_id
                      WHERE excluded.first_taught_at < vela.taught_term.first_taught_at""", (term, at, session_id))
        taught[term] = at


def turn_updates(db, piece, at, session_id, repair, terms, taught):
    updates = (confirmed_updates(db, repair, at, session_id) if repair else
               correction_updates(db, piece["text"], at, session_id))
    if updates is not None:
        return permitted_updates(db, updates, at, atomic=True)

    # Match teaching hints here. Even a bound SQL parameter can enter a database log.
    text = piece["text"].casefold()
    targets = terms.union(term for term, since in taught.items() if since <= at and term in text)
    plan = db.execute("SELECT fact_value FROM vela.latest_revision('user/practice_date',%s)", (at,)).fetchone()
    updates = extract_updates([piece], at.date().isoformat(), ask, practice_terms=targets,
                              current_practice_date=plan[0] if plan else None)
    return permitted_updates(db, updates, at, atomic=False)


def save_session(db, session_id, signature, turns, practice_terms):
    lock_timeline(db)
    receipt = db.execute("SELECT request_hash,saved FROM vela.session_receipt WHERE session_id=%s",
                         (session_id,)).fetchone()
    if receipt:
        if receipt[0] != signature:
            raise SessionConflict("Session already submitted with different input")
        return receipt[1]

    times = [t.at for t in turns]
    taught = dict(db.execute("SELECT term, first_taught_at FROM vela.taught_term WHERE first_taught_at <= %s",
                             (max(times),)))
    terms = set(practice_terms)
    repairs = review(turns).repairs
    saved = 0
    for index, turn in sorted(enumerate(turns), key=lambda pair: pair[1].at):
        piece = {"role": turn.role, "text": turn.text}
        if turn.role == "assistant":
            record_teaching(db, piece, turn.at, session_id, taught)
            continue
        for who, field, value in turn_updates(db, piece, turn.at, session_id, repairs.get(index), terms, taught):
            key = fact_key(who, field, value)
            embedding = None if value is None else encoder().encode(f"passage: {who} | {field.replace('_', ' ')} | {value}")
            try:
                write_fact(db, uuid5(session_id, f"{index}/{key}"), session_id, who, field, value, turn.at, embedding)
            except psycopg.errors.UniqueViolation:
                raise SessionConflict("Conflicting facts at the same instant") from None
            saved += 1
    db.execute("""INSERT INTO vela.session_receipt (session_id,request_hash,saved,started_at,ended_at,user_turns)
                  VALUES (%s,%s,%s,%s,%s,%s)""", (session_id, signature, saved, min(times), max(times),
                                                  sum(t.role == "user" for t in turns)))
    return saved
