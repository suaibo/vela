"""Single-user temporal fact storage and retrieval for Vela."""

import json
import re

from .profile import asks_original_goal, profile_question
from .practice_dates import personal_date_question
from .residence_intent import PARTNER, named_resident, partner_residence_intent


def lock_timeline(db):
    db.execute("SELECT pg_advisory_xact_lock(731821)")


def provenance(source):
    return {"source_session": str(source)} if source else {"source": "owner"}


def permitted_updates(db, updates, at, *, atomic):
    """A delayed call must not recreate a deleted fact or apply half a correction."""
    if not updates:
        return []
    keys = [fact_key(*update) for update in updates]
    blocked = {row[0] for row in db.execute("""SELECT key FROM unnest(%s::text[]) AS key
                   JOIN vela.forgotten_fact ON key_digest=sha256(convert_to(key,'UTF8'))
                   WHERE forgotten_at >= %s""", (keys, at))}
    if blocked and atomic:
        return []
    return [update for key, update in zip(keys, updates) if key not in blocked]


def fact_key(subject, field, value):
    key = f"{subject.strip().lower()}/{field}"
    return f"{key}/{value.casefold()}" if field == "used_expression" and value else key


def write_fact(db, event_id, session_id, subject, field, value, at, embedding):
    with db.transaction():
        db.execute("SELECT vela.record_fact(%s,%s,%s,%s,%s)",
                   (event_id, session_id, fact_key(subject, field, value), at, value))
        if embedding is not None:
            db.execute("INSERT INTO vela.fact_embedding VALUES (%s,%s::vector) ON CONFLICT DO NOTHING",
                       (event_id, json.dumps(embedding)))


def nearest(db, vector, at):
    return db.execute("""
        WITH current AS (
            SELECT DISTINCT ON (fact_key) * FROM vela.fact_event
            WHERE effective_at <= %s ORDER BY fact_key, effective_at DESC
        )
        SELECT e.source_session_id, e.fact_key, e.fact_value
        FROM current e JOIN vela.fact_embedding v USING (event_id)
        WHERE e.fact_value IS NOT NULL
        ORDER BY v.embedding <=> %s::vector, e.event_id LIMIT 3
    """, (at, json.dumps(vector))).fetchall()


def structured_answer(db, question, at):
    """Return (answer, evidence) for supported intents, None for semantic retrieval."""
    city = re.search(r"\blive(?:s)?\b|home city|住|居住地|家在哪", question, re.I)
    partner = PARTNER.search(question)
    foreign_partner = re.search(r"(?:\w+['’]s|his|her|their)\s+(?:speaking |practice )?partner|[她他]的.*搭档", question, re.I)
    partner_path = partner_residence_intent(question)
    if partner_path is False:
        return "unknown", []
    if partner_path:
        row = db.execute("SELECT * FROM vela.partner_residence(%s,%s)", ("user", at)).fetchone()
        if row is None:
            return "unknown", []
        name, partner_source, place, city_source = row
        evidence = [(partner_source, "user/practice_partner", name)]
        if city_source or place is not None:
            evidence.append((city_source, fact_key(name, "home_city", place), place))
        return place or "unknown", evidence
    date_query = re.search(r"\b(?:date|which day|what day|when)\b|哪天|几号|哪一天", question, re.I)
    practice = re.search(r"speaking|practice|practise|口语|练习|搭档", question, re.I)
    key = profile_question(question)
    used_phrase = re.search(r"\b(?:which|what) (?:English )?(?:phrase|expression) (?:have I|did I) (?:already |actually )?use[d]?\b|"
                            r"我(?:自己|已经|独立|以前|曾经|亲自|实际|之前|曾|都)*(?:用对过|用过|用对了)"
                            r"(?:哪个|哪一个|什么)(?:英语|英文)?(?:短语|表达)", question, re.I)
    if used_phrase:
        row = db.execute("""
            SELECT source_session_id,fact_key,fact_value FROM (
                SELECT DISTINCT ON (fact_key) * FROM vela.fact_event
                WHERE starts_with(fact_key, 'user/used_expression/') AND effective_at <= %s
                ORDER BY fact_key,effective_at DESC
            ) current WHERE fact_value IS NOT NULL ORDER BY effective_at DESC,fact_key LIMIT 1
        """, (at,)).fetchone()
        return (row[2], [row]) if row else ("unknown", [])
    own_partner_name = re.search(
        r"\bwho (?:is my (?:current |new )?(?:(?:practice|speaking|conversation) )?partner|"
        r"practi[cs]es? (?:speaking |English )?with me)\b|我的(?:新|现任|现在的)?(?:口语)?搭档是谁|谁[跟和]我练口语",
        question, re.I)
    if own_partner_name and not city and not foreign_partner:
        key = "user/practice_partner"
    elif date_query and practice and not city and not key:
        if not personal_date_question(question):
            return "unknown", []
        key = "user/practice_date"
    elif city and not partner:
        if re.search(r"\bdo I (?:currently )?live\b|\bmy home city\b|我(?:自己|现在)?住", question, re.I):
            key = "user/home_city"
        elif resident := named_resident(question):
            key = fact_key(resident, "home_city", None)
        else:
            person = re.search(r"\bdoes (my [a-z]+|[A-Z][\w'’-]*) (?:currently )?live\b", question)
            if person:
                key = fact_key(person[1], "home_city", None)
    if re.search(r"database exam|数据库考试", question, re.I) and re.search(
            r"\b(?:status|finished|over)\b|状态|考完", question, re.I) and re.search(r"\bmy\b|我的", question, re.I):
        key = "user/database_exam"
    if key:
        if ((key == "user/practice_date" and re.search(r"\boriginal(?:ly)?\b|最初|原本", question, re.I))
                or (key == "user/speaking_goal" and asks_original_goal(question))):
            row = db.execute("SELECT source_session_id, fact_key, fact_value FROM vela.fact_event "
                             "WHERE fact_key=%s AND effective_at <= %s AND fact_value IS NOT NULL "
                             "ORDER BY effective_at LIMIT 1", (key, at)).fetchone()
        else:
            row = db.execute("SELECT source_session_id, fact_key, fact_value FROM vela.latest_revision(%s,%s)",
                             (key, at)).fetchone()
        return (row[2] or "unknown", [row]) if row else ("unknown", [])
    return None
