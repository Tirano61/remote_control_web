'use strict';

// Administration of devices (WEB Prompt 39), in real Chrome, against an ISOLATED
// backend and a simulated tablet that enrolls through the real API. See README.md.
//
//   node tool/device_administration/scenarios.js --admin <json file> \
//        --web-root <flutter build web output> --socket-io <socket.io.min.js> \
//        --out <dir> [--only A,D] [--widths 1440,420]
//   node tool/device_administration/scenarios.js --serve --web-root … --socket-io …
//
// Several runs at once can share the pages of one `--serve`.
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

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png', '.otf': 'font/otf', '.ttf': 'font/ttf' };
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

const ctx = {};

/// Counts the peer connections of the page and the frames its video decodes.
const PROBE = `(() => {
  const Real = RTCPeerConnection; const all = window.__peers = [];
  window.RTCPeerConnection = class extends Real { constructor(...a) { super(...a); all.push(this); } };
  window.__frames = async () => { let n = 0; for (const p of all) { if (p.connectionState === 'closed') continue;
    for (const s of (await p.getStats()).values()) if (s.type === 'inbound-rtp' && s.kind === 'video') n += s.framesDecoded ?? 0; } return n; };
})();`;

async function open(token, prefix) {
  const c = await openConsole({
    chrome: ctx.chrome, web: `http://127.0.0.1:${WEB_PORT}`, proxyPort: new URL(BACKEND).port,
    token, out: OUT, shotPrefix: prefix, before: PROBE,
  });
  const { page } = c;
  // Everything the page ever printed, and the bodies it wrote: in memory, to
  // look for what must not be there.
  c.printed = [];
  c.writes = [];
  page.on('Runtime.consoleAPICalled', ({ args: values }) => c.printed.push(values.map((v) => v.value ?? v.description ?? '').join(' ')));
  page.on('Runtime.exceptionThrown', ({ exceptionDetails }) => c.printed.push(`EXCEPTION ${exceptionDetails.exception?.description ?? exceptionDetails.text}`));
  page.on('Network.requestWillBeSent', ({ request }) => {
    if (!['POST', 'PATCH'].includes(request.method)) return;
    c.writes.push({ what: `${request.method} ${new URL(request.url).pathname}`, body: request.postData ? JSON.parse(request.postData) : null });
  });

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
  /// Replaces the text of the field labelled `label`.
  c.type = async (label, text) => {
    const box = await until(`field ${label}`, () => page.eval(`(() => { let best = null; const walk = (r) => { for (const n of r.querySelectorAll('*')) {
      if (['INPUT', 'TEXTAREA'].includes(n.tagName) && !n.readOnly && (n.getAttribute('aria-label') ?? '').includes(${JSON.stringify(label)})) { const b = n.getBoundingClientRect(); if (b.width) best = { x: b.x + b.width / 2, y: b.y + b.height / 2 }; }
      if (n.shadowRoot) walk(n.shadowRoot); } }; walk(document); return best; })()`), 10000);
    await page.click(box.x, box.y);
    await sleep(300);
    for (const type of ['keyDown', 'keyUp']) await page.send('Input.dispatchKeyEvent', { type, key: 'a', code: 'KeyA', windowsVirtualKeyCode: 65, modifiers: 2, commands: type === 'keyDown' ? ['selectAll'] : [] });
    await page.send('Input.insertText', { text });
    await sleep(350);
  };
  c.search = async (text) => { await c.type('Buscar por nombre, identificador o modelo', text); };
  /// The menu of the only row left by the search.
  c.choose = async (action) => { await c.tap('ACCIONES'); await sleep(300); await c.tap(action); };
  c.administration = async () => { await c.tap('Administración', 'ADMINISTRACIÓN'); await c.sees('NUEVO'); };
  /// With the list narrowed to one device: what its own row says. The words
  /// alone are not enough, the filters have the same ones.
  c.seesPresence = (isOnline) => c.sees(isOnline ? '●' : '○');
  c.setOffline = (offline) => page.send('Network.emulateNetworkConditions', { offline, latency: 0, downloadThroughput: -1, uploadThroughput: -1 });
  c.resize = async (width, height) => { await page.send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false }); await sleep(900); };
  c.code = async () => (/(?<!\d)(\d{3}) (\d{3})(?!\d)/.exec(await c.screen()) ?? []).slice(1).join('');
  c.count = (what) => c.requests.filter((r) => r === what).length;
  /// Where a code could have been left behind.
  c.leftovers = async (code) => {
    const stored = await page.eval('JSON.stringify([Object.entries(localStorage), Object.entries(sessionStorage), document.cookie, location.href])');
    const spaced = `${code.slice(0, 3)} ${code.slice(3)}`;
    const hit = (text) => text.includes(code) || text.includes(spaced);
    return { stored: hit(stored), printed: c.printed.some(hit) };
  };
  ctx.open.push(c);
  await c.sees('DISPOSITIVOS', 30000);
  return c;
}

// --- the simulated tablet ---------------------------------------------------

const tablet = {
  eval: (code) => ctx.devicePage.eval(code),
  connect: (token) => tablet.eval(`device.connect({ backend: ${JSON.stringify(BACKEND)}, token: ${JSON.stringify(token)} })`),
  socketOpen: () => tablet.eval('Boolean(socket?.connected)'),
  login: ({ deviceId, deviceSecret }) => call('POST', '/device-auth/login', { body: { deviceId, deviceSecret } }),
};
const api = () => ({ token: ctx.admin.token });
const deviceOf = (id) => must('GET', `/devices/${id}`, api());

/// Enrolls a device through the same two calls the tablet makes.
async function enroll(publicId, code) {
  const activated = await must('POST', '/device-enrollment/activate', { body: { publicId, code, manufacturer: 'Simulado', model: 'SIM-39', androidVersion: '14', appVersion: '1.4.39' } });
  return { deviceId: activated.deviceId, deviceSecret: activated.deviceSecret };
}

/// A device of its own for a scenario, ready and connected, without the UI.
async function readyDevice(name) {
  const created = await must('POST', '/devices', { ...api(), body: { name } });
  const { enrollmentCode } = await must('POST', `/devices/${created.id}/enrollment`, api());
  const credential = await enroll(created.publicId, enrollmentCode);
  const { data } = await tablet.login(credential);
  await tablet.connect(data.token);
  return { ...created, credential, token: data.token };
}

/// An assistance of the signed-in administrator, through every real step.
async function assist(c, device) {
  const request = await must('POST', '/support-requests', { token: device.token });
  await must('POST', `/support-requests/${request.id}/assign`, api());
  await must('POST', `/support-requests/${request.id}/accept`, { token: device.token });
  const session = await must('POST', '/remote-sessions', { ...api(), body: { supportRequestId: request.id } });
  if (!(await tablet.eval(`device.join('${session.id}')`))) throw new Error('the tablet could not join');
  await c.page.send('Page.reload');
  await c.sees('Conexión remota establecida', 60000);
  await until('ACTIVE', async () => (await must('GET', `/remote-sessions/${session.id}`, api())).status === 'ACTIVE', 20000);
  await until('video', () => c.page.eval('__frames()'), 20000);
  return session.id;
}

// --- the scenarios ----------------------------------------------------------

const check = (r, what, ok, detail = '') => {
  r.checks.push({ what, ok: Boolean(ok), detail: String(detail) });
  console.log(`   ${ok ? 'ok  ' : 'FAIL'} ${what}${detail === '' ? '' : ` — ${detail}`}`);
};
const NAME = `P39 ${Date.now().toString(36)}${process.pid}`;

const scenarios = {
  async A(r) {
    r.title = 'an administrator reaches the administration';
    const c = ctx.console;
    check(r, 'PANEL, HISTORIAL and ADMINISTRACIÓN', /PANEL/.test(await c.screen()) && /HISTORIAL/.test(await c.screen()) && /ADMINISTRACIÓN/.test(await c.screen()));
    const reads = c.count('GET /devices');
    await c.administration();
    check(r, 'the list, with no read of its own', c.count('GET /devices') === reads);
    await c.shot('administration');
  },

  async B(r) {
    r.title = 'a technician does not';
    const c = await open(ctx.tech.token, 'B');
    const text = await c.screen();
    check(r, 'PANEL and HISTORIAL, no ADMINISTRACIÓN', /PANEL/.test(text) && /HISTORIAL/.test(text) && !/ADMINISTRACI/i.test(text));
    await c.shot('technician');
    await c.tap('Ver ficha del dispositivo');
    await c.sees('FICHA', 5000).catch(() => c.sees('ESTADO ACTUAL'));
    check(r, 'nor in the detail of a device', !/ADMINISTRACI|DESHABILITAR|RE-ENROLAR|EDITAR DATOS/.test(await c.screen()));
    await c.shot('technician-detail');
    // Documented: hiding it is not what protects it.
    const direct = await call('POST', '/devices', { token: ctx.tech.token, body: { name: 'directo' } });
    check(r, 'LIMITATION: the contract lets a technician call the endpoints', direct.status === 201, `POST /devices -> ${direct.status}`);
    const plain = await call('POST', '/devices', { token: ctx.plain.token, body: { name: 'directo' } });
    check(r, 'any other role is refused by the backend', plain.status === 403, `${plain.status}`);
    await c.page.close();
  },

  async C(r) {
    r.title = 'create a device';
    const c = ctx.console;
    await c.tap('NUEVO DISPOSITIVO');
    await c.sees('Nuevo dispositivo');
    await c.shot('form');
    await c.type('Nombre', NAME);
    await c.type('Modelo', 'SIM');
    const box = await c.find('CREAR DISPOSITIVO');
    await Promise.all([c.page.click(box.x, box.y), c.page.click(box.x, box.y)]); // A double click.
    await c.sees('Dispositivo creado');
    const publicId = /\d{3}-\d{3}-\d{3}/.exec((await c.screen()).split('Identificador del dispositivo').pop())?.[0];
    const listed = (await must('GET', '/devices', api())).filter((d) => d.name === NAME);
    ctx.device = listed[0];
    check(r, 'one device, after a double click', listed.length === 1 && c.writes.filter((w) => w.what === 'POST /devices').length === 1);
    check(r, 'the identifier on screen is the one the backend generated', (await c.screen()).includes(ctx.device.publicId), publicId);
    check(r, 'only documented fields were sent', JSON.stringify(Object.keys(c.writes.find((w) => w.what === 'POST /devices').body)) === '["name","model"]');
    check(r, 'no code was asked for', !c.writes.some((w) => w.what.endsWith('/enrollment')));
    await c.shot('created');
  },

  async D(r) {
    r.title = 'generate the activation code';
    const c = ctx.console;
    await c.tap('GENERAR CÓDIGO DE ACTIVACIÓN');
    await until('a code', () => c.code(), 15000);
    ctx.code = await c.code();
    const text = await c.screen();
    check(r, 'six digits, the identifier and the time left', /^\d{6}$/.test(ctx.code) && text.includes(ctx.device.publicId) && /Vence el \d\d\/\d\d \d\d:\d\d · quedan (30:00|29:\d\d)/.test(text));
    check(r, 'one request', c.writes.filter((w) => w.what.endsWith('/enrollment')).length === 1);
    await c.shot('code');
    const left = await c.leftovers(ctx.code);
    check(r, 'not in any browser storage, not printed', !left.stored && !left.printed);
  },

  async E(r) {
    r.title = 'enroll a simulated tablet with what is on screen';
    const wrong = await call('POST', '/device-enrollment/activate', { body: { publicId: ctx.device.publicId, code: ctx.code === '000000' ? '111111' : '000000' } });
    check(r, 'a wrong code is refused', wrong.status === 401);
    ctx.credential = await enroll(ctx.device.publicId, ctx.code);
    check(r, 'the code on screen works', ctx.credential.deviceId === ctx.device.id);
    const again = await call('POST', '/device-enrollment/activate', { body: { publicId: ctx.device.publicId, code: ctx.code } });
    check(r, 'once', again.status === 401);
  },

  async F(r) {
    r.title = 'the console sees it online';
    const c = ctx.console;
    const { data } = await tablet.login(ctx.credential);
    const before = await c.screen();
    await tablet.connect(data.token);
    await c.seesPresence(true);
    await c.shot('online-in-dialog');
    check(r, 'in the dialog, without touching anything', before.includes('○') && !before.includes('●'));
    await c.tap('CERRAR');
    await c.gone('Código de activación');
    check(r, 'the code is gone with the dialog', (await c.code()) === '');
    await c.search(NAME);
    await c.seesPresence(true);
    check(r, 'and in the list', !(await c.screen()).includes('○'));
    check(r, 'with what the tablet declared when it was activated', /Simulado/.test(await c.screen()) && /SIM-39/.test(await c.screen()));
    await c.shot('online-in-list');
  },

  async G(r) {
    r.title = 'edit it';
    const c = ctx.console;
    const before = await deviceOf(ctx.device.id);
    await c.choose('EDITAR DATOS');
    await c.sees('Editar dispositivo');
    await c.type('Nombre', `${NAME} editado`);
    await c.shot('edit');
    await c.tap('GUARDAR CAMBIOS');
    await c.sees(`${NAME} editado`);
    const after = await deviceOf(ctx.device.id);
    const sent = c.writes.filter((w) => w.what.startsWith('PATCH')).at(-1);
    check(r, 'only the changed field was sent', JSON.stringify(Object.keys(sent.body)) === '["name"]');
    check(r, 'the backend has it, and nothing else moved', after.name === `${NAME} editado` && after.model === before.model && after.publicId === before.publicId && after.isActive && after.isOnline);
  },

  async H(r) {
    r.title = 'disable it';
    const c = ctx.console;
    await c.choose('DESHABILITAR');
    await c.sees('¿Deshabilitar el dispositivo?');
    check(r, 'asks first, and nothing happened yet', (await deviceOf(ctx.device.id)).isActive);
    await c.shot('disable');
    await c.tap('DESHABILITAR');
    await c.sees('DESHABILITADO');
    await c.seesPresence(false);
    const device = await deviceOf(ctx.device.id);
    check(r, 'the backend has it disabled and offline', !device.isActive && !device.isOnline);
    check(r, 'the tablet lost its connection', !(await tablet.socketOpen()));
    const login = await tablet.login(ctx.credential);
    check(r, 'and cannot authenticate', login.status === 401 && login.data.code === 'DEVICE_CREDENTIAL_REJECTED');
    check(r, 'only isActive was sent', JSON.stringify(c.writes.at(-1).body) === '{"isActive":false}');
    await c.shot('disabled');
    await c.tap('Deshabilitados');
    check(r, 'the filter finds it', (await c.screen()).includes(`${NAME} editado`));
    await c.tap('Habilitados');
    await c.sees('Ningún dispositivo coincide');
    await c.tap('Todos');
  },

  async I(r) {
    r.title = 'enable it again';
    const c = ctx.console;
    await c.choose('HABILITAR');
    await c.sees('¿Habilitar el dispositivo?');
    await c.shot('enable');
    await c.tap('HABILITAR');
    await c.gone('¿Habilitar el dispositivo?');
    await c.gone('DESHABILITADO');
    check(r, 'enabled, and still offline: nothing is claimed', /HABILITADO/.test(await c.screen()) && /○/.test(await c.screen()));
    const login = await tablet.login(ctx.credential);
    check(r, 'the same credential is accepted again', login.status === 200);
    await tablet.connect(login.data.token);
    await c.seesPresence(true);
    check(r, 'and the tablet comes back online', (await deviceOf(ctx.device.id)).isOnline);
  },

  async J(r) {
    r.title = 're-enroll it';
    const c = ctx.console;
    const old = ctx.credential;
    await c.choose('RE-ENROLAR');
    await c.sees('revoca la credencial anterior');
    await c.shot('re-enroll');
    await c.tap('GENERAR CÓDIGO');
    await until('a code', () => c.code(), 15000);
    const code = await c.code();
    check(r, 'issuing the code interrupted nothing', (await tablet.socketOpen()) && (await deviceOf(ctx.device.id)).isOnline && (await tablet.login(old)).status === 200);
    ctx.credential = await enroll(ctx.device.publicId, code);
    await until('the old connection closed', async () => !(await tablet.socketOpen()), 10000);
    const rejected = await tablet.login(old);
    check(r, 'using it did: the previous credential is refused', rejected.status === 401 && rejected.data.code === 'DEVICE_CREDENTIAL_REJECTED');
    await c.seesPresence(false);
    const login = await tablet.login(ctx.credential);
    await tablet.connect(login.data.token);
    await c.seesPresence(true);
    check(r, 'the new one connects', login.status === 200);
    const left = await c.leftovers(code);
    check(r, 'the second code was left nowhere either', !left.stored && !left.printed);
    await c.tap('CERRAR');
  },

  async K(r) {
    r.title = 'disable a device during its own assistance';
    const c = ctx.console;
    const device = await readyDevice(`${NAME} K`);
    const id = await assist(c, device);
    await c.administration();
    await c.sees('Tienes una asistencia en curso');
    await c.search(`${NAME} K`);
    await c.choose('DESHABILITAR');
    await c.sees('terminará ahora');
    await c.shot('warning');
    await c.tap('DESHABILITAR');
    await c.sees('DESHABILITADO');
    const session = await must('GET', `/remote-sessions/${id}`, api());
    check(r, 'the backend ended it', session.status === 'CLOSED' && session.endedBy === 'SYSTEM', `${session.status}/${session.endedBy}`);
    check(r, 'the console did not close it itself', c.count(`POST /remote-sessions/${id}/close`) === 0);
    await until('peers closed', () => c.page.eval(`__peers.every((p) => p.connectionState === 'closed')`), 10000);
    check(r, 'and released its peer connection', true);
    await c.gone('Tienes una asistencia en curso');
    // Enabling it again must not bring the session back.
    const peers = await c.page.eval('__peers.length');
    await c.choose('HABILITAR');
    await c.tap('HABILITAR');
    await c.gone('DESHABILITADO');
    const login = await tablet.login(device.credential);
    await tablet.connect(login.data.token);
    await c.tap('PANEL');
    await c.sees('Finalizada por el sistema');
    await sleep(3000);
    check(r, 'enabled again, nothing came back', (await c.page.eval('__peers.length')) === peers && !(await c.screen()).includes('Conexión remota establecida') && (await must('GET', `/remote-sessions/${id}`, api())).status === 'CLOSED');
    await c.shot('ended');
  },

  async M(r) {
    r.title = 'create a device during the assistance of another one';
    const c = ctx.console;
    const device = await readyDevice(`${NAME} M`);
    const id = await assist(c, device);
    const peers = await c.page.eval('__peers.length');
    const reads = c.count('GET /remote-sessions/current');
    const frames = await c.page.eval('__frames()');
    await c.administration();
    await c.tap('NUEVO DISPOSITIVO');
    await c.type('Nombre', `${NAME} otro`);
    await c.tap('CREAR DISPOSITIVO');
    await c.sees('Dispositivo creado');
    await c.tap('GENERAR CÓDIGO DE ACTIVACIÓN');
    await until('a code', () => c.code(), 15000);
    await c.shot('code-during-assistance');
    await c.tap('CERRAR');
    const decoded = (await c.page.eval('__frames()')) - frames;
    check(r, 'the video kept being decoded meanwhile', decoded > 20, `${decoded} frames`);
    check(r, 'the same peer connection, connected', (await c.page.eval('__peers.length')) === peers && (await c.page.eval('__peers.at(-1).connectionState')) === 'connected');
    check(r, 'the session was not even read again', c.count('GET /remote-sessions/current') === reads);
    await c.tap('VOLVER A LA ASISTENCIA');
    await c.sees('Conexión remota establecida');
    const acknowledged = await tablet.eval('device.acknowledged');
    await c.tap('Inicio', 'INICIO', 'Home');
    await until('a command acknowledged', async () => (await tablet.eval('device.acknowledged')) > acknowledged, 10000);
    check(r, 'and remote control still works', true);
    await c.shot('assistance');
    const session = await must('GET', `/remote-sessions/${id}`, api());
    check(r, 'still ACTIVE in the backend', session.status === 'ACTIVE');
    await must('POST', `/remote-sessions/${id}/close`, api());
    await tablet.eval('device.leave()');
  },

  async L(r) {
    r.title = 'every width';
    const c = ctx.console;
    const long = `Tablet de la balanza de la tolva del silo número catorce ${NAME}`;
    await must('POST', '/devices', { ...api(), body: { name: long, manufacturer: 'Fabricante con un nombre largo', model: 'MODELO_LARGUISIMO_1234567890' } });
    const overflows = () => c.printed.filter((l) => /overflowed by|EXCEPTION/.test(l)).length;
    for (const width of (args.widths ?? '1920,1440,1280,1024,768,420').split(',').map(Number)) {
      await c.resize(width, width < 600 ? 860 : 900);
      await c.page.send('Page.reload');
      await sleep(500);
      await c.sees('DISPOSITIVOS', 30000);
      await c.administration();
      await c.sees('silo número catorce');
      await c.shot(`${width}-list`);
      await c.tap('NUEVO DISPOSITIVO', 'NUEVO');
      await c.sees('Nuevo dispositivo');
      await c.shot(`${width}-form`);
      await c.tap('CANCELAR');
      await c.search(long);
      await c.choose('GENERAR CÓDIGO DE ACTIVACIÓN');
      await c.tap('GENERAR CÓDIGO');
      await until('a code', () => c.code(), 15000);
      await c.shot(`${width}-code`);
      await c.tap('CERRAR');
      await c.choose('DESHABILITAR');
      await c.shot(`${width}-disable`);
      await c.tap('CANCELAR');
      await c.tap('VER FICHA');
      await c.sees('VOLVER A ADMINISTRACIÓN');
      await c.shot(`${width}-detail`);
      const sideways = await c.page.eval('document.documentElement.scrollWidth > innerWidth');
      check(r, `${width} px`, overflows() === 0 && !sideways, `overflows ${overflows()}`);
    }
    await c.resize(1440, 1000);
  },

  async X(r) {
    r.title = 'EXTRA: the network is lost while creating';
    const c = ctx.console;
    await c.page.send('Page.reload');
    await c.sees('DISPOSITIVOS', 30000);
    await c.administration();
    await c.tap('NUEVO DISPOSITIVO');
    await c.type('Nombre', `${NAME} sin red`);
    await c.setOffline(true);
    await c.tap('CREAR DISPOSITIVO');
    await c.sees('podrías crearlo dos veces', 30000);
    check(r, 'says that it does not know, and keeps the form', (await c.screen()).includes(`${NAME} sin red`));
    await c.shot('network');
    await c.setOffline(false);
    await c.tap('CREAR DISPOSITIVO');
    await c.sees('Dispositivo creado', 30000);
    check(r, 'sent again by the user, created once', (await must('GET', '/devices', api())).filter((d) => d.name === `${NAME} sin red`).length === 1);
    await c.tap('CERRAR');
  },

  async Y(r) {
    r.title = 'EXTRA: a code expires on screen';
    const c = ctx.console;
    await c.search(`${NAME} sin red`);
    await c.choose('GENERAR CÓDIGO DE ACTIVACIÓN');
    await c.tap('GENERAR CÓDIGO');
    await until('a code', () => c.code(), 15000);
    // The clock of the page, half an hour later.
    await c.page.eval('void (() => { const real = Date.now.bind(Date); Date.now = () => real() + 30 * 60000; })()');
    await c.sees('El código venció');
    check(r, 'it left the screen', (await c.code()) === '');
    await c.shot('expired');
    await c.tap('CERRAR');
  },

  async Z(r) {
    r.title = 'EXTRA: the session is revoked with a code on screen';
    const c = ctx.console;
    await c.page.send('Page.reload');
    await c.sees('DISPOSITIVOS', 30000);
    await c.administration();
    await c.search(`${NAME} sin red`);
    await c.choose('GENERAR CÓDIGO DE ACTIVACIÓN');
    await c.tap('GENERAR CÓDIGO');
    await until('a code', () => c.code(), 15000);
    const code = await c.code();
    await must('PATCH', `/auth/users/${ctx.admin.id}`, { token: ctx.root.token, body: { isActive: false } });
    await c.sees(/Contraseña|contraseña|INGRESAR/, 20000);
    await sleep(800);
    const text = await c.screen();
    check(r, 'the login page, with no dialog over it', !text.includes('Código de activación') && (await c.code()) === '');
    const left = await c.leftovers(code);
    check(r, 'and the code nowhere', !left.stored && !left.printed);
    const requests = c.requests.length;
    await sleep(4000);
    check(r, 'nothing else was asked for', c.requests.length === requests);
    await c.shot('revoked');
  },
};

(async () => {
  for (const [server, port] of [[web, WEB_PORT], [devicePage, DEVICE_PORT]]) {
    await new Promise((resolve, reject) => {
      // Already there: the `--serve` of somebody else, with the same pages.
      server.once('error', (error) => (error.code === 'EADDRINUSE' && !('serve' in args) ? resolve() : reject(error)));
      server.listen(port, '127.0.0.1', resolve);
    });
  }
  if ('serve' in args) { console.log('serving'); return; }
  const root = JSON.parse(fs.readFileSync(args.admin, 'utf8')).admin;
  ctx.open = [];
  // Temporary identities of the disposable database.
  const suffix = `${Date.now().toString(36)}${process.pid}`;
  const account = async (name, role) => {
    const login = { email: `${role}.${suffix}@p39.test`, password: `Aa1${randomBytes(8).toString('hex')}` };
    await must('POST', '/auth/register', { token: ctx.root.token, body: { ...login, fullName: name, roles: [role] } });
    return must('POST', '/auth/login', { body: login });
  };
  ctx.root = await must('POST', '/auth/login', { body: { email: root.email, password: root.password } });
  ctx.admin = await account('Admin Pruebas', 'admin');
  const only = args.only ? args.only.split(',') : Object.keys(scenarios);
  if (only.includes('B')) {
    ctx.tech = await account('Técnico Pruebas', 'tecnico');
    ctx.plain = await account('Ventas Pruebas', 'sales');
  }
  if (!(await must('GET', '/devices', api())).length) await must('POST', '/devices', { ...api(), body: { name: 'Existente' } });

  const deviceChrome = await launchChrome({
    executable: CHROME,
    flags: ['--disable-features=WebRtcHideLocalIpsWithMdns', '--autoplay-policy=no-user-gesture-required'],
  });
  ctx.chrome = await launchChrome({ executable: CHROME });
  console.log(`Chrome: ${ctx.chrome.version}`);
  ctx.devicePage = await deviceChrome.newPage();
  await ctx.devicePage.send('Page.navigate', { url: `http://127.0.0.1:${DEVICE_PORT}/` });
  await until('the simulator', () => tablet.eval('Boolean(window.device?.connect && window.io)').catch(() => false), 15000);
  ctx.console = await open(ctx.admin.token, 'admin');
  await ctx.console.resize(1440, 1000);

  const results = [];
  for (const id of only) {
    const r = { id, checks: [] };
    const startedAt = Date.now();
    console.log(`\n${id}`);
    try {
      await scenarios[id](r);
    } catch (error) {
      check(r, 'ran to the end', false, error.message);
      await ctx.console.shot(`${id}-error`).catch(() => {});
    }
    r.seconds = Math.round((Date.now() - startedAt) / 1000);
    r.ok = r.checks.length > 0 && r.checks.every((k) => k.ok);
    console.log(`   ${r.ok ? 'PASS' : 'FAIL'} ${id} — ${r.title} (${r.seconds} s)`);
    results.push(r);
    // From C to J each one starts where the previous one ended.
    if (!r.ok && 'CDEFGHIJ'.includes(id)) { console.log('\nstopped: the rest depends on it'); break; }
  }
  const secrets = [ctx.admin.token, ctx.tech?.token, ctx.credential?.deviceSecret].filter(Boolean);
  const leaked = ctx.open.some((c) => c.printed.some((line) => secrets.some((s) => line.includes(s))));
  const errors = ctx.open.flatMap((c) => c.printed.filter((l) => /EXCEPTION|overflowed by/.test(l)).map((l) => l.slice(0, 200)));
  console.log(`\ntokens or secrets printed: ${leaked ? 'YES' : 'none'}; exceptions: ${errors.length}`);
  errors.slice(0, 5).forEach((e) => console.log(`   ${e}`));
  fs.writeFileSync(path.join(OUT, `results-${results.map((r) => r.id).join('')}${args.widths ? `-${args.widths.replaceAll(',', '-')}` : ''}.json`), JSON.stringify({ chrome: ctx.chrome.version, leaked, errors, results }, null, 2));
  await deviceChrome.close();
  await ctx.chrome.close();
  console.log(`${results.filter((r) => r.ok).length}/${results.length} scenarios`);
  process.exit(results.every((r) => r.ok) && !leaked && errors.length === 0 ? 0 : 1);
})().catch((error) => { console.error(error.message); process.exit(1); });
