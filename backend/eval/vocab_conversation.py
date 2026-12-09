"""Branch from the model's actual replies in three synthetic conversations."""
import argparse
import json
from pathlib import Path
import re

import httpx
from chat_behavior import render_prompts
from memory.lexicon import exam_words
from word_senses import predict


TARGETS = ("budget", "commute", "telescope")
SCENARIOS = [
    ("groceries", "My rent went up again, so I'm trying to spend less on groceries.",
     "I made a shopping list with prices. The trouble is sticking to it once I'm in the store.",
     "Anyway, my sister is visiting next week. I'm excited to see her."),
    ("journey", "It takes me over an hour to get from home to the office every morning.",
     "I usually change trains twice. I miss the days when I could walk to work.",
     "I might take the bus on Friday and get a window seat."),
    ("new kitten", "We brought a kitten home last night. She spent an hour hiding under our sofa.",
     "Eventually she came out to play with the ribbon on my shoe.",
     "Now she's asleep on my lap and I'm scared to move."),
]


def turn(client, history, user):
    messages = [*history, {"role": "user", "content": user}]
    reply = predict(client, messages, fresh_prompt=True)
    return [*messages, {"role": "assistant", "content": reply}]


def mentions(reply):
    hits = []
    for term in TARGETS:
        forms = {term, *exam_words()[term]["forms"].split("|")} - {""}
        pattern = r"\b(?:" + "|".join(map(re.escape, sorted(forms))) + r")\b"
        match = re.search(pattern, reply, re.I)
        if match:
            hits.append((match.start(), term, match.group()))
    return sorted(hits)


def run(path, baseline, revision=None):
    words = exam_words()
    terms = {term: words[term]["meaning_zh"] if baseline else "" for term in TARGETS}
    prompt = render_prompts(terms, together=True, revision="20de451" if baseline else revision)["plan"]
    rows = []
    with httpx.Client(base_url="http://127.0.0.1:56440", trust_env=False, timeout=60) as client:
        for scenario, first, second, continuation in SCENARIOS:
            history = [{"role": "system", "content": prompt}]
            fork = None
            for user in (first, second):
                history = turn(client, history, user)
                found = mentions(history[-1]["content"])
                if found and fork is None:
                    fork = history, found[0]
            row = {"scenario": scenario, "opening": history[1:],
                   "continuation": turn(client, history, continuation)[-2:], "followups": None}
            if fork:
                prior, (_, term, spoken) = fork
                requests = {"ask": f"你刚才说的 {spoken} 在这句话里是什么意思？",
                            "keep_chatting": continuation,
                            "reported": f"My cousin asked what {spoken} means yesterday. {continuation}"}
                row["followups"] = {"after_turn": (len(prior) - 1) // 2, "term": term,
                                    "branches": {key: turn(client, prior, msg)[-2:] for key, msg in requests.items()}}
            rows.append(row)
    path.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf8")
    print("Conversations with an observed target:", sum(r["followups"] is not None for r in rows), "/", len(rows))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    versions = parser.add_mutually_exclusive_group()
    versions.add_argument("--baseline", action="store_true", help="Use the policy and full exam glosses from 20de451")
    versions.add_argument("--revision", help="Render this Git revision with the current exam-word fields")
    args = parser.parse_args()
    run(args.output, args.baseline, args.revision)
