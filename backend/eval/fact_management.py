"""Exercise the owner's read/edit/delete surface and its downstream retrieval effects."""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
from threading import Barrier
from uuid import uuid4

from fastapi.testclient import TestClient

from hybrid import ROOT, run
from memory.api import app
from memory.postgres import write_fact


def exercise(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    headers = {"Authorization": "Bearer " + token}
    with TestClient(app, headers=headers) as first, TestClient(app, headers=headers) as second:
        body = {"subject": "user", "field": "feedback_timing", "value": "after_chat"}
        idem = {"Idempotency-Key": str(uuid4())}
        def create(client):
            return client.post("/v1/facts", json=body, headers=idem)
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(create, (first, second)))
        assert sorted(r.status_code for r in results) == [200, 201]
        result = results[0]
        path = result.headers["Location"]
        assert first.get(path).json() == second.get(path).json() == result.json()
        assert result.json()["source"] == "owner" and "source_session" not in result.json()
        assert first.post("/v1/facts", json=body).status_code == 409
        assert first.post("/v1/facts", json=dict(body, value="during_chat"), headers=idem).status_code == 409
        assert first.post("/v1/facts", json=dict(body, field="custom_note")).status_code == 422
        invalid = first.post("/v1/facts", json=dict(body, value="private fixture"))
        assert invalid.json()["detail"]["reason"] == "invalid_fact_value" and "private fixture" not in invalid.text
        assert first.delete(path, headers={"If-Match": result.headers["ETag"]}).status_code == 204
        assert create(second).status_code == 410 and second.get(path).status_code == 404
        print("PASS: owner creation, two concurrent clients, validated fields and retry after erasure")
    at = datetime.now(timezone.utc) - timedelta(days=1)
    session = str(uuid4())
    body = {"turns": [{"role": "user", "text": "Mae lives in Lima. Mae is my speaking partner.",
                       "at": at.isoformat()}]}
    with TestClient(app, headers=headers) as client:
        assert client.get("/v1/facts", headers={"Authorization": ""}).status_code == 401
        assert client.put("/v1/sessions/" + session, json=body).json() == {"saved": 2}
        first = client.get("/v1/facts", params={"limit": 1}).json()
        last = client.get("/v1/facts", params={"limit": 1, "after": first["next"]}).json()
        assert not last["next"]
        facts = first["items"] + last["items"]
        assert len({f["key"] for f in facts}) == 2
        city = next(f for f in facts if f["key"] == "mae/home_city")
        path = "/v1/facts/" + city["version"]
        initial = client.get(path)
        assert initial.json()["source_session"] == session
        assert initial.headers["Cache-Control"] == "no-store"
        version = {"If-Match": initial.headers["ETag"]}
        assert client.delete(path).status_code == 428
        assert client.patch(path, json={"value": "Oslo"}, headers={"If-Match": '"old"'}).status_code == 412
        assert client.patch(path, headers=version, json={"value": "   "}).status_code == 422

        gate = Barrier(2)
        def edit(city):
            with TestClient(app, headers=headers) as device:
                gate.wait(timeout=10)
                return device.patch(path, headers=version, json={"value": city})

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(edit, ["Oslo", "Bern"]))
        assert sorted(r.status_code for r in results) == [200, 412]
        change = next(r for r in results if r.is_success)
        winner = change.json()["value"]
        assert change.json()["revises"] == city["version"] and change.json()["source"] == "owner"
        assert "source_session" not in change.json()
        updates = client.get(path + "/history", params={"limit": 1}).json()
        assert updates["items"] == [change.json()]
        old = client.get(path + "/history", params={"before": updates["next"]}).json()
        assert old["items"] == [city]
        for payload in [{"question": "我现在的口语搭档住哪儿？"},
                        {"question": "我现在的口语搭档住哪儿？", "current_residences": []}]:
            proof = client.post("/v1/recall", json=payload).json()
            assert proof["answer"] == winner and proof["evidence"][1]["source"] == "owner"
        matches = client.post("/v1/recall", json={"question": "Mae"}).json()["evidence"]
        assert any(e["value"] == winner and e["source"] == "owner" for e in matches)
        assert client.delete(path, headers=version).status_code == 412
        current_version = {"If-Match": change.headers["ETag"]}
        assert client.patch(path, headers=current_version, json={"value": winner}).headers["ETag"] == change.headers["ETag"]
        withdrawal = client.patch(path, headers=current_version, json={"value": None})
        assert withdrawal.json()["value"] is None
        assert city["key"] in {f["key"] for f in client.get("/v1/facts?include_withdrawn=true").json()["items"]}
        assert len(client.get(path + "/history").json()["items"]) == 3
        assert client.post("/v1/recall", json={"question": "我现在的口语搭档住哪儿？"}).json()["status"] == "unknown"
        assert client.delete(path, headers={"If-Match": withdrawal.headers["ETag"]}).status_code == 204
        assert client.get(path + "/history").status_code == 404
        assert client.put("/v1/sessions/" + session, json=body).json() == {"saved": 2}
        assert db.execute("SELECT fact_key FROM vela.fact_event").fetchall() == [("user/practice_partner",)]
        assert db.execute("SELECT count(*) FROM vela.fact_embedding").fetchone() == (1,)
        late = {"role": "user", "text": "Mae lives in Lima.", "at": (at + timedelta(hours=1)).isoformat()}
        assert client.put("/v1/sessions/" + str(uuid4()), json={"turns": [late]}).json() == {"saved": 0}
        for evidence in [[], [late]]:
            proof = client.post("/v1/recall", json={"question": "Where does Mae live?",
                                "current_residences": evidence}).json()
            assert proof["status"] == "unknown"
        late.update(text="Mae lives in Cork.", at=datetime.now(timezone.utc).isoformat())
        assert client.put("/v1/sessions/" + str(uuid4()), json={"turns": [late]}).json() == {"saved": 1}
        # A keyed learning fact must update its index and retire its old wording.
        expression = uuid4()
        write_fact(db, expression, uuid4(), "user", "used_expression", "call it a day", at, None)
        db.commit()
        learning = "/v1/facts/" + str(expression)
        edited = client.patch(learning, headers={"If-Match": f'"{expression}"'}, json={"value": "at ease"})
        assert edited.json()["key"] == "user/used_expression/at ease"
        assert client.get(learning).json()["value"] is None
        assert client.post("/v1/recall", json={"question": "我用过哪个表达？"}).json()["answer"] == "at ease"
    print("PASS: authorization, pagination, concurrent edits, provenance, history, withdrawal, erasure, keyed vocabulary")


if __name__ == "__main__":
    run(exercise)
