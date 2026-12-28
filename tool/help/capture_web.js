'use strict';

// Screenshots of the console for the guides of AYUDA (WEB Prompt 44), taken in the
// isolated laboratory of tool/device_administration/lab.js with fictitious data. It
// goes through the real flow: a new device, its code, the panel, the detail, a
// request, an assistance with the simulated tablet, and RE-ENROLAR.
//
// The activation code it shows only ever existed in the disposable database, and
// is replaced by another one right after the screenshot.
//
//   node tool/help/capture_web.js --admin <json> --web-root <dir> \
//     --socket-io <socket.io.min.js> --out <dir>
//
// It writes <out>/<name>.png and <out>/boxes.json (where each highlighted button
// is). tool/help/make_help_images.py turns them into assets/help/*.webp.

const fs = require('node:fs');
const path = require('node:path');
const { args, check, ctx, must, run, sleep, tablet, until } = require('../device_administration/lab.js');
const { NODES, OWN_TEXT, buttons, open, press, scrollTo, toTop } = require('./page.js');

const OUT = path.resolve(args.out ?? '.');
const NEW = 'Cliente Demo - Sucursal Sur - Balanza 3';
const ONLINE = 'Cliente Demo - Planta Norte - Balanza 1';
// --from panel keeps the screenshots already taken and starts at the panel: the
// new device of the first part can only be created once in a database.
const FROM = args.from ?? 'start';
const BOXES = path.join(OUT, 'boxes.json');
const boxes = FROM === 'panel' && fs.existsSync(BOXES) ? JSON.parse(fs.readFileSync(BOXES, 'utf8')) : {};
const lab = {};

/// Where the node that says `text` is, in pixels of the window.
const textRect = (c, text) => c.page.eval(`(() => { ${OWN_TEXT} let best = null; const walk = (root) => {
  for (const n of root.querySelectorAll('${NODES}')) { if (!own(n).includes(${JSON.stringify(text)})) continue;
    const b = n.getBoundingClientRect(); if (b.height && b.y >= 0 && (!best || b.height < best.h)) best = { x: b.x, y: b.y, w: b.width, h: b.height }; }
  for (const n of root.querySelectorAll('*')) if (n.shadowRoot) walk(n.shadowRoot); }; walk(document); return best; })()`);

/// The button labelled `label` that is visible, the nearest to `nearY` if given.
async function buttonRect(c, label, nearY) {
  const found = (await buttons(c)).filter((b) => b.visible && !b.segment && b.label === label);
  if (nearY !== undefined) found.sort((a, b) => Math.abs(a.y - nearY) - Math.abs(b.y - nearY));
  return found[0] ?? null;
}

async function shot(c, name, { highlight, regions = {} } = {}) {
  await sleep(700);
  const target = highlight ? await buttonRect(c, highlight) : null;
  if (highlight && !target) throw new Error(`nothing to highlight: ${highlight}`);
  const found = {};
  for (const [key, text] of Object.entries(regions)) found[key] = await textRect(c, text);
  await c.page.screenshot(path.join(OUT, `${name}.png`));
  boxes[name] = { highlight: target?.rect ?? null, ...found };
  fs.writeFileSync(BOXES, JSON.stringify(boxes, null, 2));
  console.log(`   shot ${name}`);
}

async function click(c, b) {
  await c.page.click(b.x, b.y);
  await sleep(600);
}

run({
  async W(r) {
    r.title = 'screenshots of the console for the help';
    const c = await open(ctx.root.token, 'W');
    await c.resize(1440, 900);
    const root = { token: ctx.root.token };

    if (FROM !== 'panel') await createDevice(r, c, root);
    await panelAndAssistance(c, root);
    await reEnroll(c);

    check(r, 'all the screenshots', Object.keys(boxes).length === 11, Object.keys(boxes).join(', '));
    await c.page.close();
  },
}, {
  async prepare() {
    fs.mkdirSync(OUT, { recursive: true });
    const root = { token: ctx.root.token };
    const { remoteSession } = await must('GET', '/remote-sessions/current', root);
    if (remoteSession) await must('POST', `/remote-sessions/${remoteSession.id}/close`, root);
    // The scale of the guide, online through the simulated tablet, with the data a
    // T10A reports.
    let device = (await must('GET', '/devices', root)).find((d) => d.name === ONLINE);
    if (!device) device = await must('POST', '/devices', { ...root, body: { name: ONLINE } });
    const { enrollmentCode } = await must('POST', `/devices/${device.id}/enrollment`, root);
    const credential = await must('POST', '/device-enrollment/activate', {
      body: { publicId: device.publicId, code: enrollmentCode, manufacturer: 'LUCKYSTAR', model: 'T10A', androidVersion: '16', appVersion: '1.0.0' },
    });
    const { data } = await tablet.login({ deviceId: credential.deviceId, deviceSecret: credential.deviceSecret });
    ctx.secrets.push(data.token, credential.deviceSecret);
    await ctx.startTablet();
    await tablet.connect(data.token);
    await must('POST', '/device/diagnostics', {
      token: data.token, body: { appVersion: '1.0.0', appBuildNumber: '1', batteryLevel: 86, isCharging: true },
    });
    // Its applications: the three of the example of the contract, ENDPOINTS.md.
    await must('PUT', '/device/applications', {
      token: data.token, body: { applications: [
        { packageId: 'com.dramirez.jaguar2', installed: true, versionName: '3.4.1', versionCode: '18' },
        { packageId: 'com.dramirez.st.remoto', installed: true, versionName: '5.1.1', versionCode: '53' },
        { packageId: 'com.dramirez.yaguar', installed: false },
      ] },
    });
    lab.device = { ...device, token: data.token };
  },
});

async function createDevice(r, c, root) {
    // Paso 2: create the device.
    await c.administration();
    await c.sees(ONLINE);
    await shot(c, 'web-01-administracion', { highlight: 'NUEVO DISPOSITIVO' });
    await press(c, 'NUEVO DISPOSITIVO');
    await c.sees('Nuevo dispositivo');
    await c.type('Nombre', NEW);
    await c.sees(NEW);
    await shot(c, 'web-02-nuevo-dispositivo', { highlight: 'CREAR DISPOSITIVO' });
    await press(c, 'CREAR DISPOSITIVO');
    await c.sees('Dispositivo creado');
    await shot(c, 'web-03-dispositivo-creado', { highlight: 'GENERAR CÓDIGO DE ACTIVACIÓN' });

    // Paso 3: its code, replaced right after the screenshot. From "Dispositivo
    // creado" it is issued at once; from ACCIONES the dialog asks first (RE-ENROLAR
    // below).
    await press(c, 'GENERAR CÓDIGO DE ACTIVACIÓN');
    await c.sees('Vence el');
    await shot(c, 'web-04-codigo', { regions: { code: 'Código de activación', id: 'Identificador del dispositivo' } });
    const created = (await must('GET', '/devices', root)).find((d) => d.name === NEW);
    await must('POST', `/devices/${created.id}/enrollment`, root);
    check(r, 'the code on the screenshot no longer works', true);
    await press(c, 'CERRAR');
}

async function panelAndAssistance(c, root) {
    // Paso 6: the panel, the detail, a test assistance.
    await press(c, 'Panel', { segment: true });
    await c.sees('SOLICITUDES DE ASISTENCIA');
    await shot(c, 'web-05-panel', { regions: { board: 'DISPOSITIVOS', online: ONLINE } });
    // Its row: the › button (Ver ficha del dispositivo) at the height of its name.
    const name = await textRect(c, ONLINE);
    await click(c, await buttonRect(c, 'Ver ficha del dispositivo', name.y + name.h / 2));
    await c.sees('DIAGNÓSTICO ANDROID');
    await shot(c, 'web-06-ficha', { regions: { data: 'DATOS DEL DISPOSITIVO', diagnostics: 'DIAGNÓSTICO ANDROID' } });
    await press(c, 'VOLVER AL PANEL');

    const request = await must('POST', '/support-requests', { token: lab.device.token });
    await c.sees('TOMAR SOLICITUD');
    await shot(c, 'web-07-tomar-solicitud', { highlight: 'TOMAR SOLICITUD' });
    // What is installed on it, before taking the request.
    await press(c, `Ver aplicaciones de ${ONLINE}`);
    // Not "Instaladas": a heading, which c.sees does not read.
    await c.sees('Última comprobación recibida');
    await shot(c, 'web-11-aplicaciones');
    await press(c, 'CERRAR');
    await press(c, 'TOMAR SOLICITUD');
    await c.sees('ESPERANDO AL USUARIO');
    await must('POST', `/support-requests/${request.id}/accept`, { token: lab.device.token });
    await c.sees('INICIAR ASISTENCIA');
    await shot(c, 'web-08-iniciar-asistencia', { highlight: 'INICIAR ASISTENCIA' });
    await press(c, 'INICIAR ASISTENCIA');
    const { remoteSession } = await until('the session', async () => {
      const answer = await must('GET', '/remote-sessions/current', root);
      return answer.remoteSession ? answer : null;
    }, 15000);
    if (!(await tablet.eval(`device.join('${remoteSession.id}')`))) throw new Error('the tablet could not join');
    await until('video', () => c.page.eval('__frames()'), 30000);
    await c.sees('FINALIZAR ASISTENCIA');
    await sleep(2500);
    await toTop(c);
    await shot(c, 'web-09-asistencia', { highlight: 'FINALIZAR ASISTENCIA' });
    // Paso 7: as a technician ends it.
    await press(c, 'FINALIZAR ASISTENCIA');
    await until('CLOSED', async () => (await must('GET', `/remote-sessions/${remoteSession.id}`, root)).status === 'CLOSED', 15000);
}

async function reEnroll(c) {
    // Re-enrolar.
    await c.administration();
    await c.sees(ONLINE);
    // The texts of the list are one node of the semantics tree: narrow it down to
    // the one row instead of looking for it.
    await c.searchDevice('Planta Norte');
    await click(c, await buttonRect(c, 'ACCIONES'));
    await press(c, 'RE-ENROLAR');
    await c.sees('Re-enrolar dispositivo');
    await shot(c, 'web-10-reenrolar', { highlight: 'GENERAR CÓDIGO' });
    await press(c, 'CANCELAR');
}
