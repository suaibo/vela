"""Exercise the same wording request after different local llama.cpp prompt-cache histories."""
from argparse import ArgumentParser
import io
import json
from pathlib import Path
import re
import sys
from time import perf_counter
from unittest.mock import patch

import httpx

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from memory import inference
from memory.vocab_borrow import wording_hint


OPENING = "I knew I should go, but I kept… 拖着没去，怎么说？"
FRESH = [
    ("detour", "We had to… 绕路，用英语怎么接？", r"(?:take|make) a detour|go (?:the )?long way(?: (?:round|around))?"),
    ("shared ride", "We decided to… 拼车，用英语怎么接？", r"carpool|share (?:a|the) ride"),
    ("late night", "I had to… 熬夜，用英语怎么接？", r"stay up (?:late|all night)|pull an all-nighter"),
    ("shoelaces", "I stopped to… 系鞋带，怎么说？", r"tie (?:up )?my (?:shoes|shoelaces|laces)"),
]


def exercise(output, baseline):
    # Freeze the preceding requests too, so both implementations see the same histories.
    template = [
        {"role":"system", "content":"Fill in each blank with a short English expression that conveys the "
         "Chinese meaning. Return ONLY the English words which replace the blank."},
        {"role":"user", "content":"I tried to ___ (开灯)"},
        {"role":"assistant", "content":"turn on the light"},
        {"role":"user", "content":"She kept ___ (找钥匙)"},
        {"role":"assistant", "content":"looking for her keys"},
    ]
    histories = {
        "unrelated": [{"role":"user", "content":"How many days are in a week?"}],
        "same beginning": [*template, {"role":"user", "content":"I kept ___ (往后拖)"}],
        "another expression": [*template, {"role":"user", "content":"After all those stairs I had to ___ (喘口气)"}],
        "same request": [*template, {"role":"user", "content":"I kept ___ (拖着没去)"}],
    }
    rows = []
    original_open = inference.LOCAL.open
    def probe(label, utterance, pattern):
        cached = []
        def observe(*args, **kwargs):
            with original_open(*args, **kwargs) as response:
                data = response.read()
            cached.append(json.loads(data)["timings"]["cache_n"])
            return io.BytesIO(data)
        start = perf_counter()
        with patch.object(inference.LOCAL, "open", side_effect=observe):
            fragment = wording_hint(utterance).get("fragment", "")
        rows.append({"case":label, "fragment":fragment, "passed":bool(re.fullmatch(pattern,fragment,re.I)),
                     "cached_tokens":cached[0], "elapsed_ms":round((perf_counter()-start)*1000)})
    with httpx.Client(base_url=inference.MODEL_URL, trust_env=False, timeout=8) as client:
        for label, messages in histories.items():
            client.post("/v1/chat/completions", json={"messages":messages,"temperature":0,"seed":17,
                                                     "max_tokens":32,"cache_prompt":False}).raise_for_status()
            probe(label, OPENING, r"putting it off|putting off going|delaying it|postponing it|procrastinating")
        control = client.post("/v1/chat/completions", json={"messages":histories["same request"],
                              "temperature":0,"seed":17,"max_tokens":32,"cache_prompt":False})
        control.raise_for_status()
        uncached = control.json()
        print("original prompt with cache disabled:", ascii(uncached["choices"][0]["message"]["content"]),
              "cached tokens:", uncached["timings"]["cache_n"])
    for label, text, pattern in FRESH:
        probe(label, text, pattern)
    print(json.dumps(rows, ensure_ascii=True))
    if output:
        output.write_text(json.dumps(rows, ensure_ascii=False, indent=2)+"\n", encoding="utf8", newline="\n")
    if not baseline:
        assert all(r["passed"] and r["cached_tokens"] == 0 for r in rows[:len(histories)])
        assert len({r["fragment"] for r in rows[:len(histories)]}) == 1


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", action="store_true")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    exercise(args.output, args.baseline)
