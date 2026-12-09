"""Probe the rendered REST one-turn policy with the same prior remark and request."""
from argparse import ArgumentParser
import json
import os
from pathlib import Path
import re
from unittest.mock import patch

import httpx

from chat_behavior import render_prompts
from word_senses import predict
from wording_short import CASES_BY_SENSE, VERBS, HOLDOUT
from memory.vocab_borrow import wording_hint


CANDIDATE = (
    "\nTranslate the specified Chinese term into everyday spoken English for this conversation. "
    "Reply with the missing fragment ONLY. For a thing give its English noun, for a quality an adjective, "
    "and for an action a base-form verb phrase with its object when needed.\n"
    "User: My favorite band was in town. 看，用英语怎么说？\nVela: See the show.\n"
    "User: I found a lost purse and handed it in. 诚实，用英语怎么说？\nVela: Honest.\n"
    "User: I put my hand up in the school play. 角色，用英语怎么说？\nVela: A role."
)


TRANSFER = [
    ("phone call", "打", "I wanted to hear my mother's voice, so I reached for my phone.",
     r"(?:call|phone|ring)(?: (?:her|my (?:mom|mother)))?|give her a call"),
    ("tennis", "打", "My friend brought two rackets to the tennis court. We had an hour until lunch.",
     r"play(?: (?:some )?tennis)?"),
    ("suitcase", "沉", "I tried to lift the suitcase by its handle. My arm ached from the weight.",
     r"(?:very |really )?heavy|weighty"),
    ("voice", "沉", "His voice was low, several notes below mine even when we spoke quietly.",
     r"(?:very |really )?(?:deep|low|low-pitched|deep-pitched)"),
]


def evaluate(output):
    contexts = {name: ctx for name, _, ctx, _ in CASES_BY_SENSE}
    verbs = [(name, word, contexts[name], pattern) for name, (word, pattern) in VERBS.items()]
    cases = [(group, case) for group, items in (("verb", verbs), ("noun_adjective", HOLDOUT), ("transfer", TRANSFER))
             for case in items]
    questions = {word: word + "，用英语怎么说？" for _, (_, word, _, _) in cases}
    with patch.dict(os.environ, VELA_EVAL_BORROW_TURNS=json.dumps(list(questions.values()))):
        prompts = render_prompts({"put off": "推迟"}, together=True)
    rows = []
    with httpx.Client(base_url="http://127.0.0.1:56440", trust_env=False, timeout=30) as client:
        for group, (name, word, context, pattern) in cases:
            question = questions[word]
            turns = [{"role": "user", "content": context},
                     {"role": "assistant", "content": "Tell me more." if group == "transfer" else "And then?"},
                     {"role": "user", "content": question}]
            replies = {}
            for route, policy in (("text", prompts[question]), ("candidate", prompts["plan"] + CANDIDATE)):
                replies[route] = predict(client, [{"role": "system", "content": policy}, *turns], fresh_prompt=True)
            replies["tool"] = wording_hint(question, context=context).get("fragment", "")
            passed = {route: bool(re.fullmatch(pattern, reply.strip().strip('“”"?.! '), re.I))
                      for route, reply in replies.items()}
            rows.append(dict(case=name, group=group, replies=replies, passed=passed))
            print(name, passed, flush=True)
    for group in ("verb", "noun_adjective", "transfer"):
        subset = [r["passed"] for r in rows if r["group"] == group]
        print(group, {route: sum(r[route] for r in subset) for route in ("text", "candidate", "tool")})
    if output:
        output.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf8", newline="\n")


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    evaluate(args.output)
