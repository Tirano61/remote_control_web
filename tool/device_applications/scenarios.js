'use strict';

// The application inventory of a device, in real Chrome, against an ISOLATED
// backend and a simulated tablet. See README.md.
//
//   node tool/device_applications/scenarios.js --admin <json file> \
//        --web-root <flutter build web output> --socket-io <socket.io.min.js> \
//        --catalog <backend>/src/devices/applications/application-catalog.ts \
//        --out <dir> [--only A,B] [--widths 1440,360] [--theme light|dark]
//
// The inventories are sent as the tablet sends them, PUT /device/applications,
// and what is on screen is read from the semantics tree, as a screen reader does.

const fs = require('node:fs');
const { account, args, assist, call, check, ctx, must, readyDevice, run, sleep, tablet, until } = require('../device_administration/lab.js');
const { NODES, OWN_TEXT, buttons, clean, focused, headings, open, press, scrollTo, tabTo, toTop, visibleText } = require('../help/page.js');

const tag = `${Date.now().toString(36)}${process.pid}`;
const SECTION = 'APLICACIONES DE BALANZAS HOOK';
const NEVER = 'La tablet todavía no informó sus aplicaciones.';
const LAST = 'Última comprobación recibida:';
const OFFLINE = 'La tablet está Offline: estos datos son de la última comprobación recibida';
// The private catalog stays in the backend: it is read from its code, not copied.
const PACKAGES = 'serve' in args ? {} : Object.fromEntries(
  [...fs.readFileSync(args.catalog, 'utf8').matchAll(/packageId: '([^']+)', name: '([^']+)'/g)].map(([, id, name]) => [name, id]));
const ALL = Object.keys(PACKAGES);

// --- the tablet --------------------------------------------------------------

const yes = (name, versionName, versionCode) => ({ packageId: PACKAGES[name], installed: true, versionName, versionCode });
const no = (name) => ({ packageId: PACKAGES[name], installed: false });
/// Two installed (one without a version), one not found, the rest not checked.
const PARTIAL = [yes('Jaguar BT', '3.4.1', '18'), yes('ST Remoto', null, null), no('Jaguar')];
const report = (device, applications) => must('PUT', '/device/applications', { token: device.token, body: { applications } });
const read = (device, token = ctx.technician.token) => must('GET', `/devices/${device.id}/applications`, { token });

// --- the console -------------------------------------------------------------

async function consoleOf(who, prefix, width = 1440, height = 1000) {
  const c = await open(who.token, prefix);
  await c.resize(width, height);
  return c;
}
const wheel = (c, deltaY) => c.page.send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: 200, y: 400, deltaX: 0, deltaY });
/// The panel from nothing. A row of the board loses its label in the semantics
/// tree when the console comes back from a detail, and it is how it is found.
async function reload(c) {
  await c.page.send('Page.reload');
  await sleep(500);
  await c.sees('DISPOSITIVOS', 30000);
}
const reads = (c, device) => c.count(`GET /devices/${device.id}/applications`);

/// The › of the row of `device`: the button at the height of its name.
async function openDetail(c, device) {
  await toTop(c);
  const row = await until(`the row of ${device.name}`, async () => {
    const name = await c.page.eval(`(() => { ${OWN_TEXT} let best = null; const walk = (root) => {
      for (const n of root.querySelectorAll('${NODES}')) { if (!own(n).includes(${JSON.stringify(device.publicId)})) continue;
        const b = n.getBoundingClientRect(); if (b.height && b.y > 64 && b.y + b.height < innerHeight && (!best || b.height < best.h)) best = { y: b.y + b.height / 2, h: b.height }; }
      for (const n of root.querySelectorAll('*')) if (n.shadowRoot) walk(n.shadowRoot); }; walk(document); return best; })()`);
    const found = name && (await buttons(c)).filter((b) => b.visible && b.label === 'Ver ficha del dispositivo')
      .sort((x, y) => Math.abs(x.y - name.y) - Math.abs(y.y - name.y))[0];
    if (found && Math.abs(found.y - name.y) < 100) return found;
    await wheel(c, 200);
    await sleep(200);
    return null;
  }, 30000);
  const asked = reads(c, device);
  await c.page.click(row.x, row.y);
  await says(c, 'VOLVER AL PANEL');
  // Whose detail it is: the selectable identifier is not in the semantics tree.
  await until('its own inventory asked for', () => reads(c, device) > asked, 15000);
  await scrollTo(c, SECTION);
}
const headingsAndText = async (c) => `${(await headings(c)).join('\n')}\n${await visibleText(c)}`;
const says = (c, what, ms = 15000) => until(`on screen: ${what}`, async () => (await headingsAndText(c)).includes(what), ms);
/// What is between two texts of the screen, in the order it is read.
const between = (text, from, to) => { const a = text.indexOf(from); if (a < 0) return ''; const b = to ? text.indexOf(to, a) : -1; return text.slice(a, b < 0 ? undefined : b); };
const refresh = (c) => press(c, 'Actualizar aplicaciones');

/// Answers the next reads of the inventory in the page instead of the backend.
async function answerWith(c, how) {
  const listener = ({ requestId, request }) => {
    if (request.method !== 'GET') { c.page.send('Fetch.continueRequest', { requestId }).catch(() => {}); return; }
    if (how === 'lost') { c.page.send('Fetch.failRequest', { requestId, errorReason: 'ConnectionReset' }); return; }
    c.page.send('Fetch.fulfillRequest', {
      requestId, responseCode: how,
      responseHeaders: [{ name: 'content-type', value: 'application/json' }, { name: 'access-control-allow-origin', value: 'http://127.0.0.1:5173' }],
      body: Buffer.from(JSON.stringify({ statusCode: how, message: 'internal detail' })).toString('base64'),
    });
  };
  if (!c.answers) c.page.on('Fetch.requestPaused', (event) => c.answers(event));
  c.answers = listener;
  await c.page.send('Fetch.enable', { patterns: [{ urlPattern: '*/applications', requestStage: 'Request' }] });
  return () => c.page.send('Fetch.disable');
}

// --- the scenarios -----------------------------------------------------------

const scenarios = {
  async A(r) {
    r.title = 'the states of the contract, for a technician and an administrator';
    const device = await readyDevice(`APP A ${tag}`);
    for (const [who, name] of [[ctx.technician, 'technician'], [ctx.root, 'admin']]) {
      if (name === 'admin') await must('PUT', '/device/applications', { token: device.token, body: { applications: PARTIAL } });
      const c = await consoleOf(who, `A-${name}`);
      await openDetail(c, device);
      if (name === 'technician') {
        await says(c, NEVER);
        const before = await headingsAndText(c);
        check(r, 'never reported: said, and nothing about none', !/Instaladas|No se detect|No detectadas/.test(before));
        await c.shot('never-reported');
        await report(device, PARTIAL);
        await refresh(c);
      }
      await says(c, 'Instaladas (2)');
      await scrollTo(c, `Sin información (${ALL.length - 3})`);
      const text = await visibleText(c);
      const titles = await headings(c);
      const order = ['Instaladas (2)', 'No detectadas (1)', `Sin información (${ALL.length - 3})`].map((t) => titles.indexOf(t));
      check(r, `${name}: three groups with a heading, installed first`, order.every((at, i) => at >= 0 && (i === 0 || at > order[i - 1])), titles.filter((t) => /\(\d\)/.test(t)).join(' / '));
      check(r, `${name}: names with their versions`, /Jaguar BT\s+Versión 3\.4\.1/.test(text) && /ST Remoto\s+Versión desconocida/.test(text));
      check(r, `${name}: no information is not "not found"`, text.includes('No se sabe si están instaladas') && text.includes('las buscó en esa comprobación'));
      check(r, `${name}: the date of the check`, text.includes(LAST) && text.includes('no información en tiempo real'));
      const screen = await c.screen();
      check(r, `${name}: no package id`, !ALL.some((n) => screen.includes(PACKAGES[n])));
      await c.shot('reported');
      if (name === 'technician') {
        await report(device, ALL.map(no));
        await refresh(c);
        await says(c, 'No se detectaron aplicaciones instaladas en la última comprobación.');
        check(r, 'nothing installed, all checked', (await headings(c)).includes(`No detectadas (${ALL.length})`) && !(await headingsAndText(c)).includes('Sin información'));
        await c.shot('none-installed');
        await report(device, [no('Jaguar')]);
        await refresh(c);
        await says(c, 'No se detectó instalada ninguna de las aplicaciones que esta tablet comprueba.');
        check(r, 'nothing installed among the checked ones', (await headings(c)).includes(`Sin información (${ALL.length - 1})`));
        await report(device, ALL.map((n, i) => yes(n, `1.0.${i}`, `${i + 1}`)));
        await refresh(c);
        await says(c, `Instaladas (${ALL.length})`);
        check(r, 'the whole catalog installed', !/No detectadas|Sin información/.test(await headingsAndText(c)));
      }
      check(r, `${name}: no exception nor overflow`, clean(c));
      await c.page.close();
    }
  },

  async B(r) {
    r.title = 'Offline: the last check, and not asking again by itself';
    const device = await readyDevice(`APP B ${tag}`);
    await report(device, PARTIAL);
    const c = await consoleOf(ctx.technician, 'B');
    await openDetail(c, device);
    await says(c, 'Instaladas (2)');
    const asked = reads(c, device);
    await tablet.eval('void socket.disconnect()');
    await says(c, OFFLINE, 40000);
    check(r, 'the notice arrives with the presence, over the same data', (await headings(c)).includes('Instaladas (2)'));
    check(r, 'without reading the inventory again', asked === 1 && reads(c, device) === 1, `${reads(c, device)} read(s)`);
    await c.shot('offline');
    await reload(c);
    await openDetail(c, device);
    await says(c, OFFLINE);
    check(r, 'opened again, it is read once more', reads(c, device) === 2);
    check(r, 'no exception nor overflow', clean(c));
    await c.page.close();
  },

  async C(r) {
    r.title = 'errors: first read, failed refresh, 403, 404, 401';
    const device = await readyDevice(`APP C ${tag}`);
    await report(device, PARTIAL);
    const c = await consoleOf(ctx.technician, 'C');
    let done = await answerWith(c, 500);
    await openDetail(c, device);
    await says(c, 'No se pudieron consultar las aplicaciones.');
    check(r, 'a failed first read says so, and nothing of the backend', !/Instaladas|internal detail/.test(await headingsAndText(c)));
    await c.shot('first-read-failed');
    await done();
    await press(c, 'REINTENTAR');
    await says(c, 'Instaladas (2)');
    const date = /Última comprobación recibida: (\S+ \d\d:\d\d)/.exec(await visibleText(c))[1];
    for (const how of ['lost', 503, 403]) {
      done = await answerWith(c, how);
      await refresh(c);
      await says(c, 'No se pudo actualizar.');
      const text = await headingsAndText(c);
      check(r, `refresh ${how}: the previous data, with their date`, text.includes(`de la comprobación del ${date}`) && text.includes('Instaladas (2)') && text.includes('Versión 3.4.1'));
      if (how === 'lost') await c.shot('refresh-failed');
      await done();
    }
    await refresh(c);
    await until('the notice goes', async () => !(await headingsAndText(c)).includes('No se pudo actualizar.'), 15000);
    check(r, 'a good refresh takes the notice away; the session goes on', (await headingsAndText(c)).includes('Instaladas (2)'));

    // Real answers of the backend.
    const user = await call('GET', `/devices/${device.id}/applications`, { token: device.token });
    check(r, 'a Device JWT is answered 401', user.status === 401, user.status);
    const plain = await call('GET', `/devices/${device.id}/applications`);
    check(r, 'nobody is answered 401', plain.status === 401, plain.status);
    await must('DELETE', `/devices/${device.id}`, { token: ctx.root.token });
    const gone = await call('GET', `/devices/${device.id}/applications`, { token: ctx.technician.token });
    check(r, 'a deleted device is answered 404 DEVICE_NOT_FOUND', gone.status === 404 && gone.data.code === 'DEVICE_NOT_FOUND');
    done = await answerWith(c, 401);
    await refresh(c);
    await c.sees('INICIAR SESIÓN', 20000);
    check(r, 'a 401 goes to the login page', true);
    await done();
    check(r, 'no exception nor overflow', clean(c));
    await c.page.close();
  },

  async D(r) {
    r.title = 'from a request: waiting, assigned, accepted';
    const device = await readyDevice(`APP D ${tag}`);
    await report(device, PARTIAL);
    const request = await must('POST', '/support-requests', { token: device.token });
    const c = await consoleOf(ctx.technician, 'D');
    const label = `Ver aplicaciones de APP D ${tag}`;
    const steps = [
      ['WAITING', async () => {}],
      ['ASSIGNED', () => must('POST', `/support-requests/${request.id}/assign`, { token: ctx.technician.token })],
      ['ACCEPTED', () => must('POST', `/support-requests/${request.id}/accept`, { token: device.token })],
    ];
    for (const [i, [status, step]] of steps.entries()) {
      await step();
      await scrollTo(c, 'SOLICITUDES DE ASISTENCIA');
      await until('its button', async () => { await wheel(c, 150); return (await buttons(c)).some((b) => b.visible && b.label === label); }, 20000);
      await press(c, label);
      await says(c, 'Instaladas (2)');
      if (i === 0) await c.shot('dialog');
      check(r, `${status}: the dialog, read once`, reads(c, device) === i + 1 && (await headingsAndText(c)).includes(device.publicId), `${reads(c, device)} read(s)`);
      if (i === 1) {
        for (const type of ['rawKeyDown', 'keyUp']) await c.page.send('Input.dispatchKeyEvent', { type, key: 'Escape', code: 'Escape', windowsVirtualKeyCode: 27 });
        await sleep(600);
      } else await press(c, 'CERRAR');
      check(r, `${status}: closed${i === 1 ? ' with Escape' : ''}`, !(await headingsAndText(c)).includes('Instaladas (2)'));
      const now = await must('GET', `/support-requests/${request.id}`, { token: ctx.technician.token });
      check(r, `${status}: the request is as it was`, now.status === status, now.status);
    }
    check(r, 'no exception nor overflow', clean(c));
    await c.page.close();
  },

  async E(r) {
    r.title = 'during an assistance: video, session and peer go on';
    const device = await readyDevice(`APP E ${tag}`);
    await report(device, PARTIAL);
    const c = await consoleOf(ctx.technician, 'E');
    const id = await assist(c, device, ctx.technician.token);
    const peers = await c.page.eval('__peers.length');
    const alive = async (what) => {
      const before = await c.page.eval('__frames()');
      await sleep(1500);
      const after = await c.page.eval('__frames()');
      const { status } = await must('GET', `/remote-sessions/${id}`, { token: ctx.technician.token });
      check(r, `${what}: ACTIVE, same peer, frames arriving`, status === 'ACTIVE' && after > before && await c.page.eval('__peers.length') === peers, `${after - before} frames`);
    };
    check(r, 'folded, it reads nothing', reads(c, device) === 0);
    await scrollTo(c, 'Aplicaciones de Balanzas Hook');
    await press(c, 'Aplicaciones de Balanzas Hook');
    await says(c, 'Instaladas (2)');
    await alive('opened');
    await scrollTo(c, 'Instaladas (2)');
    await c.shot('panel');
    await report(device, [yes('Jaguar BT', '3.5.0', '19')]);
    await scrollTo(c, 'Sin información');
    await until('the button', async () => { const b = (await buttons(c)).find((x) => x.label === 'Actualizar aplicaciones'); if (b?.visible) return true; await wheel(c, 200); return false; });
    await refresh(c);
    await says(c, 'Instaladas (1)');
    await alive('refreshed');
    for (const how of ['lost', 500, 403, 404]) {
      const done = await answerWith(c, how);
      await refresh(c);
      await says(c, 'No se pudo actualizar.');
      await done();
      check(r, `${how}: the previous data stay`, (await headingsAndText(c)).includes('Instaladas (1)'));
    }
    await alive('after the errors');
    await toTop(c);
    await scrollTo(c, 'Aplicaciones de Balanzas Hook');
    await press(c, 'Aplicaciones de Balanzas Hook');
    await toTop(c);
    await openDetail(c, device);
    await says(c, 'Instaladas (1)');
    await alive('its detail');
    await toTop(c);
    await press(c, 'VOLVER AL PANEL');
    await toTop(c);
    await alive('back');
    await c.shot('back');
    await must('POST', `/remote-sessions/${id}/close`, { token: ctx.technician.token });
    check(r, 'no exception nor overflow', clean(c));
    await c.page.close();
  },

  async F(r) {
    r.title = 'widths and keyboard';
    const device = await readyDevice(`APP F ${tag}`);
    await report(device, PARTIAL);
    await must('POST', '/support-requests', { token: device.token });
    const c = await consoleOf(ctx.technician, 'F');
    for (const width of (args.widths ?? '1440,1024,768,420,360').split(',').map(Number)) {
      await c.resize(width, 900);
      await openDetail(c, device);
      await says(c, 'Instaladas (2)');
      await scrollTo(c, 'Instaladas (2)');
      await c.shot(`${width}-detail`);
      const sideways = await c.page.eval('document.documentElement.scrollWidth > innerWidth');
      await toTop(c);
      await press(c, 'VOLVER AL PANEL');
      check(r, `${width} px`, clean(c) && !sideways);
      await reload(c);
    }
    await c.resize(360, 800);
    const label = `Ver aplicaciones de APP F ${tag}`;
    await until('its button', async () => { await wheel(c, 200); return (await buttons(c)).some((b) => b.visible && b.label === label); }, 30000);
    await press(c, label);
    await says(c, 'Instaladas (2)');
    await c.shot('360-dialog');
    check(r, '360 px, the dialog', clean(c));
    const order = [];
    for (const wanted of ['Actualizar aplicaciones', 'CERRAR']) order.push(await tabTo(c, wanted, 4) ? wanted : `not ${wanted}: ${await focused(c)}`);
    check(r, 'Tab reaches ACTUALIZAR and CERRAR', order.join() === 'Actualizar aplicaciones,CERRAR', order.join(' / '));
    await c.page.close();
  },
};

run(scenarios, {
  async prepare(only) {
    ctx.technician = await account(`Tecnico Pruebas ${tag}`, 'tecnico');
    if (only.length) await ctx.startTablet();
  },
}).catch((error) => { console.error(error.message); process.exit(1); });
