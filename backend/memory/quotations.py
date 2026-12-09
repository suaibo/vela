"""Locate quoted speech before looking for factual clauses in a user turn."""
import re


QUOTE_GAP = "\ufffc"
CLOSERS = {'"': '"', "'": "'", "“": "”", "‘": "’", "「": "」", "『": "』", "«": "»"}
MARKS = re.compile(r'''["“”‘「」『』«»]|’(?![a-zA-Z])|(?P<opening>(?<![a-zA-Z0-9])'(?=\S))|'(?![a-zA-Z0-9])''')


def quote_spans(text):
    """Yield the outer ranges, including delimiters, and whether each closed."""
    depth = 0
    opening = None
    for mark in MARKS.finditer(text):
        char = mark[0]
        if not depth:
            if char in CLOSERS and (char != "'" or mark.lastgroup == "opening"):
                opening, start, depth = char, mark.start(), 1
            continue
        if char == CLOSERS[opening]:
            depth -= 1
            if not depth:
                yield start, mark.end(), True
        elif char == opening:
            depth += 1
    if depth and opening != "'":
        # An unmistakable unclosed quotation may be an incomplete caption.
        yield start, len(text), False


def mask_direct_speech(text):
    pieces = []
    copied = 0
    for start, stop, closed in quote_spans(text):
        pieces.extend((text[copied:start], QUOTE_GAP))
        # Retain the break in 'she read “Hello.” Nina lives in Bath.'
        if closed:
            ending = text[start + 1:stop - 1].rstrip()[-1:]
            if ending and ending in ".!?。！？;；":
                pieces.append(ending)
        copied = stop
    if not pieces:
        return text
    pieces.append(text[copied:])
    return "".join(pieces)
