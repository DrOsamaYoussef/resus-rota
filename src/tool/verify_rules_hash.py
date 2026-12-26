#!/usr/bin/env python3
"""Recompute the rules hash from the reference document.

Usage: python3 tool/verify_rules_hash.py docs_rules_raw.txt <expected-hash>

The document defines the method (version 1.4): for each rule in number order its
heading and then its paragraphs; then the engine and verification section, every
line in order including its title; then the settings table row by row, one line
each with the cells joined by a single space. Every line whitespace-collapsed,
all lines joined by a single newline, UTF-8, SHA-256. The appendix and the
table's header row are not part of it.
"""
import hashlib
import re
import sys


def collapse(text: str) -> str:
    return re.sub(r"\s+", " ", text).strip()


def rules_hash(path: str) -> tuple[str, int]:
    lines = [collapse(l) for l in open(path, encoding="utf-8").read().split("\n")]
    lines = [l for l in lines if l]

    rules: dict[int, list] = {}
    current = None
    heading = re.compile(r"^(\d{1,2})\.\s+(.+)$")
    for line in lines:
        if (re.match(r"^Rules \d+ to \d+", line)
                or line == "1. The rules"
                or line.startswith("2. Engine and verification")
                or line.startswith("3. The department settings")):
            current = None
            continue
        m = heading.match(line)
        if m and 1 <= int(m.group(1)) <= 71 and not line.startswith("|"):
            number = int(m.group(1))
            rules.setdefault(number, [line, []])
            rules[number][0] = line
            current = number
            continue
        if current is not None:
            rules[current][1].append(line)

    # Section 2: the engine and verification mechanism, every line in order,
    # including its own title, up to the settings section.
    mechanism: list[str] = []
    collecting = False
    for line in lines:
        if line.startswith("2. Engine and verification mechanism"):
            collecting = True
            mechanism.append(line)
        elif line.startswith("3. The department settings"):
            collecting = False
        elif collecting:
            mechanism.append(line)

    table = [l for l in lines if l.startswith("|")]
    rows = [r for r in table if re.match(r"^\| S\d+", r)]

    out: list[str] = []
    for number in sorted(rules):
        head, paragraphs = rules[number]
        out.append(head)
        out.extend(paragraphs)
    out.extend(mechanism)
    for row in rows:
        cells = [c for c in (collapse(x) for x in row.strip("|").split("|")) if c]
        out.append(" ".join(cells))

    text = "\n".join(out)
    return hashlib.sha256(text.encode("utf-8")).hexdigest(), len(out)


if __name__ == "__main__":
    path = sys.argv[1] if len(sys.argv) > 1 else "docs_rules_raw.txt"
    expected = sys.argv[2] if len(sys.argv) > 2 else None
    digest, count = rules_hash(path)
    print(f"lines {count}  sha256 {digest}")
    if expected:
        print("MATCH" if digest == expected else f"MISMATCH expected {expected}")
