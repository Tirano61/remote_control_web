'use strict';

// ICE audit fixture (WEB Prompt 35). NOT a TURN implementation for the product.
//
// A minimal STUN/TURN server (a subset of RFC 8489 / RFC 8656: Binding,
// Allocate, Refresh, CreatePermission, ChannelBind, Send/Data indications,
// ChannelData; UDP and TCP to the client, UDP to the peer) plus a loopback
// HTTP server that:
//
//   GET  /config               where the STUN/TURN listener is
//   GET  /turn-credentials     mints ephemeral credentials (TURN REST API
//                              scheme, as coturn's `use-auth-secret`)
//   GET  /stats                counters, no addresses
//   POST /results              stores anonymized results sent by the pages
//   GET  /<file>               serves harness.html and ice_audit_lib.js
//
// It exists to collect evidence on one machine and one LAN: never expose it to
// the internet, never use it in a deployment. There is no TLS, no quota, no
// rate limit and no hardening. The shared secret is random per process unless
// ICE_AUDIT_TURN_SECRET is set, and it is never printed. No address, port,
// username or credential is ever logged: allocations are numbered and carry
// only the scenario label the page chose.
//
//   node tool/ice_audit/ice_audit_server.js --bind 127.0.0.1 [--port 3478]
//        [--http-port 3479] [--out <dir for results>]

const dgram = require('node:dgram');
const net = require('node:net');
const http = require('node:http');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');

const args = parseArgs(process.argv.slice(2));
const BIND = args.bind;
if (!BIND || !net.isIPv4(BIND)) {
  console.error('usage: --bind <IPv4 of this host> (127.0.0.1 or a LAN address)');
  process.exit(2);
}
const PORT = Number(args.port ?? 3478);
const HTTP_PORT = Number(args['http-port'] ?? 3479);
const OUT_DIR = args.out ? path.resolve(args.out) : null;
const REALM = 'ice-audit';
const SECRET =
  process.env.ICE_AUDIT_TURN_SECRET || crypto.randomBytes(32).toString('hex');
const NONCE = crypto
  .createHmac('sha256', SECRET)
  .update('nonce')
  .digest('hex')
  .slice(0, 24);
const DEFAULT_LIFETIME_S = 600;
const MAX_LIFETIME_S = 3600;
const PERMISSION_S = 300;
const CHANNEL_S = 600;

const MAGIC = 0x2112a442;
const T = {
  BINDING_REQ: 0x0001,
  BINDING_OK: 0x0101,
  ALLOCATE_REQ: 0x0003,
  ALLOCATE_OK: 0x0103,
  ALLOCATE_ERR: 0x0113,
  REFRESH_REQ: 0x0004,
  REFRESH_OK: 0x0104,
  REFRESH_ERR: 0x0114,
  SEND_IND: 0x0016,
  DATA_IND: 0x0017,
  PERM_REQ: 0x0008,
  PERM_OK: 0x0108,
  PERM_ERR: 0x0118,
  CHBIND_REQ: 0x0009,
  CHBIND_OK: 0x0109,
  CHBIND_ERR: 0x0119,
};
const A = {
  USERNAME: 0x0006,
  MESSAGE_INTEGRITY: 0x0008,
  ERROR_CODE: 0x0009,
  CHANNEL_NUMBER: 0x000c,
  LIFETIME: 0x000d,
  XOR_PEER_ADDRESS: 0x0012,
  DATA: 0x0013,
  REALM: 0x0014,
  NONCE: 0x0015,
  XOR_RELAYED_ADDRESS: 0x0016,
  REQUESTED_TRANSPORT: 0x0019,
  XOR_MAPPED_ADDRESS: 0x0020,
  SOFTWARE: 0x8022,
  FINGERPRINT: 0x8028,
};
const SOFTWARE = Buffer.from('ice-audit-fixture');

const counters = {
  bindingRequests: 0,
  allocationsCreated: 0,
  allocationsActive: 0,
  allocationsByTransport: { udp: 0, tcp: 0 },
  authChallenges: 0,
  authFailures: { expired: 0, badIntegrity: 0, malformed: 0 },
  permissions: 0,
  channelBinds: 0,
  bytesClientToPeer: 0,
  bytesPeerToClient: 0,
  droppedWithoutPermission: 0,
};

// ------------------------------------------------------------------ STUN codec

function parseStun(buf) {
  if (buf.length < 20 || (buf[0] & 0xc0) !== 0) return null;
  const type = buf.readUInt16BE(0);
  const len = buf.readUInt16BE(2);
  if (buf.readUInt32BE(4) !== MAGIC || len % 4 !== 0 || 20 + len > buf.length) {
    return null;
  }
  const attrs = [];
  let off = 20;
  while (off + 4 <= 20 + len) {
    const at = buf.readUInt16BE(off);
    const al = buf.readUInt16BE(off + 2);
    if (off + 4 + al > 20 + len) return null;
    attrs.push({ type: at, value: buf.subarray(off + 4, off + 4 + al), offset: off });
    off += 4 + al + ((4 - (al % 4)) % 4);
  }
  return { type, tid: Buffer.from(buf.subarray(8, 20)), attrs, raw: buf.subarray(0, 20 + len) };
}

const attrOf = (msg, type) => msg.attrs.find((a) => a.type === type);

class StunBuilder {
  constructor(type, tid) {
    this.type = type;
    this.tid = tid;
    this.parts = [];
  }

  add(type, value) {
    const head = Buffer.alloc(4);
    head.writeUInt16BE(type, 0);
    head.writeUInt16BE(value.length, 2);
    this.parts.push(head, value, Buffer.alloc((4 - (value.length % 4)) % 4));
    return this;
  }

  header(length) {
    const h = Buffer.alloc(20);
    h.writeUInt16BE(this.type, 0);
    h.writeUInt16BE(length, 2);
    h.writeUInt32BE(MAGIC, 4);
    this.tid.copy(h, 8);
    return h;
  }

  build({ key, fingerprint } = {}) {
    let body = Buffer.concat(this.parts);
    if (key) {
      const mac = crypto
        .createHmac('sha1', key)
        .update(Buffer.concat([this.header(body.length + 24), body]))
        .digest();
      const head = Buffer.alloc(4);
      head.writeUInt16BE(A.MESSAGE_INTEGRITY, 0);
      head.writeUInt16BE(20, 2);
      body = Buffer.concat([body, head, mac]);
    }
    if (fingerprint) {
      const crc =
        (zlib.crc32(Buffer.concat([this.header(body.length + 8), body])) ^ 0x5354554e) >>> 0;
      const fp = Buffer.alloc(8);
      fp.writeUInt16BE(A.FINGERPRINT, 0);
      fp.writeUInt16BE(4, 2);
      fp.writeUInt32BE(crc, 4);
      body = Buffer.concat([body, fp]);
    }
    return Buffer.concat([this.header(body.length), body]);
  }
}

function xorAddress(ip, port, tid) {
  if (!net.isIPv4(ip)) throw new Error('IPv4 only');
  const b = Buffer.alloc(8);
  b[1] = 0x01;
  b.writeUInt16BE(port ^ (MAGIC >>> 16), 2);
  const raw = ip.split('.').map(Number);
  const mask = [0x21, 0x12, 0xa4, 0x42];
  for (let i = 0; i < 4; i++) b[4 + i] = raw[i] ^ mask[i];
  return b;
}

function parseXorAddress(value) {
  const family = value[1];
  const port = value.readUInt16BE(2) ^ (MAGIC >>> 16);
  if (family !== 0x01) return { family, port, ip: null };
  const mask = [0x21, 0x12, 0xa4, 0x42];
  const ip = [0, 1, 2, 3].map((i) => value[4 + i] ^ mask[i]).join('.');
  return { family, port, ip };
}

function errorCode(code, reason) {
  const r = Buffer.from(reason);
  const b = Buffer.alloc(4 + r.length);
  b[2] = Math.floor(code / 100);
  b[3] = code % 100;
  r.copy(b, 4);
  return b;
}

function u32(n) {
  const b = Buffer.alloc(4);
  b.writeUInt32BE(n >>> 0, 0);
  return b;
}

// ----------------------------------------------------------- credentials/auth

function sanitizeLabel(label) {
  const clean = String(label ?? 'x').toLowerCase().replace(/[^a-z0-9-]/g, '');
  return clean.slice(0, 32) || 'x';
}

function passwordFor(username) {
  return crypto.createHmac('sha1', SECRET).update(username).digest('base64');
}

function mint({ ttl, label, expired }) {
  const now = Math.floor(Date.now() / 1000);
  const life = Math.max(60, Math.min(Number(ttl) || DEFAULT_LIFETIME_S, MAX_LIFETIME_S));
  const username = `${expired ? now - 60 : now + life}:${sanitizeLabel(label)}`;
  return { username, credential: passwordFor(username), ttl: expired ? 0 : life };
}

function labelOf(username) {
  return username.split(':').slice(1).join(':') || '?';
}

/**
 * Long-term credential check of an authenticated request.
 * Returns { key, username } or { error, reason }.
 */
function authenticate(msg) {
  const u = attrOf(msg, A.USERNAME);
  const r = attrOf(msg, A.REALM);
  const n = attrOf(msg, A.NONCE);
  const mi = attrOf(msg, A.MESSAGE_INTEGRITY);
  if (!u || !r || !n || !mi) return { error: 401, reason: 'challenge' };
  if (n.value.toString() !== NONCE) return { error: 438, reason: 'stale-nonce' };
  const username = u.value.toString('utf8');
  const expiry = Number.parseInt(username.split(':')[0], 10);
  if (!Number.isFinite(expiry) || mi.value.length !== 20) {
    counters.authFailures.malformed++;
    return { error: 401, reason: 'malformed' };
  }
  if (expiry <= Math.floor(Date.now() / 1000)) {
    counters.authFailures.expired++;
    return { error: 401, reason: 'expired' };
  }
  const key = crypto
    .createHash('md5')
    .update(`${username}:${REALM}:${passwordFor(username)}`)
    .digest();
  const signed = Buffer.from(msg.raw.subarray(0, mi.offset));
  signed.writeUInt16BE(mi.offset + 24 - 20, 2);
  const expected = crypto.createHmac('sha1', key).update(signed).digest();
  if (!crypto.timingSafeEqual(expected, mi.value)) {
    counters.authFailures.badIntegrity++;
    return { error: 401, reason: 'bad-integrity' };
  }
  return { key, username };
}

function challenge(msg, errType, reason) {
  counters.authChallenges++;
  return new StunBuilder(errType, msg.tid)
    .add(A.ERROR_CODE, errorCode(reason === 'stale-nonce' ? 438 : 401, reason === 'stale-nonce' ? 'Stale Nonce' : 'Unauthorized'))
    .add(A.REALM, Buffer.from(REALM))
    .add(A.NONCE, Buffer.from(NONCE))
    .add(A.SOFTWARE, SOFTWARE)
    .build();
}

// ----------------------------------------------------------------- allocations

let nextAllocationId = 1;
const allocations = new Map(); // tuple -> allocation

function log(event, data = {}) {
  console.log(JSON.stringify({ t: new Date().toISOString(), event, ...data }));
}

function createAllocation(tuple, transport, client, auth, lifetime) {
  const relay = dgram.createSocket('udp4');
  const allocation = {
    id: nextAllocationId++,
    tuple,
    transport,
    client,
    username: auth.username,
    label: labelOf(auth.username),
    key: auth.key,
    relay,
    relayPort: 0,
    expiresAt: Date.now() + lifetime * 1000,
    permissions: new Map(),
    channelByNumber: new Map(),
    channelByPeer: new Map(),
    bytesToPeer: 0,
    bytesFromPeer: 0,
    createdAt: Date.now(),
  };
  relay.on('message', (data, rinfo) => onPeerData(allocation, data, rinfo));
  relay.on('error', () => deleteAllocation(allocation, 'relay-error'));
  return new Promise((resolve) => {
    relay.bind(0, BIND, () => {
      allocation.relayPort = relay.address().port;
      allocations.set(tuple, allocation);
      counters.allocationsCreated++;
      counters.allocationsActive++;
      counters.allocationsByTransport[transport]++;
      log('allocation-created', { allocation: allocation.id, label: allocation.label, transport, lifetime });
      resolve(allocation);
    });
  });
}

function deleteAllocation(allocation, reason) {
  if (allocations.get(allocation.tuple) !== allocation) return;
  allocations.delete(allocation.tuple);
  counters.allocationsActive--;
  try {
    allocation.relay.close();
  } catch {
    // already closed
  }
  log('allocation-deleted', {
    allocation: allocation.id,
    label: allocation.label,
    reason,
    seconds: Math.round((Date.now() - allocation.createdAt) / 1000),
    bytesToPeer: allocation.bytesToPeer,
    bytesFromPeer: allocation.bytesFromPeer,
    channels: allocation.channelByNumber.size,
  });
}

function hasPermission(allocation, ip) {
  const until = allocation.permissions.get(ip);
  return until !== undefined && until > Date.now();
}

function onPeerData(allocation, data, rinfo) {
  if (!hasPermission(allocation, rinfo.address)) {
    counters.droppedWithoutPermission++;
    return;
  }
  allocation.bytesFromPeer += data.length;
  counters.bytesPeerToClient += data.length;
  const channel = allocation.channelByPeer.get(`${rinfo.address}:${rinfo.port}`);
  if (channel !== undefined && channel.until > Date.now()) {
    const pad = allocation.transport === 'tcp' ? (4 - (data.length % 4)) % 4 : 0;
    const frame = Buffer.alloc(4 + data.length + pad);
    frame.writeUInt16BE(channel.number, 0);
    frame.writeUInt16BE(data.length, 2);
    data.copy(frame, 4);
    allocation.client.send(frame);
    return;
  }
  const tid = crypto.randomBytes(12);
  allocation.client.send(
    new StunBuilder(T.DATA_IND, tid)
      .add(A.XOR_PEER_ADDRESS, xorAddress(rinfo.address, rinfo.port, tid))
      .add(A.DATA, data)
      .build(),
  );
}

function relayToPeer(allocation, ip, port, data) {
  if (!ip || !hasPermission(allocation, ip)) {
    counters.droppedWithoutPermission++;
    return;
  }
  allocation.bytesToPeer += data.length;
  counters.bytesClientToPeer += data.length;
  allocation.relay.send(data, port, ip);
}

// -------------------------------------------------------------- message logic

async function onClientMessage(buf, client) {
  // ChannelData: 0b01 in the first two bits.
  if (buf.length >= 4 && buf[0] >= 0x40 && buf[0] <= 0x7f) {
    const allocation = allocations.get(client.tuple);
    if (!allocation) return;
    const number = buf.readUInt16BE(0);
    const length = buf.readUInt16BE(2);
    const peer = allocation.channelByNumber.get(number);
    if (!peer || 4 + length > buf.length) return;
    relayToPeer(allocation, peer.ip, peer.port, buf.subarray(4, 4 + length));
    return;
  }

  const msg = parseStun(buf);
  if (!msg) return;
  const fingerprint = Boolean(attrOf(msg, A.FINGERPRINT));

  switch (msg.type) {
    case T.BINDING_REQ: {
      counters.bindingRequests++;
      client.send(
        new StunBuilder(T.BINDING_OK, msg.tid)
          .add(A.XOR_MAPPED_ADDRESS, xorAddress(client.ip, client.port, msg.tid))
          .add(A.SOFTWARE, SOFTWARE)
          .build({ fingerprint }),
      );
      return;
    }

    case T.SEND_IND: {
      const allocation = allocations.get(client.tuple);
      const peer = attrOf(msg, A.XOR_PEER_ADDRESS);
      const data = attrOf(msg, A.DATA);
      if (!allocation || !peer || !data) return;
      const { ip, port } = parseXorAddress(peer.value);
      relayToPeer(allocation, ip, port, data.value);
      return;
    }

    case T.ALLOCATE_REQ:
    case T.REFRESH_REQ:
    case T.PERM_REQ:
    case T.CHBIND_REQ:
      break;

    default:
      return;
  }

  const errType = msg.type | 0x0110;
  const auth = authenticate(msg);
  if (auth.error) {
    if (auth.reason !== 'challenge') {
      log('auth-rejected', { reason: auth.reason, request: msg.type });
    }
    client.send(challenge(msg, errType, auth.reason));
    return;
  }
  const sign = { key: auth.key, fingerprint: true };
  const fail = (code, reason) =>
    client.send(
      new StunBuilder(errType, msg.tid).add(A.ERROR_CODE, errorCode(code, reason)).build(sign),
    );

  if (msg.type === T.ALLOCATE_REQ) {
    if (allocations.has(client.tuple)) return fail(437, 'Allocation Mismatch');
    const transport = attrOf(msg, A.REQUESTED_TRANSPORT);
    if (!transport || transport.value[0] !== 17) return fail(442, 'Unsupported Transport Protocol');
    const asked = attrOf(msg, A.LIFETIME);
    const lifetime = Math.min(asked ? asked.value.readUInt32BE(0) : DEFAULT_LIFETIME_S, MAX_LIFETIME_S) || DEFAULT_LIFETIME_S;
    const allocation = await createAllocation(client.tuple, client.transport, client, auth, lifetime);
    client.send(
      new StunBuilder(T.ALLOCATE_OK, msg.tid)
        .add(A.XOR_RELAYED_ADDRESS, xorAddress(BIND, allocation.relayPort, msg.tid))
        .add(A.LIFETIME, u32(lifetime))
        .add(A.XOR_MAPPED_ADDRESS, xorAddress(client.ip, client.port, msg.tid))
        .add(A.SOFTWARE, SOFTWARE)
        .build(sign),
    );
    return;
  }

  const allocation = allocations.get(client.tuple);
  if (!allocation || allocation.username !== auth.username) {
    return fail(437, 'Allocation Mismatch');
  }

  if (msg.type === T.REFRESH_REQ) {
    const asked = attrOf(msg, A.LIFETIME);
    const lifetime = Math.min(asked ? asked.value.readUInt32BE(0) : DEFAULT_LIFETIME_S, MAX_LIFETIME_S);
    if (lifetime === 0) {
      deleteAllocation(allocation, 'refresh-0');
    } else {
      allocation.expiresAt = Date.now() + lifetime * 1000;
    }
    client.send(new StunBuilder(T.REFRESH_OK, msg.tid).add(A.LIFETIME, u32(lifetime)).build(sign));
    return;
  }

  if (msg.type === T.PERM_REQ) {
    const peers = msg.attrs.filter((a) => a.type === A.XOR_PEER_ADDRESS).map((a) => parseXorAddress(a.value));
    if (peers.length === 0) return fail(400, 'Bad Request');
    if (peers.some((p) => p.family !== 0x01)) return fail(443, 'Peer Address Family Mismatch');
    for (const peer of peers) {
      if (!allocation.permissions.has(peer.ip)) counters.permissions++;
      allocation.permissions.set(peer.ip, Date.now() + PERMISSION_S * 1000);
    }
    client.send(new StunBuilder(T.PERM_OK, msg.tid).build(sign));
    return;
  }

  // ChannelBind
  const numberAttr = attrOf(msg, A.CHANNEL_NUMBER);
  const peerAttr = attrOf(msg, A.XOR_PEER_ADDRESS);
  if (!numberAttr || !peerAttr) return fail(400, 'Bad Request');
  const number = numberAttr.value.readUInt16BE(0);
  const peer = parseXorAddress(peerAttr.value);
  if (number < 0x4000 || number > 0x4fff) return fail(400, 'Bad Request');
  if (peer.family !== 0x01) return fail(443, 'Peer Address Family Mismatch');
  const peerKey = `${peer.ip}:${peer.port}`;
  const bound = allocation.channelByNumber.get(number);
  if (bound && `${bound.ip}:${bound.port}` !== peerKey) return fail(400, 'Bad Request');
  const until = Date.now() + CHANNEL_S * 1000;
  if (!bound) counters.channelBinds++;
  allocation.channelByNumber.set(number, { ip: peer.ip, port: peer.port });
  allocation.channelByPeer.set(peerKey, { number, until });
  allocation.permissions.set(peer.ip, Date.now() + PERMISSION_S * 1000);
  client.send(new StunBuilder(T.CHBIND_OK, msg.tid).build(sign));
}

// ----------------------------------------------------------------- listeners

const udp = dgram.createSocket('udp4');
udp.on('message', (buf, rinfo) => {
  const client = {
    transport: 'udp',
    ip: rinfo.address,
    port: rinfo.port,
    tuple: `udp:${rinfo.address}:${rinfo.port}`,
    send: (data) => udp.send(data, rinfo.port, rinfo.address),
  };
  onClientMessage(buf, client).catch(() => log('client-message-error'));
});
udp.bind(PORT, BIND);

const tcp = net.createServer((socket) => {
  const client = {
    transport: 'tcp',
    ip: socket.remoteAddress.replace(/^::ffff:/, ''),
    port: socket.remotePort,
    tuple: `tcp:${socket.remoteAddress}:${socket.remotePort}`,
    send: (data) => {
      if (!socket.destroyed) socket.write(data);
    },
  };
  let pending = Buffer.alloc(0);
  socket.on('data', (chunk) => {
    pending = Buffer.concat([pending, chunk]);
    while (pending.length >= 4) {
      let total;
      if ((pending[0] & 0xc0) === 0) {
        total = 20 + pending.readUInt16BE(2);
      } else if (pending[0] >= 0x40 && pending[0] <= 0x7f) {
        const length = pending.readUInt16BE(2);
        total = 4 + length + ((4 - (length % 4)) % 4);
      } else {
        socket.destroy();
        return;
      }
      if (pending.length < total) break;
      const frame = pending.subarray(0, total);
      pending = pending.subarray(total);
      onClientMessage(Buffer.from(frame), client).catch(() => log('client-message-error'));
    }
  });
  const end = () => {
    const allocation = allocations.get(client.tuple);
    if (allocation) deleteAllocation(allocation, 'tcp-closed');
  };
  socket.on('close', end);
  socket.on('error', end);
});
tcp.listen(PORT, BIND);

setInterval(() => {
  const now = Date.now();
  for (const allocation of [...allocations.values()]) {
    if (allocation.expiresAt <= now) deleteAllocation(allocation, 'expired');
  }
}, 5000).unref();

// ---------------------------------------------------------------- HTTP (loopback)

const STATIC = new Map([
  ['/harness.html', 'text/html; charset=utf-8'],
  ['/ice_audit_lib.js', 'text/javascript; charset=utf-8'],
]);
const LOCAL_ORIGIN = /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/;
let resultCount = 0;

const web = http.createServer((req, res) => {
  const origin = req.headers.origin;
  if (origin && LOCAL_ORIGIN.test(origin)) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Access-Control-Allow-Headers', 'content-type');
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  }
  if (req.method === 'OPTIONS') return res.writeHead(204).end();
  const url = new URL(req.url, `http://127.0.0.1:${HTTP_PORT}`);

  if (req.method === 'GET' && url.pathname === '/config') {
    return json(res, { bind: BIND, port: PORT, realm: REALM, closedPort: PORT + 10 });
  }
  if (req.method === 'GET' && url.pathname === '/turn-credentials') {
    res.setHeader('Cache-Control', 'no-store');
    const minted = mint({
      ttl: url.searchParams.get('ttl'),
      label: url.searchParams.get('label'),
      expired: url.searchParams.get('expired') === '1',
    });
    return json(res, {
      ...minted,
      urls: [`turn:${BIND}:${PORT}?transport=udp`, `turn:${BIND}:${PORT}?transport=tcp`],
    });
  }
  if (req.method === 'GET' && url.pathname === '/stats') {
    return json(res, counters);
  }
  if (req.method === 'POST' && url.pathname === '/results') {
    let body = '';
    req.on('data', (c) => {
      body += c;
      if (body.length > 2_000_000) req.destroy();
    });
    req.on('end', () => {
      let parsed;
      try {
        parsed = JSON.parse(body);
      } catch {
        return res.writeHead(400).end();
      }
      if (OUT_DIR) {
        fs.mkdirSync(OUT_DIR, { recursive: true });
        const name = `${String(++resultCount).padStart(3, '0')}-${sanitizeLabel(parsed.name)}.json`;
        fs.writeFileSync(path.join(OUT_DIR, name), JSON.stringify(parsed, null, 2));
        log('result-stored', { file: name });
      }
      json(res, { stored: Boolean(OUT_DIR) });
    });
    return;
  }
  if (req.method === 'GET' && STATIC.has(url.pathname)) {
    res.setHeader('Content-Type', STATIC.get(url.pathname));
    res.setHeader('Cache-Control', 'no-store');
    return fs.createReadStream(path.join(__dirname, url.pathname.slice(1))).pipe(res);
  }
  res.writeHead(404).end();
});
web.listen(HTTP_PORT, '127.0.0.1', () => {
  log('ready', { turnTransports: ['udp', 'tcp'], http: 'loopback only' });
});

function json(res, value) {
  res.setHeader('Content-Type', 'application/json');
  res.end(JSON.stringify(value));
}

function parseArgs(list) {
  const out = {};
  for (let i = 0; i < list.length; i++) {
    if (list[i].startsWith('--')) out[list[i].slice(2)] = list[i + 1], i++;
  }
  return out;
}

const shutdown = () => {
  for (const allocation of [...allocations.values()]) deleteAllocation(allocation, 'shutdown');
  log('summary', counters);
  process.exit(0);
};
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
