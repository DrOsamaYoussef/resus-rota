#!/bin/bash
# Writes the suite list: every test/*.dart that declares a test.
#
# Why it exists: on 28 December the suite list held 168 files while test/ held
# 186. Eighteen files had never been run, and three real defects were sitting in
# them - a privacy guard that a new fixture broke, a widget that threw on a day
# with two posts of one code, and a rule 36 expectation from before rule 33
# placed its surplus. A test on disk that is not in the list is not a test.
#
# The list is written into the repo so the guard (test/suite_list_is_complete_test.dart)
# can compare it with the directory, and so a run anywhere uses the same list.
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1
out=test/suite_list.txt
: > "$out"
for f in test/*.dart; do
  if grep -qE "test\(|testWidgets\(" "$f"; then
    echo "$f" >> "$out"
  fi
done
sort -o "$out" "$out"
echo "$(wc -l < "$out") test files in $out"
