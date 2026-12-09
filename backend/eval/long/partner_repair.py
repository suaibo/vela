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

WITHOUT_CITY = [
    ("name-only-explicit", "Marta", ["Marta.", "Her name is Mara."], "Mara", None),
    ("name-only-confirmed", "Marta", ["Marta.", "Mara.", "对。"], "Mara", None),
    ("name-only-unconfirmed", "Marta", ["Marta.", "Mara."], "Marta", None),
    ("name-only-cancelled", "Marta", ["Marta.", "算了。"], "Marta", None),
    ("name-only-collision", "Marta", ["Marta.", "Her name is Nina."], "Marta", None),
]


def conversation(client, case, without_city=False):
    label, partner, replies, _, _ = case
    turns = conversations()[0]["turns"][:76]
    intro = "Nina lives in Bern." if without_city else "Marta lives in Lund. Nina lives in Bern."
    turns[1] = dict(turns[1], text=f"{intro} {partner} is my speaking partner.")

    def add(role, text):
        at = datetime.fromisoformat(turns[-1]["at"]) + timedelta(seconds=15)
        turns.append(dict(role=role, text=text, at=at.isoformat()))

    prompts = []
    for text in ["刚才那个名字说错了。", *replies]:
        add("user", text)
        response = client.post("/v1/clarification", json={"turns": turns})
        response.raise_for_status()
        prompt = response.json()["message"]
        if prompt:
            prompts.append(prompt)
            add("assistant", prompt)
    return dict(id=label, turns=turns, questions=[QUESTION], prompts=prompts)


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
    assert history == (original, ("Lund" if original == "Marta" else "Bern") if city else None)
    evidence = [["user/practice_partner", expected]]
    if city:
        evidence.append([expected.lower() + "/home_city", city])
    else:
        assert db.execute("SELECT fact_key,fact_value FROM vela.fact_event WHERE fact_key LIKE '%/home_city'").fetchall() == [
            ("nina/home_city", "Bern")]
    gold = [city or "unknown", evidence]
    first = next(iter(call["prompts"]), "")
    return {"case": call["id"], "before_save": before, "after_save": after,
            "asked_candidates": "Marta" in first and "Nina" in first and "？" in first,
            "preview_correct": before == gold, "saved_correct": after == gold}


def main(output, without_city):
    if output.exists():
        raise FileExistsError(output)
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    rows = []
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        cases = WITHOUT_CITY if without_city else CASES
        calls = []
        def prepare(db):
            calls.extend(conversation(client, case, without_city) for case in cases)
            assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone() == (0,)
            assert db.execute("SELECT count(*) FROM vela.session_receipt").fetchone() == (0,)
        run(prepare)
        packets = export_packets(calls, residence_requests=True)
        for call, case in zip(calls, cases, strict=True):
            run(lambda db: rows.append(exercise(db, client, call, packets[call["id"]][0], case)))
    output.write_text(json.dumps(rows, indent=2, ensure_ascii=False) + "\n", encoding="utf8")
    print("correct in call / saved:", sum(r["preview_correct"] for r in rows),
          sum(r["saved_correct"] for r in rows), "of", len(rows))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("--without-city", action="store_true")
    args = parser.parse_args()
    main(args.output, args.without_city)
