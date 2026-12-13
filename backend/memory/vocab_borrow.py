"""Answer explicit word searches and collect only expressions actually offered in conversation."""
import re

from .inference import complete_text
from .limits import IncompleteModelOutput
from .vocab_practice import outside_quotes, REPORTED
from .vocab_matching import offered_term
from .text_norm import normalize_zh

REQUEST = re.compile(
    r"借(?:我)?半句|(?:用)?(?:英语|英文)(?:里|中)?(?:怎么说|怎么接)|怎么(?:用英语说|用英文说)"
    r"|[，,、…]\s*怎么(?:说|接)(?=[呢啊呀？?！!。\s]*$)"
    r"|(?P<bare>(?<=[\u3400-\u9fff])\s*怎么(?:说|接)(?=[呢啊呀\s]*$))"
    r"|\b(?:how (?:do|can|would) (?:i|you) say|what(?:'s| is) (?:the |an? )?english for"
    r"|(?:give|lend) me (?:the missing (?:word|bit)|a phrase))\b", re.I)
DENIED = re.compile(r"不用|不必|别教|不需要|\b(?:no need|don't tell me|do not tell me)\b", re.I)
RELAY = re.compile(r"(?:他说|她说|问的是|他问|她问)|\b(?:was asking|was wondering how (?:she|he))\b", re.I)
FRAGMENT = re.compile(r"[a-z]+(?:['’-][a-z]+)*(?: [a-z]+(?:['’-][a-z]+)*){0,5}", re.I | re.ASCII)
UNSUITABLE = re.compile(r"^(?:how|what|why|when|where|who|could you|did you|do you|can you|"
                        r"it means|you can say|thanks?|tell me more|sure|okay|of course)\b", re.I)


CLAUSE_BREAK = re.compile(r"[。.!?！？;\n；]|\bbut\b|不过|但是", re.I)
WITHDRAWAL = re.compile(
    r"(?:^|[，,。.!?！？;；—–\n])\s*(?:(?:哦|啊|actually|oh|wait)[，, ]+)?"
    r"(?:算了|不用了|我想起来了|我知道怎么说了|never\s?mind|forget it|i remember the word now)"
    r"(?=\s*(?:$|[，,。.!?！？;；—–]))(?!\s*[,，]?\s*(?:(?:用)?(?:英语|英文))?怎么(?:说|接))", re.I)
REPORT_END = re.compile(r"(?:\b(?:said|says|wrote|replied|texted)|[他她]说|写道|原话是)\s*$", re.I)


def direct_request(text):
    text = normalize_zh(text).replace("...", "…")
    visible = outside_quotes(text).replace("’", "'")
    # A quoted or reported cancellation belongs to the other speaker.
    cut = 0
    for change in WITHDRAWAL.finditer(visible):
        if not REPORT_END.search(visible[:change.start()]):
            cut = change.end()
    text, visible = text[cut:], visible[cut:]
    active = None
    background_start = 0
    start = 0
    for boundary in [*CLAUSE_BREAK.finditer(visible), None]:
        end = boundary.start() if boundary else len(text)
        clause = visible[start:end]
        for cue in REQUEST.finditer(clause):
            before, after = clause[:cue.start()], clause[cue.end():]
            mixed = not cue["bare"] or re.search(r"[a-z]", before, re.I)
            reported = REPORTED.search(before.lower()) or RELAY.search(clause) or re.search(r"是.{1,6}问的", after)
            if mixed and not reported and not DENIED.search(clause):
                active = text[start:start + cue.start()], text[start + cue.end():end], text[background_start:start]
                background_start = end
        start = boundary.end() if boundary else end
    return active


def requests_wording(text):
    return direct_request(text) is not None


def offered_fragment(text):
    # The candidate is the supplied expression. Avoid storing a longer reply or the request.
    text = text.strip()
    wrapped = re.fullmatch(r"""(?:you (?:can|could) say|try saying|可以说)\s*[:,：]?\s*["'“‘](.+?)["'”’][.!?。！？]?""",
                           text, re.I)
    fragment = (wrapped[1] if wrapped else text).strip(" '\"‘’“”.?!。！？")
    if len(fragment) <= 100 and FRAGMENT.fullmatch(fragment) and not UNSUITABLE.search(fragment):
        return fragment
    return None


def wording_hint(utterance, *, context=""):
    request = direct_request(utterance)
    if request is None:
        return {"status": "no_request"}
    before, after, lead_in = request
    # Chinese markers usually follow the idea. "What's the English for …" precedes it.
    suffix = re.search(r"[\u3400-\u9fff]+", after)
    prefix = re.search(r"([\u3400-\u9fff]+)[，,、\s'\"”’」]*$", before)
    if suffix:
        chinese, stem = suffix[0], before
    elif prefix:
        chinese, stem = prefix[1], before[:prefix.start()]
    else:
        return {"status": "unavailable"}
    if chinese in {"这个", "那个", "这句", "那句", "这句话", "那句话"}:
        return {"status": "unavailable"}
    stem = stem.rstrip(" …,'“‘\"「")
    stem = re.split(r"[,;.!?]|[\u3400-\u9fff]", stem)[-1].strip()[-120:]
    # A completed remark in this utterance can introduce a new topic. A
    # leading conjunction such as "I knew I should go, but" adds no such boundary.
    completed = re.match(r"^(.+[。.!?！？])", lead_in, re.S)
    context = (completed[1] if completed else context).strip()[-240:]
    cache_prompt = True
    if context and stem:
        messages = [
            {"role": "system", "content": "Rewrite the last sentence in natural English, keeping the given beginning "
             "exactly and replacing the blank with the meaning in parentheses. Use the previous remark for the "
             "sense of the Chinese expression. Return only the completed sentence."},
            {"role": "user", "content": "Previous remark: I had a fever and needed medicine.\nI went to ___ (看)"},
            {"role": "assistant", "content": "I went to see a doctor."},
            {"role": "user", "content": "Previous remark: My favorite band was playing live that night.\nI went to ___ (看)"},
            {"role": "assistant", "content": "I went to see the show."},
            {"role": "user", "content": "Previous remark: My keys were missing again.\nI kept ___ (找)"},
            {"role": "assistant", "content": "I kept looking for them."},
            {"role": "user", "content": f"Previous remark: {context}\n{stem} ___ ({chinese})"},
        ]
    elif stem:
        cache_prompt = False
        messages = [
            {"role": "system", "content": "把中英混合口语补成一句意思准确、地道的英语。保留英文句首。"
             "根据语境理解中文，避免逐字直译。只输出完整英文句子。"},
            {"role": "user", "content": f"{stem} {chinese}"},
        ]
    elif context:
        cache_prompt = False
        messages = [
            {"role": "system", "content": "Translate the Chinese term into idiomatic spoken English for this "
             "particular situation. Name the appropriate object when the English verb needs one. Use a base-form "
             "verb phrase, noun or adjective as appropriate. Output the English expression only."},
            {"role": "user", "content": "Context: The band was in town and I had tickets.\nExpression: 看"},
            {"role": "assistant", "content": "see the show"},
            {"role": "user", "content": "Context: I was ill and needed medical advice.\nExpression: 看"},
            {"role": "assistant", "content": "see a doctor"},
            {"role": "user", "content": "Context: My neighbor left her dog with me; his bowl was empty.\nExpression: 喂"},
            {"role": "assistant", "content": "feed him"},
            {"role": "user", "content": f"Context: {context}\nExpression: {chinese}"},
        ]
    else:
        messages = [
            {"role": "system", "content": "Fill in each blank with a short English expression that conveys the "
             "Chinese meaning. Return ONLY the English words which replace the blank."},
            {"role": "user", "content": "I tried to ___ (开灯)"},
            {"role": "assistant", "content": "turn on the light"},
            {"role": "user", "content": "She kept ___ (找钥匙)"},
            {"role": "assistant", "content": "looking for her keys"},
            {"role": "user", "content": f"{stem} ___ ({chinese})"},
        ]
    try:
        value = complete_text(messages, timeout=3, max_tokens=32, cache_prompt=cache_prompt).strip()
    except IncompleteModelOutput:
        return {"status": "unavailable"}
    if stem:
        # A comma after an introductory phrase leaves the learner's words intact.
        prefix = r",?\s+".join(re.escape(word) for word in stem.split())
        kept = re.match(prefix + r"\s+", value, re.I)
        if not kept:
            return {"status": "unavailable"}
        value = value[kept.end():]
    fragment = offered_fragment(value)
    return {"status": "fragment", "fragment": fragment} if fragment else {"status": "unavailable"}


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
                key = offered_term(fragment)
                offers.setdefault(key, (turn.at, fragment))
            if len(offers) == 3:
                break
    for key, (at, fragment) in offers.items():
        db.execute("""INSERT INTO vela.vocab_borrow(session_id,offered_at,fragment,term)
                      VALUES (%s,%s,%s,%s)""", (session_id, at, fragment, key))
