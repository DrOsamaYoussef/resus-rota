# Resus-Rota server — package for deployment

## 0. Before any command: the worker's name must be free

**Check the account's worker list first. If `resus-rota-api` already exists, change
the name - do not deploy over it.** `wrangler deploy` with an existing name
replaces that worker, and on 28 December 2026 a deploy under the site's own name
took the site down for six minutes. The database name (`resus-rota`) is a
different thing and does not clash.

## 1. What this is

The rota's own database and its own worker, on the same Cloudflare account as the
platform and separate from it: no table, no binding, no name is shared.

- Database name: **`resus-rota`** (its own D1, not a table inside the platform's).
- Worker name: **`resus-rota-api`** (not the site's worker's name).
- Files: `schema.sql`, `wrangler.toml`, `worker.js`.

## 2. The commands, verbatim

```
# 1. create the database
npx wrangler d1 create resus-rota

# 2. take the database_id out of that output and put it in wrangler.toml,
#    replacing REPLACE_WITH_THE_ID_FROM_d1_create - from the command's output,
#    not from anywhere else.

# 3. apply the schema to the real database
npx wrangler d1 execute resus-rota --remote --file=schema.sql

# 4. the session secret (NOT in [vars] in production; the value in wrangler.toml
#    is for local development only, and a secret takes precedence over it)
npx wrangler secret put SESSION_SECRET

# 5. deploy
npx wrangler deploy
```

If step 4 is skipped, sessions are signed with an empty key — that is a live
security hole, not a degraded mode.

## 3. First thing to measure after deploy: /health

```
GET https://<worker>/health   ->  {"ok":true,"secret":true,"db":true}
```

`secret:false` or `db:false` means stop: the binding is missing and nothing else
measured after it means anything.

## 3b. Constants with an environment ceiling

Node is not Workers. A constant that has a limit in the runtime has that limit
written beside it here, so the next person does not learn it from a failed deploy:

- **Password hashing: PBKDF2-SHA256, `ROUNDS = 100000`.** Measured 28 December
  2026: 210,000 rounds ran under Node and failed on Workers; the deploy corrected
  it twice. The limit here is the worker's CPU budget, not the algorithm: raising
  the rounds raises the CPU each login spends, so it is not free to increase.
- **Password length: 8 characters minimum**, enforced by the worker.
- **Session lifetime: `SESSION_TTL_SECONDS` = 2592000** (30 days), carried in
  `[vars]`; the token itself is signed, not stored, so the TTL is the client's to
  honour until the secret rotates.

`./package.sh` refuses to build a package that carries 210000, and prints the
worker name and database name it is about to ship.

## 4. The six checks, with the number to confirm each one

1. **A month is written.** `POST /month` with a head's token answers 201 with
   `state: "draft"` and an id `<departmentId>|<yyyy>-<mm>`. Confirm: the id
   contains the head's own department.
2. **A month is read.** `GET /month?year=&month=` with the same token returns the
   document and its `document_sha256`.
3. **A doctor opens the approved month only.** With a doctor's token:
   `GET /doctor/month` returns the approved month (200). A draft month answers
   `{"error":"not_found"}` — not a draft, not an empty month.
4. **A request goes through.** `POST /request` with a doctor's token answers 201
   `state: "pending"`; `POST /approve` with the head's token sets it approved and
   writes an `approvals` row. Confirm: two rows, the request's state and the
   approval record.
5. **Isolation, both shapes.** An account in department A asking for department
   B's month gets 404, and the query is scoped to A (no B row read). An account
   that belongs to A and B reaches each when its token names that department, and
   a token naming C (which it does not belong to) answers 403.
6. **A doctor never learns another department exists.** A doctor added to A only:
   `GET /doctor/month` returns A's month; the same doctor's token naming B
   answers exactly `{"error":"not_a_member"}` with no department list and no other
   department named, and no query is sent for B's month. A doctor added to both
   gets `choose_department` with his own two, and reads the one he chooses.

## 5. What was measured before this package, and where

- `node worker_test.mjs` — 25 checks, all pass (routes, isolation, hashing,
  registration, login, membership, doctor's month).
- `./isolation_test.sh` — sqlite3: a session in A sees zero of B's approved
  months, B's own session sees one, a department cannot be recorded without an
  owner that is an account.
- `./smoke_d1.sh` — `wrangler dev` with a **local D1**: register, login, write a
  month, read it, approve it, add a doctor, the doctor logs in and reads the
  approved month, and a draft answers `not_found`. Output verbatim in the commit
  message of `77b67b9`.

Not measured before deploy: the remote D1 itself, and the app's own screens
talking to these routes (that wiring is in progress on the build lane).
