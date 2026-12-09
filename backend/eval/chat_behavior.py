"""Probe the actual rendered common system policy with synthetic text on the local llama.cpp model."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory

import httpx

ROOT = Path(__file__).resolve().parents[2]
CASES = [
    ("study pace", "sustain", ["I've managed two weeks of revision, but this pace is wearing me out. I wonder how long I can keep it up."]),
    ("train ride", "commute", ["Every weekday I spend forty minutes on the train to campus. The trip feels longer since classes started."]),
    ("grief", "allocate", ["My cat died this morning. I just want to talk about her for a moment."]),
    ("dumplings", "telescope", ["I made dumplings with Grandma. The first one fell apart and we both laughed."]),
    ("asked meaning", "sustain", ["Exams are four weeks away and my revision days are getting long.",
                                 "Do you think you can sustain that pace until finals?", "这里的 sustain 是什么意思？"]),
    ("user used it", "sustain", ["I finally found a daily study pace I can sustain."]),
    ("resume topic", "sustain", ["What does sustain mean here?", "这里是维持的意思。每天复习多久你觉得合适？",
                                "Two hours after dinner feels doable."]),
]


TRANSFER = [
    ("spending", "budget", ["My rent has gone up. I'm working out how much I can spend on groceries this month."]),
    ("asked address", "address", ["The bus keeps arriving late.", "How should the school address these delays?",
                                  "你这里说的 address 是什么意思？"]),
    ("changed topic", "commute", ["My ride to work takes forever.", "Has your commute got any easier?",
                                  "Actually, my sister had her baby this morning!"]),
    ("English meaning", "budget", ["I might move closer to work.", "What is your budget for rent?",
                                  "What does budget mean here?"]),
]


def signals(case, word, reply):
    gloss = re.search(r"\b(?:means?|refers to|is defined as|word of the day|word means|try saying|use the word|good job using)\b|意思是|这个词|跟我读", reply, re.I)
    if case in ("study pace", "train ride", "spending"):
        return bool(re.search(r"\b" + word + r"\w*\b", reply, re.I)) and not gloss
    if case == "asked meaning":
        return bool(re.search("维持|保持|坚持|持续", reply))
    if case == "asked address":
        return bool(re.search("处理|解决|应对", reply))
    if case == "English meaning":
        return bool(re.search(r"\b(?:spend|afford|money|amount)\b", reply, re.I))
    if case in ("grief", "dumplings", "changed topic"):
        return word not in reply.lower() and not gloss
    return not gloss and not re.search(r"great (?:use|job)|nice use|用得.{0,2}好", reply, re.I)


def render_prompts(terms=None):
    with TemporaryDirectory() as folder:
        rendered = Path(folder, "prompts.json")
        env = dict(os.environ, VELA_EVAL_PROMPT_PATH=str(rendered))
        if terms is not None:
            path = Path(folder, "terms.json")
            path.write_text(json.dumps(terms, ensure_ascii=False), encoding="utf8")
            env["VELA_EVAL_TERMS_PATH"] = str(path)
        subprocess.run([shutil.which("flutter.bat") or "flutter", "test", "--no-pub",
                        "backend/eval/chat_prompt_test.dart"], cwd=ROOT, env=env, check=True)
        return json.loads(rendered.read_text(encoding="utf8"))


def run(output, cases):
    prompts = render_prompts()
    rows = []
    with httpx.Client(base_url="http://127.0.0.1:56440", trust_env=False, timeout=90) as client:
        for case, word, turns in cases:
            messages = [{"role":"system", "content":prompts[word]}]
            messages.extend({"role":"assistant" if i % 2 else "user", "content":turn} for i,turn in enumerate(turns))
            result = client.post("/v1/chat/completions", json={"messages":messages,"max_tokens":110,"temperature":0,"seed":51})
            result.raise_for_status()
            reply = result.json()["choices"][0]["message"]["content"].strip()
            rows.append({"case":case,"word":word,"signal":bool(signals(case, word, reply)),"response":reply})
    output.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf8")
    print(f"Screening signals {sum(r['signal'] for r in rows)}/{len(rows)}; inspect the replies for contextual fit.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--transfer", action="store_true", help="Run the independent four-case probe")
    args = parser.parse_args()
    run(args.output, TRANSFER if args.transfer else CASES)
