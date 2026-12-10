"""The two device views share committed receipts, without double-counting or storing dialogue."""
from datetime import datetime, timedelta, timezone
import os
from secrets import token_urlsafe
from uuid import uuid4

from fastapi.testclient import TestClient
from hybrid import ROOT, run
from memory.api import app


def check(db):
    token = token_urlsafe()
    os.environ.update(VELA_MEMORY_TOKEN=token, VELA_MODELS=str(ROOT / ".bench-env"))
    headers = {"Authorization": "Bearer " + token}
    noon = datetime.now(timezone.utc).replace(hour=12, minute=0, second=0, microsecond=0)
    yesterday = noon - timedelta(days=1)
    midnight = yesterday.replace(hour=16, minute=1)
    with TestClient(app, headers=headers) as phone, TestClient(app, headers=headers) as desktop:
        def end(at, n, seconds=None):
            path = "/v1/sessions/" + str(uuid4())
            body = {"turns": [{"role": "user", "at": at.isoformat(), "text": "Hi."} for _ in range(n)]}
            if seconds is not None:
                body["timing"] = {"duration_seconds": seconds, "finished_at": at.isoformat()}
            for _ in range(2):
                phone.put(path, json=body).raise_for_status()
            if seconds is not None:
                body["timing"]["duration_seconds"] += 1
                assert phone.put(path, json=body).status_code == 409
        end(yesterday, 1, 180)
        end(midnight, 1, 20)
        end(midnight, 2)
        page = desktop.get("/v1/episodes", params={"limit": 1}).json()
        saved = list(page["items"])
        while page["next"]:
            page = desktop.get("/v1/episodes", params={"limit": 1, **page["next"]}).json()
            saved.extend(page["items"])
        assert len({r["session_id"] for r in saved}) == len(saved) == 3
        assert sum(r["duration_seconds"] is None for r in saved) == 1
        assert sorted(r["user_turns"] for r in saved) == [1, 1, 2]
        assert "Hi." not in str(saved)
        def daily(zone):
            reply = desktop.get("/v1/progress/daily", params={"timezone":zone})
            reply.raise_for_status()
            assert len(reply.json()["items"]) == 7
            return reply.json()
        sh = daily("Asia/Shanghai")
        by_day = {r["day"]: r for r in sh["items"]}
        current = by_day[noon.date().isoformat()]
        assert (current["turns"], current["known_seconds"], current["untimed_calls"], current["floor_met"]) == (3,20,1,True)
        assert by_day[yesterday.date().isoformat()]["floor_met"] is True
        assert sh["confirmed_streak_days"] == 2
        utc = {r["day"]:r for r in daily("UTC")["items"]}
        assert utc[yesterday.date().isoformat()]["turns"] == 4
        end(noon - timedelta(days=3), 1)
        assert next(r for r in daily("UTC")["items"] if r["day"] == (noon-timedelta(days=3)).date().isoformat())["floor_met"] is None
        assert desktop.get("/v1/episodes", params={"before_id":str(uuid4())}).status_code == 422
        assert desktop.get("/v1/progress/daily", params={"timezone":"not/a_zone"}).status_code == 422
        assert desktop.get("/v1/episodes", headers={"Authorization":""}).status_code == 401
        assert desktop.get("/v1/progress/daily?timezone=UTC",headers={"Authorization":""}).status_code == 401
        print("PASS: two devices, duplicate hangups, tied cursors, old receipts, midnight, streak and partial timing")


if __name__ == "__main__":
    run(check)
