#!/bin/bash
# What the tables hold, and whether an expired session is refused.
set -u
W=/tmp/node_modules/.bin/wrangler
B=http://127.0.0.1:8787
cd /tmp/accounts

$W dev --port 8787 --local > /tmp/accounts/dev2.log 2>&1 &
DEV=$!
trap 'kill $DEV 2>/dev/null' EXIT
for i in $(seq 1 60); do curl -s -m 2 "$B/health" >/dev/null 2>&1 && break; sleep 1; done

q() { $W d1 execute resus-rota-accounts --local --command "$1" 2>/dev/null | sed -n '/^\[/,$p'; }

echo "== users: what a password row looks like"
q "SELECT email, role, substr(password_hash,1,24) AS hash_prefix, length(password_hash) AS hash_len FROM users" \
  | jq -r '.[0].results[] | "  \(.email) role=\(.role) hash=\(.hash_prefix)... len=\(.hash_len)"'

echo "== sessions: hashes only"
q "SELECT count(*) AS sessions, sum(case when revoked_at is null then 1 else 0 end) AS live, max(length(token_hash)) AS token_hash_len FROM sessions" \
  | jq -r '.[0].results[] | "  sessions=\(.sessions) live=\(.live) token_hash_len=\(.token_hash_len)"'

echo "== a fresh login, then expire it by hand and ask again"
TOKEN=$(curl -s -X POST $B/auth/login -H 'content-type: application/json' \
  -d '{"email":"head@invented.test","password":"correct horse battery"}' | jq -r .token)
echo "  before expiry: $(curl -s -o /dev/null -w '%{http_code}' $B/auth/me -H "authorization: Bearer $TOKEN")"
q "UPDATE sessions SET expires_at = '2020-01-01T00:00:00.000Z' WHERE id = (SELECT id FROM sessions ORDER BY created_at DESC LIMIT 1)" >/dev/null
echo "  after expiry:  $(curl -s -o /dev/null -w '%{http_code}' $B/auth/me -H "authorization: Bearer $TOKEN") (expect 401)"

echo "== a disabled account cannot log in"
q "UPDATE users SET disabled_at = '2026-12-26T00:00:00.000Z' WHERE email = 'doctor@invented.test'" >/dev/null
echo "  login: $(curl -s -o /dev/null -w '%{http_code}' -X POST $B/auth/login -H 'content-type: application/json' -d '{"email":"doctor@invented.test","password":"another good password"}') (expect 401)"
q "UPDATE users SET disabled_at = NULL WHERE email = 'doctor@invented.test'" >/dev/null
echo "  login after re-enabling: $(curl -s -o /dev/null -w '%{http_code}' -X POST $B/auth/login -H 'content-type: application/json' -d '{"email":"doctor@invented.test","password":"another good password"}') (expect 200)"

echo "== nothing in the tables equals a raw token"
q "SELECT (SELECT count(*) FROM sessions WHERE token_hash = '$TOKEN') AS raw_session, (SELECT count(*) FROM invites WHERE token_hash IN (SELECT token_hash FROM invites)) AS invites_total" \
  | jq -r '.[0].results[] | "  rows whose token_hash is the raw token: \(.raw_session)"'
