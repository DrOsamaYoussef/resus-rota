#!/bin/bash
# The gap between the engine's model and the one the phone builds.
#
# The device cannot run cpsat_engine.py, so something has to be transcribed, and a
# transcription nobody checks drifts (rota_model.js is pinned to the engine from
# before the leave change). This command records the ENGINE's model for one request
# with tool/record_model.py and builds the PHONE's model for the same request with
# rota_model.js, then puts the two side by side:
#
#   variables, constraints, per-op counts, objective terms, and how many
#   variable names exist on one side only.
#
# Nothing is judged here: the numbers are the report.
#
#   bash tool/spec_gap.sh <payload.json>
#
set -u
payload=${1:?payload json with config, year, month, seed}
spec=$(mktemp /tmp/spec-gap-XXXXXX.json)
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)

PYTHONPATH=/workspace/pylibs:/workspace/fixes python3 "$here/record_model.py" \
  "$payload" "$(jq -r .year "$payload")" "$(jq -r .month "$payload")" --emit "$spec" >/tmp/spec-gap-engine.txt
echo "--- engine (recorded)"
cat /tmp/spec-gap-engine.txt

cp "$spec" "$repo/src/assets/solver/_spec_gap.json"
echo "--- phone (rota_model.js)"
node "$here/spec_gap.mjs" "$repo/src/assets/solver/_spec_gap.json" "$payload"
rm -f "$spec" "$repo/src/assets/solver/_spec_gap.json"
