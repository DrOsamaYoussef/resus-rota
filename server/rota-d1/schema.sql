-- Resus-Rota, its own database. Not the platform's: no table here is shared with
-- any other product, and nothing here is read by anything else.
--
-- D1 (SQLite). The reason is the shape of the data, not taste: a month is read
-- by department and state, a doctor reads only his approved month, a request is
-- joined to the month it touches, and an approval must land as one transaction.
-- KV has no queries and no transactions, and an approval read from a KV that has
-- not settled is exactly the failure the doctor side must never have.

PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS departments (
  id            TEXT PRIMARY KEY,
  name          TEXT NOT NULL,
  hospital      TEXT NOT NULL DEFAULT '',
  head_name     TEXT NOT NULL DEFAULT '',
  settings      TEXT NOT NULL,
  settings_version INTEGER NOT NULL DEFAULT 0,
  created_at    TEXT NOT NULL,
  updated_at    TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS doctors (
  id            TEXT PRIMARY KEY,
  department_id TEXT NOT NULL REFERENCES departments(id) ON DELETE CASCADE,
  name          TEXT NOT NULL,
  role          TEXT NOT NULL DEFAULT '',
  email         TEXT,
  target_shifts INTEGER NOT NULL DEFAULT 0,
  start_date    TEXT,
  left_date     TEXT,
  active        INTEGER NOT NULL DEFAULT 1,
  created_at    TEXT NOT NULL,
  updated_at    TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS doctors_by_department ON doctors(department_id);
CREATE UNIQUE INDEX IF NOT EXISTS doctors_by_email ON doctors(email) WHERE email IS NOT NULL;

-- One account, one identity. The password is never stored: only a hash and its
-- salt, and the hash is made by the service, never by the client.
--
-- The account carries no department. Where an account belongs and what it may do
-- lives in `memberships`, because that is the question every route asks: "which
-- department is this session in, and in what role".
CREATE TABLE IF NOT EXISTS accounts (
  id            TEXT PRIMARY KEY,
  email         TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  salt          TEXT NOT NULL,
  name          TEXT NOT NULL DEFAULT '',
  created_at    TEXT NOT NULL,
  last_seen_at  TEXT
);

-- Who belongs to which department, and as what.
--
-- `permissions` is a column and not a branch in the code: a role is a row of
-- what it may do, so adding a permission is a row, not a release.
CREATE TABLE IF NOT EXISTS memberships (
  id            TEXT PRIMARY KEY,
  account_id    TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  department_id TEXT NOT NULL REFERENCES departments(id) ON DELETE CASCADE,
  role          TEXT NOT NULL,              -- 'head' | 'doctor'
  permissions   TEXT NOT NULL DEFAULT '[]', -- JSON list, read by the routes
  doctor_id     TEXT REFERENCES doctors(id) ON DELETE SET NULL,
  created_at    TEXT NOT NULL,
  -- One row per account per department: a head may run more than one department,
  -- and a doctor may work in more than one. The active one is the department the
  -- session carries, and only after this table says the account belongs there.
  UNIQUE (account_id, department_id)
);
CREATE INDEX IF NOT EXISTS memberships_by_department ON memberships(department_id, role);

-- The department has an owner: the account that made it. A department with no
-- owner is a department nobody can enter, and this table refuses to record one.
CREATE TABLE IF NOT EXISTS department_owners (
  department_id TEXT PRIMARY KEY REFERENCES departments(id) ON DELETE CASCADE,
  account_id    TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
  since         TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS months (
  id            TEXT PRIMARY KEY,
  department_id TEXT NOT NULL REFERENCES departments(id) ON DELETE CASCADE,
  year          INTEGER NOT NULL,
  month         INTEGER NOT NULL,
  state         TEXT NOT NULL,
  document      TEXT NOT NULL,
  -- The hash of the document as it was approved. Any change after approval -
  -- a rebuild, a hand edit, a different serializer - shows at once: the bytes
  -- no longer hash to the signed value.
  document_sha256 TEXT,
  revision      INTEGER NOT NULL DEFAULT 1,
  approved_by   TEXT,
  approved_at   TEXT,
  updated_at    TEXT NOT NULL,
  UNIQUE (department_id, year, month)
);
CREATE INDEX IF NOT EXISTS months_by_state ON months(department_id, state, year, month);

CREATE TABLE IF NOT EXISTS requests (
  id            TEXT PRIMARY KEY,
  department_id TEXT NOT NULL REFERENCES departments(id) ON DELETE CASCADE,
  doctor_id     TEXT NOT NULL REFERENCES doctors(id) ON DELETE CASCADE,
  kind          TEXT NOT NULL,
  payload       TEXT NOT NULL,
  state         TEXT NOT NULL,
  decided_by    TEXT,
  decided_at    TEXT,
  decision_note TEXT,
  created_at    TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS requests_open ON requests(department_id, state, created_at);

CREATE TABLE IF NOT EXISTS approvals (
  id            TEXT PRIMARY KEY,
  subject_kind  TEXT NOT NULL,
  subject_id    TEXT NOT NULL,
  account_id    TEXT REFERENCES accounts(id) ON DELETE SET NULL,
  decision      TEXT NOT NULL,
  note          TEXT NOT NULL DEFAULT '',
  at            TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS approvals_by_subject ON approvals(subject_kind, subject_id);
