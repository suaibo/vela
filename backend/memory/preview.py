"""Read-through projection of current-call residence statements. No database writes."""
from collections import defaultdict
import re

from .corrections import resolve_correction, reassign_residence
from .clarification import review
from .extraction import extract_updates, PERSON
from .postgres import fact_key


NAMED_CITY = re.compile(rf"(?:(?i:where does) (?P<en>{PERSON}) (?i:(?:currently )?live)|"
                        rf"(?P<zh>{PERSON}|(?![我你他她咱它])[\u4e00-\u9fff]{{2,4}}?)(?:现在)?住(?:在哪儿|在哪里|在哪座城市|哪儿|哪里))[?？.。]?",
                        re.ASCII)


def residence_preview(db, question, turns, now):
    match = NAMED_CITY.fullmatch(question.strip())
    if not match:
        return None
    subject = match["en"] or match["zh"]
    pending = {}
    mentions = defaultdict(set)

    def latest(who, at):
        key = fact_key(who, "home_city", None)
        stored = db.execute("SELECT fact_value,effective_at,source_session_id FROM vela.latest_revision(%s,%s)",
                            (key, at)).fetchone()
        active = pending.get(key)
        return active if active and (not stored or active[1] > stored[1]) else stored

    repairs = review(turns).repairs
    for i, t in sorted(enumerate(turns), key=lambda pair: pair[1].at):
        if t.role != "user" or t.at > now:
            continue
        if i in repairs:
            r = repairs[i]
            updates = reassign_residence(r.new, r.old, r.city, lambda who: latest(who, t.at))
        else:
            updates = resolve_correction(t.text, lambda who: latest(who, t.at), lambda city: mentions[city.casefold()])
        if updates is None:
            updates = extract_updates([{"role":"user", "text":t.text}], t.at.date().isoformat(),
                                      lambda *_: {"events":[]})
        for who, field, value in updates:
            if field == "home_city":
                pending[fact_key(who, field, value)] = (value, t.at, None)
                if value:
                    mentions[value.casefold()].add(who.casefold())

    row = latest(subject, now)
    value = row[0] if row else None
    evidence = []
    if row:
        evidence.append({"key": fact_key(subject, "home_city", value), "value": value,
                         "effective_at": row[1].isoformat(), "source": "stored" if row[2] else "current_call"})
        if row[2]:
            evidence[0]["source_session"] = str(row[2])
    return {"status":"found" if value else "unknown","scope":"residence_lookup","answer":value or "unknown",
            "evidence":evidence}
