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
