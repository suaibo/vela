"""Resolve a practice date against the local calendar day of the user's turn."""
import re
from datetime import date, timedelta

from dateutil.parser import parse as parse_date


ABSOLUTE = re.compile(r"(?<![\d-])\d{4}-\d{2}-\d{2}(?![\d-])|\b(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|"
                      r"May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:tember)?|Oct(?:ober)?|Nov(?:ember)?|"
                      r"Dec(?:ember)?)\s+\d{1,2}(?:st|nd|rd|th)?(?:,?\s+\d{4})?\b", re.I)
OFFSETS = {"今天": 0, "今日": 0, "明天": 1, "明日": 1, "后天": 2, "today": 0, "tomorrow": 1,
           "the day after tomorrow": 2, "day after tomorrow": 2}
RELATIVE = re.compile(r"今天|今日|明天|明日|后天|\b(?:(?:the )?day after tomorrow|tomorrow|today)\b", re.I)
WEEKDAYS = ("monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday")
DAY = "|".join(WEEKDAYS)
WEEKDAY = re.compile(rf"\b(?:(this|next) )?({DAY})(?: (next|this) week)?\b|"
                     r"(?:(这|本|下)(?:个)?)?(?:星期|周|礼拜)([一二三四五六日天])", re.I)
VAGUE = re.compile(r"\b(?:next|last|this) (?:week|month|year|semester|weekend)\b|"
                   r"\b(?:or|either|between|until|sometime|around|before|after|every|each)\b|"
                   r"或|大概|左右|之前|之后|每天|每周|每个|下下|周末|下个?月|过几天|以后", re.I)
# Only collapse a plan without a date when the cancellation is explicitly unqualified.
UNDATED_CANCEL = re.compile(r"(?:(?:[\w'’-]+ and I|I|we) (?:have )?(?:cancelled|canceled|called off) "
                            r"(?:our |my |the )?(?:next )?(?:speaking (?:practice|session)|practice session)(?: altogether)?|"
                            r"(?:our |my |the )?(?:next )?(?:speaking (?:practice|session)|practice session) "
                            r"(?:is|was|has been) (?:off|cancelled|canceled|called off)|"
                            r"(?:我们|咱们|我)?(?:把)?(?:这次|下次)?(?:的)?(?:口语练习|练口语)(?:就)?(?:取消|作废)了?|"
                            r"(?:我们|我|咱们)取消了(?:这次|下次)?(?:的)?口语练习)", re.I)
CANCELLED_PRACTICE = re.compile(
    r"(?:cancelled|canceled|called off)\s+(?:(?:my|our|the|next|today['’]s|tomorrow['’]s)\s+)*"
    r"(?:speaking practice|speaking session|practice session)\b|"
    r"\b(?:speaking practice|speaking session|practice session)\b(?:(?!\b(?:and|but|train|flight)\b)[^,，]){0,55}?"
    r"\b(?:is|was|has been) (?:cancelled|canceled|called off|off)\b|"
    r"取消[^，,]{0,18}?(?:口语练习|练口语)|(?:口语练习|练口语)[^，,]{0,12}?(?:取消|作废)", re.I)

_PARTICIPANT = re.compile(
    r"\b(?:I|we)(?:['’](?:ll|ve|re|m))?\s+(?:(?:also|both|just|already|will|usually|uh)\s+)*"
    r"(?:have|having|had|are|am|plan|do|did|meet|practi[cs](?:e|ing)|book(?:ed)?|scheduled?|rescheduled?|"
    r"moved?|switch(?:ed)?|cancel(?:led|ed)?|call(?:ed)? off)\b|"
    r"\b(?:our|my) (?:next |weekly )?(?:speaking|practice|session)\b|"
    r"我们|咱们|[我咱](?=\s*(?:的(?:英语)?口语练习|[和跟与约要会把将]|练|取消|打算|准备|今天|明天|后天|下周|周[一二三四五六日天]))|"
    r"^(?:(?:the )?speaking practice|口语练习|练口语)", re.I)
_OTHER_PLAN = re.compile(r"\b(?:his|her|their|someone else's|heard|said|told me)\b|[她他](?:的|们?说)", re.I)
_POSSESSIVE = re.compile(r"\b([\w-]+)['’]s\s+(?:(?:next|weekly|english|speaking)\s+)*"
                         r"(?:practice|speaking session)\b", re.I)
_TIME_POSSESSORS = {"tomorrow", "today", "yesterday", *WEEKDAYS}


def personal_plan_clause(text):
    if _OTHER_PLAN.search(text):
        return None
    # A new, unqualified plan can follow a remark about the speaker's
    # own circumstances. Resolve dates from the plan clause alone.
    aside = re.fullmatch(r"(?:我|我们|咱们)自己的[^,，。！？“”\"]+[,，]\s*((?:口语练习|练口语).+)", text)
    if aside:
        text = aside[1]
    if not _PARTICIPANT.search(text):
        return None
    if any(m[1].casefold() not in _TIME_POSSESSORS for m in _POSSESSIVE.finditer(text)):
        return None
    # In “我取消了妹妹明天的口语练习”, I performed the cancellation, but the plan was hers.
    obj = re.search(r"(?:取消(?:了)?|把|将)([^，,]{0,45}?)(?:口语练习|练口语)", text)
    if obj:
        modifiers = WEEKDAY.sub("", RELATIVE.sub("", ABSOLUTE.sub("", obj[1])))
        if not re.fullmatch(r"(?:我们|咱们|我|原定|这次|下次|的|在|于|\s)*", modifiers):
            return None
    return text


_ACTIVITY = (r"(?:(?:my|our|the)\s+)?(?:(?:original|next|new|current|english)\s+)*"
             r"(?:speaking (?:practice|session)|practice(?: session)?|口语练习)")
_DATE_QUERY = re.compile(
    rf"(?:when (?:is|was)|what (?:day|date) (?:is|was)) {_ACTIVITY}(?: (?:on|scheduled|planned|again))?|"
    rf"what(?: is|'s|’s) the (?:(?:new|original|current|next) )?date (?:of|for) {_ACTIVITY}|"
    rf"(?:what|which) (?:day|date) (?:is|was) {_ACTIVITY}(?: on)?|"
    r"(?:when|(?:on )?what (?:day|date)) (?:do|did|will|can|should) (?:we|I) "
    r"(?:have (?:our |my )?(?:speaking )?practice|practi[cs]e(?: speaking| English)?|meet for speaking practice)|"
    rf"when {_ACTIVITY} (?:is|was)(?: scheduled)?|"
    r"what date did (?:we|I) (?:set|choose|agree on) for (?:our |my )?speaking practice|"
    r"(?:和搭档|we) originally agreed to meet on what date|"
    r"(?:我们(?:的)?|我的|咱们(?:的)?)?(?:下次|这次|原本|最初|现在)?(?:英语)?(?:口语练习|练口语)"
    r"(?:原本|最初|现在)?(?:日期|时间)?(?:安排|约|定|改)?(?:是|在|到)?(?:哪天|几号|哪一天)|"
    r"(?:我们|咱们|我)?(?:现在|原本|最初)?(?:还)?(?:约在|约好在|定在|在)?(?:哪天|几号|哪一天)"
    r"(?:一起)?(?:练\s*(?:口语|speaking)|口语练习)", re.I)


def personal_date_question(question):
    # An unrecognized participant cannot authorize returning the owner's plan as evidence.
    text = question.strip().rstrip("。！？.!?").strip()
    text = re.sub(r"^(?:please remind me|remind me|do you (?:remember|know))[,，]?\s+|"
                  r"^(?:提醒我一下|请提醒我|你还记得|你记得)[,，]?\s*", "", text, flags=re.I)
    return bool(_DATE_QUERY.fullmatch(text))


def resolve_dates(text, day):
    """Return a set of ISO dates, or None when a date is invalid or ambiguous."""
    anchor = date.fromisoformat(day)
    if "下下" in text or "上上" in text:
        return None
    dates = set()
    absolute = ABSOLUTE.findall(text)
    try:
        for token in absolute:
            dates.add(parse_date(token, default=parse_date(day)).date())
    except (ValueError, OverflowError):
        return None
    rest = ABSOLUTE.sub(" ", text)
    for token in RELATIVE.findall(rest):
        dates.add(anchor + timedelta(days=OFFSETS[token.casefold()]))
    rest = RELATIVE.sub(" ", rest)
    for match in WEEKDAY.finditer(rest):
        prefix, english, week, chinese, symbol = match.groups()
        weekday = WEEKDAYS.index(english.lower()) if english else "一二三四五六日".index(symbol.replace("天", "日"))
        if not (week or chinese or prefix and prefix.lower() == "this"):
            # Bare weekdays and "next Friday" vary by speaker. An explicit date can disambiguate.
            if len(dates) != 1 or next(iter(dates)).weekday() != weekday:
                return None
            continue
        next_week = (week or "").lower() == "next" or chinese == "下"
        dates.add(anchor + timedelta(days=weekday - anchor.weekday() + 7 * next_week))
    if VAGUE.search(WEEKDAY.sub(" ", rest)):
        return None
    return {value.isoformat() for value in dates}
