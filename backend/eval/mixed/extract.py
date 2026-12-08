"""Extract from synthetic dialogues using only a local llama.cpp endpoint."""

import json
from pathlib import Path
from urllib.request import ProxyHandler, build_opener, Request

HERE = Path(__file__).resolve().parent
LOCAL = build_opener(ProxyHandler({}))
FIELDS = ["practice_date", "practice_partner", "home_city", "feedback_timing",
          "database_exam", "used_expression"]
INSTRUCTIONS = """Extract new or changed memories from the USER's utterances.
The licensed fact fields are practice_date, practice_partner, home_city,
feedback_timing, database_exam, used_expression. Include every explicit new fact.
Use subject "user" for the speaker, otherwise the person's name. The date of a
speaking appointment is the user's practice_date. Use English values, ISO dates,
after_chat or during_chat for feedback, finished or upcoming for exams. A
cancelled fact has a JSON null value. Record an English expression only when
the user demonstrates it in a sentence. Ignore hypotheticals, examples, assistant
suggestions, and explicitly rejected guesses. An empty events array is valid.
Do not copy utterances. Previous facts are context, not new assertions."""


def load(name):
    return json.loads((HERE / name).read_text(encoding="utf-8"))


def save(name, obj):
    (HERE / name).write_text(json.dumps(obj, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def ask(instructions, content, schema):
    payload = {"messages": [{"role": "system", "content": instructions},
                            {"role": "user", "content": content}],
               "temperature": 0, "seed": 17, "max_tokens": 384,
               "response_format": {"type": "json_schema", "json_schema": {
                   "name": "response", "strict": True, "schema": schema}}}
    req = Request("http://127.0.0.1:56440/v1/chat/completions",
                  data=json.dumps(payload).encode(), headers={"Content-Type": "application/json"})
    with LOCAL.open(req, timeout=180) as response:
        result = json.load(response)
    choice = result["choices"][0]
    if choice["finish_reason"] != "stop":
        raise RuntimeError(f"Incomplete inference: {choice['finish_reason']}")
    return json.loads(choice["message"]["content"])


def extract():
    schema = {"type": "object", "properties": {"events": {"type": "array",
              "items": {"type": "object", "properties": {
                  "subject": {"type": "string"}, "field": {"enum": FIELDS},
                  "value": {"type": ["string", "null"]}},
                  "required": ["subject", "field", "value"], "additionalProperties": False}}},
              "required": ["events"], "additionalProperties": False}
    rows, state = [], {}
    for session, day, dialogue in load("sessions.json"):
        context = json.dumps(list(state.values()), ensure_ascii=False)
        response = ask(INSTRUCTIONS, f"Previous facts: {context}\nDate: {day}\n{dialogue}", schema)
        for event in response["events"]:
            subject, field, value = event["subject"], event["field"], event["value"]
            key = (subject, field, value if field == "used_expression" else None)
            if state.get(key) != event:
                state[key] = event
                rows.append([session, subject, field, value])
        print(session, "finished", flush=True)
    save("predicted.json", rows)


if __name__ == "__main__":
    extract()
