'use strict';

// The console against a real tablet (WEB Prompt 37): the lab of scenarios.js,
// driven one step at a time from another shell, because somebody has to accept
// things on the tablet meanwhile. See README.md.
//
//   node tool/ice_turn/tablet.js --lab-env … --backend-dir … --coturn … \
//        --bind <LAN address> --out <dir> --accounts <json it writes>
//   curl 127.0.0.1:3014 -d '{"do":"console"}'
//
//   backend {stun, turn, ttlSeconds, env}  restarts it with another configuration
//   newDevice                  a device and its enrollment code, to be typed in
//   assign                     takes the WAITING request
//   start {minutes}            waits for the tablet's user to accept, and presses
//                              INICIAR ASISTENCIA on the console
//   relay {on}                 the console only through its relay, or not
//   ice {fail, block}          the next n ice-config answered 503; TURN silent
//   console | closeConsole     the console, in a headless Chrome of its own
//   state                      what the technician reads and the browser says
//   measure {seconds}          the same pair over a while: frames, bytes
//   press {label} | tap | swipe   on the console, as a person would
//   shot {name} | revoke | restore | sessionState | leaks | log {since} | quit
//
// Nothing it answers or stores carries a token, a credential, an SDP or an
// address. The enrollment code is the exception, in the answer to newDevice.

const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { launchChrome } = require('../webrtc_watchdog/cdp.js');
const { openConsole, until } = require('../webrtc_watchdog/console_page.js');
const { Backend, Gate, Turn, sleep } = require('./lab.js');

const args = Object.fromEntries(process.argv.slice(2).join(' ').split('--').filter(Boolean)
  .map((a) => { const [k, ...v] = a.trim().split(' '); return [k, v.join(' ')]; }));
const WEB = 'http://127.0.0.1:5173';
const CHROME = args.chrome ?? 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const OUT = path.resolve(args.out);
fs.mkdirSync(OUT, { recursive: true });
if (!/^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/.test(args.bind)) {
  console.error('refused: TURN on a private address only');
  process.exit(2);
}

const secrets = JSON.parse(fs.readFileSync(args['lab-env'], 'utf8'));
const backend = new Backend({ dir: args['backend-dir'], secrets, turnUrlHost: args.bind, origins: [WEB] });
const gate = new Gate();
const turn = new Turn({ bind: args.bind, upstream: args.coturn });
const relayOnly = (body) => ({ ...body, iceTransportPolicy: 'relay' });
const probe = `${fs.readFileSync(path.join(__dirname, '../ice_audit/ice_audit_lib.js'), 'utf8')}; IceAudit.installProbe();`;

async function call(method, route, { body, token } = {}) {
  const response = await fetch(`http://127.0.0.1:${backend.port}${route}`, {
    method,
    headers: { ...(body ? { 'content-type': 'application/json' } : {}), ...(token ? { authorization: `Bearer ${token}` } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await response.text();
  if (!response.ok) throw new Error(`${method} ${route} -> ${response.status}`);
  return text ? JSON.parse(text) : null;
}

// The accounts and the device outlive a restart of this script.
const saved = fs.existsSync(args.accounts) ? JSON.parse(fs.readFileSync(args.accounts, 'utf8')) : {};
const save = () => fs.writeFileSync(args.accounts, JSON.stringify(saved));
const asAdmin = async () => (await call('POST', '/auth/login', { body: { email: secrets.ADMIN_EMAIL, password: secrets.ADMIN_PASSWORD } })).token;
let tech = null;
async function technician() {
  if (!saved.tech) {
    saved.tech = { email: `tecnico.t10a.${Date.now().toString(36)}@p37.test`, password: `Aa1${require('node:crypto').randomBytes(8).toString('hex')}` };
    await call('POST', '/auth/register', { token: await asAdmin(), body: { ...saved.tech, fullName: 'Técnico P37', roles: ['tecnico'] } });
    save();
  }
  tech = await call('POST', '/auth/login', { body: saved.tech });
  return tech;
}

let chrome = null;
let c = null;

const pair = () => c.page.eval(`(async () => {
  const record = __iceAuditProbe.latest();
  if (!record) return null;
  const all = new Map();
  (await record.pc.getStats()).forEach((s) => all.set(s.id, s));
  const of = (type) => [...all.values()].filter((s) => s.type === type);
  const base = { peers: __iceAuditProbe.connections.length, open: __iceAuditProbe.connections.filter((r) => r.pc.connectionState !== 'closed').length,
    connection: record.pc.connectionState, policy: record.effectiveConfig.iceTransportPolicy,
    gathered: [...new Set(record.events.filter((e) => e.ev === 'candidate').map((e) => [e.type, e.relayProtocol].filter(Boolean).join('/')))] };
  const pair = all.get(of('transport')[0]?.selectedCandidatePairId);
  if (!pair) return { ...base, selected: null };
  const local = all.get(pair.localCandidateId), remote = all.get(pair.remoteCandidateId);
  const video = of('inbound-rtp').find((s) => s.kind === 'video');
  return { ...base, selected: [local.candidateType, local.relayProtocol, '->', remote.candidateType].filter(Boolean).join(' '),
    rttMs: Math.round((pair.currentRoundTripTime ?? 0) * 1000), bytesReceived: pair.bytesReceived, bytesSent: pair.bytesSent,
    frames: video?.framesDecoded ?? 0, size: video ? video.frameWidth + 'x' + video.frameHeight : null,
    packetsLost: video?.packetsLost ?? null, packetsReceived: video?.packetsReceived ?? null };
})()`);

async function facts() {
  const text = await c.text();
  const lines = text.split('\n').map((line) => line.trim());
  return {
    panel: Object.fromEntries(lines
      .map((line) => /^(Estado|Transporte|Protocolo|RTT|Bitrate recibido|Paquetes perdidos|Señalización|Video|Control remoto): (.*)$/.exec(line))
      .filter(Boolean)
      .filter(([, name, value]) => name !== 'Estado' || /^(Conectado|Conectando|Recuperando|Error|Sin conexión)/.test(value))
      .map((m) => [m[1], m[2]])),
    notices: lines.filter((line) => /^(Obteniendo|No se pudo|Se perdió|Conexión remota|Conectando con|El dispositivo|Sin conexión con|Control remoto:|Asistencia|Esperando pantalla|.* (enviado|confirmado|realizad[oa])\.?$)/.test(line)),
  };
}

const actions = {
  async backend(options) { await backend.start(options); return 'up'; },
  async newDevice({ name = 'T10A P37' }) {
    const admin = await asAdmin();
    const device = await call('POST', '/devices', { token: admin, body: { name } });
    const enrollment = await call('POST', `/devices/${device.id}/enrollment`, { token: admin, body: {} });
    return { publicId: device.publicId, code: enrollment.code ?? enrollment.enrollmentCode };
  },
  async assign() {
    await technician();
    const waiting = await until('a WAITING request', async () => {
      const list = await call('GET', '/support-requests?status=WAITING', { token: tech.token });
      return (Array.isArray(list) ? list : list.data ?? [])[0];
    }, 60000);
    saved.requestId = waiting.id;
    save();
    await call('POST', `/support-requests/${waiting.id}/assign`, { token: tech.token });
    return 'assigned';
  },
  async start({ minutes = 5 }) {
    // The console itself starts it, with its own button, as soon as it can.
    await until('the user to accept', async () => (await c.text()).includes('INICIAR ASISTENCIA'), minutes * 60000);
    await c.press('INICIAR ASISTENCIA');
    const { remoteSession } = await until('the session', async () => {
      const current = await call('GET', '/remote-sessions/current', { token: tech.token });
      return current?.remoteSession ? current : null;
    }, 15000);
    saved.sessionId = remoteSession.id;
    save();
    return remoteSession.status;
  },
  async relay({ on }) { gate.rewrite = on ? relayOnly : null; return on ? 'relay only' : 'as the backend says'; },
  async ice({ fail, block }) {
    if (fail !== undefined) gate.failNext(fail);
    if (block !== undefined) turn.block(block);
    return { failing: gate.failures, blocked: turn.isBlocked };
  },
  async console() {
    chrome ??= await launchChrome({ executable: CHROME });
    if (!tech) await technician();
    c = await openConsole({ chrome, web: WEB, proxyPort: gate.port, token: tech.token, out: OUT, shotPrefix: 't10a', before: probe, keepFrames: true });
    gate.ice.length = 0;
    await until('the console', async () => (await c.text()).includes('DISPOSITIVOS'), 60000);
    return 'open';
  },
  async closeConsole() { await c.page.close(); c = null; return 'closed'; },
  state: async () => ({ ...(await facts()), browser: await pair(), offers: c.offers, iceRequests: c.requests.filter((r) => /ice-config$/.test(r)).length,
    ice: gate.ice.map(({ at, user, ...rest }) => rest), turn: turn.bytes() }),
  async measure({ seconds = 5 }) {
    const a = { pair: await pair(), turn: turn.bytes() };
    await sleep(seconds * 1000);
    const b = { pair: await pair(), turn: turn.bytes() };
    const through = (t, way) => b.turn[t][way] - a.turn[t][way];
    return { selected: b.pair.selected, rttMs: b.pair.rttMs, size: b.pair.size, samePeer: a.pair.peers === b.pair.peers, frames: b.pair.frames - a.pair.frames,
      receivedBytes: b.pair.bytesReceived - a.pair.bytesReceived, lost: b.pair.packetsLost,
      turnPort: { udpDown: through('udp', 'down'), udpUp: through('udp', 'up'), tcpDown: through('tcp', 'down'), tcpUp: through('tcp', 'up') } };
  },
  async press({ label }) { await c.press(label); return (await facts()).notices; },
  async tap({ x, y }) { await c.page.click(x, y); await sleep(900); return (await facts()).notices; },
  async swipe({ from, to, ms = 300 }) {
    const mouse = (type, [x, y], button) => c.page.send('Input.dispatchMouseEvent', { type, x, y, button, buttons: button === 'left' ? 1 : 0, clickCount: 1 });
    await mouse('mousePressed', from, 'left');
    for (let i = 1; i <= 10; i++) {
      await sleep(ms / 10);
      await mouse('mouseMoved', [from[0] + ((to[0] - from[0]) * i) / 10, from[1] + ((to[1] - from[1]) * i) / 10], 'left');
    }
    await mouse('mouseReleased', to, 'left');
    await sleep(900);
    return (await facts()).notices;
  },
  async scroll({ by }) { await c.scroll(by); await sleep(500); return true; },
  async shot({ name }) { await c.shot(name); return `${OUT}`; },
  async revoke() { await call('PATCH', `/auth/users/${tech.id}`, { token: await asAdmin(), body: { isActive: false } }); return 'revoked'; },
  async restore() {
    await call('PATCH', `/auth/users/${tech.id}`, { token: await asAdmin(), body: { isActive: true } });
    await technician();
    return 'restored';
  },
  async sessionState() {
    const { status, endedBy } = await call('GET', `/remote-sessions/${saved.sessionId}`, { token: tech.token });
    return { status, endedBy };
  },
  async leaks() {
    const kept = await c.page.eval('JSON.stringify({ ...localStorage }) + JSON.stringify({ ...sessionStorage }) + document.cookie + location.href');
    const everything = [c.log.map((l) => l.text).join('\n'), await c.text(), kept, c.frames.join('\n'), c.requests.join('\n')].join('\n');
    return { lookedFor: gate.secrets.size + 1, found: [...gate.secrets, secrets.TURN_AUTH_SECRET].filter((s) => everything.includes(s)).length };
  },
  async log({ since = 0 }) { return c.log.filter((l) => l.at >= since).map((l) => `+${(l.at / 1000).toFixed(2)} ${l.text.replace(/ [0-9a-f]{8}-[0-9a-f-]{27}/g, '')}`); },
  async quit() {
    setTimeout(async () => {
      if (chrome) await chrome.close();
      gate.close();
      turn.close();
      await backend.stop();
      process.exit(0);
    }, 50);
    return 'bye';
  },
};

(async () => {
  await gate.listen();
  await turn.listen();
  await backend.start({ stun: true, turn: ['udp', 'tcp'] });
  http.createServer((request, response) => {
    let body = '';
    request.on('data', (chunk) => { body += chunk; });
    request.on('end', async () => {
      const at = new Date().toISOString().slice(11, 23);
      let answer;
      try {
        const { do: action, ...rest } = JSON.parse(body);
        if (!actions[action]) throw new Error(`unknown: ${action}`);
        answer = { at, action, result: await actions[action](rest) };
      } catch (error) {
        answer = { at, error: String(error.message).split('\n')[0] };
      }
      if (answer.action !== 'newDevice') fs.appendFileSync(path.join(OUT, 'steps.jsonl'), `${JSON.stringify(answer)}\n`);
      response.writeHead(200, { 'content-type': 'application/json' }).end(`${JSON.stringify(answer, null, 1)}\n`);
    });
  }).listen(3014, '127.0.0.1', () => console.log('READY tablet lab', process.pid));
})().catch((error) => { console.error(error.message); process.exit(1); });
