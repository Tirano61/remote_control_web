'use strict';

// Establishment watchdog scenarios (WEB Prompt 36), in real Chrome, with real
// WebRTC on both ends, against an ISOLATED backend. See README.md.
//
//   node tool/webrtc_watchdog/scenarios.js --admin <json file> \
//        --socket-io <socket.io.min.js> --out <dir> [--only A,D] [--ice URL]
//
// Nothing here prints or stores a password, a token, an SDP or a candidate.

const fs = require('node:fs');
const http = require('node:http');
const net = require('node:net');
const path = require('node:path');
const { launchChrome, sleep } = require('./cdp.js');

const args = Object.fromEntries(process.argv.slice(2).join(' ').split('--').filter(Boolean)
  .map((a) => { const [k, ...v] = a.trim().split(' '); return [k, v.join(' ')]; }));
const BACKEND = args.backend ?? 'http://127.0.0.1:3200';
const WEB = args.web ?? 'http://127.0.0.1:5173';
const ICE = args.ice ?? 'http://127.0.0.1:3479';
const CHROME = args.chrome ?? 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const PROXY_PORT = 3201; // What the console is built against: BACKEND_BASE_URL.
const DEVICE_PORT = 5180;
const OUT = path.resolve(args.out);
fs.mkdirSync(OUT, { recursive: true });
for (const url of [BACKEND, WEB, ICE]) {
  if (!['127.0.0.1', 'localhost'].includes(new URL(url).hostname)) {
    console.error(`refused: ${url} is not a loopback address`);
    process.exit(2);
  }
}
const admin = JSON.parse(fs.readFileSync(args.admin, 'utf8')).admin;

// --- the isolated backend ---------------------------------------------------

async function call(method, route, { body, token, allow = [] } = {}) {
  const response = await fetch(BACKEND + route, {
    method,
    headers: {
      ...(body ? { 'content-type': 'application/json' } : {}),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await response.text();
  if (!response.ok && !allow.includes(response.status)) {
    throw new Error(`${method} ${route} -> ${response.status}`);
  }
  return text ? JSON.parse(text) : null;
}

// The console's way to the backend, so that it alone can lose it.
const links = new Set();
let isCut = false;
const proxy = net.createServer((client) => {
  if (isCut) { client.destroy(); return; }
  const upstream = net.connect(Number(new URL(BACKEND).port), '127.0.0.1');
  const end = () => { client.destroy(); upstream.destroy(); links.delete(client); };
  links.add(client);
  for (const side of [client, upstream]) side.on('error', end).on('close', end);
  client.pipe(upstream).pipe(client);
});
async function cutConsole(ms) {
  isCut = true;
  for (const client of links) client.destroy();
  await sleep(ms);
  isCut = false;
}

const devicePage = http.createServer((request, response) => {
  const files = {
    '/': [path.join(__dirname, 'device_simulator.html'), 'text/html'],
    '/socket.io.js': [args['socket-io'], 'text/javascript'],
  };
  const file = files[request.url];
  if (!file) { response.writeHead(404).end(); return; }
  response.writeHead(200, { 'content-type': file[1] }).end(fs.readFileSync(file[0]));
});

// --- the two ends -----------------------------------------------------------

const probe = fs.readFileSync(path.join(__dirname, '../ice_audit/ice_audit_lib.js'), 'utf8');
const ctx = { shots: 0 };

/// The console, loaded from nothing: what it knows comes from the backend.
async function openConsole({ override = null } = {}) {
  const page = await ctx.consoleChrome.newPage();
  const c = { page, t0: Date.now(), log: [], requests: [], offers: 0 };
  page.on('Runtime.consoleAPICalled', ({ args: values }) => {
    const text = values.map((v) => v.value ?? '').join(' ');
    if (!text.includes('[remote_control_web]')) return;
    c.log.push({ at: Date.now() - c.t0, text: text.replace('[remote_control_web] ', '').trim() });
  });
  page.on('Network.requestWillBeSent', ({ request }) => {
    if (!request.url.startsWith(`http://127.0.0.1:${PROXY_PORT}/`) || request.method === 'OPTIONS') return;
    c.requests.push(`${request.method} ${new URL(request.url).pathname}`);
  });
  page.on('Network.webSocketFrameSent', ({ response }) => {
    if (response.payloadData.includes('"webrtc:offer"')) c.offers++;
  });
  // The token goes where the application keeps it, as a sign in would leave it.
  await page.send('Page.navigate', { url: `${WEB}/favicon.png` });
  await sleep(300);
  await page.eval(`localStorage.setItem('remote_control_web.user_token', ${JSON.stringify(JSON.stringify(ctx.tech.token))})`);
  await page.send('Page.addScriptToEvaluateOnNewDocument', {
    source: `${probe}; IceAudit.installProbe({ override: ${JSON.stringify(override)} });`,
  });
  c.t0 = Date.now();
  await page.send('Page.navigate', { url: `${WEB}/` });

  c.setOverride = (value) => page.eval(`void (__iceAuditProbe.override = ${JSON.stringify(value)})`);
  c.peers = () => page.eval(`__iceAuditProbe.connections.map(({ pc }) => ({ connection: pc.connectionState, ice: pc.iceConnectionState }))`);
  c.openPeers = async () => (await c.peers()).filter((p) => p.connection !== 'closed').length;
  c.selectedPair = () => page.eval(`__iceAuditProbe.sample(1).then((s) => s && { pair: s.selectedPair ?? s.pair ?? null, frames: s.inboundVideo?.framesDecoded ?? 0 })`);
  // The screen as the technician reads it: Flutter's semantics tree.
  c.text = () => page.eval(`(() => {
    const out = [];
    const walk = (root) => {
      const placeholder = root.querySelector('flt-semantics-placeholder');
      if (placeholder) placeholder.click();
      for (const node of root.querySelectorAll('*')) {
        if (node.tagName.toLowerCase() === 'flt-semantics') {
          const label = node.getAttribute('aria-label');
          if (label) out.push(label);
          for (const child of node.childNodes) {
            if (child.nodeType === 3) out.push(child.data);
            else if (child.tagName === 'SPAN') out.push(child.textContent);
          }
        }
        if (node.shadowRoot) walk(node.shadowRoot);
      }
    };
    walk(document);
    return out.join('\\n');
  })()`);
  c.press = async (label) => {
    let box = await c.find(label);
    // Below the fold: the semantics tree only holds what is on screen.
    for (let i = 0; !box && i < 8; i++) {
      await page.send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: 300, y: 850, deltaX: 0, deltaY: 300 });
      await sleep(400);
      box = await c.find(label);
    }
    if (!box) throw new Error(`no button: ${label}`);
    await page.click(box.x, box.y);
    await sleep(400);
  };
  c.find = (label) => page.eval(`(() => {
      let best = null;
      const walk = (root) => {
        for (const node of root.querySelectorAll('*')) {
          if (node.tagName.toLowerCase() === 'flt-semantics' &&
              ((node.getAttribute('aria-label') ?? '') + ' ' + node.textContent).includes(${JSON.stringify(label)}) &&
              (node.getAttribute('role') === 'button' || node.hasAttribute('flt-tappable') || node.getAttribute('role') === 'tab')) {
            const r = node.getBoundingClientRect();
            if (!best || r.width * r.height < best.w * best.h) best = { x: r.x + r.width / 2, y: r.y + r.height / 2, w: r.width, h: r.height };
          }
          if (node.shadowRoot) walk(node.shadowRoot);
        }
      };
      walk(document);
      return best && best.y > 0 && best.y < innerHeight ? best : null;
    })()`);
  c.saw = (pattern, since = 0) => c.log.find((l) => l.at >= since && pattern.test(l.text));
  c.all = (pattern) => c.log.filter((l) => pattern.test(l.text));
  c.reads = () => c.requests.filter((r) => r === 'GET /remote-sessions/current').length;
  c.now = () => Date.now() - c.t0;
  c.shot = (name) => page.screenshot(path.join(OUT, `${ctx.id}-${++ctx.shots}-${name}.png`));
  return c;
}

const device = {
  eval: (code) => ctx.devicePage.eval(code),
  behave: (b) => device.eval(`void (device.behaviour = { answerDelayMs: 0, candidates: 'normal', staleAnswer: false, ...${JSON.stringify(b)} })`),
  state: () => device.eval(`({ offers: device.offers, answers: device.answers, acknowledged: device.acknowledged, connection: device.connectionState, joined: device.joined })`),
};

async function until(what, check, timeoutMs = 60000) {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    const value = await check();
    if (value) return value;
    if (Date.now() > deadline) throw new Error(`never happened: ${what}`);
    await sleep(100);
  }
}

/// A new assistance, through the same steps a person takes, up to the session.
async function newAssistance(behaviour = {}) {
  const request = await call('POST', '/support-requests', { token: ctx.device.token });
  await call('POST', `/support-requests/${request.id}/assign`, { token: ctx.tech.token });
  await call('POST', `/support-requests/${request.id}/accept`, { token: ctx.device.token });
  const session = await call('POST', '/remote-sessions', { token: ctx.tech.token, body: { supportRequestId: request.id } });
  await device.behave(behaviour);
  if (!(await device.eval(`device.join('${session.id}')`))) throw new Error('the device could not join');
  return session.id;
}

const sessionOf = (id) => call('GET', `/remote-sessions/${id}`, { token: ctx.tech.token });
const ESTABLISHED = /negotiation established/;
const TIMED_OUT = /negotiation timed out/;

async function connected(c, since = 0) {
  // Not the watchdog's own line: the same scenarios run on a console without it.
  await until('connected', () => c.saw(/peer connection connected/, since), 90000);
  await until('the notice', async () => (await c.text()).includes('Conexión remota establecida'), 15000);
}

/// A working assistance whose connection then dies on the tablet's side, with
/// the console's next ones under `override`.
async function workingThenLost(c, override) {
  await connected(c);
  await until('ACTIVE', async () => (await sessionOf(c.sessionId)).status === 'ACTIVE', 15000);
  await c.setOverride(override);
  c.lostAt = c.now();
  await device.eval('device.dropPeer()');
}

const turn = async ({ wrong = false, closed = false } = {}) => {
  const credentials = await (await fetch(`${ICE}/turn-credentials?label=p36&ttl=600`)).json();
  const config = await (await fetch(`${ICE}/config`)).json();
  return {
    iceTransportPolicy: 'relay',
    iceServers: [{
      urls: closed ? `turn:${config.bind}:${config.closedPort}?transport=udp` : credentials.urls.find((u) => u.endsWith('transport=udp')),
      username: credentials.username,
      credential: wrong ? `x${credentials.credential}` : credentials.credential,
    }],
  };
};
const RELAY_ONLY_WITHOUT_RELAY = { iceTransportPolicy: 'relay', iceServers: [] };

// --- the scenarios ----------------------------------------------------------

const check = (record, what, ok, detail = '') => {
  record.checks.push({ what, ok: Boolean(ok), detail: String(detail) });
  console.log(`   ${ok ? 'ok  ' : 'FAIL'} ${what}${detail === '' ? '' : ` — ${detail}`}`);
};

const scenarios = {
  async A(r) {
    r.title = 'a normal connection, well before its time';
    const id = await newAssistance();
    const c = r.console = await openConsole(); c.sessionId = id;
    await connected(c);
    await sleep(25000); // Past the time it had.
    check(r, 'established', c.saw(ESTABLISHED), c.saw(ESTABLISHED).text);
    check(r, 'one offer, one peer, no timeout', c.offers === 1 && (await c.openPeers()) === 1 && !c.saw(TIMED_OUT), `offers ${c.offers}`);
    check(r, 'the session is ACTIVE', (await sessionOf(id)).status === 'ACTIVE');
    await c.shot('connected');
  },

  async B(r) {
    r.title = 'ICE new for ever (relay-only, no relay), then connectivity back (F)';
    const id = await newAssistance();
    const c = r.console = await openConsole(); c.sessionId = id;
    await workingThenLost(c, RELAY_ONLY_WITHOUT_RELAY);
    const first = await until('the timeout', () => c.saw(TIMED_OUT), 70000);
    check(r, 'the watchdog names it', /phase=transport stall=noLocalCandidates peer=fresh ice=fresh localCandidates=0/.test(first.text), first.text);
    check(r, 'in the time it had', /after=20\d{3}ms/.test(first.text));
    const peers = await c.peers();
    check(r, 'the stuck peer is closed', peers.every((p) => p.connection === 'closed'), JSON.stringify(peers));
    check(r, 'the technician is told', (await c.text()).includes('No se pudo establecer la conexión de video. Reintentando...'));
    await c.shot('stalled');
    const offers = c.offers;
    const reads = c.reads();
    await c.setOverride(null);
    await connected(c, first.at);
    check(r, 'F. one read, one offer, and it works', c.offers === offers + 1 && c.reads() === reads + 1, c.all(ESTABLISHED).at(-1).text);
    check(r, 'the same session, ACTIVE, nothing closed nor created', (await sessionOf(id)).status === 'ACTIVE' && !c.requests.some((q) => /close$/.test(q) || q === 'POST /remote-sessions'));
    check(r, 'one peer open', (await c.openPeers()) === 1);
    await until('remote control', async () => (await c.text()).includes('Atrás'), 10000);
    const before = (await device.state()).acknowledged;
    await c.press('Atrás');
    await until('a command answered by the device', async () => (await device.state()).acknowledged > before, 10000);
    check(r, 'control works on the new channel', true);
    await c.shot('recovered');
  },

  async C(r) {
    r.title = 'ICE checking for ever (addresses nobody owns, one more every 4 s)';
    const id = await newAssistance({ candidates: 'unreachable' });
    const { answers } = await device.state();
    const c = r.console = await openConsole(); c.sessionId = id;
    await until('the first answer', async () => (await device.state()).answers > answers, 30000);
    // For the next offer, which goes out the moment this one is given up on.
    await device.behave({});
    const first = await until('an end', () => c.saw(TIMED_OUT) ?? c.saw(/webrtc failed/), 70000);
    check(r, 'checking, out of time', /stall=iceChecking peer=connecting ice=checking/.test(first.text), first.text);
    await connected(c, first.at);
    check(r, 'recovered on the next one', c.offers === 2 && (await c.openPeers()) === 1, `offers ${c.offers}`);
  },

  async D(r) {
    r.title = 'TURN that refuses the credentials';
    const id = await newAssistance();
    const c = r.console = await openConsole(); c.sessionId = id;
    await workingThenLost(c, await turn({ wrong: true }));
    const first = await until('the timeout', () => c.saw(TIMED_OUT), 70000);
    check(r, 'no local candidate', /stall=noLocalCandidates/.test(first.text), first.text);
    await c.setOverride(await turn());
    await connected(c, first.at);
    const pair = await c.selectedPair();
    check(r, 'with good credentials it connects through the relay', /relay/.test(JSON.stringify(pair)), JSON.stringify(pair).slice(0, 220));
    check(r, 'the same session', (await sessionOf(id)).status === 'ACTIVE');
  },

  async E(r) {
    r.title = 'TURN unreachable for good: the whole schedule, then REINTENTAR';
    const id = await newAssistance();
    const c = r.console = await openConsole(); c.sessionId = id;
    await workingThenLost(c, await turn({ closed: true }));
    await until('the schedule spent', () => c.saw(/recovery budget exhausted/), 240000);
    const timeouts = c.all(TIMED_OUT);
    r.timeline = c.all(/timed out|planned in|budget exhausted|webrtc recovery [0-9a-f]/).map((l) => `+${((l.at - c.lostAt) / 1000).toFixed(1)} ${l.text}`);
    check(r, 'four attempts, each out of time', timeouts.length === 4, timeouts.map((t) => t.text.match(/attempt=\d+|after=\d+ms/g).join(' ')).join(' | '));
    check(r, 'five offers in all, never two peers', c.offers === 5 && (await c.openPeers()) === 0, `offers ${c.offers}`);
    const reads = c.reads();
    await sleep(40000);
    check(r, 'then nothing on its own', c.offers === 5 && c.reads() === reads);
    const text = await c.text();
    check(r, 'a state the technician understands and can act upon', text.includes('No se pudo establecer la conexión remota.') && text.includes('REINTENTAR CONEXIÓN'));
    check(r, 'the assistance still there', (await sessionOf(id)).status === 'ACTIVE' && text.includes('FINALIZAR ASISTENCIA'));
    await c.shot('exhausted');
    await c.setOverride(null);
    const since = c.now();
    await c.press('REINTENTAR CONEXIÓN');
    await connected(c, since);
    check(r, 'REINTENTAR connects', c.offers === 6 && (await c.openPeers()) === 1);
  },

  async G(r) {
    r.title = 'the session closed by the tablet while it is stuck';
    const id = await newAssistance();
    const c = r.console = await openConsole(); c.sessionId = id;
    await workingThenLost(c, RELAY_ONLY_WITHOUT_RELAY);
    await until('the stuck offer', () => c.offers === 2, 60000);
    await sleep(8000);
    await call('POST', `/device/remote-sessions/${id}/close`, { token: ctx.device.token });
    await until('the close', () => c.saw(/remote session closed/), 10000);
    check(r, 'told apart from a timeout', c.saw(/negotiation ended with its session/) && !c.saw(TIMED_OUT), c.saw(/negotiation ended/)?.text);
    await sleep(30000);
    check(r, 'nothing offered, nothing open, no timeout afterwards', c.offers === 2 && (await c.openPeers()) === 0 && !c.saw(TIMED_OUT));
    check(r, 'closed by the device, not by the console', (await sessionOf(id)).endedBy === 'DEVICE' && !c.requests.some((q) => /close$/.test(q)));
  },

  async H(r) {
    r.title = 'the technician revoked while an attempt waits';
    const id = await newAssistance();
    const c = r.console = await openConsole(); c.sessionId = id;
    await workingThenLost(c, RELAY_ONLY_WITHOUT_RELAY);
    await until('the timeout', () => c.saw(TIMED_OUT), 70000);
    await call('PATCH', `/auth/users/${ctx.tech.id}`, { token: ctx.admin.token, body: { isActive: false } });
    await until('the login page', async () => /INGRESAR|Iniciar sesión|contraseña/i.test(await c.text()), 20000);
    const offers = c.offers;
    await sleep(30000);
    check(r, 'signed out, nothing offered afterwards', c.offers === offers && offers === 2, `offers ${c.offers}`);
    check(r, 'no peer left', (await c.openPeers()) === 0);
    await c.shot('revoked');
    await call('PATCH', `/auth/users/${ctx.tech.id}`, { token: ctx.admin.token, body: { isActive: true } });
    ctx.tech.token = (await call('POST', '/auth/login', { body: ctx.tech.login })).token;
    const session = await sessionOf(id);
    check(r, 'the backend closed the session', session.status === 'CLOSED' && session.endedBy === 'SYSTEM', `${session.status}/${session.endedBy}`);
  },

  async I(r) {
    r.title = 'a late answer (25 s, a person deciding), and one to a replaced offer';
    let id = await newAssistance({ answerDelayMs: 25000 });
    let c = r.console = await openConsole(); c.sessionId = id;
    await connected(c);
    check(r, 'the wait for a person is not a timeout', c.offers === 1 && !c.saw(TIMED_OUT), c.saw(ESTABLISHED).text);
    await finish(c);

    id = await newAssistance({ staleAnswer: true });
    c = r.console = await openConsole(); c.sessionId = id;
    await until('the second offer', () => c.offers === 2, 60000);
    const verdict = await until('its end', () => c.saw(/negotiation timed out|webrtc failed/), 60000);
    check(r, 'an answer that belongs to the replaced offer ends in a bounded failure', true, verdict.text);
    await connected(c, verdict.at);
    check(r, 'and the next one connects', c.offers === 3 && (await c.openPeers()) === 1, `offers ${c.offers}`);
  },

  async J(r) {
    r.title = 'the console loses its socket while stuck, and while an attempt waits';
    const id = await newAssistance();
    const c = r.console = await openConsole(); c.sessionId = id;
    await workingThenLost(c, RELAY_ONLY_WITHOUT_RELAY);
    await until('the stuck offer', () => c.offers === 2, 60000);
    await sleep(5000);
    await cutConsole(3000);
    await until('the offer of the reconnection', () => c.offers === 3, 30000);
    const stuck = await until('its timeout', () => c.saw(TIMED_OUT), 40000);
    check(r, 'released with the socket; the new one has its own time', c.all(TIMED_OUT).length === 1 && /after=20\d{3}ms/.test(stuck.text), stuck.text);
    // An attempt is planned now. The socket goes and comes back on top of it.
    const offers = c.offers;
    await c.setOverride(null);
    await cutConsole(1500);
    await connected(c, stuck.at);
    await sleep(12000);
    check(r, 'the reconnection and the attempt make one offer and one peer', c.offers === offers + 1 && (await c.openPeers()) === 1, `offers ${c.offers - offers}`);
    check(r, 'the same session', (await sessionOf(id)).status === 'ACTIVE');
  },

  async K(r) {
    r.title = 'walking through the console while it recovers';
    const id = await newAssistance();
    const c = r.console = await openConsole(); c.sessionId = id;
    await workingThenLost(c, RELAY_ONLY_WITHOUT_RELAY);
    await until('the stuck offer', () => c.offers === 2, 60000);
    for (const step of ['HISTORIAL', 'PANEL', 'Ver ficha']) {
      await c.press(step);
      await sleep(1500);
      await c.shot(step.toLowerCase().replace(' ', '-'));
    }
    const stuck = await until('the timeout', () => c.saw(TIMED_OUT), 40000);
    check(r, 'the time went on, once', /after=20\d{3}ms/.test(stuck.text), stuck.text);
    await c.setOverride(null);
    await until('connected', () => c.saw(ESTABLISHED, stuck.at), 40000);
    check(r, 'recovered while on another page', c.offers === 3 && (await c.openPeers()) === 1, `offers ${c.offers}`);
    await c.press('VOLVER A LA ASISTENCIA');
    await until('the assistance back on screen', async () => (await c.text()).includes('Conexión remota establecida'), 10000);
    await sleep(1500);
    await c.shot('back');
    check(r, 'and the same one is there when coming back', c.offers === 3 && (await c.openPeers()) === 1);
  },

  async L(r) {
    r.title = 'FINALIZAR while it is stuck: nothing left behind';
    const id = await newAssistance();
    const c = r.console = await openConsole(); c.sessionId = id;
    await workingThenLost(c, RELAY_ONLY_WITHOUT_RELAY);
    await until('the stuck offer', () => c.offers === 2, 60000);
    await sleep(8000);
    await c.press('FINALIZAR ASISTENCIA');
    await until('CLOSED', async () => (await sessionOf(id)).status === 'CLOSED', 15000);
    const reads = c.reads();
    await sleep(40000);
    const peers = await c.peers();
    check(r, 'every peer closed', peers.every((p) => p.connection === 'closed'), `${peers.length} created`);
    check(r, 'no offer, no timeout, no recovery read afterwards', c.offers === 2 && !c.saw(TIMED_OUT) && c.reads() <= reads + 1, `reads +${c.reads() - reads}`);
    check(r, 'closed once, by the technician', (await sessionOf(id)).endedBy === 'TECHNICIAN' && c.requests.filter((q) => /close$/.test(q)).length === 1);
    await c.shot('finished');
  },
};

/// Leaves nothing live for the next scenario.
async function finish(c) {
  const session = await call('GET', '/remote-sessions/current', { token: ctx.tech.token, allow: [401] });
  const live = session?.remoteSession ?? session?.session ?? (session?.id ? session : null);
  if (live?.id) await call('POST', `/remote-sessions/${live.id}/close`, { token: ctx.tech.token });
  await device.eval('device.leave()');
  await c.page.close();
}

(async () => {
  await new Promise((resolve) => proxy.listen(PROXY_PORT, '127.0.0.1', resolve));
  await new Promise((resolve) => devicePage.listen(DEVICE_PORT, '127.0.0.1', resolve));

  // Temporary identities of the disposable database.
  const suffix = Date.now().toString(36);
  const password = `Aa1${require('node:crypto').randomBytes(8).toString('hex')}`;
  ctx.admin = await call('POST', '/auth/login', { body: { email: admin.email, password: admin.password } });
  const login = { email: `tecnico.${suffix}@p36.test`, password };
  await call('POST', '/auth/register', { token: ctx.admin.token, body: { ...login, fullName: 'Técnico P36', roles: ['tecnico'] } });
  ctx.tech = { ...(await call('POST', '/auth/login', { body: login })), login };
  const created = await call('POST', '/devices', { token: ctx.admin.token, body: { name: 'Simulador P36' } });
  const enrollment = await call('POST', `/devices/${created.id}/enrollment`, { token: ctx.admin.token, body: {} });
  const activated = await call('POST', '/device-enrollment/activate', { body: { publicId: created.publicId, code: enrollment.code ?? enrollment.enrollmentCode } });
  ctx.device = await call('POST', '/device-auth/login', { body: { deviceId: activated.deviceId, deviceSecret: activated.deviceSecret } });

  const deviceChrome = await launchChrome({
    executable: CHROME,
    // An Android tablet publishes its real address: no mDNS names on this end.
    flags: ['--disable-features=WebRtcHideLocalIpsWithMdns', '--autoplay-policy=no-user-gesture-required'],
  });
  ctx.consoleChrome = await launchChrome({ executable: CHROME });
  console.log(`Chrome: ${ctx.consoleChrome.version}`);
  ctx.devicePage = await deviceChrome.newPage();
  await ctx.devicePage.send('Page.navigate', { url: `http://127.0.0.1:${DEVICE_PORT}/` });
  await until('the simulator', () => ctx.devicePage.eval('Boolean(window.device?.connect && window.io)').catch(() => false), 15000);
  await ctx.devicePage.eval(`device.connect({ backend: ${JSON.stringify(BACKEND)}, token: ${JSON.stringify(ctx.device.token)} })`);

  const only = args.only ? args.only.split(',') : Object.keys(scenarios);
  const results = [];
  for (const id of only) {
    const r = { id, checks: [] };
    ctx.id = id;
    ctx.shots = 0;
    const startedAt = Date.now();
    console.log(`\n${id}`);
    try {
      await scenarios[id](r);
    } catch (error) {
      check(r, 'ran to the end', false, error.message);
      await r.console?.shot('error').catch(() => {});
    }
    r.seconds = Math.round((Date.now() - startedAt) / 1000);
    const c = r.console;
    if (c) {
      r.log = c.log.map((l) => `+${(l.at / 1000).toFixed(2)} ${l.text}`);
      r.offers = c.offers;
      r.requests = c.requests.reduce((n, q) => ({ ...n, [q]: (n[q] ?? 0) + 1 }), {});
      delete r.console;
      await finish(c).catch((error) => console.log(`   (clean-up: ${error.message})`));
    }
    r.ok = r.checks.length > 0 && r.checks.every((k) => k.ok);
    console.log(`   ${r.ok ? 'PASS' : 'FAIL'} ${id} — ${r.title} (${r.seconds} s)`);
    fs.writeFileSync(path.join(OUT, `${id}.json`), JSON.stringify(r, null, 2));
    results.push(r);
  }
  await deviceChrome.close();
  await ctx.consoleChrome.close();
  proxy.close();
  for (const client of links) client.destroy();
  devicePage.close();
  console.log(`\n${results.filter((r) => r.ok).length}/${results.length} scenarios`);
  process.exit(results.every((r) => r.ok) ? 0 : 1);
})().catch((error) => { console.error(error); process.exit(1); });
