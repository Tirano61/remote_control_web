'use strict';

// ICE/TURN lab (WEB Prompt 37): the three things the scenarios move between the
// console and the two ends it talks to. Test tooling only. No dependency.
//
//   console ──> Gate :3201 ──> Backend :3200 (an isolated copy)
//                                  ┆ same TURN_AUTH_SECRET
//   console ─┐
//   tablet  ─┴> Turn :3478 ──> coturn (a temporary WSL distro)
//
// What is logged of an ice-config answer: how many STUN and TURN URLs, over what,
// the policy and the validity. Credentials are kept in memory only, so that a
// run can check that they did not get out anywhere.

const dgram = require('node:dgram');
const fs = require('node:fs');
const http = require('node:http');
const net = require('node:net');
const path = require('node:path');
const { spawn } = require('node:child_process');

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

const portOpen = (port, host = '127.0.0.1') => new Promise((resolve) => {
  const socket = net.connect(port, host);
  socket.once('connect', () => { socket.destroy(); resolve(true); });
  socket.once('error', () => resolve(false));
});

/// The `dist` of a copy of remote_control_backend, restarted with another ICE
/// configuration between scenarios. Its secrets come from a JSON file outside
/// the repository and reach it through its environment: never printed.
class Backend {
  constructor({ dir, secrets, port = 3200, turnUrlHost, turnPort = 3478, origins }) {
    Object.assign(this, { dir, secrets, port, turnUrlHost, turnPort, origins, child: null });
  }

  async start({ stun = false, turn = [], ttlSeconds = 3600, env = {} } = {}) {
    await this.stop();
    const out = fs.openSync(path.join(this.dir, 'lab-backend.log'), 'a');
    this.child = spawn(process.execPath, ['dist/main.js'], {
      cwd: this.dir,
      stdio: ['ignore', out, out],
      env: {
        ...process.env,
        DATABASE_URL: this.secrets.DATABASE_URL,
        JWT_SECRET_KEY: this.secrets.JWT_SECRET_KEY,
        DEVICE_JWT_SECRET: this.secrets.DEVICE_JWT_SECRET,
        TURN_AUTH_SECRET: this.secrets.TURN_AUTH_SECRET,
        CORS_ORIGINS: this.origins.join(','),
        SOCKET_IO_CORS_ORIGINS: this.origins.join(','),
        PORT: String(this.port),
        ICE_STUN_URLS: stun ? `stun:${this.turnUrlHost}:${this.turnPort}` : '',
        TURN_ENABLED: String(turn.length > 0),
        ICE_TURN_URLS: turn
          .map((transport) => `turn:${this.turnUrlHost}:${this.turnPort}?transport=${transport}`)
          .join(','),
        TURN_CREDENTIAL_TTL_SECONDS: String(ttlSeconds),
        ...env,
      },
    });
    fs.closeSync(out);
    for (let i = 0; i < 200; i++) {
      if (await portOpen(this.port)) return;
      if (this.child.exitCode !== null) break;
      await sleep(150);
    }
    throw new Error('the isolated backend did not start: see lab-backend.log');
  }

  async stop() {
    const child = this.child;
    this.child = null;
    if (!child || child.exitCode !== null) return;
    await new Promise((resolve) => { child.once('exit', resolve); child.kill(); });
  }
}

const ICE_PATH = /^\/remote-sessions\/([^/?]+)\/ice-config$/;

/// The console's only way to the backend. Everything passes untouched but what a
/// scenario asks for, on the technician's ice-config:
///
///   onRequest(fn)   before the backend sees the next one: await fn()
///   onAnswer(fn)    the backend answered it, the console does not know yet
///   failNext(n, s)  the next n are answered s without reaching the backend
///   rewrite         (body) => body, on every 200. The backend always sends
///                   `iceTransportPolicy: all`; `relay` here makes the console
///                   use its relay through its own production code
class Gate {
  constructor({ upstreamPort = 3200, port = 3201 } = {}) {
    Object.assign(this, { upstreamPort, port });
    this.ice = [];
    this.secrets = new Set();
    this.links = new Set();
    this.downstream = new Set();
    this.reset();
    this.server = http.createServer((request, response) => this.#http(request, response));
    this.server.on('connection', (socket) => {
      if (this.isCut) { socket.destroy(); return; }
      this.links.add(socket);
      socket.on('close', () => this.links.delete(socket)).on('error', () => {});
    });
    this.server.on('upgrade', (request, socket, head) => this.#upgrade(request, socket, head));
  }

  reset() {
    this.isCut = false;
    this.rewrite = null;
    this.before = null;
    this.after = null;
    this.failures = 0;
    this.failStatus = 503;
    this.freeze(false);
  }

  listen() { return new Promise((resolve) => this.server.listen(this.port, '127.0.0.1', resolve)); }

  close() { for (const link of this.links) link.destroy(); this.server.close(); }

  onRequest(fn) { this.before = fn; }

  onAnswer(fn) { this.after = fn; }

  failNext(n, status = 503) { this.failures = n; this.failStatus = status; }

  async cut(ms) {
    this.isCut = true;
    for (const link of this.links) link.destroy();
    await sleep(ms);
    this.isCut = false;
  }

  /// Holds what the backend says over Socket.IO, so that the console learns of
  /// something over REST first. Shorter than a heartbeat, or the socket goes.
  freeze(isFrozen) {
    this.isFrozen = isFrozen;
    for (const socket of this.downstream ?? []) {
      if (isFrozen) socket.pause(); else socket.resume();
    }
  }

  #note(status, buffer) {
    const entry = { at: Date.now(), status };
    try {
      const json = JSON.parse(buffer);
      if (Array.isArray(json.iceServers)) {
        const urls = json.iceServers.flatMap((server) => server.urls);
        entry.stun = urls.filter((url) => /^stuns?:/.test(url)).length;
        entry.turn = urls.filter((url) => /^turns?:/.test(url))
          .map((url) => (url.startsWith('turns:') ? 'tls' : /transport=tcp$/.test(url) ? 'tcp' : 'udp'));
        entry.policy = json.iceTransportPolicy;
        entry.ttlSeconds = json.ttlSeconds;
        for (const { username, credential } of json.iceServers) {
          if (username) { this.secrets.add(username); this.secrets.add(credential); entry.user = username; }
        }
      } else if (json.code) entry.code = json.code;
    } catch { entry.body = 'unparsed'; }
    this.ice.push(entry);
    return entry;
  }

  async #http(request, response) {
    const route = request.url.split('?')[0];
    const isIce = request.method === 'GET' && ICE_PATH.test(route);
    if (isIce && this.failures > 0) {
      this.failures--;
      const body = JSON.stringify({ statusCode: this.failStatus, message: 'synthesised by the lab' });
      response.writeHead(this.failStatus, { 'content-type': 'application/json', ...cors(request) }).end(body);
      this.ice.push({ at: Date.now(), status: this.failStatus, synthesised: true });
      return;
    }
    if (isIce && this.before) { const fn = this.before; this.before = null; await fn(); }
    const upstream = http.request({
      host: '127.0.0.1', port: this.upstreamPort, path: request.url, method: request.method, headers: request.headers,
    }, (answer) => {
      if (!isIce) { response.writeHead(answer.statusCode, answer.headers); answer.pipe(response); return; }
      const chunks = [];
      answer.on('data', (chunk) => chunks.push(chunk));
      answer.on('end', async () => {
        let body = Buffer.concat(chunks);
        const isOk = answer.statusCode === 200;
        this.#note(answer.statusCode, body);
        if (this.after) { const fn = this.after; this.after = null; await fn(); }
        if (isOk && this.rewrite) {
          const changed = this.rewrite(JSON.parse(body));
          for (const server of changed.iceServers) if (server.credential) this.secrets.add(server.credential);
          body = Buffer.from(JSON.stringify(changed));
        }
        if (response.destroyed) return;
        response.writeHead(answer.statusCode, { ...answer.headers, 'content-length': body.length }).end(body);
      });
    });
    upstream.on('error', () => { if (!response.headersSent) response.writeHead(502, cors(request)); response.end(); });
    request.pipe(upstream);
  }

  #upgrade(request, socket, head) {
    const upstream = net.connect(this.upstreamPort, '127.0.0.1', () => {
      const headers = [];
      for (let i = 0; i < request.rawHeaders.length; i += 2) {
        headers.push(`${request.rawHeaders[i]}: ${request.rawHeaders[i + 1]}`);
      }
      upstream.write(`${request.method} ${request.url} HTTP/1.1\r\n${headers.join('\r\n')}\r\n\r\n`);
      if (head.length) upstream.write(head);
      socket.pipe(upstream);
      upstream.on('data', (data) => socket.write(data));
      this.downstream.add(upstream);
      if (this.isFrozen) upstream.pause();
    });
    const end = () => { socket.destroy(); upstream.destroy(); this.downstream.delete(upstream); };
    for (const side of [socket, upstream]) side.on('error', end).on('close', end);
  }
}

const cors = (request) => ({
  'access-control-allow-origin': request.headers.origin ?? '*',
  'access-control-allow-credentials': 'true',
});

/// The address clients are given for TURN: it carries their packets, untouched,
/// to a coturn that only this machine sees, and counts them. Only the client
/// side of TURN goes through here: the relayed addresses stay on coturn.
class Turn {
  constructor({ bind, port = 3478, upstream }) {
    Object.assign(this, { bind, port, upstream, isBlocked: false });
    this.count = { udp: { clients: 0, up: 0, down: 0 }, tcp: { clients: 0, up: 0, down: 0 } };
    this.streams = new Set();
    this.clients = new Map();
  }

  async listen() {
    this.udp = dgram.createSocket('udp4');
    this.udp.on('message', (message, from) => {
      if (this.isBlocked) return;
      const key = `${from.address}:${from.port}`;
      let back = this.clients.get(key);
      if (!back) {
        back = dgram.createSocket('udp4');
        this.clients.set(key, back);
        this.count.udp.clients++;
        back.on('message', (answer) => {
          if (this.isBlocked) return;
          this.count.udp.down += answer.length;
          this.udp.send(answer, from.port, from.address);
        });
        back.on('error', () => {});
      }
      this.count.udp.up += message.length;
      back.send(message, this.port, this.upstream);
    });
    this.udp.on('error', () => {});
    await new Promise((resolve) => this.udp.bind(this.port, this.bind, resolve));
    this.tcp = net.createServer((client) => {
      if (this.isBlocked) { client.destroy(); return; }
      this.count.tcp.clients++;
      const back = net.connect(this.port, this.upstream);
      client.setNoDelay(true);
      back.setNoDelay(true);
      client.on('data', (data) => { this.count.tcp.up += data.length; });
      back.on('data', (data) => { this.count.tcp.down += data.length; });
      client.pipe(back).pipe(client);
      const end = () => { client.destroy(); back.destroy(); this.streams.delete(client); };
      this.streams.add(client);
      for (const side of [client, back]) side.on('error', end).on('close', end);
    });
    await new Promise((resolve) => this.tcp.listen(this.port, this.bind, resolve));
  }

  /// A TURN server that stopped answering, for UDP and for TCP.
  block(isBlocked) {
    this.isBlocked = isBlocked;
    if (isBlocked) for (const stream of this.streams) stream.destroy();
  }

  bytes() { return structuredClone(this.count); }

  close() {
    for (const stream of this.streams) stream.destroy();
    for (const back of this.clients.values()) back.close();
    this.tcp.close();
    this.udp.close();
  }
}

module.exports = { Backend, Gate, Turn, sleep };
