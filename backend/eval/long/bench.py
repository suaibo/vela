"""Freeze inputs before replay. Only the scorer opens answers.json."""
import argparse
import hashlib
import json
import os
from pathlib import Path
from secrets import token_urlsafe
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from fastapi.testclient import TestClient

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from hybrid import ROOT, run
from memory.api import app, recall_at
from memory.inference import ask


def conversations():
    data = json.loads((HERE / "dialogues.json").read_text(encoding="utf8"))
    calls = []
    for day, call in enumerate(data["calls"]):
        start = datetime(2026, 1, 1, tzinfo=timezone.utc) + timedelta(days=day)
        turns = []
        for part in call["parts"]:
            for pair in (data["blocks"][part] if isinstance(part, str) else [part]):
                for role, text in zip(("assistant", "user"), pair, strict=True):
                    at = start + timedelta(seconds=len(turns) * 25)
                    turns.append(dict(role=role, text=text, at=at.isoformat()))
        calls.append(dict(id=call["id"], questions=call["questions"], turns=turns))
    return calls


def read_answer(question, packet):
    return ask("Answer from the supplied conversation excerpts only. Return just a short English noun phrase "
               "or unknown. Use the user's final choice, not a suggestion for another topic.",
               json.dumps(dict(excerpts=packet, question=question), ensure_ascii=False),
               {"type":"object", "properties":{"answer":{"type":"string"}}, "required":["answer"],
                "additionalProperties":False})["answer"]


def norm(s):
    return " ".join(s.casefold().split()).strip(" .。!?？")


def collect(db, calls, packets):
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    rows = []
    with TestClient(app, headers={"Authorization":"Bearer " + token}) as client:
        for call in calls:
            turns = call["turns"]
            sid = uuid4()
            client.put(f"/v1/sessions/{sid}", json={"turns": turns}).raise_for_status()
            at = datetime.fromisoformat(turns[-1]["at"])
            row = {"id": call["id"], "turns": len(turns), "topics": [], "facts": []}
            for i, q in enumerate(call["questions"]):
                if i < 2:
                    packet = packets[call["id"]][i]
                    row["topics"].append({"answer": read_answer(q, packet), "earlier": packet["earlier"],
                                          "context_bytes": len(json.dumps(packet, ensure_ascii=False,
                                                                          separators=(",", ":")).encode())})
                else:
                    before = recall_at(db, q, datetime.fromisoformat(turns[3]["at"]))
                    result = recall_at(db, q, at)
                    row["facts"].append({"before": before["answer"], "after": result["answer"],
                                         "evidence": [[e["key"], e["value"]] for e in result["evidence"]]})
            rows.append(row)
    return rows


def score(rows, packets):
    labels = json.loads((HERE / "answers.json").read_text(encoding="utf8"))
    for row in rows:
        gold = labels[row["id"]]
        for i, topic in enumerate(row["topics"]):
            context = json.dumps(packets[row["id"]][i], ensure_ascii=False).casefold()
            topic["grounded"] = any(norm(s) in context for s in gold[i])
            topic["correct"] = topic["grounded"] and norm(topic["answer"]) in map(norm, gold[i])
        for item, answers in zip(row["facts"], gold[2:], strict=True):
            item["correct"] = item["after"] in answers
    return rows


def export_packets(calls, *, residence_requests=False):
    with tempfile.TemporaryDirectory() as tmp:
        source, dest = Path(tmp, "calls.json"), Path(tmp, "packets.json")
        source.write_text(json.dumps(calls), encoding="utf8")
        subprocess.run([shutil.which("flutter.bat") or "flutter", "test", "--no-pub", "--reporter", "expanded",
                        "backend/eval/long/packets_test.dart"], cwd=ROOT,
                       env=dict(os.environ, VELA_LONG_INPUT=str(source), VELA_LONG_PACKETS=str(dest),
                                VELA_LONG_REQUESTS=str(int(residence_requests))), check=True)
        return json.loads(dest.read_text(encoding="utf8"))


def main(output):
    if output.exists():
        raise FileExistsError(output)
    calls = conversations()
    packets = export_packets(calls)
    rows = []
    run(lambda db: rows.extend(collect(db, calls, packets)))
    report = {"corpus_sha256": hashlib.sha256((HERE / "dialogues.json").read_bytes()).hexdigest(),
              "results":score(rows, packets)}
    output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf8")
    for row in rows:
        print(row["id"], "topic answers", [i["correct"] for i in row["topics"]],
              "topic evidence", [i["grounded"] for i in row["topics"]], "facts", [i["correct"] for i in row["facts"]])


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    main(parser.parse_args().output)
