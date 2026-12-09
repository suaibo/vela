"""Offline city spellings derived from GeoNames (https://www.geonames.org/)."""
from functools import cache
import gzip
from pathlib import Path
import re


@cache
def city_names():
    with gzip.open(Path(__file__).with_name("city_names.txt.gz"), "rt", encoding="utf8") as stream:
        return {name.casefold(): name for line in stream if (name := line.strip())}


SELF_RESIDENCE = re.compile(r"(?:(?:uh|um|well)[ ,]+)*i live in\s+(.+)", re.I)
NEW_CLAUSE = re.compile(r"(?:i|we|my|our)\s+\S", re.I)
OTHER_LOCATION = re.compile(r"\b(?:live|lived|living|move|moved|stay|stayed|meant|actually|instead|rather)\b", re.I)


def spoken_self_city(sentence):
    match = SELF_RESIDENCE.fullmatch(sentence)
    if not match:
        return None
    clauses = re.split(r"\s+and\s+", match[1], maxsplit=1, flags=re.I)
    if len(clauses) == 2 and (not NEW_CLAUSE.match(clauses[1]) or OTHER_LOCATION.search(clauses[1])):
        return None
    return city_names().get(clauses[0].strip().casefold())
