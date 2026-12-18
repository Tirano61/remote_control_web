'use strict';

// The little of the Chrome DevTools Protocol the scenarios need. No dependency:
// Node 22+ has WebSocket and fetch.

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/// A Chrome of its own: headless, with a throwaway profile. The user's browser
/// is never touched.
async function launchChrome({ executable, flags = [] }) {
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'rc-watchdog-'));
  const child = spawn(executable, [
    '--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', '--disable-extensions',
    '--disable-sync', '--disable-component-update', '--window-size=1280,1000',
    ...flags, 'about:blank',
  ], { stdio: 'ignore' });
  const portFile = path.join(profile, 'DevToolsActivePort');
  for (let i = 0; i < 100 && !fs.existsSync(portFile); i++) await sleep(100);
  await sleep(200);
  const port = fs.readFileSync(portFile, 'utf8').split('\n')[0].trim();
  const base = `http://127.0.0.1:${port}`;
  const prepared = async (page, close) => {
    page.close = close;
    await page.send('Page.enable');
    await page.send('Runtime.enable');
    await page.send('Network.enable');
    return page;
  };
  let browser;
  return {
    version: (await (await fetch(`${base}/json/version`)).json()).Browser,
    async newPage() {
      const target = await (await fetch(`${base}/json/new?about:blank`, { method: 'PUT' })).json();
      return prepared(await connect(target.webSocketDebuggerUrl), async () => { await fetch(`${base}/json/close/${target.id}`).catch(() => {}); });
    },
    /// A profile of its own, like an incognito window: its pages share storage
    /// with each other and with nobody else.
    async newContext() {
      browser ??= await connect((await (await fetch(`${base}/json/version`)).json()).webSocketDebuggerUrl);
      const { browserContextId } = await browser.send('Target.createBrowserContext');
      return {
        async newPage() {
          const { targetId } = await browser.send('Target.createTarget', { url: 'about:blank', browserContextId });
          const page = await connect(`ws://127.0.0.1:${port}/devtools/page/${targetId}`);
          // The tab in front of this context, as a click on it would leave it.
          page.bringToFront = () => browser.send('Target.activateTarget', { targetId });
          return prepared(page, async () => { await browser.send('Target.closeTarget', { targetId }).catch(() => {}); });
        },
      };
    },
    async close() {
      child.kill();
      await sleep(800);
      fs.rmSync(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 300 });
    },
  };
}

async function connect(url) {
  const ws = new WebSocket(url);
  await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; });
  const pending = new Map();
  const listeners = new Map();
  let nextId = 0;
  ws.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    if (message.id) {
      const { resolve, reject } = pending.get(message.id);
      pending.delete(message.id);
      if (message.error) reject(new Error(message.error.message)); else resolve(message.result);
      return;
    }
    for (const listener of listeners.get(message.method) ?? []) listener(message.params);
  };
  const page = {
    send: (method, params = {}) => new Promise((resolve, reject) => {
      const id = ++nextId;
      pending.set(id, { resolve, reject });
      ws.send(JSON.stringify({ id, method, params }));
    }),
    on(method, listener) {
      listeners.set(method, [...(listeners.get(method) ?? []), listener]);
    },
    async eval(expression) {
      const { result, exceptionDetails } = await page.send('Runtime.evaluate', {
        expression, awaitPromise: true, returnByValue: true,
      });
      if (exceptionDetails) {
        throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
      }
      return result.value;
    },
    async screenshot(file) {
      const { data } = await page.send('Page.captureScreenshot', { format: 'png' });
      fs.writeFileSync(file, Buffer.from(data, 'base64'));
    },
    async click(x, y) {
      for (const type of ['mouseMoved', 'mousePressed', 'mouseReleased']) {
        await page.send('Input.dispatchMouseEvent', {
          type, x, y, button: type === 'mouseMoved' ? 'none' : 'left', clickCount: 1,
        });
      }
    },
  };
  return page;
}

module.exports = { launchChrome, sleep };
