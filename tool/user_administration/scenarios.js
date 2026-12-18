'use strict';

// Administration of users (WEB Prompt 40), in real Chrome, against an ISOLATED
// backend and a simulated tablet. See README.md.
//
//   node tool/user_administration/scenarios.js --admin <json file> \
//        --web-root <flutter build web output> --socket-io <socket.io.min.js> \
//        --out <dir> [--only A,C] [--widths 420]
//   node tool/user_administration/scenarios.js --serve --web-root … --socket-io …
//
// Every identity has a browser context of its own, except where the subject is
// precisely two tabs of the same profile (L, M).
//
// Nothing here prints a password, a token, a device secret or an activation code.

const { randomBytes } = require('node:crypto');
const { account, args, assist, call, check, ctx, must, open, readyDevice, run, sleep, tablet, until } = require('../device_administration/lab.js');

const NAME = `P40 ${Date.now().toString(36)}${process.pid}`;
const tag = NAME.slice(4);
const root = () => ({ token: ctx.root.token });
const LOGIN = 'INICIAR SESIÓN';
const SESSION_KEY = 'remote_control_web.user_session';

/// The console of the administrator, opened by the first scenario that needs it.
async function administrator() {
  if (ctx.console) return ctx.console;
  ctx.console = await open(ctx.admin.token, 'admin');
  await ctx.console.resize(1440, 1000);
  return ctx.console;
}

/// Opens the users tab and checks who the console really belongs to: an operation
/// made as somebody else would prove nothing.
async function users(c, who = ctx.admin) {
  if (!(await c.screen()).includes('USUARIOS')) {
    await c.administration();
    await c.tap('Usuarios');
  }
  await c.sees('Cuentas de técnicos y administradores');
  if ((await c.owner()) !== who.id) throw new Error('the console belongs to somebody else');
}

async function search(c, text) {
  for (let attempt = 0; attempt < 3; attempt++) {
    // Hints are only there while the field is empty, and so is its name.
    if (await c.find('Borrar búsqueda')) { await c.tap('Borrar búsqueda'); await sleep(700); }
    const asked = c.queries.length;
    await c.type('Buscar por nombre o correo', text);
    await sleep(1200);
    if (c.queries.slice(asked).some((query) => query.includes('search='))) return;
    // The text never reached the application: see c.type. From the beginning.
    await c.page.send('Page.reload');
    await sleep(500);
    await c.sees('DISPOSITIVOS', 30000);
    await users(c);
  }
  throw new Error(`never searched: ${text}`);
}

async function fillForm(c, { fullName, email, password, confirmation = password }) {
  await c.type('Nombre completo', fullName);
  await c.type('Correo electrónico', email);
  await c.type('Contraseña', password);
  await c.type('Repetir contraseña', confirmation);
}

const person = (name) => {
  const who = { fullName: `${name} ${tag}`, email: `${name.toLowerCase().normalize('NFD').replace(/[^a-z]/g, '')}.${tag}@lab.test`, password: `Aa1${randomBytes(8).toString('hex')}` };
  ctx.secrets.push(who.password);
  return who;
};
const found = async (text) => (await must('GET', `/auth/users?search=${encodeURIComponent(text)}`, root())).items;
const setActive = (id, isActive) => must('PATCH', `/auth/users/${id}`, { ...root(), body: { isActive } });

/// Holds the answers to `method route` of a page, once, until it is released.
async function holdAnswer(c, method, route) {
  let held;
  const arrived = new Promise((resolve) => { held = resolve; });
  c.page.on('Fetch.requestPaused', ({ requestId, request }) => {
    if (request.method === method) held(requestId);
    else c.page.send('Fetch.continueRequest', { requestId }).catch(() => {});
  });
  await c.page.send('Fetch.enable', { patterns: [{ urlPattern: `*${route}*`, requestStage: 'Response' }] });
  return {
    arrived,
    release: async () => { await c.page.send('Fetch.continueRequest', { requestId: await arrived }); await c.page.send('Fetch.disable'); },
    lose: async () => { await c.page.send('Fetch.failRequest', { requestId: await arrived, errorReason: 'ConnectionReset' }); await c.page.send('Fetch.disable'); },
  };
}

/// The login page and nothing else, whatever `hidden` says it must not show.
async function onlyLogin(c, ...hidden) {
  await c.sees(LOGIN, 10000);
  const text = await c.screen();
  return hidden.every((what) => !text.includes(what));
}

const scenarios = {
  async A(r) {
    r.title = 'an administrator reaches the list';
    const c = await administrator();
    check(r, 'nothing is read before it is opened', c.count('GET /auth/users') === 0);
    await users(c);
    await search(c, ctx.admin.email);
    const text = await c.screen();
    check(r, 'name, email, role and state', [ctx.admin.fullName, ctx.admin.email, 'Administrador', 'ACTIVA'].every((x) => text.includes(x)));
    check(r, 'their own account is told apart', text.includes('Tu cuenta') && !(await c.find('DESACTIVAR')));
    await c.shot('list');
  },

  async B(r) {
    r.title = 'a technician does not';
    const tech = await account(`Técnica B ${tag}`, 'tecnico');
    const c = await open(tech.token, 'B');
    const text = await c.screen();
    check(r, 'the console belongs to the technician', (await c.owner()) === tech.id);
    check(r, 'PANEL and HISTORIAL, no ADMINISTRACIÓN', /PANEL/.test(text) && /HISTORIAL/.test(text) && !/ADMINISTRACI/i.test(text));
    await c.shot('technician');
    for (const [method, route, body] of [['GET', '/auth/users'], ['POST', '/auth/register', person('Nadie')], ['PATCH', `/auth/users/${ctx.admin.id}`, { isActive: false }]]) {
      const { status } = await call(method, route, { token: tech.token, body });
      check(r, `the backend refuses ${method} ${route.replace(ctx.admin.id, ':id')}`, status === 403, status);
    }
    check(r, 'and the console never asked', !c.requests.some((x) => x.includes('/auth/users')));
    await c.page.close();
  },

  async C(r) {
    r.title = 'create a technician';
    const c = await administrator();
    await users(c);
    const stored = await c.owner();
    ctx.created = person('Téc');
    await c.tap('NUEVO USUARIO');
    await c.sees('Nuevo usuario');
    await c.tap('CREAR USUARIO');
    await c.sees('Escribe el nombre completo.');
    await c.shot('required');
    await fillForm(c, { ...ctx.created, email: ` ${ctx.created.email.toUpperCase()} `, confirmation: 'otra' });
    await c.tap('CREAR USUARIO');
    await c.sees('Las contraseñas no coinciden.');
    check(r, 'nothing was sent while something was wrong', !c.writes.some((w) => w.what === 'POST /auth/register'));
    await c.type('Repetir contraseña', ctx.created.password);
    await c.shot('form');
    const box = await c.find('CREAR USUARIO');
    await Promise.all([c.page.click(box.x, box.y), c.page.click(box.x, box.y)]); // A double click.
    await c.sees('Cuenta creada');
    await c.shot('created');
    const sent = c.writes.filter((w) => w.what === 'POST /auth/register');
    check(r, 'sent once, after a double click', sent.length === 1);
    check(r, 'the documented fields, the email in lower case', JSON.stringify(Object.keys(sent[0].body)) === '["email","password","fullName","roles"]' && sent[0].body.email === ctx.created.email && JSON.stringify(sent[0].body.roles) === '["tecnico"]');
    const [account_] = await found(ctx.created.email);
    ctx.created.id = account_.id;
    check(r, 'the backend has an active technician', account_.isActive && JSON.stringify(account_.roles) === '["tecnico"]');
    await search(c, ctx.created.email);
    check(r, 'and the list shows it', (await c.screen()).includes(ctx.created.fullName));
    check(r, 'the administrator is still the one signed in', (await c.owner()) === stored && stored === ctx.admin.id && (await c.screen()).includes('ADMINISTRACIÓN'));
    const left = await c.leftovers(ctx.created.password);
    check(r, 'the password is in no storage, nor printed', !left.stored && !left.printed);
  },

  async D(r) {
    r.title = 'the technician signs in';
    const c = ctx.techConsole = await open(null, 'D', { expect: LOGIN });
    await c.signIn({ ...ctx.created, email: ctx.created.email.toUpperCase() });
    await c.sees('DISPOSITIVOS', 30000);
    check(r, 'with their own password, the email in any case', (await c.owner()) === ctx.created.id);
    check(r, 'and no administration', !/ADMINISTRACI/i.test(await c.screen()));
    await until('the socket', () => c.isLive, 15000);
    await c.shot('technician');
    const left = await c.leftovers(ctx.created.password);
    check(r, 'the password is in no storage, nor printed', !left.stored && !left.printed);
  },

  async E(r) {
    r.title = 'a repeated email';
    const c = await administrator();
    await users(c);
    const again = { ...person('Doble'), email: ctx.created.email };
    await c.tap('NUEVO USUARIO');
    await fillForm(c, again);
    await c.tap('CREAR USUARIO');
    await c.sees('Ya existe una cuenta con ese correo');
    await c.shot('taken');
    await c.focus('Nombre completo');
    check(r, 'the form keeps what was typed', (await c.screen()).includes(again.fullName));
    check(r, 'nothing was created', (await found(again.fullName)).length === 0);
    await c.tap('BUSCARLA EN EL LISTADO');
    await c.sees(ctx.created.fullName);
    check(r, 'and the one there is can be seen', !(await c.screen()).includes('Nuevo usuario'));
  },

  async F(r) {
    r.title = 'search and filters';
    const c = await administrator();
    await users(c);
    await must('POST', '/auth/register', { ...root(), body: { ...person('José'), roles: ['tecnico'] } });
    const inactive = await must('POST', '/auth/register', { ...root(), body: { ...person('Josefa'), roles: ['sales'] } });
    await setActive(inactive.id, false);
    await search(c, 'jose');
    await c.sees(`José ${tag}`);
    check(r, 'without accents finds the accents', (await c.screen()).includes(`Josefa ${tag}`));
    check(r, 'asked to the backend', /search=jose$/.test(c.queries.at(-1)), c.queries.at(-1));
    await c.tap('Inactivas');
    await c.gone(`José ${tag}`);
    check(r, 'only inactive ones', (await c.screen()).includes(`Josefa ${tag}`) && /search=jose/.test(c.queries.at(-1)) && /isActive=false/.test(c.queries.at(-1)), c.queries.at(-1));
    await c.shot('filtered');
    await c.tap('Técnico');
    await c.sees('Ninguna cuenta coincide');
    check(r, 'and the role, together', /role=tecnico/.test(c.queries.at(-1)) && /isActive=false/.test(c.queries.at(-1)));
    await c.tap('LIMPIAR FILTROS');
    await c.sees(/de \d+ usuarios/);
    check(r, 'cleared, the query has none', !/search|role|isActive/.test(c.queries.at(-1)), c.queries.at(-1));
  },

  async G(r) {
    r.title = 'pages';
    const c = await administrator();
    await users(c);
    for (let i = 0; i < 22; i++) {
      const number = `${i}`.padStart(2, '0');
      await must('POST', '/auth/register', { ...root(), body: { email: `pag${number}.${tag}@lab.test`, password: ctx.created?.password ?? person('Pag').password, fullName: `Pag ${tag} ${number}`, roles: ['user'] } });
    }
    await search(c, `pag ${tag}`);
    await c.sees('1–20 de 22 usuarios');
    check(r, 'the first twenty', (await c.screen()).includes(`Pag ${tag} 19`) && !(await c.screen()).includes(`Pag ${tag} 20`));
    await c.shot('page-1');
    await c.tap('SIGUIENTE');
    await c.sees('21–22 de 22 usuarios');
    check(r, 'the rest, asked to the backend', /page=2/.test(c.queries.at(-1)) && (await c.screen()).includes(`Pag ${tag} 21`));
    await c.shot('page-2');
  },

  async H(r) {
    r.title = 'deactivate a technician who is connected';
    const c = await administrator();
    const t = ctx.techConsole;
    await users(c);
    ctx.oldToken = await t.page.eval(`JSON.parse(JSON.parse(localStorage.getItem('${SESSION_KEY}'))).token`);
    ctx.secrets.push(ctx.oldToken);
    await search(c, ctx.created.email);
    await c.tap('DESACTIVAR');
    await c.sees('¿Desactivar la cuenta?');
    const text = await c.screen();
    check(r, 'asks first, and says what it does', /Pierde el acceso/.test(text) && /revoca todas sus conexiones/.test(text) && /el sistema la finaliza/.test(text) && (await found(ctx.created.email))[0].isActive);
    await c.shot('deactivate');
    await c.tap('DESACTIVAR');
    await c.sees('INACTIVA');
    check(r, 'the list says so, read again', (await found(ctx.created.email))[0].isActive === false);
    check(r, 'the technician is out, with nobody touching that console', await onlyLogin(t, 'DISPOSITIVOS'));
    check(r, 'and is told why', /acceso fue revocado|dejó de ser/.test(await t.screen()));
    await t.shot('revoked');
    check(r, 'the old token is refused', (await call('GET', '/auth/check-status', { token: ctx.oldToken })).status === 401);
    check(r, 'and nothing of the session is stored', (await t.owner()) === null);
  },

  async I(r) {
    r.title = 'reactivate it';
    const c = await administrator();
    const t = ctx.techConsole;
    await t.signIn(ctx.created);
    await t.sees('Email o contraseña incorrectos', 20000);
    check(r, 'while it is inactive nobody gets in', (await t.owner()) === null);
    await users(c);
    await c.tap('ACTIVAR');
    await c.sees('¿Activar la cuenta?');
    await c.shot('activate');
    await c.tap('ACTIVAR');
    await c.gone('INACTIVA');
    await sleep(1500);
    check(r, 'nothing comes back on its own', (await t.screen()).includes(LOGIN));
    check(r, 'the old token stays refused', (await call('GET', '/auth/check-status', { token: ctx.oldToken })).status === 401);
    await t.signIn(ctx.created);
    await t.sees('DISPOSITIVOS', 30000);
    check(r, 'a new sign-in gets in', (await t.owner()) === ctx.created.id);
  },

  async J(r) {
    r.title = 'deactivate a technician during an assistance';
    await ctx.startTablet();
    const tech = await account(`Técnica J ${tag}`, 'tecnico');
    const t = await open(tech.token, 'J');
    const device = await readyDevice(`${NAME} J`);
    const id = await assist(t, device, tech.token);
    await t.shot('assistance');
    const c = await administrator();
    await users(c);
    await search(c, tech.email);
    await c.tap('DESACTIVAR');
    await c.tap('DESACTIVAR');
    await c.sees('INACTIVA');
    const session = (await must('GET', `/remote-sessions/history?status=CLOSED&deviceId=${device.id}`, root())).items.find((s) => s.id === id);
    check(r, 'the backend ended the assistance', session?.endedBy === 'SYSTEM', `${session?.status}/${session?.endedBy}`);
    check(r, 'the technician is signed out, with nothing of it on screen', await onlyLogin(t, 'Conexión remota establecida'));
    // The detail about the assistance is there when the notice of the socket wins
    // the race with a 401 of any other read.
    const notice = await t.screen();
    check(r, 'and told that the session ended', /dejó de ser\s+válid/.test(notice), /finalizó la asistencia|se detuvo/.test(notice) ? 'with what happened to the assistance' : 'the general notice');
    await t.shot('revoked');
    await until('peers closed', () => t.page.eval(`__peers.every((p) => p.connectionState === 'closed')`), 10000);
    check(r, 'the peer connection is released', true);
    check(r, 'the tablet stays online', await tablet.socketOpen() && (await must('GET', `/devices/${device.id}`, root())).isOnline);
    await t.page.close();
  },

  async K(r) {
    r.title = 'the account of the administrator';
    const c = await administrator();
    await users(c);
    await search(c, ctx.admin.email);
    check(r, 'offers no action', (await c.screen()).includes('Tu cuenta') && !(await c.find('ACTIVAR')));
    await c.shot('own');
    const self = await call('PATCH', `/auth/users/${ctx.admin.id}`, { token: ctx.admin.token, body: { isActive: false } });
    check(r, 'and the backend would refuse it', self.status === 409 && self.data.code === 'USER_SELF_DEACTIVATION', `${self.status} ${self.data.code}`);
    check(r, 'still signed in', (await c.owner()) === ctx.admin.id);
  },

  async L(r) {
    r.title = 'signing out with every dialog open';
    const admin = await account(`Admin L ${tag}`, 'admin');
    const device = await must('POST', '/devices', { ...root(), body: { name: `${NAME} L` } });
    const typed = person('Tecleada');
    const browser = await ctx.chrome.newContext();
    const c = await open(admin.token, 'L', { browser });
    await c.resize(1440, 1000);
    const other = await browser.newPage();
    await other.send('Page.navigate', { url: `${new URL(await c.page.eval('location.href')).origin}/favicon.png` });
    await sleep(400);
    await c.front();
    const devices = async () => { await c.administration(); await c.searchDevice(device.publicId); };
    const dialogs = {
      'new device': async () => { await c.administration(); await c.tap('NUEVO DISPOSITIVO'); await c.sees('Nuevo dispositivo'); return ['Nuevo dispositivo']; },
      'edit a device': async () => { await devices(); await c.tap('ACCIONES'); await c.tap('EDITAR DATOS'); await c.sees('Editar dispositivo'); return ['Editar dispositivo', device.publicId]; },
      'disable a device': async () => { await devices(); await c.tap('ACCIONES'); await c.tap('DESHABILITAR'); await c.sees('¿Deshabilitar'); return ['¿Deshabilitar', device.publicId]; },
      'an activation code': async () => { await devices(); await c.tap('ACCIONES'); await c.tap('GENERAR CÓDIGO DE ACTIVACIÓN'); await c.tap('GENERAR CÓDIGO'); await until('a code', () => c.code(), 15000); const code = await c.code(); return ['Código de activación', `${code.slice(0, 3)} ${code.slice(3)}`]; },
      'new user, with a password typed': async () => { await users(c, admin); await c.tap('NUEVO USUARIO'); await fillForm(c, typed); await c.tap('MOSTRAR CONTRASEÑAS'); return ['Nuevo usuario', typed.password, typed.email]; },
      'deactivate a user': async () => { await users(c, admin); await search(c, ctx.admin.email); await c.tap('DESACTIVAR'); await c.sees('¿Desactivar la cuenta?'); return ['¿Desactivar', ctx.admin.email]; },
      'the detail of an assistance': async () => { await c.tap('HISTORIAL', 'Historial'); await c.sees(/de \d+ asistencia/, 15000); await c.tap('VER DETALLE'); await c.sees('VER ASISTENCIAS DE ESTE DISPOSITIVO'); return ['VER ASISTENCIAS DE ESTE DISPOSITIVO']; },
    };
    // A finished assistance, for the last one.
    await ctx.startTablet();
    const past = await readyDevice(`${NAME} hist`);
    const request = await must('POST', '/support-requests', { token: past.token });
    await must('POST', `/support-requests/${request.id}/assign`, root());
    await must('POST', `/support-requests/${request.id}/accept`, { token: past.token });
    const session = await must('POST', '/remote-sessions', { ...root(), body: { supportRequestId: request.id } });
    await must('POST', `/remote-sessions/${session.id}/close`, root());

    for (const [name, openDialog] of Object.entries(dialogs)) {
      const shown = await openDialog();
      for (const what of shown) await c.sees(what);
      await c.shot(`${name.replaceAll(/[^a-z]+/g, '-')}-open`);
      // What SALIR does in another tab of the same profile: the button itself is
      // behind the dialog.
      const stored = await other.eval(`(() => { const raw = localStorage.getItem('${SESSION_KEY}'); localStorage.removeItem('${SESSION_KEY}'); return raw; })()`);
      const clean = await onlyLogin(c, ...shown);
      const requests = c.requests.length;
      await sleep(700);
      check(r, name, clean && (await onlyLogin(c, ...shown)) && c.requests.length === requests, 'gone with the session');
      if (name.startsWith('new user')) await c.shot('login-after');
      await other.eval(`localStorage.setItem('${SESSION_KEY}', ${JSON.stringify(stored)})`);
      await c.page.send('Page.reload');
      await sleep(400);
      await c.sees('DISPOSITIVOS', 30000);
    }
    await c.page.close();
  },

  async M(r) {
    r.title = 'another identity in another tab of the same profile';
    const admin = await account(`Admin M ${tag}`, 'admin');
    const tech = await account(`Técnica M ${tag}`, 'tecnico');
    const typed = person('Cruzada');
    const browser = await ctx.chrome.newContext();
    const a = await open(admin.token, 'M-admin', { browser });
    await a.resize(1440, 1000);
    const owner = () => a.owner();
    const checks = (c) => c.requests.filter((x) => x === 'GET /auth/check-status').length;

    // A renewed token: a second tab of the same person, and an F5 of it.
    await users(a, admin);
    await a.tap('NUEVO USUARIO');
    await fillForm(a, typed);
    const asked = checks(a);
    const b = await open(null, 'M-other', { browser });
    await b.page.send('Page.reload');
    await b.sees('DISPOSITIVOS', 30000);
    await sleep(1500);
    check(r, 'a token renewed by another tab changes nothing here', (await a.screen()).includes(typed.email) && checks(a) === asked && (await owner()) === admin.id);
    check(r, 'and the tabs do not renew each other for ever', checks(b) === 2, `${checks(b)} check-status in two loads`);

    // The answer of the administrator's creation is held, and meanwhile the other
    // tab signs out and in as the technician.
    await a.front();
    const answer = await holdAnswer(a, 'POST', '/auth/register');
    await a.tap('CREAR USUARIO');
    await answer.arrived;
    await b.front();
    await b.tap('SALIR', 'Cerrar sesión');
    await sleep(600);
    check(r, 'the tab behind is really hidden', (await a.page.eval('document.visibilityState')) === 'hidden', await a.page.eval('document.visibilityState'));
    check(r, 'signed out there, signed out here, though nobody looks', await onlyLogin(a, typed.email, 'USUARIOS', 'Nuevo usuario'));
    check(r, 'saying so', (await a.screen()).includes('se cerró en otra pestaña'));
    await b.signIn(tech);
    await b.sees('DISPOSITIVOS', 30000);
    const requests = a.requests.length;
    await answer.release();
    await sleep(2500);
    check(r, 'the late answer brings nothing back', await onlyLogin(a, typed.email, 'Cuenta creada'));
    check(r, 'nor takes the token from the new session', (await owner()) === tech.id && a.requests.length === requests);
    check(r, 'the other tab goes on as the technician', !/ADMINISTRACI/i.test(await b.screen()) && !(await b.screen()).includes(LOGIN));
    await a.front();
    await a.shot('signed-out');

    // Now the other way round, at once: the tab behind is a technician's console,
    // and the administrator signs in over it.
    await a.signIn(admin);
    await a.sees('ADMINISTRACIÓN', 30000);
    check(r, 'signing in here takes the place of the session there', await onlyLogin(b, 'DISPOSITIVOS'));
    await b.front();
    check(r, 'and says how to use two accounts', /perfil de navegador distinto/.test(await b.screen()));
    await b.shot('replaced');
    check(r, 'whose token was left alone', (await owner()) === admin.id && !(await a.screen()).includes(LOGIN));

    // A technician signs in over an administrator with the list on screen.
    await a.front();
    await users(a, admin);
    await a.shot('list-before');
    await b.front();
    await b.signIn(tech);
    await b.sees('DISPOSITIVOS', 30000);
    check(r, 'the list of accounts does not survive another identity', await onlyLogin(a, 'USUARIOS', 'ADMINISTRACIÓN', '@lab.test'));
    check(r, 'and the new session stays', (await owner()) === tech.id);
    await a.front();
    check(r, 'nor is it there on going back to that tab', await onlyLogin(a, 'USUARIOS', 'ADMINISTRACIÓN', '@lab.test'));
    await b.page.close();
    await a.page.close();
  },

  async N(r) {
    r.title = 'activation codes that stop being valid';
    await ctx.startTablet();
    const c = await administrator();
    const device = await readyDevice(`${NAME} N`);
    const root_ = root();
    const readCode = async () => { await until('a code', () => c.code(), 15000); return c.code(); };
    const openCode = async () => {
      await c.administration();
      await c.tap('Dispositivos');
      await c.searchDevice(device.publicId);
      await c.tap('ACCIONES');
      await c.tap('RE-ENROLAR');
      await c.tap('GENERAR CÓDIGO');
    };
    const activate = async (code) => (await call('POST', '/device-enrollment/activate', { body: { publicId: device.publicId, code } })).status;
    await openCode();
    const first = await readCode();
    check(r, 'the console promises nothing it cannot know', (await c.screen()).includes('Puede dejar de servir antes de vencer'));
    await c.shot('code');

    // Another administrator disables the device: its tablet goes offline, and
    // that is announced.
    await must('PATCH', `/devices/${device.id}`, { ...root_, body: { isActive: false } });
    await c.sees('el servidor invalidó el código', 15000);
    check(r, 'a device disabled by somebody else takes the code off the screen', (await c.code()) === '');
    await c.shot('invalidated');
    await must('PATCH', `/devices/${device.id}`, { ...root_, body: { isActive: true } });
    await sleep(1500);
    check(r, 'enabled again, the code does not come back', (await c.code()) === '' && (await activate(first)) === 401);

    await c.tap('GENERAR OTRO CÓDIGO');
    const second = await readCode();
    check(r, 'a new one does work differently', second !== first);
    // The device is offline now and nobody announces anything.
    const { enrollmentCode: third } = await must('POST', `/devices/${device.id}/enrollment`, root_);
    await sleep(2500);
    check(r, 'LIMITATION: one issued by another administrator is not announced', (await c.code()) === second);
    check(r, 'the one on screen is refused, the newest works', (await activate(second)) === 401 && (await activate(third)) < 300);
    await c.tap('CERRAR');
  },

  async O(r) {
    r.title = 'administering users during an assistance';
    await ctx.startTablet();
    const c = await administrator();
    const device = await readyDevice(`${NAME} O`);
    const id = await assist(c, device, ctx.admin.token);
    const peers = await c.page.eval('__peers.length');
    const reads = c.count('GET /remote-sessions/current');
    const frames = await c.page.eval('__frames()');
    await users(c);
    await c.sees('Tienes una asistencia en curso');
    const who = person('Durante');
    await c.tap('NUEVO USUARIO');
    await fillForm(c, who);
    await c.tap('CREAR USUARIO');
    await c.sees('Cuenta creada');
    await search(c, who.email);
    await c.tap('DESACTIVAR');
    await c.tap('DESACTIVAR');
    await c.sees('INACTIVA');
    await c.shot('during-assistance');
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
    const session = await must('GET', `/remote-sessions/${id}`, { token: ctx.admin.token });
    check(r, 'still ACTIVE in the backend', session.status === 'ACTIVE');
    await must('POST', `/remote-sessions/${id}/close`, { token: ctx.admin.token });
    await tablet.eval('device.leave()');
  },

  async P(r) {
    r.title = 'every width';
    const c = await administrator();
    const long = { fullName: `María de los Ángeles Fernández de la Vega ${tag}`, email: `maria.de.los.angeles.fernandez.de.la.vega.${tag}@empresa-con-nombre-largo.lab.test`, password: person('Larga').password, roles: ['tecnico', 'admin', 'sales'] };
    await must('POST', '/auth/register', { ...root(), body: long });
    const overflows = () => c.printed.filter((l) => /overflowed by|EXCEPTION/.test(l)).length;
    for (const width of (args.widths ?? '1440,1024,768,420').split(',').map(Number)) {
      await c.resize(width, width < 600 ? 860 : 900);
      await c.page.send('Page.reload');
      await sleep(500);
      await c.sees('DISPOSITIVOS', 30000);
      await users(c);
      await c.shot(`${width}-list`);
      await search(c, long.email);
      await c.sees(long.email);
      await c.shot(`${width}-long`);
      await c.tap('DESACTIVAR');
      await c.sees('¿Desactivar la cuenta?');
      await c.shot(`${width}-deactivate`);
      await c.tap('CANCELAR');
      await c.tap('NUEVO USUARIO', 'NUEVO');
      await c.sees('Nuevo usuario');
      await c.shot(`${width}-form`);
      await fillForm(c, { ...person('Otra'), fullName: `Otra ${width}` });
      await c.tap('Administrador');
      await c.tap('CREAR USUARIO');
      await c.sees('¿Crear otro administrador?');
      await c.shot(`${width}-confirm`);
      await c.tap('VOLVER');
      await c.tap('CANCELAR');
      const sideways = await c.page.eval('document.documentElement.scrollWidth > innerWidth');
      check(r, `${width} px`, overflows() === 0 && !sideways, `overflows ${overflows()}`);
    }
    await c.resize(1440, 1000);
  },

  async X(r) {
    r.title = 'EXTRA: the answer of a creation is lost';
    const c = await administrator();
    await users(c);
    const who = person('Perdida');
    const answer = await holdAnswer(c, 'POST', '/auth/register');
    await c.tap('NUEVO USUARIO');
    await fillForm(c, who);
    await c.tap('CREAR USUARIO');
    await answer.lose();
    await c.sees('La cuenta pudo haberse creado');
    await c.shot('lost');
    await sleep(3000);
    check(r, 'it is not sent again', c.writes.filter((w) => w.what === 'POST /auth/register').length === 1);
    await c.tap('ACTUALIZAR EL LISTADO');
    await c.sees(who.fullName);
    check(r, 'and the list shows that it was created', (await found(who.email)).length === 1);
    await c.shot('found');
    const left = await c.leftovers(who.password);
    check(r, 'the password was left nowhere', !left.stored && !left.printed);
  },
};

run(scenarios, {
  // D needs the account of C; E, H and I too, and I starts where H ended.
  chain: 'CDH',
  async prepare() {
    ctx.admin = await account(`Admin Pruebas ${tag}`, 'admin');
    if (ctx.admin.id === ctx.root.id) throw new Error('the identities are not apart');
  },
}).catch((error) => { console.error(error.message); process.exit(1); });
