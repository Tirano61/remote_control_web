'use strict';

// What the administration scenarios share: the isolated backend, the pages they
// need served, a console driven as a person would, and the simulated tablet.
// Used by device_administration/scenarios.js and user_administration/scenarios.js.
//
// Nothing here prints a password, a token, a device secret or an activation code.

const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { randomBytes } = require('node:crypto');
const { launchChrome, sleep } = require('../webrtc_watchdog/cdp.js');
const { openConsole, until } = require('../webrtc_watchdog/console_page.js');

const args = Object.fromEntries(process.argv.slice(2).join(' ').split('--').filter(Boolean)
  .map((a) => { const [k, ...v] = a.trim().split(' '); return [k, v.join(' ')]; }));
const BACKEND = args.backend ?? 'http://127.0.0.1:3200';
const CHROME = args.chrome ?? 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const WEB_PORT = 5173;
const DEVICE_PORT = 5180;
const WEB = `http://127.0.0.1:${WEB_PORT}`;
const OUT = path.resolve(args.out ?? '.');
fs.mkdirSync(OUT, { recursive: true });
if (!['127.0.0.1', 'localhost'].includes(new URL(BACKEND).hostname)) {
  console.error(`refused: ${BACKEND} is not a loopback address`);
  process.exit(2);
}

// --- the isolated backend ---------------------------------------------------

async function call(method, route, { body, token } = {}) {
  const response = await fetch(BACKEND + route, {
    method,
    headers: {
      ...(body ? { 'content-type': 'application/json' } : {}),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await response.text();
  return { status: response.status, data: text ? JSON.parse(text) : null };
}
async function must(method, route, options) {
  let { status, data } = await call(method, route, options);
  // Ten sign-ins in a row, then ten a minute: the contract, also for a lab.
  while (status === 429 && data?.retryAfterSeconds) {
    await sleep(data.retryAfterSeconds * 1000);
    ({ status, data } = await call(method, route, options));
  }
  if (status >= 300) throw new Error(`${method} ${route} -> ${status}`);
  return data;
}

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png', '.webp': 'image/webp', '.otf': 'font/otf', '.ttf': 'font/ttf' };
const web = http.createServer((request, response) => {
  const wanted = path.join(path.resolve(args['web-root']), decodeURIComponent(new URL(request.url, 'http://x').pathname));
  const file = fs.existsSync(wanted) && fs.statSync(wanted).isFile() ? wanted : path.join(args['web-root'], 'index.html');
  response.writeHead(200, { 'content-type': TYPES[path.extname(file)] ?? 'application/octet-stream' }).end(fs.readFileSync(file));
});
const devicePage = http.createServer((request, response) => {
  const file = {
    '/': [path.join(__dirname, '../webrtc_watchdog/device_simulator.html'), 'text/html'],
    '/socket.io.js': [args['socket-io'], 'text/javascript'],
  }[request.url];
  if (!file) { response.writeHead(404).end(); return; }
  response.writeHead(200, { 'content-type': file[1] }).end(fs.readFileSync(file[0]));
});

// --- the console ------------------------------------------------------------

const ctx = { open: [], closed: [], secrets: [] };

/// Counts the peer connections of the page and the frames its video decodes.
const PROBE = `(() => {
  const Real = RTCPeerConnection; const all = window.__peers = [];
  window.RTCPeerConnection = class extends Real { constructor(...a) { super(...a); all.push(this); } };
  window.__frames = async () => { let n = 0; for (const p of all) { if (p.connectionState === 'closed') continue;
    for (const s of (await p.getStats()).values()) if (s.type === 'inbound-rtp' && s.kind === 'video') n += s.framesDecoded ?? 0; } return n; };
})();`;

/// Opens the console of one identity.
///
/// In a browser context of its own unless `browser` says otherwise: a profile
/// holds **one** session, and the console of a second identity in the same one
/// takes the place of the first. `token: null` opens it signed out.
async function open(token, prefix, { browser, expect = 'DISPOSITIVOS' } = {}) {
  const c = await openConsole({
    chrome: browser ?? await ctx.chrome.newContext(), web: WEB, proxyPort: new URL(BACKEND).port,
    token, out: OUT, shotPrefix: prefix, before: PROBE,
  });
  const { page } = c;
  // Everything the page ever printed, and the bodies it wrote: in memory, to
  // look for what must not be there.
  c.printed = [];
  c.writes = [];
  c.queries = [];
  page.on('Runtime.consoleAPICalled', ({ args: values }) => c.printed.push(values.map((v) => v.value ?? v.description ?? '').join(' ')));
  page.on('Runtime.exceptionThrown', ({ exceptionDetails }) => c.printed.push(`EXCEPTION ${exceptionDetails.exception?.description ?? exceptionDetails.text}`));
  page.on('Network.requestWillBeSent', ({ request }) => {
    const url = new URL(request.url);
    if (request.method === 'GET' && url.search) c.queries.push(`${url.pathname}${decodeURIComponent(url.search)}`);
    if (!['POST', 'PATCH'].includes(request.method)) return;
    c.writes.push({ what: `${request.method} ${url.pathname}`, body: request.postData ? JSON.parse(request.postData) : null });
  });

  /// Goes to this tab. A person can only use the one in front, and the ones behind
  /// draw nothing: using one of those would not be a test of anything.
  c.front = async () => { await page.bringToFront(); await sleep(400); };
  /// What is on screen, values of the selectable texts and fields included.
  c.screen = async () => {
    const values = await page.eval(`(() => { const out = []; const walk = (r) => { for (const n of r.querySelectorAll('*')) {
      if (['INPUT', 'TEXTAREA'].includes(n.tagName)) out.push(n.value, n.getAttribute('aria-label') ?? '');
      if (n.shadowRoot) walk(n.shadowRoot); } }; walk(document); return out.join('\\n'); })()`);
    return `${await c.text()}\n${values}`;
  };
  c.sees = (what, ms = 15000) => until(`on screen: ${what}`, async () => (what instanceof RegExp ? what.test(await c.screen()) : (await c.screen()).includes(what)), ms);
  c.gone = (what, ms = 15000) => until(`off screen: ${what}`, async () => !(await c.screen()).includes(what), ms);
  /// Presses a label, looking up as well as down the page for it.
  c.tap = async (...labels) => {
    await c.text();
    for (let i = 0; i < 24; i++) {
      for (const label of labels) {
        const box = await c.find(label);
        if (box) { await page.click(box.x, box.y); await sleep(450); return; }
      }
      const { w, h } = await page.eval('({ w: innerWidth, h: innerHeight })');
      await page.send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: w / 2, y: h * 0.6, deltaX: 0, deltaY: i < 4 || i >= 14 ? 260 : -400 });
      await sleep(250);
    }
    throw new Error(`no button: ${labels.join(' / ')}`);
  };
  /// Puts the cursor in the field labelled `label`. Only the field that has it
  /// shows its value to the page.
  c.focus = async (label) => {
    const box = await until(`field ${label}`, () => page.eval(`(() => { let best = null; const walk = (r) => { for (const n of r.querySelectorAll('*')) {
      if (['INPUT', 'TEXTAREA'].includes(n.tagName) && !n.readOnly && (n.getAttribute('aria-label') ?? '').includes(${JSON.stringify(label)})) { const b = n.getBoundingClientRect(); if (b.width) best = { x: b.x + b.width / 2, y: b.y + b.height / 2 }; }
      if (n.shadowRoot) walk(n.shadowRoot); } }; walk(document); return best; })()`), 10000);
    await page.click(box.x, box.y);
    await sleep(300);
  };
  /// Replaces its text, key by key.
  ///
  /// With the accessibility tree on — always, here: it is how the screen is read —
  /// Flutter can move the field in the page when what is around it changes, the
  /// browser takes the focus from it, and the application never gets the text.
  /// Whoever calls this checks that it arrived. See "Limitations" in
  /// docs/USER_ADMINISTRATION.md.
  c.type = async (label, text) => {
    await c.focus(label);
    for (const type of ['keyDown', 'keyUp']) await page.send('Input.dispatchKeyEvent', { type, key: 'a', code: 'KeyA', windowsVirtualKeyCode: 65, modifiers: 2, commands: type === 'keyDown' ? ['selectAll'] : [] });
    for (const key of text) {
      await page.send('Input.dispatchKeyEvent', { type: 'keyDown', text: key, unmodifiedText: key, key });
      await page.send('Input.dispatchKeyEvent', { type: 'keyUp', key });
    }
    await sleep(350);
  };
  /// Narrows the list of devices, and checks that the text arrived: see c.type.
  c.searchDevice = async (text) => {
    for (let attempt = 0; attempt < 3; attempt++) {
      await c.type('Buscar por nombre, alias, identificador o modelo', text);
      if (/Mostrando \d+ de|Ningún dispositivo coincide/.test(await c.screen())) return;
      await page.send('Page.reload');
      await sleep(500);
      await c.sees('DISPOSITIVOS', 30000);
      await c.administration();
    }
    throw new Error('the search of devices never got the text');
  };
  c.administration = async () => { await c.tap('Administración', 'ADMINISTRACIÓN'); await c.sees('NUEVO'); };
  c.setOffline = (offline) => page.send('Network.emulateNetworkConditions', { offline, latency: 0, downloadThroughput: -1, uploadThroughput: -1 });
  c.resize = async (width, height) => { await page.send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false }); await sleep(900); };
  c.code = async () => (/(?<!\d)(\d{3}) (\d{3})(?!\d)/.exec(await c.screen()) ?? []).slice(1).join('');
  c.count = (what) => c.requests.filter((r) => r === what).length;
  c.storage = () => page.eval('JSON.stringify([Object.entries(localStorage), Object.entries(sessionStorage), document.cookie, location.href])');
  /// Whose session the browser profile holds: what every tab of it shares.
  c.owner = () => page.eval(`(() => { const raw = localStorage.getItem('remote_control_web.user_session'); return raw === null ? null : JSON.parse(JSON.parse(raw)).userId; })()`);
  /// Signs in as a person does.
  c.signIn = async ({ email, password }) => {
    await c.sees('INICIAR SESIÓN', 30000);
    for (let attempt = 0; attempt < 3; attempt++) {
      await c.type('Email', email);
      await c.type('Contraseña', password);
      await c.tap('INICIAR SESIÓN');
      // An empty field, as far as the application knows: nothing was sent.
      if (!/Introduce tu|El email no es válido/.test(await c.screen())) return;
    }
    throw new Error('the sign-in form never got the text');
  };
  /// Where something secret could have been left behind.
  c.leftovers = async (...secrets) => {
    const stored = await c.storage();
    const hit = (text) => secrets.some((secret) => text.includes(secret));
    return { stored: hit(stored), printed: c.printed.some(hit) };
  };
  // The namespace accepted the console: told by the socket, not by a log that a
  // release build does not write.
  page.on('Network.webSocketFrameReceived', ({ response }) => { if (response.payloadData.startsWith('40/technicians,')) c.isLive = true; });
  // A closed page answers nothing, not even that it is closed.
  const close = page.close;
  page.close = async () => { ctx.open.splice(ctx.open.indexOf(c), 1); ctx.closed.push(c); await close(); };
  ctx.open.push(c);
  await c.sees(expect, 30000);
  return c;
}

// --- the simulated tablet ---------------------------------------------------

const tablet = {
  eval: (code) => ctx.devicePage.eval(code),
  connect: (token) => tablet.eval(`device.connect({ backend: ${JSON.stringify(BACKEND)}, token: ${JSON.stringify(token)} })`),
  socketOpen: () => tablet.eval('Boolean(socket?.connected)'),
  login: ({ deviceId, deviceSecret }) => call('POST', '/device-auth/login', { body: { deviceId, deviceSecret } }),
};

/// Enrolls a device through the same two calls the tablet makes.
async function enroll(publicId, code) {
  const activated = await must('POST', '/device-enrollment/activate', { body: { publicId, code, manufacturer: 'Simulado', model: 'SIM-39', androidVersion: '14', appVersion: '1.4.39' } });
  return { deviceId: activated.deviceId, deviceSecret: activated.deviceSecret };
}

/// A device of its own for a scenario, ready and connected, without the UI.
async function readyDevice(name) {
  const root = { token: ctx.root.token };
  const created = await must('POST', '/devices', { ...root, body: { name } });
  const { enrollmentCode } = await must('POST', `/devices/${created.id}/enrollment`, root);
  const credential = await enroll(created.publicId, enrollmentCode);
  const { data } = await tablet.login(credential);
  await tablet.connect(data.token);
  return { ...created, credential, token: data.token };
}

/// An assistance of the user of `token`, whose console is `c`, through every real
/// step.
async function assist(c, device, token) {
  const request = await must('POST', '/support-requests', { token: device.token });
  await must('POST', `/support-requests/${request.id}/assign`, { token });
  await must('POST', `/support-requests/${request.id}/accept`, { token: device.token });
  const session = await must('POST', '/remote-sessions', { token, body: { supportRequestId: request.id } });
  if (!(await tablet.eval(`device.join('${session.id}')`))) throw new Error('the tablet could not join');
  await c.page.send('Page.reload');
  await c.sees('Conexión remota establecida', 60000);
  await until('ACTIVE', async () => (await must('GET', `/remote-sessions/${session.id}`, { token })).status === 'ACTIVE', 20000);
  await until('video', () => c.page.eval('__frames()'), 20000);
  return session.id;
}

/// A temporary identity of the disposable database, already signed in.
async function account(fullName, role) {
  const login = { email: `${role}.${Date.now().toString(36)}${randomBytes(2).toString('hex')}@lab.test`, password: `Aa1${randomBytes(8).toString('hex')}` };
  const created = await must('POST', '/auth/register', { token: ctx.root.token, body: { ...login, fullName, roles: [role] } });
  const { token } = await must('POST', '/auth/login', { body: login });
  ctx.secrets.push(token, login.password);
  return { ...login, ...created, token };
}

// --- running ----------------------------------------------------------------

const check = (r, what, ok, detail = '') => {
  r.checks.push({ what, ok: Boolean(ok), detail: String(detail) });
  console.log(`   ${ok ? 'ok  ' : 'FAIL'} ${what}${detail === '' ? '' : ` — ${detail}`}`);
};

/// Runs `--only`, or everything. `prepare(only)` makes what the scenarios need;
/// when one of `chain` fails the rest of them are not tried.
async function run(scenarios, { prepare, chain = '' }) {
  for (const [server, port] of [[web, WEB_PORT], [devicePage, DEVICE_PORT]]) {
    await new Promise((resolve, reject) => {
      // Already there: the `--serve` of somebody else, with the same pages.
      server.once('error', (error) => (error.code === 'EADDRINUSE' && !('serve' in args) ? resolve() : reject(error)));
      server.listen(port, '127.0.0.1', resolve);
    });
  }
  if ('serve' in args) { console.log('serving'); return; }
  const { admin: root } = JSON.parse(fs.readFileSync(args.admin, 'utf8'));
  // A `token` in the file saves one of the ten sign-ins to each parallel run.
  ctx.root = root.token ? root : await must('POST', '/auth/login', { body: { email: root.email, password: root.password } });
  const only = args.only ? args.only.split(',') : Object.keys(scenarios);

  ctx.chrome = await launchChrome({ executable: CHROME });
  console.log(`Chrome: ${ctx.chrome.version}`);
  let deviceChrome;
  ctx.startTablet = async () => {
    if (ctx.devicePage) return;
    deviceChrome = await launchChrome({
      executable: CHROME,
      flags: ['--disable-features=WebRtcHideLocalIpsWithMdns', '--autoplay-policy=no-user-gesture-required'],
    });
    ctx.devicePage = await deviceChrome.newPage();
    await ctx.devicePage.send('Page.navigate', { url: `http://127.0.0.1:${DEVICE_PORT}/` });
    await until('the simulator', () => tablet.eval('Boolean(window.device?.connect && window.io)').catch(() => false), 15000);
  };
  await prepare(only);

  const results = [];
  for (const id of only) {
    const r = { id, checks: [] };
    const startedAt = Date.now();
    console.log(`\n${id}`);
    try {
      await scenarios[id](r);
    } catch (error) {
      check(r, 'ran to the end', false, error.message);
      for (const [i, c] of ctx.open.entries()) await c.shot(`${id}-error-${i}`).catch(() => {});
    }
    r.seconds = Math.round((Date.now() - startedAt) / 1000);
    r.ok = r.checks.length > 0 && r.checks.every((k) => k.ok);
    console.log(`   ${r.ok ? 'PASS' : 'FAIL'} ${id} — ${r.title} (${r.seconds} s)`);
    results.push(r);
    if (!r.ok && chain.includes(id)) { console.log('\nstopped: the rest depends on it'); break; }
  }
  const secrets = ctx.secrets.filter(Boolean);
  const consoles = [...ctx.open, ...ctx.closed];
  const leaked = consoles.some((c) => c.printed.some((line) => secrets.some((s) => line.includes(s))));
  const errors = consoles.flatMap((c) => c.printed.filter((l) => /EXCEPTION|overflowed by/.test(l)).map((l) => l.slice(0, 200)));
  console.log(`\ntokens, passwords or secrets printed: ${leaked ? 'YES' : 'none'}; exceptions: ${errors.length}`);
  errors.slice(0, 5).forEach((e) => console.log(`   ${e}`));
  fs.writeFileSync(path.join(OUT, `results-${results.map((r) => r.id).join('')}${args.widths ? `-${args.widths.replaceAll(',', '-')}` : ''}.json`), JSON.stringify({ chrome: ctx.chrome.version, leaked, errors, results }, null, 2));
  await deviceChrome?.close();
  await ctx.chrome.close();
  console.log(`${results.filter((r) => r.ok).length}/${results.length} scenarios`);
  process.exit(results.every((r) => r.ok) && !leaked && errors.length === 0 ? 0 : 1);
}

module.exports = { WEB, account, args, assist, call, check, ctx, enroll, must, open, readyDevice, run, sleep, tablet, until };
