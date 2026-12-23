// Drives headless Chrome over CDP against the built app to check the two
// export buttons: CSV must produce a real download, print must print without
// opening a blank tab.
const fs = require('fs');
const http = require('http');
const path = require('path');
const { spawn } = require('child_process');

const ROOT = '/workspace/resus_rota/build/web';
const PORT = 8123;
const CDP_PORT = 9333;
const DL = '/tmp/dl';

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

async function cdp(ws) {
  let id = 0;
  const waiting = new Map();
  const events = [];
  ws.addEventListener('message', (m) => {
    const msg = JSON.parse(m.data);
    if (msg.id && waiting.has(msg.id)) {
      const { res, rej } = waiting.get(msg.id);
      waiting.delete(msg.id);
      msg.error ? rej(new Error(JSON.stringify(msg.error))) : res(msg.result);
    } else if (msg.method) {
      events.push(msg);
    }
  });
  const send = (method, params = {}, sessionId) => new Promise((res, rej) => {
    const myId = ++id;
    waiting.set(myId, { res, rej });
    ws.send(JSON.stringify({ id: myId, method, params, ...(sessionId ? { sessionId } : {}) }));
  });
  return { send, events };
}

(async () => {
  fs.rmSync(DL, { recursive: true, force: true });
  fs.mkdirSync(DL, { recursive: true });
  const srv = await serve();
  const chrome = spawn('/usr/bin/google-chrome', [
    '--headless=new', `--remote-debugging-port=${CDP_PORT}`, '--no-sandbox',
    '--disable-gpu', '--user-data-dir=/tmp/chrome-prof', '--window-size=1280,1000',
    'about:blank',
  ], { stdio: 'ignore' });

  let version;
  for (let i = 0; i < 40; i++) {
    try { version = await (await fetch(`http://127.0.0.1:${CDP_PORT}/json/version`)).json(); break; }
    catch { await sleep(250); }
  }
  if (!version) throw new Error('chrome did not start');

  const ws = new WebSocket(version.webSocketDebuggerUrl);
  await new Promise((r) => ws.addEventListener('open', r));
  const { send, events } = await cdp(ws);

  await send('Browser.setDownloadBehavior', { behavior: 'allow', downloadPath: DL, eventsEnabled: true });
  const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
  const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
  const S = (m, p) => send(m, p, sessionId);

  await S('Page.enable');
  await S('Runtime.enable');
  // Every frame, including the print frame, reports a print call instead of
  // blocking a headless run with a dialog.
  await S('Page.addScriptToEvaluateOnNewDocument', {
    source: `window.__printCalls = 0; window.print = function () { window.__printCalls++; try { window.top.__printCalls = (window.top.__printCalls || 0) + 1; } catch (e) {} };`,
  });

  await S('Page.navigate', { url: `http://127.0.0.1:${PORT}/` });
  await sleep(1500);
  const seed = JSON.parse(fs.readFileSync('/tmp/seed.json', 'utf8'));
  await S('Runtime.evaluate', {
    expression: `(() => {
      const s = ${JSON.stringify(seed)};
      localStorage.setItem('flutter.resusrota.departments', JSON.stringify(s.departments));
      localStorage.setItem('flutter.resusrota.months', JSON.stringify(s.months));
      localStorage.setItem('flutter.resusrota.active', s.active);
      localStorage.setItem('flutter.resusrota.locale', JSON.stringify(s.locale));
      localStorage.setItem('flutter.resusrota.theme', JSON.stringify(s.theme));
      return 'seeded';
    })()`,
    returnByValue: true,
  });
  await S('Page.reload');
  await sleep(4000);
  // Flutter web only builds its semantics tree after the placeholder is used.
  await S('Runtime.evaluate', {
    expression: `(() => { const p = document.querySelector('flt-semantics-placeholder'); if (p) { p.click(); return 'clicked'; } return 'none'; })()`,
    returnByValue: true,
  });
  await sleep(2500);

  const labels = await S('Runtime.evaluate', {
    expression: `JSON.stringify([...document.querySelectorAll('[aria-label]')].map(e => e.getAttribute('aria-label')).slice(0, 60))`,
    returnByValue: true,
  });
  console.log('LABELS', labels.result.value);

  const clickLabel = async (needle) => S('Runtime.evaluate', {
    expression: `(() => {
      const el = [...document.querySelectorAll('[aria-label]')].find(e => (e.getAttribute('aria-label')||'').includes(${JSON.stringify(needle)}));
      if (!el) return 'missing';
      el.click();
      return 'clicked';
    })()`,
    returnByValue: true,
  });

  // Open the month screen, where the two export buttons live.
  console.log('open month:', (await clickLabel('Month')).result.value);
  await sleep(2000);
  const labels2 = await S('Runtime.evaluate', {
    expression: `JSON.stringify([...document.querySelectorAll('[aria-label]')].map(e => e.getAttribute('aria-label')).slice(0, 40))`,
    returnByValue: true,
  });
  console.log('MONTH LABELS', labels2.result.value);

  const targetsBefore = (await send('Target.getTargets')).targetInfos.length;

  // CSV
  console.log('csv click:', (await clickLabel('Spreadsheet')).result.value);
  await sleep(3000);
  const files = fs.readdirSync(DL);
  console.log('DOWNLOADS', JSON.stringify(files));
  const dlEvents = events.filter((e) => e.method && e.method.startsWith('Browser.download')).map((e) => e.method);
  console.log('DOWNLOAD EVENTS', JSON.stringify(dlEvents));

  // Print
  console.log('print click:', (await clickLabel('Printable')).result.value);
  await sleep(1500);
  const dlg = await S('Runtime.evaluate', {
    expression: `JSON.stringify([...document.querySelectorAll('[aria-label]')].map(e => e.getAttribute('aria-label')).filter(l => /Export|Cancel/.test(l||'')))`,
    returnByValue: true,
  });
  console.log('DIALOG LABELS', dlg.result.value);
  console.log('export click:', (await clickLabel('Export')).result.value);
  await sleep(2500);
  const printed = await S('Runtime.evaluate', { expression: 'window.__printCalls || 0', returnByValue: true });
  console.log('PRINT CALLS', printed.result.value);
  const targetsAfter = (await send('Target.getTargets')).targetInfos;
  console.log('TARGETS BEFORE/AFTER', targetsBefore, targetsAfter.length);
  console.log('NEW TARGETS', JSON.stringify(targetsAfter.map((t) => t.url).filter((u) => !u.startsWith('devtools'))));
  const frames = await S('Runtime.evaluate', {
    expression: `JSON.stringify([...document.querySelectorAll('iframe')].map(f => (f.srcdoc||'').slice(0, 60)))`,
    returnByValue: true,
  });
  console.log('IFRAMES', frames.result.value);
  const after = fs.readdirSync(DL);
  console.log('DOWNLOADS AFTER PRINT', JSON.stringify(after));

  chrome.kill('SIGKILL');
  srv.close();
  process.exit(0);
})().catch((e) => { console.error('FAIL', e.message); process.exit(1); });
