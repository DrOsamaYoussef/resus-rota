#!/usr/bin/env bash
# The suite, per file, with the four lists written down.
#
#     tool/suite_lists.sh <out-dir> [budget-seconds] [file ...]
#
# The whole suite in one `flutter test` call tells you three numbers and no
# names: a run that is killed at a cap leaves the tests it never reached as an
# anonymous "did not run", and the next question - WHICH ones - cannot be
# answered from the output. It was asked tonight and the answer was not in the
# file, because there was no file.
#
# So: one `flutter test --reporter=json` per file, and four lists.
#   pass.txt     the test names that passed
#   fail.txt     the names that failed
#   timeout.txt  the files that hit the per-file cap, and the names inside them
#   notrun.txt   every test in a file the budget never reached
#
# A test that did not run is NOT a pass, and a file that timed out is not a
# failure: the two are separate lists so neither can be counted as the other.
set -u

OUT="${1:?usage: suite_lists.sh <out-dir> [budget-seconds] [file ...]}"
BUDGET="${2:-5400}"
shift || true
shift || true

mkdir -p "$OUT"
: > "$OUT/pass.txt"
: > "$OUT/fail.txt"
: > "$OUT/timeout.txt"
: > "$OUT/notrun.txt"

FILES=("$@")
if [ ${#FILES[@]} -eq 0 ]; then
  # shellcheck disable=SC2207
  FILES=($(ls test/*.dart | sort))
fi

START=$(date +%s)
# Declared test names in a file, so a file the budget never reached can still
# name its tests instead of vanishing into a count.
declared() {
  grep -oE "^\s*(test|testWidgets)\('([^']|\\')*'" "$1" 2>/dev/null |
    sed -E "s/^\s*(test|testWidgets)\('//; s/'$//" || true
}

for f in "${FILES[@]}"; do
  now=$(date +%s)
  if [ $((now - START)) -ge "$BUDGET" ]; then
    # Never reached: every test in it is not-run, by name.
    while IFS= read -r name; do
      [ -n "$name" ] && printf '%s :: %s\n' "$f" "$name" >> "$OUT/notrun.txt"
    done < <(declared "$f")
    continue
  fi
  left=$((BUDGET - (now - START)))
  cap=180
  [ "$left" -lt "$cap" ] && cap="$left"

  json=$(mktemp)
  timeout "$cap" flutter test "$f" --reporter=json > "$json" 2>/dev/null
  code=$?

  if [ "$code" -eq 124 ]; then
    while IFS= read -r name; do
      [ -n "$name" ] && printf '%s :: %s\n' "$f" "$name" >> "$OUT/timeout.txt"
    done < <(declared "$f")
    rm -f "$json"
    continue
  fi

  # Names come from the testStart events; the verdict from testDone, matched on
  # the same test id.
  python3 - "$json" "$f" "$OUT" <<'PY'
import json, sys
path, f, out = sys.argv[1], sys.argv[2], sys.argv[3]
names, done, skipped = {}, {}, set()
for line in open(path, encoding='utf-8', errors='replace'):
    line = line.strip()
    if not line.startswith('{'):
        continue
    try:
        e = json.loads(line)
    except Exception:
        continue
    t = e.get('type')
    if t == 'testStart':
        test = e.get('test') or {}
        names[test.get('id')] = test.get('name', '')
    elif t == 'testDone':
        tid = e.get('testID')
        if e.get('hidden'):
            continue
        if e.get('skipped'):
            skipped.add(tid)
        done[tid] = e.get('result', '')
with open(f'{out}/pass.txt', 'a', encoding='utf-8') as p, \
     open(f'{out}/fail.txt', 'a', encoding='utf-8') as fl, \
     open(f'{out}/notrun.txt', 'a', encoding='utf-8') as nr:
    for tid, name in names.items():
        # The runner's own "loading <file>" entry is not a test of ours.
        if name.startswith('loading '):
            continue
        if tid in skipped:
            nr.write(f'{f} :: {name} (skipped)\n')
            continue
        result = done.get(tid)
        if result == 'success':
            p.write(f'{f} :: {name}\n')
        elif result is None:
            nr.write(f'{f} :: {name}\n')
        else:
            fl.write(f'{f} :: {name} ({result})\n')
PY
  rm -f "$json"
done

printf 'pass %s · fail %s · timeout %s · not-run %s\n' \
  "$(wc -l < "$OUT/pass.txt")" "$(wc -l < "$OUT/fail.txt")" \
  "$(wc -l < "$OUT/timeout.txt")" "$(wc -l < "$OUT/notrun.txt")"
