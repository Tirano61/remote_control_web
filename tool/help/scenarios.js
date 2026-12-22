'use strict';

// The help of the console in real Chrome (WEB Prompt 44), against an isolated
// backend, as a person uses it: what is on screen, what a click or a key does,
// and what reaches the network.
//
// The laboratory is tool/device_administration/lab.js: its safety rules apply
// (a loopback backend over a disposable database, its own headless Chrome, no
// password, token or code printed). The devices it creates have the fictitious
// names of the guide, and no activation code is ever on screen here.
//
//   node tool/help/scenarios.js --admin <json> --web-root <dir> \
//     --socket-io <socket.io.min.js> --out <dir> [--only A,B] [--widths 360,768,1920]
//     [--theme light|dark]

const {
  account, args, assist, check, ctx, enroll, must, open: openConsole, readyDevice, run, sleep, tablet, until,
} = require('../device_administration/lab.js');

const WIDTHS = (args.widths ?? '360,768,1920').split(',').map(Number);
const HEIGHT = { 360: 780, 768: 1024, 1920: 1080 };
const NAMES = {
  online: 'Cliente Demo - Planta Norte - Balanza 1',
  offline: 'Molino Prueba - Sucursal Centro - Tolva 2',
  other: 'Acopio Ejemplo - Báscula de camiones',
};
const GUIDES = ['Agregar una balanza nueva', 'Re-enrolar una tablet', 'Solución de problemas'];
const lab = {};

/// Headless Chrome follows the colour scheme of the computer: say which one.
const THEME = args.theme ?? 'light';
async function open(token, prefix) {
  const c = await openConsole(token, prefix);
  await c.page.send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: THEME }] });
  await sleep(300);
  return c;
}

// --- the page ----------------------------------------------------------------

/// The nodes of the semantics tree. A heading is a real <h1>-<h6> element, not
/// a flt-semantics one.
const NODES = 'flt-semantics, h1, h2, h3, h4, h5, h6';

/// What a node says: its label and its own text, not that of the nodes inside.
const OWN_TEXT = `const isNode = (x) => x.nodeType === 1 && (/^flt-semantics/i.test(x.tagName) || /^H[1-6]$/.test(x.tagName));
  const own = (n) => /^H[1-6]$/.test(n.tagName) ? n.textContent.trim() : ((n.getAttribute('aria-label') ?? '') + ' ' + [...n.childNodes]
  .filter((x) => !isNode(x)).map((x) => x.textContent).join(' ')).trim();`;

/// Everything the semantics tree says, in the order a screen reader reads it.
const visibleText = (c) => c.page.eval(`(() => { ${OWN_TEXT} const out = []; const walk = (root) => {
  for (const n of root.querySelectorAll('${NODES}')) { const t = own(n); if (t) out.push(t); }
  for (const n of root.querySelectorAll('*')) if (n.shadowRoot) walk(n.shadowRoot); }; walk(document); return out.join('\\n'); })()`);

/// What can be pressed in the semantics tree: label, whether it is a segment of
/// the header switch (they say which one is current), and where. Chips are
/// checkboxes there.
const buttons = (c) => c.page.eval(`(() => { const out = []; const walk = (root) => {
  for (const n of root.querySelectorAll('flt-semantics')) {
    if (!['button', 'checkbox', 'tab'].includes(n.getAttribute('role')) && !n.hasAttribute('flt-tappable')) continue;
    const b = n.getBoundingClientRect();
    // The guides of the help say which one is open too: a segment is in the header.
    out.push({ label: ((n.getAttribute('aria-label') ?? '') + ' ' + n.textContent).trim(), segment: n.hasAttribute('aria-current') && b.y < 64,
      current: n.getAttribute('aria-current') === 'true', disabled: n.getAttribute('aria-disabled') === 'true',
      x: b.x + b.width / 2, y: b.y + b.height / 2, top: b.y, visible: b.width > 0 && b.y > 0 && b.y < innerHeight });
  }
  for (const n of root.querySelectorAll('*')) if (n.shadowRoot) walk(n.shadowRoot); }; walk(document); return out; })()`);

/// Clicks the button whose label is `label`; `segment` says whether it is one of
/// the header switch.
async function press(c, label, { segment = false } = {}) {
  await c.text();
  const box = await until(`button ${label}`, async () => (await buttons(c)).find((b) =>
    b.visible && b.segment === segment && b.label.toLowerCase() === label.toLowerCase()), 10000);
  await c.page.click(box.x, box.y);
  await sleep(500);
}

/// The help, from the switch of the header (labelled AYUDA, or the icon "Ayuda").
const openHelp = (c) => press(c, 'Ayuda', { segment: true });

/// Whether `text` is in the window, not only in the semantics tree (which holds
/// a little more than what is seen).
const inView = (c, text) => c.page.eval(`(() => { ${OWN_TEXT} let seen = false; const walk = (root) => {
  for (const n of root.querySelectorAll('${NODES}')) { if (!own(n).includes(${JSON.stringify(text)})) continue;
    const b = n.getBoundingClientRect(); if (b.height && b.y >= 64 && b.y + Math.min(b.height, 40) <= innerHeight) seen = true; }
  for (const n of root.querySelectorAll('*')) if (n.shadowRoot) walk(n.shadowRoot); }; walk(document); return seen; })()`);

/// Scrolls the page down until `text` is on screen; false at the end of it.
async function scrollTo(c, text, steps = 30) {
  await c.page.send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: 200, y: 400, deltaX: 0, deltaY: -50000 });
  await sleep(300);
  for (let i = 0; i < steps; i++) {
    if (await inView(c, text)) return true;
    await c.page.send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: 200, y: 400, deltaX: 0, deltaY: 350 });
    await sleep(220);
  }
  return (await visibleText(c)).includes(text);
}

const toTop = async (c) => {
  await c.page.send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: 200, y: 400, deltaX: 0, deltaY: -50000 });
  await sleep(400);
};

/// The headings of the page, as a screen reader lists them.
const headings = (c) => c.page.eval(`(() => { const out = []; const walk = (root) => {
  for (const n of root.querySelectorAll('h1, h2, h3, h4, h5, h6')) out.push(n.textContent.trim());
  for (const n of root.querySelectorAll('*')) if (n.shadowRoot) walk(n.shadowRoot); }; walk(document); return out; })()`);

/// Every request of the page, of any kind and to anybody: the backend, the web
/// server, a font, an icon.
function recordNetwork(c) {
  c.everything = [];
  c.page.on('Network.requestWillBeSent', ({ request }) => c.everything.push(`${request.method} ${request.url}`));
}

const key = async (c, name, code, vk) => {
  for (const type of ['rawKeyDown', 'keyUp']) await c.page.send('Input.dispatchKeyEvent', { type, key: name, code, windowsVirtualKeyCode: vk });
  await sleep(300);
};
const focused = (c) => c.page.eval(`(() => { let a = document.activeElement; while (a?.shadowRoot?.activeElement) a = a.shadowRoot.activeElement;
  return a ? ((a.getAttribute('aria-label') ?? '') + ' ' + a.textContent).trim() : ''; })()`);
async function tabTo(c, label, limit = 30) {
  for (let i = 0; i < limit; i++) {
    await key(c, 'Tab', 'Tab', 9);
    if ((await focused(c)) === label) return true;
  }
  return false;
}

/// No overflow nor exception printed by the page (a debug build prints them).
const clean = (c) => !c.printed.some((line) => /EXCEPTION|overflowed by|RenderFlex/.test(line));

// --- scenarios -------------------------------------------------------------------

const scenarios = {
  async A(r) {
    r.title = 'an administrator opens AYUDA';
    const c = await open(ctx.root.token, 'A');
    await c.resize(1440, 900);
    recordNetwork(c);
    await openHelp(c);
    await c.sees('Tu cuenta es administradora');
    check(r, 'the help opens on the first guide', (await c.screen()).includes('Cómo registrar una balanza en la consola'));
    check(r, 'its permissions', (await c.screen()).includes('puedes registrar balanzas, generar códigos de activación'));
    check(r, 'back to the panel', (await buttons(c)).some((b) => b.label === 'VOLVER AL PANEL'));
    await c.shot('ayuda-admin-1440');
    check(r, 'the two steps of an administrator are marked', await scrollTo(c, 'Requiere administrador'));
    await c.shot('paso-2-admin');
    check(r, 'nothing more is said to an administrator', !(await c.screen()).includes('Este paso requiere una cuenta administradora'));
    check(r, 'no overflow nor exception', clean(c));
    await c.page.close();
  },

  async B(r) {
    r.title = 'a technician opens AYUDA, and learns what needs an administrator (F)';
    const c = await open(lab.technician.token, 'B');
    await c.resize(1440, 900);
    check(r, 'no ADMINISTRACIÓN for a technician', !(await buttons(c)).some((b) => b.segment && /Administración/i.test(b.label)));
    await openHelp(c);
    await c.sees('Tu cuenta es de técnico');
    check(r, 'F. who creates devices and codes', (await c.screen()).includes('requiere una cuenta administradora: pide a un administrador'));
    await c.shot('ayuda-tecnico-1440');
    check(r, 'F. the step says it too', await scrollTo(c, 'Este paso requiere una cuenta administradora'));
    await c.shot('paso-2-tecnico');
    const inHelp = (await buttons(c)).filter((b) => !b.segment && b.top > 64).map((b) => b.label);
    check(r, 'the help offers no administrative action', inHelp.every((label) => ['VOLVER AL PANEL', ...GUIDES].includes(label)), inHelp.join(', '));
    const { status } = await must('GET', '/devices', { token: lab.technician.token }).then(() => ({ status: 200 }));
    const refused = await fetch(`${args.backend ?? 'http://127.0.0.1:3200'}/devices`, { method: 'POST', headers: { authorization: `Bearer ${lab.technician.token}`, 'content-type': 'application/json' }, body: '{}' });
    check(r, 'the backend still refuses a technician to create a device', status === 200 && refused.status === 403, `GET ${status}, POST ${refused.status}`);
    check(r, 'no overflow nor exception', clean(c));
    await c.page.close();
  },

  async C(r) {
    r.title = 'the guide explains how to create the device';
    const c = await open(ctx.root.token, 'C');
    await c.resize(1440, 900);
    await openHelp(c);
    for (const text of ['Pulsa NUEVO DISPOSITIVO', 'pulsa CREAR DISPOSITIVO', 'Nombre', 'Fabricante', 'Modelo', 'Versión de Android',
      'Versión de la aplicación', 'Cliente Demo - Planta Norte - Balanza 1', 'Dura 30 minutos', 'Sirve una sola vez']) {
      check(r, text, await scrollTo(c, text));
    }
    await scrollTo(c, 'Los campos del formulario');
    await c.shot('campos-del-formulario');
    await scrollTo(c, 'Lo que hay que saber del código');
    await c.shot('codigo-de-activacion');
    await c.page.close();
  },

  async D(r) {
    r.title = 'the guide explains the activation on Android';
    const c = await open(ctx.root.token, 'D');
    await c.resize(1440, 900);
    await openHelp(c);
    for (const text of ['Muestra la pantalla Activar dispositivo', 'En Identificador del dispositivo', 'En Código de activación',
      'Pulsa Activar.', 'CONEXIÓN dice Conectado', 'Busca Control remoto de asistencia', 'DEV Control remoto de asistencia']) {
      check(r, text, await scrollTo(c, text));
    }
    await scrollTo(c, 'PASO 4');
    await c.shot('paso-4-activar');
    await scrollTo(c, 'PASO 5');
    await c.shot('paso-5-accesibilidad');
    await c.page.close();
  },

  async E(r) {
    r.title = 'the guide on re-enrolling is there, warning first';
    const c = await open(ctx.root.token, 'E');
    await c.resize(1440, 900);
    await openHelp(c);
    await press(c, 'Re-enrolar una tablet');
    await c.sees('Cuándo y cómo volver a activar una balanza');
    await c.shot('reenrolar');
    check(r, 'the warning', await scrollTo(c, 'cualquier asistencia abierta con esa balanza'));
    // In the order a screen reader reads them, which is the order on screen.
    await scrollTo(c, 'Generar el código nuevo');
    const read = await visibleText(c);
    const warning = read.indexOf('cualquier asistencia abierta con esa balanza');
    const steps = read.indexOf('Generar el código nuevo');
    check(r, 'before the steps that interrupt', warning >= 0 && steps > warning, `${warning} < ${steps}`);
    await c.shot('reenrolar-advertencia');
    for (const text of ['Los códigos pendientes de ese dispositivo dejan de servir', 'revoca la credencial', 'Pulsa Activar de nuevo']) {
      check(r, text, await scrollTo(c, text));
    }
    await press(c, 'Solución de problemas').catch(async () => { await toTop(c); await press(c, 'Solución de problemas'); });
    await c.sees('Respuestas breves a los problemas más comunes');
    await c.shot('solucion-de-problemas');
    for (const text of ['Consentimiento de captura', 'Accesibilidad', 'El técnico no encuentra ADMINISTRACIÓN']) {
      check(r, text, await scrollTo(c, text));
    }
    await c.shot('solucion-de-problemas-final');
    await c.page.close();
  },

  async G(r) {
    r.title = 'AYUDA from the devices opens how to add a scale';
    const t = await open(lab.technician.token, 'G');
    await t.resize(1440, 900);
    await openHelp(t);
    await press(t, 'Solución de problemas');
    await press(t, 'VOLVER AL PANEL');
    await t.sees('DISPOSITIVOS');
    await t.shot('panel-dispositivos-ayuda');
    await press(t, 'AYUDA');
    await t.sees('Cómo registrar una balanza en la consola');
    check(r, 'from the panel, on the guide of adding a scale', true);
    await t.page.close();

    const c = await open(ctx.root.token, 'G');
    await c.resize(1440, 900);
    await c.administration();
    await c.shot('administracion-dispositivos-ayuda');
    await press(c, 'AYUDA');
    await c.sees('Cómo registrar una balanza en la consola');
    check(r, 'from the administration, back to it', (await buttons(c)).some((b) => b.label === 'VOLVER A ADMINISTRACIÓN'));
    await c.page.close();
  },

  async H(r) {
    r.title = 'back finds the console as it was, assistance included';
    const c = await open(ctx.root.token, 'H');
    await c.resize(1440, 900);
    await c.administration();
    await c.searchDevice('Molino');
    await press(c, 'Offline');
    await c.sees('Mostrando 1 de');
    await press(c, 'AYUDA');
    await c.sees('Cómo registrar una balanza en la consola');
    await press(c, 'VOLVER A ADMINISTRACIÓN');
    await c.sees('Mostrando 1 de');
    const screen = await c.screen();
    check(r, 'the search and the filter are kept', screen.includes('Molino') && screen.includes(NAMES.offline) && !screen.includes(NAMES.online));
    await c.shot('administracion-al-volver');

    // An assistance behind the help.
    const device = lab.device;
    await assist(c, device, ctx.root.token);
    const peers = await c.page.eval('__peers.length');
    const frames = await c.page.eval('__frames()');
    await openHelp(c);
    await c.sees('Sigue abierta mientras consultas la ayuda');
    await c.shot('ayuda-con-asistencia');
    await press(c, 'Re-enrolar una tablet');
    await sleep(1500);
    await press(c, 'VOLVER A LA ASISTENCIA');
    await c.sees('ASISTENCIA REMOTA');
    await sleep(1500);
    check(r, 'the same peer connection', (await c.page.eval('__peers.length')) === peers && await c.page.eval(`__peers.at(-1).connectionState`) === 'connected');
    check(r, 'the video kept decoding', (await c.page.eval('__frames()')) > frames);
    const { remoteSession: session } = await must('GET', '/remote-sessions/current', { token: ctx.root.token });
    check(r, 'the assistance is still ACTIVE', session?.status === 'ACTIVE', session?.status);
    await c.shot('asistencia-al-volver');
    await must('POST', `/remote-sessions/${session.id}/close`, { token: ctx.root.token });
    await c.page.close();
  },

  async I(r) {
    r.title = `widths ${WIDTHS.join(', ')}`;
    for (const [who, token] of [['admin', ctx.root.token], ['tecnico', lab.technician.token]]) {
      const c = await open(token, `I-${who}`);
      for (const width of WIDTHS) {
        await c.resize(width, HEIGHT[width] ?? 900);
        await toTop(c);
        await openHelp(c).catch(() => {});
        await c.sees(who === 'admin' ? 'Tu cuenta es administradora' : 'Tu cuenta es de técnico');
        await c.shot(`${width}-agregar`);
        for (const guide of GUIDES.slice(1)) {
          await toTop(c);
          await press(c, guide);
          await sleep(600);
          await c.shot(`${width}-${guide.split(' ')[0].toLowerCase()}`);
          await scrollTo(c, '\u0000', 40);
        }
        await toTop(c);
        await press(c, GUIDES[0]);
        const width2 = await c.page.eval('document.documentElement.scrollWidth');
        check(r, `${who} ${width} px: no horizontal scroll, no overflow`, width2 <= width && clean(c), `scrollWidth ${width2}`);
        await press(c, 'VOLVER AL PANEL');
      }
      await c.page.close();
    }
  },

  async J(r) {
    r.title = 'the keyboard is enough';
    const c = await open(lab.technician.token, 'J');
    await c.resize(1440, 900);
    check(r, 'Tab reaches AYUDA', await tabTo(c, 'AYUDA'));
    await key(c, 'Enter', 'Enter', 13);
    await c.sees('Tu cuenta es de técnico');
    check(r, 'Enter opens it', true);
    check(r, 'Tab reaches a guide', await tabTo(c, 'Re-enrolar una tablet'));
    await key(c, 'Enter', 'Enter', 13);
    check(r, 'Enter opens the guide', await c.sees('Cuándo y cómo volver a activar una balanza').then(() => true));
    await c.shot('teclado-guia');
    check(r, 'Tab reaches the back button', await tabTo(c, 'VOLVER AL PANEL'));
    await key(c, ' ', 'Space', 32);
    await c.sees('SOLICITUDES DE ASISTENCIA');
    check(r, 'Space goes back', !(await c.screen()).includes('Tu cuenta es de técnico'));
    // Back to the help: the guide it was left on.
    await openHelp(c);
    await c.sees('Cuándo y cómo volver a activar una balanza');
    const titles = await headings(c);
    check(r, 'titles and steps are headings for a screen reader',
      ['AYUDA', 'GUÍAS', 'Re-enrolar una tablet', 'Cuándo usarlo'].every((t) => titles.includes(t)), titles.slice(0, 6).join(' / '));
    await c.page.close();
  },

  async K(r) {
    r.title = 'SALIR from the help';
    const c = await open(lab.technician.token, 'K');
    await c.resize(1440, 900);
    await openHelp(c);
    await c.sees('Tu cuenta es de técnico');
    await press(c, 'SALIR');
    await c.sees('INICIAR SESIÓN');
    const stored = await c.storage();
    check(r, 'signed out, nothing of the session kept', !stored.includes(lab.technician.token) && !stored.includes('user_session'));
    await c.shot('salir-desde-ayuda');
    await c.signIn(lab.technician);
    await c.sees('SOLICITUDES DE ASISTENCIA', 30000);
    check(r, 'the next console starts on the panel, not on the help', !(await c.screen()).includes('Tu cuenta es de técnico'));
    await c.page.close();
  },

  async L(r) {
    r.title = 'reading the manual reaches nothing';
    const c = await open(ctx.root.token, 'L');
    await c.resize(1440, 900);
    recordNetwork(c);
    await sleep(2000);
    const before = c.everything.length;
    await openHelp(c);
    await c.sees('Tu cuenta es administradora');
    for (const guide of [...GUIDES.slice(1), GUIDES[0]]) {
      await toTop(c);
      await press(c, guide);
      await scrollTo(c, '\u0000', 30);
    }
    await toTop(c);
    const during = c.everything.slice(before);
    check(r, 'no request of any kind while reading', during.length === 0, during.join(', '));
    check(r, 'ACTUALIZAR is disabled in the help', (await buttons(c)).some((b) => b.label === 'ACTUALIZAR' && b.disabled));
    await press(c, 'VOLVER AL PANEL');
    await sleep(500);
    check(r, 'and enabled again on the panel', (await buttons(c)).some((b) => b.label === 'ACTUALIZAR' && !b.disabled));
    await c.page.close();
  },
};

run(scenarios, {
  async prepare(only) {
    const root = { token: ctx.root.token };
    const listed = await must('GET', '/devices', root);
    for (const name of [NAMES.offline, NAMES.other]) {
      if (!listed.some((device) => device.name === name)) await must('POST', '/devices', { ...root, body: { name } });
    }
    if (only.some((id) => 'BGIJK'.includes(id))) lab.technician = await account('Técnica Lab', 'tecnico');
    // An assistance left open by an interrupted run would be on every screen.
    const { remoteSession } = await must('GET', '/remote-sessions/current', root);
    if (remoteSession) await must('POST', `/remote-sessions/${remoteSession.id}/close`, root);
    if (only.includes('H')) {
      await ctx.startTablet();
      // The same device on every run, enrolled again: no duplicates of it.
      const known = listed.find((device) => device.name === NAMES.online);
      if (known) {
        const { enrollmentCode } = await must('POST', `/devices/${known.id}/enrollment`, root);
        const credential = await enroll(known.publicId, enrollmentCode);
        const { data } = await tablet.login(credential);
        await tablet.connect(data.token);
        lab.device = { ...known, credential, token: data.token };
      } else {
        lab.device = await readyDevice(NAMES.online);
      }
    }
  },
});
