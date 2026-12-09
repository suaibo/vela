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
from memory.extraction import extract_updates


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


BY_ROLE = [
    ("role-explicit", "Nina", ["我是指我的口语搭档。", "应该叫 Nia。"], "Nia", "Bern"),
    ("role-confirm", "Marta", ["I meant my speaking partner.", "Mara.", "Yes."], "Mara", "Lund"),
    ("role-only", "Marta", ["我是指我的口语搭档。"], "Marta", "Lund"),
    ("role-bare", "Nina", ["我的语伴。", "Nia."], "Nina", "Bern"),
    ("role-hesitation", "Marta", ["I mean my practice partner.", "Mara.", "对，但我也不确定。"], "Marta", "Lund"),
    ("role-declined", "Nina", ["我的语伴。", "Nia.", "No."], "Nina", "Bern"),
    ("role-foreign", "Marta", ["我同学的口语搭档。", "Mara.", "对。"], "Marta", "Lund"),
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


def score_role(db, client, call, packet, case):
    row = exercise(db, client, call, packet, case)
    label, old, _, new, city = case
    prompts = call["prompts"]
    row["asked_for_name"] = (len(prompts) == 1 if label == "role-foreign" else
                             len(prompts) >= 2 and old in prompts[1] and "正确的名字" in prompts[1])
    actual = dict(db.execute("""SELECT DISTINCT ON (fact_key) fact_key, fact_value
                                FROM vela.fact_event ORDER BY fact_key,effective_at DESC"""))
    wanted = {"user/practice_partner": new, "marta/home_city": "Lund", "nina/home_city": "Bern"}
    if old != new:
        wanted[old.lower() + "/home_city"] = None
        wanted[new.lower() + "/home_city"] = city
    events = db.execute("SELECT count(*) FROM vela.fact_event").fetchone()[0]
    row["stored_correct"] = actual == wanted and events == (6 if old != new else 3)
    return row


def check_partner_proposals():
    for sentence, proposal, expected in [
        ("I mean my practice partner.", "my practice partner", None),
        ("I saw my speaking partner with Nina.", "Nina", None),
        ("My speaking partner is actually unknown.", "unknown", None),
        ("Actually my speaking partner is Sven.", "sven", "Sven"),
        ("Mira, my speaking partner, lives in Chengdu.", "Mira", "Mira"),
        ("我的语伴叫小林。", "小林", "小林"),
    ]:
        def propose(*_):
            return {"events": [{"field": "practice_partner", "value": proposal, "quote": sentence}]}
        updates = extract_updates([{"role": "user", "text": sentence}], "2026-01-02", propose)
        assert [value for _, field, value in updates if field == "practice_partner"] == (
            [expected] if expected else []), sentence


def main(output, without_city, by_role):
    if output.exists():
        raise FileExistsError(output)
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    rows = []
    with TestClient(app, headers={"Authorization": "Bearer " + token}) as client:
        cases = BY_ROLE if by_role else WITHOUT_CITY if without_city else CASES
        calls = []
        def prepare(db):
            calls.extend(conversation(client, case, without_city) for case in cases)
            assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone() == (0,)
            assert db.execute("SELECT count(*) FROM vela.session_receipt").fetchone() == (0,)
        run(prepare)
        packets = export_packets(calls, residence_requests=True)
        score = score_role if by_role else exercise
        for call, case in zip(calls, cases, strict=True):
            run(lambda db: rows.append(score(db, client, call, packets[call["id"]][0], case)))
    output.write_text(json.dumps(rows, indent=2, ensure_ascii=False) + "\n", encoding="utf8")
    print("correct in call / saved:", sum(r["preview_correct"] for r in rows),
          sum(r["saved_correct"] for r in rows), "of", len(rows))
    if by_role:
        check_partner_proposals()
        fields = ("asked_candidates", "asked_for_name", "preview_correct", "stored_correct", "saved_correct")
        for field in fields:
            print(field, sum(r[field] for r in rows), "/", len(rows))
        assert all(row[field] for row in rows for field in fields), "role-based name clarification failed"


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--without-city", action="store_true")
    group.add_argument("--by-role", action="store_true")
    args = parser.parse_args()
    main(args.output, args.without_city, args.by_role)
