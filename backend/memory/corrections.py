"""Resolve explicit residence misattributions against the known temporal state."""
import re

from .extraction import CITY, PERSON
from .postgres import fact_key


# Full utterance matches keep questions, conditional examples, quotations and
# other people's reported corrections out of the personal timeline.
EN = re.compile(
    rf"(?:(?i:I (?:mixed up|swapped) (?:the|their) names(?: earlier)?|correction|sorry)[,:.! ]+)?"
    rf"(?i:it (?:was|is) )(?P<right>{PERSON}),? (?i:not) (?P<wrong>{PERSON}),? "
    rf"(?i:who lives in) (?P<city>{CITY})[.!。]?"
)
ZH_NAME = rf"(?:{PERSON}|[\u4e00-\u9fff]{{2,4}})"
ZH = re.compile(
    rf"(?:关于\s*(?P<reference>{CITY})\s*那句[，,、]?\s*)?"
    rf"(?:(?:我)?(?:把名字说反了|把名字记反了|说错名字了|更正一下)[。！:：，, ]+)?"
    rf"住在\s*(?P<city>{CITY})\s*的是\s*(?P<right>{ZH_NAME})\s*[,，]\s*不是\s*(?P<wrong>{ZH_NAME})[。！.!]?"
)


def correction_updates(db, text, at):
    """None means ordinary input. [] means recognized but unsafe to apply."""
    match = EN.fullmatch(text.strip()) or ZH.fullmatch(text.strip())
    if not match:
        return None
    right, wrong, city = (match[k] for k in ("right", "wrong", "city"))
    if right.casefold() == wrong.casefold() or (
        match.groupdict().get("reference") and match["reference"].casefold() != city.casefold()
    ):
        return []
    if any(n.casefold() in {"i", "she", "he", "they", "you", "user", "我们", "他们"} for n in (right, wrong)):
        return []
    def latest(who):
        return db.execute("SELECT fact_value FROM vela.latest_revision(%s,%s)",
                          (fact_key(who, "home_city", None), at)).fetchone()
    old, target = latest(wrong), latest(right)
    if not old or not old[0] or old[0].casefold() != city.casefold():
        return []
    if target and (not target[0] or target[0].casefold() != city.casefold()):
        return []
    updates = [(wrong, "home_city", None)]
    if not target:
        updates.append((right, "home_city", city))
    return updates
