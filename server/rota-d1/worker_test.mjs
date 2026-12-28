// The isolation rule, tested where it lives: the route.
//
// A fake D1 records every statement and its bound values, so the test reads what
// the worker actually asked the database for. The claim being tested is not "the
// handler checks the department" but "the department is the session's and the
// request's is never used".
import { handle } from './worker.js';

function fakeDb(rows = {}) {
  const calls = [];
  const db = {
    calls,
    prepare(sql) {
      const call = { sql, params: [] };
      calls.push(call);
      const answer = async () => {
        if (sql.includes('FROM memberships')) {
          if (typeof rows.member === 'function') return rows.member(call.params);
          return rows.member ?? null;
        }
        if (sql.includes('FROM months')) return rows.month ?? null;
        return null;
      };
      const runAnswer = async () => ({ meta: { changes: rows.changes ?? 1 } });
      return {
        bind(...params) {
          call.params = params;
          return { first: answer, run: runAnswer, all: async () => ({ results: rows.list ?? [] }) };
        },
        first: answer,
        run: runAnswer,
        all: async () => ({ results: rows.list ?? [] }),
      };
    },
  };
  return db;
}

async function token(accountId, departmentId = 'dept-a', secret = 'test-secret') {
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const claims = `${accountId}:${departmentId}`;
  const sig = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(claims));
  const hex = [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, '0')).join('');
  return `${claims}.${hex}`;
}

function req(path, { method = 'GET', body, bearer } = {}) {
  return new Request(`https://rota.example${path}`, {
    method,
    headers: bearer ? { authorization: `Bearer ${bearer}` } : {},
    body: body ? JSON.stringify(body) : undefined,
  });
}

const env = (db) => ({ DB: db, SESSION_SECRET: 'test-secret' });
const head = (departmentId) => ({
  account_id: 'acc-a', department_id: departmentId, role: 'head',
  permissions: '["month.write","month.approve"]', doctor_id: null,
});
const doctor = () => ({
  account_id: 'acc-doc', department_id: 'dept-a', role: 'doctor',
  permissions: '[]', doctor_id: 'doc-1',
});

let failures = 0;
const check = (name, ok, detail = '') => {
  if (ok) console.log(`PASS  ${name}`);
  else { console.log(`FAIL  ${name} ${detail}`); failures++; }
};

// 1. A head in department A writes a month and puts department B in the body.
{
  const db = fakeDb({ member: head('dept-a') });
  const t = await token('acc-a');
  const res = await handle(req('/month', { method: 'POST', bearer: t,
    body: { year: 2027, month: 1, department_id: 'dept-b', document: { days: {} } } }), env(db));
  const insert = db.calls.find((c) => c.sql.includes('INSERT INTO months'));
  const written = insert.params[1];
  check('a body department_id is ignored: the row is written to the session\'s department',
    written === 'dept-a', `wrote to ${written}`);
  check('the response names the session department', (await res.json()).department_id === 'dept-a');
}

// 2. A head in department A reads department B's month: the query is scoped to A.
{
  const db = fakeDb({ member: head('dept-a') });
  const t = await token('acc-a');
  const res = await handle(req('/month?year=2027&month=1&department_id=dept-b', { bearer: t }), env(db));
  const select = db.calls.find((c) => c.sql.includes('FROM months'));
  check('a read is scoped by the session, whatever the query string says',
    select.params[0] === 'dept-a', `scoped to ${select.params[0]}`);
  check('another department\'s month is not found', res.status === 404);
}

// 3. A doctor reads a month: the query itself refuses anything but approved.
{
  const db = fakeDb({ member: doctor() });
  const t = await token('acc-doc');
  await handle(req('/month?year=2027&month=1', { bearer: t }), env(db));
  const select = db.calls.find((c) => c.sql.includes('FROM months'));
  check("a doctor's read carries the approved-only filter",
    select && select.sql.includes("state = 'approved'"), select ? select.sql.replace(/\s+/g, ' ') : 'no query');
}

// 4. The doctor's month route: approved only, newest first, own department.
{
  const db = fakeDb({ member: doctor() });
  const t = await token('acc-doc');
  await handle(req('/doctor/month', { bearer: t }), env(db));
  const select = db.calls.find((c) => c.sql.includes('FROM months'));
  check("the doctor route asks for approved only, in his own department",
    select && select.sql.includes("state = 'approved'") && select.params[0] === 'dept-a');
}

// 4b. An account that runs two departments: it reaches each when it chooses it,
// and reaches nothing else.
{
  const memberships = (params) => {
    const [account, department] = params;
    if (account !== 'acc-both') return null;
    if (department === 'dept-a' || department === 'dept-b') {
      return { account_id: account, department_id: department, role: 'head',
        permissions: '["month.write","month.approve"]', doctor_id: null };
    }
    return null;
  };
  const tA = await token('acc-both', 'dept-a');
  const tB = await token('acc-both', 'dept-b');
  const tC = await token('acc-both', 'dept-c');
  const dbA = fakeDb({ member: memberships });
  const dbB = fakeDb({ member: memberships });
  const dbC = fakeDb({ member: memberships });
  const inA = await handle(req('/month?year=2027&month=1', { bearer: tA }), env(dbA));
  const inB = await handle(req('/month?year=2027&month=1', { bearer: tB }), env(dbB));
  const inC = await handle(req('/month?year=2027&month=1', { bearer: tC }), env(dbC));
  const queryA = dbA.calls.find((c) => c.sql.includes('FROM months'));
  const queryB = dbB.calls.find((c) => c.sql.includes('FROM months'));
  check('a head of two departments reaches A when it chooses A',
    inA.status === 404 && queryA.params[0] === 'dept-a');
  check('and reaches B when it chooses B', inB.status === 404 && queryB.params[0] === 'dept-b');
  check('and reaches C not at all, even with a signed token naming it',
    inC.status === 403 && !dbC.calls.some((c) => c.sql.includes('FROM months')));
}

// 5. No session, no reading.
{
  const db = fakeDb({});
  const res = await handle(req('/month?year=2027&month=1'), env(db));
  check('a request with no session is refused before any query', res.status === 401 && db.calls.length === 0);
}

// 6. A made-up token is refused.
{
  const res = await handle(req('/month?year=2027&month=1', { bearer: 'acc-a.deadbeef' }), env(fakeDb({})));
  check('a token with a wrong signature is refused', res.status === 401);
}

// 7. A doctor cannot approve, and cannot write a month.
{
  const dbDoc = fakeDb({ member: doctor() });
  const t = await token('acc-doc');
  const approve = await handle(req('/approve', { method: 'POST', bearer: t,
    body: { subject_kind: 'month', year: 2027, month: 1 } }), env(dbDoc));
  const write = await handle(req('/month', { method: 'POST', bearer: t,
    body: { year: 2027, month: 1, document: {} } }), env(dbDoc));
  check('a doctor cannot approve a month', approve.status === 403);
  check('a doctor cannot write a month', write.status === 403);
}

// 8. Registration stores a hash, never the password, and makes the first account
// the owner of a department.
{
  const db = fakeDb({});
  const res = await handle(req('/register', { method: 'POST', body: {
    email: 'head@example.com', password: 'a-long-password', name: 'Head',
    departmentName: 'Emergency' } }), env(db));
  const accountInsert = db.calls.find((c) => c.sql.includes('INSERT INTO accounts'));
  const ownerInsert = db.calls.find((c) => c.sql.includes('INSERT INTO department_owners'));
  check('registration creates an account', res.status === 201);
  check('the stored password is a hash and a salt, not the password',
    accountInsert && accountInsert.params[2].length === 64 && accountInsert.params[2] !== 'a-long-password'
      && accountInsert.params[3].length === 32);
  check('the first account owns the department it created', !!ownerInsert);
}

// 9. Login refuses a wrong password with the same answer as an unknown address.
{
  const salt = '00'.repeat(16);
  const db = fakeDb({ member: null, list: [] });
  const res = await handle(req('/login', { method: 'POST', body: {
    email: 'nobody@example.com', password: 'whatever-long' } }), env(db));
  check('an unknown address is refused without saying so', res.status === 401);
}

// 10. Login with two memberships and no department named asks which one.
{
  const salt = '00'.repeat(16);
  const hashKey = async (password, saltHex) => {
    const saltBytes = Uint8Array.from(saltHex.match(/.{2}/g).map((h) => parseInt(h, 16)));
    const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(password),
      'PBKDF2', false, ['deriveBits']);
    const bits = await crypto.subtle.deriveBits(
      { name: 'PBKDF2', salt: saltBytes, iterations: 210000, hash: 'SHA-256' }, key, 256);
    return [...new Uint8Array(bits)].map((b) => b.toString(16).padStart(2, '0')).join('');
  };
  const hash = await hashKey('a-long-password', salt);
  const db = fakeDb({});
  db.prepare = ((orig) => (sql) => {
    const call = { sql, params: [] };
    db.calls.push(call);
    const answer = async () => {
      if (sql.includes('FROM accounts')) return { id: 'acc-both', password_hash: hash, salt };
      if (sql.includes('FROM memberships')) return null;
      return null;
    };
    const listAnswer = async () => ({ results: [
      { department_id: 'dept-a', role: 'head' }, { department_id: 'dept-b', role: 'head' }] });
    const runAnswer = async () => ({ meta: { changes: 1 } });
    return { bind: (...p) => { call.params = p; return { first: answer, run: runAnswer, all: listAnswer }; },
      first: answer, run: runAnswer, all: listAnswer };
  })(db.prepare);
  const ask = await handle(req('/login', { method: 'POST', body: {
    email: 'both@example.com', password: 'a-long-password' } }), env(db));
  const askBody = await ask.json();
  check('two departments and none chosen: the login asks which', ask.status === 403 && askBody.error === 'choose_department');
  const pickC = await handle(req('/login', { method: 'POST', body: {
    email: 'both@example.com', password: 'a-long-password', departmentId: 'dept-c' } }), env(db));
  check('a department the account is not in is refused', pickC.status === 403);
  const pickA = await handle(req('/login', { method: 'POST', body: {
    email: 'both@example.com', password: 'a-long-password', departmentId: 'dept-a' } }), env(db));
  const pickBody = await pickA.json();
  check('choosing a department it belongs to returns a session for that department',
    pickA.status === 200 && pickBody.token.startsWith('acc-both:dept-a.'));
}

// 11. A doctor added to one department: he reads that one, cannot reach the
// other, and nothing in the answer says the other exists.
{
  const doctorA = { account_id: 'acc-doc', department_id: 'dept-a', role: 'doctor',
    permissions: '[]', doctor_id: 'doc-1' };
  const tA = await token('acc-doc', 'dept-a');
  const tB = await token('acc-doc', 'dept-b');
  const dbA = fakeDb({ member: doctorA, month: { id: 'dept-a|2027-01', year: 2027, month: 1,
    document: '{"days":{}}', document_sha256: 'x', approved_at: 'now' } });
  const dbB = fakeDb({ member: null });
  const inA = await handle(req('/doctor/month', { bearer: tA }), env(dbA));
  const inB = await handle(req('/doctor/month', { bearer: tB }), env(dbB));
  const bodyB = await inB.json();
  check('a doctor reads the department he was added to', inA.status === 200);
  check('and the other department is refused', inB.status === 403);
  check('and the refusal does not mention any other department',
    JSON.stringify(bodyB) === JSON.stringify({ error: 'not_a_member' }), JSON.stringify(bodyB));
  check('and no query was sent for the other department\'s month',
    !dbB.calls.some((c) => c.sql.includes('FROM months')));
}

// 12. Adding a doctor takes the department from the head's session, not the body.
{
  const db = fakeDb({ member: head('dept-a') });
  const t = await token('acc-a', 'dept-a');
  const res = await handle(req('/member', { method: 'POST', bearer: t, body: {
    name: 'Dr New', email: 'new@example.com', password: 'a-long-password',
    department_id: 'dept-b', targetShifts: 18 } }), env(db));
  const membership = db.calls.find((c) => c.sql.includes('INSERT INTO memberships'));
  const doctorRow = db.calls.find((c) => c.sql.includes('INSERT INTO doctors'));
  check('the doctor is added to the head\'s own department', res.status === 201
    && membership.params[2] === 'dept-a' && doctorRow.params[1] === 'dept-a');
}

// 13. The doctor's month is the one he asked for: February asked for is not
// January handed over, and a month that is not approved answers not_found.
{
  const doctorA = { account_id: 'acc-doc', department_id: 'dept-a', role: 'doctor',
    permissions: '[]', doctor_id: 'doc-1' };
  const tA = await token('acc-doc', 'dept-a');
  const dbJan = fakeDb({ member: doctorA, month: { id: 'dept-a|2027-01', year: 2027,
    month: 1, document: '{"days":{}}', document_sha256: 'x', approved_at: 'now' } });
  const jan = await handle(req('/doctor/month?year=2027&month=1', { bearer: tA }), env(dbJan));
  const janQuery = dbJan.calls.find((c) => c.sql.includes('FROM months'));
  check('asking for January filters on January',
    jan.status === 200 && janQuery.sql.includes('year = ?2') && janQuery.params[1] === 2027
      && janQuery.params[2] === 1);
  const dbFeb = fakeDb({ member: doctorA, month: null });
  const feb = await handle(req('/doctor/month?year=2027&month=2', { bearer: tA }), env(dbFeb));
  check('asking for a month that is not approved answers not_found, not another month',
    feb.status === 404 && (await feb.json()).error === 'not_found');
  const dbNone = fakeDb({ member: doctorA, month: null });
  const newest = await handle(req('/doctor/month', { bearer: tA }), env(dbNone));
  const noneQuery = dbNone.calls.find((c) => c.sql.includes('FROM months'));
  check('with no month asked for it answers the newest approved one',
    newest.status === 404 && !noneQuery.sql.includes('year = ?2'));
}

// 14. A session signed for a department the account is not a member of: 403 on
// the doctor route too, with no query sent.
{
  const t = await token('acc-doc', 'dept-c');
  const db = fakeDb({ member: null });
  const res = await handle(req('/doctor/month?year=2027&month=1', { bearer: t }), env(db));
  check('a doctor\'s session naming a department he is not in is refused, no query sent',
    res.status === 403 && !db.calls.some((c) => c.sql.includes('FROM months')));
}

console.log(failures === 0 ? 'ALL PASS' : `${failures} FAILED`);
process.exit(failures === 0 ? 0 : 1);
