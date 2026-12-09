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
        for _ in range(2):
            assert first.delete(path + "/adapt").status_code == 200
        assert "adapt" not in {r["term"] for r in second.get(path).json()["items"]}
        assert first.put(path + "/123", json={}).status_code == 422
        assert first.get(path, headers={"Authorization": ""}).status_code == 401
        print("PASS: two clients, exam and custom entries, stable retries, paging, selection cap, deletion and auth")


if __name__ == "__main__":
    run(check)
