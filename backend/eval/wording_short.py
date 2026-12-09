"""Ask for a Chinese expression in English without supplying an English sentence stem."""
import argparse
import json
import os
from pathlib import Path
import re
from secrets import token_urlsafe
from time import perf_counter
from unittest.mock import patch

from fastapi.testclient import TestClient

from hybrid import run
from memory.api import app
from wording_context import CASES_BY_SENSE


# Reuse the previous speaker contexts. A standalone phrase need not take the
# gerund or pronoun that an explicit "I kept ..." would require.
VERBS = {
    "checkup": ("往后拖", r"put(?:ting)? (?:it|the (?:checkup|appointment)) off|put off(?: (?:the|my) (?:checkup|appointment))?|(?:delay|postpone)(?: it| the (?:checkup|appointment))?|procrastinat(?:e|ing)"),
    "chair": ("往后拖", r"(?:drag|pull|move|slide)(?: (?:it|the chair|my chair))? (?:back|backwards?|farther back|further back)"),
    "car": ("开", r"drive(?: (?:it|the car|my car|to the airport))?"),
    "jar": ("开", r"open(?: (?:it|the jar|the lid))?|(?:unscrew|twist off|remove) the lid"),
    "phone": ("接", r"(?:answer|take|pick up)(?: (?:it|the phone|the call))?|pick it up"),
    "child": ("接", r"(?:go (?:and )?)?(?:pick (?:her up|up my daughter)|collect (?:her|my daughter))(?: (?:from|at) school)?"),
    "battery": ("充", r"(?:re)?charge(?: (?:it|the phone|my phone|the battery))?|plug (?:it|my phone) in"),
    "transit card": ("充", r"top (?:up(?: (?:my|the) (?:transit |metro |subway )?card)?|it up)|(?:reload|refill|recharge) (?:it|my (?:transit |metro |subway )?card)|add (?:money|funds|credit) to (?:it|my card)"),
}
HOLDOUT = [
    ("ticket", "票", "I was at the train station booking a seat to York.", r"(?:a |the )?(?:train )?ticket"),
    ("vote", "票", "At the election every citizen could cast just one ballot.", r"(?:a |the )?(?:vote|ballot)"),
    ("uncooked", "生", "The chicken was still pink in the middle when I cut into it.", r"raw|uncooked|undercooked"),
    ("unfamiliar", "生", "I just moved here and I don't know my way around the neighborhood.", r"unfamiliar(?: (?:with|to) (?:me|the area|the neighborhood))?|new to (?:me|the area|the neighborhood)"),
]

# Unseen sense pairs for checking a change selected on the original twelve.
TRANSFER = [
    ("wrist", "表", "爷爷每天出门前把它戴在手腕上，有两根指针。", r"(?:a |the )?(?:wrist)?watch"),
    ("application", "表", "报名窗口给了我一张空白纸，要在每个格子里填个人信息。", r"(?:an? |the )?(?:application |registration )?form"),
    ("lemon", "酸", "I bit into a slice of lemon and my mouth puckered.", r"(?:very |really )?(?:sour|tart)"),
    ("calves", "酸", "跑完半马第二天，两条小腿又沉又疼，走楼梯都难受。", r"(?:very |really )?(?:sore|achy|aching)"),
    ("soup", "淡", "我喝了一勺汤，厨师忘记放盐了。", r"(?:too |a (?:bit|little) )?(?:bland|underseasoned|undersalted|tasteless)"),
    ("fabric", "淡", "I wanted the palest shade of blue for the shirt, almost white.", r"(?:very )?(?:pale|light|faint)(?: blue| in colo[u]?r)?"),
]


def exercise(db, output, observe):
    os.environ["VELA_MEMORY_TOKEN"] = token_urlsafe()
    contexts = {name: context for name, _, context, _ in CASES_BY_SENSE}
    cases = [(name, word, contexts[name], pattern) for name, (word, pattern) in VERBS.items()]
    rows = []
    with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        for name, word, context, pattern in cases + HOLDOUT + TRANSFER:
            utterance = word + "，用英语怎么说？"
            start = perf_counter()
            reply = client.post("/v1/vocab/wording", json={"utterance": utterance, "context": context})
            elapsed_ms = round((perf_counter() - start) * 1000)
            reply.raise_for_status()
            fragment = reply.json().get("fragment", "")
            passed = bool(re.fullmatch(pattern, fragment, re.I))
            rows.append(dict(case=name, utterance=utterance, context=context, fragment=fragment,
                             passed=passed, elapsed_ms=elapsed_ms))
            print(name, ascii(fragment), passed)
        # The speaker can introduce a new topic before asking in this same turn.
        if not observe:
            for current, stale in ((cases[0], cases[1]), (cases[1], cases[0])):
                _, word, context, pattern = current
                reply = client.post("/v1/vocab/wording", json={
                    "utterance": context + " " + word + "，用英语怎么说？", "context": stale[2]})
                reply.raise_for_status()
                assert re.fullmatch(pattern, reply.json().get("fragment", ""), re.I), reply.json()
        with patch("memory.vocab_borrow.complete_text", side_effect=AssertionError("Unexpected inference")):
            for text in ("我又把体检往后拖了。", "往后拖，用英语怎么说？算了，我想起来了。",
                         "我妹妹问我往后拖用英语怎么说。", "你刚才说的 put off 是什么意思？"):
                reply = client.post("/v1/vocab/wording", json={"utterance": text, "context": cases[0][2]})
                assert reply.json() == {"status": "no_request"}
    assert db.execute("SELECT count(*) FROM vela.vocab_borrow").fetchone() == (0,)
    assert db.execute("SELECT count(*) FROM vela.session_receipt").fetchone() == (0,)
    old_end = len(cases) + len(HOLDOUT)
    print("paired", sum(r["passed"] for r in rows[:len(cases)]), "/", len(cases),
          "holdout", sum(r["passed"] for r in rows[len(cases):old_end]), "/", len(HOLDOUT))
    print("transfer", sum(r["passed"] for r in rows[old_end:]), "/", len(TRANSFER))
    if output:
        output.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf8", newline="\n")
    if not observe:
        assert all(r["passed"] for r in rows[:2]), "The same request must distinguish checkup and chair"
        assert sum(r["passed"] for r in rows[:len(cases)]) >= 7
        assert sum(r["passed"] for r in rows[len(cases):old_end]) >= 1
        assert all(r["passed"] for r in rows if r["case"] in {"wrist", "soup"})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--observe", action="store_true")
    args = parser.parse_args()
    run(lambda db: exercise(db, args.output, args.observe))
