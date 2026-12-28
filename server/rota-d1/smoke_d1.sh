#!/bin/bash
# The whole path on a real (local) D1 through the worker: register, write a month,
# read it, approve it, add a doctor, and the doctor reads the approved month.
set -u
PORT=8788
STAMP=$(date +%s)
npx --yes wrangler@latest dev --local --port $PORT --ip 127.0.0.1 > /tmp/wrangler.log 2>&1 &
WPID=$!
trap 'kill $WPID 2>/dev/null' EXIT
for i in $(seq 1 60); do
  if curl -s "http://127.0.0.1:$PORT/health" | grep -q '"ok"'; then break; fi
  sleep 1
done
say() { echo "== $1"; }
say "health"; curl -s "http://127.0.0.1:$PORT/health"; echo
say "register"
REG=$(curl -s -X POST "http://127.0.0.1:$PORT/register" -H 'content-type: application/json' \
  -d '{"email":"head-$STAMP@example.com","password":"a-long-password","name":"Head","departmentName":"Emergency"}')
echo "$REG"
DEPT=$(echo "$REG" | sed -n 's/.*"department_id":"\([^"]*\)".*/\1/p')
say "login"
LOGIN=$(curl -s -X POST "http://127.0.0.1:$PORT/login" -H 'content-type: application/json' \
  -d '{"email":"head-$STAMP@example.com","password":"a-long-password"}')
echo "$LOGIN"
TOKEN=$(echo "$LOGIN" | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
say "write a month"
curl -s -X POST "http://127.0.0.1:$PORT/month" -H "authorization: Bearer $TOKEN" \
  -H 'content-type: application/json' -d '{"year":2027,"month":1,"document":{"days":{"2027-01-01":["A"]}}}'; echo
say "read it back (draft)"
curl -s "http://127.0.0.1:$PORT/month?year=2027&month=1" -H "authorization: Bearer $TOKEN" | head -c 200; echo
say "approve it"
curl -s -X POST "http://127.0.0.1:$PORT/approve" -H "authorization: Bearer $TOKEN" \
  -H 'content-type: application/json' -d '{"subject_kind":"month","year":2027,"month":1,"decision":"approved"}'; echo
say "add a doctor"
curl -s -X POST "http://127.0.0.1:$PORT/member" -H "authorization: Bearer $TOKEN" \
  -H 'content-type: application/json' \
  -d '{"name":"Dr One","email":"doc-$STAMP@example.com","password":"a-long-password","targetShifts":18}'; echo
say "the doctor logs in and reads the approved month"
DLOGIN=$(curl -s -X POST "http://127.0.0.1:$PORT/login" -H 'content-type: application/json' \
  -d '{"email":"doc-$STAMP@example.com","password":"a-long-password"}')
echo "$DLOGIN"
DTOKEN=$(echo "$DLOGIN" | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
curl -s "http://127.0.0.1:$PORT/doctor/month" -H "authorization: Bearer $DTOKEN" | head -c 200; echo
say "a draft is never returned to a doctor"
curl -s -X POST "http://127.0.0.1:$PORT/month" -H "authorization: Bearer $TOKEN" \
  -H 'content-type: application/json' -d '{"year":2027,"month":2,"document":{"days":{}}}' > /dev/null
curl -s "http://127.0.0.1:$PORT/month?year=2027&month=2" -H "authorization: Bearer $DTOKEN"; echo
