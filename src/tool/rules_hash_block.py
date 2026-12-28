#!/usr/bin/env python3
"""Reproduce the rules-document hash the document itself declares.

    python3 rules_hash_1_24.py rules-v1.24.txt
    python3 rules_hash_1_24.py live-document.json          # tools google-docs get --json
    python3 rules_hash_1_24.py rules-v1.24.txt 8b063e58...  # and check it

Version 1.24 (28 December 2026) declares
    8b063e58258c96f267ae6662477c821417499400f5dbab01cbdb30f50880e5ef
and this script prints exactly that number from either input.

WHAT IS COUNTED - the document's own words: "for each rule in number order its
heading and then its paragraphs; then the engine and verification section, every
line in order; then the settings table row by row, one line each with the cells
joined by a single space. Every line is whitespace-collapsed, all lines joined by
a single newline, UTF-8, SHA-256. The appendix is not hashed."

In detail, and this is where a parser usually goes wrong:

* A RULE is a paragraph whose text starts with ASCII digits, a full stop and a
  space, numbered 1 to 76. Arabic-Indic digits (١. ٢.) are NOT rule numbers -
  they are sub-items inside a rule - so the digit class must be [0-9], not \d.
* A HEADING IS NOT A BOUNDARY. Rule 33's seven stages ("مرحلة ٠ — الخريطة" and
  the rest) are H3 headings in the document, and so are several of rule 74's
  items. They are paragraphs of the rule they sit under. A parser that ends a
  rule at the next heading drops 41 lines of rule 33 and lands on a different
  hash - that is the 264-line, 7a9729bb... answer, not this one.
* The section markers "Rules 1 to 14", "1. The rules", "2. Engine and
  verification mechanism v1.0" and "3. The department settings" are not rules
  and are not hashed. The mechanism section's own title IS hashed.
* The settings table's HEADER row ("Setting | What it sets | Rule | Default") is
  not hashed; the S1..S41 rows are, each cell collapsed and joined by one space.
* Everything before "1. The rules" (the version history, "What this file is",
  "What changed from the source") is not hashed, and neither is the appendix.

The block file (rules-v1.24.txt) is already in this shape: 76 rule headings with
their paragraphs in order, the mechanism section, then 41 settings rows, 354
lines, no header. Hashing its whitespace-collapsed lines reproduces the number
without needing the document API at all - which is the point of shipping it.
"""
import hashlib
import json
import re
import sys


def collapse(text):
    return re.sub(r"\s+", " ", text).strip()


def from_json(path):
    """Lines in reading order from the Docs API's structural JSON."""
    doc = json.load(open(path))["document"]
    out = []

    def walk(content):
        for el in content:
            if "paragraph" in el:
                out.append("".join(
                    run.get("textRun", {}).get("content", "")
                    for run in el["paragraph"].get("elements", [])))
            elif "table" in el:
                for row in el["table"].get("tableRows", []):
                    cells = []
                    for cell in row.get("tableCells", []):
                        before = len(out)
                        walk(cell.get("content", []))
                        cells.append(collapse(" ".join(out[before:])))
                        del out[before:]
                    out.append("| " + " | ".join(cells) + " |")
            elif "tableOfContents" in el:
                walk(el["tableOfContents"].get("content", []))

    tabs = doc.get("tabs") or []
    if tabs:
        for tab in tabs:
            walk((tab.get("documentTab") or {}).get("body", {}).get("content", []))
    else:
        walk(doc.get("body", {}).get("content", []))
    return [collapse(l) for l in out if collapse(l)]


def from_block(path):
    raw = open(path, encoding="utf-8").read()
    return [collapse(l) for l in raw.split("\n") if collapse(l)]


def hash_lines(lines):
    # The appendix is not hashed.
    for i, line in enumerate(lines):
        if line.lower().startswith("appendix"):
            lines = lines[:i]
            break
    if any(line.startswith("| ") for line in lines):
        return build_from_document(lines)
    return build_from_block(lines)


def build_from_block(lines):
    # The shipped block is already the hashed text: rules 1..76 in order with
    # their paragraphs, then the mechanism section, then the settings rows.
    return hashlib.sha256("\n".join(lines).encode("utf-8")).hexdigest(), len(lines)


def build_from_document(lines):
    rules, current = {}, None
    for line in lines:
        if (re.match(r"^Rules \d+ to \d+", line) or line == "1. The rules"
                or line.startswith("2. Engine and verification")
                or line.startswith("3. The department settings")):
            current = None
            continue
        m = re.match(r"^([0-9]{1,2})\.\s+(.+)$", line)
        if m and 1 <= int(m.group(1)) <= 76 and not line.startswith("|"):
            n = int(m.group(1))
            rules.setdefault(n, [line, []])
            rules[n][0] = line
            current = n
            continue
        if current is not None and not line.startswith("|"):
            rules[current][1].append(line)
    mechanism, collecting = [], False
    for line in lines:
        if line.startswith("2. Engine and verification mechanism"):
            collecting = True
            mechanism.append(line)
        elif line.startswith("3. The department settings"):
            collecting = False
        elif collecting and not line.startswith("|"):
            mechanism.append(line)
    out = []
    for n in sorted(rules):
        out.append(rules[n][0])
        out.extend(rules[n][1])
    out.extend(mechanism)
    for row in [l for l in lines if re.match(r"^\| S\d+", l)]:
        cells = [c for c in (collapse(x) for x in row.strip("|").split("|")) if c]
        out.append(" ".join(cells))
    return hashlib.sha256("\n".join(out).encode("utf-8")).hexdigest(), len(out)


def main():
    path = sys.argv[1]
    expected = sys.argv[2] if len(sys.argv) > 2 else None
    lines = from_json(path) if path.endswith(".json") else from_block(path)
    digest, count = hash_lines(lines)
    print(f"lines {count}  sha256 {digest}")
    if expected:
        print("MATCH" if digest == expected else f"MISMATCH, expected {expected}")


if __name__ == "__main__":
    main()
