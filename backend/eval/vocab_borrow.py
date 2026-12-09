"""Verify phrase offers, abstentions, and opt-in saving through the session API."""
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
from secrets import token_urlsafe
import sys
from unittest.mock import patch
from uuid import uuid4

from fastapi.testclient import TestClient
from hybrid import ROOT, run
from memory.api import app


CASES = [
    ("I kept… 拖着没去，怎么说？", "Putting it off?", "put off"),
    ("拖延用英语怎么说？", "You could say “put it off.”", "put off"),
    ("I need to… 权衡利弊，用英语怎么说？", "Weigh the pros and cons?", "weigh the pros and cons"),
    ("I had to… 喘口气，用英语怎么接？", "Catch my breath.", "catch my breath"),
    ("What's the English for 暂缓？", "Postpone.", "postpone"),
    ("我得…取包裹，用英语怎么接？", "Pick them up?", "pick up"),
    ("本来想报名，结果又拖到最后一天。", "What made you put it off?", None),
    ("I kept…", "Putting it off?", None),
    ("I kept putting it off.", "Putting it off?", None),
    ("我弟问我拖延用英语怎么说。", "Put it off.", None),
    ("My cousin asked, “How do I say 拖延?”", "Postpone.", None),
    ("你刚才说的 put off 是什么意思？", "这里是推迟的意思。", None),
    ("不用告诉我拖延用英语怎么说。", "Postpone.", None),
    ("拖延用英语怎么说？", "Tell me more.", None),
    ("拖延用英语怎么说？", "It means you chose to do it another day. What happened?", None),
]


def exercise(db):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    stamp = datetime.now(timezone.utc)
    with TestClient(app, headers={"Authorization":"Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        offers = []
        for i, (user, assistant, expect) in enumerate(CASES):
            sid = str(uuid4())
            path = "/v1/sessions/" + sid
            body = {"turns": [
                {"role": role, "text": text, "at": (stamp + timedelta(seconds=4*i+j)).isoformat()}
                for j,(role,text) in enumerate([("user",user), ("assistant",assistant), ("user","接下来我就报名了。")])]}
            client.put(path, json=body).raise_for_status()
            client.put(path, json=body).raise_for_status()
            items = client.get("/v1/vocab/borrowed", params={"session_id":sid}).json()["items"]
            assert [r["term"] for r in items] == ([expect] if expect else []), (i,items)
            offers.extend(items)
        assert client.get("/v1/vocab/targets").json()["items"] == []
        assert len(client.get("/v1/vocab/borrowed").json()["items"]) == len(offers) == 6
        assert offers[0]["fragment"] == "Putting it off"
        with TestClient(app) as anonymous:
            assert anonymous.get("/v1/vocab/borrowed").status_code == 401
            assert anonymous.put("/v1/vocab/borrowed/" + offers[0]["id"] + "/accept").status_code == 401
        for i in (0,1):
            url = "/v1/vocab/borrowed/" + offers[i]["id"] + "/accept"
            assert client.put(url).json() == client.put(url).json() == {"term":"put off","saved":True}
            if i == 0:
                client.put("/v1/vocab/targets/put off", json={"meaning_zh":"推迟","selected":False}).raise_for_status()
        shelf = client.get("/v1/vocab/targets").json()["items"]
        assert len(shelf) == 1 and not shelf[0]["selected"] and shelf[0]["meaning_zh"] == "推迟"
        assert shelf[0]["used_sessions"] == 0
        dismissed = "/v1/vocab/borrowed/" + offers[-1]["id"]
        client.delete(dismissed).raise_for_status()
        assert client.put(dismissed + "/accept").status_code == 404
        client.delete("/v1/vocab/targets/put off").raise_for_status()
        assert db.execute("SELECT count(*) FROM vela.vocab_borrow WHERE term='put off'").fetchone() == (0,)
        print(f"PASS: {len(CASES)}/{len(CASES)} explicit requests and controls, {len(offers)} candidates; save, replay, existing preference, dismiss, deletion")


def revised_requests(db, baseline=False):
    cases = json.loads(Path(__file__).with_name("wording-revisions.json").read_text(encoding="utf8"))
    replies = {"拖着没去": "Putting it off", "拖延": "Putting it off", "喘口气": "Catch my breath",
               "排队": "Wait in line", "算了": "Never mind", "我想起来了": "I remember now"}
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    at = datetime.now(timezone.utc)
    routing = saved = 0
    with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        for label, text, meaning in cases:
            reply = replies.get(meaning, "Putting it off")
            with patch("memory.vocab_borrow.complete_text", return_value=reply) as model:
                hint = client.post("/v1/vocab/wording", json={"utterance": text})
                hint.raise_for_status()
                if meaning is None:
                    valid = not model.called and hint.json()["status"] == "no_request"
                else:
                    prompt = model.call_args.args[0][-1]["content"] if model.called else ""
                    valid = model.call_count == 1 and ("(" + meaning + ")") in prompt
                routing += valid
            sid = str(uuid4())
            payload = {"turns": [{"role":"user", "text":text, "at":at.isoformat()},
                                {"role":"assistant", "text":reply + "?", "at":(at+timedelta(seconds=2)).isoformat()}]}
            client.put("/v1/sessions/" + sid, json=payload).raise_for_status()
            response = client.get("/v1/vocab/borrowed", params={"session_id":sid})
            response.raise_for_status()
            correct_offer = [r["fragment"] for r in response.json()["items"]] == ([reply] if meaning else [])
            saved += correct_offer
            if not valid or not correct_offer:
                print(ascii(label), "routing", valid, "offer", correct_offer)
    print(f"revised request: current meaning or no inference {routing}/{len(cases)}, offer eligibility {saved}/{len(cases)}")
    if not baseline:
        assert routing == saved == len(cases)
        with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
            changed = next(text for _, text, meaning in cases if meaning == "喘口气")
            response = client.post("/v1/vocab/wording", json={"utterance": changed})
            response.raise_for_status()
            fragment = response.json().get("fragment", "").lower()
            print("local model after changing the request:", ascii(fragment))
            assert fragment in {"catch my breath", "take a breath", "take a deep breath"}


if __name__ == "__main__" and "--revisions-baseline" in sys.argv:
    run(lambda db: revised_requests(db, baseline=True))
elif __name__ == "__main__":
    run(exercise)
    run(revised_requests)
