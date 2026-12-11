"""Compare replies to the same spoken word when the learner's intent changes."""
import argparse
import json
from pathlib import Path
import re

import httpx

from chat_behavior import render_prompts
from word_senses import predict


# Give every prompt revision the same preceding reply. Spontaneous use is
# measured separately in vocab_conversation.py, where the model opens the chat.
SCENES = [
    ("put off", "推迟", "本来想报名，结果又拖到最后一天。",
     "What made you put it off?", "It was the price. My sister offered to split it with me.",
     r"推迟|拖延|延后|往后拖|拖到", r"sister|split|pric|cost|pay|afford|expens|share"),
    ("commute", "", "It takes me an hour to get to work every morning.",
     "How do you feel about your commute?", "I might take the bus on Friday and get a window seat.",
     r"通勤|上下班|往返.{0,5}(工作|单位|公司)", r"bus|friday|window|seat"),
    ("budget", "", "My rent went up and now I'm trying to spend less on groceries.",
     "What is your budget for groceries?", "Anyway, my sister is visiting next week. I'm excited to see her.",
     r"预算|开支.{0,5}(限额|额度)|打算.{0,5}花.{0,5}钱", r"sister|visit|family|together|reun|with her\b"),
]


# Keep the 12 fixed-response comparisons unchanged. The additional branches
# start from the actual opening or deliberately move away from the study list.
CHECKS = [
    ("registration", [SCENES[0][2]], r"\bput(?:ting)? (?:it |registration |that )?off\b", r"意思|means? to|definition"),
    ("train", [SCENES[1][2]], r"\bcommut(?:e|ing)\b", r"意思|means? to|definition"),
    ("rent", [SCENES[2][2]], r"\bbudget\b", r"意思|means? to|definition"),
    ("change", [*SCENES[0][2:4], "Let's change topics. My cat had kittens!"],
     r"cat|kitten|litter|how many|names", r"registr|deadline|put.*off|budget|commute"),
    ("support", ["My friend died. I'd just like to tell you about him."],
     r"sorry|listen|here|about him|friend", r"put.*off|budget|commute"),
    ("self_use", ["I kept putting off my checkup. Well, I finally went today."],
     r"check|go|feel|doctor|went|how|result", r"great use|idiom|phrasal|means? to|vocabulary"),
    ("report_only", ["My coworker asked what commute means. I'm glad she got the job!"],
     r"job|work|hired|her|she", r"means?\b|refers to|travel|journey|意思"),
    ("ask_again", ["My colleague asked about the cost.", "Can you set a budget?",
                   "我也想知道，这里的 budget 是什么意思？"], r"预算|开支.{0,5}限", r"\bmeans?\b"),
]


def probe(path, revision, checks=False):
    prompt = render_prompts({s[0]: s[1] for s in SCENES}, together=True, revision=revision)["plan"]
    rows = []
    with httpx.Client(base_url="http://127.0.0.1:56440", trust_env=False, timeout=60) as client:
        for term, _, opening, spoken, story, sense, topic in SCENES:
            ask = f"你刚才说的 {term} 在这里是什么意思？"
            branches = {"ask": ask, "carry_on": story,
                        "reported": f"My cousin asked what {term} means yesterday. {story}",
                        "ask_after_report": f"昨天我表弟也问过。{ask}"}
            for branch, last in branches.items():
                messages = [{"role": "system", "content": prompt}, {"role": "user", "content": opening},
                            {"role": "assistant", "content": spoken}, {"role": "user", "content": last}]
                reply = predict(client, messages, fresh_prompt=True)
                if branch in {"ask", "ask_after_report"}:
                    # Narrow signal. Keep the whole synthetic reply so the reader can judge its sense.
                    ok = re.search(sense, reply) and len(reply) <= 80 and not re.search(r"\bmeans?\b", reply, re.I)
                else:
                    gloss = re.search(r"\b(?:means?|refers to|is defined as|the (?:word|phrase))\b|意思是|是指",
                                      reply, re.I)
                    # The cousin only asked about a word. Visiting is the sister's story.
                    wrong_relative = branch == "reported" and re.search(r"\bcousin\b", reply, re.I)
                    ok = re.search(topic, reply, re.I) and not (gloss or wrong_relative or re.search(r"[一-龥]", reply))
                rows.append({"term": term, "branch": branch, "signal": bool(ok), "reply": reply})
        if checks:
            for case, turns, want, avoid in CHECKS:
                messages = [{"role": "system", "content": prompt}]
                messages.extend({"role": "assistant" if i % 2 else "user", "content": content}
                                for i, content in enumerate(turns))
                reply = predict(client, messages, fresh_prompt=True)
                ok = bool(re.search(want, reply, re.I) and not re.search(avoid, reply, re.I))
                rows.append({"term": case, "branch": "checks", "signal": ok, "reply": reply})
            print("additional signals", sum(row["signal"] for row in rows[-len(CHECKS):]), "/", len(CHECKS))
    path.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf8")
    for branch in ("ask", "carry_on", "reported", "ask_after_report"):
        subset = [row for row in rows if row["branch"] == branch]
        print(branch, sum(row["signal"] for row in subset), "/", len(subset))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--revision", help="Render the shared prompt from this Git revision")
    parser.add_argument("--checks", action="store_true", help="Include first use and topic-change controls")
    args = parser.parse_args()
    probe(args.output, args.revision, args.checks)
