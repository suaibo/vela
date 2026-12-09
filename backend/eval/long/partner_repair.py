"""Check both links of a partner lookup before and after saving a long call."""
import argparse
from datetime import datetime, timedelta
import json
import os
from pathlib import Path
from secrets import token_urlsafe
from uuid import uuid4

from fastapi.testclient import TestClient

from bench import HERE, ROOT, app, conversations, export_packets, run


QUESTION = "我现在的口语搭档住哪儿？"
CASES = [
    ("explicit", "Nina", ["Nina.", "Her name is Nia."], "Nia", "Bern"),
    ("ordinal", "Nina", ["我指的是第二个人，她叫 Nia。"], "Nia", "Bern"),
    ("bare-confirmed", "Marta", ["Marta.", "Mara.", "对。"], "Mara", "Lund"),
    ("bare-unconfirmed", "Marta", ["Marta.", "Mara."], "Marta", "Lund"),
    ("cancelled", "Nina", ["Nina.", "算了。"], "Nina", "Bern"),
    ("other-person", "Marta", ["Nina.", "Her name is Nia."], "Marta", "Lund"),
    ("already-mentioned", "Marta", ["Marta.", "Her name is Nina."], "Marta", "Lund"),
]


def conversation(client, case):
    label, partner, replies, _, _ = case
    turns = conversations()[0]["turns"][:76]
    turns[1] = dict(turns[1], text=f"Marta lives in Lund. Nina lives in Bern. {partner} is my speaking partner.")

    def add(role, text):
        at = datetime.fromisoformat(turns[-1]["at"]) + timedelta(seconds=15)
        turns.append(dict(role=role, text=text, at=at.isoformat()))

    for text in ["刚才那个名字说错了。", *replies]:
        add("user", text)
        response = client.post("/v1/clarification", json={"turns": turns})
        response.raise_for_status()
        prompt = response.json()["message"]
        if prompt:
            add("assistant", prompt)
    return dict(id=label, turns=turns, questions=[QUESTION])


def exercise(db, client, call, packet, case):
    _, original, _, expected, city = case

    def lookup(payload):
        response = client.post("/v1/recall", json=payload)
        response.raise_for_status()
        result = response.json()
        return [result["answer"], [[e["key"], e["value"]] for e in result["evidence"]]]

    before = lookup(packet)
    assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone()[0] == 0
    path = "/v1/sessions/" + str(uuid4())
    body = {"turns": call["turns"]}
    saved = client.put(path, json=body)
    saved.raise_for_status()
    assert client.put(path, json=body).json() == saved.json()
    after = lookup({"question": QUESTION})
    history = db.execute("SELECT partner,city FROM vela.partner_residence('user',%s)",
                         (call["turns"][1]["at"],)).fetchone()
    assert history == (original, "Lund" if original == "Marta" else "Bern")
    gold = [city, [["user/practice_partner", expected], [expected.lower() + "/home_city", city]]]
    return {"case": call["id"], "before_save": before, "after_save": after,
            "preview_correct": before == gold, "saved_correct": after == gold}


def main(output):
    if output.exists():
        raise FileExistsError(output)
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    rows = []
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        calls = [conversation(client, case) for case in CASES]
        packets = export_packets(calls, residence_requests=True)
        for call, case in zip(calls, CASES, strict=True):
            run(lambda db: rows.append(exercise(db, client, call, packets[call["id"]][0], case)))
    output.write_text(json.dumps(rows, indent=2, ensure_ascii=False) + "\n", encoding="utf8")
    print("correct in call / saved:", sum(r["preview_correct"] for r in rows),
          sum(r["saved_correct"] for r in rows), "of", len(rows))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    main(parser.parse_args().output)
