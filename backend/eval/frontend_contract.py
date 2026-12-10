"""Capture a synthetic Windows/Android handoff against the disposable HTTP service."""
from datetime import datetime, timedelta, timezone
import json
from uuid import uuid4

import httpx


def capture(base_url, token, output):
    samples = []
    with httpx.Client(base_url=base_url, headers={"Authorization": "Bearer " + token},
                      trust_env=False, timeout=30) as client:
        def request(label, method, path, *, body=None, headers=None, status=200):
            response = client.request(method, path, json=body, headers=headers)
            assert response.status_code == status, (label, response.status_code)
            assert response.headers["cache-control"] == "no-store", label
            result = response.json() if response.content else None
            sample = {"label": label, "method": method, "path": path, "status": status, "response": result}
            if body is not None:
                sample["request"] = body
            if headers and "If-Match" in headers:
                sample["if_match"] = headers["If-Match"]
            if headers and "Idempotency-Key" in headers:
                sample["idempotency_key"] = headers["Idempotency-Key"]
            for name in ("ETag", "Location", "Vela-Submission-SHA256"):
                if name in response.headers:
                    sample[name] = response.headers[name]
            samples.append(sample)
            return result

        def turns(lines):
            start = datetime.now(timezone.utc)
            return [{"role": role, "text": text, "at": (start + timedelta(microseconds=i)).isoformat()}
                    for i, (role, text) in enumerate(lines)]

        check = request("ready", "GET", "/v1/ready")
        assert all(check.get(dep) is True for dep in ("database", "extraction", "embedding"))
        request("owner token missing", "GET", "/v1/facts", headers={"Authorization": ""}, status=401)
        assert request("fresh memories", "GET", "/v1/facts") == {"items": [], "next": None}
        catalog = request("exam catalog", "GET", "/v1/vocab/catalog?q=sustain&limit=1")
        assert catalog["items"][0]["word"] == "sustain"
        target = "/v1/vocab/targets/put%20off"
        request("choose a phrase", "PUT", target, body={"meaning_zh": "推迟", "selected": True})
        assert request("personal word list", "GET", "/v1/vocab/targets?limit=25")["items"][0]["selected"]
        assert request("call plan", "GET", "/v1/vocab/plan")["items"][0]["term"] == "put off"
        clarification = request("clarify before changing a name", "POST", "/v1/clarification", body={"turns": turns([
            ("user", "Marta lives in Lund. Nina lives in Bern."), ("user", "刚才那个名字说错了。")])})
        assert clarification["is_question"] and all(n in clarification["message"] for n in ("Marta", "Nina"))
        hint = request("borrow wording on request", "POST", "/v1/vocab/wording", body={
            "utterance": "往后拖，用英语怎么说？",
            "context": "The clinic kept reminding me to book my annual checkup. It was weeks before I made an appointment."})
        assert hint["status"] == "fragment" and hint["fragment"]

        first, later = str(uuid4()), str(uuid4())
        registration = {"practice_terms": ["put off"], "turns": turns([
            ("user", "Mae lives in Lima. Mae is my speaking partner."),
            ("user", "本来想报名，结果又拖到最后一天。"),
            ("assistant", "What made you put it off?"), ("user", "Yeah, I put it off."),
        ])}
        registration["timing"] = {"finished_at": registration["turns"][-1]["at"], "duration_seconds": 180}
        save_path = "/v1/sessions/" + first
        saved = request("hang up", "PUT", save_path, body=registration)
        assert saved["saved"] >= 2
        assert request("hang up replay", "PUT", save_path, body=registration) == saved
        assert request("read receipt", "GET", save_path + "/receipt") == saved
        digest = samples[-1]["Vela-Submission-SHA256"]
        checked = request("reopen after lost reply", "POST", "/v1/sessions/receipts", body={"sessions": [first]})
        assert checked["items"] == [{"session": first, "digest": digest, "saved": saved["saved"], "limited_turns": 0}]
        assert request("shared call history", "GET", "/v1/episodes?limit=1")["items"][0]["duration_seconds"] == 180
        days = request("shared daily floor", "GET", "/v1/progress/daily?timezone=Asia%2FShanghai&floor_minutes=3")
        assert days["items"][-1]["floor_met"]
        request("leave out of next plan", "PUT", target, body={"meaning_zh": "推迟", "selected": False})
        filtered = request("filter shared vocabulary", "GET", "/v1/vocab/targets?q=put&selected=false&self_status=queued")
        assert [r["term"] for r in filtered["items"]] == ["put off"]
        assert not request("empty plan", "GET", "/v1/vocab/plan")["items"]
        request("checkup and requested wording", "PUT", "/v1/sessions/" + later, body={
            "practice_terms": [], "turns": turns([("user", "I finally booked my checkup. I kept putting it off."),
                ("user", "I had to… 喘口气，用英语怎么接？"), ("assistant", "Catch my breath."),
                ("user", "What's the English for 暂缓？"), ("assistant", "Postpone.")])})
        practice = request("practice by call", "GET", target + "/practice")["items"]
        assert {p["session_id"] for p in practice} == {first, later}
        examples = request("who said each sentence", "GET", target + "/examples")
        assert {(r["session_id"], r["role"], r["kind"], r["sentence"]) for r in examples["items"]} == {
            (first, "assistant", "assistant_use", "What made you put it off?"),
            (first, "user", "user_followup", "Yeah, I put it off."),
            (later, "user", "user_first", "I kept putting it off.")}
        original = next(r for r in examples["items"] if r["kind"] == "user_first")
        example = target + "/examples/" + original["id"]
        change = {"sentence": "I kept putting it off again.", "revision": original["revision"]}
        edited = request("edit my example", "PATCH", example, body=change)
        assert edited["revision"] == original["revision"] + 1
        request("stale example revision", "PATCH", example, body=change, status=409)
        request("invalid example", "PATCH", example, body={"sentence": "Hello.", "revision": edited["revision"]}, status=422)
        request("stale delete retains revision", "DELETE", example, headers={"If-Match":f'"{original["revision"]}"'}, status=409)
        request("remove example", "DELETE", example, headers={"If-Match":f'"{edited["revision"]}"'}, status=204)
        pending = request("phrases offered after I asked", "GET", "/v1/vocab/borrowed?session_id=" + later)["items"]
        offers = {r["term"]: "/v1/vocab/borrowed/" + r["id"] for r in pending}
        assert offers.keys() == {"catch my breath", "postpone"}
        request("dismiss a pending phrase", "DELETE", offers["postpone"], status=204)
        accepted = request("save offered phrase", "PUT", offers["catch my breath"] + "/accept")
        assert accepted == {"term": "catch my breath", "saved": True}
        history = request("source of saved phrase", "GET", "/v1/vocab/targets/catch%20my%20breath/borrowed")
        assert history["items"][0]["role"] == "assistant" and history["items"][0]["session_id"] == later
        queue = request("review queue", "GET", "/v1/vocab/review")["items"]
        previous_review = next(r["last_review_id"] for r in queue if r["term"] == "put off")
        review = request("submit own rating", "PUT", target + "/reviews/" + str(uuid4()),
                         body={"rating": "recalled", "previous_review": previous_review})
        assert review["rating"] == "recalled" and review["step"] == 1
        facts = request("current personal memories", "GET", "/v1/facts")
        city = next(r for r in facts["items"] if r["key"] == "mae/home_city")
        assert city["source_session"] == first
        fact = "/v1/facts/" + city["version"]
        request("read current version", "GET", fact)
        previous = {"If-Match": samples[-1]["ETag"]}
        request("missing edit condition", "PATCH", fact, body={"value": "Oslo"}, status=428)
        updated = request("owner correction", "PATCH", fact, body={"value": "Oslo"}, headers=previous)
        current = {"If-Match": samples[-1]["ETag"]}
        assert updated["source"] == "owner"
        revisions = request("fact revisions", "GET", fact + "/history")["items"]
        assert [r["value"] for r in revisions] == ["Oslo", "Lima"]
        request("stale edit from second device", "PATCH", fact, body={"value": "Bern"}, headers=previous, status=412)
        assert request("two-hop recall", "POST", "/v1/recall", body={"question": "我现在的口语搭档住哪儿？"})["answer"] == "Oslo"
        request("forget this fact", "DELETE", fact, headers=current, status=204)
        request("deleted fact", "GET", fact, status=404)
        assert request("remove word", "DELETE", target) == {"removed": True}

        manual = {"field": "feedback_timing", "value": "after_chat"}
        operation = {"Idempotency-Key": str(uuid4())}
        created = request("add owner fact", "POST", "/v1/facts", body=manual, headers=operation, status=201)
        assert created["source"] == "owner"
        assert request("retry owner add", "POST", "/v1/facts", body=manual, headers=operation) == created

    rendered = json.dumps(samples, ensure_ascii=False, indent=2) + "\n"
    assert token not in rendered
    output.write_text(rendered, encoding="utf8", newline="\n")
    print(f"PASS: {len(samples)} synthetic HTTP exchanges for frontend integration")
