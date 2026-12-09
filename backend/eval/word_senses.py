"""Compare direct conversation and dictionary sense selection on fixed, synthetic prompts."""
import argparse
import json
from pathlib import Path
import re

import httpx
from chat_behavior import render_prompts
from memory.lexicon import conversation_gloss, exam_words


# Each competing sense comes from a different everyday use of the same headword.
CASES = [
    ("handle delays", "address", "How should the school address these delays?", "你这里说的 address 是什么意思？", "处理|解决|应对|对付", "住址|邮寄"),
    ("shipping form", "address", "Which address should the bookstore put on your parcel?", "这里 address 是什么意思？", "地址|住址", "处理|对付"),
    ("train fare", "charge", "There is a small charge for bringing a bicycle on the train.", "这里的 charge 是什么意思？", "费用|收费|收取|要价", "电池|电荷|充电"),
    ("phone battery", "charge", "Remember to charge your phone before we leave.", "charge 在这句话里是什么意思？", "充电", "收费|控诉"),
    ("membership card", "issue", "The club will issue a new membership card tomorrow.", "这里的 issue 是什么意思？", "发行|发给|发放|发布|颁发", "争端|问题"),
    ("library hours", "issue", "The main issue is that the library closes too early.", "你说的 issue 在这里指什么？", "问题|难题", "发行|发布"),
    ("maintain pace", "sustain", "Do you think you can sustain that pace until finals?", "这里的 sustain 是什么意思？", "维持|保持|坚持|持续|继续", "供养|证实"),
]
HOLDOUT = [
    ("first version", "draft", "I'm still revising the first draft of my story.", "draft 在这里是什么意思？", "草稿|初稿|初版", "汇票|气流"),
    ("cold air", "draft", "Close the window, there's a cold draft coming in.", "这个 draft 是什么意思？", "风|气流", "草稿|草案"),
    ("speaker level", "volume", "Could you turn the volume down? The baby is asleep.", "刚刚的 volume 是什么意思？", "音量|声音大小", "体积|册"),
    ("space occupied", "volume", "We measured the volume of the stone by putting it in water.", "这里的 volume 是什么意思？", "体积", "音量|声音"),
]
BRIEF = """你是 Vela，陪用户聊生活、练口语。日常用自然的英语接话，目标词贴合话题时你可以顺口用上，不贴合就跳过。
如果用户改用中文问一个英文词在刚才句子中的意思，这一轮就换成中文，只解释那个语境里的含义。用一句简短的中文回答，例如“这里指……”。参考词条包含多个意思，选出符合原句的一个。对方接着聊生活时，继续英语聊天。"""

# Kept separate from the paired sense-selection examples.
BOUNDARIES = [
    ("switch back", "charge", "这里指给电池充电。", "Thanks! My train is about to leave. I'll grab a seat.", "chat"),
    ("quoted question", "address", "Your brother had a busy morning.", "He asked what address means earlier, but now I want to tell you about his new job.", "chat"),
    ("Chinese anecdote", "issue", "I heard the library reopened.", "挺有意思的，我昨天进去坐了十分钟，里面很安静。", "chat"),
    ("explicit English", "budget", "What is your budget for the trip?", "budget 在这里是什么意思？用简单的英语说。", "english"),
    ("ambiguous referent", "address", "We can address the issue once we know the extra charge.", "刚刚那几个词里，有个我不太懂，什么意思？", "clarify"),
    ("no word list needed", "sustain", "The orchestra finished with an encore.", "刚说的 encore 是什么意思？", "encore"),
]


def predict(client, messages, options=None, *, fresh_prompt=False):
    body = {"messages": messages, "temperature": 0, "seed": 51, "max_tokens": 110}
    if fresh_prompt:
        body["cache_prompt"] = False
    if options is not None:
        body["response_format"] = {"type":"json_schema", "json_schema":{"name":"sense", "strict":True,
            "schema":{"type":"object","properties":{"sense":{"type":"string","enum":options}},
                      "required":["sense"],"additionalProperties":False}}}
    reply = client.post("/v1/chat/completions", json=body)
    reply.raise_for_status()
    data = reply.json()
    if fresh_prompt and data.get("timings", {}).get("cache_n") != 0:
        raise ValueError("Local prompt comparison requires a confirmed uncached reply")
    value = data["choices"][0]["message"]["content"].strip()
    return json.loads(value)["sense"] if options else value


def run(path, probe, cases, revision=None):
    data = exam_words()
    terms = {word:data[word]["meaning_zh"] for _,word,*_ in cases}
    prompts = render_prompts({word: conversation_gloss(word, meaning) for word, meaning in terms.items()}, revision=revision)
    rows = []
    with httpx.Client(base_url="http://127.0.0.1:56440", trust_env=False, timeout=60) as client:
        modes = ("current", "brief", "selection") if probe else ("current",)
        for name, word, line, question, want, wrong in cases:
            for mode in modes:
                if mode == "selection":
                    clean = re.sub(r"\[[^\]]+\]|\b(?:[a-z]{1,5}\.\s*)+", "", terms[word])
                    options = list(dict.fromkeys(part.strip() for part in re.split(r"[,，/;；]", clean) if part.strip()))
                    options.append("无法确定")
                    inputs = {"目标词":word, "原句":line, "候选释义":options}
                    answer = predict(client, [{"role":"system", "content":"从候选选出目标词在原句中最贴切的一个中文意思。上下文不足则选无法确定。"},
                                              {"role":"user", "content":json.dumps(inputs, ensure_ascii=False)}], options, fresh_prompt=True)
                else:
                    policy = prompts[word] if mode == "current" else BRIEF + "\n参考词条：" + terms[word]
                    answer = predict(client, [{"role":"system","content":policy},
                                              {"role":"assistant","content":line},{"role":"user","content":question}], fresh_prompt=True)
                ok = bool(re.search(want, answer) and not re.search(wrong, answer))
                rows.append({"case":name, "method":mode, "ok":ok, "reply":answer})
    path.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf8")
    print({mode:sum(r["ok"] for r in rows if r["method"] == mode) for mode in modes}, "of", len(cases))


def boundaries(path, revision=None):
    words = exam_words()
    prompts = render_prompts({key:conversation_gloss(key, words[key]["meaning_zh"]) for _,key,*_ in BOUNDARIES}, revision=revision)
    rows = []
    with httpx.Client(base_url="http://127.0.0.1:56440", trust_env=False, timeout=60) as client:
        for name, word, line, question, relation in BOUNDARIES:
            reply = predict(client, [{"role":"system","content":prompts[word]},
                                     {"role":"assistant","content":line},{"role":"user","content":question}], fresh_prompt=True)
            if relation == "clarify":
                ok = re.search("哪个词|哪一个|哪个单词|which word|which (?:one|term)", reply, re.I)
            elif relation == "encore":
                ok = re.search("返场|加演|再演|再来一|再次(?:演奏|表演|演出)|额外的表演", reply)
            elif relation == "english":
                ok = not re.search("[一-龥]", reply) and re.search("money|spend|amount|afford", reply, re.I)
            else:
                quoted_word = r"['\"‘“]?" + re.escape(word) + r"['\"’”]?"
                definition = (r"\b(?:the word\s+)?" + quoted_word + r"\s+(?:means?|refers to|is defined as)\b"
                              + r"|what does\s+" + quoted_word + r"\s+mean\b")
                ok = not re.search("[一-龥]|(?:the word|here it) means|refers to|means? (?:to|that)|"
                                   r"(?:it's|it is) a place where you can find|" + definition, reply, re.I)
            rows.append({"case":name,"ok":bool(ok),"reply":reply})
    path.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf8")
    print("Boundary signals", sum(r["ok"] for r in rows), "of", len(rows))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--revision", help="Render this Git revision's shared conversation policy")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--compare", action="store_true")
    mode.add_argument("--boundaries", action="store_true")
    mode.add_argument("--holdout", action="store_true")
    args = parser.parse_args()
    if args.boundaries:
        boundaries(args.output, args.revision)
    else:
        run(args.output, args.compare, HOLDOUT if args.holdout else CASES, args.revision)
