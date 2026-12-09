"""Observe selected words in speaker-attributed turns without retaining any turn text."""
import re
from .lexicon import exam_words

WORDS = re.compile(r"[a-z]+(?:['-][a-z]+)*")
MEANING = re.compile(r"\b(?:mean(?:ing)?|pronounce|pronunciation|spell(?:ing)?|translate|definition)\b|什么意思|怎么(?:读|念|拼|说)|是啥意思|是什么意思")
MENTION = re.compile(r"\b(?:the word|the phrase|you said|she said|he said|i repeat|repeat after|example of|how to use|how (?:can|do) (?:i|you) (?:use|say))\b|这个词|这个单词|你说的是|刚才你说")
QUOTED = re.compile(r'''["“‘「][^"”’」]*["”’」]|(?<![a-z])'[^'\n]+'(?![a-z])''')
CLAUSE = re.compile(r"\b(?:i|we|you|he|she|they|it|my|our|this|that|these|those|what|how|can|could|please|let's)\b")


def observe(turns, term):
    forms = exam_words().get(term, {}).get("forms", "").split("|")
    choices = [re.escape(f) for f in (term, *forms) if f]
    match = re.compile(r"(?<![a-z'-])(?:" + "|".join(choices) + r")(?![a-z'-])")
    heard = asked = repeated = used = False
    last_model_sentences = set()
    for turn in turns:
        sentences = re.split(r"[.!?。！？；;\n]+", turn.text.lower().replace("’", "'"))
        if turn.role == "assistant":
            last_model_sentences = {" ".join(WORDS.findall(s)) for s in sentences if match.search(s)}
            for quote in QUOTED.findall(turn.text.lower()):
                if match.search(quote):
                    last_model_sentences.add(" ".join(WORDS.findall(quote.strip("'"))))
            heard |= bool(last_model_sentences)
            continue
        for sentence in sentences:
            if not match.search(sentence):
                continue
            tokens = WORDS.findall(sentence)
            normalized = " ".join(tokens)
            if MEANING.search(sentence):
                asked = True
            elif normalized in last_model_sentences or (match.fullmatch(normalized) and last_model_sentences):
                repeated = True
            elif (match.search(QUOTED.sub("", sentence)) and not MENTION.search(sentence)
                  and len(tokens) >= len(term.split()) + 2 and CLAUSE.search(sentence)):
                used = True
    return heard, asked, repeated, used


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
                   (term,session_id,practiced_at,assistant_mentioned,asked_meaning,repeated,used_in_sentence)
                   VALUES (%s,%s,%s,%s,%s,%s,%s)""", (term, session_id, ordered[-1].at, *flags))
