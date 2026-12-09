"""Ask for a Chinese expression in English without supplying an English sentence stem."""
import argparse
import json
import os
from pathlib import Path
import re
from secrets import token_urlsafe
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


def exercise(db, output, observe):
    os.environ["VELA_MEMORY_TOKEN"] = token_urlsafe()
    contexts = {name: context for name, _, context, _ in CASES_BY_SENSE}
    cases = [(name, word, contexts[name], pattern) for name, (word, pattern) in VERBS.items()]
    rows = []
    with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        for name, word, context, pattern in cases + HOLDOUT:
            utterance = word + "，用英语怎么说？"
            reply = client.post("/v1/vocab/wording", json={"utterance": utterance, "context": context})
            reply.raise_for_status()
            fragment = reply.json().get("fragment", "")
            passed = bool(re.fullmatch(pattern, fragment, re.I))
            rows.append(dict(case=name, utterance=utterance, context=context, fragment=fragment, passed=passed))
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
    print("paired", sum(r["passed"] for r in rows[:len(cases)]), "/", len(cases),
          "holdout", sum(r["passed"] for r in rows[len(cases):]), "/", len(HOLDOUT))
    if output:
        output.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf8", newline="\n")
    if not observe:
        assert all(r["passed"] for r in rows[:2]), "The same request must distinguish checkup and chair"
        assert sum(r["passed"] for r in rows[:len(cases)]) >= 7
        assert sum(r["passed"] for r in rows[len(cases):]) >= 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--observe", action="store_true")
    args = parser.parse_args()
    run(lambda db: exercise(db, args.output, args.observe))
