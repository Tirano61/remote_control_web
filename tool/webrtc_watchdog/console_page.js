'use strict';

// The technician console in a page of its own, as the scenarios see it: what it
// logs in debug, what it asks for, what is on screen and what a person presses.
// Shared by tool/webrtc_watchdog and tool/ice_turn.

const path = require('node:path');
const { sleep } = require('./cdp.js');

/// Loads the console from nothing: what it knows comes from the backend.
///
/// `before` is source that runs in the page before the application does.
async function openConsole({
  chrome, web, proxyPort, token, out, shotPrefix, before = '', keepFrames = false,
}) {
  const page = await chrome.newPage();
  const c = { page, t0: Date.now(), log: [], requests: [], offers: 0, frames: [], shots: 0 };
  page.on('Runtime.consoleAPICalled', ({ args: values }) => {
    const text = values.map((v) => v.value ?? '').join(' ');
    if (!text.includes('[remote_control_web]')) return;
    c.log.push({ at: Date.now() - c.t0, text: text.replace('[remote_control_web] ', '').trim() });
  });
  page.on('Network.requestWillBeSent', ({ request }) => {
    if (!request.url.startsWith(`http://127.0.0.1:${proxyPort}/`) || request.method === 'OPTIONS') return;
    c.requests.push(`${request.method} ${new URL(request.url).pathname}`);
  });
  page.on('Network.webSocketFrameSent', ({ response }) => {
    if (response.payloadData.includes('"webrtc:offer"')) c.offers++;
    // In memory, to look for what must not be in them. Never written.
    if (keepFrames) c.frames.push(response.payloadData);
  });
  // The token goes where the console kept it up to WEB Prompt 39, which it still
  // reads once; after the first answer of the backend it keeps it with its owner.
  // It takes the place of any other session of the same profile. Without a token
  // the console opens with whatever the profile already had.
  if (token) {
    await page.send('Page.navigate', { url: `${web}/favicon.png` });
    await sleep(300);
    await page.eval(`localStorage.removeItem('remote_control_web.user_session'); localStorage.setItem('remote_control_web.user_token', ${JSON.stringify(JSON.stringify(token))})`);
  }
  if (before) await page.send('Page.addScriptToEvaluateOnNewDocument', { source: before });
  c.t0 = Date.now();
  await page.send('Page.navigate', { url: `${web}/` });

  // The screen as the technician reads it: Flutter's semantics tree.
  c.text = () => page.eval(`(() => {
    const out = [];
    const walk = (root) => {
      const placeholder = root.querySelector('flt-semantics-placeholder');
      if (placeholder) placeholder.click();
      for (const node of root.querySelectorAll('*')) {
        if (node.tagName.toLowerCase() === 'flt-semantics') {
          const label = node.getAttribute('aria-label');
          if (label) out.push(label);
          for (const child of node.childNodes) {
            if (child.nodeType === 3) out.push(child.data);
            else if (child.tagName === 'SPAN') out.push(child.textContent);
          }
        }
        if (node.shadowRoot) walk(node.shadowRoot);
      }
    };
    walk(document);
    return out.join('\\n');
  })()`);
  c.find = (label) => page.eval(`(() => {
      let best = null;
      const walk = (root) => {
        for (const node of root.querySelectorAll('*')) {
          if (node.tagName.toLowerCase() === 'flt-semantics' &&
              ((node.getAttribute('aria-label') ?? '') + ' ' + node.textContent).includes(${JSON.stringify(label)}) &&
              (node.getAttribute('role') === 'button' || node.hasAttribute('flt-tappable') || node.getAttribute('role') === 'tab')) {
            const r = node.getBoundingClientRect();
            if (!best || r.width * r.height < best.w * best.h) best = { x: r.x + r.width / 2, y: r.y + r.height / 2, w: r.width, h: r.height };
          }
          if (node.shadowRoot) walk(node.shadowRoot);
        }
      };
      walk(document);
      return best && best.y > 0 && best.y < innerHeight ? best : null;
    })()`);
  c.scroll = (deltaY) => page.send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: 300, y: 850, deltaX: 0, deltaY });
  /// Whichever of `labels` is there.
  c.press = async (...labels) => {
    const look = async () => {
      for (const label of labels) {
        const box = await c.find(label);
        if (box) return box;
      }
      return null;
    };
    let box = await look();
    // Below the fold: the semantics tree only holds what is on screen.
    for (let i = 0; !box && i < 8; i++) {
      await c.scroll(300);
      await sleep(400);
      box = await look();
    }
    if (!box) throw new Error(`no button: ${labels.join(' / ')}`);
    await page.click(box.x, box.y);
    await sleep(400);
  };
  /// The page of the assisted device says VER ASISTENCIA, the one of any other
  /// VOLVER A LA ASISTENCIA, and which one was opened depends on the list.
  c.backToAssistance = () => c.press('VOLVER A LA ASISTENCIA', 'VER ASISTENCIA');
  c.saw = (pattern, since = 0) => c.log.find((l) => l.at >= since && pattern.test(l.text));
  c.all = (pattern) => c.log.filter((l) => pattern.test(l.text));
  c.reads = () => c.requests.filter((r) => r === 'GET /remote-sessions/current').length;
  c.now = () => Date.now() - c.t0;
  c.shot = (name) => page.screenshot(path.join(out, `${shotPrefix}-${++c.shots}-${name}.png`));
  return c;
}

async function until(what, check, timeoutMs = 60000) {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    const value = await check();
    if (value) return value;
    if (Date.now() > deadline) throw new Error(`never happened: ${what}`);
    await sleep(100);
  }
}

module.exports = { openConsole, until };
