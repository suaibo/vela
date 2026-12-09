"""Resolve questions about who used a personal expression from surviving sentence evidence."""
import re


WORD = r"(?:英语|英文)?(?:表达|短语|单词|词)"
WHICH = rf"(?:哪个|哪一个|什么){WORD}"
TERM = r"(?P<term>[a-z]+(?:['’-][a-z]+)*(?: [a-z]+(?:['’-][a-z]+)*){0,5})"
ENGLISH = r"(?:which|what) (?:english )?(?:phrase|expression|word)"
FIRST = r"我(?:已经|以前|曾经)?(?:自己先|先|独立|主动)(?:用|说)"
ECHO = r"我(?:跟着你|接着你|跟着搭子)(?:用|说|重复)"
PARTNER = r"(?:你|搭子)(?:当时|在聊天里|在对话中)?(?:用|说)"

USAGE = {
    "user_first": re.compile(
        rf"{FIRST}(?:对过|过|了)?{WHICH}|哪个{WORD}是我自己先(?:用|说)(?:出来)?的|"
        rf"{ENGLISH} (?:did i use|have i used) (?:on my own|without (?:a|your) prompt)|"
        rf"{FIRST}\s*{TERM}\s*的原句是什么", re.I),
    "user_followup": re.compile(
        rf"{ECHO}(?:过|了)?{WHICH}|{ENGLISH} did i (?:repeat|say) after you|"
        rf"{ECHO}\s*{TERM}\s*的原句是什么", re.I),
    "assistant_use": re.compile(
        rf"{PARTNER}(?:过|了)?{WHICH}|{ENGLISH} did you use (?:in our (?:chat|conversation)|when we talked)|"
        rf"{PARTNER}\s*{TERM}\s*的原句是什么", re.I),
    "assistant_first": re.compile(
        rf"(?:你|搭子)先(?:用|说)(?:过|了)?{WHICH}|哪个{WORD}是(?:你|搭子)先(?:用|说)的|"
        rf"{ENGLISH} did you (?:introduce|use first)|(?:你|搭子)先用\s*{TERM}\s*的原句是什么", re.I),
}


def usage_example(db, question, at):
    text = question.strip().rstrip("?？.!。！").strip()
    for kind, pattern in USAGE.items():
        match = pattern.fullmatch(text)
        if not match:
            continue
        term = match["term"].lower().replace("’", "'") if match["term"] else None
        first = kind == "assistant_first"
        stored_kind = "assistant_use" if first else kind
        row = db.execute("""
            SELECT term,session_id,spoken_at,role,sentence,id,assistant_first FROM vela.vocab_example
            WHERE kind=%s AND spoken_at<=%s AND (%s::text IS NULL OR term=%s)
            AND (NOT %s OR assistant_first IS TRUE)
            ORDER BY spoken_at DESC,term,id LIMIT 1
        """, (stored_kind, at, term, term, first)).fetchone()
        if row is None:
            return {"scope": "vocab_usage", "status": "unknown", "answer": None, "evidence": []}
        word, session, spoken, role, sentence, example_id, assistant_first = row
        return {"scope": "vocab_usage", "status": "found", "answer": sentence if term else word,
                "evidence": [{"term": word, "kind": stored_kind, "role": role, "sentence": sentence,
                              "assistant_first": assistant_first,
                              "source_session": str(session), "effective_at": spoken.isoformat(),
                              "example_id": str(example_id)}]}
    return None
