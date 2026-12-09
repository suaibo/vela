"""Resolve explicit residence misattributions against the known temporal state."""
import re
from difflib import SequenceMatcher

from .extraction import CITY, PERSON
from .locations import city_names
from .postgres import fact_key
from .quotations import mask_direct_speech


# Full utterance matches keep questions, conditional examples, quotations and
# other people's reported corrections out of the personal timeline.
EN = re.compile(
    rf"(?:(?i:I (?:mixed up|swapped) (?:the|their) names(?: earlier)?|correction|sorry)[,:.! ]+)?"
    rf"(?i:it (?:was|is) )(?P<right>{PERSON}),? (?i:not) (?P<wrong>{PERSON}),? "
    rf"(?i:who lives in) (?P<city>{CITY})[.!。]?"
)
ZH_NAME = rf"(?:{PERSON}|[\u4e00-\u9fff]{{2,4}})"
INLINE_MARK = re.compile(
    r"[.!。！,，;；]\s*(?:(?i:sorry)[,\s]*(?=(?i:that was|I meant|(?:her|his|their|the correct) name)\b)"
    r"|(?:我)?刚才(?:那个)?名字说错了[，,：:\s]*)"
)
INLINE_RESIDENT = re.compile(rf"(?P<old>{ZH_NAME})\s*(?:(?i: lives in )|住在\s*)(?P<city>{CITY})")
INLINE_NAME = re.compile(
    rf"(?:(?:(?i:(?:I meant )?(?:her|his|their|the correct) name (?:is|was))\s+|(?:应该叫|[他她]叫)\s*)"
    rf"|(?P<implicit>(?i:that was|I meant)\s+))(?P<new>{ZH_NAME})[.!。！]?"
)
UNNAMED = re.compile(r"^[我你他她]|^(?:my|the|maybe|unknown)\b|^(?:不确定|不知道)$", re.I)
ZH = re.compile(
    rf"(?:关于\s*(?P<reference>{CITY})\s*那句[，,、]?\s*)?"
    rf"(?:(?:我)?(?:把名字说反了|把名字记反了|说错名字了|更正一下)[。！:：，, ]+)?"
    rf"住在\s*(?P<city>{CITY})\s*的是\s*(?P<right>{ZH_NAME})\s*[,，]\s*不是\s*(?P<wrong>{ZH_NAME})[。！.!]?"
)
CITY_REFERENCE = re.compile(
    rf"(?:(?i:about (?:the person|who) (?:who lives in|living in|lives in) )(?P<en_city>{CITY})"
    rf"[,，: ]+(?i:I meant) (?P<en_name>{PERSON})|"
    rf"刚才说住在\s*(?P<zh_city>{CITY})\s*的那(?:个|位)人[，,：: ]*我指的是\s*(?P<zh_name>{ZH_NAME}))[.!。！]?"
)
CORRECTION_INTRO = r"(?:(?i:oops|sorry|correction)[,.! ]+)?(?:(?i:I (?:made a typo|got the name wrong|mixed up the names))[,.! ]+)?"
RESIDENT = re.compile(
    CORRECTION_INTRO + rf"(?i:the (?:person|friend) (?:who lives|living) in) (?P<city>{CITY}) "
    rf"(?i:is|was) (?P<right>{PERSON}),? (?i:not) (?P<wrong>{PERSON})[.!]?"
)
WRITTEN_NAME = re.compile(
    rf"(?:(?:不好意思|抱歉|更正一下)[，,。 ]*)?我(?:之前|先前|刚才)?把住在\s*(?P<city>{CITY})\s*的"
    rf"(?:人|朋友|同事|同学)(?:的)?名字(?:写成|记成|说成)了?\s*(?P<wrong>{ZH_NAME})\s*[，,。]\s*"
    rf"(?:其实叫|实际叫|应该是|正确的是)\s*(?P<right>{ZH_NAME})[。.!！]?"
)


def correction_updates(db, text, at, session_id):
    def owners(city):
        rows = db.execute("""SELECT DISTINCT split_part(fact_key,'/',1) FROM vela.fact_event
                             WHERE source_session_id=%s AND effective_at < %s
                             AND split_part(fact_key,'/',2)='home_city' AND lower(fact_value)=lower(%s)
                             LIMIT 2""", (session_id, at, city)).fetchall()
        return [r[0] for r in rows]

    def latest(who):
        return db.execute("SELECT fact_value FROM vela.latest_revision(%s,%s)",
                          (fact_key(who, "home_city", None), at)).fetchone()

    return resolve_correction(text, latest, owners)


def inline_residence(text, latest):
    """A repair of this statement supplies one fact, never a retraction of an older person."""
    marker = INLINE_MARK.search(text)
    if not marker:
        return None
    assertion = text[:marker.start()].strip()
    if not re.search(r"\blives? in\b|住在", assertion, re.I):
        return None
    resident = INLINE_RESIDENT.fullmatch(assertion)
    repair = INLINE_NAME.fullmatch(text[marker.end():].strip())
    if not resident or not repair:
        return []
    old, city, new = resident["old"], resident["city"], repair["new"]
    if not distinct_names(new, old) or UNNAMED.match(old) or UNNAMED.match(new):
        return []
    if repair["implicit"]:
        # A bare replacement can refer to the city. Require a close spelling
        # of the person and reject a place reading of either name.
        old_key, city_key, new_key = old.casefold(), city.casefold(), new.casefold()
        similarity = SequenceMatcher(None, old_key, new_key).ratio()
        if (old_key in city_names() or new_key in city_names() or similarity < 0.8
                or similarity <= SequenceMatcher(None, city_key, new_key).ratio()):
            return []
    prior = latest(new)
    if prior and (prior[0] is None or prior[0].casefold() != city.casefold()):
        return []
    return [(new, "home_city", city)]


def resolve_correction(text, latest, owners, *, inline_latest=None):
    """None means ordinary input. [] means recognized but unsafe to apply."""
    text = mask_direct_speech(text).strip()
    inline = inline_residence(text, inline_latest or latest)
    if inline is not None:
        return inline
    match = next((m for pattern in (EN, ZH, RESIDENT, WRITTEN_NAME)
                  if (m := pattern.fullmatch(text))), None)
    if match:
        right, wrong, city = (match[k] for k in ("right", "wrong", "city"))
        if match.groupdict().get("reference") and match["reference"].casefold() != city.casefold():
            return []
    else:
        reference = CITY_REFERENCE.fullmatch(text)
        if not reference:
            return None
        right = reference["en_name"] or reference["zh_name"]
        city = reference["en_city"] or reference["zh_city"]
        # An omitted name can refer only to a unique residence mentioned in
        # this conversation. Older calls and same-city names are ambiguous.
        matches = owners(city)
        if len(matches) != 1:
            return []
        wrong = next(iter(matches))
    return reassign_residence(right, wrong, city, latest)


def distinct_names(right, wrong):
    pronouns = {"i", "she", "he", "they", "we", "you", "user", "我", "我们", "你", "你们", "他", "她", "他们", "她们"}
    return right.casefold() != wrong.casefold() and all(n.casefold() not in pronouns for n in (right, wrong))


def reassign_residence(right, wrong, city, latest):
    if not distinct_names(right, wrong):
        return []
    old, target = latest(wrong), latest(right)
    if not old or not old[0] or old[0].casefold() != city.casefold():
        return []
    if target and (not target[0] or target[0].casefold() != city.casefold()):
        return []
    updates = [(wrong, "home_city", None)]
    if not target:
        updates.append((right, "home_city", city))
    return updates
