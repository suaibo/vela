"""Exercise one shared study list through two authenticated API clients and PostgreSQL."""
import os
from secrets import token_urlsafe

from fastapi.testclient import TestClient

from hybrid import run
from memory.api import app


def check(db):
    os.environ["VELA_MEMORY_TOKEN"] = token_urlsafe()
    headers = {"Authorization": "Bearer " + os.environ["VELA_MEMORY_TOKEN"]}
    path = "/v1/vocab/targets"
    with TestClient(app, headers=headers) as first, TestClient(app, headers=headers) as second:
        for word in ("sustain", "adapt", "address", "sleep on it"):
            saved = first.put(f"{path}/{word}", json={})
            saved.raise_for_status()
        assert saved.json()["source"] == "custom"
        original = second.put(path + "/SUSTAIN", json={}).json()
        assert original["source"] == "kaoyan" and "支持" in original["meaning_zh"]
        assert first.put(path + "/sustain", json={}).json() == original
        assert second.get("/v1/vocab/plan").json()["items"][0]["term"] == "sleep on it"
        assert len(second.get("/v1/vocab/plan").json()["items"]) == 3
        # Changing the learner's own rating also changes updated_at. That edit
        # must not promote a familiar entry over an equally recent study word.
        first.put(path + "/sleep on it", json={"self_status": "naturalized"}).raise_for_status()

        def planned():
            return {row["term"] for row in second.get("/v1/vocab/plan").json()["items"]}

        assert planned() == {"address", "adapt", "sustain"}, planned()
        assert second.get(path, params={"q": "sleep on it"}).json()["items"][0]["selected"]
        first.put(path + "/sustain", json={"selected": False}).raise_for_status()
        assert planned() == {"address", "adapt", "sleep on it"}
        first.put(path + "/sustain", json={}).raise_for_status()
        first.put(path + "/sleep on it", json={"self_status": "queued"}).raise_for_status()
        assert "sleep on it" in planned()
        assert first.put(path + "/sleep on it", json={"selected": False}).status_code == 200
        assert {r["term"] for r in second.get("/v1/vocab/plan").json()["items"]} == {"address","adapt","sustain"}
        stock = next(r for r in second.get("/v1/vocab/plan").json()["items"] if r["term"] == "sustain")
        assert stock["chat_gloss_zh"] == "" and stock["meaning_zh"] == original["meaning_zh"]
        for term, hint in (("sustain", "维持某种速度"), ("sleep on it", "睡一觉再决定")):
            first.put(f"{path}/{term}", json={"meaning_zh": hint}).raise_for_status()
            selected = next(r for r in second.get("/v1/vocab/plan").json()["items"] if r["term"] == term)
            assert selected["chat_gloss_zh"] == selected["meaning_zh"] == hint
        first_page = second.get(path, params={"limit": 2}).json()
        last_page = second.get(path, params={"limit": 2, "after": first_page["next"]}).json()
        assert {r["term"] for r in first_page["items"] + last_page["items"]} == {"address","adapt","sustain","sleep on it"}
        for word, chosen in (("book", False), ("put off", True)):
            first.put(path + "/" + word, json={"selected": chosen, "meaning_zh": "推迟" if chosen else "书",
                                               "self_status": "spokenInChat"}).raise_for_status()
        for query in ("Put", "推迟"):
            filtered = second.get(path, params={"q": query, "selected": True, "self_status": "spokenInChat"}).json()
            assert [r["term"] for r in filtered["items"]] == ["put off"] and filtered["next"] is None
        assert second.get(path, params={"q": "%"}).json()["items"] == []
        for i, term in enumerate(("adapt", "address")):
            page = second.get(path, params={"q": "ad", "limit": 1, "after": "" if i == 0 else "adapt"}).json()
            assert [r["term"] for r in page["items"]] == [term]
            assert page["next"] == (term if i == 0 else None)
        assert second.get(path, params={"self_status":"invalid"}).status_code == 422
        assert [r["term"] for r in second.get(path, params={"selected":False}).json()["items"]] == ["book"]
        for _ in range(2):
            assert first.delete(path + "/adapt").status_code == 200
        assert "adapt" not in {r["term"] for r in second.get(path).json()["items"]}
        assert first.put(path + "/123", json={}).status_code == 422
        assert first.get(path, headers={"Authorization": ""}).status_code == 401
        print("PASS: two clients, exam and custom entries, stable retries, paging, selection cap, deletion and auth")


if __name__ == "__main__":
    run(check)
