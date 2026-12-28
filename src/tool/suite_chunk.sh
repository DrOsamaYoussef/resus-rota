#!/usr/bin/env bash
# One chunk of the suite, as JSON, for the four lists.
#
#     tool/suite_chunk.sh <out-dir> <from> <count>
#
# Files are taken in sorted order, so chunk 1 covers the first <count> files and
# chunk 2 the next <count>, with no overlap and nothing skipped. Each chunk
# writes <out-dir>/chunk-<from>.json. A chunk that is cut short keeps what it
# printed: the JSON reporter writes a line per event, and the parse counts what
# started and what finished.
set -u
OUT="${1:?usage: suite_chunk.sh <out-dir> <from> <count>}"
FROM="${2:?}"
COUNT="${3:?}"
mkdir -p "$OUT"
mapfile -t ALL < <(ls test/*.dart | sort)
SLICE=("${ALL[@]:$FROM:$COUNT}")
if [ ${#SLICE[@]} -eq 0 ]; then
  echo "no files at $FROM"
  exit 0
fi
echo "chunk $FROM: ${#SLICE[@]} files, ${SLICE[0]} .. ${SLICE[-1]}"
flutter test "${SLICE[@]}" --reporter=json > "$OUT/chunk-$FROM.json" 2>"$OUT/chunk-$FROM.err"
echo "exit $?"
