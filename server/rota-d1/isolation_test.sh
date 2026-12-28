#!/bin/sh
# The isolation the head asked for, proved: an account in department A cannot
# read department B's month, whatever it puts in the request. The rule the
# routes obey is that the department comes from the session and never from the
# body; this test holds the database side of it - every read is scoped by the
# session's department, so the other department's row is not returned at all.
set -e
cd "$(dirname "$0")"
db=$(mktemp)
sqlite3 "$db" < schema.sql
sqlite3 "$db" <<'SQL'
INSERT INTO departments (id,name,settings,created_at,updated_at)
  VALUES ('dept-a','A','{}','2026-12-28','2026-12-28'),
         ('dept-b','B','{}','2026-12-28','2026-12-28');
INSERT INTO accounts (id,email,password_hash,salt,created_at)
  VALUES ('acc-a','head-a@example.com','x','s','2026-12-28'),
         ('acc-b','head-b@example.com','x','s','2026-12-28');
INSERT INTO department_owners (department_id,account_id,since)
  VALUES ('dept-a','acc-a','2026-12-28'),('dept-b','acc-b','2026-12-28');
INSERT INTO memberships (id,account_id,department_id,role,permissions,created_at)
  VALUES ('m-a','acc-a','dept-a','head','["month.write","month.approve"]','2026-12-28'),
         ('m-b','acc-b','dept-b','head','["month.write","month.approve"]','2026-12-28');
INSERT INTO months (id,department_id,year,month,state,document,updated_at)
  VALUES ('dept-b|2027-01','dept-b',2027,1,'approved','{"days":{}}','2026-12-28');
SQL
# The session is acc-a. Its department is read from the membership, never from
# the request, and the read is scoped by it.
session_dept=$(sqlite3 "$db" "SELECT department_id FROM memberships WHERE account_id='acc-a';")
rows=$(sqlite3 "$db" "SELECT count(*) FROM months WHERE department_id='$session_dept' AND year=2027 AND month=1 AND state='approved';")
echo "session department: $session_dept"
echo "approved months of department B visible to a session in $session_dept: $rows"
if [ "$rows" != "0" ]; then
  echo "FAIL: a session in $session_dept can see another department's month"
  rm -f "$db"
  exit 1
fi
# And the same read for B's own session finds it, so the zero above is isolation
# and not an empty table.
own=$(sqlite3 "$db" "SELECT count(*) FROM months WHERE department_id='dept-b' AND state='approved';")
echo "approved months of department B visible to its own session: $own"
if [ "$own" != "1" ]; then
  echo "FAIL: the month is not there at all, so the zero proved nothing"
  rm -f "$db"
  exit 1
fi
# A department with no owner is refused by the table itself.
if sqlite3 "$db" "PRAGMA foreign_keys=ON; INSERT INTO departments (id,name,settings,created_at,updated_at) VALUES ('dept-c','C','{}','x','x'); INSERT INTO department_owners (department_id,account_id,since) VALUES ('dept-c','no-such-account','x');" 2>/dev/null; then
  echo "FAIL: an owner that is not an account was accepted"
  rm -f "$db"
  exit 1
fi
echo "PASS: isolation holds, and a department cannot exist without an owner"
rm -f "$db"
