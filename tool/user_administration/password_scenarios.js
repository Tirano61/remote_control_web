'use strict';

// Administrative password changes (WEB Prompt 43), in real Chrome, against an
// ISOLATED backend and a simulated tablet. See README.md.
//
//   node tool/user_administration/password_scenarios.js --admin <json file> \
//        --web-root <flutter build web output> --socket-io <socket.io.min.js> \
//        --out <dir> [--only A,C] [--widths 1440,420]
//
// The letters are the scenarios of the prompt. Every identity has a browser
// context of its own, except where the subject is two tabs of the same profile
// (C, R, S).
//
// Only L touches the database directly — to take the `admin` role away, which
// the API cannot — and only when LAB_DATABASE_URL and --pg are given. Nothing
// here prints a password or a token.

const { randomBytes, randomUUID } = require('node:crypto');
const { account, args, assist, call, check, ctx, must, open, readyDevice, run, sleep, tablet, until } = require('../device_administration/lab.js');

const NAME = `P43 ${Date.now().toString(36)}${process.pid}`;
const tag = NAME.slice(4);
const root = () => ({ token: ctx.root.token });
const LOGIN = 'INICIAR SESIÓN';
const SUBMIT = 'CAMBIAR CONTRASEÑA';
const PASSWORD_ROUTE = /\/auth\/users\/[^/]+\/password$/;

/// A new password the backend takes: 10 to 50, upper, lower and a digit.
const newPassword = () => {
  const value = `Nn1-${randomBytes(6).toString('hex')}`;
  ctx.secrets.push(value);
  return value;
};

/// The administrator of most scenarios, opened once.
async function administrator() {
  if (ctx.console) return ctx.console;
  ctx.console = await open(ctx.admin.token, 'admin');
  await ctx.console.resize(1440, 1000);
  return ctx.console;
}

/// Opens the users tab and checks who the console really belongs to.
async function users(c, who = ctx.admin) {
  if (!(await c.screen()).includes('USUARIOS')) {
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

/// CAMBIAR CONTRASEÑA of `account`, from the list of `c`, whose user is `who`.
async function openPassword(c, account, who = ctx.admin) {
  await users(c, who);
  await search(c, account.email, who);
  await c.sees(account.fullName);
  await c.tap(SUBMIT);
  await c.sees('Cambiar contraseña');
  await c.sees('Confirmar nueva contraseña');
  if (!(await c.screen()).includes(account.email)) throw new Error('the dialog is about somebody else');
}

/// The fields of the dialog, as the browser has them.
const inputs = (c) => c.page.eval(`(() => { const out = {}; const walk = (r) => { for (const n of r.querySelectorAll('*')) {
  if (n.tagName === 'INPUT') { const label = n.getAttribute('aria-label') ?? ''; if (/contraseña/i.test(label)) out[label] = { type: n.type, length: n.value.length, autocomplete: n.getAttribute('autocomplete') }; }
  if (n.shadowRoot) walk(n.shadowRoot); } }; walk(document); return out; })()`);

/// Types the password twice, and checks that it arrived: see c.type.
async function fill(c, password, confirmation = password) {
  for (let attempt = 0; attempt < 3; attempt++) {
    await c.type('Nueva contraseña', password);
    await c.type('Confirmar nueva contraseña', confirmation);
    const fields = await inputs(c);
    const lengths = Object.entries(fields).map(([label, f]) => [label.startsWith('Confirmar') ? 'confirmation' : 'password', f.length]);
    const got = Object.fromEntries(lengths);
    if (got.password === password.length && got.confirmation === confirmation.length) return;
  }
  throw new Error('the password never reached the fields');
}

const patches = (c) => c.writes.filter((w) => w.what.startsWith('PATCH') && PASSWORD_ROUTE.test(w.what.slice(6)));

/// The HTTP status of each change the page made. Not of its CORS preflight,
/// which is answered `204` too.
function statuses(c) {
  if (c.passwordStatuses) return c.passwordStatuses;
  c.passwordStatuses = [];
  const changes = new Set();
  c.page.on('Network.requestWillBeSent', ({ requestId, request }) => {
    if (request.method === 'PATCH' && PASSWORD_ROUTE.test(new URL(request.url).pathname)) changes.add(requestId);
  });
  c.page.on('Network.responseReceived', ({ requestId, response }) => {
    if (changes.has(requestId)) c.passwordStatuses.push(response.status);
  });
  return c.passwordStatuses;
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

const found = async (email) => (await must('GET', `/auth/users?search=${encodeURIComponent(email)}`, root())).items[0];

/// Intercepts the next change of a password of `c`.
///
/// At the `Request` stage it has not reached the backend; at the `Response` stage
/// the backend already applied it, and what the page gets can be decided here.
async function interceptChange(c, stage) {
  let paused;
  const arrived = new Promise((resolve) => { paused = resolve; });
  const listener = ({ requestId, request }) => {
    if (request.method === 'PATCH' && PASSWORD_ROUTE.test(new URL(request.url).pathname)) paused({ requestId, request });
    else c.page.send('Fetch.continueRequest', { requestId }).catch(() => {});
  };
  c.page.on('Fetch.requestPaused', listener);
  await c.page.send('Fetch.enable', { patterns: [{ urlPattern: '*/password*', requestStage: stage }] });
  const done = async () => { await c.page.send('Fetch.disable'); };
  return {
    arrived,
    release: async (overrides = {}) => { const { requestId } = await arrived; await c.page.send('Fetch.continueRequest', { requestId, ...overrides }); await done(); },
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

/// The login page and nothing else, whatever `hidden` says it must not show.
async function onlyLogin(c, ...hidden) {
  await c.sees(LOGIN, 15000);
  const text = await c.screen();
  return hidden.every((what) => !text.includes(what));
}

/// Neither stored nor printed by any of `consoles`.
async function nowhere(secret, ...consoles) {
  for (const c of consoles) {
    const left = await c.leftovers(secret);
    if (left.stored || left.printed) return false;
  }
  return true;
}

const scenarios = {
  async A(r) {
    r.title = 'an administrator changes the password of a technician';
    const tech = await account(`Técnica A ${tag}`, 'tecnico');
    const t = await open(tech.token, 'A-tech');
    const c = await administrator();
    const answered = statuses(c);
    await openPassword(c, tech);
    const fields = await inputs(c);
    check(r, 'both fields hidden at first', Object.values(fields).length === 2 && Object.values(fields).every((f) => f.type === 'password'), JSON.stringify(Object.values(fields).map((f) => f.type)));
    const text = await c.screen();
    check(r, 'the rules of the backend are shown', ['Entre 10 y 50 caracteres', 'Una mayúscula', 'Una minúscula', 'Un número o un símbolo'].every((x) => text.includes(x)));
    check(r, 'no other password is asked for', !/actual|anterior|tu contraseña de administrador/i.test(text));
    await c.shot('dialog');
    const password = newPassword();
    await fill(c, password);
    await c.tap(SUBMIT);
    await c.sees(`Se cambió la contraseña de ${tech.fullName}`);
    await c.shot('done');
    const sent = patches(c);
    check(r, 'one request, newPassword and nothing else', sent.length === 1 && JSON.stringify(sent[0].body) === JSON.stringify({ newPassword: password }), JSON.stringify(sent.map((w) => Object.keys(w.body ?? {}))));
    check(r, 'I. answered 204', answered.length === 1 && answered[0] === 204, answered.join(','));
    check(r, 'the administrator is still signed in, as themselves', (await c.owner()) === ctx.admin.id && !(await c.screen()).includes(LOGIN));
    check(r, 'the technician\'s console goes to the login page by itself', await onlyLogin(t, 'DISPOSITIVOS'));
    await t.shot('signed-out');
    check(r, 'the previous password is refused', (await loginStatus(tech.email, tech.password)) === 401);
    check(r, 'the new one works', (await loginStatus(tech.email, password)) === 200);
    const after = await found(tech.email);
    check(r, 'nothing else of the account changed', after.isActive && after.roles.join() === 'tecnico' && after.fullName === tech.fullName);
    check(r, 'U. the password is left nowhere', await nowhere(password, c, t));
    await t.page.close();
  },

  async B(r) {
    r.title = 'another administrator';
    const other = await account(`Admin B ${tag}`, 'admin');
    const o = await open(other.token, 'B-other');
    const c = await administrator();
    await openPassword(c, other);
    check(r, 'no warning of the own account', !(await c.screen()).includes('Es tu cuenta'));
    const password = newPassword();
    await fill(c, password);
    await c.tap(SUBMIT);
    await c.sees(`Se cambió la contraseña de ${other.fullName}`);
    check(r, 'the other administrator is signed out everywhere', await onlyLogin(o, 'ADMINISTRACIÓN'));
    check(r, 'the new password works, the previous does not', (await loginStatus(other.email, password)) === 200 && (await loginStatus(other.email, other.password)) === 401);
    check(r, 'this administrator goes on', (await c.owner()) === ctx.admin.id);
    await o.page.close();
  },

  async C(r) {
    r.title = 'the own account';
    const own = await account(`Admin C ${tag}`, 'admin');
    const browser = await ctx.chrome.newContext();
    const c = await open(own.token, 'C', { browser });
    await c.resize(1440, 1000);
    const second = await open(null, 'C-second', { browser });
    await c.front();
    await openPassword(c, own, own);
    check(r, 'warned before', (await c.screen()).includes('Es tu cuenta'));
    await c.shot('warning');
    const password = newPassword();
    await fill(c, password);
    const logins = c.writes.filter((w) => w.what === 'POST /auth/login').length;
    await c.tap(SUBMIT);
    check(r, 'the login page says why', await onlyLogin(c, 'Cambiar contraseña', 'DISPOSITIVOS') && (await c.screen()).includes('Cambiaste tu contraseña'));
    await c.shot('login');
    check(r, 'the session is gone from the browser', (await c.owner()) === null);
    check(r, 'no sign-in is attempted for the user', c.writes.filter((w) => w.what === 'POST /auth/login').length === logins);
    check(r, 'the other tab of the profile is signed out too', await onlyLogin(second, 'DISPOSITIVOS'), ((await second.screen()).match(/(Cambiaste tu contraseña|se cerró en otra pestaña|El servidor cerró tu sesión|dejó de ser válida)/) ?? ['?'])[0]);
    check(r, 'the previous password is refused', (await loginStatus(own.email, own.password)) === 401);
    await c.signIn({ email: own.email, password });
    await c.sees('DISPOSITIVOS', 30000);
    check(r, 'the new one works, from the login page', (await c.owner()) === own.id);
    check(r, 'U. the password is left nowhere', await nowhere(password, c, second));
    await second.page.close();
    await c.page.close();
  },

  async D(r) {
    r.title = 'an inactive account';
    const tech = await account(`Técnica D ${tag}`, 'tecnico');
    await must('PATCH', `/auth/users/${tech.id}`, { ...root(), body: { isActive: false } });
    const c = await administrator();
    await openPassword(c, tech);
    check(r, 'the dialog says it is inactive', (await c.screen()).includes('Cuenta inactiva'));
    const password = newPassword();
    await fill(c, password);
    await c.tap(SUBMIT);
    await c.sees(`Se cambió la contraseña de ${tech.fullName}`);
    check(r, 'it stays inactive', (await found(tech.email)).isActive === false);
    check(r, 'and cannot sign in while it is', (await loginStatus(tech.email, password)) === 401);
    await must('PATCH', `/auth/users/${tech.id}`, { ...root(), body: { isActive: true } });
    check(r, 'reactivated: the new password works, the previous does not', (await loginStatus(tech.email, password)) === 200 && (await loginStatus(tech.email, tech.password)) === 401);
  },

  async E(r) {
    r.title = 'a technician does not have it';
    const tech = await account(`Técnico E ${tag}`, 'tecnico');
    const victim = await account(`Técnica E2 ${tag}`, 'tecnico');
    const t = await open(tech.token, 'E');
    const text = await t.screen();
    check(r, 'no administration and no action', !/ADMINISTRACI/i.test(text) && !text.includes(SUBMIT));
    const refused = await call('PATCH', `/auth/users/${victim.id}/password`, { token: tech.token, body: { newPassword: newPassword() } });
    check(r, 'L. the backend answers 403 to a technician', refused.status === 403, refused.status);
    check(r, 'and nothing changed', (await loginStatus(victim.email, victim.password)) === 200);
    await t.page.close();
  },

  async F(r) {
    r.title = 'F, G, H: invalid, different, cancelled';
    const tech = await account(`Técnica F ${tag}`, 'tecnico');
    const c = await administrator();
    const before = patches(c).length;
    await openPassword(c, tech);
    await fill(c, 'Abcdef123');
    await c.tap(SUBMIT);
    await c.sees('Mínimo 10 caracteres.');
    check(r, 'F. an invalid password is not sent', patches(c).length === before);
    await c.shot('invalid');
    const password = newPassword();
    await fill(c, password, `${password}x`);
    await c.tap(SUBMIT);
    await c.sees('Las contraseñas no coinciden.');
    check(r, 'G. a different confirmation is not sent', patches(c).length === before);
    await c.tap('Mostrar nueva contraseña');
    let fields = Object.entries(await inputs(c));
    check(r, 'each field is shown on its own', fields.find(([l]) => !l.startsWith('Confirmar'))?.[1].type === 'text' && fields.find(([l]) => l.startsWith('Confirmar'))?.[1].type === 'password');
    await c.shot('shown');
    await c.tap('CANCELAR');
    await c.gone('Confirmar nueva contraseña');
    check(r, 'H. cancelled: nothing sent', patches(c).length === before);
    check(r, 'and nothing of it left on the page', !(await c.screen()).includes(password));
    await c.tap(SUBMIT);
    await c.sees('Confirmar nueva contraseña');
    fields = Object.values(await inputs(c));
    check(r, 'opened again: empty and hidden', fields.every((f) => f.length === 0 && f.type === 'password'));
    await c.tap('CANCELAR');
    check(r, 'the account was not touched', (await loginStatus(tech.email, tech.password)) === 200);
  },

  async J(r) {
    r.title = 'a 400 of the backend';
    const tech = await account(`Técnica J ${tag}`, 'tecnico');
    const c = await administrator();
    await openPassword(c, tech);
    const password = newPassword();
    await fill(c, password);
    // What the form would never send, so that the backend is the one refusing.
    const change = await interceptChange(c, 'Request');
    await c.tap(SUBMIT);
    await change.release({ postData: Buffer.from(JSON.stringify({ newPassword: 'short' })).toString('base64') });
    await c.sees('El servidor rechazó la contraseña nueva');
    await c.shot('400');
    check(r, 'said in the dialog, which stays', (await c.screen()).includes('Confirmar nueva contraseña'));
    check(r, 'nothing changed', (await loginStatus(tech.email, tech.password)) === 200);
    await c.tap('CANCELAR');
  },

  async K(r) {
    r.title = 'a 401: the session of the administrator ended meanwhile';
    const admin = await account(`Admin K ${tag}`, 'admin');
    const tech = await account(`Técnica K ${tag}`, 'tecnico');
    const k = await open(admin.token, 'K');
    await k.resize(1440, 1000);
    await openPassword(k, tech, admin);
    const password = newPassword();
    await fill(k, password);
    const change = await interceptChange(k, 'Request');
    const answered = statuses(k);
    await k.tap(SUBMIT);
    await change.arrived;
    // Another administrator gives this one a new password.
    await must('PATCH', `/auth/users/${admin.id}/password`, { ...root(), body: { newPassword: newPassword() } });
    check(r, 'the console goes to the login page, the dialog with it', await onlyLogin(k, 'Confirmar nueva contraseña', password));
    await change.release();
    await sleep(2000);
    check(r, 'the change it had sent is refused with 401', answered.includes(401), answered.join(','));
    check(r, 'and nothing was changed', (await loginStatus(tech.email, tech.password)) === 200);
    check(r, 'still the login page, with nothing stored', await onlyLogin(k, password) && (await k.owner()) === null);
    await k.page.close();
  },

  async L(r) {
    r.title = 'a 403: the account stopped being an administrator';
    if (!process.env.LAB_DATABASE_URL || !args.pg) { check(r, 'LAB_DATABASE_URL and --pg', false, 'not given'); return; }
    const { Client } = require(args.pg);
    const admin = await account(`Admin L ${tag}`, 'admin');
    const tech = await account(`Técnica L ${tag}`, 'tecnico');
    const l = await open(admin.token, 'L');
    await l.resize(1440, 1000);
    await openPassword(l, tech, admin);
    await fill(l, newPassword());
    const answered = statuses(l);
    const db = new Client({ connectionString: process.env.LAB_DATABASE_URL });
    await db.connect();
    await db.query('UPDATE users SET roles = $1 WHERE id = $2', ['{tecnico}', admin.id]);
    await db.end();
    await l.tap(SUBMIT);
    await l.gone('Confirmar nueva contraseña');
    await l.gone('ADMINISTRACIÓN');
    check(r, 'the backend answered 403', answered.includes(403), answered.join(','));
    check(r, 'the administration goes, the session stays', !(await l.screen()).includes(LOGIN) && (await l.owner()) === admin.id);
    await l.shot('demoted');
    check(r, 'nothing changed', (await loginStatus(tech.email, tech.password)) === 200);
    await l.page.close();
  },

  async M(r) {
    r.title = 'a 404: the account does not exist';
    const tech = await account(`Técnica M ${tag}`, 'tecnico');
    const c = await administrator();
    await openPassword(c, tech);
    await fill(c, newPassword());
    const reads = c.queries.filter((q) => q.startsWith('/auth/users')).length;
    const change = await interceptChange(c, 'Request');
    await c.tap(SUBMIT);
    const { request } = await change.arrived;
    await change.release({ url: request.url.replace(tech.id, randomUUID()) });
    await c.sees('La cuenta ya no existe');
    await c.shot('404');
    await sleep(1500);
    check(r, 'the list is read again', c.queries.filter((q) => q.startsWith('/auth/users')).length === reads + 1);
    check(r, 'nothing changed', (await loginStatus(tech.email, tech.password)) === 200);
    await c.tap('CANCELAR');
  },

  async N(r) {
    r.title = 'a 429: too many changes from this address';
    const tech = await account(`Técnica N ${tag}`, 'tecnico');
    const c = await administrator();
    await openPassword(c, tech);
    await fill(c, newPassword());
    const answered = statuses(c);
    const reads = c.queries.filter((q) => q.startsWith('/auth/users')).length;
    // Spends what the address has left with requests that change nothing — a 400
    // counts too — until the backend refuses one. The console runs on the same
    // address, and is used at once: the limit refills (10 a minute).
    let spent = 0;
    while ((await call('PATCH', `/auth/users/${tech.id}/password`, { token: ctx.admin.token, body: { newPassword: 'x' } })).status !== 429) {
      if (++spent > 30) throw new Error('the backend never limited the changes');
    }
    await c.tap(SUBMIT);
    await c.sees(/Espera \d+ (segundos?|minutos?)/);
    await c.shot('429');
    check(r, 'the wait of the backend is told', answered.at(-1) === 429, (await c.screen()).match(/Espera [^.]+/)?.[0]);
    check(r, 'nothing is read again, nor sent again', c.queries.filter((q) => q.startsWith('/auth/users')).length === reads && answered.length === 1);
    check(r, 'nothing changed', (await loginStatus(tech.email, tech.password)) === 200);
    await c.tap('CANCELAR');
  },

  async O(r) {
    r.title = 'a 500 USER_REVOCATION_INCOMPLETE (the answer is replaced; the change is real)';
    const tech = await account(`Técnica O ${tag}`, 'tecnico');
    const c = await administrator();
    await openPassword(c, tech);
    const password = newPassword();
    await fill(c, password);
    const change = await interceptChange(c, 'Response');
    await c.tap(SUBMIT);
    await change.answer(500, { statusCode: 500, code: 'USER_REVOCATION_INCOMPLETE', message: 'Internal server error' });
    await c.sees('quedó guardada');
    await c.shot('incomplete');
    await sleep(3000);
    check(r, 'said: saved, revocation unfinished', /no terminó/.test(await c.screen()));
    check(r, 'not sent again', patches(c).filter((w) => w.body?.newPassword === password).length === 1);
    check(r, 'the password is the new one', (await loginStatus(tech.email, password)) === 200);
    await c.tap('CANCELAR');

    // The same with the own account: its token is refused already.
    const own = await account(`Admin O ${tag}`, 'admin');
    const o = await open(own.token, 'O-own');
    await o.resize(1440, 1000);
    await openPassword(o, own, own);
    const ownPassword = newPassword();
    await fill(o, ownPassword);
    const ownChange = await interceptChange(o, 'Response');
    await o.tap(SUBMIT);
    await ownChange.answer(500, { statusCode: 500, code: 'USER_REVOCATION_INCOMPLETE', message: 'Internal server error' });
    check(r, 'the own account: login page, saying so', await onlyLogin(o, 'Confirmar nueva contraseña') && /Tu contraseña cambió, pero/.test(await o.screen()));
    await o.shot('own-incomplete');
    check(r, 'not sent again', patches(o).length === 1 && (await o.owner()) === null);
    await o.page.close();
  },

  async P(r) {
    r.title = 'the answer is lost';
    const tech = await account(`Técnica P ${tag}`, 'tecnico');
    const c = await administrator();
    await openPassword(c, tech);
    const password = newPassword();
    await fill(c, password);
    const change = await interceptChange(c, 'Response');
    await c.tap(SUBMIT);
    await change.lose();
    await c.sees('No se sabe si la contraseña cambió');
    await c.shot('unknown');
    await sleep(4000);
    check(r, 'said, and not sent again', patches(c).filter((w) => w.body?.newPassword === password).length === 1);
    check(r, 'it had been applied', (await loginStatus(tech.email, password)) === 200);
    await c.tap('CANCELAR');
  },

  async Q(r) {
    r.title = 'a double click';
    const tech = await account(`Técnica Q ${tag}`, 'tecnico');
    const c = await administrator();
    await openPassword(c, tech);
    const password = newPassword();
    await fill(c, password);
    const box = await c.find(SUBMIT);
    await c.page.click(box.x, box.y);
    await c.page.click(box.x, box.y);
    await c.sees(`Se cambió la contraseña de ${tech.fullName}`);
    await sleep(1500);
    check(r, 'one request', patches(c).filter((w) => w.body?.newPassword === password).length === 1);
  },

  async R(r) {
    r.title = 'signing out in another tab with the dialog open';
    const admin = await account(`Admin R ${tag}`, 'admin');
    const tech = await account(`Técnica R ${tag}`, 'tecnico');
    const browser = await ctx.chrome.newContext();
    const a = await open(admin.token, 'R', { browser });
    await a.resize(1440, 1000);
    const b = await open(null, 'R-other', { browser });
    await a.front();
    await openPassword(a, tech, admin);
    const password = newPassword();
    await fill(a, password);
    await b.front();
    await b.tap('SALIR', 'Cerrar sesión');
    await a.front();
    check(r, 'the login page, with nothing of the dialog', await onlyLogin(a, 'Confirmar nueva contraseña', tech.email));
    check(r, 'the typed password is gone from the page', !(await a.screen()).includes(password));
    check(r, 'nothing was sent', patches(a).length === 0);
    await a.shot('login');
    await b.page.close();
    await a.page.close();
  },

  async S(r) {
    r.title = 'another identity while a change is on its way';
    const admin = await account(`Admin S ${tag}`, 'admin');
    const tech = await account(`Técnico S ${tag}`, 'tecnico');
    const victim = await account(`Técnica S ${tag}`, 'tecnico');
    const browser = await ctx.chrome.newContext();
    const a = await open(admin.token, 'S', { browser });
    await a.resize(1440, 1000);
    const b = await open(null, 'S-other', { browser });

    // Another account: applied by the backend, the answer held. Meanwhile the
    // other tab signs out and in as the technician.
    await a.front();
    await openPassword(a, victim, admin);
    const password = newPassword();
    await fill(a, password);
    const change = await interceptChange(a, 'Response');
    await a.tap(SUBMIT);
    await change.arrived;
    await b.front();
    await b.tap('SALIR', 'Cerrar sesión');
    await b.signIn(tech);
    await b.sees('DISPOSITIVOS', 30000);
    await a.front();
    check(r, 'this tab signed out, saying where', await onlyLogin(a, 'Confirmar nueva contraseña') && /se cerró en otra pestaña/.test(await a.screen()));
    await change.release();
    await sleep(2500);
    check(r, 'the late answer shows nothing', await onlyLogin(a, 'Se cambió') && /se cerró en otra pestaña/.test(await a.screen()));
    check(r, 'the session of the technician is not touched', (await a.owner()) === tech.id && !(await b.screen()).includes(LOGIN));
    check(r, 'the change happened', (await loginStatus(victim.email, password)) === 200);
    await a.shot('other-account');

    // The own account: held before it reaches the backend, then let go with the
    // token it was sent with, which is still valid. The other tab is the
    // technician's by then.
    const admin2 = await account(`Admin S2 ${tag}`, 'admin');
    await b.front();
    await b.tap('SALIR', 'Cerrar sesión');
    await b.signIn(admin2);
    await b.sees('DISPOSITIVOS', 30000);
    await openPassword(b, admin2, admin2);
    const ownPassword = newPassword();
    await fill(b, ownPassword);
    const own = await interceptChange(b, 'Request');
    await b.tap(SUBMIT);
    await own.arrived;
    await a.front();
    await a.signIn(tech);
    await a.sees('DISPOSITIVOS', 30000);
    await b.front();
    check(r, 'the tab that asked signed out: another account', await onlyLogin(b, 'Confirmar nueva contraseña') && /otra cuenta/.test(await b.screen()));
    await own.release();
    await sleep(2500);
    check(r, 'the late answer does not touch the new session', (await b.owner()) === tech.id && !(await a.screen()).includes(LOGIN));
    check(r, 'nor what the login page says', /otra cuenta/.test(await b.screen()) && !(await b.screen()).includes('Cambiaste tu contraseña'));
    check(r, 'the change happened', (await loginStatus(admin2.email, ownPassword)) === 200);
    await b.shot('own-account');
    await b.page.close();
    await a.page.close();
  },

  async T(r) {
    r.title = 'the account has an assistance in progress';
    await ctx.startTablet();
    const tech = await account(`Técnica T ${tag}`, 'tecnico');
    const t = await open(tech.token, 'T-tech');
    const device = await readyDevice(`${NAME} T`);
    const id = await assist(t, device, tech.token);
    const c = await administrator();
    await openPassword(c, tech);
    await fill(c, newPassword());
    await c.tap(SUBMIT);
    await c.sees(`Se cambió la contraseña de ${tech.fullName}`);
    const session = (await must('GET', `/remote-sessions/history?status=CLOSED&deviceId=${device.id}`, root())).items.find((s) => s.id === id);
    check(r, 'the backend ended it (SYSTEM)', session?.endedBy === 'SYSTEM', `${session?.status}/${session?.endedBy}`);
    check(r, 'the technician is signed out', await onlyLogin(t, 'Conexión remota establecida'));
    await until('peers closed', () => t.page.eval(`__peers.every((p) => p.connectionState === 'closed')`), 10000);
    check(r, 'the peer connection is released', true);
    check(r, 'the tablet stays online', await tablet.socketOpen() && (await must('GET', `/devices/${device.id}`, root())).isOnline);
    await t.page.close();

    // The administrator, assisting, changes their own.
    const own = await account(`Admin T ${tag}`, 'admin');
    const o = await open(own.token, 'T-own');
    await o.resize(1440, 1000);
    const ownDevice = await readyDevice(`${NAME} T2`);
    const ownId = await assist(o, ownDevice, own.token);
    await openPassword(o, own, own);
    await fill(o, newPassword());
    await o.tap(SUBMIT);
    check(r, 'the own account: login page, saying why', await onlyLogin(o, 'Conexión remota establecida') && (await o.screen()).includes('Cambiaste tu contraseña'));
    await o.shot('own-assisting');
    const ownSession = (await must('GET', `/remote-sessions/history?status=CLOSED&deviceId=${ownDevice.id}`, root())).items.find((s) => s.id === ownId);
    check(r, 'its assistance ended (SYSTEM)', ownSession?.endedBy === 'SYSTEM', `${ownSession?.status}/${ownSession?.endedBy}`);
    await until('own peers closed', () => o.page.eval(`__peers.every((p) => p.connectionState === 'closed')`), 10000);
    check(r, 'its peer connection is released, the tablet online', await tablet.socketOpen() && (await must('GET', `/devices/${ownDevice.id}`, root())).isOnline);
    await o.page.close();
  },

  async V(r) {
    r.title = 'layout and accessibility';
    const c = await administrator();
    const widths = (args.widths ?? '1440,1024,768,420,360').split(',').map(Number);
    const overflows = () => c.printed.filter((l) => /overflowed by/.test(l)).length;
    for (const width of widths) {
      await c.resize(width, 820);
      await openPassword(c, ctx.admin);
      await c.tap(SUBMIT);
      await c.sees('Escribe una contraseña.');
      await c.shot(`${width}-dialog`);
      const fields = await inputs(c);
      const labels = Object.keys(fields);
      const text = await c.screen();
      const named = labels.includes('Nueva contraseña') && labels.includes('Confirmar nueva contraseña') && text.includes('Mostrar nueva contraseña') && text.includes('Mostrar confirmar nueva contraseña');
      await c.tap('CANCELAR');
      const sideways = await c.page.eval('document.documentElement.scrollWidth > innerWidth');
      check(r, `${width} px`, overflows() === 0 && !sideways && named, `overflows ${overflows()}, named ${named}`);
    }
    await c.resize(1440, 1000);
  },
};

run(scenarios, {
  async prepare() {
    ctx.admin = await account(`Admin Pruebas ${tag}`, 'admin');
    if (ctx.admin.id === ctx.root.id) throw new Error('the identities are not apart');
  },
}).catch((error) => { console.error(error.message); process.exit(1); });
