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
          return { first: answer, run: runAnswer };
        },
        first: answer,
        run: runAnswer,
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

console.log(failures === 0 ? 'ALL PASS' : `${failures} FAILED`);
process.exit(failures === 0 ? 0 : 1);
