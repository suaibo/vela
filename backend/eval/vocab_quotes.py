"""Check quoted speech against word history, excerpts and offered fragments."""
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
import sys
from uuid import uuid4

from fastapi.testclient import TestClient
from hybrid import ROOT, run
from memory.api import app, Turn
from memory.vocab_borrow import requests_wording
from memory.vocab_practice import observe


# Each expected result contains the original excerpts, question, teaching, and offer.
CASES = [
    ([("user", "我的室友说：“Hi. I kept putting it off.")], [], False, False, False),
    ([("user", "书里写着：“They call it “home”. I kept putting it off.”")], [], False, False, False),
    ([("assistant", "The book opens, “Hi. What made you put it off?")], [], False, False, False),
    ([("assistant", "她念道：「First page. Try saying put off.")], [], False, False, False),
    ([("user", "书里写着：“First page. What does put off mean?")], [], False, False, False),
    ([("user", "你说的「put off」是什么意思？")], [], True, False, False),
    ([("assistant", "Try saying 'I put it off'.")], [], False, True, False),
    ([("user", "She read, “Hello. I put it off.” I put off the checkup.")],
     [("user_first", "I put off the checkup.")], False, False, False),
    ([("assistant", "She read, “Hello. I put it off.” What made you put it off?")],
     [("assistant_use", "What made you put it off?")], False, False, False),
    ([("user", "书里写着：“Hello. How do I say 拖着没去 in English?"),
      ("assistant", "Putting it off.")], [], False, False, False),
    ([("user", "I kept… 拖着没去，怎么说？"), ("assistant", "Putting it off.")], [], False, False, True),
    ([("user", "I kept putting it off.")], [("user_first", "I kept putting it off.")], False, False, False),
]
FOLLOWUPS = [
    ([("assistant", "What made you put it off?"), ("user", "同学原话是：“Well. I kept putting it off.")],
     [("assistant_use", "What made you put it off?")], False, False, False),
    ([("assistant", "What made you put it off?"), ("user", "Yeah, I put it off.")],
     [("assistant_use", "What made you put it off?"), ("user_followup", "Yeah, I put it off.")], False, False, False),
]


def check(cases, client=None, db=None):
    base = "/v1/vocab/targets/put off"
    if client:
        client.put(base, json={"meaning_zh": "推迟"}).raise_for_status()
    at = datetime.now(timezone.utc) + timedelta(seconds=1)
    correct = 0
    for index, (lines, excerpts, asked, teaching, offer) in enumerate(cases):
        turns = [Turn(role=role, text=line, at=at + timedelta(minutes=index, seconds=j))
                 for j, (role, line) in enumerate(lines)]
        if client:
            sid = uuid4()
            path = f"/v1/sessions/{sid}"
            body = {"turns": [t.model_dump(mode="json") for t in turns], "practice_terms": ["put off"]}
            result = client.put(path, json=body)
            result.raise_for_status()
            replay = client.put(path, json=body)
            replay.raise_for_status()
            assert replay.json() == result.json()
            rows = client.get(base + "/examples").json()["items"]
            examples = [(r["kind"], r["sentence"]) for r in sorted(rows, key=lambda r: r["spoken_at"])
                        if r["session_id"] == str(sid)]
            history = client.get(base + "/practice").json()["items"]
            flags = next(r for r in history if r["session_id"] == str(sid))
            used, repeated, context, question, taught = (flags[k] for k in (
                "used_in_sentence", "repeated", "assistant_contextual_use", "asked_meaning", "assistant_teaching"))
            offered = db.execute("SELECT fragment FROM vela.vocab_borrow WHERE session_id=%s", (sid,)).fetchall()
        else:
            flags, rows = observe(turns, "put off")
            examples = [(r.kind, r.sentence) for r in rows]
            used, repeated, context = flags.used_in_sentence, flags.repeated, flags.assistant_contextual_use
            question, taught = flags.asked_meaning, flags.assistant_teaching
            offered = [("Putting it off",)] if len(turns) == 2 and requests_wording(turns[0].text) else []
        actual = (examples, used, repeated, context, question, taught, offered)
        kinds = {kind for kind, _ in excerpts}
        want = (excerpts, "user_first" in kinds, "user_followup" in kinds, "assistant_use" in kinds,
                asked, teaching, [("Putting it off",)] if offer else [])
        if actual != want:
            print("Mismatch", index + 1, actual, flush=True)
        correct += actual == want
    print("Quote boundaries and practice evidence:", correct, "of", len(cases), flush=True)
    assert correct == len(cases)


def integration(db):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        check(CASES, client, db)
        check(FOLLOWUPS, client, db)


if __name__ == "__main__":
    if "--classify" in sys.argv:
        check(CASES)
        check(FOLLOWUPS)
    else:
        run(integration)
