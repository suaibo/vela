"""Read-through projection of current-call residence statements. No database writes."""
from collections import defaultdict
import re

from .corrections import resolve_correction
from .clarification import review
from .extraction import extract_updates, PERSON
from .postgres import fact_key, permitted_updates


NAMED_CITY = re.compile(rf"(?:(?i:where does) (?P<en>{PERSON}) (?i:(?:currently )?live)|"
                        rf"(?P<zh>{PERSON}|(?![我你他她咱它])[\u4e00-\u9fff]{{2,4}}?)(?:现在)?住(?:在哪儿|在哪里|在哪座城市|哪儿|哪里))[?？.。]?",
                        re.ASCII)
PARTNER_CITY = re.compile(r"(?:where does my (?:current )?(?:speaking|practice|conversation) partner "
                          r"(?:currently )?live|我(?:现在的|的(?:现任)?)?(?:口语搭档|语伴)"
                          r"(?:现在)?住(?:在哪儿|在哪里|在哪座城市|哪儿|哪里))[?？.。]?", re.I)


def residence_preview(db, question, turns, now):
    match = NAMED_CITY.fullmatch(question.strip())
    partner_lookup = PARTNER_CITY.fullmatch(question.strip())
    if not match and not partner_lookup:
        return None
    pending = {}
    mentions = defaultdict(set)

    def latest(key, at):
        stored = db.execute("""SELECT fact_value,effective_at,source_session_id,
                               CASE WHEN source_session_id IS NULL THEN 'owner' ELSE 'stored' END
                               FROM vela.latest_revision(%s,%s)""",
                            (key, at)).fetchone()
        active = pending.get(key)
        return active if active and (not stored or active[1] > stored[1]) else stored

    repairs = review(turns).repairs
    for i, t in sorted(enumerate(turns), key=lambda pair: pair[1].at):
        if t.role != "user" or t.at > now:
            continue
        def city(who):
            return latest(fact_key(who, "home_city", None), t.at)

        if i in repairs:
            partner = latest("user/practice_partner", t.at)
            updates = repairs[i].updates(city, partner[0] if partner and partner[3] == "current_call" else None)
        else:
            updates = resolve_correction(t.text, city, lambda name: mentions[name.casefold()])
        correction = updates is not None
        if updates is None:
            updates = extract_updates([{"role":"user", "text":t.text}], t.at.date().isoformat(),
                                      lambda *_: {"events":[]})
        for who, field, value in permitted_updates(db, updates, t.at, atomic=correction):
            if field in {"home_city", "practice_partner"}:
                pending[fact_key(who, field, value)] = (value, t.at, None, "current_call")
                if field == "home_city" and value:
                    mentions[value.casefold()].add(who.casefold())

    evidence = []
    def read(key):
        row = latest(key, now)
        if row:
            item = {"key": key, "value": row[0], "effective_at": row[1].isoformat(),
                    "source": row[3]}
            if row[2]:
                item["source_session"] = str(row[2])
            evidence.append(item)
            return row[0]

    subject = read("user/practice_partner") if partner_lookup else match["en"] or match["zh"]
    value = read(fact_key(subject, "home_city", None)) if subject else None
    return {"status":"found" if value else "unknown","scope":"residence_lookup","answer":value or "unknown",
            "evidence":evidence}
