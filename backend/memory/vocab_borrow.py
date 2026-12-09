"""Collect a short offered expression only after the learner asks for wording."""
import re

from .vocab_practice import QUOTED, REPORTED, term_pattern

REQUEST = re.compile(
    r"借(?:我)?半句|(?:英语|英文)(?:里|中)?(?:怎么说|怎么接)|怎么(?:用英语说|用英文说)"
    r"|[，,、…]\s*怎么说(?=[呢啊呀？?！!。\s]*$)"
    r"|\b(?:how (?:do|can|would) (?:i|you) say|what(?:'s| is) (?:the |an? )?english for"
    r"|(?:give|lend) me (?:the missing (?:word|bit)|a phrase))\b", re.I)
DENIED = re.compile(r"不用|不必|别教|不需要|\b(?:no need|don't tell me|do not tell me)\b", re.I)
RELAY = re.compile(r"(?:他说|她说|问的是|他问|她问)|\b(?:was asking|was wondering how (?:she|he))\b", re.I)
FRAGMENT = re.compile(r"[a-z]+(?:['’-][a-z]+)*(?: [a-z]+(?:['’-][a-z]+)*){0,5}", re.I | re.ASCII)
UNSUITABLE = re.compile(r"^(?:how|what|why|when|where|who|could you|did you|do you|can you|"
                        r"it means|you can say|thanks?|tell me more|sure|okay|of course)\b", re.I)


def requests_wording(text):
    text = QUOTED.sub(" ", text.lower().replace("’", "'"))
    for clause in re.split(r"[。.!?！？;\n；]|\bbut\b|不过|但是", text):
        cue = REQUEST.search(clause)
        if cue and not (DENIED.search(clause) or REPORTED.search(clause[:cue.start()]) or RELAY.search(clause[:cue.start()])):
            return True
    return False


def offered_fragment(text):
    # The candidate is the supplied expression. Avoid storing a longer reply or the request.
    text = text.strip()
    wrapped = re.fullmatch(r"""(?:you (?:can|could) say|try saying|可以说)\s*[:,：]?\s*["'“‘](.+?)["'”’][.!?。！？]?""",
                           text, re.I)
    fragment = (wrapped[1] if wrapped else text).strip(" '\"‘’“”.?!。！？")
    if len(fragment) <= 100 and FRAGMENT.fullmatch(fragment) and not UNSUITABLE.search(fragment):
        return fragment
    return None


def record_borrowed(db, session_id, turns):
    pending = False
    offers = {}
    for turn in sorted(turns, key=lambda t: t.at):
        if turn.role == "user":
            pending = requests_wording(turn.text)
        elif pending:
            pending = False
            fragment = offered_fragment(turn.text)
            if fragment:
                key = fragment.lower().replace("’", "'")
                if term_pattern("put off").fullmatch(key):
                    key = "put off"
                offers.setdefault(key, (turn.at, fragment))
            if len(offers) == 3:
                break
    for key, (at, fragment) in offers.items():
        db.execute("""INSERT INTO vela.vocab_borrow(session_id,offered_at,fragment,term)
                      VALUES (%s,%s,%s,%s)""", (session_id, at, fragment, key))
