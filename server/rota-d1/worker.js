// The rota's server: its own worker, its own database.
//
// The one rule every route obeys: the department comes from the session and
// never from the request. A body that carries department_id is not read, so an
// account in one department cannot reach another department's month by naming
// it - the isolation is structural, not a check that can be forgotten in a new
// route.
//
// Routes
//   POST /month                write a month (head only)
//   GET  /month?year&month     read a month (head: any state, doctor: approved only)
//   GET  /doctor/month         the newest approved month of the signed-in doctor
//   POST /request              submit a swap, a leave or a circumstance (doctor)
//   POST /approve              approve or refuse a month or a request (head only)


// Passwords are never stored and never leave the worker: PBKDF2-SHA256 with a
// per-account random salt, 100,000 rounds, compared in constant time. The client
// sends the password once, over TLS, and the worker keeps only the hash.
const ROUNDS = 100000;

async function hashPassword(password, saltHex) {
  const salt = Uint8Array.from(saltHex.match(/.{2}/g).map((h) => parseInt(h, 16)));
  const key = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode(password), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits(
    { name: 'PBKDF2', salt, iterations: ROUNDS, hash: 'SHA-256' }, key, 256);
  return [...new Uint8Array(bits)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

const newSalt = () =>
  [...crypto.getRandomValues(new Uint8Array(16))]
    .map((b) => b.toString(16).padStart(2, '0')).join('');

// POST /register  {email, password, name, departmentName}
// The first account of a department is its owner: it creates the department and
// is recorded in department_owners, so no department can exist without one.
async function register(request, env, db) {
  const body = await request.json();
  const email = String(body.email || '').trim().toLowerCase();
  const password = String(body.password || '');
  if (!email.includes('@') || password.length < 8) {
    return json({ error: 'email_or_password' }, 400);
  }
  const existing = await db.prepare('SELECT id FROM accounts WHERE email = ?1').bind(email).first();
  if (existing) return json({ error: 'email_taken' }, 409);
  const salt = newSalt();
  const accountId = crypto.randomUUID();
  const departmentId = crypto.randomUUID();
  const now = new Date().toISOString();
  await db.prepare(
    `INSERT INTO departments (id,name,settings,created_at,updated_at)
     VALUES (?1,?2,'{}',?3,?3)`).bind(departmentId, body.departmentName || '', now).run();
  await db.prepare(
    `INSERT INTO accounts (id,email,password_hash,salt,name,created_at)
     VALUES (?1,?2,?3,?4,?5,?6)`)
    .bind(accountId, email, await hashPassword(password, salt), salt, body.name || '', now).run();
  await db.prepare(
    'INSERT INTO department_owners (department_id,account_id,since) VALUES (?1,?2,?3)')
    .bind(departmentId, accountId, now).run();
  await db.prepare(
    `INSERT INTO memberships (id,account_id,department_id,role,permissions,created_at)
     VALUES (?1,?2,?3,'head','["month.write","month.approve","member.write"]',?4)`)
    .bind(crypto.randomUUID(), accountId, departmentId, now).run();
  return json({ account_id: accountId, department_id: departmentId, role: 'head' }, 201);
}

// POST /login  {email, password, departmentId?}
// The department is chosen here, from the account's own memberships: a request
// that names a department the account does not belong to is refused, and with no
// department named the account's only membership is used.
async function login(request, env, db) {
  const body = await request.json();
  const email = String(body.email || '').trim().toLowerCase();
  const row = await db.prepare(
    'SELECT id, password_hash, salt FROM accounts WHERE email = ?1').bind(email).first();
  // One answer for a wrong address and a wrong password: the worker does not say
  // which accounts exist.
  const refused = () => json({ error: 'email_or_password' }, 401);
  if (!row) return refused();
  const attempt = await hashPassword(String(body.password || ''), row.salt);
  let diff = 0;
  const a = attempt, b = row.password_hash;
  if (a.length !== b.length) return refused();
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  if (diff !== 0) return refused();
  const memberships = await db.prepare(
    'SELECT department_id, role FROM memberships WHERE account_id = ?1').bind(row.id).all();
  const list = (memberships.results || []);
  const chosen = body.departmentId
    ? list.find((m) => m.department_id === body.departmentId)
    : (list.length === 1 ? list[0] : null);
  if (!chosen) {
    return json({ error: body.departmentId ? 'not_a_member' : 'choose_department',
      departments: list.map((m) => m.department_id) }, 403);
  }
  await db.prepare('UPDATE accounts SET last_seen_at = ?1 WHERE id = ?2')
    .bind(new Date().toISOString(), row.id).run();
  const token = `${row.id}:${chosen.department_id}.` +
    await hmac(`${row.id}:${chosen.department_id}`, env.SESSION_SECRET || '');
  return json({ token, department_id: chosen.department_id, role: chosen.role });
}

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8' },
  });

// The session is a bearer token: `<accountId>:<departmentId>.<signature>`. It
// names the department the account is working in, and the signature is an HMAC
// over both with the worker's secret. A token cannot be made up, cannot be moved
// to another account, and cannot be pointed at a department the account does not
// belong to: the membership is looked up for exactly the department the token
// names, and a token naming one the account is not a member of answers 403.
async function sessionOf(request, env) {
  const header = request.headers.get('authorization') || '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  const dot = token.lastIndexOf('.');
  if (dot <= 0) return null;
  const claims = token.slice(0, dot);
  const signature = token.slice(dot + 1);
  const colon = claims.indexOf(':');
  if (colon <= 0) return null;
  const accountId = claims.slice(0, colon);
  const departmentId = claims.slice(colon + 1);
  const expected = await hmac(claims, env.SESSION_SECRET || '');
  if (signature.length !== expected.length) return null;
  let diff = 0;
  for (let i = 0; i < expected.length; i++) {
    diff |= signature.charCodeAt(i) ^ expected.charCodeAt(i);
  }
  if (diff !== 0) return null;
  return { accountId, departmentId };
}

async function hmac(value, secret) {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(value));
  return [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

// Who the session is, and where it belongs. One query, one place: every route
// takes its department from here.
async function memberOf(db, session) {
  if (!session) return null;
  const row = await db
    .prepare(
      `SELECT m.account_id, m.department_id, m.role, m.permissions, m.doctor_id
         FROM memberships m WHERE m.account_id = ?1 AND m.department_id = ?2`,
    )
    .bind(session.accountId, session.departmentId)
    .first();
  if (!row) return null;
  return {
    accountId: row.account_id,
    departmentId: row.department_id,
    role: row.role,
    permissions: JSON.parse(row.permissions || '[]'),
    doctorId: row.doctor_id,
  };
}

const may = (member, permission) =>
  member && (member.permissions.includes(permission) || member.role === 'head');

export async function handle(request, env) {
  const url = new URL(request.url);
  const db = env.DB;
  if (url.pathname === '/health') return json({ ok: true, secret: !!env.SESSION_SECRET, db: !!env.DB });
  // The two doors that need no session.
  if (url.pathname === '/register' && request.method === 'POST') return register(request, env, db);
  if (url.pathname === '/login' && request.method === 'POST') return login(request, env, db);
  const session = await sessionOf(request, env);
  if (!session) return json({ error: 'no_session' }, 401);
  const member = await memberOf(db, session);
  // A signed session naming a department the account is not a member of is a
  // refusal, not a fallback to another department.
  if (!member) return json({ error: 'not_a_member' }, 403);

  // Write a month. The department is the session's; a department_id in the body
  // is ignored, on purpose.
  if (url.pathname === '/month' && request.method === 'POST') {
    if (!may(member, 'month.write')) return json({ error: 'forbidden' }, 403);
    const body = await request.json();
    const document = JSON.stringify(body.document ?? {});
    const digest = await hmac(document, 'sha256-not-secret');
    const id = `${member.departmentId}|${body.year}-${String(body.month).padStart(2, '0')}`;
    await db
      .prepare(
        `INSERT INTO months (id, department_id, year, month, state, document, document_sha256, updated_at)
         VALUES (?1, ?2, ?3, ?4, 'draft', ?5, ?6, datetime('now'))
         ON CONFLICT(id) DO UPDATE SET document = ?5, document_sha256 = ?6,
           state = CASE WHEN months.state = 'approved' THEN months.state ELSE 'draft' END,
           updated_at = datetime('now')`,
      )
      .bind(id, member.departmentId, body.year, body.month, document, digest)
      .run();
    return json({ id, department_id: member.departmentId, state: 'draft' }, 201);
  }

  if (url.pathname === '/month' && request.method === 'GET') {
    const year = Number(url.searchParams.get('year'));
    const month = Number(url.searchParams.get('month'));
    const doctor = member.role === 'doctor';
    const row = await db
      .prepare(
        `SELECT id, department_id, year, month, state, document, document_sha256, approved_at
           FROM months
          WHERE department_id = ?1 AND year = ?2 AND month = ?3
            ${doctor ? "AND state = 'approved'" : ''}`,
      )
      .bind(member.departmentId, year, month)
      .first();
    if (!row) return json({ error: 'not_found' }, 404);
    return json({ month: { ...row, document: JSON.parse(row.document) } });
  }


  // Adding a doctor: the doctor row and his membership are created in the
  // session's department, and a department_id in the body is not read. A head who
  // runs two departments adds the same person to each separately; a doctor added
  // to one never learns the other exists.
  if (url.pathname === '/member' && request.method === 'POST') {
    if (!may(member, 'member.write')) return json({ error: 'forbidden' }, 403);
    const body = await request.json();
    const email = String(body.email || '').trim().toLowerCase();
    const password = String(body.password || '');
    if (!email.includes('@') || password.length < 8) {
      return json({ error: 'email_or_password' }, 400);
    }
    const now = new Date().toISOString();
    const doctorId = crypto.randomUUID();
    await db
      .prepare(
        `INSERT INTO doctors (id, department_id, name, role, email, target_shifts, created_at, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?7)`,
      )
      .bind(doctorId, member.departmentId, body.name || '', body.role || '',
        email, Number(body.targetShifts || 0), now)
      .run();
    // An account for the doctor if the address is new; otherwise the existing
    // account gains a membership here. Either way the membership is this
    // department's.
    let account = await db.prepare('SELECT id FROM accounts WHERE email = ?1').bind(email).first();
    let accountId = account && account.id;
    if (!accountId) {
      accountId = crypto.randomUUID();
      const salt = newSalt();
      await db
        .prepare(
          `INSERT INTO accounts (id, email, password_hash, salt, name, created_at)
           VALUES (?1, ?2, ?3, ?4, ?5, ?6)`,
        )
        .bind(accountId, email, await hashPassword(password, salt), salt, body.name || '', now)
        .run();
    }
    await db
      .prepare(
        `INSERT INTO memberships (id, account_id, department_id, role, permissions, doctor_id, created_at)
         VALUES (?1, ?2, ?3, 'doctor', '[]', ?4, ?5)
         ON CONFLICT(account_id, department_id) DO UPDATE SET doctor_id = ?4`,
      )
      .bind(crypto.randomUUID(), accountId, member.departmentId, doctorId, now)
      .run();
    return json({ doctor_id: doctorId, account_id: accountId, department_id: member.departmentId }, 201);
  }

  // The doctor's month: the month he asked for, and only if it is approved, in
  // his own department. A month that is not there, or is not approved, answers
  // not_found - it never falls back to another month, because a doctor handed
  // January when he asked for February is being shown a month he did not choose.
  // With no year and month given, the newest approved month is the answer.
  if (url.pathname === '/doctor/month' && request.method === 'GET') {
    if (!member.doctorId) return json({ error: 'not_a_doctor' }, 403);
    const askedYear = url.searchParams.get('year');
    const askedMonth = url.searchParams.get('month');
    const scoped = askedYear !== null && askedMonth !== null;
    const row = await db
      .prepare(
        `SELECT id, year, month, document, document_sha256, approved_at
           FROM months
          WHERE department_id = ?1 AND state = 'approved'
            ${scoped ? 'AND year = ?2 AND month = ?3' : ''}
          ORDER BY year DESC, month DESC LIMIT 1`,
      )
      .bind(...(scoped
        ? [member.departmentId, Number(askedYear), Number(askedMonth)]
        : [member.departmentId]))
      .first();
    if (!row) return json({ error: 'not_found' }, 404);
    return json({ month: { ...row, document: JSON.parse(row.document) } });
  }

  if (url.pathname === '/request' && request.method === 'POST') {
    if (!member.doctorId) return json({ error: 'not_a_doctor' }, 403);
    const body = await request.json();
    const id = crypto.randomUUID();
    await db
      .prepare(
        `INSERT INTO requests (id, department_id, doctor_id, kind, payload, state, created_at)
         VALUES (?1, ?2, ?3, ?4, ?5, 'pending', datetime('now'))`,
      )
      .bind(id, member.departmentId, member.doctorId, body.kind, JSON.stringify(body.payload ?? {}))
      .run();
    return json({ id, state: 'pending' }, 201);
  }

  if (url.pathname === '/approve' && request.method === 'POST') {
    if (!may(member, 'month.approve')) return json({ error: 'forbidden' }, 403);
    const body = await request.json();
    const kind = body.subject_kind;
    if (kind === 'month') {
      // Approved inside the session's department, and nowhere else.
      const result = await db
        .prepare(
          `UPDATE months SET state = 'approved', approved_by = ?1, approved_at = datetime('now')
            WHERE department_id = ?2 AND year = ?3 AND month = ?4`,
        )
        .bind(member.accountId, member.departmentId, body.year, body.month)
        .run();
      if (!result.meta || result.meta.changes === 0) return json({ error: 'not_found' }, 404);
    } else if (kind === 'request') {
      const result = await db
        .prepare(
          `UPDATE requests SET state = ?1, decided_by = ?2, decided_at = datetime('now'), decision_note = ?3
            WHERE id = ?4 AND department_id = ?5`,
        )
        .bind(body.decision, member.accountId, body.note ?? '', body.subject_id, member.departmentId)
        .run();
      if (!result.meta || result.meta.changes === 0) return json({ error: 'not_found' }, 404);
    } else {
      return json({ error: 'unknown_subject' }, 400);
    }
    await db
      .prepare(
        `INSERT INTO approvals (id, subject_kind, subject_id, account_id, decision, note, at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, datetime('now'))`,
      )
      .bind(crypto.randomUUID(), kind, body.subject_id ?? `${body.year}-${body.month}`, member.accountId, body.decision ?? 'approved', body.note ?? '')
      .run();
    return json({ ok: true });
  }

  return json({ error: 'not_found' }, 404);
}

export default { fetch: handle };
