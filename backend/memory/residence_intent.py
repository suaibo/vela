"""Identify the named person or current partner in a residence question."""
import re


PERSON = r"[A-Z][a-zA-Z'’-]*(?:\s+[A-Z][a-zA-Z'’-]*)*"
_NAMED_CITY = re.compile(
    rf"(?:(?i:where does) (?P<en>{PERSON}) (?i:(?:currently )?live)|"
    rf"(?P<zh>{PERSON}|(?![我你他她咱它])[\u4e00-\u9fff]{{2,4}}?)(?:现在)?住(?:在哪儿|在哪里|在哪座城市|哪儿|哪里))[?？.。]?",
    re.ASCII,
)


def named_resident(question):
    match = _NAMED_CITY.fullmatch(question.strip())
    return (match["en"] or match["zh"]) if match else None


PARTNER = re.compile(r"\b(?:speaking|practice|conversation)\s+partner\b|搭档|语伴", re.I)
_PLACE = re.compile(r"\b(?:where|which city|what city)\b|哪|什么(?:城市|地方)|居住地", re.I)
_RESIDENCE = re.compile(r"\b(?:live[sd]?|living|home city|based)\b|住|家在哪", re.I)
_EN_ROLE = r"(?:speaking|practice|conversation)\s+partner"
_EN_SUBJECT = rf"my (?:current |new )?{_EN_ROLE}"
_ZH_ROLE = rf"(?:口语搭档|搭档|语伴|{_EN_ROLE})"
_OWN = re.compile(
    rf"(?:where does {_EN_SUBJECT} (?:currently )?live(?: now)?|"
    rf"(?:what|which) city does {_EN_SUBJECT} (?:currently )?live in|"
    rf"(?:do you (?:know|remember) )?where {_EN_SUBJECT} (?:currently )?lives|"
    rf"(?:你(?:还)?记得|请问)?(?:换了(?:口语)?搭档(?:以后|之后)[，,]\s*)?"
    rf"我(?:现在的|的)?(?:现任|新)?\s*{_ZH_ROLE}\s*(?:现在)?"
    r"(?:住(?:在)?(?:哪儿|哪里|哪座城市|哪个城市|什么城市|什么地方)|家在哪(?:儿|里)?)(?:吗)?)", re.I)


def partner_residence_intent(question):
    """True for the owner's path, False for an unresolved path, None for other intents."""
    if PARTNER.search(question) and _PLACE.search(question) and _RESIDENCE.search(question):
        return _OWN.fullmatch(question.strip().rstrip("?？。.!！").strip()) is not None
    return None
