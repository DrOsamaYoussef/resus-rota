#!/bin/bash
# Step 1 acceptance: accounts and sessions, on an invented department only.
set -u
W=/tmp/node_modules/.bin/wrangler
B=http://127.0.0.1:8787
cd /tmp/accounts

$W dev --port 8787 --local > /tmp/accounts/dev.log 2>&1 &
DEV=$!
trap 'kill $DEV 2>/dev/null' EXIT

for i in $(seq 1 60); do
  if curl -s -m 2 "$B/health" >/dev/null 2>&1; then break; fi
  sleep 1
done
echo "health: $(curl -s -m 5 $B/health)"

code() { curl -s -o /tmp/accounts/out.json -w "%{http_code}" "$@"; }
show() { echo "  -> $(cat /tmp/accounts/out.json | head -c 220)"; }

echo "== 1. create the invented department and its head"
c=$(code -X POST $B/auth/head -H 'content-type: application/json' \
  -d '{"department":"Invented Comparison Department","email":"head@invented.test","password":"correct horse battery"}')
echo "  status=$c"; show
HEAD_TOKEN=$(jq -r .token /tmp/accounts/out.json)

echo "== 2. login with the right password"
c=$(code -X POST $B/auth/login -H 'content-type: application/json' \
  -d '{"email":"head@invented.test","password":"correct horse battery"}')
echo "  status=$c"; show
LOGIN_TOKEN=$(jq -r .token /tmp/accounts/out.json)

echo "== 3. login with a wrong password"
c=$(code -X POST $B/auth/login -H 'content-type: application/json' \
  -d '{"email":"head@invented.test","password":"wrong horse battery"}')
echo "  status=$c"; show

echo "== 3b. login with an email that has no account (same answer as 3)"
c=$(code -X POST $B/auth/login -H 'content-type: application/json' \
  -d '{"email":"nobody@invented.test","password":"wrong horse battery"}')
echo "  status=$c"; show

echo "== 4. who am I, as the head"
c=$(code $B/auth/me -H "authorization: Bearer $LOGIN_TOKEN")
echo "  status=$c"; show

echo "== 5. the head invites a doctor"
c=$(code -X POST $B/auth/invite -H "authorization: Bearer $LOGIN_TOKEN" \
  -H 'content-type: application/json' -d '{"email":"doctor@invented.test","doctorId":"inv-1"}')
echo "  status=$c"; show
INVITE=$(jq -r .inviteToken /tmp/accounts/out.json)

echo "== 6. an invite token that is not the one issued"
c=$(code -X POST $B/auth/accept-invite -H 'content-type: application/json' \
  -d '{"token":"not-the-token","password":"another good password"}')
echo "  status=$c"; show

echo "== 7. the doctor accepts and sets a password"
c=$(code -X POST $B/auth/accept-invite -H 'content-type: application/json' \
  -d "{\"token\":\"$INVITE\",\"password\":\"another good password\"}")
echo "  status=$c"; show
DOC_TOKEN=$(jq -r .token /tmp/accounts/out.json)

echo "== 7b. the same invite a second time"
c=$(code -X POST $B/auth/accept-invite -H 'content-type: application/json' \
  -d "{\"token\":\"$INVITE\",\"password\":\"another good password\"}")
echo "  status=$c"; show

echo "== 8. who am I, as the doctor"
c=$(code $B/auth/me -H "authorization: Bearer $DOC_TOKEN")
echo "  status=$c"; show

echo "== 9. the doctor tries to invite"
c=$(code -X POST $B/auth/invite -H "authorization: Bearer $DOC_TOKEN" \
  -H 'content-type: application/json' -d '{"email":"x@invented.test"}')
echo "  status=$c"; show

echo "== 10. logout, then the old token"
c=$(code -X POST $B/auth/logout -H "authorization: Bearer $DOC_TOKEN")
echo "  status=$c"; show
c=$(code $B/auth/me -H "authorization: Bearer $DOC_TOKEN")
echo "  status=$c (expect 401)"; show

echo "== 11. what the tables actually hold"
$W d1 execute resus-rota-accounts --local --command \
 "SELECT email, role, substr(password_hash,1,22) AS hash_prefix, length(password_hash) AS hash_len FROM users" 2>/dev/null \
 | jq -r '.results[] | "  \(.email) role=\(.role) hash=\(.hash_prefix)... len=\(.hash_len)"'
$W d1 execute resus-rota-accounts --local --command \
 "SELECT count(*) AS sessions, sum(case when revoked_at is null then 1 else 0 end) AS live, length(max(token_hash)) AS token_hash_len FROM sessions" 2>/dev/null \
 | jq -r '.results[] | "  sessions=\(.sessions) live=\(.live) token_hash_len=\(.token_hash_len)"'
echo "== 12. no token in the clear anywhere"
$W d1 execute resus-rota-accounts --local --command \
 "SELECT (SELECT count(*) FROM sessions WHERE token_hash = '$DOC_TOKEN') AS doc_token_plain, (SELECT count(*) FROM invites WHERE token_hash = '$INVITE') AS invite_plain" 2>/dev/null \
 | jq -r '.results[] | "  matches for the raw tokens: doc=\(.doc_token_plain) invite=\(.invite_plain)"'
