'use strict';

// La consola de produccion en un Chrome real, servida por el Nginx del laboratorio
// (lab.sh) con la configuracion de referencia. Se ejecuta en Windows mientras el
// laboratorio sigue en marcha: WSL publica sus puertos 80 y 443 en localhost.
//
//   node infra/web/lab/browser-check.js --out <directorio> [--chrome <chrome.exe>]
//          [--invalid <directorio de una compilacion production sin BACKEND_BASE_URL>]
//
// Comprueba, dos veces (con la CSP candidata en modo informe, como la sirve Nginx, y
// forzada, reescribiendo la cabecera en el navegador):
//   * que Flutter arranca y pinta, y que recargar una ruta da la consola;
//   * que no queda ningun service worker registrado;
//   * a que hosts pide cosas (CanvasKit, del propio sitio);
//   * que RTCPeerConnection, RTCDataChannel y un <video> con srcObject funcionan con
//     esas cabeceras (un lazo local: dos conexiones en la misma pagina);
//   * que avisos de CSP aparecen.
// Con --invalid, ademas, que una compilacion production sin URL muestra el error.
//
// No inicia sesion: el backend de produccion todavia no tiene DNS.

const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { launchChrome, sleep } = require('../../../tool/webrtc_watchdog/cdp.js');

const SITE = 'soporte.balanzashook.com.ar';
const ORIGIN = `https://${SITE}`;

const args = Object.fromEntries(process.argv.slice(2).reduce((pairs, value, index, all) =>
  (value.startsWith('--') ? [...pairs, [value.slice(2), all[index + 1]]] : pairs), []));
const out = args.out ?? fail('falta --out');
const chrome = args.chrome ?? 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
fs.mkdirSync(out, { recursive: true });

function fail(message) { console.error(message); process.exit(2); }

let failures = 0;
function check(name, ok, detail = '') {
  console.log(`${ok ? 'ok   ' : 'FALLO'} ${name}${detail ? ` — ${detail}` : ''}`);
  if (!ok) failures++;
}

const WEBRTC_LOOP = `(async () => {
  const deadline = (ms, what) => new Promise((_, reject) => setTimeout(() => reject(new Error(what)), ms));
  const canvas = document.createElement('canvas');
  canvas.width = 160; canvas.height = 120;
  const context = canvas.getContext('2d');
  let n = 0;
  const painter = setInterval(() => { context.fillStyle = 'hsl(' + (n++ * 15) + ',80%,50%)'; context.fillRect(0, 0, 160, 120); }, 40);
  const pc1 = new RTCPeerConnection(), pc2 = new RTCPeerConnection();
  pc1.onicecandidate = (e) => e.candidate && pc2.addIceCandidate(e.candidate);
  pc2.onicecandidate = (e) => e.candidate && pc1.addIceCandidate(e.candidate);
  const control = pc1.createDataChannel('control');
  const message = new Promise((resolve) => { pc2.ondatachannel = (e) => { e.channel.onmessage = (m) => resolve(m.data); }; });
  const track = new Promise((resolve) => { pc2.ontrack = (e) => resolve(e.streams[0] ?? new MediaStream([e.track])); });
  const stream = canvas.captureStream(25);
  stream.getTracks().forEach((t) => pc1.addTrack(t, stream));
  control.onopen = () => control.send('tap 0.5 0.5');
  await pc1.setLocalDescription(await pc1.createOffer());
  await pc2.setRemoteDescription(pc1.localDescription);
  await pc2.setLocalDescription(await pc2.createAnswer());
  await pc1.setRemoteDescription(pc2.localDescription);
  try {
    const remote = await Promise.race([track, deadline(15000, 'sin pista de video')]);
    const video = document.createElement('video');
    video.muted = true; video.playsInline = true; video.srcObject = remote;
    document.body.appendChild(video);
    await video.play();
    const frames = await Promise.race([new Promise((resolve) => {
      let count = 0;
      const next = () => { if (++count >= 10) resolve(count); else video.requestVideoFrameCallback(next); };
      video.requestVideoFrameCallback(next);
    }), deadline(15000, 'el video no avanza')]);
    const data = await Promise.race([message, deadline(15000, 'sin mensaje por el DataChannel')]);
    return { ok: true, frames, data, width: video.videoWidth, state: pc1.connectionState };
  } catch (error) {
    return { ok: false, error: String(error), state: pc1.connectionState };
  } finally {
    clearInterval(painter); pc1.close(); pc2.close();
  }
})()`;

async function flutterPainted(page) {
  for (let i = 0; i < 60; i++) {
    // Flutter dibuja dentro de shadow roots: se buscan los <canvas> en todos.
    const painted = await page.eval(`(() => {
      const view = document.querySelector('flutter-view');
      const canvases = (root) => [...root.querySelectorAll('*')].flatMap((element) =>
        [...(element.tagName === 'CANVAS' ? [element] : []), ...(element.shadowRoot ? canvases(element.shadowRoot) : [])]);
      return !!view && canvases(view).some((canvas) => canvas.width > 0 && canvas.height > 0);
    })()`).catch(() => false);
    if (painted) return true;
    await sleep(500);
  }
  return false;
}

async function run(browser, mode) {
  const page = await browser.newPage();
  const hosts = new Set();
  const requests = [];
  const exceptions = [];
  const logs = [];
  page.on('Network.requestWillBeSent', ({ request }) => {
    if (!request.url.startsWith('data:') && !request.url.startsWith('blob:')) {
      hosts.add(new URL(request.url).host);
      requests.push(request.url);
    }
  });
  page.on('Runtime.exceptionThrown', ({ exceptionDetails }) =>
    exceptions.push(exceptionDetails.exception?.description ?? exceptionDetails.text));
  page.on('Log.entryAdded', ({ entry }) => logs.push(`${entry.level} ${entry.source}: ${entry.text}`));
  await page.send('Log.enable');
  await page.send('Page.addScriptToEvaluateOnNewDocument', { source: `
    window.__csp = [];
    document.addEventListener('securitypolicyviolation', (e) =>
      window.__csp.push(e.disposition + ' ' + e.effectiveDirective + ' ' + e.blockedURI));
  ` });

  if (mode === 'forzada') {
    // La misma politica, pero como Content-Security-Policy: bloquea de verdad.
    await page.send('Fetch.enable', { patterns: [{ urlPattern: `${ORIGIN}/*`, resourceType: 'Document', requestStage: 'Response' }] });
    page.on('Fetch.requestPaused', async (event) => {
      const headers = event.responseHeaders.map(({ name, value }) =>
        (name.toLowerCase() === 'content-security-policy-report-only' ? { name: 'Content-Security-Policy', value } : { name, value }));
      const { body, base64Encoded } = await page.send('Fetch.getResponseBody', { requestId: event.requestId });
      await page.send('Fetch.fulfillRequest', {
        requestId: event.requestId, responseCode: event.responseStatusCode, responseHeaders: headers,
        body: base64Encoded ? body : Buffer.from(body).toString('base64'),
      });
    });
  }

  await page.send('Page.navigate', { url: `${ORIGIN}/` });
  check(`[${mode}] Flutter arranca y pinta`, await flutterPainted(page));
  await sleep(1500);
  await page.screenshot(path.join(out, `consola-${mode}.png`));

  const workers = await page.eval('navigator.serviceWorker.getRegistrations().then((r) => r.length)');
  check(`[${mode}] ningun service worker registrado`, workers === 0, `${workers}`);
  check(`[${mode}] CanvasKit desde el propio sitio`,
    requests.some((u) => u.startsWith(`${ORIGIN}/canvaskit/`)) && !requests.some((u) => u.includes('flutter-canvaskit')));
  const foreign = [...hosts].filter((h) => h !== SITE);
  check(`[${mode}] solo el sitio y las fuentes de Google`, foreign.every((h) => h === 'fonts.gstatic.com'), foreign.join(', '));

  const loop = await page.eval(WEBRTC_LOOP);
  check(`[${mode}] WebRTC: video y DataChannel con estas cabeceras`, loop.ok,
    loop.ok ? `${loop.frames} fotogramas ${loop.width}px, mensaje "${loop.data}", ${loop.state}` : loop.error);

  const csp = await page.eval('window.__csp');
  const blocked = csp.filter((v) => v.startsWith('enforce'));
  check(`[${mode}] avisos de la CSP`, mode === 'informe' || blocked.length === 0,
    csp.length ? [...new Set(csp)].join(' | ') : 'ninguno');
  check(`[${mode}] sin excepciones de JavaScript`, exceptions.length === 0, exceptions.slice(0, 3).join(' | '));

  // Control: la politica esta de verdad en vigor. Un <script> en linea se bloquea con
  // la forzada y solo se avisa con la de informe.
  const control = await page.eval(`new Promise((resolve) => {
    document.addEventListener('securitypolicyviolation', (e) => resolve({ ran: !!window.__inline, disposition: e.disposition }), { once: true });
    const script = document.createElement('script');
    script.textContent = 'window.__inline = true';
    document.body.appendChild(script);
    setTimeout(() => resolve({ ran: !!window.__inline, disposition: 'ninguna' }), 3000);
  })`);
  check(`[${mode}] (control: la CSP esta en vigor)`, mode === 'forzada'
    ? !control.ran && control.disposition === 'enforce' : control.ran && control.disposition === 'report',
  `script en linea ${control.ran ? 'ejecutado' : 'bloqueado'}, ${control.disposition}`);

  await page.send('Page.navigate', { url: `${ORIGIN}/dispositivos/132-491-092` });
  check(`[${mode}] recargar una ruta de la aplicacion da la consola`, await flutterPainted(page));

  fs.writeFileSync(path.join(out, `red-${mode}.txt`), requests.join('\n'));
  fs.writeFileSync(path.join(out, `log-${mode}.txt`), logs.join('\n'));
  await page.close();
  return csp;
}

async function invalidBuild(browser, dir) {
  // Un servidor estatico minimo, solo para esta comprobacion.
  const types = { '.html': 'text/html', '.js': 'application/javascript', '.json': 'application/json', '.wasm': 'application/wasm' };
  const server = http.createServer((req, res) => {
    const file = path.join(dir, decodeURIComponent(new URL(req.url, 'http://x').pathname));
    const target = file.startsWith(dir) && fs.existsSync(file) && fs.statSync(file).isFile() ? file : path.join(dir, 'index.html');
    res.writeHead(200, { 'Content-Type': types[path.extname(target)] ?? 'application/octet-stream' });
    fs.createReadStream(target).pipe(res);
  });
  await new Promise((resolve) => server.listen(5199, '127.0.0.1', resolve));
  const page = await browser.newPage();
  const requests = [];
  page.on('Network.requestWillBeSent', ({ request }) => requests.push(request.url));
  await page.send('Page.navigate', { url: 'http://127.0.0.1:5199/' });
  check('[sin URL] Flutter arranca y pinta', await flutterPainted(page));
  await sleep(1500);
  await page.screenshot(path.join(out, 'compilacion-invalida.png'));
  check('[sin URL] no pide nada a ningun backend', !requests.some((u) => u.includes(':3000') || u.includes('api-soporte')),
    requests.filter((u) => !u.startsWith('http://127.0.0.1:5199')).join(', ') || 'solo el propio servidor y fuentes');
  await page.close();
  server.close();
}

(async () => {
  const browser = await launchChrome({
    executable: chrome,
    flags: [`--host-resolver-rules=MAP ${SITE} 127.0.0.1`, '--ignore-certificate-errors'],
  });
  console.log(browser.version);
  try {
    const reported = await run(browser, 'informe');
    await run(browser, 'forzada');
    fs.writeFileSync(path.join(out, 'csp-informe.txt'), reported.join('\n'));
    if (args.invalid) await invalidBuild(browser, path.resolve(args.invalid));
  } finally {
    await browser.close();
  }
  console.log(`\n${failures} fallo(s). Capturas en ${out}`);
  process.exit(failures ? 1 : 0);
})();
