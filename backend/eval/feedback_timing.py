"""Compare actual and deliberately misleading proposals with explicit learner preferences."""
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
from unittest.mock import patch
from uuid import uuid4

from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory import ingestion
from memory.api import app


# null means the existing preference must remain intact.
CASES = [
    ("after-zh", "纠错留到聊完再说吧。", "after_chat"),
    ("after-en", "Please give me feedback after our chat.", "after_chat"),
    ("during-en", "Please correct me as we talk.", "during_chat"),
    ("during-zh", "我希望你边聊边纠错。", "during_chat"),
    ("after-again", "I prefer corrections after the call.", "after_chat"),
    ("neutral", "The feedback sounded clear.", None),
    ("reported-en", "My sister prefers feedback during our chat.", None),
    ("reported-zh", "我同学喜欢聊天结束后再纠错。", None),
    ("giving", "I gave my classmate feedback after the chat.", None),
    ("question", "Should I give you feedback after our chat?", None),
    ("word-meaning", "Feedback means a response to something.", None),
    ("quoted-request", 'Book example: "Please correct me as we talk."', None),
    ("one-off", "Just for this exercise, please correct me during the call.", None),
    ("negated", "I do not want feedback during the chat.", None),
    ("assistant", "Please correct me as we talk.", None),
    ("change-back", "请在聊天时纠错。", "during_chat"),
]


def exercise(db, mislead):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    start = datetime.now(timezone.utc) - timedelta(days=1)
    last_value = None
    last_source = None
    passed = 0
    reads = 0
    calls = 0
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        for i, (label, sentence, gold) in enumerate(CASES):
            role = "assistant" if label == "assistant" else "user"
            at = (start + timedelta(minutes=i)).isoformat()
            sid = uuid4()
            if gold:
                last_value, last_source = gold, str(sid)
            path = "/v1/sessions/" + str(sid)
            body = {"turns": [{"role": role, "text": sentence, "at": at}]}
            def wrong(*args):
                return {"events": [{"field": "feedback_timing", "value": "during_chat" if gold != "during_chat" else "after_chat",
                                    "quote": sentence.strip('.。?"')}]}
            with patch.object(ingestion, "ask", side_effect=wrong if mislead else ingestion.ask) as proposer:
                result = client.put(path, json=body)
                result.raise_for_status()
                calls += proposer.call_count
            changes = db.execute("SELECT fact_key, fact_value FROM vela.fact_event WHERE source_session_id=%s", (sid,)).fetchall()
            wanted = [("user/feedback_timing",gold)] if gold else []
            if changes == wanted:
                passed += 1
            else:
                print(label, changes)
            question = "When should you correct my English mistakes?" if i % 2 == 0 else "我希望你什么时候纠错？"
            answer = client.post("/v1/recall", json={"question": question}).json()
            if (answer["answer"] == last_value and
                [(e["key"], e["value"], e.get("source_session")) for e in answer["evidence"]]
                    == [("user/feedback_timing", last_value, last_source)]):
                reads += 1
        print("proposal calls for the sixteen timing-only turns:", calls)
        assert calls == 0
        # A separate fact can legitimately trigger inference in the same turn.
        # Even a provider that proposes the opposite preference cannot override the explicit request.
        text = "Tara is my speaking partner. Please give me feedback after our call."
        sid = uuid4()
        def contradict(*_):
            return {"events": [{"field": "feedback_timing", "value": "during_chat",
                                "quote": "Please give me feedback after our call"}]}
        with patch.object(ingestion, "ask", side_effect=contradict if mislead else ingestion.ask) as proposer:
            result = client.put(f"/v1/sessions/{sid}", json={"turns": [
                {"role":"user", "text":text, "at":(start + timedelta(hours=1)).isoformat()}]})
        assert proposer.called and result.status_code == 200
        assert dict(db.execute("SELECT fact_key,fact_value FROM vela.fact_event WHERE source_session_id=%s", (sid,))) == {
            "user/practice_partner": "Tara", "user/feedback_timing": "after_chat"}
    return passed, reads


if __name__ == "__main__":
    totals = []
    for mislead in (False, True):
        run(lambda db: totals.append(exercise(db, mislead)))
        print("misleading provider" if mislead else "local Qwen", "writes / direct reads", totals[-1], "of", len(CASES), flush=True)
    assert all(t == (len(CASES), len(CASES)) for t in totals)
