"""Observe selected words in speaker-attributed turns without retaining any turn text."""
import re
from .lexicon import exam_words

WORDS = re.compile(r"[a-z]+(?:['-][a-z]+)*")
MEANING = re.compile(r"\b(?:mean(?:ing)?|pronounce|pronunciation|spell(?:ing)?|translate|definition)\b|什么意思|怎么(?:读|念|拼|说)|是啥意思|是什么意思")
MENTION = re.compile(r"\b(?:the word|the phrase|you said|she said|he said|i repeat|repeat after|example of|how to use|how (?:can|do) (?:i|you) (?:use|say))\b|这个词|这个单词|你说的是|刚才你说")
QUOTED = re.compile(r'''["“‘「][^"”’」]*["”’」]|(?<![a-z])'[^'\n]+'(?![a-z])''')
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
    r"\b(?:asked|asks|said|says|told|wondered|wonders|wanted to know|already know|i know|"
    r"we know|they know|knows|knew|do(?: not|n't) need to know)\b"
    r"|(?:问过|问道|问了|问我|已经知道|早就知道|不用解释)"
    r"|(?:他|她|他们|她们|别人|有人|同学|老师|同桌|朋友|家人|我[哥弟姐妹爸妈])(?:也|就|曾经|刚才|刚刚)?问"
)


def question_target(sentence, hit):
    before, after = sentence[:hit.start()], sentence[hit.end():]
    return (ASK_PREFIX.search(before) or ASK_ZH.match(after)
            or (ASK_EN.match(after) and re.search(r"\b(?:what|know|wonder)\b", before)))


def learner_question(text, term_match):
    # Preserve quotation marks around a word being asked about. A quoted
    # utterance as a whole is not evidence of a question addressed to Vela.
    unquoted = QUOTED.sub(lambda q: q[0] if term_match.fullmatch(q[0][1:-1].strip()) else " ", text)
    for clause in QUESTION_CLAUSES.split(unquoted):
        for hit in term_match.finditer(clause):
            if question_target(clause, hit) and not REPORTED.search(clause[:hit.start()]):
                return True
    return False


def assistant_observation(sentence, term_match):
    contextual = teaching = False
    for hit in term_match.finditer(sentence):
        before, after = sentence[:hit.start()], sentence[hit.end():]
        at_head = not WORDS.findall(before) or before.strip(" ,") in {"here", "in this context"}
        label = WORD_LABEL.search(before)
        question = question_target(sentence, hit)
        if question and (REPORTED.search(before) or LOOKUP.search(before)):
            continue
        if EXERCISE.search(before) or PRESENT_WORD.search(before) or question or (
                GLOSS.match(after) and (at_head or label or before.rstrip().endswith(('"', "'", "“", "‘")))):
            teaching = True
        elif not label and not GLOSS_REPLY.match(sentence) and len(WORDS.findall(sentence)) >= len(WORDS.findall(hit[0])) + 2:
            if not any(q.start() <= hit.start() < q.end() for q in QUOTED.finditer(sentence)):
                contextual = True
    return contextual, teaching


def observe(turns, term):
    forms = exam_words().get(term, {}).get("forms", "").split("|")
    choices = [re.escape(f) for f in (term, *forms) if f]
    match = re.compile(r"(?<![a-z-])(?<![a-z]')(?:" + "|".join(choices) + r")(?![a-z-]|'[a-z])")
    heard = asked = repeated = used = contextual = teaching = False
    previous_named_question = False
    last_model_sentences = set()
    for turn in turns:
        text = turn.text.lower().replace("’", "'")
        sentences = re.split(r"[.!?。！？；;\n]+", text)
        if turn.role == "assistant":
            if previous_named_question and GLOSS_REPLY.match(turn.text.lower()):
                teaching = True
            previous_named_question = False
            for sentence in sentences:
                in_context, explained = assistant_observation(sentence, match)
                contextual |= in_context
                teaching |= explained
            last_model_sentences = {" ".join(WORDS.findall(s)) for s in sentences if match.search(s)}
            for quote in QUOTED.findall(turn.text.lower()):
                if match.search(quote):
                    last_model_sentences.add(" ".join(WORDS.findall(quote.strip("'"))))
            heard |= bool(last_model_sentences)
            continue
        previous_named_question = learner_question(re.sub(r"(?<=[a-z])’(?=[a-z])", "'", turn.text.lower()), match)
        asked |= previous_named_question
        for sentence in sentences:
            if not match.search(sentence):
                continue
            tokens = WORDS.findall(sentence)
            normalized = " ".join(tokens)
            if any(question_target(sentence, hit) for hit in match.finditer(sentence)) or MEANING.search(sentence):
                continue
            elif normalized in last_model_sentences or (match.fullmatch(normalized) and last_model_sentences):
                repeated = True
            elif (match.search(QUOTED.sub("", sentence)) and not MENTION.search(sentence)
                  and len(tokens) >= len(term.split()) + 2 and CLAUSE.search(sentence)):
                used = True
    return heard, asked, repeated, used, contextual, teaching


def record_practice(db, session_id, turns, terms):
    if not terms:
        return
    ordered = sorted(turns, key=lambda turn: turn.at)
    keys = {t.strip().casefold().replace("’", "'") for t in terms}
    # Lock registered targets so removal cannot interleave with attaching evidence.
    tracked = db.execute("""SELECT term FROM vela.vocab_target WHERE term = ANY(%s)
                          AND created_at <= %s ORDER BY term FOR KEY SHARE""", (list(keys), ordered[-1].at)).fetchall()
    for (term,) in tracked:
        flags = observe(ordered, term)
        db.execute("""INSERT INTO vela.vocab_practice
                   (term,session_id,practiced_at,assistant_mentioned,asked_meaning,repeated,used_in_sentence,
                    assistant_contextual_use,assistant_teaching)
                   VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s)""", (term, session_id, ordered[-1].at, *flags))
