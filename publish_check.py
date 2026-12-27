#!/usr/bin/env python3
"""The publish gate: R136, restated by the head on 27 December 2026.

Reads publish-record.json (one row per item being delivered) and decides
whether the publish may run. The shape of the record and the four refusals are
his, given at 18:40 on 27 December 2026:

  * a required field left empty                      -> refuse
  * a rendered/measured item measured on the tree     -> warn (row 78: the
    published build does not carry Dart changes yet, so a tree measurement is
    the only one some items can have)
  * measured_on naming a version that is not the one  -> refuse
    being published
  * evidence_kind = grep for a sentence that claims    -> refuse
    what a screen shows

Every refusal names the row and the field, because a gate that says only "no"
is a gate somebody argues with at 23:00.

Usage:
  python3 publish_check.py --publishing <version or stamp> [--record PATH]
Exit 0 = may publish (warnings allowed). Exit 1 = refused, reasons printed.
"""
import argparse
import json
import sys

REQUIRED = ("id", "sentence", "artifact", "head_sha",
            "evidence_kind", "evidence_value")

# A sentence that asks the reader to see something on a screen cannot be
# proved by grepping the tree: the proof is the render.
SCREEN_WORDS = ("الشاشة", "شاشة", "بيعرض", "بتعرض", "يظهر", "تظهر",
                "بيبان", "بتطبع", "عرض", "screen", "shows", "displays",
                "rendered", "view")


def load(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    rows = data.get("items") if isinstance(data, dict) else data
    if not isinstance(rows, list):
        raise SystemExit(f"{path}: expected a list of items, or {{'items': [...]}}")
    return rows


def check(rows, publishing):
    refusals, warnings = [], []
    for i, row in enumerate(rows, 1):
        name = row.get("id") or f"row {i}"
        for field in REQUIRED:
            value = row.get(field)
            if value is None or (isinstance(value, str) and not value.strip()):
                refusals.append(f"{name}: {field} is empty")

        kind = (row.get("evidence_kind") or "").strip().lower()
        on = (row.get("measured_on") or "").strip()
        sentence = (row.get("sentence") or "")

        if kind in ("rendered", "measured") and on.lower() == "tree":
            warnings.append(
                f"{name}: evidence is {kind} but measured_on is 'tree' - the "
                f"published build does not carry this yet (map row 78), so the "
                f"item is unmeasured on what is being served")
        if on and on.lower() != "tree" and on != publishing:
            refusals.append(
                f"{name}: measured_on '{on}' is not the version being "
                f"published '{publishing}'")
        # A sentence that asks the reader to see something on a screen has one
        # kind of proof: a render taken on the version going live. A grep of the
        # tree, or a test that passes on the tree, says the code is there - it
        # does not say the reader can see it. This is the rule that stops a Dart
        # change shipping with a tree-only proof while the published build does
        # not carry Dart at all (map row 78).
        claims_screen = any(w in sentence.lower() for w in SCREEN_WORDS)
        if claims_screen and not (kind == "rendered" and on == publishing):
            refusals.append(
                f"{name}: the sentence claims what a screen shows, and its "
                f"evidence is {kind or 'none'} on '{on or 'nothing'}' - only a "
                f"render on '{publishing}' proves that")
    return refusals, warnings


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--record", default="publish-record.json")
    ap.add_argument("--publishing", required=True,
                    help="the version or build stamp going live")
    args = ap.parse_args()
    rows = load(args.record)
    refusals, warnings = check(rows, args.publishing)
    print(f"publish_check: {len(rows)} rows, publishing {args.publishing}")
    for w in warnings:
        print(f"WARN  {w}")
    for r in refusals:
        print(f"REFUSE {r}")
    if refusals:
        print(f"REFUSED: {len(refusals)} refusal(s), {len(warnings)} warning(s)")
        return 1
    print(f"PASS: {len(rows)} rows, {len(warnings)} warning(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
