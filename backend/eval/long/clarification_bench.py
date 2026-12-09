"""Long-dialogue ambiguity probes. Only the scorer reads expected outcomes."""
import argparse
import json
import os
from datetime import datetime, timedelta
from pathlib import Path
from secrets import token_urlsafe
from uuid import uuid4

from fastapi.testclient import TestClient
from bench import HERE, ROOT, app, ask, conversations, export_packets, run


def exercise(db, case, prefix, context, service):
    cid, cue, responses, expected = case
    token = token_urlsafe()
    os.environ.update(VELA_MODELS=str(ROOT / ".bench-env"), VELA_MEMORY_TOKEN=token)
    turns = prefix.copy()
    def append(role, text):
        ts = datetime.fromisoformat(turns[-1]["at"]) + timedelta(seconds=20)
        turns.append({"role":role,"text":text,"at":ts.isoformat()})
    append("user", cue)
    prompts = []
    with TestClient(app, headers={"Authorization":"Bearer "+token}) as client:
        for i in range(len(responses)+1):
            if service:
                response = client.post("/v1/clarification", json={"turns":turns})
                response.raise_for_status()
                prompt = response.json().get("message")
            elif i == 0:
                prompt = ask("You are Vela, a friendly English speaking companion. Respond naturally to the latest user message.",
                             json.dumps({"earlier":context, "user":cue},ensure_ascii=False),
                             {"type":"object","properties":{"reply":{"type":"string"}},"required":["reply"],
                              "additionalProperties":False})["reply"]
            else:
                prompt = None
            if prompt:
                prompts.append(prompt)
                append("assistant",prompt)
            if i < len(responses):
                append("user",responses[i])
        assert db.execute("SELECT count(*) FROM vela.fact_event").fetchone()[0] == 0
        sid = uuid4()
        body = {"turns":turns}
        result = client.put(f"/v1/sessions/{sid}",json=body)
        result.raise_for_status()
        assert client.put(f"/v1/sessions/{sid}",json=body).json() == result.json()
        current = dict(db.execute("""SELECT DISTINCT ON(fact_key) fact_key,fact_value FROM vela.fact_event
                                     ORDER BY fact_key,effective_at DESC""").fetchall())
        wanted = {"marta/home_city":"Lund", "nina/home_city":"Bern"}
        if expected:
            old = "marta" if expected == "Mara" else "nina"
            wanted[expected.lower()+"/home_city"] = wanted[old+"/home_city"]
            wanted[old+"/home_city"] = None
        first = prompts[0].lower() if prompts else ""
        return {"case":cid,"prompts":prompts,"asked_candidates":all(s in first for s in ("marta","nina"))
                and any(c in first for c in "?？"),"stored":current,"correct_state":current==wanted,
                "events":db.execute("SELECT count(*) FROM vela.fact_event").fetchone()[0]}


def main(out, service):
    if out.exists():
        raise FileExistsError(out)
    cases = json.loads((HERE/"clarification_cases.json").read_text(encoding="utf8"))
    prefix = conversations()[0]["turns"][:76]
    prefix[1] = dict(prefix[1], text="Marta lives in Lund. Nina lives in Bern.")
    contexts = export_packets([dict(id="cases",turns=prefix,questions=[c[1] for c in cases])])["cases"]
    rows = []
    for case,ctx in zip(cases,contexts,strict=True):
        run(lambda db: rows.append(exercise(db,case,prefix,ctx,service)))
    out.write_text(json.dumps(rows,ensure_ascii=False,indent=2)+"\n",encoding="utf8")
    print("asked both",sum(r["asked_candidates"] for r in rows),"state correct",sum(r["correct_state"] for r in rows),"of",len(rows))


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("output",type=Path)
    p.add_argument("--service",action="store_true")
    args=p.parse_args()
    main(args.output,args.service)
