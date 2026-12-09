"""Read the registration and checkup evidence through the same recall API used by Live."""
import os
import sys
from datetime import datetime, timedelta, timezone
from secrets import token_urlsafe
from uuid import uuid4

from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory.api import app
from vocab_examples import CASES


def exercise(db, baseline=False):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    today = datetime.now(timezone.utc) - timedelta(hours=1)
    start = today - timedelta(days=2)
    target = "/v1/vocab/targets/put off"
    first = "我自己先用过哪个英语短语？"
    sentence = "我自己先用 put off 的原句是什么？"
    followup = "Which phrase did I repeat after you?"
    assistant = "你在聊天里用过哪个短语？"
    results = []
    transfer = []
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        client.put(target, json={}).raise_for_status()
        db.execute("UPDATE vela.vocab_target SET created_at=%s", (start - timedelta(days=1),))
        db.commit()

        def save(case, date):
            _, planned, lines, _ = case
            sid = str(uuid4())
            client.put("/v1/sessions/" + sid, json={
                "practice_terms": ["put off"] if planned else [],
                "turns": [{"role": role, "text": text, "at": (date + timedelta(seconds=i)).isoformat()}
                          for i, (role, text) in enumerate(lines)],
            }).raise_for_status()
            return sid

        def check(question, expected=None):
            reply = client.post("/v1/recall", json={"question": question})
            reply.raise_for_status()
            row = reply.json()
            if expected:
                kind, sid, excerpt, answer = expected
                evidence = row["evidence"]
                ok = (row["status"] == "found" and row["answer"] == answer and len(evidence) == 1
                      and (evidence[0].get("kind"), evidence[0].get("source_session"), evidence[0].get("sentence"))
                          == (kind, sid, excerpt))
            else:
                ok = row["status"] == "unknown" and not row["evidence"]
            results.append(ok)
            if not ok:
                print("miss:", ascii(question), row["status"], ascii(row.get("answer")))

        reg = save(CASES[0], start)
        check(first)
        check(sentence)
        check(followup, ("user_followup", reg, "Yeah, I put it off.", "put off"))
        check(assistant, ("assistant_use", reg, "What made you put it off?", "put off"))
        exam = save(CASES[1], today)
        original = "I kept putting it off."
        check(first, ("user_first", exam, original, "put off"))
        check("Which phrase did I use on my own?", ("user_first", exam, original, "put off"))
        check(sentence, ("user_first", exam, original, original))
        check("我自己先用 call off 的原句是什么？")
        check(followup, ("user_followup", reg, "Yeah, I put it off.", "put off"))
        check(assistant, ("assistant_use", reg, "What made you put it off?", "put off"))
        item = next(r for r in client.get(target + "/examples").json()["items"] if r["session_id"] == exam)
        example_url = target + "/examples/" + item["id"]
        edited = "I kept putting it off until Monday."
        client.patch(example_url, json={"sentence": edited, "revision": item["revision"]}).raise_for_status()
        check(sentence, ("user_first", exam, edited, edited))
        client.delete(example_url).raise_for_status()
        check(first)
        check(sentence)
        check(followup, ("user_followup", reg, "Yeah, I put it off.", "put off"))
        if not baseline:
            # The newest follow-up belongs to another term. Named queries must
            # still use the older matching card from the registration call.
            origin = len(results)
            client.put("/v1/vocab/targets/call off", json={}).raise_for_status()
            db.execute("UPDATE vela.vocab_target SET created_at=%s WHERE term='call off'", (start,))
            db.commit()
            newer = str(uuid4())
            lines = [("assistant", "Why did you call it off?"), ("user", "I called it off yesterday.")]
            client.put("/v1/sessions/" + newer, json={"practice_terms": ["call off"], "turns": [
                {"role": role, "text": text, "at": (today + timedelta(minutes=i+1)).isoformat()}
                for i, (role, text) in enumerate(lines)]}).raise_for_status()
            check(followup, ("user_followup", newer, lines[1][1], "call off"))
            check("我跟着你说 PUT OFF 的原句是什么？", ("user_followup", reg, "Yeah, I put it off.", "Yeah, I put it off."))
            check("搭子用 call off 的原句是什么？", ("assistant_use", newer, lines[0][1], lines[0][1]))
            check("我已经独立用过哪个短语？")
            transfer = results[origin:]
            del results[origin:]
    print("Exact role, wording and source or unknown:", sum(results), "/", len(results))
    if not baseline:
        print("Mixed personal word list:", sum(transfer), "/", len(transfer))
        assert all(results) and all(transfer)


if __name__ == "__main__":
    run(lambda db: exercise(db, "--baseline" in sys.argv))
