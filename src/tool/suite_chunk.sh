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
# The cap is inside the script so a chunk that is cut can say so: a test that
# was still running when the clock ran out is a timeout, not a failure, and the
# difference is only knowable here.
CAP="${CAP:-105}"
rm -f "$OUT/cut-$FROM"
timeout "$CAP" flutter test "${SLICE[@]}" --reporter=json > "$OUT/chunk-$FROM.json" 2>"$OUT/chunk-$FROM.err"
code=$?
if [ "$code" -eq 124 ]; then
  # The marker carries the chunk's size, so the merge knows exactly which files
  # were in the queue when the clock ran out.
  echo "${#SLICE[@]}" > "$OUT/cut-$FROM"
fi
echo "exit $code"
