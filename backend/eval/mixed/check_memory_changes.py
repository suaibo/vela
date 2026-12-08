"""Focused contrasts for the verified writer and the as-of relationship lookup."""

from datetime import datetime, timezone
from uuid import uuid4

from memory.extraction import extract_updates, suggested_terms
from memory.postgres import structured_answer, write_fact


def check_changes(db):
    def extract(text, *, date=None, assistant=""):
        turns = [{"role": "assistant", "text": assistant}, {"role": "user", "text": text}]
        # Even if the proposer guesses, absent evidence cannot authorize a write.
        def guess(*args):
            return {"events": [{"field": "home_city", "value": "Madrid", "quote": assistant},
                               {"field": "practice_date", "value": "2027-03-18", "quote": text}]}
        return extract_updates(turns, "2027-03-01", guess, current_practice_date=date)

    assert extract("Nora lives in Lisbon. 我自己住在 Bristol。") == [
        ("Nora", "home_city", "Lisbon"), ("user", "home_city", "Bristol")]
    assert not extract("No, that is only an example.", assistant="You live in Madrid.")
    assert not extract("If Nora lives in Prague, we could meet up.")
    assert not extract("Nora lives in Lisbon?")
    assert extract("I don't live in York; I live in Leeds.") == [("user", "home_city", "Leeds")]
    assert not extract("We haven't cancelled our speaking practice.")
    assert not extract("My sister cancelled her speaking practice.")
    assert not extract("I cancelled speaking practice on March 17.", date="2027-03-18")
    assert extract("I cancelled speaking practice on March 18.", date="2027-03-18") == [
        ("user", "practice_date", None)]
    assert extract("We cancelled our speaking practice on March 18 and rebooked for March 20.") == [
        ("user", "practice_date", "2027-03-20")]
    hints = suggested_terms([{"role": "assistant", "text": "Try saying ‘catch up’."}])
    silent = lambda *args: {"events": []}
    assert not extract_updates([{"role": "user", "text": "先听听吧。"}], "2027-03-01", silent, practice_terms=hints)
    assert extract_updates([{"role": "user", "text": "Let's catch up on Sunday. 我来造句。"}],
                           "2027-03-02", silent, practice_terms=hints) == [("user", "used_expression", "catch up")]

    def at(day):
        return datetime(2027, 3, day, tzinfo=timezone.utc)

    with db.transaction(force_rollback=True):
        # Deliberately insert a late-arriving old partner after the newer one.
        events = [(4, "user", "practice_partner", "Sam"), (2, "user", "practice_partner", "Nora"),
                  (1, "Nora", "home_city", "Lisbon"), (6, "Sam", "home_city", "Perth"),
                  (7, "Sam", "home_city", None), (8, "user", "practice_partner", None)]
        for day, who, field, value in events:
            write_fact(db, uuid4(), uuid4(), who, field, value, at(day), None)
        for day, expected in [(3, "Lisbon"), (5, "unknown"), (6, "Perth"), (7, "unknown"), (8, "unknown")]:
            answer, _ = structured_answer(db, "我现在的口语搭档住哪儿？", at(day))
            assert answer == expected, (day, answer, expected)
