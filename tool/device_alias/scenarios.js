'use strict';

// The alias of a device, in real Chrome, against an ISOLATED backend and a
// simulated tablet. See README.md.
//
//   node tool/device_alias/scenarios.js --admin <json file> \
//        --web-root <flutter build web output> --socket-io <socket.io.min.js> \
//        --out <dir> [--only A,B] [--widths 1440,360] [--theme light|dark]
//
// The tablet changes its alias as it really does, PUT /device/alias, and the
// console is never reloaded to see it.

const { account, args, assist, call, check, ctx, must, readyDevice, run, sleep, until } = require('../device_administration/lab.js');
const { buttons, clean, focused, open, press, scrollTo, tabTo, toTop } = require('../help/page.js');

const tag = `${Date.now().toString(36)}${process.pid}`;
const rename = (device, alias) => must('PUT', '/device/alias', { token: device.token, body: { alias } });
const stored = (device) => must('GET', `/devices/${device.id}`, { token: ctx.root.token });
const setAlias = (device, alias) => must('PATCH', `/devices/${device.id}`, { token: ctx.root.token, body: { alias } });

async function consoleOf(who, prefix, width = 1440, height = 1000) {
  const c = await open(who.token, prefix);
  await c.resize(width, height);
  await until('the namespace accepted it', () => c.isLive, 20000);
  return c;
}
const patches = (c) => c.writes.filter((w) => w.what.startsWith('PATCH'));

/// The list of devices narrowed to `device`, and its form.
async function edit(c, device) {
  await c.administration();
  await search(c, device.publicId);
  await openForm(c);
}
async function openForm(c) {
  await c.tap('ACCIONES');
  await c.tap('EDITAR DATOS');
  await c.sees('Editar dispositivo');
}
/// Types the alias and checks that the application got it: see c.type.
async function typeAlias(c, text) {
  await c.type('Alias', text);
  await c.sees(text);
}

/// Cuts the next PATCH: `before` it reaches the backend, or once `after` the
/// backend applied it. Everything else goes on.
async function cutPatch(c, when) {
  c.page.on('Fetch.requestPaused', ({ requestId, request }) => {
    const how = request.method === 'PATCH' ? ['Fetch.failRequest', { requestId, errorReason: 'ConnectionReset' }] : ['Fetch.continueRequest', { requestId }];
    c.page.send(...how).catch(() => {});
  });
  await c.page.send('Fetch.enable', { patterns: [{ urlPattern: '*/devices/*', requestStage: when === 'after' ? 'Response' : 'Request' }] });
  return () => c.page.send('Fetch.disable');
}

/// Narrows the list on screen — the board's or the administration's — to `text`.
///
/// The field is focused, not clicked: in the semantics tree it is one node with
/// the header of its section, whose middle may be a filter or a row.
async function search(c, text) {
  for (let attempt = 0; attempt < 3; attempt++) {
    await c.page.eval(`(() => { const walk = (r) => { for (const n of r.querySelectorAll('*')) {
      if (n.tagName === 'INPUT' && (n.getAttribute('aria-label') ?? '').includes('Buscar por nombre, alias')) n.focus();
      if (n.shadowRoot) walk(n.shadowRoot); } }; walk(document); })()`);
    await sleep(300);
    for (const type of ['keyDown', 'keyUp']) await c.page.send('Input.dispatchKeyEvent', { type, key: 'a', code: 'KeyA', windowsVirtualKeyCode: 65, modifiers: 2, commands: type === 'keyDown' ? ['selectAll'] : [] });
    await c.page.send('Input.insertText', { text });
    await sleep(700);
    if (/Mostrando \d+ de/.test(await c.screen())) return;
  }
  throw new Error('the search never got the text');
}

const scenarios = {
  async A(r) {
    r.title = 'a technician: seen everywhere, edited nowhere';
    const device = await readyDevice(`ALIAS A ${tag}`);
    const alias = `Balanza A ${tag}`;
    const c = await consoleOf(ctx.technician, 'A');
    await search(c, device.publicId);
    await c.sees(device.name);
    check(r, 'without one, the board says nothing', (await c.screen()).includes(`${device.name}\nSimulado`));
    await rename(device, alias);
    await c.sees(alias);
    const screen = await c.screen();
    check(r, 'the tablet sets it: on the board, without reloading', screen.includes(device.name) && screen.includes(device.publicId));
    await c.shot('board');
    await search(c, `balanza a ${tag}`);
    await c.sees(alias);
    check(r, 'found by its alias', (await c.screen()).includes(device.publicId));
    await c.tap('Ver ficha del dispositivo');
    await c.sees('VOLVER AL PANEL');
    await c.sees(alias);
    await c.shot('detail');
    await rename(device, `${alias} bis`);
    await c.sees(`${alias} bis`);
    check(r, 'the detail follows it too', (await c.screen()).includes(device.name));
    check(r, 'nothing to edit it with', !/EDITAR DATOS|ADMINISTRACIÓN/.test(await c.screen()));
    const refused = await call('PATCH', `/devices/${device.id}`, { token: ctx.technician.token, body: { alias: 'x' } });
    check(r, 'and the backend refuses it', refused.status === 403, refused.status);
    await rename(device, null);
    await c.gone(`${alias} bis`);
    check(r, 'removed by the tablet: gone', true);
    check(r, 'no exception nor overflow', clean(c));
  },

  async B(r) {
    r.title = 'an administrator adds, edits and removes it';
    const device = await readyDevice(`ALIAS B ${tag}`);
    const c = await consoleOf(ctx.root, 'B');
    await edit(c, device);
    for (const [step, text, expected] of [['added', `Balanza B ${tag}`, `Balanza B ${tag}`], ['edited', `Ñandú ⚖ ${tag}`, `Ñandú ⚖ ${tag}`]]) {
      if (step !== 'added') await openForm(c);
      await typeAlias(c, text);
      if (step === 'added') await c.shot('form');
      await c.tap('GUARDAR CAMBIOS');
      await c.gone('Editar dispositivo');
      await c.sees(expected);
      const now = await stored(device);
      check(r, step, now.alias === expected && now.name === device.name && now.publicId === device.publicId);
      check(r, `${step}: only the alias was sent`, JSON.stringify(patches(c).at(-1).body) === JSON.stringify({ alias: expected }));
    }
    await openForm(c);
    await c.type('Alias', ' ');
    await c.sees('Al guardar se quitará el alias.');
    await c.shot('removing');
    await c.tap('GUARDAR CAMBIOS');
    await c.gone('Editar dispositivo');
    check(r, 'removed, with a null', (await stored(device)).alias === null && patches(c).at(-1).body.alias === null);
    check(r, 'no exception nor overflow', clean(c));
  },

  async C(r) {
    r.title = 'the tablet changes it while the administrator writes';
    const device = await readyDevice(`ALIAS C ${tag}`);
    await rename(device, `Vieja ${tag}`);
    const c = await consoleOf(ctx.root, 'C');
    await edit(c, device);
    await c.focus('Alias');
    await rename(device, `Tablet 1 ${tag}`);
    await c.sees(`Tablet 1 ${tag}`);
    check(r, 'an untouched field follows it', true);
    await typeAlias(c, `Escribiendo ${tag}`);
    await rename(device, `Tablet 2 ${tag}`);
    await c.sees(`Valor actual en el servidor: Tablet 2 ${tag}`);
    check(r, 'what is being written stays, with what the server has', (await c.screen()).includes(`Escribiendo ${tag}`));
    await c.shot('moved');
    check(r, 'nothing was sent alone', patches(c).length === 0);
    await c.tap('GUARDAR CAMBIOS');
    await c.gone('Editar dispositivo');
    check(r, 'saved, it is the last one', (await stored(device)).alias === `Escribiendo ${tag}`);
    check(r, 'no exception nor overflow', clean(c));
  },

  async D(r) {
    r.title = 'during an assistance: the text changes and nothing else';
    const device = await readyDevice(`ALIAS D ${tag}`);
    const c = await consoleOf(ctx.technician, 'D');
    const id = await assist(c, device, ctx.technician.token);
    const peers = await c.page.eval('__peers.length');
    const joins = c.offers;
    const alive = async (what) => {
      const before = await c.page.eval('__frames()');
      await sleep(1500);
      const after = await c.page.eval('__frames()');
      const { status } = await must('GET', `/remote-sessions/${id}`, { token: ctx.technician.token });
      const same = await c.page.eval('__peers.length') === peers && c.offers === joins;
      check(r, `${what}: ACTIVE, same peer, frames arriving`, status === 'ACTIVE' && after > before && same, `${after - before} frames`);
    };
    await toTop(c);
    await rename(device, `En vivo ${tag}`);
    await c.sees(`En vivo ${tag}`);
    await alive('changed');
    await c.shot('live');
    for (let i = 0; i < 4; i++) await setAlias(device, `Ráfaga ${i} ${tag}`);
    await c.sees(`Ráfaga 3 ${tag}`);
    await alive('four changes in a row');

    // The read of the session is cut; that of the list is not.
    await c.page.send('Network.setBlockedURLs', { urls: ['*/remote-sessions/current'] });
    const asked = c.reads();
    await setAlias(device, `Sin red ${tag}`);
    await until('the read that fails', () => c.reads() > asked, 15000);
    await alive('that read cut');
    const screen = await c.screen();
    check(r, 'nobody is told to check the session, and control is there', !/No se pudo verificar|VOLVER A COMPROBAR/.test(screen) && screen.includes('Conexión remota establecida'));
    const home = (await buttons(c)).find((b) => /^(HOME|INICIO|Inicio|Home)/.test(b.label));
    check(r, 'the control buttons are enabled', home && !home.disabled, home?.label);
    await c.page.send('Network.setBlockedURLs', { urls: [] });
    await setAlias(device, `Con red ${tag}`);
    await c.sees(`Con red ${tag}`);
    await alive('the next one');
    await must('POST', `/remote-sessions/${id}/close`, { token: ctx.technician.token });
    check(r, 'no exception nor overflow', clean(c));

    // The history: the alias of now, said as such.
    await rename(device, `Después ${tag}`);
    await sleep(1500);
    await press(c, 'HISTORIAL', { segment: true });
    await c.sees(`Después ${tag}`);
    await c.sees('tiene ahora');
    check(r, 'the history shows the current one and says so', !(await c.screen()).includes(`En vivo ${tag}`));
    await c.shot('history');
  },

  async E(r) {
    r.title = 'an edit whose answer is lost';
    for (const when of ['after', 'before']) {
      const device = await readyDevice(`ALIAS E ${when} ${tag}`);
      const old = `Vieja ${tag}`;
      const text = `Nueva ${when} ${tag}`;
      await setAlias(device, old);
      const c = await consoleOf(ctx.root, `E-${when}`);
      await edit(c, device);
      await typeAlias(c, text);
      const done = await cutPatch(c, when);
      await c.tap('GUARDAR CAMBIOS');
      await c.sees('No se sabe si los cambios se guardaron', 30000);
      if (when === 'after') {
        await c.sees('ya tenía lo que enviaste');
        check(r, 'applied: the read says so', (await stored(device)).alias === text);
      } else {
        await c.sees('no tenía lo que enviaste');
        await c.sees(`Valor actual en el servidor: ${old}`);
        await c.sees('todavía podría llegar con demora');
        await c.focus('Alias');
        check(r, 'not applied: what was typed stays, and the warning', (await c.screen()).includes(text));
        await must('PATCH', `/devices/${device.id}`, { token: ctx.root.token, body: { alias: text } });
        await c.sees('ya tenía lo que enviaste');
        check(r, 'it arrives late: the form finds out', true);
      }
      await c.shot(when);
      check(r, `${when}: sent once`, patches(c).length === 1, patches(c).length);
      await done();
      check(r, `${when}: no exception nor overflow`, clean(c));
      await c.page.close();
    }
  },

  async F(r) {
    r.title = 'widths and keyboard';
    const alias = `Balanza de la planta de acopio y fertilizantes ${tag}`.slice(0, 60);
    const device = await readyDevice(`Tablet de la balanza del silo número catorce ${tag}`);
    await rename(device, alias);
    await must('POST', '/support-requests', { token: device.token });
    const c = await consoleOf(ctx.root, 'F');
    for (const width of (args.widths ?? '1440,1024,768,420,360').split(',').map(Number)) {
      await c.resize(width, 900);
      await c.page.send('Page.reload');
      await sleep(500);
      await c.sees('DISPOSITIVOS', 30000);
      await scrollTo(c, 'SOLICITUDES DE ASISTENCIA');
      await c.shot(`${width}-panel`);
      await toTop(c);
      await edit(c, device);
      await c.shot(`${width}-form`);
      const sideways = await c.page.eval('document.documentElement.scrollWidth > innerWidth');
      check(r, `${width} px`, clean(c) && !sideways);
      if (width === 360) {
        await c.focus('Nombre');
        const reached = await tabTo(c, (text) => text.includes('Alias'), 3);
        check(r, 'Tab goes from Nombre to Alias', reached, await focused(c));
      }
      await c.tap('CANCELAR');
    }
  },
};

run(scenarios, {
  async prepare() {
    ctx.technician = await account(`Tecnico Alias ${tag}`, 'tecnico');
    await ctx.startTablet();
  },
}).catch((error) => { console.error(error.message); process.exit(1); });
