'use strict';

// Self-test of the ICE audit tooling (WEB Prompt 35).
//
//   node tool/ice_audit/self_test.js
//
// Starts ice_audit_server.js on 127.0.0.1 with free ports and acts as a TURN
// client against it, then checks the browser library's anonymizer. Nothing
// leaves this machine. Exit code 0 when every check passed.

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const dgram = require('node:dgram');
const path = require('node:path');
const { spawn } = require('node:child_process');

const MAGIC = 0x2112a442;
const A = {
  USERNAME: 0x0006, MESSAGE_INTEGRITY: 0x0008, ERROR_CODE: 0x0009, LIFETIME: 0x000d,
  XOR_PEER_ADDRESS: 0x0012, DATA: 0x0013, REALM: 0x0014, NONCE: 0x0015,
  XOR_RELAYED_ADDRESS: 0x0016, REQUESTED_TRANSPORT: 0x0019, XOR_MAPPED_ADDRESS: 0x0020,
};

function build(type, attrs, key) {
  const tid = crypto.randomBytes(12);
  const parts = [];
  for (const [t, v] of attrs) {
    const h = Buffer.alloc(4);
    h.writeUInt16BE(t, 0);
    h.writeUInt16BE(v.length, 2);
    parts.push(h, v, Buffer.alloc((4 - (v.length % 4)) % 4));
  }
  let body = Buffer.concat(parts);
  const header = (len) => {
    const h = Buffer.alloc(20);
    h.writeUInt16BE(type, 0);
    h.writeUInt16BE(len, 2);
    h.writeUInt32BE(MAGIC, 4);
    tid.copy(h, 8);
    return h;
  };
  if (key) {
    const mac = crypto.createHmac('sha1', key).update(Buffer.concat([header(body.length + 24), body])).digest();
    const h = Buffer.from([0x00, 0x08, 0x00, 0x14]);
    body = Buffer.concat([body, h, mac]);
  }
  return { tid, buf: Buffer.concat([header(body.length), body]) };
}

function parse(buf) {
  const type = buf.readUInt16BE(0);
  const len = buf.readUInt16BE(2);
  const attrs = new Map();
  let off = 20;
  let miOffset = null;
  while (off < 20 + len) {
    const t = buf.readUInt16BE(off);
    const l = buf.readUInt16BE(off + 2);
    if (t === A.MESSAGE_INTEGRITY) miOffset = off;
    attrs.set(t, buf.subarray(off + 4, off + 4 + l));
    off += 4 + l + ((4 - (l % 4)) % 4);
  }
  return { type, attrs, buf, miOffset };
}

function integrityOk(msg, key) {
  if (msg.miOffset == null) return false;
  const signed = Buffer.from(msg.buf.subarray(0, msg.miOffset));
  signed.writeUInt16BE(msg.miOffset + 24 - 20, 2);
  const mac = crypto.createHmac('sha1', key).update(signed).digest();
  return mac.equals(msg.attrs.get(A.MESSAGE_INTEGRITY));
}

const xorAddress = (ip, port) => {
  const b = Buffer.alloc(8);
  b[1] = 1;
  b.writeUInt16BE(port ^ (MAGIC >>> 16), 2);
  ip.split('.').map(Number).forEach((o, i) => { b[4 + i] = o ^ [0x21, 0x12, 0xa4, 0x42][i]; });
  return b;
};
const fromXor = (v) => ({
  port: v.readUInt16BE(2) ^ (MAGIC >>> 16),
  ip: [0, 1, 2, 3].map((i) => v[4 + i] ^ [0x21, 0x12, 0xa4, 0x42][i]).join('.'),
});
const errorCodeOf = (msg) => {
  const v = msg.attrs.get(A.ERROR_CODE);
  return v ? v[2] * 100 + v[3] : null;
};

async function freePort(type) {
  return new Promise((resolve) => {
    const s = dgram.createSocket(type);
    s.bind(0, '127.0.0.1', () => {
      const { port } = s.address();
      s.close(() => resolve(port));
    });
  });
}

async function main() {
  const turnPort = await freePort('udp4');
  const httpPort = await freePort('udp4');
  const server = spawn(process.execPath, [
    path.join(__dirname, 'ice_audit_server.js'),
    '--bind', '127.0.0.1', '--port', String(turnPort), '--http-port', String(httpPort),
  ], { stdio: ['ignore', 'pipe', 'pipe'] });
  let output = '';
  server.stdout.on('data', (d) => { output += d; });
  server.stderr.on('data', (d) => { output += d; });
  await new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('fixture did not start')), 5000);
    server.stdout.on('data', () => { if (output.includes('"ready"')) { clearTimeout(t); resolve(); } });
  });

  const client = dgram.createSocket('udp4');
  await new Promise((r) => client.bind(0, '127.0.0.1', r));
  const peer = dgram.createSocket('udp4');
  await new Promise((r) => peer.bind(0, '127.0.0.1', r));
  const inbox = [];
  let waiter = null;
  client.on('message', (m) => { inbox.push(m); if (waiter) waiter(); });
  const request = async (msg) => {
    inbox.length = 0;
    client.send(msg.buf, turnPort, '127.0.0.1');
    while (!inbox.length) await new Promise((r) => { waiter = r; setTimeout(r, 2000); });
    return parse(inbox.shift());
  };
  const http = async (p) => (await fetch(`http://127.0.0.1:${httpPort}${p}`)).json();

  const checks = [];
  const check = (name, fn) => checks.push([name, fn]);

  const good = await http('/turn-credentials?label=selftest&ttl=120');
  const expired = await http('/turn-credentials?label=selftest&expired=1');
  const transport = Buffer.from([17, 0, 0, 0]);
  const keyOf = (u, p) => crypto.createHash('md5').update(`${u}:ice-audit:${p}`).digest();
  let realm;
  let nonce;
  let relay;

  check('unauthenticated Allocate is challenged with 401, REALM and NONCE', async () => {
    const r = await request(build(0x0003, [[A.REQUESTED_TRANSPORT, transport]]));
    assert.equal(r.type, 0x0113);
    assert.equal(errorCodeOf(r), 401);
    realm = r.attrs.get(A.REALM);
    nonce = r.attrs.get(A.NONCE);
    assert.ok(realm && nonce);
  });
  const authed = (type, attrs, username, password) =>
    build(type, [...attrs, [A.USERNAME, Buffer.from(username)], [A.REALM, realm], [A.NONCE, nonce]], keyOf(username, password));

  check('a wrong credential is refused with 401', async () => {
    const r = await request(authed(0x0003, [[A.REQUESTED_TRANSPORT, transport]], good.username, `x${good.credential}`));
    assert.equal(errorCodeOf(r), 401);
  });
  check('an expired credential is refused with 401', async () => {
    const r = await request(authed(0x0003, [[A.REQUESTED_TRANSPORT, transport]], expired.username, expired.credential));
    assert.equal(errorCodeOf(r), 401);
  });
  check('a valid credential allocates a relay, signed with MESSAGE-INTEGRITY', async () => {
    const r = await request(authed(0x0003, [[A.REQUESTED_TRANSPORT, transport]], good.username, good.credential));
    assert.equal(r.type, 0x0103);
    assert.ok(integrityOk(r, keyOf(good.username, good.credential)));
    relay = fromXor(r.attrs.get(A.XOR_RELAYED_ADDRESS));
    assert.equal(relay.ip, '127.0.0.1');
    assert.ok(r.attrs.get(A.XOR_MAPPED_ADDRESS) && r.attrs.get(A.LIFETIME));
  });
  check('a peer without permission is not relayed', async () => {
    const got = new Promise((resolve) => { client.once('message', () => resolve(true)); setTimeout(() => resolve(false), 400); });
    peer.send(Buffer.from('nope'), relay.port, '127.0.0.1');
    assert.equal(await got, false);
  });
  check('CreatePermission, then Send and Data indications carry data both ways', async () => {
    const peerAddr = peer.address();
    const r = await request(authed(0x0008, [[A.XOR_PEER_ADDRESS, xorAddress('127.0.0.1', peerAddr.port)]], good.username, good.credential));
    assert.equal(r.type, 0x0108);
    const atPeer = new Promise((resolve) => peer.once('message', (m, rinfo) => resolve({ m, rinfo })));
    client.send(build(0x0016, [[A.XOR_PEER_ADDRESS, xorAddress('127.0.0.1', peerAddr.port)], [A.DATA, Buffer.from('to-peer')]]).buf, turnPort, '127.0.0.1');
    const { m, rinfo } = await atPeer;
    assert.equal(m.toString(), 'to-peer');
    assert.equal(rinfo.port, relay.port);
    inbox.length = 0;
    peer.send(Buffer.from('to-client'), relay.port, '127.0.0.1');
    while (!inbox.length) await new Promise((res) => { waiter = res; setTimeout(res, 2000); });
    const ind = parse(inbox.shift());
    assert.equal(ind.type, 0x0017);
    assert.equal(ind.attrs.get(A.DATA).toString(), 'to-client');
  });
  check('Refresh with lifetime 0 deletes the allocation', async () => {
    const r = await request(authed(0x0004, [[A.LIFETIME, Buffer.from([0, 0, 0, 0])]], good.username, good.credential));
    assert.equal(r.type, 0x0104);
    assert.ok(integrityOk(r, keyOf(good.username, good.credential)));
  });
  check('the fixture log holds no username, credential, address or port', async () => {
    await new Promise((r) => setTimeout(r, 200));
    for (const secret of [good.username, good.credential, expired.username, expired.credential]) {
      assert.ok(!output.includes(secret), 'a credential reached the log');
    }
    assert.ok(!output.includes('127.0.0.1'), 'an address reached the log');
    for (const port of [relay.port, peer.address().port, client.address().port]) {
      assert.ok(!new RegExp(`\\b${port}\\b`).test(output), 'a port reached the log');
    }
  });
  check('the anonymizer classifies and labels without leaking addresses', async () => {
    global.window = {};
    require('./ice_audit_lib.js');
    const { makeAnonymizer, classify } = global.window.IceAudit;
    assert.equal(classify('192.168.1.10'), 'v4-private');
    assert.equal(classify('100.72.1.1'), 'v4-cgnat');
    assert.equal(classify('203.0.113.9'), 'v4-public');
    assert.equal(classify('2001:db8::1'), 'v6-global');
    assert.equal(classify('fe80::1'), 'v6-link-local');
    assert.equal(classify('3b2c6f0e-1d2a-4f3b-9c8d-7e6f5a4b3c2d.local'), 'mdns');
    const anon = makeAnonymizer();
    assert.equal(anon.label('192.168.1.10'), 'v4-private#1');
    assert.equal(anon.label('192.168.1.10'), 'v4-private#1');
    assert.equal(anon.label('10.0.0.2'), 'v4-private#2');
    assert.equal(anon.url('turn:203.0.113.9:3478?transport=udp'), 'turn:v4-public#1?transport=udp');
    assert.equal(anon.url('stun:[2001:db8::1]:19302'), 'stun:v6-global#1');
  });

  let failed = 0;
  for (const [name, fn] of checks) {
    try {
      await fn();
      console.log(`ok   ${name}`);
    } catch (error) {
      failed++;
      console.log(`FAIL ${name}: ${error.message}`);
    }
  }
  client.close();
  peer.close();
  server.kill();
  console.log(failed ? `${failed} check(s) failed` : `all ${checks.length} checks passed`);
  process.exit(failed ? 1 : 0);
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
