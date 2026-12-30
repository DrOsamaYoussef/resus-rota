#!/bin/bash
# The device model is not written by hand any more: it is recorded from the engine
# and replayed by the CP-SAT already compiled to WASM in the app. This checks the
# two sides agree, so a drift is a failed command rather than a different month on
# the phone.
#
#   bash tool/check_spec_parity.sh <dept.json> <year> <month>
#
# It records the model with tool/record_model.py (which stamps the engine file's
# sha256 into the spec) and rebuilds it in Node with src/assets/solver/spec_builder.mjs.
# The counts must match exactly, and the spec must name the engine the server runs.
set -u
dept=${1:?department json}; year=${2:?year}; month=${3:?month}
spec=$(mktemp /tmp/spec-XXXXXX.json)
PYTHONPATH=/workspace/pylibs:/workspace/fixes python3 tool/record_model.py "$dept" "$year" "$month" --emit "$spec" | tail -3
cp "$spec" src/assets/solver/_spec_check.json
node src/assets/solver/spec_builder.mjs src/assets/solver/_spec_check.json
rm -f "$spec" src/assets/solver/_spec_check.json
