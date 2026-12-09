"""Rank current single-owner facts; keep the historical vector baseline separate."""
import json
import re
from math import exp2

from .postgres import provenance


# Importance is a product prior per field, never a confidence in the user's words.
# (importance, half-life in days). Recency affects ranking, never validity.
POLICY = {
    "feedback_timing": (.95, 365), "home_city": (.75, 365),
    "practice_partner": (.85, 120), "practice_date": (.8, 14),
    "used_expression": (.65, 90), "database_exam": (.6, 60),
    "speaking_goal": (.9, 180), "preferred_topic": (.75, 180),
}
FIELD_CUES = {
    "feedback_timing": r"纠错|反馈|\b(?:feedback|corrections?|correct)\b",
    "home_city": r"住址|住在|居住|哪座城市|\b(?:residence|hometown|city|live|lives)\b",
    "practice_partner": r"搭档|语伴|\bpartner\b",
    "used_expression": r"短语|地道表达|自己用|\b(?:phrase|expression|idiom)\b",
    "practice_date": r"练习日期|练习时间|\bpractice date\b",
    "database_exam": r"数据库考试|\bdatabase exam\b",
    "speaking_goal": r"口语目标|\bspeaking goal\b",
    "preferred_topic": r"喜欢聊|聊天话题|\b(?:conversation|discussion) topic\b",
}
STOP = set("a an and are as at be by can chat conversation do does for from had have how i in is it "
           "last me my of on our previously remember said tell that the to we what when where which "
           "who with you about please was did user".split())


def terms(question):
    words = [w for w in re.findall(r"[a-z0-9]+", question.casefold()) if w not in STOP]
    for span in re.findall(r"[\u3400-\u9fff]+", question):
        words.extend(span[i:i + 2] for i in range(len(span) - 1))
    words.extend(field for field, cue in FIELD_CUES.items() if re.search(cue, question, re.I))
    return list(dict.fromkeys(words))[:80]


def hybrid(db, question, vector, at):
    """Union the top 16 from each channel. Return up to three auditable candidates."""
    rows = db.execute("""
        WITH latest AS MATERIALIZED (
            SELECT DISTINCT ON (fact_key) * FROM vela.fact_event
            WHERE effective_at <= %s ORDER BY fact_key, effective_at DESC
        ), scored AS MATERIALIZED (
            SELECT e.*, 1 - (v.embedding <=> %s::vector) AS cosine,
                (SELECT count(*) FROM unnest(%s::text[]) t
                 WHERE t = ANY(regexp_split_to_array(lower(e.fact_key || '/' || e.fact_value), '[^[:alnum:]_]+'))
                    OR (t ~ '[一-鿿]' AND strpos(lower(e.fact_key || '/' || e.fact_value), t) > 0)) AS hits
            FROM latest e LEFT JOIN vela.fact_embedding v USING (event_id)
            WHERE e.fact_value IS NOT NULL
        ), pool AS (
            (SELECT event_id FROM scored WHERE cosine IS NOT NULL ORDER BY cosine DESC, event_id LIMIT 16)
            UNION
            (SELECT event_id FROM scored WHERE hits > 0 ORDER BY hits DESC, cosine DESC NULLS LAST, event_id LIMIT 16)
        )
        SELECT s.source_session_id, s.fact_key, s.fact_value, s.effective_at, s.cosine, s.hits
        FROM scored s JOIN pool USING (event_id)
    """, (at, json.dumps(vector), terms(question))).fetchall()
    ranked = []
    for source, key, value, since, cosine, hits in rows:
        if not hits and (cosine is None or cosine < .86):
            continue
        # A candidate without exact support needs a high semantic match.
        semantic = max(0., min(1., ((cosine or 0.) - .75) / .25))
        lexical = 1 - .25 ** hits
        importance, days = POLICY.get(key.split("/")[1], (.5, 90))
        freshness = exp2(-max(0., (at - since).total_seconds()) / (86400 * days))
        score = .54 * semantic + .36 * lexical + .06 * importance + .04 * freshness
        ranked.append({**provenance(source), "key": key, "value": value,
                       "effective_at": since.isoformat(), "scores": {
                           "cosine": cosine, "lexical": lexical, "importance": importance,
                           "recency": freshness, "total": score}})
    return sorted(ranked, key=lambda row: (-row["scores"]["total"], row["key"]))[:3]
