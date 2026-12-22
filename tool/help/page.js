'use strict';

// How the help laboratory reads and uses the console: Flutter's semantics tree,
// where a heading is a real <h1>-<h6> element and a chip is a checkbox. Shared by
// scenarios.js and capture_web.js, on tool/device_administration/lab.js.

const { args, open: openConsole, sleep, until } = require('../device_administration/lab.js');

// --- the page ----------------------------------------------------------------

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
      x: b.x + b.width / 2, y: b.y + b.height / 2, top: b.y, visible: b.width > 0 && b.y > 0 && b.y < innerHeight,
      rect: { x: b.x, y: b.y, w: b.width, h: b.height } });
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
/// Tab until the focus is on `label` (or on what `label(text)` accepts).
async function tabTo(c, label, limit = 30) {
  const wanted = typeof label === 'function' ? label : (text) => text === label;
  for (let i = 0; i < limit; i++) {
    await key(c, 'Tab', 'Tab', 9);
    if (wanted(await focused(c))) return true;
  }
  return false;
}

/// No overflow nor exception printed by the page (a debug build prints them).
const clean = (c) => !c.printed.some((line) => /EXCEPTION|overflowed by|RenderFlex/.test(line));

/// The rectangle of the button labelled `label` (or containing it), in pixels of
/// the window: for the highlights of the screenshots.
async function rectOf(c, label, { exact = true } = {}) {
  const all = await buttons(c);
  const hit = all.find((b) => b.visible && (exact ? b.label === label : b.label.includes(label)));
  return hit ? hit.rect : null;
}

module.exports = {
  NODES, OWN_TEXT, buttons, clean, focused, headings, inView, key, open, openHelp, press, recordNetwork, rectOf,
  scrollTo, tabTo, toTop, visibleText,
};
