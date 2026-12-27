#!/usr/bin/env bash
# Does the bundle that is actually serving name itself?
#
# One line out: "stamped <build_id>" or "unstamped". The failure this guards
# against is real: on 27 December the live bundle at rota.resuspass.com was
# 4,477,750 bytes, carried no build stamp at all, and its version.json had no
# build_id and no built_at - so nothing could say which tree it came from.
#
# Reads only. Fetches the served main.dart.js and version.json and reports;
# it never builds, deploys or touches the tree.
#
# Usage: tool/check_served_stamp.sh [site]        default https://rota.resuspass.com
set -euo pipefail
site="${1:-https://rota.resuspass.com}"
cb="?cb=$(date +%s)$RANDOM"
js="$(mktemp)"
trap 'rm -f "$js"' EXIT
curl -fsS --max-time 60 "${site}/main.dart.js${cb}" -o "$js"

size=$(wc -c < "$js")
sha=$(sha256sum "$js" | cut -c1-16)
stamp=$(grep -oE '[0-9a-f]{7}-[0-9]{8}T[0-9]{4}Z' "$js" | head -1 || true)
version=$(curl -fsS --max-time 30 "${site}/version.json${cb}" || echo '{}')
build_id=$(printf '%s' "$version" | grep -oE '"build_id"[[:space:]]*:[[:space:]]*"[^"]*"' | cut -d'"' -f4 || true)
built_at=$(printf '%s' "$version" | grep -oE '"built_at"[[:space:]]*:[[:space:]]*"[^"]*"' | cut -d'"' -f4 || true)

echo "site $site | $size bytes | sha256 ${sha}... | bundle stamp ${stamp:-none} | version.json build_id ${build_id:-none} | built_at ${built_at:-none}"
if [ -n "$stamp" ] && [ -n "$build_id" ]; then
  echo "stamped ${build_id}"
else
  echo "unstamped"
fi
