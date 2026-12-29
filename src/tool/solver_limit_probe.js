// Rota solver safety-limit probe — same harness as solver_probe.js, different expr.
// Drives the solver directly with a low safetyLimitSeconds instead of calling the bridge.
// Produced: 0.5 s ceiling -> UNKNOWN, assignments: [], stoppedBySafetyLimit: true.
// Run: node tool/solver_limit_probe.js (probe-12.json under src/assets/solver/)
const fs = require('fs'), http = require('http'), path = require('path'), { spawn } = require('child_process');
const ROOT = '/workspace/resus-rota/src/assets/solver', PORT = 8771, CDP = 9335;
const types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json', '.wasm': 'application/wasm', '.css': 'text/css' };
const serve = () => new Promise((r) => { const s = http.createServer((req, res) => {
  let p = decodeURIComponent(req.url.split('?')[0]); if (p === '/') p = '/index.html';
  const f = path.join(ROOT, p);
  if (!f.startsWith(ROOT) || !fs.existsSync(f)) { res.writeHead(404); res.end('no'); return; }
  res.writeHead(200, { 'content-type': types[path.extname(f)] || 'application/octet-stream' });
  fs.createReadStream(f).pipe(res);
}); s.listen(PORT, '127.0.0.1', () => r(s)); });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
(async () => {
  const srv = await serve();
  const chrome = spawn('/usr/bin/google-chrome', ['--headless=new', `--remote-debugging-port=${CDP}`, '--no-sandbox', '--disable-gpu', '--user-data-dir=/tmp/chrome-solver', 'about:blank'], { stdio: 'ignore' });
  let v; for (let i = 0; i < 40; i++) { try { v = await (await fetch(`http://127.0.0.1:${CDP}/json/version`)).json(); break; } catch { await sleep(250); } }
  const ws = new WebSocket(v.webSocketDebuggerUrl);
  await new Promise((r) => ws.addEventListener('open', r));
  let id = 0; const waiting = new Map(); const logs = [];
  ws.addEventListener('message', (m) => { const msg = JSON.parse(m.data);
    if (msg.id && waiting.has(msg.id)) { const { res, rej } = waiting.get(msg.id); waiting.delete(msg.id); msg.error ? rej(new Error(JSON.stringify(msg.error))) : res(msg.result); }
    else if (msg.method === 'Runtime.exceptionThrown') logs.push(JSON.stringify(msg.params).slice(0, 200)); });
  const send = (method, params = {}, sessionId) => new Promise((res, rej) => { const myId = ++id; waiting.set(myId, { res, rej }); ws.send(JSON.stringify({ id: myId, method, params, ...(sessionId ? { sessionId } : {}) })); });
  const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
  const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
  const S = (m, p) => send(m, p, sessionId);
  await S('Page.enable'); await S('Runtime.enable');
  const PAY = process.env.PAYLOAD || '/sample-request.json';
  await S('Page.navigate', { url: `http://127.0.0.1:${PORT}/index.html` });
  await sleep(4000);
  await S('Runtime.evaluate', { expression: `window.__payload=${JSON.stringify(PAY)}` });
  const expr = `(async () => {
    const mod = await import('/month-solver.js');
    const payload = JSON.parse(await (await fetch('/probe-12.json')).text());
    const solver = new mod.MonthSolver({ safetyLimitSeconds: 0.5 });
    const events = [];
    solver.addEventListener('provisional', (e) => events.push(['provisional', JSON.stringify(e.detail)]));
    const t0 = performance.now();
    let out;
    try { out = await solver.solveMonth(payload); }
    catch (err) { out = { threw: String(err && err.name), message: String(err && err.message), proof: err && err.proof }; }
    return JSON.stringify({ ms: Math.round(performance.now() - t0), out, events: events.slice(0, 6) });
  })()`;
  const out = await S('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true });
  console.log('SOLVER', out.result && out.result.value);
  if (logs.length) console.log('EXC', logs.slice(0, 3).join(' | '));
  chrome.kill('SIGKILL'); srv.close(); process.exit(0);
})().catch((e) => { console.error('FAIL', e.message); process.exit(1); });
