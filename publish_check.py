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
import hashlib
import json
import subprocess
import sys

REQUIRED = ("id", "sentence", "artifact", "head_sha",
            "evidence_kind", "evidence_value")

# A sentence that asks the reader to see something on a screen cannot be
# proved by grepping the tree: the proof is the render.
SCREEN_WORDS = ("الشاشة", "شاشة", "بيعرض", "بتعرض", "يظهر", "تظهر",
                "بيبان", "بتطبع", "عرض", "screen", "shows", "displays",
                "rendered", "view")


# The files that draw a screen: the UI sources, the entry point, and the assets
# a screen reads. A carried-forward row claims "the code that draws this screen
# did not move", and this is what makes that a measurement rather than a
# promise: the gate reads both trees out of git itself and hashes them.
UI_PATHS = ("src/lib/src/ui", "src/lib/main.dart", "src/assets")

# Row 73 measures the engine, not a screen: the same mechanism over the sources
# that produce what it measured.
# main, 1 January 2027 11:16: the engine is not only the app's Dart. The solver and the job
# server compute the month the rows are about, and neither was inside any hash: a change to
# cpsat_engine.py left every "carried forward over engine" row saying identical. Both are
# files, not directories, and source_hash already takes files (UI_PATHS has src/lib/main.dart).
ENGINE_PATHS = ("src/lib/src/engine", "cpsat_engine.py", "job_server.py")

# The two files excluded from the UI hash, by name and not by directory (main,
# 1 January 2027). Both are dev-only: they are read only by a build compiled
# with --dart-define=FIXTURE=..., and no screen of the shipping build loads
# them. They are named one by one on purpose - the directory held 350 files this
# morning and holds two now, so a directory-wide exclusion would silently cover
# whatever fixture is added next.
UI_ASSET_EXCLUDE = ("src/assets/fixtures/example_department.json",
                    "src/assets/fixtures/one_breach.json")


def commit_of(stamp):
    """The commit a build stamp names: `<short sha>-<timestamp>`, or a plain sha."""
    stamp = (stamp or "").strip()
    if not stamp:
        return ""
    head = stamp.split("-")[0]
    return head if all(c in "0123456789abcdef" for c in head.lower()) else ""


def source_hash(repo, commit, paths):
    """(sha256, file count) over the screen-drawing files as they are at `commit`.

    Recomputed from git on every run. Nothing in the record can supply it: a
    hash a caller hands in proves that the caller can type.
    """
    listed = subprocess.run(
        ["git", "-C", repo, "ls-tree", "-r", "--name-only", commit, "--", *paths],
        capture_output=True, text=True)
    if listed.returncode != 0:
        raise SystemExit(f"source_hash: cannot list {commit}: {listed.stderr.strip()}")
    paths = sorted(p for p in listed.stdout.split("\n")
                   if p.strip() and not p.startswith(UI_ASSET_EXCLUDE))
    if not paths:
        raise SystemExit(f"source_hash: {commit} has no files under {paths}")
    h = hashlib.sha256()
    for path in paths:
        blob = subprocess.run(["git", "-C", repo, "show", f"{commit}:{path}"],
                              capture_output=True)
        if blob.returncode != 0:
            raise SystemExit(f"source_hash: cannot read {commit}:{path}")
        h.update(path.encode())
        h.update(b"\0")
        h.update(hashlib.sha256(blob.stdout).digest())
    return h.hexdigest(), len(paths)


def load(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    rows = data.get("items") if isinstance(data, dict) else data
    if not isinstance(rows, list):
        raise SystemExit(f"{path}: expected a list of items, or {{'items': [...]}}")
    return rows


def check(rows, publishing, repo):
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
        carried = bool(row.get("carried_forward"))
        carried_ok = False
        if carried:
            # Carried forward is a claim the gate checks: the screen-drawing
            # sources must be byte-identical between the build the evidence was
            # taken on and the build going out. Equal hashes carry the row;
            # different hashes make it reshoot-required, never a warning.
            was, now = commit_of(on), commit_of(publishing)
            if not was or not now:
                refusals.append(
                    f"{name}: carried_forward needs a build stamp that names a "
                    f"commit on both sides - measured_on '{on}', publishing "
                    f"'{publishing}'")
            else:
                over = (row.get("carried_forward_over") or "ui").strip().lower()
                paths = ENGINE_PATHS if over == "engine" else UI_PATHS
                h_was, n_was = source_hash(repo, was, paths)
                h_now, n_now = source_hash(repo, now, paths)
                if h_was == h_now and n_was == n_now:
                    carried_ok = True
                    warnings.append(
                        f"{name}: carried forward from '{on}' - {over}_source_hash "
                        f"{h_now[:16]}... over {n_now} files, identical on '{was}' "
                        f"and '{now}'")
                else:
                    refusals.append(
                        f"{name}: carried_forward REFUSED - the {over} sources "
                        f"moved: '{was}' {h_was[:16]}... over {n_was} files "
                        f"vs '{now}' {h_now[:16]}... over {n_now} files. This row "
                        f"is reshoot-required on '{publishing}'")
        if on and on.lower() != "tree" and on != publishing and not carried_ok:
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
        if claims_screen and not ((kind == "rendered" and on == publishing) or carried_ok):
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
    ap.add_argument("--repo", default="/workspace/rota/repo",
                    help="the git repo the carried_forward hashes are read from")
    args = ap.parse_args()
    rows = load(args.record)
    refusals, warnings = check(rows, args.publishing, args.repo)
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
