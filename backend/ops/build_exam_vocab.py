"""Rebuild the shipped kaoyan catalog from the pinned upstream ECDICT CSV."""
import argparse
import csv
from hashlib import file_digest
from pathlib import Path
import re

SOURCE = "https://raw.githubusercontent.com/skywind3000/ECDICT/39cfb9672c0906b63569e0453c2e6abfb9ab182a/ecdict.csv"
SHA256 = "d1ecbdf9ee2b920afb6f430ca6b6bb9f559588cf0dff86e04bd255f9390843cc"
OUTPUT = Path(__file__).resolve().parents[1] / "memory/data/kaoyan.csv"


def inflections(exchange):
    values = {form for tag, form in re.findall(r"(?:^|/)([a-z0-9]):([^/]+)", exchange)
              if tag in {"p", "d", "i", "3", "s", "r", "t"} and re.fullmatch("[a-z]+(?:-[a-z]+)*", form)}
    return "|".join(sorted(values))


def build(source, destination):
    with source.open("rb") as binary:
        if file_digest(binary, "sha256").hexdigest() != SHA256:
            raise ValueError("Unexpected ECDICT input, expected " + SOURCE)
    with source.open(encoding="utf-8-sig", newline="") as stream:
        rows = sorted((r["word"], r["phonetic"], r["translation"].replace(r"\n", " / "), inflections(r["exchange"]))
                      for r in csv.DictReader(stream) if "ky" in r["tag"].split())
    if len(rows) != 4801 or len({r[0].casefold() for r in rows}) != len(rows):
        raise ValueError("Unexpected kaoyan vocabulary count")
    destination.parent.mkdir(parents=True, exist_ok=True)
    with destination.open("w", encoding="utf8", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(("word", "phonetic", "meaning_zh", "forms"))
        writer.writerows(sorted(rows, key=lambda row: row[0].casefold()))
    print(f"{len(rows)} kaoyan entries")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("csv", type=Path)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()
    build(args.csv, args.output)
