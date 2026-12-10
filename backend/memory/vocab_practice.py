"""Observe vocabulary use and retain a bounded set of single-sentence examples."""
from dataclasses import dataclass
from datetime import datetime
import re
from typing import NamedTuple
from .quotations import quote_spans
from .vocab_matching import head_forms, term_pattern

WORDS = re.compile(r"[a-z]+(?:['-][a-z]+)*")
MEANING = re.compile(r"\b(?:mean(?:ing)?|pronounce|pronunciation|spell(?:ing)?|translate|definition)\b|什么意思|怎么(?:读|念|拼|说)|是啥意思|是什么意思")
# In "I mean, I..." and "I didn't mean to postpone it", mean describes the
# speaker's story. Keep the wording check for "mean by" and "mean to say".
CONVERSATIONAL_MEAN = re.compile(
    r"\bmean(?:ing)?(?=\s+to\s+(?!(?:say|ask|use|repeat|spell|pronounce|translate)\b)[a-z])"
    r"|\bi mean\b(?=[\s,，]*(?:i|we|you|he|she|it|they|my|our)\b)"
    r"|\byou know what i mean\b(?=\s*(?:$|[,，.!?。！？]))"
)
MENTION = re.compile(r"\b(?:the word|the phrase|you said|she said|he said|i repeat|repeat after|example of|how to use|how (?:can|do) (?:i|you) (?:use|say))\b|这个词|这个单词|你说的是|刚才你说")
CLAUSE = re.compile(r"\b(?:i|we|you|he|she|they|it|my|our|this|that|these|those|what|how|can|could|please|let's)\b")
EXERCISE = re.compile(r"\b(?:try saying|repeat after me|say it with me|practice saying)\b|跟我(?:说|读)|试着说")
WORD_LABEL = re.compile(r"(?:\b(?:the word|the phrase)|这个词|这个短语)['\"“‘ ]*$")
PRESENT_WORD = re.compile(
    r"(?:\b(?:here(?:'s| is) a (?:new |useful )?word(?: for you)?|today's (?:word|phrase)(?: is)?|"
    r"pronounce|spell|translate)|(?:今天|我们)(?:来)?学(?:一个|个)(?:新)?词)\s*[:：,，'\"“‘ ]*$"
)
LOOKUP = re.compile(r"\b(?:look(?:ed)? up|search(?:ed)? for|read about)\b|查过|查了")
GLOSS = re.compile(r"^['\"”’ ,，]*(?:means?\b|can mean\b|refers to\b|在这里(?:是|指)|的意思是|意思是|指的是)")
GLOSS_REPLY = re.compile(r"^\s*(?:(?:here[, ]+)?it (?:means|refers to)|in this context[, ]+it means|这里(?:是|指)|意思是|就是)")
ASK_PREFIX = re.compile(r"(?:\b(?:meaning of|pronounce|spell|translate|mean by)|怎么(?:读|拼)|什么叫)\s*['\"“‘]?$")
ASK_ZH = re.compile(r"^['\"”’ ]*(?:在(?:这里|这(?:一)?句话[里中])|这个词|这个短语|到底|是|\s)*(?:什么意思|啥意思|指什么|怎么读|怎么拼)")
ASK_EN = re.compile(r"^['\"”’ ]*means?\b")
QUESTION_CLAUSES = re.compile(r"[.!?。！？；;\n]+|\b(?:but|however)\b|但是|不过|但(?=我)")
REPORTED = re.compile(
    r"\b(?:asked|asks|said|says|told|wondered|wonders|looked up|wanted to know|already know|i know|"
    r"we know|they know|knows|knew|do(?: not|n't) need to know)\b"
    r"|(?:问过|问道|问了|问我|已经知道|早就知道|不用解释)"
    r"|(?:他|她|他们|她们|别人|有人|同学|老师|同桌|朋友|家人|我[哥弟姐妹爸妈])(?:也|就|曾经|刚才|刚刚)?问"
)
QUOTING = re.compile(r"\b(?:said|says)\s*[:,，]\s*|\b(?:exact words were|was quoted as saying)\b"
                     r"|原话是|原话说|当时说|对我说", re.I)
READING = re.compile(r"\b(?:message|text|email|book|example|sentence)\b[^.!?：:\n]{0,60}\b(?:reads?|says?)\s*[:：]"
                     r"|(?:例句|原句|课文|短信|消息)(?:上|里)?(?:写着|写道|是)?\s*[:：]", re.I)
OWN_VOICE = re.compile(r"(?:[.!?。！？;；]\s*)(?=(?:as for me\b|in my (?:own )?case\b|说回我自己|至于我自己))", re.I)
DELAY_GLOSS = re.compile(r"推迟|推延|延[迟期后]|拖延|暂缓|\b(?:delay|postpone)\b", re.I)
DISLIKE_GLOSS = re.compile(r"反感|厌恶|劝退|却步|倒胃口|失去兴趣|\b(?:deter|discourage|dislike)\b", re.I)
PERSON_PASSIVE = re.compile(r"\b(?:i|we|you|they|he|she)\s+(?:(?:have|has|had)\s+been|"
                            r"was|were|is|are|am|got|felt)\s+(?:(?:really|quite|rather|so|very)\s+)?$", re.I)


def contextual_hit(sentence, visible, hit, delay_only):
    before = visible[:hit.start()]
    if any(sentence[m.start():hit.start()] == before[m.start():] for m in QUOTING.finditer(before)):
        return False
    return not (delay_only and PERSON_PASSIVE.search(before) and
                re.match(r"\s+by\b", visible[hit.end():]))


def question_target(sentence, hit):
    before, after = sentence[:hit.start()], sentence[hit.end():]
    return (ASK_PREFIX.search(before) or ASK_ZH.match(after)
            or (ASK_EN.match(after) and re.search(r"\b(?:what|know|wonder)\b", before)))


def outside_quotes(text, keep_term=None):
    """Preserve offsets into the original wording for excerpts and requests."""
    parts = []
    copied = 0
    for start, stop, closed in quote_spans(text):
        parts.append(text[copied:start])
        inside = text[start + 1:stop - 1]
        if closed and keep_term and keep_term.fullmatch(inside.strip()):
            parts.append(" " + inside + " ")
        else:
            parts.append(" " * (stop - start))
        copied = stop
    if not parts:
        return text
    parts.append(text[copied:])
    return "".join(parts)


def outside_readings(text, keep_term=None):
    visible = outside_quotes(text, keep_term)
    # Unmarked read-aloud can span several sentences. Explicit closing quotes
    # already have exact boundaries, so keep the speaker's next words visible.
    for cue in reversed(list(READING.finditer(visible))):
        rest = text[cue.end():].lstrip()
        if rest.startswith(('"', "'", "“", "‘", "「", "『", "«")):
            continue
        back = OWN_VOICE.search(visible, cue.end())
        stop = back.end() if back else len(text)
        visible = visible[:cue.end()] + " " * (stop - cue.end()) + visible[stop:]
    return visible


def learner_question(text, term_match):
    # A quoted word can name the target. An entire quoted question belongs to the quoted speaker.
    unquoted = outside_readings(text, keep_term=term_match)
    for clause in QUESTION_CLAUSES.split(unquoted):
        for hit in term_match.finditer(clause):
            if question_target(clause, hit) and not REPORTED.search(clause[:hit.start()]):
                return True
    return False


def assistant_observation(sentence, visible, term_match, delay_only):
    contextual = teaching = first_contextual = False
    for index, hit in enumerate(term_match.finditer(sentence)):
        before, after = visible[:hit.start()], visible[hit.end():]
        at_head = not WORDS.findall(before) or before.strip(" ,") in {"here", "in this context"}
        label = WORD_LABEL.search(before)
        question = question_target(visible, hit)
        if question and (REPORTED.search(before) or LOOKUP.search(before)):
            continue
        if EXERCISE.search(before) or PRESENT_WORD.search(before) or question or (
                GLOSS.match(after) and (at_head or label or before.rstrip().endswith(('"', "'", "“", "‘")))):
            teaching = True
        elif not label and not GLOSS_REPLY.match(sentence) and len(WORDS.findall(sentence)) >= len(WORDS.findall(hit[0])) + 2:
            # A reporting cue covers unmarked speech. A delimited quotation
            # between "he said" and this hit has already ended.
            if term_match.match(visible, hit.start()) and contextual_hit(sentence, visible, hit, delay_only):
                contextual = True
                first_contextual |= index == 0
    return contextual, teaching, first_contextual


SENTENCES = re.compile(r"[^.!?。！？；;\r\n]+(?:[.!?。！？；;]+[”’」\"]?)?")
MAX_EXAMPLES = 8
TOPICS = (("报名", re.compile(r"报名|registration|sign(?:ing|ed)? up", re.I)),
          ("体检", re.compile(r"体检|check[- ]?up|medical exam", re.I)))


def topic_for(text):
    topics = [label for label, pattern in TOPICS if pattern.search(text)]
    return topics[0] if len(topics) == 1 else None


@dataclass(frozen=True)
class Example:
    at: datetime
    role: str
    kind: str
    sentence: str
    topic: str | None
    assistant_first: bool | None


class PracticeFlags(NamedTuple):
    assistant_mentioned: bool
    asked_meaning: bool
    repeated: bool
    used_in_sentence: bool
    assistant_contextual_use: bool
    assistant_teaching: bool


def observe(turns, term, *, complete_call=True, meaning=""):
    match = term_pattern(term)
    delay_only = term == "put off" and DELAY_GLOSS.search(meaning) and not DISLIKE_GLOSS.search(meaning)
    heard = asked = repeated = used = contextual = teaching = False
    previous_named_question = False
    last_model_sentences = set()
    preceding_cue = False
    examples = {}
    last_topic = None
    mentioned = False
    learner_times = {turn.at for turn in turns if turn.role == "user"}
    simultaneous_cues = {turn.at for turn in turns if turn.role == "assistant"
                         and turn.at in learner_times and match.search(turn.text)}
    for index, turn in enumerate(turns):
        first_hit = None if mentioned else match.search(turn.text)
        mentioned |= first_hit is not None
        text = turn.text.lower().replace("’", "'")
        spans = list(SENTENCES.finditer(turn.text))
        sentences = [s[0].strip() for s in spans]
        visible = outside_readings(turn.text)
        topic = topic_for(turn.text)
        def remember(kind, sentence, assistant_first=None):
            if len(sentence) <= 240 and kind not in examples:
                examples[kind] = Example(turn.at, turn.role, kind, sentence, topic or last_topic, assistant_first)

        if turn.role == "assistant":
            if previous_named_question and GLOSS_REPLY.match(text):
                teaching = True
            previous_named_question = False
            for span, original in zip(spans, sentences):
                sentence = span[0].lower()
                in_context, explained, first_contextual = assistant_observation(
                    sentence, visible[span.start():span.end()].lower(), match, delay_only)
                contextual |= in_context
                teaching |= explained
                if in_context:
                    first = None
                    if complete_call:
                        tied = ((index > 0 and turns[index - 1].at == turn.at)
                                or (index + 1 < len(turns) and turns[index + 1].at == turn.at))
                        if not tied:
                            first = bool(first_hit and span.start() <= first_hit.start() < span.end()
                                         and match.match(visible, first_hit.start())
                                         and first_contextual)
                    remember("assistant_use", original, first)
            last_model_sentences = {" ".join(WORDS.findall(s.lower())) for s in sentences if match.search(s)}
            for start, stop, closed in quote_spans(turn.text):
                quote = turn.text[start + 1:stop - 1].lower()
                if closed and match.search(quote):
                    last_model_sentences.add(" ".join(WORDS.findall(quote)))
            preceding_cue = bool(last_model_sentences)
            heard |= preceding_cue
            last_topic = (topic or last_topic) if preceding_cue else topic
            continue
        previous_named_question = learner_question(re.sub(r"(?<=[a-z])’(?=[a-z])", "'", turn.text.lower()), match)
        asked |= previous_named_question
        tied = turn.at in simultaneous_cues
        uncertain_order = tied or (not complete_call and not heard)
        for span, original in zip(spans, sentences):
            sentence = original.lower()
            own = visible[span.start():span.end()].lower()
            if not any(contextual_hit(span[0].lower(), own, hit, delay_only) for hit in match.finditer(own)):
                continue
            tokens = WORDS.findall(sentence)
            normalized = " ".join(tokens)
            if (any(question_target(sentence, hit) for hit in match.finditer(sentence))
                    or MEANING.search(CONVERSATIONAL_MEAN.sub(" ", sentence))):
                continue
            elif normalized in last_model_sentences or (match.fullmatch(normalized) and (last_model_sentences or tied)):
                repeated |= not uncertain_order
                remember("user_order_unknown" if uncertain_order else "user_followup", original)
            elif (not MENTION.search(sentence) and len(tokens) >= len(term.split()) + 2
                  and CLAUSE.search(sentence)):
                if uncertain_order:
                    remember("user_order_unknown", original)
                else:
                    repeated |= preceding_cue
                    used |= not preceding_cue
                    kind = "user_followup" if preceding_cue else "user_after_cue" if heard else "user_first"
                    remember(kind, original)
        preceding_cue = False
        last_model_sentences = set()
        last_topic = topic
    return PracticeFlags(heard, asked, repeated, used, contextual, teaching), list(examples.values())


def record_practice(db, session_id, turns, terms):
    ordered = sorted(turns, key=lambda turn: turn.at)
    keys = {t.strip().casefold().replace("’", "'") for t in terms}
    tracked = db.execute("""SELECT term, created_at, meaning_zh FROM vela.vocab_target
                          WHERE created_at <= %s ORDER BY term FOR KEY SHARE""", (ordered[-1].at,)).fetchall()
    if not tracked:
        return
    user_tokens = {token for turn in ordered if turn.role == "user" for token in WORDS.findall(turn.text.lower().replace("’", "'"))}
    excerpts = []
    for term, created, meaning in tracked:
        planned = term in keys
        if not planned and head_forms(term).isdisjoint(user_tokens):
            continue
        flags, examples = observe([t for t in ordered if t.at >= created], term,
                                  complete_call=ordered[0].at >= created, meaning=meaning)
        if not planned and not flags.asked_meaning and not any(e.role == "user" for e in examples):
            continue
        db.execute("""INSERT INTO vela.vocab_practice
                   (term,session_id,practiced_at,assistant_mentioned,asked_meaning,repeated,used_in_sentence,
                    assistant_contextual_use,assistant_teaching,planned)
                   VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""", (term, session_id, ordered[-1].at, *flags, planned))
        excerpts.extend((term, e) for e in examples)
    if len(excerpts) > MAX_EXAMPLES:
        candidates = {term for term, example in excerpts if example.kind == "user_first"}
        heard_before = {row[0] for row in db.execute(
            """SELECT DISTINCT term FROM vela.vocab_practice
               WHERE term=ANY(%s) AND assistant_mentioned AND practiced_at < %s""",
            (list(candidates), ordered[0].at))}

        def priority(pair):
            term, example = pair
            uses_earlier_word = example.kind == "user_first" and term in heard_before
            return (not uses_earlier_word, term not in keys, example.role != "user", example.at, term)

        excerpts.sort(key=priority)
    for term, e in excerpts[:MAX_EXAMPLES]:
        db.execute("""INSERT INTO vela.vocab_example(term,session_id,spoken_at,role,kind,sentence,topic,assistant_first)
                      VALUES (%s,%s,%s,%s,%s,%s,%s,%s)""",
                   (term, session_id, e.at, e.role, e.kind, e.sentence, e.topic, e.assistant_first))
