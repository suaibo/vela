"""Exercise the authenticated, packaged kaoyan catalog without network access."""
import os
from secrets import token_urlsafe
import sys
from pathlib import Path

from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from memory.api import app


def check():
    os.environ["VELA_MEMORY_TOKEN"] = token_urlsafe()
    with TestClient(app) as client:
        path = "/v1/vocab/catalog"
        assert client.get(path).status_code == 401
        client.headers["Authorization"] = "Bearer " + os.environ["VELA_MEMORY_TOKEN"]
        first = client.get(path, params={"limit": 100}).json()
        assert first["total"] == 4801 and first["next_offset"] == 100
        words = set()
        for offset in range(0, first["total"], 100):
            page = client.get(path, params={"offset": offset, "limit": 100}).json()
            words.update(item["word"].casefold() for item in page["items"])
        assert page["next_offset"] is None and len(words) == 4801
        assert client.get(path, params={"q": "SUSTAIN"}).json()["items"][0]["word"] == "sustain"
        assert any(r["word"] == "adapt" for r in client.get(path, params={"q": "使适应"}).json()["items"])
        assert client.get(path, params={"q": "xyzxyzxyz"}).json()["total"] == 0
        assert client.get(path, params={"limit": 101}).status_code == 422
        print("PASS: 4801 distinct tagged entries, exact priority, Chinese search, pagination, owner access")


if __name__ == "__main__":
    check()
