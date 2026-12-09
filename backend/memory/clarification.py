"""Replay a name repair from participant turns. The flow itself never writes."""
from dataclasses import dataclass, field
import re

from .corrections import resolve_correction, reassign_residence, ZH_NAME
from .extraction import extract_updates
from .postgres import fact_key


CUE = re.compile(r"(?:(?:不好意思[,， ]*)?(?:我)?(?:刚才|之前|前面)?(?:说的)?(?:那个|一个|有个)?"
                 r"(?:人名|名字)(?:我)?(?:说错|记错|写错|弄错)了|"
                 r"(?:sorry[, ]+)?I (?:got (?:one of those names|the name|one of the names) wrong|"
                 r"mixed up (?:a name|the names)))", re.I)
SELECT = re.compile(r"(?:(?i:I meant|I mean|it was)\s+|我是说\s*|我指的是\s*)?(.+)")
REPLACE = re.compile(rf"(?:(?i:(?:her|his|their) name is|the (?:right|correct) name is|it should be)\s+|"
                     rf"(?:应该叫|其实叫|正确的名字是)\s*)(?P<name>{ZH_NAME})")
BOTH = re.compile(rf"(?:(?i:not) |不是\s*)(?P<old>{ZH_NAME})[,，]\s*(?:(?i:I meant) |是\s*)(?P<new>{ZH_NAME})")
CANCEL = re.compile(r"never mind|nevermind|forget it|cancel|算了|先不改|别改了", re.I)
ORDINAL = re.compile(rf"(?:我指的是|我是说)?第(?P<number>[一二])(?:个人|位|个)"
                     rf"(?:[，,]\s*(?:她|他)(?:其实|应该)?叫\s*(?P<new>{ZH_NAME}))?")


def clean(text):
    return text.strip().rstrip("。.!！ ").strip()


def signature(text):
    return re.sub(r"[\W_]+", "", text.casefold())


@dataclass
class Repair:
    old: str
    new: str
    city: str

    def updates(self, latest_city, partner_in_call):
        changes = reassign_residence(self.new, self.old, self.city, latest_city)
        if changes and partner_in_call and partner_in_call.casefold() == self.old.casefold():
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


def review(turns):
    result = Review()
    if not any(t.role == "user" and CUE.fullmatch(clean(t.text)) for t in turns):
        return result
    places = {}
    mentions = {}
    selected = proposed = prompt = None
    asked = False
    chinese = False
    for i, t in sorted(enumerate(turns), key=lambda pair: pair[1].at):
        text = clean(t.text)
        result.message = None
        if t.role == "assistant":
            # Bind a short answer to a question that actually appeared in the conversation.
            if prompt:
                asked = signature(t.text) == signature(prompt)
                if not asked:
                    selected = proposed = prompt = None
            continue
        if CUE.fullmatch(text):
            chinese = bool(re.search(r"[\u3400-\u9fff]", text))
            names = list(places)
            choices = "、".join(names) if chinese else " or ".join(names)
            if not names or len(names) > 5:
                choices = ""
            prompt = (f"你指的是哪位{('，' + choices) if choices else ''}？" if chinese else
                      f"Which person did you mean{(', ' + choices) if choices else ''}?")
            selected, proposed, asked, result.message = None, None, False, prompt
            continue
        if prompt and asked and not CANCEL.fullmatch(text):
            both = BOTH.fullmatch(text)
            ordinal = ORDINAL.fullmatch(text) if not selected and 1 < len(places) <= 5 else None
            old = (both["old"] if both else SELECT.fullmatch(text)[1]) if text else ""
            if ordinal:
                old = list(places)[0 if ordinal["number"] == "一" else 1]
            name = next((n for n in places if n.casefold() == old.casefold()), None)
            if not selected and name and not both and not (ordinal and ordinal["new"]):
                selected, asked = name, False
                prompt = (f"你提到 {name} 住在 {places[name]}，正确的名字是什么？" if chinese else
                          f"You mentioned {name} lives in {places[name]}. What is the correct name?")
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
                city = places[selected]
                prompt = (f"确认一下，住在 {city} 的是 {proposed}，之前说的 {selected} 是误写，对吗？" if chinese else
                          f"Just to confirm, {proposed} lives in {city}, and {selected} was the wrong name. Is that right?")
                result.message = prompt
                continue
            if who and new and all(n.casefold() != new.casefold() for n in places):
                city = places[who]
                if reassign_residence(new, who, city, lambda n: next(((v,) for k,v in places.items()
                                      if k.casefold()==n.casefold()),None)):
                    result.repairs[i] = Repair(who,new,city)
                    result.message = (f"明白了，你指的是住在 {city} 的 {new}。" if chinese else
                                      f"Got it, you meant {new} in {city}.")
                    places.pop(who)
                    places[new] = city
        selected = proposed = prompt = None
        asked = False
        # Only affirmed residence evidence supplies a candidate person.
        updates = resolve_correction(t.text, lambda n: next(((v,) for k,v in places.items()
                                     if k.casefold()==n.casefold()),None), lambda c: mentions.get(c.casefold(),set()))
        if updates is None:
            updates = extract_updates([{"role":"user","text":t.text}], t.at.date().isoformat(),
                                      lambda *_: {"events":[]})
        for who, field_name, value in updates:
            if field_name == "home_city" and who != "user":
                existing = next((n for n in places if n.casefold()==who.casefold()),who)
                if value:
                    places[existing] = value
                    mentions.setdefault(value.casefold(),set()).add(existing)
                else:
                    places.pop(existing,None)
    return result
