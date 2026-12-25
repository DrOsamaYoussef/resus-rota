# Accounts and sessions

Step 1 of the plan: a department, its people, and how they sign in. No months,
no engine, no deploy yet.

- `schema.sql` - departments, users, invites, sessions.
- `worker.js` - the auth endpoints: create a department and its head, log in,
  log out, who am I, invite a doctor, accept the invite.
- `wrangler.jsonc` - the Worker and its D1 binding, for local runs.
- `check-auth.sh`, `check-storage.sh` - the acceptance runs, on an invented
  department only.

What the tables never hold: a password in the clear (PBKDF2-HMAC-SHA256,
210000 iterations, a random salt per account), a session token in the clear
(the row keeps its SHA-256), or an invite token in the clear.

Run locally:

    npx wrangler d1 execute resus-rota-accounts --local --file=schema.sql
    bash check-auth.sh
    bash check-storage.sh
