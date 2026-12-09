"""Check the review queue, explicit feedback and competing devices against PostgreSQL."""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
from uuid import uuid4

from fastapi.testclient import TestClient
from hybrid import ROOT, run
from memory.api import app


def check(db):
    os.environ.update(VELA_MEMORY_TOKEN=token_urlsafe(), VELA_MODELS=str(ROOT / ".bench-env"))
    headers = {"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}
    with TestClient(app, headers=headers) as api:
        base = "/v1/vocab/targets/"
        for term in ("adapt","sustain"):
            api.put(base + term, json={}).raise_for_status()
        at = datetime.now(timezone.utc).isoformat()
        api.put("/v1/sessions/" + str(uuid4()), json={
            "practice_terms":["sustain"], "turns":[{"role":"user","text":"What does sustain mean?","at":at}]
        }).raise_for_status()
        def queue():
            return api.get("/v1/vocab/review").json()["items"]

        assert [(r["term"], r["reason"]) for r in queue()] == [("sustain","asked_meaning"), ("adapt","new")]
        review = base + "sustain/reviews/"
        first = str(uuid4())
        rating = {"rating":"again"}
        def send(_):
            with TestClient(app, headers=headers) as device:
                reply = device.put(review + first, json=rating)
                reply.raise_for_status()
                return reply.json()
        with ThreadPoolExecutor(max_workers=3) as pool:
            replies = list(pool.map(send, range(3)))
        assert replies[0] == replies[1] == replies[2]
        def interval(row):
            return datetime.fromisoformat(row["due_at"]) - datetime.fromisoformat(row["reviewed_at"])
        assert interval(replies[0]) == timedelta(minutes=10)
        assert [r["term"] for r in queue()] == ["adapt"]
        assert api.put(review + first, json={"rating":"recalled"}).status_code == 409
        assert api.put(review + str(uuid4()), json={"rating":"recalled"}).status_code == 409
        assert db.execute("SELECT count(*) FROM vela.vocab_review").fetchone() == (1,)
        db.execute("UPDATE vela.vocab_review SET reviewed_at=now()-interval '11 min',due_at=now()-interval '1 min'")
        db.commit()
        due = queue()[0]
        assert (due["term"], due["reason"], due["last_review_id"]) == ("sustain","due",first)
        previous = first
        for days in (1,3,7,14,30,30):
            current = str(uuid4())
            reply = api.put(review + current, json={"rating":"recalled","previous_review":previous})
            reply.raise_for_status()
            assert interval(reply.json()) == timedelta(days=days)
            previous = current
        reset = api.put(review + str(uuid4()), json={"rating":"again","previous_review":previous}).json()
        assert reset["step"] == 0 and interval(reset) == timedelta(minutes=10)
        assert api.get("/v1/vocab/review", headers={"Authorization":""}).status_code == 401
        assert api.put(base + "other/reviews/" + str(uuid4()), json=rating).status_code == 404
        api.delete(base + "sustain").raise_for_status()
        assert db.execute("SELECT count(*) FROM vela.vocab_review").fetchone() == (0,)
        print("PASS: question priority, due sorting, retry and competing clients, explicit intervals, lapse and removal")


if __name__ == "__main__":
    run(check)
