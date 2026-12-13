"""Ground proposed memory changes in the user's words before persistence."""

import re
from dataclasses import dataclass
from typing import Literal

from pydantic import BaseModel, ValidationError

from .limits import IncompleteModelOutput, PROPOSAL_INPUT_BYTES
from .locations import spoken_self_city
from .practice_dates import CANCELLED_PRACTICE, UNDATED_CANCEL, personal_plan_clause, resolve_dates
from .profile import learner_update
from .quotations import QUOTE_GAP, mask_direct_speech, quote_spans
from .residence_intent import PERSON
from .text_norm import normalize_zh
from .vocab_matching import term_pattern


class ProposedEvent(BaseModel, extra="forbid"):
    field: Literal["practice_date", "practice_partner", "home_city", "database_exam", "used_expression"]
    value: str
    quote: str


class Proposal(BaseModel, extra="forbid"):
    events: list[ProposedEvent]


PROPOSAL = Proposal.model_json_schema()
PROMPT = """Extract only affirmed personal memory updates from these user turns.
For each event quote one exact supporting clause, and give its value. Use an empty
array for no new information. Exclude guesses, examples and negated propositions.
Use names for practice_partner, ISO dates for practice_date, and finished/upcoming
for database_exam. For used_expression
give the idiomatic English expression the speaker personally used, not their whole
sentence. Direct residence statements and cancellations are handled separately."""

UNCERTAIN = re.compile(r"\b(?:if|might|maybe|hypothetically|example|textbook|pretend|would|could|"
                       r"not|never|nope|\w+n['’]t)\b"
                       r"|如果|假如|可能|也许|举例|课本|不住|不在|不再|没住|没取消|没有取消|不取消|别取消|不要取消|别当|并非|不是", re.I)
PRACTICE = re.compile(r"speaking|practice|practise|练口语|口语练习|练习口语|口语搭档", re.I)
CANCEL = re.compile(r"\b(?:cancel(?:led|ed)|called off|is off)\b|取消(?:了)?|作废", re.I)
RESCHEDULE = re.compile(r"(?:\b(?:moved|rescheduled|rebooked|switched)\b.*?\b(?:to|for)\b|改到|改为|改成)(.*)$", re.I)
CITY = r"(?:[A-Z][a-zA-Z'’-]*(?:\s+[A-Z][a-zA-Z'’-]*)*|[\u4e00-\u9fff]{2,10})"
ADDRESS = re.compile(rf"(?:^|(?<=[,，:：]))\s*(?P<who>I|我(?:自己)?|{PERSON}|[\u4e00-\u9fff]{{1,4}}?)"
                     rf"(?:,\s*[^,，.]+,)?\s*(?:(?i:lives? in)\s+|住在|居住在)\s*(?P<city>{CITY})"
                     r"(?=\s*(?:[,，.!。！;；]|$))")
PARTNER = re.compile(r"partner|搭档|语伴", re.I)
NAMED_PARTNER = re.compile(rf"^(?P<name>{PERSON})\s+(?i:is my (?:new |current )?(?:speaking |practice )?partner)\b")
_PARTNER_LABEL = r"(?i:my (?:new |current )?(?:(?:speaking|practice|conversation) )?partner)"
_PARTNER_NAME = rf"(?:{PERSON}|[\u4e00-\u9fff]{{2,4}})"
PARTNER_IDENTITY = re.compile(
    rf"(?:(?i:actually|now)[, ]+)?{_PARTNER_LABEL}(?i:(?:['’]s name is| is(?: named)?| is called))\s+"
    rf"(?P<en>{_PARTNER_NAME})(?=\s*(?:(?i:now|this month|these days)\b|[,，]|$))|"
    rf"(?P<appositive>{PERSON})\s*,\s*{_PARTNER_LABEL}\s*(?=,|$)|"
    rf"(?:其实|现在)?我(?:的|现在的)(?:新|现任)?(?:口语搭档|语伴)(?:的名字是|是|叫)\s*"
    rf"(?P<zh>{_PARTNER_NAME})(?=\s*[,，]|$)"
)
SHARED_ACTIVITY = re.compile(rf"(?:我(?:和|跟|与)|(?i:\bwith)\s+)\s*({PERSON})(?![\w'-])", re.ASCII)
PRONOUN_PARTNER = re.compile(r"^(?:she|he|they)(?:['’]s| is| are|['’]re) my (?:new |current )?(?:speaking |practice )?partner\b"
                            r"|^[她他]是我的(?:口语)?搭档", re.I)
TEACHING_TERM = re.compile(r"""(?:try saying|use the (?:phrase|expression)|用这个表达)\s*[:：]?\s*['‘“"]([^'’”"\n]{1,80})['’”"]""", re.I)
DEMONSTRATION = re.compile(r"自己造.{0,3}句|我来造句|my (?:own )?(?:example|sentence)", re.I)
TERM_QUESTION = re.compile(r"\b(?:mean|spell|pronounce)\b|怎么说|什么意思", re.I)
OWN_EXAMPLE = r"(?:my own (?:example|sentence)|我来造句|(?:这句|这句话|这)?是我自己造的句子?)"
LABELED_QUOTE = re.compile(
    rf"(?:{OWN_EXAMPLE}(?: is)?\s*[:：,，]?\s*{QUOTE_GAP}|"
    rf"{QUOTE_GAP}[\s.!?。！？,，]*(?:(?:that|this)(?: is|['’]s) )?{OWN_EXAMPLE})[\s.!?。！？]*", re.I)


def suggested_terms(turns):
    """Teaching targets are vocabulary hints. They do not count as user usage."""
    return {term.strip() for t in turns if t["role"] == "assistant" for term in TEACHING_TERM.findall(t["text"])}


def location_updates(sentence):
    spoken = spoken_self_city(sentence)
    if spoken:
        yield "user", "home_city", spoken
        return
    settled = re.search(r"(?:^|[，,])\s*我(?:现在|已经)?定居(?:在)?([\u4e00-\u9fff]{2,8}?)了?$", sentence)
    if settled:
        yield "user", "home_city", settled[1]
    for match in ADDRESS.finditer(sentence):
        who = match["who"]
        if who.casefold() in {"he", "she", "they", "we", "you"} or who in {"他", "她", "他们", "我们", "你"}:
            continue
        subject = "user" if who in {"I", "我", "我自己"} else who
        if subject == "user" and re.search(r"\b(?:said|says|reads?|repeat|quoted?)\b|[她他]说|引述",
                                           sentence[:match.start()], re.I):
            continue
        yield subject, "home_city", match["city"].strip()


def demonstrated_terms(utterance, sentence, practice_terms):
    if (not DEMONSTRATION.search(utterance) or UNCERTAIN.search(sentence)
            or TERM_QUESTION.search(sentence)):
        return ()
    words = len(re.findall(r"\b[a-z]+\b", sentence, re.I))
    return tuple(term for term in sorted(practice_terms)
                 if words >= len(term.split()) + 2
                 and term_pattern(term.casefold()).search(sentence))


def quoted_demonstration_terms(raw, narration, targets):
    if not targets or not LABELED_QUOTE.fullmatch(narration.strip()):
        return set()
    span = next(quote_spans(raw), None)
    if span is None or not span[2]:
        return set()
    start, stop, _ = span
    sample = mask_direct_speech(raw[start + 1:stop - 1])
    used = set()
    for clause in re.split(r"[。！？.!?;；\n]", sample):
        if QUOTE_GAP not in clause:
            used.update(demonstrated_terms(raw, clause, targets))
    return used


def proposed_events(utterances, day, unresolved_terms, propose):
    # Reserve the rest of the local 4K context for instructions, framing and generation.
    # UTF-8 bytes provide a conservative bound for Qwen's byte-level tokenizer.
    prefix = f"Session date: {day}\n"
    budget = PROPOSAL_INPUT_BYTES - len(prefix.encode())

    def relevant(text):
        return (PARTNER.search(text) or
                re.search(r"数据库|database", text, re.I) or
                any(term in text.casefold() for term in unresolved_terms))

    if not any(map(relevant, utterances)):
        return [], False
    def extract_batch(content):
        try:
            response = propose(PROMPT, prefix + content, PROPOSAL)
            return Proposal.model_validate(response, strict=True).model_dump()["events"], False
        except (IncompleteModelOutput, ValidationError):
            return [], True

    content = "\n".join(utterances)
    if len(content.encode()) <= budget:
        return extract_batch(content)

    events = []
    limited = False
    batch = []
    used = 0

    def flush():
        nonlocal limited
        items, incomplete = extract_batch("\n".join(batch))
        events.extend(items)
        limited = limited or incomplete

    for utterance in utterances:
        for sentence in re.findall(r"[^。！？.!?;；\n]+[。！？.!?;；]*", utterance):
            size = len(sentence.encode())
            # Never turn the suffix of an overlong clause into an assertion by truncating its subject.
            if not relevant(sentence):
                continue
            if size > budget:
                limited = True
                continue
            if batch and used + 1 + size > budget:
                flush()
                batch, used = [], 0
            if batch:
                used += 1
            used += size
            batch.append(sentence)
    if batch:
        flush()
    return events, limited


@dataclass
class Extraction:
    updates: list
    limited: bool


def extract(turns, day, propose, *, current_practice_date=None, practice_terms=()):
    """Return (subject, field, value) tuples; quotes exist only during this call."""
    # A correction can invalidate a preceding clause. When its scope or the
    # corrected identity is ambiguous, defer this utterance in its entirety.
    retracts = re.compile(r"(?:that(?:['’]s| was| is).{0,24}(?:example|fictional|made.up)|"
                          r"sorry[,， ]+(?:that was|I meant)|刚才.{0,8}(?:举例|说错|听错))", re.I)
    targets = {term.casefold() for term in practice_terms if term}
    changes = {}

    def put(subject, field, value):
        expression_key = value.casefold() if field == "used_expression" else None
        changes[subject.casefold(), field, expression_key] = (subject, field, value)

    # Keep terminal questions distinct from declarative statements. A user may
    # still demonstrate an English expression by asking a question.
    pieces = []
    utterances = []
    unresolved = targets.copy()
    for turn in turns:
        if turn["role"] != "user":
            continue
        raw = normalize_zh(turn["text"])
        utterance = mask_direct_speech(raw)
        if retracts.search(utterance):
            continue
        utterances.append(utterance)
        # A self-authored example can establish use of the expression. Its
        # people, addresses and events remain inside the quotation.
        for term in sorted(quoted_demonstration_terms(raw, utterance, targets)):
            put("user", "used_expression", term)
            unresolved.discard(term)
        for match in re.finditer(r"([^。！？.!?;；\n]+)([。！？.!?;；\n]*)", utterance):
            sentence = match[1].strip()
            if QUOTE_GAP in sentence:
                continue
            used = demonstrated_terms(utterance, sentence, practice_terms)
            unresolved.difference_update(term.casefold() for term in used)
            pieces.append((utterance, sentence, match[2], used))
    # Only grounded target expressions can be credited. Already-proven
    # expressions need no model pass; other facts in the same turn still do.
    proposed, limited = proposed_events(utterances, day, unresolved, propose)
    for utterance, sentence, ending, used in pieces:
        question = "?" in ending or "？" in ending
        profile = learner_update(sentence, utterance) if not question else None
        if profile and (profile[2] is None or not UNCERTAIN.search(sentence)):
            put(*profile)
        if UNCERTAIN.search(sentence):
            continue
        for term in used:
            put("user", "used_expression", term)
        if not question:
            for update in location_updates(sentence):
                put(*update)
        plan_clause = personal_plan_clause(sentence) if not question and PRACTICE.search(sentence) else None
        if plan_clause and not re.search(
            r"原本|原来|originally|used to", plan_clause, re.I
        ):
            replacement = RESCHEDULE.search(plan_clause)
            dates = resolve_dates(replacement[1] if replacement else plan_clause, day)
            if CANCEL.search(plan_clause) and not replacement:
                if (UNDATED_CANCEL.fullmatch(plan_clause) or
                    (dates == {current_practice_date} and CANCELLED_PRACTICE.search(plan_clause))):
                    put("user", "practice_date", None)
                    current_practice_date = None
            elif dates and len(dates) == 1:
                current_practice_date = next(iter(dates))
                put("user", "practice_date", current_practice_date)

        named = NAMED_PARTNER.search(sentence)
        if not question and named and named["name"] not in {"She", "He", "This", "That"}:
            put("user", "practice_partner", named["name"])
        if not question and PRONOUN_PARTNER.search(sentence):
            prefix = utterance.partition(sentence)[0]
            previous = re.split(r"[。.!?！？]", prefix.rstrip(" 。.!?！？"))[-1]
            names = SHARED_ACTIVITY.findall(previous) if PRACTICE.search(previous) and not UNCERTAIN.search(previous) else []
            if len(names) == 1 and not re.search(r"\band\b|以及|、", previous, re.I):
                put("user", "practice_partner", names[0])
        if not question and re.search(r"数据库|database", sentence, re.I) and re.search(
            r"考完|\bexam (?:is|was) (?:over|finished)\b|\bI passed (?:my |the )?database exam\b", sentence, re.I
        ):
            put("user", "database_exam", "finished")
            continue
        for event in proposed:
            field, value = event["field"], event["value"].strip()
            quote = event["quote"].strip().strip("。！？.!?;；")
            if not quote or not value or quote.casefold() not in sentence.casefold() or (question and field != "used_expression"):
                continue
            if field == "practice_partner" and not named:
                identity = PARTNER_IDENTITY.match(sentence)
                if identity:
                    person = identity[identity.lastgroup]
                    if (person.casefold() == value.casefold() and person.casefold() in quote.casefold()
                            and person.casefold() not in {"unknown", "tbd", "she", "he", "they", "我自己", "不知道", "不确定"}):
                        put("user", field, person)
            elif (field == "used_expression" and value.casefold() in unresolved
                  and not TERM_QUESTION.search(sentence)
                  and value.casefold() in quote.casefold() and 1 < len(value.split()) <= 6):
                put("user", field, value)
            elif field == "database_exam" and re.search(r"数据库|database", sentence, re.I):
                if value in {"finished", "upcoming"}:
                    put("user", field, value)
    return Extraction(list(changes.values()), limited)


def extract_updates(turns, day, propose, *, current_practice_date=None, practice_terms=()):
    return extract(turns, day, propose, current_practice_date=current_practice_date,
                   practice_terms=practice_terms).updates
