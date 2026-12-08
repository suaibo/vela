"""Matched-reader rolling-summary ablation. Compress without seeing probes or labels."""
import json
from pathlib import Path
import sys
from time import perf_counter

from bench import HERE, ask, conversations, export_packets, norm, read_answer


def size(item):
    return len(json.dumps(item, ensure_ascii=False, separators=(",", ":")).encode())


def summarize(history):
    notes = []
    calls = 0
    for start in range(0, len(history), 22):
        block = [{"role": t["role"], "text": t["text"]} for t in history[start:start + 22]]
        notes = ask("Update the previous short notes for an ongoing bilingual conversation. Keep decisions, "
                    "who said what, explicit corrections, exact names and the details of topics parked for later. "
                    "Remove superseded claims. Do not guess. At most five English notes of 12 words each.",
                    json.dumps({"previous": notes, "new_turns": block}, ensure_ascii=False),
                    {"type":"object","properties":{"notes":{"type":"array","maxItems":5,"items":{"type":"string","maxLength":85}}},
                     "required":["notes"],"additionalProperties":False})["notes"]
        while size(notes) > 1750:
            notes.pop()
        calls += 1
    return notes, calls


def main(output):
    if output.exists():
        raise FileExistsError(output)
    calls = conversations()
    packets = export_packets(calls)
    rows = []
    for call in calls:
        working = packets[call["id"]]
        start = perf_counter()
        recent = working[0]["recent"]
        notes, count = summarize(call["turns"][:-len(recent)])
        row = dict(id=call["id"], updates=count, seconds=round(perf_counter()-start, 2), notes=notes, probes=[])
        for q, packet in zip(call["questions"][:2], working[:2]):
            probe = {}
            for strategy, extra in (("rolling", {}), ("paired_plus_rolling", {"earlier":packet["earlier"]})):
                ctx = {"notes":list(notes), **extra, "recent":recent}
                while size(ctx) > 6400 and ctx["notes"]:
                    ctx["notes"].pop()
                assert size(ctx) <= 6400
                probe[strategy] = dict(answer=read_answer(q, ctx), bytes=size(ctx), notes_used=len(ctx["notes"]))
            row["probes"].append(probe)
        rows.append(row)
    gold = json.loads((HERE / "answers.json").read_text(encoding="utf8"))
    for row in rows:
        for idx, probe in enumerate(row["probes"]):
            for strategy, item in probe.items():
                valid = {norm(x) for x in gold[row["id"]][idx]}
                item["correct"] = norm(item["answer"]) in valid
                notes_used = row["notes"][:item["notes_used"]]
                item["retained_in_summary"] = any(v in json.dumps(notes_used, ensure_ascii=False).casefold() for v in valid)
    output.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf8")
    print([(r["id"], [[p[s]["correct"] for p in r["probes"]] for s in ("rolling","paired_plus_rolling")]) for r in rows])


if __name__ == "__main__":
    main(Path(sys.argv[1]))
