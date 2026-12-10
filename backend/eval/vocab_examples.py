"""Replay the learner's registration and checkup across distinct saved sessions."""
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
import sys
from uuid import uuid4

from fastapi.testclient import TestClient
from hybrid import ROOT, run
from memory.api import app


CASES = [
    ("registration", True, [
        ("user", "本来想报名，结果又拖到最后一天。"),
        ("assistant", "Thanks for telling me. What made you put it off?"),
        ("user", "Yeah, I put it off. My phone number is private.")],
     [("assistant_use", "What made you put it off?"), ("user_followup", "Yeah, I put it off.")]),
    ("checkup days later", False, [("user", "I finally booked my checkup. I kept putting it off.")],
     [("user_first", "I kept putting it off.")]),
    ("learner opens, Vela responds", True, [("user", "I put off the appointment."),
      ("assistant", "Why did you put it off?")],
     [("user_first", "I put off the appointment."), ("assistant_use", "Why did you put it off?")]),
    ("only asks", True, [("user", "put off 是什么意思？")], []),
    ("reported speech", True, [("user", "My cousin said, “I kept putting it off.”")], []),
    ("different expression", True, [("user", "I kept putting it on.")], []),
    ("assistant teaches, learner repeats", True, [("assistant", "Try saying 'I put it off'."),
      ("user", "I put it off.")], [("user_followup", "I put it off.")]),
    ("earlier cue in same call", True, [("assistant", "Why did you put it off?"),
      ("user", "I was working."), ("assistant", "And then?"), ("user", "I put off the checkup again.")],
     [("assistant_use", "Why did you put it off?"), ("user_after_cue", "I put off the checkup again.")]),
    ("wrong sense", True, [("user", "The smell really put me off my food.")], []),
]


def exercise(db, baseline=False):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    base = "/v1/vocab/targets/put off"
    at = datetime.now(timezone.utc)
    with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        client.put(base, json={"meaning_zh": "推迟"}).raise_for_status()
        # Term belongs to the learner before either historic call takes place.
        db.execute("UPDATE vela.vocab_target SET created_at=%s", (at - timedelta(days=15),))
        db.commit()
        correct = 0
        available = 0
        for i, (name, planned, lines, expected) in enumerate(CASES):
            sid = str(uuid4())
            start = at - timedelta(days=12) + timedelta(days=i*2)
            payload = {"practice_terms": ["put off"] if planned else [], "turns": [
                {"role": role, "text": line, "at": (start + timedelta(seconds=j)).isoformat()}
                for j, (role, line) in enumerate(lines)]}
            path = "/v1/sessions/" + sid
            client.put(path, json=payload).raise_for_status()
            client.put(path, json=payload).raise_for_status()
            response = client.get(base + "/examples")
            if response.is_success:
                available += 1
                rows = [r for r in response.json()["items"] if r["session_id"] == sid]
                actual = [(r["kind"], r["sentence"]) for r in sorted(rows, key=lambda r: r["spoken_at"])]
                correct += actual == expected
                if actual != expected:
                    print(name, actual, "expected", expected)
            if baseline:
                print(name, "legacy flags", db.execute("""SELECT assistant_mentioned, repeated, used_in_sentence
                      FROM vela.vocab_practice WHERE session_id=%s""", (sid,)).fetchone())
            if not baseline and i == 0:
                assert len(rows) == 2 and all(r["topic"] == "报名" for r in rows)
            if not baseline and i == 1:
                row = rows[0]
                assert row["role"] == "user" and row["topic"] == "体检"
                listing = client.get("/v1/vocab/targets").json()["items"][0]
                assert listing["planned_sessions"] == 1 and listing["used_sessions"] == 1
                assert listing["self_status"] == "queued"
        print(f"Exact evidence, order and source: {correct}/{len(CASES)} (endpoint available {available})")
        if baseline:
            return
        assert correct == len(CASES)
        # A positive flag alone cannot prove that adjacent private text stayed out.
        examples = client.get(base + "/examples").json()["items"]
        assert all("phone number" not in r["sentence"] for r in examples)
        item = next(r for r in examples if r["kind"] == "user_first")
        url = base + "/examples/" + item["id"]
        edit = {"sentence": "I put it off until Monday.", "revision": item["revision"]}
        changed = client.patch(url, json=edit)
        changed.raise_for_status()
        assert changed.json()["sentence"] == edit["sentence"]
        assert client.patch(url, json=edit).status_code == 409
        assert client.patch(url, json={"sentence": "Just a story.", "revision": changed.json()["revision"]}).status_code == 422
        stale = {"If-Match": f'"{edit["revision"]}"'}
        fresh = {"If-Match": f'"{changed.json()["revision"]}"'}
        assert client.delete(url, headers=stale).status_code == 409
        assert client.delete(url, headers={"If-Match":"bad"}).status_code == 422
        assert any(r["sentence"] == edit["sentence"] for r in client.get(base + "/examples").json()["items"])
        assert client.delete(url, headers=fresh).status_code == 204
        client.delete(url).raise_for_status()
        assert all(r["id"] != item["id"] for r in client.get(base + "/examples").json()["items"])
        client.delete(base).raise_for_status()
        assert db.execute("SELECT count(*) FROM vela.vocab_example").fetchone() == (0,)
        print("PASS: private adjacent sentence excluded, read/edit/conflict/removal and target cascade")


def quotation_ownership(db):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    cases = [
        ("My cousin said, “It was expensive. I kept putting it off.”", []),
        ('她当时说「I was scared! I put it off.」', []),
        ("My cousin said, I kept putting it off.", []),
        ("我妹的原话是 I kept putting it off.", []),
        ("I didn't put it off this year.", ["I didn't put it off this year."]),
        ("My sister kept putting it off.", ["My sister kept putting it off."]),
        ('She said, “I put it off.” I put off my exam instead.', ["I put off my exam instead."]),
        ('They told me to wait. I kept putting it off.', ["I kept putting it off."]),
    ]
    at = datetime.now(timezone.utc) + timedelta(seconds=1)
    with TestClient(app, headers={"Authorization":"Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        path = "/v1/vocab/targets/put off"
        client.put(path, json={}).raise_for_status()
        hits = 0
        for text, expected in cases:
            sid = str(uuid4())
            client.put("/v1/sessions/" + sid, json={"practice_terms":["put off"],
                       "turns":[{"role":"user","text":text,"at":at.isoformat()}]}).raise_for_status()
            items = [row["sentence"] for row in client.get(path+"/examples").json()["items"] if row["session_id"] == sid]
            flags = db.execute("SELECT used_in_sentence FROM vela.vocab_practice WHERE session_id=%s", (sid,)).fetchone()
            correct = items == expected and flags == (bool(expected),)
            hits += correct
            if not correct:
                print(text, items)
        print(f"Quote scope and ownership: {hits}/{len(cases)}")
        assert hits == len(cases)


def conversational_mean(db):
    cases = [
        ("I didn't mean to put it off.", False, "user_first", False),
        ("体检啊，I mean, I kept putting it off.", False, "user_first", False),
        ("I mean I put it off again.", True, "user_followup", False),
        ("I keep meaning to book it but I keep putting it off.", False, "user_first", False),
        ("I put it off again, if you know what I mean.", False, "user_first", False),
        ("I mean, what does put off mean?", True, None, True),
        ("What did you mean by put off?", True, None, True),
        ("put off 是什么意思？", True, None, True),
        ("I didn't mean to say put off.", False, None, False),
        ("I mean put off.", False, None, False),
        ("My sister said, “I didn't mean to put it off.”", False, None, False),
    ]
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    base = "/v1/vocab/targets/put off"
    with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        client.put(base, json={}).raise_for_status()
        start = datetime.now(timezone.utc) + timedelta(seconds=1)
        correct = 0
        for i, (line, cue, kind, asked) in enumerate(cases):
            sid = str(uuid4())
            at = start + timedelta(minutes=i)
            turns = [{"role": "assistant", "text": "What made you put it off?", "at": at.isoformat()}] if cue else []
            turns.append({"role": "user", "text": line, "at": (at + timedelta(seconds=1)).isoformat()})
            client.put("/v1/sessions/" + sid, json={"turns": turns, "practice_terms": ["put off"]}).raise_for_status()
            rows = client.get(base + "/examples", params={"limit": 100}).json()["items"]
            actual = [(r["kind"], r["sentence"]) for r in rows if r["session_id"] == sid and r["role"] == "user"]
            flags = db.execute("""SELECT asked_meaning,repeated,used_in_sentence FROM vela.vocab_practice
                                  WHERE term='put off' AND session_id=%s""", (sid,)).fetchone()
            matches = actual == ([(kind, line)] if kind else []) and flags == (asked, kind == "user_followup", kind == "user_first")
            if not matches:
                print("Mismatch:", line, actual, flags)
            correct += matches
        print(f"Conversational mean, genuine questions and quotes: {correct}/{len(cases)}")
        assert correct == len(cases)


def phrasal_transfer(db):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    cases = [
        ("take off", "I took it off.", True),
        ("bring up", "I finally brought it up over dinner.", True),
        ("turn down", "I turned it down yesterday.", True),
        ("look up", "I looked it up in the dictionary.", True),
        ("pick up", "I picked them up on Friday.", True),
        ("hand out", "We handed them out after class.", True),
        ("call off", "We called it off after lunch.", True),
        ("look up", "I look up to my sister.", False),
        ("look up", "I looked forward to seeing them.", False),
        ("call off", "I called my friend off campus.", False),
        ("put off", "The smell put me off.", False),
        ("put off", "I put the meeting off.", True),
    ]
    at = datetime.now(timezone.utc) + timedelta(seconds=1)
    with TestClient(app, headers={"Authorization":"Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        for term in {row[0] for row in cases}:
            client.put("/v1/vocab/targets/" + term, json={}).raise_for_status()
        hits = 0
        for i, (term, text, expected) in enumerate(cases):
            sid = str(uuid4())
            path = "/v1/vocab/targets/" + term + "/examples"
            client.put("/v1/sessions/" + sid, json={"turns":[{"role":"user", "text":text,
                       "at":(at + timedelta(seconds=i)).isoformat()}]}).raise_for_status()
            rows = [r for r in client.get(path).json()["items"] if r["session_id"] == sid]
            actual = [(r["kind"], r["sentence"]) for r in rows]
            hits += actual == ([("user_first",text)] if expected else [])
        print(f"Personal phrasal verbs outside the conversation plan: {hits}/{len(cases)}")
        assert hits == len(cases)


if __name__ == "__main__":
    if len(sys.argv) == 1:
        run(conversational_mean)
    if not {"--ownership", "--phrases"}.intersection(sys.argv):
        run(lambda db: exercise(db, "--baseline" in sys.argv))
    if "--baseline" not in sys.argv and "--phrases" not in sys.argv:
        run(quotation_ownership)
    if "--baseline" not in sys.argv and "--ownership" not in sys.argv:
        run(phrasal_transfer)
