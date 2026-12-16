'use strict';

// The console with the ICE configuration of its session (WEB Prompt 37), in real
// Chrome, with real WebRTC on both ends, an ISOLATED backend and a real coturn.
// See README.md.
//
//   node tool/ice_turn/scenarios.js --lab-env <json> --backend-dir <copy> \
//        --coturn <address> --bind <LAN address of this machine> \
//        --socket-io <socket.io.min.js> --out <dir> [--only A,C]
//
// Five things are told apart in every record, and none stands for another:
//   1 the configuration was obtained        what the gate answered
//   2 the peer connection has it            what the page gave the browser
//   3 a relay candidate was gathered        the browser's own events
//   4 the SELECTED pair uses the relay      getStats()
//   5 video and control travel through it   frames, acks, bytes at the TURN port

const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { launchChrome } = require('../webrtc_watchdog/cdp.js');
const { openConsole, until } = require('../webrtc_watchdog/console_page.js');
const { Backend, Gate, Turn, sleep } = require('./lab.js');

const args = Object.fromEntries(process.argv.slice(2).join(' ').split('--').filter(Boolean)
  .map((a) => { const [k, ...v] = a.trim().split(' '); return [k, v.join(' ')]; }));
const WEB = args.web ?? 'http://127.0.0.1:5173';
const CHROME = args.chrome ?? 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const DEVICE_PORT = 5180;
const OUT = path.resolve(args.out);
fs.mkdirSync(OUT, { recursive: true });
const isPrivate = (ip) => /^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|127\.)/.test(ip);
if (new URL(WEB).hostname !== '127.0.0.1' || !isPrivate(args.bind) || !isPrivate(args.coturn)) {
  console.error('refused: the console must be on the loopback, and TURN on a private address');
  process.exit(2);
}

const secrets = JSON.parse(fs.readFileSync(args['lab-env'], 'utf8'));
const backend = new Backend({
  dir: args['backend-dir'], secrets, turnUrlHost: args.bind,
  origins: [WEB, `http://127.0.0.1:${DEVICE_PORT}`],
});
const gate = new Gate();
const turn = new Turn({ bind: args.bind, upstream: args.coturn });
const ctx = {};

async function call(method, route, { body, token, allow = [] } = {}) {
  const response = await fetch(`http://127.0.0.1:${backend.port}${route}`, {
    method,
    headers: {
      ...(body ? { 'content-type': 'application/json' } : {}),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await response.text();
  if (!response.ok && !allow.includes(response.status)) throw new Error(`${method} ${route} -> ${response.status}`);
  const json = text ? JSON.parse(text) : null;
  return allow.length ? { status: response.status, json } : json;
}

const devicePage = http.createServer((request, response) => {
  const files = {
    '/': [path.join(__dirname, '../webrtc_watchdog/device_simulator.html'), 'text/html'],
    '/socket.io.js': [args['socket-io'], 'text/javascript'],
  };
  const file = files[request.url];
  if (!file) { response.writeHead(404).end(); return; }
  response.writeHead(200, { 'content-type': file[1] }).end(fs.readFileSync(file[0]));
});

// The probe of tool/ice_audit observes; it overrides nothing here. The counter
// is for what the application itself asks the browser.
const probe = `${fs.readFileSync(path.join(__dirname, '../ice_audit/ice_audit_lib.js'), 'utf8')};
  window.__statsCalls = 0;
  const nativeGetStats = RTCPeerConnection.prototype.getStats;
  window.__nativeStats = (pc) => nativeGetStats.call(pc);
  IceAudit.installProbe();
  RTCPeerConnection.prototype.getStats = function (...rest) { window.__statsCalls++; return nativeGetStats.apply(this, rest); };`;

async function console_() {
  const c = await openConsole({
    chrome: ctx.consoleChrome, web: WEB, proxyPort: gate.port, token: ctx.tech.token,
    out: OUT, shotPrefix: ctx.id, before: probe, keepFrames: true,
  });
  const { page } = c;
  c.iceFrom = gate.ice.length;
  c.ice = () => gate.ice.slice(c.iceFrom);
  c.iceRequests = () => c.requests.filter((r) => /\/ice-config$/.test(r)).length;
  c.peers = () => page.eval(`__iceAuditProbe.connections.map((r) => ({
    connection: r.pc.connectionState, ice: r.pc.iceConnectionState, config: r.effectiveConfig,
    gathered: [...new Set(r.events.filter((e) => e.ev === 'candidate').map((e) => [e.type, e.relayProtocol].filter(Boolean).join('/')))],
    errors: [...new Set(r.events.filter((e) => e.ev === 'candidate-error').map((e) => e.errorCode))],
  }))`);
  c.openPeers = async () => (await c.peers()).filter((p) => p.connection !== 'closed').length;
  c.statsCalls = () => page.eval('window.__statsCalls');
  /// The pair the browser selected, read with the browser's own getStats and not
  /// with anything of the application.
  c.pair = () => page.eval(`(async () => {
    const pc = __iceAuditProbe.latest().pc;
    const all = new Map();
    (await window.__nativeStats(pc)).forEach((s) => all.set(s.id, s));
    const of = (type) => [...all.values()].filter((s) => s.type === type);
    const pair = all.get(of('transport')[0]?.selectedCandidatePairId);
    if (!pair) return null;
    const local = all.get(pair.localCandidateId);
    const remote = all.get(pair.remoteCandidateId);
    const video = of('inbound-rtp').find((s) => s.kind === 'video');
    return {
      local: local.candidateType, protocol: local.protocol, relayProtocol: local.relayProtocol ?? null,
      remote: remote.candidateType, rttMs: Math.round((pair.currentRoundTripTime ?? 0) * 1000),
      bytesReceived: pair.bytesReceived, frames: video?.framesDecoded ?? 0,
      packetsLost: video?.packetsLost ?? null, packetsReceived: video?.packetsReceived ?? null,
    };
  })()`);
  /// "Transporte: TURN" of the panel, as the technician reads it.
  c.facts = async () => Object.fromEntries((await c.text()).split('\n')
    .map((line) => /^(Estado|Transporte|Protocolo|RTT|Bitrate recibido|Paquetes perdidos|Señalización|Video|Control remoto): (.*)$/.exec(line.trim()))
    .filter(Boolean)
    // The session has an "Estado" of its own above the panel.
    .filter(([, name, value]) => name !== 'Estado' || /^(Conectado|Conectando|Recuperando|Error|Sin conexión)/.test(value))
    .map((m) => [m[1], m[2]]));
  return c;
}

const device = {
  eval: (code) => ctx.devicePage.eval(code),
  behave: (b) => device.eval(`void (device.behaviour = { answerDelayMs: 0, candidates: 'normal', staleAnswer: false, ice: 'none', ...${JSON.stringify(b)} })`),
  state: () => device.eval(`({ offers: device.offers, answers: device.answers, acknowledged: device.acknowledged, connection: device.connectionState, joined: device.joined })`),
};

const connectDevice = () => device.eval(
  `device.connect({ backend: 'http://127.0.0.1:${backend.port}', token: ${JSON.stringify(ctx.device.token)} })`);

/// Another ICE configuration: the backend restarts, the simulated tablet
/// reconnects on its own.
async function configure(options) {
  await backend.start(options);
  await sleep(500);
  await connectDevice();
}

/// `ice: 'backend'`: the other end asks for its own configuration, as the tablet
/// does. coturn is on a network of its own here, so a relay of the console only
/// reaches an end that has one too.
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
const relayOnly = (body) => ({ ...body, iceTransportPolicy: 'relay' });

const check = (record, what, ok, detail = '') => {
  record.checks.push({ what, ok: Boolean(ok), detail: String(detail) });
  console.log(`   ${ok ? 'ok  ' : 'FAIL'} ${what}${detail === '' ? '' : ` — ${detail}`}`);
};

async function connected(c, since = 0) {
  await until('connected', () => c.saw(/peer connection connected/, since), 90000);
  await until('the notice', async () => (await c.text()).includes('Conexión remota establecida'), 15000);
  await until('ACTIVE', async () => (await sessionOf(c.sessionId)).status === 'ACTIVE', 15000);
}

/// 5: frames that go on being decoded and a command that comes back, and how
/// many bytes crossed the TURN port meanwhile.
async function carries(c) {
  const before = { pair: await c.pair(), turn: turn.bytes(), acks: (await device.state()).acknowledged };
  await until('remote control', async () => (await c.text()).includes('Control remoto: listo'), 10000);
  // The bar moves once, when the first picture takes its place.
  await sleep(700);
  await c.press('Atrás');
  await until('a command answered by the device', async () => (await device.state()).acknowledged > before.acks, 10000);
  await sleep(3000);
  const after = { pair: await c.pair(), turn: turn.bytes() };
  const through = (transport) => after.turn[transport].down - before.turn[transport].down;
  return {
    pair: after.pair,
    frames: after.pair.frames - before.pair.frames,
    pairBytes: after.pair.bytesReceived - before.pair.bytesReceived,
    turnBytes: { udp: through('udp'), tcp: through('tcp') },
  };
}

const describe = (o) => JSON.stringify(o);

// --- the scenarios ----------------------------------------------------------

const scenarios = {
  async A(r) {
    r.title = 'a backend without TURN: an empty list, and the connection of always';
    await configure({});
    const id = await newAssistance();
    const c = r.console = await console_(); c.sessionId = id;
    await connected(c);
    const [peer] = await c.peers();
    check(r, '1 obtained', c.ice().length === 1 && c.ice()[0].status === 200 && c.ice()[0].stun === 0 && c.ice()[0].turn.length === 0, describe(c.ice()[0]));
    check(r, '2 the peer connection has an empty list', peer.config.iceServers.length === 0 && peer.config.iceTransportPolicy === 'all');
    const seen = await carries(c);
    check(r, '4 a direct pair', seen.pair.local !== 'relay' && seen.pair.remote !== 'relay', describe(seen.pair));
    check(r, '5 video and control', seen.frames > 10 && seen.turnBytes.udp === 0, `${seen.frames} frames`);
    check(r, 'one request, one offer, one peer', c.iceRequests() === 1 && c.offers === 1 && (await c.openPeers()) === 1);
    await c.press('Conexión WebRTC');
    await until('the route', async () => (await c.facts()).Transporte === 'Directo', 10000);
    await c.shot('direct');
  },

  async B(r) {
    r.title = 'only STUN';
    await configure({ stun: true });
    const id = await newAssistance({ ice: 'backend' });
    const c = r.console = await console_(); c.sessionId = id;
    await connected(c);
    const [peer] = await c.peers();
    check(r, '1 obtained, with nothing that expires', c.ice()[0].stun === 1 && c.ice()[0].turn.length === 0 && c.ice()[0].ttlSeconds === null, describe(c.ice()[0]));
    check(r, '2 the peer connection has it, without credentials', peer.config.iceServers.length === 1 && !peer.config.iceServers[0].hasCredential);
    const seen = await carries(c);
    check(r, '4 a direct pair', seen.pair.local !== 'relay' && seen.pair.remote !== 'relay', describe(seen.pair));
    check(r, '5 video and control', seen.frames > 10, `${seen.frames} frames, gathered ${peer.gathered}`);
  },

  async C(r) { r.title = 'TURN over UDP, the relay forced'; await relayed(r, 'udp'); },

  async D(r) { r.title = 'TURN over TCP, the relay forced'; await relayed(r, 'tcp'); },

  async F(r) {
    r.title = 'credentials coturn refuses (E: the good ones, C and D), then good ones';
    await configure({ turn: ['udp', 'tcp'] });
    const id = await newAssistance({ ice: 'backend' });
    gate.rewrite = (body) => relayOnly({
      ...body, iceServers: body.iceServers.map((s) => (s.credential ? { ...s, credential: `x${s.credential}` } : s)),
    });
    const c = r.console = await console_(); c.sessionId = id;
    const first = await until('the timeout', () => c.saw(/negotiation timed out/), 60000);
    const [refused] = await c.peers();
    check(r, 'coturn refused them, no relay candidate', refused.gathered.length === 0 && refused.errors.includes(401), `errors ${refused.errors}`);
    check(r, 'the watchdog ended it', /phase=transport stall=noLocalCandidates/.test(first.text) && /after=20\d{3}ms/.test(first.text), first.text);
    gate.rewrite = relayOnly;
    await connected(c, first.at);
    const seen = await carries(c);
    check(r, 'the next one asked again and connects through the relay', c.iceRequests() === c.offers && seen.pair.local === 'relay' && seen.frames > 10, describe(seen.pair));
    check(r, 'one peer open', (await c.openPeers()) === 1);
  },

  async G(r) {
    r.title = 'a 300 s credential that really expires, and a recovery after it';
    await configure({ turn: ['udp'], ttlSeconds: 300 });
    const id = await newAssistance({ ice: 'backend' });
    gate.rewrite = relayOnly;
    const c = r.console = await console_(); c.sessionId = id;
    await connected(c);
    const issuedAt = Date.now();
    const first = c.ice()[0].user;
    check(r, 'relayed', (await c.pair()).local === 'relay');
    await sleep(320000);
    const reads = c.reads();
    const seen = await carries(c);
    check(r, 'past its expiry the connection goes on', seen.pair.local === 'relay' && seen.frames > 10 && Date.now() - issuedAt > 300000, `${Math.round((Date.now() - issuedAt) / 1000)} s, ${describe(seen.pair)}`);
    check(r, 'nothing was asked for nor torn down meanwhile', c.iceRequests() === 1 && c.offers === 1 && (await c.peers()).length === 1);
    const since = c.now();
    await device.eval('device.dropPeer()');
    await connected(c, since);
    const after = await carries(c);
    check(r, 'the recovery read REST and got new credentials', c.reads() > reads && c.iceRequests() === 2 && c.ice()[1].user !== first && c.ice()[1].status === 200);
    check(r, 'and is relayed again', after.pair.local === 'relay' && after.frames > 10, describe(after.pair));
  },

  async H(r) {
    r.title = 'the endpoint down: at the start, and in a recovery with valid credentials';
    await configure({ turn: ['udp'] });
    const id = await newAssistance({ ice: 'backend' });
    gate.rewrite = relayOnly;
    gate.failNext(3);
    const c = r.console = await console_(); c.sessionId = id;
    await until('the notice', async () => (await c.text()).includes('No se pudo obtener la configuración de red.'), 30000);
    check(r, 'said, and nothing was created', c.offers === 0 && (await c.peers()).length === 0);
    await c.shot('no-configuration');
    await connected(c);
    const planned = c.all(/webrtc recovery \d\/\d planned/).map((l) => l.text.replace(/ [0-9a-f-]{36}/, ''));
    check(r, 'recovered by the schedule there was', c.iceRequests() === 4 && c.offers === 1 && planned.length === 3, planned.join(' | '));
    const requests = c.iceRequests();
    gate.failNext(1);
    const since = c.now();
    await device.eval('device.dropPeer()');
    await connected(c, since);
    const seen = await carries(c);
    check(r, 'then, the ones of before were used again', c.iceRequests() === requests + 1 && c.saw(/used again/, since) && seen.pair.local === 'relay' && seen.frames > 10, describe(seen.pair));
  },

  async I(r) {
    r.title = 'the technician revoked between the answer of the backend and its arrival';
    await configure({ turn: ['udp', 'tcp'] });
    const id = await newAssistance({ ice: 'backend' });
    gate.onAnswer(async () => {
      await call('PATCH', `/auth/users/${ctx.tech.id}`, { token: ctx.admin.token, body: { isActive: false } });
      await sleep(2500);
    });
    const c = r.console = await console_(); c.sessionId = id;
    await until('the login page', async () => /Iniciar sesión|contraseña|INGRESAR/i.test(await c.text()), 20000);
    await sleep(15000);
    check(r, 'credentials were issued before it', c.ice().filter((e) => e.status === 200).length === 1);
    check(r, 'no peer connection, no offer', (await c.peers()).length === 0 && c.offers === 0);
    check(r, 'nothing asked for afterwards', c.iceRequests() === 1);
    await c.shot('revoked');
    await call('PATCH', `/auth/users/${ctx.tech.id}`, { token: ctx.admin.token, body: { isActive: true } });
    ctx.tech.token = (await call('POST', '/auth/login', { body: ctx.tech.login })).token;
    const session = await sessionOf(id);
    check(r, 'the backend closed the session', session.status === 'CLOSED' && session.endedBy === 'SYSTEM');
  },

  async J(r) {
    r.title = 'the session closed while the configuration was being asked for: 409';
    await configure({ turn: ['udp', 'tcp'] });
    const id = await newAssistance({ ice: 'backend' });
    const c = r.console = await console_(); c.sessionId = id;
    await connected(c);
    const { offers } = c;
    gate.onRequest(async () => {
      // REST tells the console first: the notice waits a few seconds.
      gate.freeze(true);
      await call('POST', `/device/remote-sessions/${id}/close`, { token: ctx.device.token });
    });
    await device.eval('device.dropPeer()');
    await until('the refusal', () => c.ice().some((e) => e.status === 409), 60000);
    await until('the end', async () => !(await c.text()).includes('FINALIZAR ASISTENCIA'), 8000);
    check(r, 'refused, read again, over', c.saw(/ice configuration refused \(sessionClosed\)/), c.all(/refused|negotiation without/).map((l) => l.text.replace(/ [0-9a-f-]{36}/, '')).join(' | '));
    gate.freeze(false);
    await sleep(10000);
    check(r, 'no other offer, no peer left', c.offers === offers && (await c.openPeers()) === 0 && c.iceRequests() === 2);
    check(r, 'the technician is still signed in, and the console closed nothing', !/Iniciar sesión/.test(await c.text()) && !c.requests.some((q) => /close$/.test(q)));
    await c.shot('closed');
  },

  async K(r) {
    r.title = 'TURN that does not answer: the watchdog, then it does';
    await configure({ turn: ['udp', 'tcp'] });
    const id = await newAssistance({ ice: 'backend' });
    gate.rewrite = relayOnly;
    turn.block(true);
    const c = r.console = await console_(); c.sessionId = id;
    const first = await until('the timeout', () => c.saw(/negotiation timed out/), 60000);
    check(r, 'out of time, not for ever', /stall=noLocalCandidates/.test(first.text) && /after=20\d{3}ms/.test(first.text), first.text);
    await until('the notice', async () => (await c.text()).includes('No se pudo establecer la conexión de video. Reintentando...'), 5000);
    check(r, 'the technician is told', true);
    turn.block(false);
    await connected(c, first.at);
    const seen = await carries(c);
    check(r, 'recovered through the relay, with its own configuration', seen.pair.local === 'relay' && seen.frames > 10 && c.iceRequests() === c.offers, describe(seen.pair));
  },

  async L(r) {
    r.title = 'TURN available and a direct path: the direct one (and N, the panel)';
    await configure({ stun: true, turn: ['udp', 'tcp'] });
    // Answered at once, the direct path works in 10 ms and Chrome stops gathering
    // before its relay is there. A person takes longer.
    const id = await newAssistance({ ice: 'backend', answerDelayMs: 2000 });
    const c = r.console = await console_(); c.sessionId = id;
    await connected(c);
    await until('a relay candidate', async () => (await c.peers())[0].gathered.some((g) => g.startsWith('relay')), 15000);
    const [peer] = await c.peers();
    const seen = await carries(c);
    check(r, '3 relay candidates gathered', peer.gathered.includes('relay/udp') || peer.gathered.includes('relay/tcp'), peer.gathered);
    check(r, '4 and the selected pair is direct', seen.pair.local !== 'relay' && seen.pair.remote !== 'relay', describe(seen.pair));
    const quiet = await c.statsCalls();
    await sleep(5000);
    check(r, 'N the browser is not asked with the panel closed', (await c.statsCalls()) === quiet, `${quiet} calls, of the probe itself`);
    await c.press('Conexión WebRTC');
    await until('the bitrate', async () => (await c.facts())['Bitrate recibido'], 15000);
    const facts = await c.facts();
    check(r, 'N the panel does not take the candidates for the route', facts.Transporte === 'Directo' && facts.Protocolo === 'UDP', describe(facts));
    await c.shot('panel-direct');
  },

  async Q(r) {
    r.title = "the relay is the tablet's, and the console is direct to it";
    await configure({ turn: ['udp'] });
    const id = await newAssistance({ ice: 'relay' });
    // This end gets no TURN: whatever is relayed, the other one reserved it.
    gate.rewrite = (body) => ({ ...body, iceServers: [{ urls: [`stun:${args.bind}:3478`] }], expiresAt: null, ttlSeconds: null });
    const c = r.console = await console_(); c.sessionId = id;
    await connected(c);
    const seen = await carries(c);
    const remotes = await c.page.eval(`(async () => {
      const all = []; (await window.__nativeStats(__iceAuditProbe.latest().pc)).forEach((s) => { if (s.type === 'remote-candidate') all.push(s.candidateType); });
      return all.sort().join();
    })()`);
    check(r, '4 not relayed by this end', seen.pair.local !== 'relay', describe(seen.pair));
    await c.press('Conexión WebRTC');
    await until('a route', async () => /TURN|Directo/.test((await c.facts()).Transporte), 10000);
    const facts = await c.facts();
    check(r, 'the panel says TURN all the same', facts.Transporte === 'TURN', `${facts.Transporte}; remote candidates: ${remotes}`);
    await c.shot('relay-of-the-tablet');
  },

  async M(r) {
    r.title = 'both ends only through the relay, then the panel and the console around it (N, O, P)';
    await configure({ turn: ['tcp'] });
    const id = await newAssistance({ ice: 'relay' });
    gate.rewrite = relayOnly;
    const c = r.console = await console_(); c.sessionId = id;
    await connected(c);
    const seen = await carries(c);
    check(r, '4 relay on both sides', seen.pair.local === 'relay' && seen.pair.remote === 'relay' && seen.pair.relayProtocol === 'tcp', describe(seen.pair));
    check(r, '5 video and control through coturn', seen.frames > 10 && seen.turnBytes.tcp > seen.pairBytes * 0.9, `${seen.frames} frames, ${seen.pairBytes} B on the pair, ${seen.turnBytes.tcp} B out of the TURN port over TCP`);

    await c.press('Conexión WebRTC');
    await until('the bitrate', async () => (await c.facts())['Bitrate recibido'], 15000);
    const facts = await c.facts();
    check(r, 'N what the technician reads is what the browser says', facts.Estado === 'Conectado' && facts.Transporte === 'TURN' && facts.Protocolo === 'TCP' && /ms$/.test(facts.RTT) && /bit\/s$/.test(facts['Bitrate recibido']) && facts.Video === 'Con imagen' && facts['Control remoto'] === 'Habilitado', describe(facts));
    await c.shot('panel-relay');

    await c.press('HISTORIAL');
    await sleep(1500);
    const hidden = await c.statsCalls();
    await sleep(6000);
    check(r, 'O not asked from HISTORIAL', (await c.statsCalls()) === hidden);
    await c.shot('history');
    await c.press('PANEL');
    await c.press('Ver ficha');
    await sleep(2500);
    await c.shot('detail');
    await c.backToAssistance();
    await sleep(2500);
    check(r, 'O the same connection after PANEL, FICHA and HISTORIAL', c.offers === 1 && c.iceRequests() === 1 && (await c.openPeers()) === 1 && (await c.pair()).local === 'relay');
    check(r, 'O and asked again in front', (await c.statsCalls()) > hidden);

    await c.scroll(-3000);
    await sleep(500);
    await c.press('FINALIZAR ASISTENCIA');
    await until('CLOSED', async () => (await sessionOf(id)).status === 'CLOSED', 15000);
    await sleep(1500);
    const calls = await c.statsCalls();
    const bytes = turn.bytes().tcp.down;
    await sleep(8000);
    check(r, 'P peer closed, nothing asked, nothing relayed', (await c.openPeers()) === 0 && (await c.statsCalls()) === calls && c.iceRequests() === 1 && turn.bytes().tcp.down - bytes < 2000, `${turn.bytes().tcp.down - bytes} B after`);
    check(r, 'P closed once, by the technician', (await sessionOf(id)).endedBy === 'TECHNICIAN' && c.requests.filter((q) => /close$/.test(q)).length === 1);
    const late = await call('GET', `/remote-sessions/${id}/ice-config`, { token: ctx.tech.token, allow: [200, 409] });
    check(r, 'P the backend issues nothing for it any more', late.status === 409);
    await c.shot('finished');
  },
};

async function relayed(r, transport) {
  await configure({ stun: true, turn: [transport] });
  const id = await newAssistance({ ice: 'backend' });
  gate.rewrite = relayOnly;
  const c = r.console = await console_(); c.sessionId = id;
  await connected(c);
  const [peer] = await c.peers();
  const answer = c.ice()[0];
  check(r, '1 obtained', answer.status === 200 && answer.turn.join() === transport && answer.ttlSeconds === 3600, describe({ ...answer, user: undefined, at: undefined }));
  check(r, '1 issued to this technician for this session', answer.user.endsWith(`:technician-${id}`));
  check(r, '2 the peer connection has it', peer.config.iceTransportPolicy === 'relay' && peer.config.iceServers.some((s) => s.hasUsername && s.hasCredential), describe(peer.config));
  // The event names the transport for TCP only; the statistics below, always.
  check(r, '3 only relay candidates', peer.gathered.length > 0 && peer.gathered.every((g) => g.startsWith('relay')), peer.gathered);
  const seen = await carries(c);
  check(r, '4 the selected pair is the relay', seen.pair.local === 'relay' && seen.pair.relayProtocol === transport, describe(seen.pair));
  check(r, '5 video and control through it', seen.frames > 10 && seen.turnBytes[transport] > seen.pairBytes * 0.9, `${seen.frames} frames, ${seen.pairBytes} B on the pair, ${seen.turnBytes[transport]} B out of the TURN port`);
  check(r, 'one request, one offer, one peer', c.iceRequests() === 1 && c.offers === 1 && (await c.openPeers()) === 1);
  await c.press('Conexión WebRTC');
  await until('the route', async () => (await c.facts()).Transporte === 'TURN', 10000);
  const facts = await c.facts();
  check(r, 'the panel says so', facts.Protocolo === transport.toUpperCase(), describe(facts));
  await c.shot('relay');
}

/// No credential outside the memory of the page: not in what it logs, shows,
/// keeps or sends.
async function leaks(c) {
  const kept = await c.page.eval(`JSON.stringify({ ...localStorage }) + JSON.stringify({ ...sessionStorage }) + document.cookie + location.href + document.title`);
  const places = {
    log: c.log.map((l) => l.text).join('\n'), screen: await c.text(), storage: kept,
    signaling: c.frames.join('\n'), urls: c.requests.join('\n'),
  };
  const found = [];
  for (const secret of [...gate.secrets, secrets.TURN_AUTH_SECRET]) {
    for (const [place, text] of Object.entries(places)) if (text.includes(secret)) found.push(place);
  }
  return { checked: gate.secrets.size, found: [...new Set(found)] };
}

async function finish(c) {
  gate.reset();
  turn.block(false);
  const { json } = await call('GET', '/remote-sessions/current', { token: ctx.tech.token, allow: [200, 401] });
  const live = json?.remoteSession;
  if (live?.id) await call('POST', `/remote-sessions/${live.id}/close`, { token: ctx.tech.token });
  await device.eval('device.leave()');
  await c.page.close();
}

(async () => {
  await gate.listen();
  await turn.listen();
  await new Promise((resolve) => devicePage.listen(DEVICE_PORT, '127.0.0.1', resolve));
  await backend.start();

  const suffix = Date.now().toString(36);
  const password = `Aa1${require('node:crypto').randomBytes(8).toString('hex')}`;
  ctx.admin = await call('POST', '/auth/login', { body: { email: secrets.ADMIN_EMAIL, password: secrets.ADMIN_PASSWORD } });
  const login = { email: `tecnico.${suffix}@p37.test`, password };
  await call('POST', '/auth/register', { token: ctx.admin.token, body: { ...login, fullName: 'Técnico P37', roles: ['tecnico'] } });
  ctx.tech = { ...(await call('POST', '/auth/login', { body: login })), login };
  const created = await call('POST', '/devices', { token: ctx.admin.token, body: { name: 'Simulador P37' } });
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

  const only = args.only ? args.only.split(',') : Object.keys(scenarios);
  const results = [];
  for (const id of only) {
    const r = { id, checks: [] };
    ctx.id = id;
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
      const { checked, found } = await leaks(c).catch((error) => ({ checked: 0, found: [error.message] }));
      check(r, 'no credential in the log, the screen, the storage, the URLs or signaling', found.length === 0, `${checked} values looked for${found.length ? `: ${found}` : ''}`);
      r.log = c.log.map((l) => `+${(l.at / 1000).toFixed(2)} ${l.text}`);
      r.offers = c.offers;
      r.iceAnswers = c.ice().map(({ at, user, ...rest }) => rest);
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
  gate.close();
  turn.close();
  devicePage.close();
  await backend.stop();
  console.log(`\n${results.filter((r) => r.ok).length}/${results.length} scenarios`);
  process.exit(results.every((r) => r.ok) ? 0 : 1);
})().catch(async (error) => { console.error(error); await backend.stop(); process.exit(1); });
