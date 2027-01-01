#!/usr/bin/env bash
# Resus-Rota deploy route. One build zip in, one verified worker version out.
#
#   deploy-rota.sh <zip-path> <version-label>     deploy a build and verify it live
#   deploy-rota.sh --verify <zip-path> <label>    verify what is already deployed from this zip (no upload)
#   deploy-rota.sh --rollback <version-id>        put a previous version back and verify it
#   deploy-rota.sh --status                       what is live, and the last ledger lines
#
# WHY EVERY STEP IS A GATE
#   20 Dec (main): the Alpha patch sat "staged" for three days because nobody had written
#   down how a file reaches production. This is that write-down for Resus-Rota, and it is a
#   script rather than a paragraph because a paragraph cannot refuse.
#
#   The zip is checked before anything is uploaded, the uploaded bundle is compared with the
#   zip byte for byte after the deploy, and the noindex rules are injected here because the
#   Flutter build does not carry them. If the served hash never matches, the run FAILS and
#   says so: a deploy that cannot prove what it served is not a deploy.
#
# WHAT THIS ROUTE CANNOT DO
#   It cannot fetch from Drive. The agent's tools CLI does that (tools google-drive download
#   --file-id <id>), in the box that has it; everything after that is this script.
set -uo pipefail

WORKER=resus-rota
DOMAIN=https://rota.resuspass.com
BASE=/workspace/rota
CFG=$BASE/wrangler.jsonc
LEDGER=$BASE/deploy-ledger.jsonl
ACCOUNT=2d30b2ac5534d17800ca8964148dfd88
export CLOUDFLARE_API_TOKEN=$(cat /workspace/.cf-deploy-token)
export CLOUDFLARE_ACCOUNT_ID=$ACCOUNT

say(){ printf '%s\n' "$*"; }
fail(){ printf 'FAIL: %s\n' "$*" >&2; exit 1; }
json_str(){ printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

# The sandbox loses connections at random; a single failed curl proves nothing.
served_main_bytes(){
  # GATE 5 needs a byte count that came from the host, not from the zip. Same cache-busting query as served_main_sha.
  # 31 Dec 13:09 (main): THE GATE COULD NEVER MEASURE. It built its URL as "https://$DOMAIN/..." while DOMAIN is already
  # "https://rota.resuspass.com", so curl was asked for host "https" and failed at once - every run failed with "the host did
  # not report a byte count", and the missing header was never the cause. Two fixes, both here: the URL is built from DOMAIN
  # the way served_main_sha builds it, and when the content-length header is absent the body is fetched and counted, because a
  # header is a convenience and the body is the measurement.
  local hdr=/tmp/hb.$$ body=/tmp/hbb.$$
  curl -sS -m 30 -D "$hdr" -o "$body" "$DOMAIN/main.dart.js?cb=$(date +%s%N)" 2>/dev/null
  local n; n=$(grep -i '^content-length:' "$hdr" | tr -d '\r' | awk '{print $2}' | head -1)
  if [ -z "$n" ] && [ -s "$body" ]; then n=$(stat -c %s "$body"); fi
  rm -f "$hdr" "$body"
  echo "${n:-}"
}
served_main_sha(){
  local i
  for i in $(seq 1 15); do
    # 21 Dec 00:45: THE EDGE CACHES THE BUNDLE. A plain read of /main.dart.js answers from
    # Cloudflare's cache (cf-cache-status: HIT) and reported the bundle from the version we had
    # just rolled AWAY from, while a cache-busted read of the same instant showed the new one.
    # Every verification read carries a buster; without it this route cannot tell a rollback
    # that landed from one the edge is still hiding.
    if curl -4 -s --max-time 40 -o /tmp/rota-served.js "$DOMAIN/main.dart.js?cb=$(date +%s%N)" && [ -s /tmp/rota-served.js ]; then
      sha256sum /tmp/rota-served.js | awk '{print $1}'
      return 0
    fi
    sleep 2
  done
  return 1
}

served_headers(){
  local i
  for i in $(seq 1 10); do
    if curl -4 -sI --max-time 20 "$DOMAIN/" 2>/dev/null | grep -qi 'x-robots-tag'; then
      return 0
    fi
    sleep 2
  done
  return 1
}

ledger_line(){ # action label version_id zip_name zip_sha main_sha main_bytes served_sha note
  printf '{"at":"%s","action":"%s","label":"%s","worker":"%s","version_id":"%s","zip":"%s","zip_sha256":"%s","main_dart_js_bytes":%s,"main_dart_js_sha256":"%s","served_sha256":"%s","domain":"%s","note":"%s"}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$(json_str "$2")" "$WORKER" "$3" "$(json_str "$4")" "$5" "${7:-0}" "$6" "${8:-}" "$DOMAIN" "$(json_str "$9")" >> "$LEDGER"
}

# ---------- status ----------
if [ "${1:-}" = "--status" ]; then
  say "worker: $WORKER   domain: $DOMAIN"
  curl -4 -s --max-time 20 "$DOMAIN/version.json" 2>/dev/null || say "(version.json unreachable)"
  say "served main.dart.js sha256: $(served_main_sha || echo unreachable)"
  say "--- last ledger lines"
  tail -3 "$LEDGER" 2>/dev/null || say "(no ledger yet)"
  exit 0
fi

# ---------- rollback ----------
if [ "${1:-}" = "--rollback" ]; then
  VID="${2:-}"
  [ -n "$VID" ] || fail "usage: $0 --rollback <version-id>"
  say "rolling $WORKER back to version $VID"
  npx --yes wrangler@4 rollback "$VID" --config "$CFG" --name "$WORKER" \
      --message "rollback to $VID via deploy-rota.sh" -y 2>&1 | tail -5
  [ "${PIPESTATUS[0]}" -eq 0 ] || fail "wrangler rollback refused for $VID"
  # The ledger is where the expected hash for a version lives, so a rollback can be verified.
  EXP=$(grep -o "\"version_id\":\"$VID\"[^}]*\"main_dart_js_sha256\":\"[a-f0-9]*\"" "$LEDGER" 2>/dev/null | tail -1 | sed 's/.*main_dart_js_sha256":"//; s/"$//')
  # A rollback is not instantaneous at the origin: the first read after the command can still
  # return the version we just moved away from. Poll for the expected hash instead of failing
  # on the first look - but fail if it never arrives, because a rollback nobody can verify is
  # exactly the kind of "done" this route exists to refuse.
  got=""
  if [ -n "$EXP" ]; then
    for i in $(seq 1 20); do
      got=$(served_main_sha) || { sleep 3; continue; }
      [ "$got" = "$EXP" ] && break
      sleep 3
    done
  else
    got=$(served_main_sha) || fail "could not read the served bundle after rollback"
  fi
  if [ -n "$EXP" ]; then
    [ "$got" = "$EXP" ] || fail "rolled back to $VID but the served bundle is $got, ledger expected $EXP after 60s"
    say "VERIFIED rollback: served main.dart.js sha256 $got matches the ledger entry for $VID"
  else
    say "served main.dart.js sha256 after rollback: $got (no ledger entry for $VID, so the hash is recorded, not compared)"
  fi
  ledger_line "rollback" "to $VID" "$VID" "" "" "$got" "" "$got" "rollback verified against the ledger where an entry existed"
  exit 0
fi

# ---------- deploy ----------
MODE=deploy
DRY=0
if [ "${1:-}" = "--dry" ]; then DRY=1; shift; fi
if [ "${1:-}" = "--verify" ]; then MODE=verify; shift; fi
ZIP="${1:-}"; LABEL="${2:-}"
[ -n "$ZIP" ] && [ -n "$LABEL" ] || fail "usage: $0 [--verify] <zip-path> <version-label>"
[ -f "$ZIP" ] || fail "zip not found: $ZIP"

# GATE 1: the input is identified before it is touched.
ZIP_SHA=$(sha256sum "$ZIP" | awk '{print $1}')
say "zip: $ZIP"
say "zip sha256: $ZIP_SHA"

# GATE 2: a fresh extract into an empty directory. Nothing is reused from a previous run.
DIR=$(mktemp -d /tmp/rota-build-XXXXXXXX)
unzip -q "$ZIP" -d "$DIR" || fail "unzip failed for $ZIP"
for f in index.html main.dart.js flutter_bootstrap.js version.json; do
  [ -f "$DIR/$f" ] || fail "the zip has no $f - this is not a Flutter web build"
done
MAIN_SHA=$(sha256sum "$DIR/main.dart.js" | awk '{print $1}')
MAIN_BYTES=$(stat -c %s "$DIR/main.dart.js")
say "extracted main.dart.js: $MAIN_BYTES bytes, sha256 $MAIN_SHA"

# 27 Dec 15:50 (main): the app now asks version.json on load, on tab focus and every 60s and
# reloads once when the build id changed - a fix that only works if the edge cannot pin the old
# version.json. So version.json, index.html and flutter_bootstrap.js are no-store, not no-cache:
# no-cache still lets a cache keep a copy and revalidate, and the stale page was the whole bug.
# main.dart.js keeps no-cache: its URL carries the bundle hash, so a new build is a new URL.
# GATE 3: the noindex rules are part of the deploy, not of the build. The Flutter build
# carries neither file, so a deploy without them would publish an indexable site.
printf 'User-agent: *\nDisallow: /\n' > "$DIR/robots.txt"
printf '/*\n  X-Robots-Tag: noindex, nofollow\n  X-Frame-Options: DENY\n' > "$DIR/_headers"

# GATE 3b: THE ENTRY POINT IS VERSIONED. Flutter's bootstrap asks for main.dart.js with no
# query string, so its URL is the same on every build and any cache between the worker and the
# head - the browser's, the edge's, or a service worker left from an older build - can keep
# serving the previous bundle. That happened on 22 Dec: the live bundle carried the engine fix
# and the head kept running the 18:16 one. The tag is the bundle's own hash, so the URL changes
# exactly when the bundle does, and the entry files are marked no-cache so the edge revalidates.
BUILD_TAG=$(printf '%s' "$MAIN_SHA" | cut -c1-12)
sed -i "s|flutter_bootstrap\.js|flutter_bootstrap.js?v=$BUILD_TAG|g" "$DIR/index.html"
sed -i "s|main\.dart\.js\"|main.dart.js?v=$BUILD_TAG\"|g" "$DIR/flutter_bootstrap.js"
grep -q "flutter_bootstrap.js?v=$BUILD_TAG" "$DIR/index.html" || fail "could not version the bootstrap in index.html"
grep -q "main.dart.js?v=$BUILD_TAG" "$DIR/flutter_bootstrap.js" || fail "could not version the entry point in flutter_bootstrap.js"
cat > "$DIR/_headers" <<HEADERS
/*
  X-Robots-Tag: noindex, nofollow
  X-Frame-Options: DENY
/
  Cache-Control: no-store
  CDN-Cache-Control: no-store
/index.html
  Cache-Control: no-store
  CDN-Cache-Control: no-store
/flutter_bootstrap.js
  Cache-Control: no-store
  CDN-Cache-Control: no-store
/version.json
  Cache-Control: no-store
  CDN-Cache-Control: no-store
/main.dart.js
  Cache-Control: no-cache
  CDN-Cache-Control: no-cache
HEADERS
say "entry point versioned: main.dart.js?v=$BUILD_TAG"

# GATE 4: the worker config is generated for this directory, so a deploy can never pick up
# whatever happened to be in ./site from an earlier run.
TMPCFG=$(mktemp /tmp/rota-cfg-XXXXXXXX.json)
cat > "$TMPCFG" <<JSON
{
  "name": "$WORKER",
  "compatibility_date": "2025-11-01",
  "assets": { "directory": "$DIR" },
  "routes": [ { "pattern": "rota.resuspass.com", "custom_domain": true } ]
}
JSON

NFILES=$(find "$DIR" -type f | wc -l)
if [ "$MODE" = verify ]; then
  # --verify (main, 31 Dec 13:10: "شغّل التحقق تاني، مش نشر جديد"). Nothing is uploaded. The version is the one the
  # ledger already records for THIS zip sha, so the run re-measures the deploy that happened instead of making another one.
  VID=$(grep "\"zip_sha256\":\"$ZIP_SHA\"" "$LEDGER" 2>/dev/null | tail -1 | sed 's/.*"version_id":"\([^"]*\)".*/\1/')
  [ -n "$VID" ] || fail "--verify: no deploy of this zip sha in the ledger, so there is nothing to verify"
  say "verify-only: no upload. version from the ledger for this zip: $VID   files in this build: $NFILES"
else
# GATE 8 MOVED BEFORE THE UPLOAD (main, 31 Dec 22:39: "بوابة بتقيس بعد النشر بتحمي حد تاني مش المستخدم").
# It runs on the extracted artifact and needs nothing from the host, so it now runs before anything is uploaded:
# a refused gate 8 must leave the site exactly as it was, not publish first and refuse afterwards.
# GATE 8 (main, 30 Dec 10:12): A MONTH WITH NO MEASUREMENT EVIDENCE IS NOT A PASS. Runs on the extracted artifact before the
# deploy is called done. A month whose hard rules are not all evaluated stops the run: "not evaluated" is not "passed".
# GATE 8 HAS THREE STATES, NOT TWO (main, 31 Dec 13:10): pass / fail / NOT APPLICABLE BY NAME.
# "Nothing was reported" is not "passed", and marking a web artifact FAILED would fail every web deploy for ever, which
# teaches everyone to ignore a failure. So an artifact with no month generation in it gets its own recorded line with its
# reason, and the deploy may pass. It stays mandatory on any artifact that carries month generation.
G8_REG=$(find "$DIR" -type f \( -name '*rule*result*.json' -o -name '*rule*report*.json' -o -name '*validat*.json' -o -name '*month*.json' \) 2>/dev/null | wc -l)
G8_OUT=$(bash /workspace/rota/gate-unmeasured.sh "$DIR" 2>&1); G8_RC=$?
if [ "$G8_RC" -eq 0 ]; then
  GATE8_STATE=pass; GATE8_WHY="every hard rule in the registry is evaluated over at least one case"
elif [ "$G8_REG" -gt 0 ] || [ -f "$DIR/build-commit.txt" ] || [ -n "${BUILD_COMMIT:-}" ]; then
  GATE8_STATE=fail; GATE8_WHY=$(printf '%s' "$G8_OUT" | head -2 | tr '\n' ' ')
else
  # No registry, no generation manifest, no build commit: this artifact contains no month generation at all.
  GATE8_STATE=na; GATE8_WHY="no generation in this artifact (0 rule registries, no build-commit.txt)"
fi
case "$GATE8_STATE" in
  pass) say "GATE 8: PASS - $GATE8_WHY" ;;
  na)   say "GATE 8: N/A - $GATE8_WHY" ;;
  fail) say "GATE 8: FAIL - $GATE8_WHY" ;;
esac
ledger_line "gate8" "$LABEL" "${VID:-pre-upload}" "$(basename "$ZIP")" "$ZIP_SHA" "$MAIN_SHA" "$MAIN_BYTES" "${GOT:-pre-upload}" "gate8 state=$GATE8_STATE reason=$GATE8_WHY"
[ "$GATE8_STATE" = fail ] && fail "GATE 8 refused: a generated month carries hard rules that were not evaluated (not evaluated is not passed): $GATE8_WHY"

  # GATE 9 BEFORE THE UPLOAD (main, 31 Dec 13:11: "مفيش أثر يتنشر من غير build-commit.txt و suite-result.json جوّه").
  # Gate 9 after the deploy records a refusal about something already serving; this one stops the upload, so an artifact
  # that cannot say what it was built from never reaches production in the first place.
  if [ "${ROLLBACK_BYTES:-0}" = "1" ]; then
    # ROLLBACK BY KNOWN BYTES (main's order, 31 Dec 13:17: "رجّع. دلوقتي."). This is not a build and it does not claim to
    # be one: the artifact is the bytes that were serving before the last deploy, identified by their sha. Gate 9's question
    # (what code was this built from) has no answer here and the bypass is recorded by name, not silently.
    say "GATE 9 (pre-upload): BYPASSED BY NAME - rollback of known bytes, not a build"
    ledger_line "gate9-preupload" "$LABEL" "rollback-bytes" "$(basename "$ZIP")" "$ZIP_SHA" "$MAIN_SHA" "$MAIN_BYTES" "" "gate9 pre-upload state=bypassed reason=rollback of known bytes (main 31 Dec 13:17), not a build"
  else
    # main, 31 Dec 13:17: "البوابة اللي بترفض، بتمنع النشر. مش بتتسجل وبس." A refusal after the upload is a refusal about
    # something already serving - too late. The whole gate 9 check runs HERE, before anything is uploaded: the artifact must
    # name its commit, a suite result must exist, and the two must agree.
    G9P_WHY=""
    G9P_COMMIT="${BUILD_COMMIT:-$( [ -f "$DIR/build-commit.txt" ] && head -1 "$DIR/build-commit.txt" || true )}"
    # THE ARTIFACT IS THE SUBJECT (main, 1 Jan 08:10). This used to read
    # /workspace/rota/suite-result.json - a record on disk, not the one inside the
    # zip being uploaded. A tampered zip then passed: the gate verified a file
    # nobody was deploying. The zip's own copy is read first; SUITE_RESULT is a
    # named override for the rollback path only.
    if [ -f "$DIR/suite-result.json" ]; then
      G9P_SUITE="$DIR/suite-result.json"
    else
      G9P_SUITE="${SUITE_RESULT:-/workspace/rota/suite-result.json}"
    fi
    if [ -z "$G9P_COMMIT" ]; then G9P_WHY="the artifact does not name the commit it was built from (no build-commit.txt, no BUILD_COMMIT)"
    elif [ ! -s "$G9P_SUITE" ]; then G9P_WHY="no suite result at $G9P_SUITE - there is no measurement to match this commit against"
    else
      G9P_SC=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(d.get("commit") or d.get("head") or "")' "$G9P_SUITE" 2>/dev/null || true)
      if [ -z "$G9P_SC" ]; then G9P_WHY="the suite result names no commit"
      elif [ "$G9P_SC" != "$G9P_COMMIT" ]; then G9P_WHY="deploy commit $G9P_COMMIT, suite commit $G9P_SC - the suite did not run on what is being deployed"
      fi
    fi
    if [ -n "$G9P_WHY" ]; then
      say "GATE 9 (pre-upload): REFUSED - $G9P_WHY. Nothing was uploaded."
      ledger_line "gate9-preupload" "$LABEL" "none" "$(basename "$ZIP")" "$ZIP_SHA" "$MAIN_SHA" "$MAIN_BYTES" "" "gate9 pre-upload state=refused reason=$G9P_WHY - the upload was not attempted"
      fail "GATE 9 refused before upload: $G9P_WHY"
    fi
    say "GATE 9 (pre-upload): the artifact names commit $G9P_COMMIT and the suite ran on it"
  fi
  if [ "$DRY" = "1" ]; then
    ledger_line "dry-run" "$LABEL" "none" "$(basename "$ZIP")" "$ZIP_SHA" "$MAIN_SHA" "$MAIN_BYTES" "none" "dry run: stopped after gate 9, nothing was uploaded"
    say "DRY RUN: stopped after gate 9. Nothing was uploaded. The live version is untouched."
    exit 0
  fi
  say "deploying..."
  OUT=$(npx --yes wrangler@4 deploy --config "$TMPCFG" 2>&1)
  RC=$?
  printf '%s\n' "$OUT" | tail -6
  [ $RC -eq 0 ] || fail "wrangler deploy failed (exit $RC)"
  VID=$(printf '%s\n' "$OUT" | grep -o 'Current Version ID: [0-9a-f-]*' | tail -1 | awk '{print $4}')
  [ -n "$VID" ] || fail "deploy printed no version id"
  ASSETS=$(printf '%s\n' "$OUT" | grep -oE 'Uploaded [0-9]+ file[s]? \([0-9]+ already uploaded\)' | tail -1)
  say "version: $VID   files in this build: $NFILES   upload line: ${ASSETS:-nothing to upload, content identical}"
fi

# GATE 5: prove what is being served, from outside, against the zip.
say "waiting for the served bundle to become the one just uploaded..."
GOT=""
for i in $(seq 1 20); do
  GOT=$(served_main_sha) || { sleep 3; continue; }
  [ "$GOT" = "$MAIN_SHA" ] && break
  sleep 3
done
[ "$GOT" = "$MAIN_SHA" ] || fail "served main.dart.js is $GOT but the zip carries $MAIN_SHA - the deploy did not land, or an older version is still answering"
# GATE 5 (main, 30 Dec 10:13): THE PROOF IS A NUMBER AND A TIME, NOT THE WORD "VERIFIED".
# Measured, not asserted: the sha the host served, the bytes it served, and the second the reading was taken, all three written
# into the ledger line. If the reading did not happen there is no line at all - an empty "VERIFIED" is worse than no line.
READ_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ)
GOT_BYTES=$(served_main_bytes 2>/dev/null || echo "")
[ -n "$GOT_BYTES" ] || fail "GATE 5: the host did not report a byte count for main.dart.js - the reading is not a measurement"
say "GATE 5 MEASURED: served main.dart.js sha256=$GOT bytes=$GOT_BYTES read_at=$READ_AT (zip carries $MAIN_SHA / $MAIN_BYTES bytes)"

# GATE 6: the noindex rules must be live, not just present in the directory.
served_headers || fail "no x-robots-tag on $DOMAIN/ - the _headers file did not take effect"
R=$(curl -4 -s --max-time 20 "$DOMAIN/robots.txt")
[ "$R" = "$(printf 'User-agent: *\nDisallow: /')" ] || fail "robots.txt is not the disallow-all body: [$R]"
say "VERIFIED noindex: x-robots-tag present on / and robots.txt disallows everything"

# GATE 7: the rest of the platform is untouched by this deploy.
RW=$(curl -4 -s --max-time 20 https://resuspass.com/api/build/worker || true)
case "$RW" in
  *app-shell-*) say "resuspass worker still reads: $RW" ;;
  *) fail "resuspass.com/api/build/worker did not answer with an app-shell build: $RW" ;;
esac

ledger_line "deploy" "$LABEL" "$VID" "$(basename "$ZIP")" "$ZIP_SHA" "$MAIN_SHA" "$MAIN_BYTES" "$GOT" "gate5 measured: served sha256=$GOT bytes=$GOT_BYTES read_at=$READ_AT; zip sha256=$MAIN_SHA bytes=$MAIN_BYTES"
say "ledger: $LEDGER"

# GATE 9 (main, 30 Dec 10:12): THE HASH THAT SHIPS IS THE HASH THE SUITE RAN ON, AND NOBODY TYPES IT.
# The deploy hash comes from the tree the zip was built from (build-commit.txt inside the artifact, or BUILD_COMMIT from the
# build lane's own record); the suite hash comes from its own result file. Different commits -> refused. A hash typed by hand
# into a report is not evidence.
DEPLOY_COMMIT="${BUILD_COMMIT:-$( [ -f "$DIR/build-commit.txt" ] && head -1 "$DIR/build-commit.txt" || true )}"
# THE ARTIFACT IS THE SUBJECT (main, 1 January 2027 11:13: any gate that judges an artifact reads its inputs from inside
# that artifact). This line used to default to /workspace/rota/suite-result.json - a record on disk. On 1 January the
# pre-upload gate read the artifact and passed while this one read the repo copy and refused a build whose own
# suite-result.json named the right commit. SUITE_RESULT stays as a named override for the rollback path only.
if [ -f "$DIR/suite-result.json" ]; then
  SUITE_FILE="$DIR/suite-result.json"
else
  SUITE_FILE="${SUITE_RESULT:-/workspace/rota/suite-result.json}"
fi
# GATE 9 HAS NO N/A (main, 31 Dec 13:11). Gate 8 asks a question that has no meaning on a web artifact; gate 9 asks a
# question that always has one - what code was this built from? "I don't know" is not an answer. A refusal here is a FACT
# ABOUT THIS DEPLOY and it is written to the ledger as one: the bytes are still measured and still serving, and the record
# says the artifact could not name its commit. From the next deploy on, an artifact without build-commit.txt and
# suite-result.json inside it is not deployable at all.
G9_WHY=""
if [ -z "$DEPLOY_COMMIT" ]; then G9_WHY="the artifact does not name the commit it was built from (no build-commit.txt, no BUILD_COMMIT)"
elif [ ! -s "$SUITE_FILE" ]; then G9_WHY="no suite result at $SUITE_FILE - there is no measurement to match this commit against"
else
  SC=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(d.get("commit") or d.get("head") or "")' "$SUITE_FILE" 2>/dev/null || true)
  if [ -z "$SC" ]; then G9_WHY="the suite result names no commit"
  elif [ "$SC" != "$DEPLOY_COMMIT" ]; then G9_WHY="deploy commit $DEPLOY_COMMIT, suite commit $SC - the suite did not run on what is being deployed"
  fi
fi
if [ -n "$G9_WHY" ]; then
  say "GATE 9: REFUSED - $G9_WHY"
  ledger_line "gate9" "$LABEL" "$VID" "$(basename "$ZIP")" "$ZIP_SHA" "$MAIN_SHA" "$MAIN_BYTES" "$GOT" "gate9 state=refused reason=$G9_WHY"
  fail "GATE 9 refused: $G9_WHY"
fi
say "GATE 9: deploy commit $DEPLOY_COMMIT == suite commit $SC"
ROTA_REPO="${ROTA_REPO:-/workspace/rota/repo}"
if ! git -C "$ROTA_REPO" rev-parse --git-dir >/dev/null 2>&1; then
  fail "GATE 9 refused: no git repository at $ROTA_REPO, so the commit $DEPLOY_COMMIT cannot be shown to exist. Matching the suite is not enough - two wrong values can agree."
fi
git -C "$ROTA_REPO" cat-file -e "$DEPLOY_COMMIT^{commit}" 2>/dev/null \
  || fail "GATE 9 refused: $DEPLOY_COMMIT is not a commit in $ROTA_REPO - a hash that names nothing is not a record"
say "GATE 9: $DEPLOY_COMMIT exists in $ROTA_REPO"
ledger_line "gate9" "$LABEL" "$VID" "$(basename "$ZIP")" "$ZIP_SHA" "$MAIN_SHA" "$MAIN_BYTES" "$GOT" "gate9 state=pass reason=deploy commit $DEPLOY_COMMIT == suite commit $SC and exists in $ROTA_REPO"

say "DONE $LABEL -> $VID"
