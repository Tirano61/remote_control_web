'use strict';

// Administrative deletion of devices and accounts, in real Chrome, against an
// ISOLATED backend and a simulated tablet. See README.md.
//
//   node tool/admin_deletion/scenarios.js --admin <json file> \
//        --web-root <flutter build web output> --socket-io <socket.io.min.js> \
//        --out <dir> [--only A,B] [--widths 1440,420]
//
// Every identity has a browser context of its own, except where the subject is
// two tabs of the same profile (O). Nothing here prints a password or a token.

const { account, args, assist, call, check, ctx, must, open, readyDevice, run, sleep, tablet, until } = require('../device_administration/lab.js');

const NAME = `DEL ${Date.now().toString(36)}${process.pid}`;
const tag = NAME.slice(4);
const root = () => ({ token: ctx.root.token });
const DEVICE_ROUTE = /^\/devices\/[^/]+$/;
const USER_ROUTE = /^\/auth\/users\/[^/]+$/;
const DELETE_DEVICE = 'ELIMINAR DISPOSITIVO';
const DELETE_USER = 'ELIMINAR USUARIO';
const LOGIN = 'INICIAR SESIÓN';

// --- the console -------------------------------------------------------------

/// The console of `who`, at a size where the tables are tables.
async function administrator(prefix, who = ctx.admin, options) {
  const c = await open(who.token, prefix, options);
  await c.resize(1440, 1000);
  watchDeletes(c);
  return c;
}

/// The status of every DELETE the page made, by request: not of its CORS
/// preflight, which is answered `204` too.
function watchDeletes(c) {
  if (c.deletes) return;
  c.deletes = [];
  const ids = new Map();
  c.page.on('Network.requestWillBeSent', ({ requestId, request }) => {
    if (request.method !== 'DELETE') return;
    const entry = { path: new URL(request.url).pathname, status: null };
    ids.set(requestId, entry);
    c.deletes.push(entry);
  });
  c.page.on('Network.responseReceived', ({ requestId, response }) => {
    const entry = ids.get(requestId);
    if (entry) entry.status = response.status;
  });
  c.page.on('Network.loadingFailed', ({ requestId }) => {
    const entry = ids.get(requestId);
    if (entry && entry.status === null) entry.status = 'failed';
  });
}

const deletesOf = (c, path) => c.deletes.filter((d) => d.path === path);
const reads = (c, what) => c.requests.filter((r) => r === what).length;

/// The devices tab, narrowed to `device`, and its ELIMINAR DISPOSITIVO.
async function openDeviceDeletion(c, device) {
  if (!(await c.screen()).includes('NUEVO DISPOSITIVO')) await c.administration();
  const screen = await c.screen();
  // Already narrowed to it: after a dialog the field is not offered to the page
  // again until it is focused (see c.type in lab.js).
  if (!(screen.includes('Mostrando 1 de') && screen.includes(device.publicId))) {
    try {
      await c.searchDevice(device.publicId);
    } catch {
      await c.page.send('Page.reload');
      await c.sees('DISPOSITIVOS', 30000);
      await c.administration();
      await c.searchDevice(device.publicId);
    }
  }
  await c.sees(device.name);
  await c.tap('ACCIONES');
  await sleep(300);
  await c.tap(DELETE_DEVICE);
  await c.sees('¿Eliminar el dispositivo?');
}

/// The users tab, looking for `user`, and its ELIMINAR USUARIO.
async function users(c, who = ctx.admin) {
  if (!(await c.screen()).includes('Cuentas de técnicos y administradores')) {
    await c.administration();
    await c.tap('Usuarios');
  }
  await c.sees('Cuentas de técnicos y administradores');
  if ((await c.owner()) !== who.id) throw new Error('the console belongs to somebody else');
}

async function search(c, text, who = ctx.admin) {
  for (let attempt = 0; attempt < 3; attempt++) {
    if (await c.find('Borrar búsqueda')) { await c.tap('Borrar búsqueda'); await sleep(700); }
    const asked = c.queries.length;
    await c.type('Buscar por nombre o correo', text);
    await sleep(1200);
    if (c.queries.slice(asked).some((query) => query.includes('search='))) return;
    await c.page.send('Page.reload');
    await sleep(500);
    await c.sees('DISPOSITIVOS', 30000);
    await users(c, who);
  }
  throw new Error(`never searched: ${text}`);
}

async function openUserDeletion(c, user, who = ctx.admin) {
  await users(c, who);
  await search(c, user.email, who);
  await c.sees(user.fullName);
  await c.tap(DELETE_USER);
  await c.sees('¿Eliminar la cuenta?');
  if (!(await c.screen()).includes(user.email)) throw new Error('the dialog is about somebody else');
}

/// Intercepts the next DELETE of `c` whose path matches `route`.
///
/// At the `Request` stage it has not reached the backend; at the `Response`
/// stage the backend already answered, and what the page gets is decided here.
async function interceptDelete(c, stage, route) {
  let paused;
  const arrived = new Promise((resolve) => { paused = resolve; });
  const listener = ({ requestId, request }) => {
    if (request.method === 'DELETE' && route.test(new URL(request.url).pathname)) paused({ requestId });
    else c.page.send('Fetch.continueRequest', { requestId }).catch(() => {});
  };
  c.page.on('Fetch.requestPaused', listener);
  await c.page.send('Fetch.enable', { patterns: [{ urlPattern: '*127.0.0.1:3200/*', requestStage: stage }] });
  const done = async () => { await c.page.send('Fetch.disable'); };
  return {
    arrived,
    release: async () => { const { requestId } = await arrived; await c.page.send('Fetch.continueRequest', { requestId }); await done(); },
    lose: async () => { const { requestId } = await arrived; await c.page.send('Fetch.failRequest', { requestId, errorReason: 'ConnectionReset' }); await done(); },
    answer: async (responseCode, body) => {
      const { requestId } = await arrived;
      await c.page.send('Fetch.fulfillRequest', {
        requestId, responseCode,
        responseHeaders: [{ name: 'content-type', value: 'application/json' }, { name: 'access-control-allow-origin', value: 'http://127.0.0.1:5173' }],
        body: Buffer.from(JSON.stringify(body)).toString('base64'),
      });
      await done();
    },
  };
}

/// POST /auth/login, waiting when the backend says so. Only the status.
async function loginStatus(email, password) {
  for (;;) {
    const { status, data } = await call('POST', '/auth/login', { body: { email, password } });
    if (status !== 429) {
      if (data?.token) ctx.secrets.push(data.token);
      return status;
    }
    await sleep(data.retryAfterSeconds * 1000);
  }
}

async function onlyLogin(c, ...hidden) {
  await c.sees(LOGIN, 15000);
  const text = await c.screen();
  return hidden.every((what) => !text.includes(what));
}

const device = async (suffix) => must('POST', '/devices', { ...root(), body: { name: `${NAME} ${suffix}` } });
const listed = async (id) => (await must('GET', '/devices', root())).some((d) => d.id === id);
const accountListed = async (email) => (await must('GET', `/auth/users?search=${encodeURIComponent(email)}&limit=100`, root())).items.length > 0;

// --- the scenarios ------------------------------------------------------------

const scenarios = {
  async A(r) {
    r.title = 'who has it: an admin, never on the own account; a technician, nowhere';
    const target = await device('A');
    const c = await administrator('A');
    await c.administration();
    await c.searchDevice(target.publicId);
    await c.tap('ACCIONES');
    await sleep(300);
    const menu = await c.screen();
    check(r, 'the menu has ELIMINAR DISPOSITIVO and keeps the other actions', [DELETE_DEVICE, 'EDITAR DATOS', 'DESHABILITAR', 'GENERAR CÓDIGO DE ACTIVACIÓN'].every((x) => menu.includes(x)));
    await c.shot('menu');
    await c.page.send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Escape', code: 'Escape', windowsVirtualKeyCode: 27 });
    await c.page.send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Escape', code: 'Escape', windowsVirtualKeyCode: 27 });
    await sleep(400);
    await users(c);
    await search(c, ctx.admin.email);
    await c.sees(ctx.admin.fullName);
    const own = await c.screen();
    check(r, 'the own account: "Tu cuenta" and no ELIMINAR USUARIO', own.includes('Tu cuenta') && !own.includes(DELETE_USER));
    const self = await call('DELETE', `/auth/users/${ctx.admin.id}`, { token: ctx.admin.token });
    check(r, 'asked anyway, the backend answers 409 USER_SELF_DELETION', self.status === 409 && self.data?.code === 'USER_SELF_DELETION', `${self.status} ${self.data?.code}`);

    const tech = await account(`Técnico A ${tag}`, 'tecnico');
    const t = await open(tech.token, 'A-tech');
    const text = await t.screen();
    check(r, 'a technician: no administration, no deletion', !/ADMINISTRACI/i.test(text) && !text.includes(DELETE_DEVICE) && !text.includes(DELETE_USER));
    const byTech = [
      await call('DELETE', `/devices/${target.id}`, { token: tech.token }),
      await call('DELETE', `/auth/users/${ctx.admin.id}`, { token: tech.token }),
    ];
    check(r, 'the backend answers 403 to a technician, for both', byTech.every((x) => x.status === 403), byTech.map((x) => x.status).join(','));
    check(r, 'and nothing was deleted', await listed(target.id) && await accountListed(ctx.admin.email));
    check(r, 'no DELETE left the console', c.deletes.length === 0);
    await t.page.close();
    await c.page.close();
  },

  async B(r) {
    r.title = 'a device never enrolled: confirmation, cancel, delete';
    const target = await device('B');
    const c = await administrator('B');
    await openDeviceDeletion(c, target);
    const dialog = await c.screen();
    check(r, 'it shows the name and the identifier', dialog.includes(target.name) && dialog.includes(`Identificador: ${target.publicId}`));
    check(r, 'and what the backend does', ['Es definitivo', 'La tablet se desconecta en el momento', 'Sus solicitudes de asistencia abiertas se cancelan', 'Su historial se conserva', 'DESHABILITAR', 'RE-ENROLAR'].every((x) => dialog.includes(x)));
    await c.shot('dialog');
    await c.tap('CANCELAR');
    await c.gone('¿Eliminar el dispositivo?');
    check(r, 'CANCELAR sends nothing', c.deletes.length === 0 && await listed(target.id));

    await openDeviceDeletion(c, target);
    const before = reads(c, 'GET /devices');
    await c.tap(DELETE_DEVICE);
    await c.sees(`Se eliminó ${target.name} (${target.publicId}).`);
    await c.shot('deleted');
    const sent = deletesOf(c, `/devices/${target.id}`);
    check(r, 'one DELETE, answered 204', sent.length === 1 && sent[0].status === 204, JSON.stringify(sent.map((d) => d.status)));
    check(r, 'the list is read again', reads(c, 'GET /devices') > before);
    await c.sees('Ningún dispositivo coincide');
    // The notice names it for a few seconds; no row is left.
    check(r, 'and it is not in it', !(await c.screen()).includes('VER FICHA'));
    const gone = await call('GET', `/devices/${target.id}`, root());
    check(r, 'GET /devices does not list it; its id answers 404 DEVICE_NOT_FOUND', !(await listed(target.id)) && gone.status === 404 && gone.data?.code === 'DEVICE_NOT_FOUND', `${gone.status} ${gone.data?.code}`);
    await c.page.close();
  },

  async C(r) {
    r.title = 'an enrolled tablet, online, asking for help';
    await ctx.startTablet();
    const target = await readyDevice(`${NAME} C`);
    const request = await must('POST', '/support-requests', { token: target.token });
    const c = await administrator('C');
    await c.sees(target.name);
    await openDeviceDeletion(c, target);
    await c.tap(DELETE_DEVICE);
    await c.sees(`Se eliminó ${target.name}`);
    await until('the tablet disconnected', async () => !(await tablet.socketOpen()), 10000);
    check(r, 'the tablet is disconnected', true);
    const login = await tablet.login(target.credential);
    check(r, 'its credential is refused for good: 401 DEVICE_CREDENTIAL_REJECTED', login.status === 401 && login.data?.code === 'DEVICE_CREDENTIAL_REJECTED', `${login.status} ${login.data?.code}`);
    const requests = await must('GET', '/support-requests', root());
    const after = requests.find((x) => x.id === request.id);
    check(r, 'its open request was cancelled, and is still listed', after?.status === 'CANCELLED', after?.status);
    await c.tap('Panel', 'PANEL');
    // The notice that names it lasts four seconds.
    await c.gone(`Se eliminó ${target.name}`, 10000);
    const panel = await c.screen();
    check(r, 'the panel shows neither the device nor a pending request', !panel.includes(target.name) && panel.includes('No hay solicitudes esperando un técnico'));
    await c.shot('panel');
    await c.page.close();
  },

  async D(r) {
    r.title = 'an assistance in progress: own (blocked), another technician\'s (409)';
    await ctx.startTablet();
    // The own one: the administrator assists, with video.
    const own = await readyDevice(`${NAME} D1`);
    const c = await administrator('D');
    const sessionId = await assist(c, own, ctx.admin.token);
    await c.administration();
    await openDeviceDeletion(c, own);
    const blocked = await c.screen();
    check(r, 'own assistance: the reason is shown', blocked.includes('Tienes una asistencia en curso con este dispositivo'));
    const enabled = await c.page.eval(`(() => { let out = null; const walk = (r) => { for (const n of r.querySelectorAll('flt-semantics')) { if ((n.getAttribute('aria-label') ?? n.textContent).includes(${JSON.stringify(DELETE_DEVICE)}) && n.getAttribute('role') === 'button') out = n.getAttribute('aria-disabled') !== 'true'; if (n.shadowRoot) walk(n.shadowRoot); } }; walk(document); return out; })()`);
    check(r, 'and ELIMINAR DISPOSITIVO is disabled', enabled === false, String(enabled));
    await c.tap(DELETE_DEVICE).catch(() => {});
    await sleep(800);
    check(r, 'nothing is sent', c.deletes.length === 0);
    check(r, 'the assistance goes on, with video', (await c.page.eval('__frames()')) > 0);
    await c.shot('own-assistance');
    // The tablet ends it: the console is told (remote-session:closed).
    await must('POST', `/device/remote-sessions/${sessionId}/close`, { token: own.token });
    await c.gone('Tienes una asistencia en curso con este dispositivo', 15000);
    check(r, 'once it ends, the dialog lets it be deleted', true);
    await c.tap(DELETE_DEVICE);
    await c.sees(`Se eliminó ${own.name}`);
    check(r, 'and it is', !(await listed(own.id)));

    // Another technician's: the console cannot see it; the backend says 409.
    const tech = await account(`Técnico D ${tag}`, 'tecnico');
    const other = await readyDevice(`${NAME} D2`);
    const request = await must('POST', '/support-requests', { token: other.token });
    await must('POST', `/support-requests/${request.id}/assign`, { token: tech.token });
    await must('POST', `/support-requests/${request.id}/accept`, { token: other.token });
    const session = await must('POST', '/remote-sessions', { token: tech.token, body: { supportRequestId: request.id } });
    await c.page.send('Page.reload');
    await c.sees('DISPOSITIVOS', 30000);
    await openDeviceDeletion(c, other);
    check(r, 'another technician\'s request is mentioned', (await c.screen()).includes('Otro técnico tiene una solicitud de este dispositivo'));
    await c.tap(DELETE_DEVICE);
    await c.sees('asistencia remota en curso');
    await c.shot('409');
    const refused = deletesOf(c, `/devices/${other.id}`);
    check(r, '409 DEVICE_ACTIVE_ASSISTANCE, the reason on screen', refused.length === 1 && refused[0].status === 409, JSON.stringify(refused));
    check(r, 'nothing was deleted, the assistance is still there', await listed(other.id) && (await must('GET', `/remote-sessions/${session.id}`, { token: tech.token })).status === 'CONNECTING');
    await must('POST', `/remote-sessions/${session.id}/close`, { token: tech.token });
    await c.tap(DELETE_DEVICE);
    await c.sees(`Se eliminó ${other.name}`);
    check(r, 'repeated once it ended: deleted', !(await listed(other.id)));
    await c.page.close();
  },

  async E(r) {
    r.title = 'two administrators delete the same device';
    const target = await device('E');
    const c = await administrator('E');
    await openDeviceDeletion(c, target);
    const first = await call('DELETE', `/devices/${target.id}`, root());
    await c.tap(DELETE_DEVICE);
    await c.sees('otro administrador pudo haberlo eliminado');
    await c.shot('404');
    const text = await c.screen();
    check(r, 'the other one got 204; this one 404, said, the list read again', first.status === 204 && deletesOf(c, `/devices/${target.id}`)[0]?.status === 404 && text.includes('El listado se actualizó.'));
    check(r, 'nothing to repeat', !text.includes(DELETE_DEVICE) || !(await c.find(DELETE_DEVICE)));
    await c.tap('CERRAR');
    await c.sees('Ningún dispositivo coincide');
    await c.page.close();
  },

  async F(r) {
    r.title = 'the answer is lost after the backend applied it';
    const target = await device('F');
    const c = await administrator('F');
    await openDeviceDeletion(c, target);
    const before = reads(c, 'GET /devices');
    const held = await interceptDelete(c, 'Response', DEVICE_ROUTE);
    await c.tap(DELETE_DEVICE);
    await held.lose();
    await c.sees('ya no figura en el listado: quedó eliminado', 20000);
    await c.shot('lost-applied');
    check(r, 'one DELETE, never sent again', deletesOf(c, `/devices/${target.id}`).length === 1);
    check(r, 'the list was read to find out', reads(c, 'GET /devices') > before);
    check(r, 'and it was deleted', !(await listed(target.id)));
    await c.page.close();
  },

  async G(r) {
    r.title = 'the answer is lost before it reached the backend';
    const target = await device('G');
    const c = await administrator('G');
    await openDeviceDeletion(c, target);
    const held = await interceptDelete(c, 'Request', DEVICE_ROUTE);
    await c.tap(DELETE_DEVICE);
    await held.lose();
    await c.sees('Sigue en el listado, así que no se eliminó', 20000);
    await c.shot('still-listed');
    check(r, 'nothing was sent again by itself', deletesOf(c, `/devices/${target.id}`).length === 1);
    check(r, 'it is still there', await listed(target.id));
    await c.tap(DELETE_DEVICE);
    await c.sees(`Se eliminó ${target.name}`);
    const sent = deletesOf(c, `/devices/${target.id}`);
    check(r, 'tried again by the user: 204', sent.length === 2 && sent[1].status === 204, JSON.stringify(sent));
    await c.page.close();
  },

  async H(r) {
    r.title = '500 DEVICE_REVOCATION_INCOMPLETE (applied, answer replaced): REPETIR';
    await ctx.startTablet();
    const target = await readyDevice(`${NAME} H`);
    const c = await administrator('H');
    await openDeviceDeletion(c, target);
    const held = await interceptDelete(c, 'Response', DEVICE_ROUTE);
    await c.tap(DELETE_DEVICE);
    await held.answer(500, { statusCode: 500, code: 'DEVICE_REVOCATION_INCOMPLETE', message: 'x', error: 'Internal Server Error' });
    await c.sees('quedó eliminado, pero el servidor no terminó de desconectar la tablet');
    await c.shot('incomplete');
    check(r, 'REPETIR ELIMINACIÓN is offered; it was not sent again by itself', (await c.screen()).includes('REPETIR ELIMINACIÓN') && deletesOf(c, `/devices/${target.id}`).length === 1);
    await c.tap('REPETIR ELIMINACIÓN');
    await c.sees(`Se eliminó ${target.name}`);
    const sent = deletesOf(c, `/devices/${target.id}`);
    check(r, 'the repetition answers 404, which ends it', sent.length === 2 && sent[1].status === 404, JSON.stringify(sent));
    check(r, 'deleted, the tablet refused', !(await listed(target.id)) && (await tablet.login(target.credential)).status === 401);
    await c.page.close();
  },

  async I(r) {
    r.title = 'a 429 of something in between: nothing applied, nothing read';
    const target = await device('I');
    const c = await administrator('I');
    await openDeviceDeletion(c, target);
    const before = reads(c, 'GET /devices');
    const held = await interceptDelete(c, 'Request', DEVICE_ROUTE);
    await c.tap(DELETE_DEVICE);
    await held.answer(429, { statusCode: 429, message: 'Too Many Requests' });
    await c.sees('demasiadas solicitudes');
    await c.shot('429');
    await sleep(1000);
    check(r, 'said; the list is not read again', reads(c, 'GET /devices') === before);
    check(r, 'and it was not deleted', await listed(target.id));
    await c.tap('CERRAR');
    await c.page.close();
  },

  async J(r) {
    r.title = 'a technician who is signed in';
    const tech = await account(`Técnica J ${tag}`, 'tecnico');
    const t = await open(tech.token, 'J-tech');
    const c = await administrator('J');
    await openUserDeletion(c, tech);
    const dialog = await c.screen();
    check(r, 'name, email, and that it loses the access for good', dialog.includes(tech.fullName) && dialog.includes(tech.email) && dialog.includes('Pierde el acceso para siempre'));
    await c.shot('dialog');
    await c.tap(DELETE_USER);
    await c.sees(`Se eliminó la cuenta de ${tech.fullName} (${tech.email}).`);
    await c.shot('deleted');
    const sent = deletesOf(c, `/auth/users/${tech.id}`);
    check(r, 'one DELETE, 204', sent.length === 1 && sent[0].status === 204, JSON.stringify(sent));
    check(r, 'the administrator is still signed in, as themselves', (await c.owner()) === ctx.admin.id);
    check(r, 'the technician\'s console goes to the login page by itself', await onlyLogin(t, 'DISPOSITIVOS'));
    await t.shot('signed-out');
    check(r, 'its password is refused', (await loginStatus(tech.email, tech.password)) === 401);
    check(r, 'it is not listed any more', !(await accountListed(tech.email)));
    const again = await call('POST', '/auth/register', { ...root(), body: { email: tech.email, password: tech.password, fullName: `Nueva ${tag}`, roles: ['tecnico'] } });
    check(r, 'its email is free: a new account, another id', again.status === 201 && again.data?.id !== tech.id, `${again.status}`);
    await t.page.close();
    await c.page.close();
  },

  async K(r) {
    r.title = 'another administrator';
    const other = await account(`Admin K ${tag}`, 'admin');
    const o = await open(other.token, 'K-other');
    const c = await administrator('K');
    await openUserDeletion(c, other);
    check(r, 'it says it is an administrator', (await c.screen()).includes('Es una cuenta de administrador'));
    await c.tap(DELETE_USER);
    await c.sees(`Se eliminó la cuenta de ${other.fullName}`);
    check(r, 'the other administrator is signed out', await onlyLogin(o, 'ADMINISTRACIÓN'));
    check(r, 'and cannot sign in', (await loginStatus(other.email, other.password)) === 401);
    await o.page.close();
    await c.page.close();
  },

  async L(r) {
    r.title = 'a technician during an assistance';
    await ctx.startTablet();
    const tech = await account(`Técnica L ${tag}`, 'tecnico');
    const t = await open(tech.token, 'L-tech');
    const target = await readyDevice(`${NAME} L`);
    const id = await assist(t, target, tech.token);
    const c = await administrator('L');
    await openUserDeletion(c, tech);
    await c.tap(DELETE_USER);
    await c.sees(`Se eliminó la cuenta de ${tech.fullName}`);
    const session = (await must('GET', `/remote-sessions/history?status=CLOSED&deviceId=${target.id}`, root())).items.find((s) => s.id === id);
    check(r, 'the backend ended it (SYSTEM)', session?.endedBy === 'SYSTEM', `${session?.status}/${session?.endedBy}`);
    check(r, 'the history keeps it, with the technician\'s name', session?.technician?.name === tech.fullName);
    check(r, 'the technician is signed out', await onlyLogin(t, 'Conexión remota establecida'));
    await until('peers closed', () => t.page.eval(`__peers.every((p) => p.connectionState === 'closed')`), 10000);
    check(r, 'the peer connection is released', true);
    check(r, 'the tablet stays online', await tablet.socketOpen() && (await must('GET', `/devices/${target.id}`, root())).isOnline);
    await t.page.close();
    await c.page.close();
  },

  async M(r) {
    r.title = 'two administrators delete each other';
    const a = await account(`Admin M1 ${tag}`, 'admin');
    const b = await account(`Admin M2 ${tag}`, 'admin');
    const c = await administrator('M', a);
    await openUserDeletion(c, b, a);
    const first = await call('DELETE', `/auth/users/${a.id}`, { token: b.token });
    await c.tap(DELETE_USER);
    check(r, 'the first one wins (204); this console gets 401 and goes to the login page', first.status === 204 && await onlyLogin(c, '¿Eliminar la cuenta?'));
    await c.shot('login');
    // The backend closed this console's sockets when it deleted the account:
    // the session may end before the DELETE leaves (nothing sent) or after (401).
    const own = deletesOf(c, `/auth/users/${b.id}`);
    check(r, 'its DELETE was refused (401), or never left: the session ended first', own.length === 0 || (own.length === 1 && own[0].status === 401), own.length === 0 ? 'not sent' : own.map((d) => d.status).join(','));
    check(r, 'an active administrator remains', await accountListed(b.email) && (await loginStatus(b.email, b.password)) === 200);
    await c.page.close();
  },

  async N(r) {
    r.title = 'an account: the answer is lost after the backend applied it';
    const tech = await account(`Técnica N ${tag}`, 'tecnico');
    const c = await administrator('N');
    await openUserDeletion(c, tech);
    const held = await interceptDelete(c, 'Response', USER_ROUTE);
    await c.tap(DELETE_USER);
    await held.lose();
    await c.sees('ya no figura en el listado: quedó eliminada', 20000);
    await c.shot('lost');
    check(r, 'looked for by its email, one DELETE', c.queries.some((q) => q.includes(`search=${tech.email}`)) && deletesOf(c, `/auth/users/${tech.id}`).length === 1);
    check(r, 'and it was deleted', !(await accountListed(tech.email)));
    await c.page.close();
  },

  async O(r) {
    r.title = 'the session changes under the dialog';
    const admin = await account(`Admin O ${tag}`, 'admin');
    const tech = await account(`Técnico O ${tag}`, 'tecnico');
    const target = await device('O');
    const browser = await ctx.chrome.newContext();
    const a = await administrator('O', admin, { browser });
    const b = await open(null, 'O-other', { browser });

    // Signed out in the other tab with the dialog open.
    await a.front();
    await openDeviceDeletion(a, target);
    await b.front();
    await b.tap('SALIR', 'Cerrar sesión');
    await a.front();
    check(r, 'signed out in another tab: login page, nothing of the dialog', await onlyLogin(a, '¿Eliminar el dispositivo?', target.publicId));
    check(r, 'nothing was sent', a.deletes.length === 0 && await listed(target.id));
    await a.shot('signed-out');

    // Another identity while the DELETE is on its way: held before it reaches
    // the backend, then let go with the token it was sent with.
    await b.front();
    await b.signIn(admin);
    await b.sees('DISPOSITIVOS', 30000);
    watchDeletes(b);
    await b.resize(1440, 1000);
    await openDeviceDeletion(b, target);
    const held = await interceptDelete(b, 'Request', DEVICE_ROUTE);
    await b.tap(DELETE_DEVICE);
    await held.arrived;
    await a.front();
    await a.signIn(tech);
    await a.sees('DISPOSITIVOS', 30000);
    await b.front();
    check(r, 'the tab that asked signed out: another account', await onlyLogin(b, '¿Eliminar el dispositivo?') && /otra cuenta/.test(await b.screen()));
    await held.release();
    await sleep(2500);
    check(r, 'the late answer shows nothing over the login page', await onlyLogin(b, 'Se eliminó') && /otra cuenta/.test(await b.screen()));
    check(r, 'and does not touch the new session', (await b.owner()) === tech.id && !(await a.screen()).includes(LOGIN));
    check(r, 'the deletion itself happened: the backend took it', !(await listed(target.id)));
    await b.shot('late-answer');
    await b.page.close();
    await a.page.close();
  },

  async P(r) {
    r.title = 'layout, names and keyboard';
    const target = await device('P');
    const tech = await account(`Técnica P ${tag}`, 'tecnico');
    const c = await administrator('P');
    const widths = (args.widths ?? '1440,1024,768,420,360').split(',').map(Number);
    const overflows = () => c.printed.filter((l) => /overflowed by/.test(l)).length;
    for (const width of widths) {
      await c.resize(width, 820);
      await openDeviceDeletion(c, target);
      await c.shot(`${width}-device`);
      const text = await c.screen();
      const named = text.includes(DELETE_DEVICE) && text.includes('CANCELAR');
      await c.tap('CANCELAR');
      await c.gone('¿Eliminar el dispositivo?');
      await openUserDeletion(c, tech);
      await c.shot(`${width}-user`);
      const userNamed = (await c.screen()).includes(DELETE_USER);
      await c.tap('CANCELAR');
      await c.gone('¿Eliminar la cuenta?');
      await c.administration();
      const sideways = await c.page.eval('document.documentElement.scrollWidth > innerWidth');
      check(r, `${width} px`, overflows() === 0 && !sideways && named && userNamed, `overflows ${overflows()}, sideways ${sideways}`);
    }
    await c.resize(1440, 1000);
    // The keyboard: CANCELAR first, then the deletion.
    await openDeviceDeletion(c, target);
    const focused = [];
    for (let i = 0; i < 2; i++) {
      await c.page.send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Tab', code: 'Tab', windowsVirtualKeyCode: 9 });
      await c.page.send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Tab', code: 'Tab', windowsVirtualKeyCode: 9 });
      await sleep(400);
      focused.push(await c.page.eval(`(() => { const e = document.activeElement; return e ? (e.getAttribute('aria-label') ?? e.textContent ?? '').trim() : ''; })()`));
    }
    check(r, 'Tab reaches CANCELAR, then ELIMINAR DISPOSITIVO', focused[0].includes('CANCELAR') && focused[1].includes(DELETE_DEVICE), focused.join(' / '));
    await c.tap('CANCELAR');
    check(r, 'nothing was deleted', c.deletes.length === 0 && await listed(target.id));
    await c.page.close();
  },

  async Q(r) {
    r.title = 'AYUDA: Eliminar una balanza';
    const c = await administrator('Q');
    await c.tap('AYUDA', 'Ayuda');
    // Headings are <h*> elements in the page, which c.screen() does not read:
    // the guides of the menu are buttons, and the text of a section is text.
    await c.sees('Eliminar una balanza');
    await c.tap('Eliminar una balanza');
    await c.sees('se registró dos veces');
    const text = await c.screen();
    const headings = await c.page.eval(`[...document.querySelectorAll('h1,h2,h3,h4,h5,h6')].map((h) => h.textContent.trim())`);
    check(r, 'the guide is there, with the choice and the duplicates', ['Eliminar, re-enrolar o deshabilitar', 'Balanzas duplicadas'].every((x) => headings.includes(x)) && text.includes('Decide cuál se queda'), headings.slice(0, 8).join(' / '));
    await c.shot('help');
    check(r, 'reading it asks nothing of the backend about deletions', c.deletes.length === 0);
    await c.page.close();
  },
};

run(scenarios, {
  async prepare() {
    ctx.admin = await account(`Admin Pruebas ${tag}`, 'admin');
    if (ctx.admin.id === ctx.root.id) throw new Error('the identities are not apart');
  },
}).catch((error) => { console.error(error.message); process.exit(1); });

