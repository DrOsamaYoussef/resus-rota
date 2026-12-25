// Accounts and sessions. Step 1 of the plan: no months, no engine, no deploy.
//
// Endpoints
//   POST /auth/head            create a department and its head   {department, email, password}
//   POST /auth/login           email + password -> session token  {email, password}
//   POST /auth/logout          revoke the session                 Authorization: Bearer <token>
//   GET  /auth/me              who the session belongs to         Authorization: Bearer <token>
//   POST /auth/invite          head invites a doctor              {email, doctorId}
//   POST /auth/accept-invite   doctor sets a password             {token, password}
//
// What the tables never hold: a password in the clear, a session token in the
// clear, an invite token in the clear.

const ITERATIONS = 210000;
const SESSION_HOURS = 12;
const INVITE_HOURS = 72;

const enc = new TextEncoder();

function b64url(bytes) {
  let s = "";
  for (const b of new Uint8Array(bytes)) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function randomToken(n = 32) {
  return b64url(crypto.getRandomValues(new Uint8Array(n)));
}

async function sha256Hex(text) {
  const d = await crypto.subtle.digest("SHA-256", enc.encode(text));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function hashPassword(password, saltB64, iterations) {
  const salt = Uint8Array.from(atob(saltB64.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("raw", enc.encode(password), "PBKDF2", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt, iterations, hash: "SHA-256" }, key, 256);
  return b64url(new Uint8Array(bits));
}

async function makePasswordHash(password) {
  const salt = b64url(crypto.getRandomValues(new Uint8Array(16)));
  const hash = await hashPassword(password, salt, ITERATIONS);
  return `pbkdf2$${ITERATIONS}$${salt}$${hash}`;
}

// Constant-time comparison, so a wrong password and a wrong hash do not differ
// in how long they take to say no.
function sameString(a, b) {
  if (a.length !== b.length) return false;
  let out = 0;
  for (let i = 0; i < a.length; i++) out |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return out === 0;
}

async function checkPassword(password, stored) {
  const parts = String(stored).split("$");
  if (parts.length !== 4 || parts[0] !== "pbkdf2") return false;
  const iterations = parseInt(parts[1], 10);
  const got = await hashPassword(password, parts[2], iterations);
  return sameString(got, parts[3]);
}

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });
}

function nowIso() { return new Date().toISOString(); }
function plusHours(h) { return new Date(Date.now() + h * 3600e3).toISOString(); }

function badRequest(why) { return json({ error: why }, 400); }
function unauthorized(why = "no session") { return json({ error: why }, 401); }
function forbidden(why = "not allowed") { return json({ error: why }, 403); }

async function readJson(request) {
  try { return await request.json(); } catch { return null; }
}

function validEmail(email) {
  return typeof email === "string" && /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email);
}

function strongEnough(password) {
  return typeof password === "string" && password.length >= 10;
}

async function sessionOf(request, env) {
  const header = request.headers.get("authorization") || "";
  const m = header.match(/^Bearer\s+(.+)$/i);
  if (!m) return null;
  const hash = await sha256Hex(m[1]);
  const row = await env.DB.prepare(
    `SELECT s.id AS session_id, s.expires_at, s.revoked_at,
            u.id, u.department_id, u.email, u.role, u.doctor_id, u.disabled_at
       FROM sessions s JOIN users u ON u.id = s.user_id
      WHERE s.token_hash = ?`).bind(hash).first();
  if (!row) return null;
  if (row.revoked_at) return null;
  if (row.disabled_at) return null;
  if (new Date(row.expires_at).getTime() <= Date.now()) return null;
  return row;
}

async function startSession(env, userId) {
  const token = randomToken();
  await env.DB.prepare(
    `INSERT INTO sessions (id, user_id, token_hash, created_at, expires_at)
     VALUES (?, ?, ?, ?, ?)`).bind(
    crypto.randomUUID(), userId, await sha256Hex(token), nowIso(), plusHours(SESSION_HOURS)).run();
  return { token, expiresAt: plusHours(SESSION_HOURS) };
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname;

    if (path === "/health") return json({ ok: true, step: "accounts", schema: 1 });

    // ---- create a department and its head (the first account of a department)
    if (path === "/auth/head" && request.method === "POST") {
      const body = await readJson(request);
      if (!body) return badRequest("body must be json");
      const { department, email, password } = body;
      if (!department || typeof department !== "string") return badRequest("department is required");
      if (!validEmail(email)) return badRequest("email is not an email");
      if (!strongEnough(password)) return badRequest("password must be at least 10 characters");

      const taken = await env.DB.prepare("SELECT id FROM users WHERE email = ?").bind(email.toLowerCase()).first();
      if (taken) return badRequest("that email already has an account");

      const departmentId = crypto.randomUUID();
      const userId = crypto.randomUUID();
      await env.DB.batch([
        env.DB.prepare("INSERT INTO departments (id, name, created_at) VALUES (?, ?, ?)")
          .bind(departmentId, department, nowIso()),
        env.DB.prepare(
          `INSERT INTO users (id, department_id, email, role, password_hash, created_at)
           VALUES (?, ?, ?, 'head', ?, ?)`)
          .bind(userId, departmentId, email.toLowerCase(), await makePasswordHash(password), nowIso()),
      ]);
      const session = await startSession(env, userId);
      return json({ departmentId, userId, role: "head", ...session }, 201);
    }

    // ---- login
    if (path === "/auth/login" && request.method === "POST") {
      const body = await readJson(request);
      if (!body) return badRequest("body must be json");
      const email = String(body.email || "").toLowerCase();
      const row = await env.DB.prepare(
        "SELECT id, password_hash, disabled_at FROM users WHERE email = ?").bind(email).first();
      // Same answer whether the email is unknown or the password is wrong.
      if (!row || row.disabled_at) return unauthorized("email or password is wrong");
      if (!(await checkPassword(String(body.password || ""), row.password_hash))) {
        return unauthorized("email or password is wrong");
      }
      const session = await startSession(env, row.id);
      return json({ ...session });
    }

    // ---- who am I
    if (path === "/auth/me" && request.method === "GET") {
      const s = await sessionOf(request, env);
      if (!s) return unauthorized();
      const dep = await env.DB.prepare("SELECT name FROM departments WHERE id = ?")
        .bind(s.department_id).first();
      return json({
        userId: s.id, email: s.email, role: s.role, doctorId: s.doctor_id,
        departmentId: s.department_id, department: dep ? dep.name : null,
        sessionExpiresAt: s.expires_at,
      });
    }

    // ---- logout
    if (path === "/auth/logout" && request.method === "POST") {
      const s = await sessionOf(request, env);
      if (!s) return unauthorized();
      await env.DB.prepare("UPDATE sessions SET revoked_at = ? WHERE id = ?")
        .bind(nowIso(), s.session_id).run();
      return json({ revoked: true });
    }

    // ---- a head invites a doctor
    if (path === "/auth/invite" && request.method === "POST") {
      const s = await sessionOf(request, env);
      if (!s) return unauthorized();
      if (s.role !== "head") return forbidden("only the head invites");
      const body = await readJson(request);
      if (!body) return badRequest("body must be json");
      if (!validEmail(body.email)) return badRequest("email is not an email");
      const existing = await env.DB.prepare("SELECT id FROM users WHERE email = ?")
        .bind(String(body.email).toLowerCase()).first();
      if (existing) return badRequest("that email already has an account");

      const token = randomToken();
      await env.DB.prepare(
        `INSERT INTO invites (id, department_id, email, doctor_id, token_hash, created_by, created_at, expires_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)`).bind(
        crypto.randomUUID(), s.department_id, String(body.email).toLowerCase(),
        body.doctorId || null, await sha256Hex(token), s.id, nowIso(), plusHours(INVITE_HOURS)).run();
      // The token is returned once, to be put in the link. Only its hash is stored.
      return json({ inviteToken: token, expiresAt: plusHours(INVITE_HOURS) }, 201);
    }

    // ---- a doctor accepts the invite and sets a password
    if (path === "/auth/accept-invite" && request.method === "POST") {
      const body = await readJson(request);
      if (!body) return badRequest("body must be json");
      if (!strongEnough(body.password)) return badRequest("password must be at least 10 characters");
      const hash = await sha256Hex(String(body.token || ""));
      const invite = await env.DB.prepare(
        `SELECT * FROM invites WHERE token_hash = ?`).bind(hash).first();
      if (!invite) return unauthorized("invite is not valid");
      if (invite.accepted_at) return unauthorized("invite was already used");
      if (new Date(invite.expires_at).getTime() <= Date.now()) return unauthorized("invite expired");

      const userId = crypto.randomUUID();
      await env.DB.batch([
        env.DB.prepare(
          `INSERT INTO users (id, department_id, email, role, password_hash, doctor_id, created_at)
           VALUES (?, ?, ?, 'doctor', ?, ?, ?)`).bind(
          userId, invite.department_id, invite.email, await makePasswordHash(body.password),
          invite.doctor_id, nowIso()),
        env.DB.prepare("UPDATE invites SET accepted_at = ? WHERE id = ?").bind(nowIso(), invite.id),
      ]);
      const session = await startSession(env, userId);
      return json({ userId, role: "doctor", ...session }, 201);
    }

    return json({ error: "not found" }, 404);
  },
};
