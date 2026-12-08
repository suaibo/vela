"""Return a bounded historical digest assembled from the original fact revisions."""
import re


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
