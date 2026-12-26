const fs = require('fs');
const http = require('http');
const path = require('path');
const { spawn } = require('child_process');

const ROOT = '/workspace/resus_rota/build/web';
const PORT = 8124;
const CDP_PORT = 9334;

function serve() {
  const types = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json',
    '.css': 'text/css', '.png': 'image/png', '.ttf': 'font/ttf', '.wasm': 'application/wasm' };
  const srv = http.createServer((req, res) => {
    let p = decodeURIComponent(req.url.split('?')[0]);
    if (p === '/') p = '/index.html';
    const f = path.join(ROOT, p);
    if (!f.startsWith(ROOT) || !fs.existsSync(f)) { res.writeHead(404); res.end('no'); return; }
    res.writeHead(200, { 'content-type': types[path.extname(f)] || 'application/octet-stream' });
    fs.createReadStream(f).pipe(res);
  });
  return new Promise((r) => srv.listen(PORT, '127.0.0.1', () => r(srv)));
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
  const srv = await serve();
  const chrome = spawn('/usr/bin/google-chrome', ['--headless=new', `--remote-debugging-port=${CDP_PORT}`,
    '--no-sandbox', '--disable-gpu', '--user-data-dir=/tmp/chrome-prof2', '--window-size=1280,1000', 'about:blank'],
    { stdio: 'ignore' });
  let version;
  for (let i = 0; i < 40; i++) {
    try { version = await (await fetch(`http://127.0.0.1:${CDP_PORT}/json/version`)).json(); break; } catch { await sleep(250); }
  }
  const ws = new WebSocket(version.webSocketDebuggerUrl);
  await new Promise((r) => ws.addEventListener('open', r));
  let id = 0; const waiting = new Map(); const logs = [];
  ws.addEventListener('message', (m) => {
    const msg = JSON.parse(m.data);
    if (msg.id && waiting.has(msg.id)) { const { res, rej } = waiting.get(msg.id); waiting.delete(msg.id); msg.error ? rej(new Error(JSON.stringify(msg.error))) : res(msg.result); }
    else if (msg.method === 'Runtime.consoleAPICalled' || msg.method === 'Runtime.exceptionThrown' || msg.method === 'Log.entryAdded') logs.push(msg);
  });
  const send = (method, params = {}, sessionId) => new Promise((res, rej) => {
    const myId = ++id; waiting.set(myId, { res, rej });
    ws.send(JSON.stringify({ id: myId, method, params, ...(sessionId ? { sessionId } : {}) }));
  });
  const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
  const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
  const S = (m, p) => send(m, p, sessionId);
  await S('Page.enable'); await S('Runtime.enable'); await S('Log.enable');
  await S('Page.navigate', { url: `http://127.0.0.1:${PORT}/` });
  await sleep(6000);
  const dump = await S('Runtime.evaluate', {
    expression: `JSON.stringify({
      title: document.title,
      hasPlaceholder: !!document.querySelector('flt-semantics-placeholder'),
      glass: !!document.querySelector('flt-glass-pane'),
      body: document.body.innerHTML.slice(0, 400),
      keys: Object.keys(localStorage)
    })`, returnByValue: true });
  console.log('DUMP', dump.result.value);
  console.log('LOGS', JSON.stringify(logs.slice(0, 6).map((l) => l.method + ' ' + JSON.stringify(l.params).slice(0, 300))));
  chrome.kill('SIGKILL'); srv.close(); process.exit(0);
})().catch((e) => { console.error('FAIL', e.message); process.exit(1); });
