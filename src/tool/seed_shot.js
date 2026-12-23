const fs = require('fs');
const http = require('http');
const path = require('path');
const { spawn } = require('child_process');

const ROOT = '/workspace/resus_rota/build/web';
const PORT = 8125;
const CDP_PORT = 9335;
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

(async () => {
  fs.rmSync(DL, { recursive: true, force: true }); fs.mkdirSync(DL, { recursive: true });
  const srv = await serve();
  const chrome = spawn('/usr/bin/google-chrome', ['--headless=new', `--remote-debugging-port=${CDP_PORT}`,
    '--no-sandbox', '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--enable-webgl', '--ignore-gpu-blocklist', '--user-data-dir=/tmp/chrome-prof5', '--window-size=430,932', 'about:blank'],
    { stdio: 'ignore' });
  let version;
  for (let i = 0; i < 40; i++) {
    try { version = await (await fetch(`http://127.0.0.1:${CDP_PORT}/json/version`)).json(); break; } catch { await sleep(250); }
  }
  const ws = new WebSocket(version.webSocketDebuggerUrl);
  await new Promise((r) => ws.addEventListener('open', r));
  let id = 0; const waiting = new Map(); const events = [];
  ws.addEventListener('message', (m) => {
    const msg = JSON.parse(m.data);
    if (msg.id && waiting.has(msg.id)) { const { res, rej } = waiting.get(msg.id); waiting.delete(msg.id); msg.error ? rej(new Error(JSON.stringify(msg.error))) : res(msg.result); }
    else if (msg.method) events.push(msg);
  });
  const send = (method, params = {}, sessionId) => new Promise((res, rej) => {
    const myId = ++id; waiting.set(myId, { res, rej });
    ws.send(JSON.stringify({ id: myId, method, params, ...(sessionId ? { sessionId } : {}) }));
  });
  await send('Browser.setDownloadBehavior', { behavior: 'allow', downloadPath: DL, eventsEnabled: true });
  const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
  const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
  const S = (m, p) => send(m, p, sessionId);
  await S('Page.enable'); await S('Runtime.enable');
  await S('Emulation.setDeviceMetricsOverride', { width: 430, height: 932, deviceScaleFactor: 2, mobile: false });
  await S('Page.addScriptToEvaluateOnNewDocument', {
    source: `window.__printCalls = 0; window.print = function () { window.__printCalls++; try { window.top.__printCalls = (window.top.__printCalls || 0) + 1; } catch (e) {} };`,
  });
  await S('Page.navigate', { url: `http://127.0.0.1:${PORT}/` });
  await sleep(2000);
  const seed = JSON.parse(fs.readFileSync('/tmp/seed.json', 'utf8'));
  await S('Runtime.evaluate', {
    expression: `(() => { const s = ${JSON.stringify(seed)};
      localStorage.setItem('flutter.resusrota.departments', JSON.stringify(s.departments));
      localStorage.setItem('flutter.resusrota.months', JSON.stringify(s.months));
      localStorage.setItem('flutter.resusrota.active', s.active);
      localStorage.setItem('flutter.resusrota.locale', s.locale);
      localStorage.setItem('flutter.resusrota.theme', s.theme);
      return Object.keys(localStorage).length; })()`, returnByValue: true });
  await S('Page.reload');
  await sleep(12000);
  const shot = await S('Page.captureScreenshot', { format: 'png' });
  fs.writeFileSync('/tmp/shot1.png', Buffer.from(shot.data, 'base64'));
  const info = await S('Runtime.evaluate', { expression: `JSON.stringify({keys: Object.keys(localStorage), sem: document.querySelectorAll('flt-semantics').length, glass: !!document.querySelector('flt-glass-pane'), canvas: document.querySelectorAll('canvas').length})`, returnByValue: true });
  console.log('INFO', info.result.value);
  console.log('ERRS', JSON.stringify(events.filter(e => e.method === 'Runtime.exceptionThrown').slice(0,4).map(e => JSON.stringify(e.params).slice(0,240))));
  console.log('CONSOLE', JSON.stringify(events.filter(e => e.method === 'Runtime.consoleAPICalled' && e.params.type !== 'debug').slice(0,6).map(e => JSON.stringify(e.params).slice(0,200))));
  // A click on the middle of the screen to make sure the canvas takes input.
  for (const type of ['mousePressed', 'mouseReleased']) {
    await S('Input.dispatchMouseEvent', { type, x: 215, y: 500, button: 'left', clickCount: 1 });
  }
  await sleep(500);
  const shot2 = await S('Page.captureScreenshot', { format: 'png' });
  fs.writeFileSync('/tmp/shot2.png', Buffer.from(shot2.data, 'base64'));
  chrome.kill('SIGKILL'); srv.close(); process.exit(0);
})().catch((e) => { console.error('FAIL', e.message); process.exit(1); });
