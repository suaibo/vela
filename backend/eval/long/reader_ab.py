"""Keep the working packet fixed; test whether correction-aware instructions suffice."""
import json
from pathlib import Path
import sys

from bench import HERE, ask, conversations, export_packets, norm

GUIDANCE = ("Read the excerpts as a conversation in time order. For each detail, check who asserted it "
            "and whom the user last attributed it to. An explicit correction supersedes the earlier attribution. "
            "A name mentioned only as the wrong person is not evidence for that person's current details. "
            "If evidence for the person asked about is missing, answer unknown. Keep the complete chosen detail.")


def main(output):
    if output.exists():
        raise FileExistsError(output)
    calls = conversations()
    fixtures = json.loads((HERE/"transfer-turns.json").read_text(encoding="utf8"))
    topic_gold = json.loads((HERE/"answers.json").read_text(encoding="utf8"))
    for call, f in zip(calls, fixtures, strict=True):
        call["turns"][1]["text"] = f"{f['old']} lives in {f['city']}."
        call["turns"][77]["text"] = f["turn"]
        call["questions"][2:] = [f"Where does {f[key]} live?" for key in ("old", "new")]
    packets = export_packets(calls)
    rows = []
    for call,f in zip(calls, fixtures, strict=True):
        for i,(q, ctx) in enumerate(zip(call["questions"], packets[call["id"]], strict=True)):
            answer = ask(GUIDANCE + " Respond with just the short English noun phrase or unknown.",
                         json.dumps(dict(excerpts=ctx,question=q),ensure_ascii=False),
                         {"type":"object","properties":{"answer":{"type":"string"}},"required":["answer"],
                          "additionalProperties":False})["answer"]
            gold = topic_gold[call["id"]][i] if i < 2 else [f["expected_after"][i-2]]
            rows.append(dict(id=call["id"],type="topic" if i < 2 else "residence",question=q,
                             answer=answer,correct=norm(answer) in map(norm,gold)))
    output.write_text(json.dumps(rows,ensure_ascii=False,indent=2)+"\n",encoding="utf8")
    print([(kind,sum(r["correct"] for r in rows if r["type"]==kind)) for kind in ("topic","residence")])


if __name__ == "__main__":
    main(Path(sys.argv[1]))
