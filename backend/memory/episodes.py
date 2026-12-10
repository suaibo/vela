"""Return a bounded historical digest assembled from the original fact revisions."""
from datetime import date, timedelta
import os
import re
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, HTTPException, Query
import psycopg
from psycopg.rows import dict_row
from pydantic import AwareDatetime


router = APIRouter(prefix="/v1")


@router.get("/episodes")
def episodes(limit: Annotated[int, Query(ge=1, le=100)] = 25,
             before: AwareDatetime | None = None, before_id: UUID | None = None):
    if (before is None) != (before_id is None):
        raise HTTPException(422, "Both episode cursor fields are required")
    with psycopg.connect(os.environ["VELA_DATABASE_URL"], row_factory=dict_row) as db:
        rows = db.execute("""SELECT session_id, started_at AS first_turn_at, ended_at AS last_turn_at,
                    coalesce(finished_at, ended_at) AS sort_at, finished_at, duration_seconds,
                    user_turns, saved, cardinality(limited_indices) AS limited_turns
                FROM vela.session_receipt WHERE coalesce(finished_at, ended_at) IS NOT NULL
                  AND (%s::timestamptz IS NULL OR (coalesce(finished_at, ended_at), session_id) < (%s,%s))
                ORDER BY coalesce(finished_at, ended_at) DESC, session_id DESC LIMIT %s""",
                          (before, before, before_id, limit + 1)).fetchall()
    cursor = {"before": rows[limit-1]["sort_at"], "before_id": rows[limit-1]["session_id"]} if len(rows) > limit else None
    return {"items": rows[:limit], "next": cursor}


@router.get("/progress/daily")
def daily(timezone: Annotated[str, Query(min_length=1, max_length=80)],
          floor_minutes: Annotated[int, Query(ge=1, le=1440)] = 3):
    with psycopg.connect(os.environ["VELA_DATABASE_URL"], row_factory=dict_row) as db:
        clock = db.execute("""SELECT (now() AT TIME ZONE name)::date AS today
                              FROM pg_timezone_names WHERE name=%s""", (timezone,)).fetchone()
        if not clock:
            raise HTTPException(422, "Unknown time zone")
        today = clock["today"]
        rows = db.execute("""SELECT day, sum(user_turns) AS turns, coalesce(sum(duration_seconds),0) AS known_seconds,
                        count(*) FILTER (WHERE duration_seconds IS NULL) AS untimed_calls
                    FROM (SELECT (coalesce(finished_at, ended_at) AT TIME ZONE %s)::date AS day,
                                 user_turns, duration_seconds FROM vela.session_receipt) calls
                    WHERE day <= %s GROUP BY day""", (timezone, today)).fetchall()
    days = {row["day"]: row for row in rows}
    def progress(day: date):
        row = days.get(day, {"day": day, "turns": 0, "known_seconds": 0, "untimed_calls": 0})
        met = row["turns"] >= 3 or row["known_seconds"] >= floor_minutes * 60
        return {**row, "floor_met": True if met else None if row["untimed_calls"] else False}

    cursor = today if progress(today)["floor_met"] is True else today - timedelta(days=1)
    streak = 0
    while cursor in days and progress(cursor)["floor_met"] is True:
        streak += 1
        cursor -= timedelta(days=1)
    return {"timezone": timezone, "floor_minutes": floor_minutes, "confirmed_streak_days": streak,
            "items": [progress(today - timedelta(days=i)) for i in range(6, -1, -1)]}



RECAP = re.compile(
    r"(?:(?:我们)?上(?:次|一[场次])(?:通话|聊天|对话)?(?:中|时)?(?:我们)?(?:都|主要)?(?:谈|说|聊)(?:了|过)?(?:些|点)?什么|"
    r"(?:回顾|总结)(?:一下)?(?:我们)?上(?:次|一场)(?:通话|聊天|对话)|"
    r"(?:what did we (?:talk|chat) about (?:last time|(?:in|during) (?:our|the) last (?:call|chat|session))|"
    r"(?:recap|summarize) (?:our|the) (?:last|previous) (?:call|chat|session)))", re.I)


def episode_for(db, question, at):
    if not RECAP.fullmatch(question.strip(" \t\n.!?。！？")):
        return None
    row = db.execute("""
        SELECT session_id, started_at, ended_at, user_turns, saved FROM vela.session_receipt
        WHERE ended_at <= %s ORDER BY ended_at DESC, session_id LIMIT 1
    """, (at,)).fetchone()
    if not row:
        return {"status": "unknown", "answer": None, "evidence": []}
    source, start, end, turns, saved = row
    facts = db.execute("""
        SELECT fact_key, fact_value, effective_at FROM (
            SELECT DISTINCT ON (fact_key) fact_key, fact_value, effective_at
            FROM vela.fact_event WHERE source_session_id=%s ORDER BY fact_key, effective_at DESC
        ) latest ORDER BY effective_at DESC, fact_key LIMIT 4
    """, (source,)).fetchall()
    return {"status": "episode", "answer": None,
            "episode": {"session": str(source), "started_at": start.isoformat(), "ended_at": end.isoformat(),
                        "user_turns": turns, "saved_updates": saved},
            "evidence": [{"key": k, "value": v, "effective_at": ts.isoformat(), "source_session": str(source)}
                         for k, v, ts in facts]}
