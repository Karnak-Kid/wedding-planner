// Isolated Chrome tab and starter plan for optional production web checks.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { access, mkdtemp, readFile, rm } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { StringDecoder } from 'node:string_decoder';
import { setTimeout as delay } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';

const build = fileURLToPath(new URL('../build/web/', import.meta.url));
const types = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json',
  '.wasm': 'application/wasm', '.ttf': 'font/ttf', '.otf': 'font/otf',
  '.woff2': 'font/woff2', '.png': 'image/png', '.svg': 'image/svg+xml' };
const saveKey = 'studio.everafter.plan.v1';
async function chromePath() {
  if (process.env.CHROME_EXECUTABLE) return process.env.CHROME_EXECUTABLE;
  const dirs = process.env.PATH?.split(path.delimiter).filter(Boolean) ?? [];
  const locations = process.platform === 'win32'
    ? [process.env.ProgramFiles, process.env['ProgramFiles(x86)'], process.env.LOCALAPPDATA]
      .filter(Boolean).map(dir => path.join(dir, 'Google/Chrome/Application/chrome.exe'))
    : process.platform === 'darwin'
      ? ['/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', '/Applications/Chromium.app/Contents/MacOS/Chromium']
      : [];
  const names = process.platform === 'win32' ? ['chrome.exe', 'chromium.exe']
    : ['google-chrome', 'google-chrome-stable', 'chromium', 'chromium-browser'];
  for (const candidate of [...locations, ...dirs.flatMap(dir => names.map(name => path.join(dir, name)))]) {
    try { await access(candidate); return candidate; } catch { /* Try the next install. */ }
  }
  throw new Error('Chrome was not found. Set CHROME_EXECUTABLE to its executable path.');
}

function releaseServer(currentBuild) {
  return createServer(async (req, res) => {
    try {
      const requestPath = decodeURIComponent(new URL(req.url, 'http://localhost').pathname);
      const root = currentBuild();
      const filename = path.resolve(root, '.' + (requestPath === '/' ? '/index.html' : requestPath));
      const relative = path.relative(root, filename);
      assert(relative && !relative.startsWith('..') && !path.isAbsolute(relative));
      const bytes = await readFile(filename);
      res.writeHead(200, { 'Content-Type': types[path.extname(filename)] ?? 'application/octet-stream',
        'Cache-Control': 'no-store' });
      res.end(bytes);
    } catch { res.writeHead(404).end(); }
  });
}

// Chrome's debugging pipe carries NUL-delimited CDP messages and never exposes
// a debugger on a network port. Start and close only our own browser process.
function launchChrome(exe, profile) {
  const child = spawn(exe, ['--headless=new', '--remote-debugging-pipe', '--no-first-run',
    '--no-default-browser-check', '--disable-background-networking', '--disable-component-update',
    '--enable-unsafe-swiftshader', '--user-data-dir=' + profile, 'about:blank'],
  { windowsHide: true, stdio: ['ignore', 'ignore', 'pipe', 'pipe', 'pipe'] });
  let diagnostics = '';
  child.stderr.setEncoding('utf8').on('data', chunk => {
    diagnostics = (diagnostics + chunk).slice(-2048);
  });
  const [outgoing, incoming] = child.stdio.slice(3);
  const pending = new Map();
  const errors = [];
  const events = new Map();
  let nextId = 0, tail = '', stopped;
  function stop(reason) {
    stopped ??= reason;
    for (const finish of pending.values()) finish({ error: { message: stopped.message } });
    pending.clear();
  }
  const decoder = new StringDecoder('utf8');
  incoming.on('data', chunk => {
    const parts = (tail + decoder.write(chunk)).split('\0');
    tail = parts.pop();
    for (const line of parts) {
      if (!line) continue;
      let event;
      try { event = JSON.parse(line); } catch (error) { stop(error); return; }
      if (event.method === 'Runtime.exceptionThrown') errors.push(event.params.exceptionDetails.text);
      if (events.has(event.method)) events.set(event.method, event.params);
      pending.get(event.id)?.(event);
    }
  });
  outgoing.on('error', stop);
  incoming.on('error', stop);
  child.on('error', stop);
  const closed = new Promise(resolve => child.once('close', code => {
    stop(new Error('Chrome exited with code ' + code + '\n' + diagnostics)); resolve();
  }));
  function send(method, params = {}, sessionId) {
    if (stopped) return Promise.reject(stopped);
    return new Promise((resolve, reject) => {
      const id = ++nextId;
      const timer = setTimeout(() => {
        pending.delete(id);
        reject(new Error('Chrome timed out on ' + method + '\n' + diagnostics));
      }, 15000);
      pending.set(id, event => {
        clearTimeout(timer); pending.delete(id);
        if (event.error) reject(new Error(method + ': ' + event.error.message));
        else resolve(event.result);
      });
      outgoing.write(JSON.stringify({ id, method, params, sessionId }) + '\0');
    });
  }
  return { send, errors, events, async close() {
    const watchdog = setTimeout(() => child.kill('SIGKILL'), 2500);
    try { await send('Browser.close').catch(() => {}); await closed; }
    finally { clearTimeout(watchdog); }
  } };
}

export async function until(label, check, timeout = 10000) {
  const deadline = Date.now() + timeout;
  do { const result = await check(); if (result) return result; await delay(100); } while (Date.now() < deadline);
  throw new Error('Timed out waiting for ' + label);
}

async function openSamplePlan(chrome, url) {
  const { targetId } = await chrome.send('Target.createTarget', { url: 'about:blank' });
  const { sessionId } = await chrome.send('Target.attachToTarget', { targetId, flatten: true });
  const cmd = (method, params) => chrome.send(method, params, sessionId);
  const evaluate = async expression => {
    const reply = await cmd('Runtime.evaluate', { expression, returnByValue: true });
    if (reply.exceptionDetails) throw new Error(reply.exceptionDetails.exception?.description ?? reply.exceptionDetails.text);
    return reply.result.value;
  };
  const plan = () => evaluate('JSON.parse(localStorage.getItem(' + JSON.stringify(saveKey) + '))');
  const nodes = async () => (await cmd('Accessibility.getFullAXTree')).nodes.filter(n => !n.ignored);
  const nameOf = n => [n.name?.value, n.description?.value].filter(Boolean).join(' ').trim();
  async function enableSemantics() {
    // A view can exist before Flutter attaches its accessibility opt-in.
    // Wait for the actual control or an already active semantics tree.
    await until('Flutter accessibility controls', () => evaluate(`
      !!document.querySelector('flt-semantics-placeholder, flt-semantics')
    `), 30000);
    await evaluate('document.querySelector("flt-semantics-placeholder")?.click()');
    await until('Flutter accessibility tree', () => evaluate('!!document.querySelector("flt-semantics")'));
  }
  async function box(role, label) {
    return until(label.toString(), async () => {
      for (const n of await nodes()) {
        if (n.role?.value !== role || !label.test(nameOf(n)) || !n.backendDOMNodeId) continue;
        const { object } = await cmd('DOM.resolveNode', { backendNodeId: n.backendDOMNodeId });
        const { result } = await cmd('Runtime.callFunctionOn', { objectId: object.objectId,
          functionDeclaration: 'function(){const r=this.getBoundingClientRect();return [r.x,r.y,r.width,r.height]}', returnByValue: true });
        await cmd('Runtime.releaseObject', { objectId: object.objectId });
        if (result.value?.[2] > 1 && result.value[3] > 1) return result.value;
      }
    });
  }
  async function click(x, y, button = 'left') {
    await cmd('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y });
    for (const type of ['mousePressed', 'mouseReleased']) {
      await cmd('Input.dispatchMouseEvent', { type, x, y, button,
        buttons: type === 'mouseReleased' ? 0 : button === 'right' ? 2 : 1, clickCount: 1 });
    }
  }
  async function clickControl(role, label) {
    const [x, y, w, h] = await box(role, label);
    await click(x + w / 2, y + h / 2);
    if (role === 'textbox') {
      // Chrome can focus the accessibility node before Flutter attaches its
      // editor. Wait for that frame before sending Input.insertText.
      await until('focused editor for ' + label, () => evaluate(
        '!!document.querySelector("input:focus, textarea:focus")'));
      await cmd('Runtime.evaluate', { awaitPromise: true,
        expression: 'new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))' });
    }
  }
  await cmd('Runtime.enable'); await cmd('Page.enable'); await cmd('Accessibility.enable');
  await cmd('Emulation.setDeviceMetricsOverride', { width: 1440, height: 950, deviceScaleFactor: 1, mobile: false });
  const navigation = await cmd('Page.navigate', { url });
  if (navigation.errorText) throw new Error('Chrome navigation failed: ' + navigation.errorText);
  const before = await until('starter plan', plan, url.startsWith('https://') ? 45000 : 30000);
  assert.deepEqual(before.options.map(o => o.name), ['The Glasshouse', 'Willow Estate', 'Seaside Pavilion']);
  assert(before.options.every(o => o.items.every(item => item.isExample)), 'Expected sample prices only');
  await enableSemantics();
  return {cmd, evaluate, plan, nodes, nameOf, box, click, clickControl, enableSemantics, before};
}

export async function checkRelease(check, {previousBuild, site} = {}) {
  await access(path.join(build, 'index.html')).catch(() => { throw new Error('Build the Flutter web release first.'); });
  let serving = previousBuild ? path.resolve(previousBuild) : build;
  await access(path.join(serving, 'index.html'));
  const exe = await chromePath();
  const temp = path.resolve(tmpdir()), profile = await mkdtemp(path.join(temp, 'everafter-web-test-'));
  const server = releaseServer(() => serving);
  let chrome;
  try {
    if (!site) await new Promise((resolve, reject) => server.once('error', reject).listen(0, '127.0.0.1', resolve));
    chrome = launchChrome(exe, profile);
    const app = await openSamplePlan(chrome, site || 'http://127.0.0.1:' + server.address().port + '/');
    await check({ ...app, chrome, profile, serveCurrentBuild: () => { serving = build; } });
    assert.deepEqual(chrome.errors, []);
  } finally {
    try { if (chrome) await chrome.close(); }
    finally {
      if (server.listening) {
        server.closeAllConnections();
        await new Promise(resolve => server.close(resolve));
      }
      assert(path.dirname(profile) === temp && path.basename(profile).startsWith('everafter-web-test-'));
      await rm(profile, { recursive: true, force: true, maxRetries: 8, retryDelay: 100 });
    }
  }
}
