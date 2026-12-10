"""Surface forms shared by conversation evidence, excerpt edits and phrase offers."""
from functools import lru_cache
import re

from .lexicon import exam_words

# Separate only attested transitive verb-particle pairs. Restrict split objects
# to pronouns and a few unambiguous nouns; e.g. "called my friend off campus".
SEPARABLE = {
    "bring up": (("bring", "brings", "brought", "bringing"), ("topic", "issue")),
    "call off": (("call", "calls", "called", "calling"), ("meeting", "game", "trip")),
    "hand out": (("hand", "hands", "handed", "handing"), ("papers", "forms")),
    "look up": (("look", "looks", "looked", "looking"), ("word", "address")),
    "pick up": (("pick", "picks", "picked", "picking"), ("parcel", "package", "keys")),
    "put off": (("put", "puts", "putting"), ("appointment", "checkup", "meeting", "decision", "registration", "exam", "trip")),
    "take off": (("take", "takes", "took", "taken", "taking"), ("coat", "shoes", "jacket")),
    "turn down": (("turn", "turns", "turned", "turning"), ("offer", "volume", "invitation")),
}


@lru_cache(maxsize=2048)
def head_forms(term):
    if term in SEPARABLE:
        return frozenset(SEPARABLE[term][0])
    head = term.split()[0]
    return frozenset([head, *filter(None, exam_words().get(head, {}).get("forms", "").split("|"))])


@lru_cache(maxsize=2048)
def term_pattern(term):
    if term in SEPARABLE:
        forms, nouns = SEPARABLE[term]
        particle = term.split()[1]
        noun = "(?:" + "|".join(nouns) + ")"
        if term == "put off":
            noun = r"(?:(?:follow[- ]up|annual|medical|next|weekly|final)\s+){0,2}" + noun
        obj = r"(?:it|them|(?:the|my|our|that|this)\s+" + noun + ")"
        adjacent = particle + (r"(?!\s+to\b)" if term == "look up" else "")
        body = r"(?:" + "|".join(forms) + r")\s+(?:" + adjacent + "|" + obj + r"\s+" + particle + ")"
        if term == "put off":
            body += r"(?!\s+(?:by (?:the |its )?(?:smell|taste)|my food)\b)"
    else:
        forms = exam_words().get(term, {}).get("forms", "").split("|")
        body = "|".join(re.escape(f).replace("'", "['’]") for f in (term, *forms) if f)
    return re.compile(r"(?<![a-z-])(?<![a-z]['’])(?:" + body + r")(?![a-z-]|['’][a-z])", re.I)


def offered_term(fragment):
    key = fragment.lower().replace("’", "'")
    return next((term for term in SEPARABLE if term_pattern(term).fullmatch(key)), key)
