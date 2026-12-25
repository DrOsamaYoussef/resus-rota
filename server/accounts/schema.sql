-- Accounts and sessions for the department server. Step 1 of the plan: the
-- schema and the auth slice, nothing about months yet.
--
-- A department is the unit everything hangs off. A person is either the head,
-- who writes and approves, or a doctor, who reads. A session is a random token
-- the client holds; the table keeps its SHA-256, never the token itself, so a
-- copy of this database cannot be replayed as a login.

CREATE TABLE departments (
  id           TEXT PRIMARY KEY,
  name         TEXT NOT NULL,
  created_at   TEXT NOT NULL
);

CREATE TABLE users (
  id            TEXT PRIMARY KEY,
  department_id TEXT NOT NULL REFERENCES departments(id),
  email         TEXT NOT NULL,
  role          TEXT NOT NULL CHECK (role IN ('head', 'doctor')),
  -- PBKDF2-HMAC-SHA256, 210000 iterations, 16-byte salt. Format:
  -- pbkdf2$<iterations>$<salt-b64url>$<hash-b64url>
  password_hash TEXT NOT NULL,
  doctor_id     TEXT,
  created_at    TEXT NOT NULL,
  disabled_at   TEXT
);
CREATE UNIQUE INDEX users_email ON users(email);

-- A one-use invite. The row keeps the hash of the token in the link, so the
-- link cannot be reconstructed from the database.
CREATE TABLE invites (
  id            TEXT PRIMARY KEY,
  department_id TEXT NOT NULL REFERENCES departments(id),
  email         TEXT NOT NULL,
  doctor_id     TEXT,
  token_hash    TEXT NOT NULL,
  created_by    TEXT NOT NULL REFERENCES users(id),
  created_at    TEXT NOT NULL,
  expires_at    TEXT NOT NULL,
  accepted_at   TEXT
);
CREATE UNIQUE INDEX invites_token ON invites(token_hash);

CREATE TABLE sessions (
  id          TEXT PRIMARY KEY,
  user_id     TEXT NOT NULL REFERENCES users(id),
  token_hash  TEXT NOT NULL,
  created_at  TEXT NOT NULL,
  expires_at  TEXT NOT NULL,
  revoked_at  TEXT
);
CREATE UNIQUE INDEX sessions_token ON sessions(token_hash);
CREATE INDEX sessions_user ON sessions(user_id);
