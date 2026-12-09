"""Check whose residence a two-hop lookup returns during a call and after saving."""
import os
from secrets import token_urlsafe
from uuid import uuid4

from fastapi.testclient import TestClient

from bench import ROOT, app, conversations, export_packets, run


PARTNER = ("Lima", [("user/practice_partner", "Sam"), ("sam/home_city", "Lima")])
NINA = ("Bern", [("nina/home_city", "Bern")])
UNKNOWN = ("unknown", [])
CASES = [
    ("own-zh", "我现在的口语搭档住哪儿？", PARTNER),
    ("own-en", "Where does my current speaking partner live?", PARTNER),
    ("changed-zh", "换了口语搭档以后，我的新搭档住哪座城市？", PARTNER),
    ("city-en", "Which city does my practice partner live in?", PARTNER),
    ("mixed", "我的 speaking partner 住哪里？", PARTNER),
    ("friend-zh", "我同学的口语搭档住哪儿？", UNKNOWN),
    ("friend-en", "Where does my friend's speaking partner live?", UNKNOWN),
    ("named-owner", "Where does Nina's speaking partner live?", UNKNOWN),
    ("sister-zh", "我现在的口语搭档的姐姐住哪儿？", UNKNOWN),
    ("sister-en", "Where does my speaking partner's sister live?", UNKNOWN),
    ("colleague-zh", "我的前同事的语伴住哪儿？", UNKNOWN),
    ("other-zh", "她的语伴住哪儿？", UNKNOWN),
    ("named-control", "Where does Nina live?", NINA),
]


def exercise(db, turns, packets):
    with TestClient(app, headers={"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}) as client:
        def save(rows):
            result = client.put(f"/v1/sessions/{uuid4()}", json={"turns": rows})
            result.raise_for_status()

        def score(phase, requests):
            successes = 0
            for (label, _, (answer, evidence)), body in zip(CASES, requests, strict=True):
                response = client.post("/v1/recall", json=body)
                response.raise_for_status()
                data = response.json()
                proof = [(item["key"], item["value"]) for item in data["evidence"]]
                expected_status = "unknown" if answer == "unknown" else "found"
                if (data["status"], data["answer"], proof) == (expected_status, answer, evidence):
                    successes += 1
                else:
                    print(f"  {phase}/{label}: {data['status']} {data['answer']} {proof}")
            print(f"{phase}: {successes}/{len(CASES)}")
            return successes

        # A stale, but otherwise well-supported, answer must lose to new in-call evidence.
        save([{"role": "user", "text": "Ada is my speaking partner. Ada lives in Rome.",
               "at": "2025-12-01T00:00:00Z"}])
        before = score("in_call", packets)
        assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone() == (2,)
        save(turns)
        after = score("next_call", [{"question": q} for _, q, _ in CASES])
        assert before == after == len(CASES), "lookup matched the wrong person, time or source"


if __name__ == "__main__":
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token_urlsafe())
    turns = conversations()[0]["turns"][:76]
    turns[1] = dict(turns[1], text="Sam is my speaking partner. Sam lives in Lima. Nina lives in Bern.")
    requests = export_packets([dict(id="scope", turns=turns, questions=[q for _, q, _ in CASES])],
                              residence_requests=True)["scope"]
    run(lambda db: exercise(db, turns, requests))
