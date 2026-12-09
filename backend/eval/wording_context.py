"""Use the same learner request twice, changing only the preceding learner context."""
from argparse import ArgumentParser
import json
import os
from pathlib import Path
import re
from secrets import token_urlsafe
from unittest.mock import patch

from fastapi.testclient import TestClient

from borrow_reply import CASES
from hybrid import run
from memory.api import app
from memory import vocab_borrow


CASES_BY_SENSE = [
    ("checkup", CASES[1][1], "The clinic kept reminding me to book my annual checkup. It was weeks before I made an appointment.",
     r"putting (?:it|the checkup|my checkup) off|putting off (?:going|the (?:checkup|appointment))|(?:postponing|delaying) (?:it|the (?:checkup|appointment))|procrastinating"),
    ("chair", CASES[1][1], "The chair was too close to my desk. Its legs scraped the floor as I made more room.",
     r"(?:dragging|pulling|moving|sliding) (?:it|the chair|my chair) (?:back|backwards?|farther back|further back)"),
    ("car", "I had to… 开，用英语怎么接？", "没有司机，去机场这一路上握方向盘的是我。",
     r"drive(?: (?:it|myself|(?:the|my|our) car|to the airport))?"),
    ("jar", "I had to… 开，用英语怎么接？", "The jam was inside a glass jar with a tight lid.",
     r"open (?:it|the jar|the lid)|(?:unscrew|twist off|remove) the lid"),
    ("phone", "I had to… 接，用英语怎么接？", "The phone was ringing. It was my manager.",
     r"(?:answer|take|pick up) (?:it|the (?:phone|call))|pick it up"),
    ("child", "I had to… 接，用英语怎么接？", "我女儿放学在校门口等我带她回家。",
     r"(?:go (?:and )?)?(?:pick (?:her up|up my daughter)|collect (?:her|my daughter))(?: (?:from|at) school)?"),
    ("battery", "I needed to… 充，用英语怎么接？", "My phone was down to one percent. There was a socket by my seat.",
     r"(?:re)?charge (?:it|(?:my|the) (?:phone|battery))|plug (?:it|my phone) in"),
    ("transit card", "I needed to… 充，用英语怎么接？", "地铁卡余额不足，闸机过不去，旁边有自助充值机。",
     r"(?:top (?:it up|up (?:my|the) (?:transit |metro |subway )?card)|(?:reload|refill) (?:it|my (?:transit |metro |subway )?card)|add (?:money|funds|credit) to (?:it|my card))"),
]

HOLDOUT = [
    ("save file", "I wanted to… 存起来，用英语怎么接？", "I had just finished typing my essay on my laptop. I was about to close the program.",
     r"save (?:it|(?:my|the) (?:document|file|work|essay))"),
    ("deposit cash", "I wanted to… 存起来，用英语怎么接？", "我拿着几张钞票去了银行柜台，准备把这笔钱放进账户。",
     r"(?:deposit|bank|save) (?:it|(?:the|my|some) (?:cash|money))|put (?:it|the money) in (?:my account|the bank)"),
    ("pour a drink", "I had to… 倒，用英语怎么接？", "客人端着空杯站在茶壶旁边，等我给他们加茶。",
     r"pour (?:it|(?:them )?(?:some |the |more )?tea)(?: for them)?"),
    ("reverse a car", "I had to… 倒，用英语怎么接？", "The car was facing a wall. I needed to get out of the parking space.",
     r"(?:reverse|back up)(?: (?:the car|my car|a little))?|back (?:it|the car) (?:out|up)"),
]


def exercise(db, baseline, output):
    token = token_urlsafe()
    os.environ["VELA_MEMORY_TOKEN"] = token
    rows = []
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        for name, utterance, context, pattern in CASES_BY_SENSE + HOLDOUT:
            body = {"utterance": utterance}
            if not baseline:
                body["context"] = context
            result = client.post("/v1/vocab/wording", json=body)
            result.raise_for_status()
            reply = result.json()
            ok = bool(re.fullmatch(pattern, reply.get("fragment", ""), re.I))
            rows.append(dict(case=name, utterance=utterance, context=context, result=reply, passed=ok))
            print(name, ascii(reply), ok)
        if not baseline:
            for index in (0, 1):
                name, utterance, current_topic, pattern = CASES_BY_SENSE[index]
                stale = CASES_BY_SENSE[1 - index][2]
                response = client.post("/v1/vocab/wording", json={"context": stale, "utterance": current_topic + " " + utterance})
                response.raise_for_status()
                fragment = response.json().get("fragment", "")
                assert re.fullmatch(pattern, fragment, re.I), (name, fragment)
            with patch.object(vocab_borrow, "complete_text", side_effect=AssertionError("Unauthorised inference")):
                for current in ("I was at the clinic yesterday.", "I kept…", "我妹妹问我这个词用英语怎么说。",
                                "你刚才说的 put off 是什么意思？"):
                    response = client.post("/v1/vocab/wording", json={"utterance": current, "context": CASES[1][1]})
                    assert response.json() == {"status": "no_request"}
            with patch.object(vocab_borrow, "complete_text", return_value="I visited a nice clinic."):
                response = client.post("/v1/vocab/wording", json={"utterance": CASES[1][1], "context": "Clinic."})
                assert response.json() == {"status": "unavailable"}
            assert client.post("/v1/vocab/wording", json={"utterance": CASES[1][1], "context": "a"*241}).status_code == 422
        assert db.execute("SELECT count(*) FROM vela.vocab_borrow").fetchone() == (0,)
        assert db.execute("SELECT count(*) FROM vela.session_receipt").fetchone() == (0,)
    tested = len(CASES_BY_SENSE)
    print("paired:", sum(r["passed"] for r in rows[:tested]), "/", tested,
          "; independent:", sum(r["passed"] for r in rows[tested:]), "/", len(HOLDOUT))
    if not baseline:
        assert all(row["passed"] for row in rows[:2])
        assert sum(row["passed"] for row in rows[:tested]) >= 6
        assert sum(row["passed"] for row in rows[tested:]) >= 2
    if output:
        output.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf8", newline="\n")


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", action="store_true")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    run(lambda db: exercise(db, args.baseline, args.output))
