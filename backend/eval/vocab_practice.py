"""Check word evidence through actual session saves and an isolated PostgreSQL database."""
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
from uuid import uuid4
from unittest.mock import patch

from fastapi.testclient import TestClient
from hybrid import ROOT, run
from memory.api import app
from memory import migrate


def check(db):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        for term in ("sustain","adapt","address","delay"):
            client.put("/v1/vocab/targets/" + term, json={}).raise_for_status()
        at = datetime.now(timezone.utc)
        cases = [
            ([("assistant","We can sustain this pace."), ("user","可以呀。")], (1,0,0,0)),
            ([("user","这里 sustain 是什么意思？")], (0,1,0,0)),
            ([("assistant","We can sustain this pace."), ("user","We can sustain this pace.")], (1,0,1,0)),
            ([("assistant","Try saying 'We can sustain this pace'."), ("user","We can sustain this pace.")], (1,0,1,0)),
            ([("user","I sustained my pace through the last mile.")], (0,0,0,1)),
            ([("user","We need sustainability in our office.")], (0,0,0,0)),
            ([("user","She said ‘we can sustain this pace’.")], (0,0,0,0)),
            ([("assistant","Can we sustain this?"), ("user","sustain")], (1,0,1,0)),
            ([("user","How can we sustain our daily practice?"), ("user","We can sustain this habit.")], (0,0,0,1)),
            ([("user","I do not know how to use sustain.")], (0,0,0,0)),
        ]
        for i, (lines, flags) in enumerate(cases):
            sid = str(uuid4())
            payload = {"practice_terms":["Sustain","sustain"], "turns":[
                {"role":role,"text":line,"at":(at + timedelta(seconds=3*i+j)).isoformat()} for j,(role,line) in enumerate(lines)]}
            path = "/v1/sessions/" + sid
            response = client.put(path, json=payload)
            response.raise_for_status()
            assert client.put(path, json=payload).json() == response.json()
            last = client.get("/v1/vocab/targets/sustain/practice").json()["items"][0]
            assert last["session_id"] == sid
            assert tuple(last[k] for k in ("assistant_mentioned","asked_meaning","repeated","used_in_sentence")) == flags, (i,last)
        row = next(r for r in client.get("/v1/vocab/targets").json()["items"] if r["term"] == "sustain")
        assert [row[k] for k in ("planned_sessions","assistant_sessions","asked_sessions","repeated_sessions","used_sessions")] == [10,4,1,3,2]
        assert row["self_status"] == "queued"
        assert {r["term"] for r in client.get("/v1/vocab/plan").json()["items"]} == {"adapt","address","delay"}
        sid = uuid4()
        with patch("memory.ingestion.record_practice", side_effect=RuntimeError("forced exercise failure")):
            with TestClient(app, headers=client.headers, raise_server_exceptions=False) as failed:
                assert failed.put("/v1/sessions/" + str(sid), json=payload).status_code == 500
        assert client.get(f"/v1/sessions/{sid}/receipt").status_code == 404
        assert db.execute("SELECT count(*) FROM vela.vocab_practice").fetchone() == (10,)
        client.delete("/v1/vocab/targets/sustain").raise_for_status()
        assert db.execute("SELECT count(*) FROM vela.vocab_practice").fetchone() == (0,)
        assert client.get("/v1/vocab/targets/sustain/practice").status_code == 404
        print("PASS: 10/10 bilingual practice cases, role, echo, inflection, meaning, replay, rotation, rollback and removal")


def v11():
    files = [p for p in migrate.migration_files() if p.name < "012"]
    with patch.object(migrate, "migration_files", return_value=files):
        migrate.migrate()


def assistant_check(db):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    old = uuid4()
    db.execute("""INSERT INTO vela.vocab_target (term,meaning_zh,phonetic,example_en,selected,self_status)
                  VALUES ('commute','','','',true,'queued')""")
    db.execute("""INSERT INTO vela.session_receipt(session_id,request_hash,saved)
                  VALUES (%s,%s,0)""", (old, bytes(32)))
    db.execute("INSERT INTO vela.vocab_practice VALUES ('commute',%s,now(),true,false,false,false)", (old,))
    db.commit()
    migrate.migrate()
    with TestClient(app, headers={"Authorization":"Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        client.put("/v1/vocab/targets/budget", json={}).raise_for_status()
        old_item = client.get("/v1/vocab/targets/commute/practice").json()["items"][0]
        assert old_item["assistant_contextual_use"] is None and old_item["assistant_teaching"] is None
        cases = [
            ("I'm on a train.", "How long is your commute?", (True,False)),
            ("I'm on a train.", "Commute means the journey to work.", (False,True)),
            ("What does commute mean?", "这里指通勤。", (False,True)),
            ("Can we practice?", "Try saying 'My commute is short'.", (False,True)),
            ("Tomorrow is a busy day.", "My commute means I get up early.", (True,False)),
            ("What does commute mean?", "Here, commute means the trip to work. How long is your commute?", (True,True)),
            ("I like trains.", "We chatted about commuter trains.", (False,False)),
            ("What did you read?", "During my commute I looked up what 'budget' means.", (True,False)),
            ("What does budget mean on my commute?", "It means the money set aside for the trip.", (False,False)),
        ]
        at = datetime.now(timezone.utc)
        for i, (user, assistant, expected) in enumerate(cases):
            sid = str(uuid4())
            payload = {"practice_terms":["commute","budget"],"turns":[
                {"role":"user","text":user,"at":(at+timedelta(seconds=2*i)).isoformat()},
                {"role":"assistant","text":assistant,"at":(at+timedelta(seconds=2*i+1)).isoformat()}]}
            client.put("/v1/sessions/" + sid, json=payload).raise_for_status()
            row = client.get("/v1/vocab/targets/commute/practice").json()["items"][0]
            assert (row["assistant_contextual_use"],row["assistant_teaching"]) == expected, (i,row)
            if i >= 7:
                other = client.get("/v1/vocab/targets/budget/practice").json()["items"][0]
                assert not other["assistant_contextual_use"]
                assert other["assistant_teaching"] == (i == 8), (i,other)
                assert not row["asked_meaning"]
        progress = next(r for r in client.get("/v1/vocab/targets").json()["items"] if r["term"] == "commute")
        assert [progress[k] for k in ("assistant_context_sessions","assistant_teaching_sessions","unclassified_sessions")] == [4,4,1]
    print("PASS: 9/9 assistant-use cases, two targets in one sentence, populated v11 history stays unknown")


def question_ownership(db):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    cases = [
        ("unnamed source", "A classmate asked me what charge means.", set()),
        ("direct quote", 'My sister asked, “What does charge mean?”', set()),
        ("Chinese report", "我弟问我 charge 是什么意思。", set()),
        ("past question", "昨天我问过老师 charge 是什么意思。", set()),
        ("already known", "我已经知道 charge 是什么意思了。", set()),
        ("reported after quote", "“charge 是什么意思？”是同桌问的。", set()),
        ("report then ask", "He asked what budget means, but what does charge mean here?", {"charge"}),
        ("switch in Chinese", "她问过 charge 是什么意思，但我想问 budget 是什么意思？", {"budget"}),
        ("question with quotes", "What does 'charge' mean here?", {"charge"}),
        ("embedded request", "Can you explain what budget means here?", {"budget"}),
        ("Chinese context", "charge 在这句话里是什么意思？", {"charge"}),
        ("which sense", "你刚才说的 budget 在这里指什么？", {"budget"}),
        ("indirect first person", "I wonder what charge means here.", {"charge"}),
    ]
    transfer = [
        ("direct learner", "Do you know what charge means in this sentence?", {"charge"}),
        ("originally asked", "I asked a friend what budget means last night.", set()),
        ("intentional quote", "刚才的“charge”是什么意思？", {"charge"}),
        ("already clear", "I know what budget means now.", set()),
        ("learner is curious", "I'd like to know what charge means here.", {"charge"}),
        ("reverse attribution", "“What does budget mean?” was the question on the board.", set()),
        ("switched question", "我哥问 budget 是什么意思。不过 charge 是什么意思呢？", {"charge"}),
    ]
    correct_cases = []
    at = datetime.now(timezone.utc)
    with TestClient(app, headers={"Authorization":"Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        terms = ["charge", "budget"]
        for term in terms:
            client.put("/v1/vocab/targets/" + term, json={}).raise_for_status()
        for name, text, expected in cases + transfer:
            sid = uuid4()
            at += timedelta(seconds=3)
            client.put(f"/v1/sessions/{sid}", json={"practice_terms":terms, "turns":[
                {"role":"user","text":text,"at":at.isoformat()},
                {"role":"assistant","text":"这里指刚才说的那件事。","at":(at+timedelta(seconds=1)).isoformat()},
            ]}).raise_for_status()
            facts = db.execute("""SELECT term, asked_meaning, assistant_teaching, used_in_sentence
                                  FROM vela.vocab_practice WHERE session_id=%s""", (sid,)).fetchall()
            assert len(facts) == len(terms)
            asked = {term for term, flag, _, _ in facts if flag}
            taught = {term for term, _, flag, _ in facts if flag}
            used = {term for term, _, _, flag in facts if flag}
            correct = asked == expected and taught == expected and not used
            correct_cases.append(correct)
            if not correct:
                print(name, "asked", sorted(asked), "taught", sorted(taught), "used", sorted(used))
    print(f"Question ownership and follow-up attribution: {sum(correct_cases[:len(cases)])}/{len(cases)}; "
          f"additional cases {sum(correct_cases[len(cases):])}/{len(transfer)}")
    assert all(correct_cases)


def off_plan_questions(db):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    cases = [
        (None, "体检那里，put off 是什么意思？", "put off"),
        ("What made you put it off?", "What does 'put it off' mean here?", "put off"),
        (None, "她问过 put off 是什么意思，但我想问 call off 是什么意思？", "call off"),
        (None, "Can you look up the meaning of put off for me?", "put off"),
        (None, "My sister asked what put off means.", None),
        (None, "I looked up the meaning of put off yesterday.", None),
        ("The phrase put off means postpone.", "Thanks.", None),
        ("What made you put it off?", "什么意思？", None),
    ]
    terms = ("put off", "call off")
    with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        for term in terms:
            client.put("/v1/vocab/targets/" + term, json={"selected": False}).raise_for_status()
        start = datetime.now(timezone.utc) + timedelta(seconds=1)
        hits = 0
        for i, (cue, line, expected) in enumerate(cases):
            sid = str(uuid4())
            lines = ([("assistant", cue)] if cue else []) + [("user", line), ("assistant", "这里指刚才说的那件事。")]
            body = {"practice_terms": [], "turns": [
                dict(role=role, text=text, at=(start + timedelta(minutes=i, seconds=j)).isoformat())
                for j, (role, text) in enumerate(lines)]}
            path = "/v1/sessions/" + sid
            client.put(path, json=body).raise_for_status()
            client.put(path, json=body).raise_for_status()
            observed = []
            for term in terms:
                base = "/v1/vocab/targets/" + term
                history = client.get(base + "/practice").json()["items"]
                for row in history:
                    if row["session_id"] == sid:
                        observed.append((term, row["asked_meaning"], row["assistant_teaching"], row["planned"],
                                         row["used_in_sentence"], row["repeated"]))
                examples = client.get(base + "/examples").json()["items"]
                assert not any(r["session_id"] == sid and r["role"] == "user" for r in examples)
            wanted = [(expected, True, True, False, False, False)] if expected else []
            if observed != wanted:
                print("Off-plan mismatch:", line, observed)
            hits += observed == wanted
        print(f"Off-plan questions with source and usage flags: {hits}/{len(cases)}")
        assert hits == len(cases)
        targets = client.get("/v1/vocab/targets").json()["items"]
        assert {r["term"]: r["asked_sessions"] for r in targets} == {"put off": 3, "call off": 1}
        assert all(r["planned_sessions"] == r["used_sessions"] == 0 and r["self_status"] == "queued" for r in targets)
        assert client.get("/v1/vocab/plan").json()["items"] == []


def presentation_check(db):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    cases = [
        ("Here's a word for you: commute.", False, True),
        ("Today's word is commute.", False, True),
        ("今天学个词：commute。", False, True),
        ("The word 'commute' was on the sign.", False, False),
        ("I looked up what commute means after class.", False, False),
        ("My sister asked what 'commute' means.", False, False),
        ("I love my commute.", True, False),
        ("'Commute' means traveling regularly to work.", False, True),
        ("Your commute means you get home late.", True, False),
        ("How was your commute? Today's word is budget.", True, False),
        ("Try saying 'I enjoy my commute'.", False, True),
        ("I saw a poster about the word 'commute'. What makes your commute easier?", True, False),
        ("Can you pronounce 'commute'?", False, True),
    ]
    hits = 0
    with TestClient(app, headers={"Authorization":"Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        client.put("/v1/vocab/targets/commute", json={}).raise_for_status()
        at = datetime.now(timezone.utc)
        for text, contextual, teaching in cases:
            sid = uuid4()
            at += timedelta(seconds=2)
            body = {"practice_terms":["commute"], "turns":[
                {"role":"user","text":"I'm listening.","at":at.isoformat()},
                {"role":"assistant","text":text,"at":(at + timedelta(seconds=1)).isoformat()}]}
            client.put(f"/v1/sessions/{sid}", json=body).raise_for_status()
            observed = db.execute("""SELECT assistant_mentioned, assistant_contextual_use, assistant_teaching
                                     FROM vela.vocab_practice WHERE session_id=%s""", (sid,)).fetchone()
            if observed == (True, contextual, teaching):
                hits += 1
            else:
                print("Misclassified", text, observed)
    print(f"Assistant presentation, mention and contextual use: {hits}/{len(cases)}")
    assert hits == len(cases)


if __name__ == "__main__":
    run(off_plan_questions)
    run(check)
    with patch("hybrid.migrate", side_effect=v11):
        run(assistant_check)
    run(question_ownership)
    run(presentation_check)
