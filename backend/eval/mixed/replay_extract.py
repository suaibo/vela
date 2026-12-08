"""Replay the original fixtures through the backend write path without labels."""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from memory.extraction import extract_updates, suggested_terms
from extract import ask, load, save


def replay():
    rows, state = [], {}
    practice_terms = set()
    for session, day, dialogue in load("sessions.json"):
        turns = []
        for line in dialogue.splitlines():
            speaker, text = line.split(": ", 1)
            turns.append({"role": {"Vela": "assistant", "User": "user"}[speaker], "text": text})
        current = state.get(("user", "practice_date", None))
        for subject, field, value in extract_updates(turns, day, ask, current_practice_date=current,
                                                    practice_terms=practice_terms):
            key = (subject.casefold(), field, value if field == "used_expression" else None)
            if key not in state or state[key] != value:
                rows.append([session, subject, field, value])
                state[key] = value
        practice_terms.update(suggested_terms(turns))
        print(session, "finished", flush=True)
    save("predicted-postgres-v2.json", rows)


if __name__ == "__main__":
    replay()
