"""Independent paraphrase author sees only roles and slots; freeze before checking the writer."""
import argparse
from datetime import datetime, timedelta
import json
import os
from pathlib import Path
from secrets import token_urlsafe
from uuid import uuid4
from urllib.request import Request
from fastapi.testclient import TestClient

from bench import HERE, ROOT, conversations, export_packets, norm, read_answer, run
from memory.api import app, recall_at
from memory.inference import LOCAL

SLOTS = [("Marta", "Mara", "Lund", "Chinese with the three proper names in English"),
         ("Tobin", "Toby", "Bonn", "casual English"),
         ("Elise", "Elisa", "Tours", "a mixture of Mandarin and English")]


def author():
    rows = []
    for old, new, city, lang in SLOTS:
        prompt = (f"You previously told your friend that {old} lives in {city}. You got the name wrong. "
                  f"The person who lives there is {new}. Explain the mistake in one sentence to your friend. "
                  f"Use all three names, spelled exactly {old}, {new} and {city}. Language: {lang}.")
        if lang.startswith("Chinese"):
            prompt = (f"你正在发聊天消息。上次把住在 {city} 的朋友名字写成了 {old}，其实叫 {new}。"
                      f"用一句自然中文向对方纠正。地名和人名保留拉丁字母拼写。只输出你发的这条消息。")
        payload = dict(messages=[{"role":"user","content":prompt}], seed=31, temperature=.4, max_tokens=150)
        request = Request("http://127.0.0.1:56440/v1/chat/completions", data=json.dumps(payload).encode(),
                          headers={"Content-Type":"application/json"})
        with LOCAL.open(request, timeout=90) as resp:
            choice = json.load(resp)["choices"][0]
        if choice["finish_reason"] != "stop":
            raise ValueError("Incomplete paraphrase")
        rows.append(dict(old=old,new=new,city=city,turn=choice["message"]["content"].strip()))
    return rows


def replay(db, fixtures):
    calls = conversations()
    for call, fixture in zip(calls, fixtures, strict=True):
        turns = call["turns"]
        turns[1]["text"] = f"{fixture['old']} lives in {fixture['city']}."
        turns[77]["text"] = fixture["turn"]
        call["questions"] = [f"Where does {fixture[name]} live?" for name in ("old", "new")]
    packets = export_packets(calls)
    requests = export_packets(calls, residence_requests=True)
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    rows = []
    with TestClient(app, headers={"Authorization":"Bearer " + token}) as client:
        for call, fixture in zip(calls, fixtures, strict=True):
            turns = call["turns"]
            session = uuid4()
            before = db.execute("SELECT count(*) FROM vela.fact_event").fetchone()
            receipts = db.execute("SELECT count(*) FROM vela.session_receipt").fetchone()
            previews = []
            for body in requests[call["id"]]:
                res = client.post("/v1/recall", json=body)
                res.raise_for_status()
                previews.append(res.json())
            assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone() == before
            assert db.execute("SELECT count(*) FROM vela.session_receipt").fetchone() == receipts
            client.put(f"/v1/sessions/{session}", json={"turns":turns}).raise_for_status()
            at = datetime.fromisoformat(turns[-1]["at"])
            items = []
            for q,packet,gold,preview in zip(call["questions"], packets[call["id"]], fixture["expected_after"], previews, strict=True):
                live = read_answer(q, packet)
                after = recall_at(db, q, at)["answer"]
                assert preview["scope"] == "residence_lookup" and preview["answer"] == gold
                preview_read = read_answer(q, preview)
                items.append({"question": q, "prefix": recall_at(db, q, at - timedelta(seconds=25*30))["answer"],
                              "preview_answer":preview["answer"], "preview_read":preview_read,
                              "preview_read_correct":norm(preview_read)==norm(gold),
                              "working_answer": live, "working_correct":norm(live)==norm(gold),
                              "has_correction": any(t["text"] == fixture["turn"] for t in packet["earlier"]+packet["recent"]),
                              "stored_answer":after, "stored_correct":after == gold})
            rows.append(dict(id=call["id"], probes=items))
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["author","replay"])
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.output.exists():
        raise FileExistsError(args.output)
    if args.mode == "author":
        rows = author()
    else:
        rows = []
        fixtures = json.loads((HERE/"transfer-turns.json").read_text(encoding="utf8"))
        run(lambda db: rows.extend(replay(db, fixtures)))
    args.output.write_text(json.dumps(rows, ensure_ascii=False, indent=2)+"\n", encoding="utf8")
