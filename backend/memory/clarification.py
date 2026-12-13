"""Replay a name repair from participant turns. The flow itself never writes."""
from dataclasses import dataclass, field
import re

from .corrections import distinct_names, resolve_correction, reassign_residence, ZH_NAME
from .extraction import extract_updates
from .postgres import fact_key
from .text_norm import normalize_zh


CUE = re.compile(r"(?:(?:不好意思[,， ]*)?(?:我)?(?:刚才|之前|前面)?(?:说的)?(?:那个|一个|有个)?"
                 r"(?:人名|名字)(?:我)?(?:说错|记错|写错|弄错)了|"
                 r"(?:sorry[, ]+)?I (?:got (?:one of those names|the name|one of the names) wrong|"
                 r"mixed up (?:a name|the names)))", re.I)
SELECT = re.compile(r"(?:(?i:I meant|I mean|it was)\s+|(?:我是说|我指的是|我是指)\s*)?(.+)")
PARTNER_REFERENCE = re.compile(r"my (?:current )?(?:speaking|practice|conversation) partner|"
                              r"(?:我(?:的|现在的))?(?:口语搭档|语伴|搭档)", re.I)
REPLACE = re.compile(rf"(?:(?i:(?:her|his|their) name is|the (?:right|correct) name is|it should be)\s+|"
                     rf"(?:应该叫|其实叫|正确的名字是)\s*)(?P<name>{ZH_NAME})")
BOTH = re.compile(rf"(?:(?i:not) |不是\s*)(?P<old>{ZH_NAME})[,，]\s*(?:(?i:I meant) |是\s*)(?P<new>{ZH_NAME})")
CANCEL = re.compile(r"never mind|nevermind|forget it|cancel|算了|先不改|别改了", re.I)
ORDINAL = re.compile(rf"(?:我指的是|我是说)?第(?P<number>[一二])(?:个人|位|个)"
                     rf"(?:[，,]\s*(?:她|他)(?:其实|应该)?叫\s*(?P<new>{ZH_NAME}))?"
                     r"|(?i:(?:I mean(?:t)?\s+)?(?:the\s+)?(?P<english>first|second)\s+(?:one|person|name))")
SPOKEN_PAIR = re.compile(r"(?:(?:did|do) you mean\s+(.+?)\s*,?\s+or\s+(.+?)|"
                        r"你(?:是说|说的是|指的是)\s*(.+?)\s*还是\s*(.+?))", re.I)


def clean(text):
    return normalize_zh(text).strip().rstrip("。.!！ ").strip()


def signature(text):
    return re.sub(r"[\W_]+", "", normalize_zh(text).casefold())


def spoken_pair(text, candidates):
    if len(candidates) != 2:
        return []
    match = SPOKEN_PAIR.fullmatch(normalize_zh(text).strip().rstrip("?？。.!！").strip())
    if not match:
        return []
    first, second = [s.strip().casefold() for s in match.groups() if s is not None]
    names = {n.casefold(): n for n in candidates}
    return [names[first], names[second]] if {first, second} == names.keys() else []


def asks_selected_name(text, selected):
    # Match the whole question so a quotation, second subject or unrelated
    # question about the name cannot authorize the user's next short answer.
    who = re.escape(selected)
    correct = r"(?:correct|right) name"
    return re.fullmatch(
        rf"what(?: is|['’]s) (?:{who}['’]s {correct}|the {correct} for {who})|"
        rf"(?:那\s*)?{who}\s*(?:的正确名字是什么|应该叫什么(?:名字)?)",
        normalize_zh(text).strip().rstrip("?？。.!！").strip(), re.I,
    ) is not None


def collision_message(name, chinese):
    if chinese:
        return f"{name} 已经对应另一条人物记录，现有线索无法确定是同一个人。我先保留原名。"
    return f"There is already a record for {name}. I can't tell whether it's the same person, so I'll keep the original name."


@dataclass
class Repair:
    old: str
    new: str
    city: str | None

    def updates(self, latest_city, partner_in_call):
        same_partner = partner_in_call and partner_in_call.casefold() == self.old.casefold()
        if self.city is None:
            # A name-only correction identifies this call's partner. A known
            # residence for the destination name could belong to someone else.
            if same_partner and distinct_names(self.new, self.old) and not latest_city(self.new):
                return [("user", "practice_partner", self.new)]
            return []
        changes = reassign_residence(self.new, self.old, self.city, latest_city)
        if changes and same_partner:
            changes.append(("user", "practice_partner", self.new))
        return changes


def confirmed_updates(db, repair, at, session_id):
    def city(who):
        return db.execute("SELECT fact_value FROM vela.latest_revision(%s,%s)",
                          (fact_key(who, "home_city", None), at)).fetchone()

    partner = db.execute("""SELECT fact_value FROM vela.latest_revision('user/practice_partner',%s)
                            WHERE source_session_id=%s""", (at, session_id)).fetchone()
    return repair.updates(city, partner[0] if partner else None)


@dataclass
class Review:
    message: str | None = None
    repairs: dict = field(default_factory=dict)
    chinese: bool = False
    is_question: bool = False
    needs_stored_city: bool = False


def review_with_history(db, turns):
    def known_person(name, at):
        return db.execute("""SELECT EXISTS (
            SELECT 1 FROM vela.latest_revision(%s,%s)
            UNION ALL
            SELECT 1 FROM vela.fact_event WHERE fact_key='user/practice_partner'
                AND effective_at <= %s AND lower(fact_value)=lower(%s)
        )""", (fact_key(name, "home_city", None), at, at, name)).fetchone()[0]
    def stored_city(name, at):
        return db.execute("SELECT fact_value FROM vela.latest_revision(%s,%s)",
                          (fact_key(name, "home_city", None), at)).fetchone()
    return review(turns, known_person=known_person, stored_city=stored_city)


def review(turns, *, known_person=None, stored_city=None):
    result = Review()
    if not any(t.role == "user" and CUE.fullmatch(clean(t.text)) for t in turns):
        return result
    places = {}
    mentions = {}
    partner = None
    names = []
    offered_order = []
    selected = proposed = prompt = None
    asked = False
    for i, t in sorted(enumerate(turns), key=lambda pair: pair[1].at):
        text = clean(t.text)
        result.message = None
        if t.role == "assistant":
            # Bind a short answer to a question that actually appeared in the conversation.
            if prompt:
                asked = signature(t.text) == signature(prompt)
                if not selected:
                    offered_order = names if asked else spoken_pair(t.text, names)
                    asked = bool(offered_order) or asked
                elif not asked and proposed is None:
                    asked = asks_selected_name(t.text, selected)
                if not asked:
                    selected = proposed = prompt = None
            continue
        if CUE.fullmatch(text):
            result.chinese = bool(re.search(r"[\u3400-\u9fff]", text))
            names = list(places)
            if partner and all(n.casefold() != partner.casefold() for n in names):
                names.append(partner)
            choices = "、".join(names) if result.chinese else " or ".join(names)
            if not names or len(names) > 5:
                choices = ""
            prompt = (f"你指的是哪位{('，' + choices) if choices else ''}？" if result.chinese else
                      f"Which person did you mean{(', ' + choices) if choices else ''}?")
            selected, proposed, asked, result.message = None, None, False, prompt
            continue
        if prompt and asked and not CANCEL.fullmatch(text):
            both = BOTH.fullmatch(text)
            ordinal = ORDINAL.fullmatch(text) if not selected and 1 < len(offered_order) <= 5 else None
            selection = SELECT.fullmatch(text)
            old = both["old"] if both else (selection[1] if selection else "")
            if not selected and not both and partner and PARTNER_REFERENCE.fullmatch(old):
                old = partner
            if ordinal:
                first = ordinal["number"] == "一" or (ordinal["english"] or "").casefold() == "first"
                old = offered_order[0 if first else 1]
            name = next((n for n in names if n.casefold() == old.casefold()), None)
            if not selected and name and not both and not (ordinal and ordinal["new"]):
                selected, asked = name, False
                if name in places:
                    prompt = (f"你提到 {name} 住在 {places[name]}，正确的名字是什么？" if result.chinese else
                              f"You mentioned {name} lives in {places[name]}. What is the correct name?")
                else:
                    prompt = (f"你提到 {name} 是你的口语搭档，正确的名字是什么？" if result.chinese else
                              f"You mentioned {name} is your speaking partner. What is the correct name?")
                result.message = prompt
                continue
            replacement = REPLACE.fullmatch(text)
            new = both["new"] if both and name else replacement["name"] if replacement and selected else None
            who = name if both else selected
            if ordinal and name and ordinal["new"]:
                who, new = name, ordinal["new"]
            if selected and proposed and re.fullmatch(r"yes|that's right|correct|对|对的|是的|确认",text,re.I):
                new = proposed
            elif selected and not proposed and not new and re.fullmatch(ZH_NAME,text) and not re.fullmatch(
                    r"yes|no|maybe|tomorrow|later|okay|不知道|不确定|等等|明天|再说",text,re.I):
                proposed, asked = text, False
                city = places.get(selected)
                if city:
                    prompt = (f"确认一下，住在 {city} 的是 {proposed}，之前说的 {selected} 是误写，对吗？" if result.chinese else
                              f"Just to confirm, {proposed} lives in {city}, and {selected} was the wrong name. Is that right?")
                else:
                    prompt = (f"确认一下，你的口语搭档叫 {proposed}，之前说的 {selected} 是误写，对吗？" if result.chinese else
                              f"Just to confirm, your speaking partner is {proposed}, and {selected} was the wrong name. Is that right?")
                result.message = prompt
                continue
            if who and new and distinct_names(new, who) and (
                    any(n.casefold() == new.casefold() for n in names)
                    or (known_person and known_person(new, t.at))):
                result.message = collision_message(new, result.chinese)
            elif who and new:
                city = places.get(who)
                repair = Repair(who, new, city)
                if repair.updates(lambda n: next(((v,) for k,v in places.items() if k.casefold()==n.casefold()),None),
                                  partner):
                    result.repairs[i] = repair
                    if partner and who.casefold() == partner.casefold():
                        partner = new
                    if city:
                        result.message = (f"明白了，你指的是住在 {city} 的 {new}。" if result.chinese else
                                          f"Got it, you meant {new} in {city}.")
                        places.pop(who)
                        places[new] = city
                    else:
                        result.message = (f"明白了，你说的搭档是 {new}。" if result.chinese else
                                          f"Understood, you meant {new} as your speaking partner.")
        selected = proposed = prompt = None
        asked = False
        # Candidates need an affirmed fact in this conversation.
        def current_city(name):
            return next(((v,) for k, v in places.items() if k.casefold() == name.casefold()), None)

        def inline_city(name):
            local = current_city(name)
            if local or stored_city:
                return local or stored_city(name, t.at)
            result.needs_stored_city = True
            return None

        normalized_text = normalize_zh(t.text)
        updates = resolve_correction(normalized_text, current_city, lambda c: mentions.get(c.casefold(), set()),
                                     inline_latest=inline_city)
        if updates is None:
            updates = extract_updates([{"role":"user","text":normalized_text}], t.at.date().isoformat(),
                                      lambda *_: {"events":[]})
        for who, field_name, value in updates:
            if field_name == "practice_partner" and who == "user":
                partner = value
            if field_name == "home_city" and who != "user":
                existing = next((n for n in places if n.casefold()==who.casefold()),who)
                if value:
                    places[existing] = value
                    mentions.setdefault(value.casefold(),set()).add(existing)
                else:
                    places.pop(existing,None)
    result.is_question = prompt is not None and result.message == prompt
    return result
