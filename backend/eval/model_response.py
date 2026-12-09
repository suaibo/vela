"""Exercise the real extraction transport and database with a scripted loopback model."""
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from secrets import token_urlsafe
from threading import Thread
from unittest.mock import patch
from uuid import uuid4

from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory import inference
from memory.api import app
from memory.extraction import proposed_events


def completion(content, reason="stop"):
    return {"choices": [{"finish_reason": reason, "message": {"content": content}}]}


class ModelHandler(BaseHTTPRequestHandler):
    def do_POST(self):
        self.rfile.read(int(self.headers["Content-Length"]))
        status, body = self.server.reply
        if status is None:
            self.close_connection = True
            return
        payload = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, *_):
        pass


def exercise(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    start = datetime.now(timezone.utc) - timedelta(days=1)
    invented = {"field": "practice_partner", "value": "Tara", "quote": "Tara is my speaking partner"}
    cases = [
        ("valid", 200, completion('{"events":[]}'), 200, False),
        ("length", 200, completion("", "length"), 200, True),
        ("filter", 200, completion("", "content_filter"), 200, True),
        ("malformed-content", 200, completion('{"events":'), 200, True),
        ("wrong-collection", 200, completion('{"events":"none"}'), 200, True),
        ("mixed-item-types", 200, completion(json.dumps({"events": [invented, dict(invented, quote=3)]})), 200, True),
        ("extra-field", 200, completion(json.dumps({"events": [dict(invented, confidence=1)]})), 200, True),
        ("unsupported-field", 200, completion('{"events":[{"field":"mood","value":"good","quote":"good"}]}'), 200, True),
        ("bad-envelope", 200, b"no model response", 502, False),
        ("no-choice", 200, {"choices": []}, 502, False),
        ("no-message", 200, {"choices": [{"finish_reason": "stop"}]}, 502, False),
        ("unknown-finish", 200, completion("", "upstream-diagnostic-canary"), 502, False),
        ("offline", 503, b"upstream-diagnostic-canary", 503, False),
        ("disconnected-before-headers", None, None, 503, False),
    ]
    results = []
    with ThreadingHTTPServer(("127.0.0.1", 0), ModelHandler) as server:
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            with patch.object(inference, "MODEL_URL", f"http://127.0.0.1:{server.server_port}"), TestClient(
                    app, headers={"Authorization": "Bearer " + token}, raise_server_exceptions=False) as client:
                for i, (label, code, reply, expected, partial) in enumerate(cases):
                    server.reply = code, reply
                    first = start + timedelta(minutes=i)
                    sid = uuid4()
                    path = f"/v1/sessions/{sid}"
                    body = {"turns": [
                        {"role":"user", "text":"Nina lives in York.", "at":first.isoformat()},
                        {"role":"user", "text":"Tara is my speaking partner. Tara lives in Cork. The feedback sounded clear.",
                         "at":(first + timedelta(seconds=1)).isoformat()},
                    ]}
                    result = client.put(path, json=body)
                    stored = dict(db.execute("SELECT fact_key,fact_value FROM vela.fact_event WHERE source_session_id=%s", (sid,)))
                    receipt = client.get(path + "/receipt")
                    ok = result.status_code == expected and "upstream-diagnostic-canary" not in result.text
                    if expected == 200:
                        wanted = {"saved": 3}
                        if partial:
                            wanted.update(limited_turns=1, limited_turn_indices=[1])
                        ok = (ok and stored == {"nina/home_city":"York", "tara/home_city":"Cork", "user/practice_partner":"Tara"}
                              and receipt.status_code == 200 and receipt.json() == result.json() == wanted
                              and client.put(path, json=body).json() == wanted)
                    else:
                        ok = ok and stored == {} and receipt.status_code == 404
                        server.reply = 200, completion('{"events":[]}')
                        recovered = client.put(path, json=body)
                        ok = (ok and recovered.status_code == 200 and recovered.json() == {"saved": 3}
                              and client.get(path + "/receipt").json() == recovered.json())
                    print(label, "HTTP", result.status_code, "stored", len(stored), ok)
                    results.append(ok)
        finally:
            server.shutdown()
            thread.join()
    print(f"{sum(results)}/{len(cases)} model response cases")
    assert all(results), "model output or infrastructure failure crossed the session boundary"

    # A malformed batch cannot discard a usable, separate batch in the same long turn.
    proposals = iter([{"events": [invented]}, {"events": "invalid"}])
    clause = "speaking partner " + ("a" * 1200) + "."
    events, partial = proposed_events([clause + clause], "2026-01-02", set(), lambda *_: next(proposals))
    assert partial and events == [invented] and next(proposals, None) is None


if __name__ == "__main__":
    run(exercise)
