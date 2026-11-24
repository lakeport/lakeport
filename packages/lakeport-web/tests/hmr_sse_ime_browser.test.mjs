/**
 * Real headless Chromium browser regression tests for real-URL HTTP SSE
 * (`EventSource`) HMR newest-candidate supersession (A -> B -> C and in-flight
 * supersession) under real Blink CDP IME preedit (`Input.imeSetComposition` +
 * `Input.insertText`) against real compiled Lean Wasm with proof-backed
 * `lakeport_checkpoint` / `lakeport_restore` (`examples/benchmark-conformance`).
 *
 * Evidence class:
 *   [real Chromium browser + real HTTP EventSource SSE + real CDP Blink preedit + real compiled Lean Wasm]
 *   Exercises actual `packages/lakeport-cli/web-runtime/*.mjs` (`boot.mjs` `mount()`
 *   + `wireHmrEventSource` + `DomRenderer`) over a real HTTP `text/event-stream`
 *   endpoint with real browser `EventSource` and real compiled Lean Wasm (`app_lp2.{js,wasm}`).
 *
 * Scope bounds (finite empirical evidence, NOT universal cross-host proof):
 *   - Verifies headless Chromium on Linux via CDP `Input.imeSetComposition` +
 *     `Input.insertText` (real Blink preedit state, NOT physical OS/hardware IME,
 *     NOT screen readers, NOT Firefox/Safari/WebKit).
 *   - Uses ONE single Chromium instance with per-test isolated BrowserContexts
 *     and a disk-backed `--user-data-dir` (never `/dev/shm`; `--disable-dev-shm-usage`).
 *   - Fails loudly when `LAKEPORT_REQUIRE_BROWSER=1` or `LAKEPORT_REQUIRE_REAL_WASM=1`
 *     and the required browser binary or compiled Lean Wasm fixture is missing.
 */
import { describe, test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { spawn } from 'node:child_process';
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
} from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = join(HERE, '../../..');
const RUNTIME_DIR = join(REPO, 'packages/lakeport-cli/web-runtime');

function findCompiledHmrWasmDir() {
  const candidates = [
    process.env.LAKEPORT_HMR_WASM_DIR,
    process.env.LAKEPORT_BENCH_WASM_DIR,
    join(REPO, 'examples/benchmark-conformance/dist/web/wasm'),
  ].filter(Boolean);
  for (const dir of candidates) {
    if (existsSync(join(dir, 'app_lp2.js')) && existsSync(join(dir, 'app_lp2.wasm'))) {
      return dir;
    }
  }
  return null;
}

function findChromiumBinary() {
  const envBin = process.env.LAKEPORT_CHROMIUM || process.env.CHROME_BIN || process.env.CHROMIUM_BIN;
  if (envBin) return existsSync(envBin) ? envBin : null;

  const home = process.env.HOME || '';
  const pwDir = join(home, '.cache/ms-playwright');
  if (existsSync(pwDir)) {
    const dirs = readdirSync(pwDir)
      .filter((d) => d.startsWith('chromium-'))
      .sort()
      .reverse();
    for (const d of dirs) {
      for (const rel of ['chrome-linux64/chrome', 'chrome-linux/chrome']) {
        const candidate = join(pwDir, d, rel);
        if (existsSync(candidate)) return candidate;
      }
    }
  }
  for (const p of ['/usr/bin/chromium', '/usr/bin/chromium-browser', '/usr/bin/google-chrome']) {
    if (existsSync(p)) return p;
  }
  return null;
}

function getDiskBackedTempRoot() {
  const base = process.env.LAKEPORT_TEST_TMP
    || process.env.TMPDIR
    || join(process.env.XDG_CACHE_HOME || join(process.env.HOME || '.', '.cache'), 'lakeport/tasks/hmr-sse-ime-browser-test');
  const resolved = resolve(base);
  if (resolved === '/dev/shm' || resolved.startsWith('/dev/shm/')) {
    throw new Error(`Refusing to place Chromium user-data-dir under /dev/shm (${resolved})`);
  }
  mkdirSync(resolved, { recursive: true });
  return resolved;
}

class CdpConnection {
  constructor(ws) {
    this.ws = ws;
    this.nextId = 1;
    this.pending = new Map();
    this.eventListeners = new Set();
    ws.addEventListener('message', (ev) => {
      const msg = JSON.parse(String(ev.data));
      if (typeof msg.id === 'number') {
        const slot = this.pending.get(msg.id);
        if (!slot) return;
        this.pending.delete(msg.id);
        if (msg.error) {
          slot.reject(new Error(`CDP ${slot.method} failed: ${msg.error.message} (${msg.error.code})`));
        } else {
          slot.resolve(msg.result);
        }
      } else if (msg.method) {
        for (const fn of this.eventListeners) fn(msg);
      }
    });
    ws.addEventListener('close', () => {
      for (const slot of this.pending.values()) {
        slot.reject(new Error(`CDP connection closed while awaiting ${slot.method}`));
      }
      this.pending.clear();
    });
  }

  send(method, params = {}, sessionId = undefined) {
    const id = this.nextId++;
    const payload = sessionId ? { id, method, params, sessionId } : { id, method, params };
    return new Promise((resolvePromise, rejectPromise) => {
      this.pending.set(id, { resolve: resolvePromise, reject: rejectPromise, method });
      this.ws.send(JSON.stringify(payload));
    });
  }

  onEvent(fn) {
    this.eventListeners.add(fn);
    return () => this.eventListeners.delete(fn);
  }

  close() {
    try { this.ws.close(); } catch {}
  }
}

async function launchHeadlessChromium(binPath, userDataDir) {
  const args = [
    '--headless=new',
    '--no-sandbox',
    '--disable-gpu',
    '--disable-dev-shm-usage',
    '--disable-background-networking',
    '--disable-default-apps',
    '--disable-extensions',
    '--disable-sync',
    '--metrics-recording-only',
    '--no-first-run',
    '--remote-debugging-port=0',
    `--user-data-dir=${userDataDir}`,
    'about:blank',
  ];

  const proc = spawn(binPath, args, { stdio: ['ignore', 'ignore', 'pipe'] });
  const wsUrl = await new Promise((resolveUrl, rejectUrl) => {
    let stderrBuf = '';
    const timer = setTimeout(() => {
      rejectUrl(new Error(`Timed out waiting for Chromium DevTools URL. stderr:\n${stderrBuf}`));
    }, 15000);

    proc.once('exit', (code, sig) => {
      clearTimeout(timer);
      rejectUrl(new Error(`Chromium exited prematurely (code=${code}, sig=${sig}). stderr:\n${stderrBuf}`));
    });
    proc.stderr.on('data', (chunk) => {
      stderrBuf += chunk.toString('utf8');
      const m = stderrBuf.match(/DevTools listening on (ws:\/\/[^\s]+)/);
      if (m) {
        clearTimeout(timer);
        resolveUrl(m[1]);
      }
    });
  });

  const ws = new WebSocket(wsUrl);
  await new Promise((resolveOpen, rejectOpen) => {
    const timer = setTimeout(() => rejectOpen(new Error('Timed out opening CDP WebSocket')), 10000);
    ws.addEventListener('open', () => { clearTimeout(timer); resolveOpen(); }, { once: true });
    ws.addEventListener('error', (err) => { clearTimeout(timer); rejectOpen(err); }, { once: true });
  });

  const cdp = new CdpConnection(ws);
  const version = await cdp.send('Browser.getVersion');

  const close = async () => {
    try { await cdp.send('Browser.close'); } catch {}
    cdp.close();
    if (proc.exitCode === null) {
      await new Promise((done) => {
        const killTimer = setTimeout(() => {
          try { proc.kill('SIGKILL'); } catch {}
          done();
        }, 3000);
        proc.once('exit', () => { clearTimeout(killTimer); done(); });
        try { proc.kill('SIGTERM'); } catch {}
      });
    }
  };

  return { proc, cdp, version, close };
}

async function waitUntil(pred, timeoutMs = 10000, label = 'condition', onTimeout = null) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (await pred()) return;
    await new Promise((r) => setTimeout(r, 20));
  }
  const extra = onTimeout ? `\nDiagnostics: ${JSON.stringify(await onTimeout(), null, 2)}` : '';
  assert.fail(`Timed out after ${timeoutMs}ms waiting for ${label}${extra}`);
}

describe('[real Chromium browser + real EventSource SSE + CDP Blink preedit + compiled Lean Wasm] HMR IME A/B/C supersession', () => {
  const wasmDir = findCompiledHmrWasmDir();
  const chromiumBin = findChromiumBinary();
  const requireReal = process.env.LAKEPORT_REQUIRE_REAL_WASM === '1';
  const requireBrowser = process.env.LAKEPORT_REQUIRE_BROWSER === '1';

  let server;
  let baseUrl;
  let leanJsText;
  let leanWasmBytes;
  let browser;
  let userDataDir;

  // Per-test mutable server state (reset before each page).
  let sseClients = new Set();
  let requestedCandidates = [];
  let clientErrorReports = [];
  let heldCandidateGates = new Map();

  function resetServerState() {
    for (const res of sseClients) {
      try { res.end(); } catch {}
    }
    sseClients.clear();
    requestedCandidates = [];
    clientErrorReports = [];
    heldCandidateGates.clear();
  }

  function broadcastSse(payload) {
    const frame = `data: ${JSON.stringify(payload)}\n\n`;
    for (const res of sseClients) {
      res.write(frame);
    }
  }

  before(async () => {
    if (!wasmDir || !chromiumBin) return;
    leanJsText = readFileSync(join(wasmDir, 'app_lp2.js'), 'utf8');
    leanWasmBytes = readFileSync(join(wasmDir, 'app_lp2.wasm'));

    const pageHtml = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>HMR SSE IME Browser Acceptance</title>
  <link rel="stylesheet" href="/bundle.css?v=v0" data-lakeport-css>
  <style>
    body { margin: 12px; font-family: sans-serif; }
    .bench-scroll { height: 64px; overflow-y: auto; border: 1px solid #999; }
    .bench-scroll-inner { height: 280px; padding: 8px; }
  </style>
  <script type="application/json" id="lakeport-config" data-manual-mount>
    {"app":"benchmark-conformance","wasm":"/wasm/app_lp2.js","hmr":true,"hmrUrl":"/_lakeport/hmr","reportClientErrors":true,"hostEpoch":{"owner":42,"lifetime":1,"reload":1}}
  </script>
</head>
<body>
  <div id="lakeport-root"></div>
  <div id="lakeport-status" role="status">Loading...</div>
  <script type="module">
    import { mount } from '/runtime/boot.mjs';
    window.__sseSeen = [];
    const NativeEventSource = window.EventSource;
    window.EventSource = class ObservedEventSource extends NativeEventSource {
      constructor(url, init) {
        super(url, init);
        this.addEventListener('message', (ev) => {
          try { window.__sseSeen.push(JSON.parse(ev.data)); } catch { window.__sseSeen.push(ev.data); }
        });
      }
    };
    const root = document.getElementById('lakeport-root');
    const session = await mount({
      container: root,
      wasm: '/wasm/app_lp2.js',
      hmr: true,
      hmrUrl: '/_lakeport/hmr',
      reportClientErrors: true,
    });
    window.__lpSession = session;
    window.__lpReady = Boolean(session && !session.terminal);
  </script>
</body>
</html>`;

    server = createServer(async (req, res) => {
      const url = new URL(req.url || '/', 'http://127.0.0.1');

      if (url.pathname === '/') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(pageHtml);
        return;
      }

      if (url.pathname === '/bundle.css') {
        const v = url.searchParams.get('v') || 'v0';
        const color = v === 'C' ? 'rgb(10, 120, 40)' : v === 'B' ? 'rgb(120, 40, 10)' : 'rgb(20, 20, 20)';
        res.writeHead(200, { 'Content-Type': 'text/css; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(`.bench-probe { color: ${color}; }\n`);
        return;
      }

      if (url.pathname === '/_lakeport/hmr') {
        res.writeHead(200, {
          'Content-Type': 'text/event-stream; charset=utf-8',
          'Cache-Control': 'no-cache, no-store',
          Connection: 'keep-alive',
        });
        res.write(': connected\n\n');
        sseClients.add(res);
        req.on('close', () => sseClients.delete(res));
        return;
      }

      if (url.pathname === '/_lakeport/client-error' && req.method === 'POST') {
        let body = '';
        req.on('data', (chunk) => { body += chunk.toString('utf8'); });
        req.on('end', () => {
          try { clientErrorReports.push(JSON.parse(body)); } catch { clientErrorReports.push(body); }
          res.writeHead(204);
          res.end();
        });
        return;
      }

      if (url.pathname.startsWith('/runtime/') && url.pathname.endsWith('.mjs')) {
        const filePath = join(RUNTIME_DIR, url.pathname.slice('/runtime/'.length));
        if (existsSync(filePath)) {
          res.writeHead(200, { 'Content-Type': 'application/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
          res.end(readFileSync(filePath));
          return;
        }
      }

      if (url.pathname === '/wasm/app_lp2.js') {
        res.writeHead(200, { 'Content-Type': 'application/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(leanJsText);
        return;
      }

      if (url.pathname === '/wasm/app_lp2.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/wasm', 'Cache-Control': 'no-store' });
        res.end(leanWasmBytes);
        return;
      }

      const candMatch = /^\/wasm\/candidate-([A-Za-z0-9_-]+)\.js$/.exec(url.pathname);
      if (candMatch) {
        const tag = candMatch[1];
        requestedCandidates.push(tag);
        const gate = heldCandidateGates.get(tag);
        if (gate) {
          gate.onArrived?.();
          await gate.promise;
        }
        res.writeHead(200, { 'Content-Type': 'application/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(leanJsText);
        return;
      }

      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Not Found');
    });

    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    baseUrl = `http://127.0.0.1:${server.address().port}`;
    userDataDir = mkdtempSync(join(getDiskBackedTempRoot(), 'chromium-hmr-sse-'));
    browser = await launchHeadlessChromium(chromiumBin, userDataDir);
  });

  after(async () => {
    resetServerState();
    if (browser) await browser.close();
    if (server) await new Promise((r) => server.close(r));
    if (userDataDir) {
      for (let i = 0; i < 5; i++) {
        try { rmSync(userDataDir, { recursive: true, force: true }); break; } catch {
          await new Promise((r) => setTimeout(r, 100));
        }
      }
    }
  });

  function skipOrFailIfMissing(t) {
    if (!wasmDir) {
      if (requireReal) assert.fail('LAKEPORT_REQUIRE_REAL_WASM=1 but LAKEPORT_HMR_WASM_DIR (compiled Lean app with checkpoint/restore) is missing');
      t.skip('Compiled Lean HMR Wasm fixture (LAKEPORT_HMR_WASM_DIR) not set');
      return true;
    }
    if (!chromiumBin) {
      if (requireBrowser) assert.fail('LAKEPORT_REQUIRE_BROWSER=1 but Chromium binary not found');
      t.skip('Chromium binary not found');
      return true;
    }
    return false;
  }

  async function withPage(fn) {
    resetServerState();
    const { cdp } = browser;
    const { browserContextId } = await cdp.send('Target.createBrowserContext');
    const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank', browserContextId });
    const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
    const pageErrors = [];
    const consoleErrors = [];
    const offEvent = cdp.onEvent((msg) => {
      if (msg.sessionId !== sessionId) return;
      if (msg.method === 'Runtime.exceptionThrown') {
        pageErrors.push(msg.params?.exceptionDetails?.exception?.description || msg.params?.exceptionDetails?.text || 'exception');
      } else if (msg.method === 'Runtime.consoleAPICalled' && msg.params?.type === 'error') {
        consoleErrors.push((msg.params.args || []).map((a) => a.value ?? a.description ?? '').join(' '));
      }
    });

    const evalJs = async (expression) => {
      const res = await cdp.send('Runtime.evaluate', {
        expression,
        awaitPromise: true,
        returnByValue: true,
      }, sessionId);
      if (res.exceptionDetails) {
        throw new Error(`Page eval failed: ${res.exceptionDetails.exception?.description || res.exceptionDetails.text}`);
      }
      return res.result?.value;
    };

    try {
      await cdp.send('Page.enable', {}, sessionId);
      await cdp.send('Runtime.enable', {}, sessionId);
      await cdp.send('Page.navigate', { url: `${baseUrl}/` }, sessionId);

      await waitUntil(async () => (await evalJs('Boolean(window.__lpReady)')) === true, 15000, 'compiled Lean Wasm app ready');
      await waitUntil(() => sseClients.size >= 1, 5000, 'browser EventSource SSE connection');

      return await fn({ evalJs, cdp, sessionId, pageErrors, consoleErrors });
    } finally {
      offEvent();
      try { await cdp.send('Target.closeTarget', { targetId }); } catch {}
      try { await cdp.send('Target.disposeBrowserContext', { browserContextId }); } catch {}
    }
  }

  test('A -> B -> C via real browser EventSource during real Blink CDP preedit: A & B never fetched/activated, only C activates on real Input.insertText with state/focus/scroll preserved', async (t) => {
    if (skipOrFailIfMissing(t)) return;

    await withPage(async ({ evalJs, cdp, sessionId, pageErrors, consoleErrors }) => {
      // 1. Mutate real compiled Lean state (increment count twice) + set scroll + focus input + seed draft.
      const setup = await evalJs(`(async () => {
        const inc = document.querySelector('[data-bench-inc="true"]');
        inc.click();
        inc.click();
        await new Promise((r) => setTimeout(r, 30));
        const input = document.querySelector('[data-bench-id="bench-input"]');
        const scroll = document.querySelector('[data-bench-id="bench-scroll"]');
        scroll.scrollTop = 48;
        input.focus();
        input.value = 'note-';
        input.dispatchEvent(new InputEvent('input', { bubbles: true, data: 'note-' }));
        input.setSelectionRange(input.value.length, input.value.length);
        await new Promise((r) => setTimeout(r, 30));
        window.__imeEvents = [];
        for (const ev of ['compositionstart', 'compositionend', 'blur', 'focus']) {
          input.addEventListener(ev, () => window.__imeEvents.push(ev));
        }
        return {
          count: document.querySelector('[data-bench-state="true"]').textContent,
          value: input.value,
          scrollTop: scroll.scrollTop,
          focused: document.activeElement === input,
        };
      })()`);
      assert.equal(setup.count, '2');
      assert.equal(setup.value, 'note-');
      assert.equal(setup.scrollTop, 48);
      assert.equal(setup.focused, true);

      // 2. Start REAL Blink CDP preedit (NOT synthetic CompositionEvent).
      await cdp.send('Input.imeSetComposition', { text: 'かな', selectionStart: 2, selectionEnd: 2 }, sessionId);

      const composingCheck = await evalJs(`(() => {
        const input = document.querySelector('[data-bench-id="bench-input"]');
        return {
          value: input.value,
          isComposing: window.__lpSession.renderer.isComposing(),
          events: window.__imeEvents.slice(),
        };
      })()`);
      assert.equal(composingCheck.value, 'note-かな');
      assert.equal(composingCheck.isComposing, true);
      assert.ok(composingCheck.events.includes('compositionstart'));
      assert.equal(composingCheck.events.includes('compositionend'), false);

      // 3. Push Candidate A, B, C over the real HTTP text/event-stream endpoint while Blink preedit is live.
      const eventsBeforeSse = composingCheck.events.length;
      broadcastSse({ type: 'wasm', reload: 1, url: '/wasm/candidate-A.js', cssUrl: '/bundle.css?v=A', sha256: 'aaaaaaaa' });
      broadcastSse({ type: 'wasm', reload: 2, url: '/wasm/candidate-B.js', cssUrl: '/bundle.css?v=B', sha256: 'bbbbbbbb' });
      broadcastSse({ type: 'wasm', reload: 3, url: '/wasm/candidate-C.js', cssUrl: '/bundle.css?v=C', sha256: 'cccccccc' });

      await waitUntil(async () => (await evalJs('window.__sseSeen.length')) >= 3, 5000, '3 SSE messages delivered to browser EventSource');
      await new Promise((r) => setTimeout(r, 80));

      const duringDefer = await evalJs(`(() => {
        const input = document.querySelector('[data-bench-id="bench-input"]');
        const scroll = document.querySelector('[data-bench-id="bench-scroll"]');
        return {
          hmrWasmSwaps: window.__lpSession.hmrWasmSwaps,
          reload: window.__lpSession.hostEpoch.reload,
          isComposing: window.__lpSession.renderer.isComposing(),
          value: input.value,
          focused: document.activeElement === input,
          scrollTop: scroll.scrollTop,
          eventsDuringDefer: window.__imeEvents.slice(${eventsBeforeSse}),
          count: document.querySelector('[data-bench-state="true"]').textContent,
        };
      })()`);

      assert.equal(duringDefer.hmrWasmSwaps, 0, 'candidateANeverActivated / candidateBNeverActivated while Blink preedit active');
      assert.equal(duringDefer.reload, 1);
      assert.deepEqual(requestedCandidates, [], 'A, B, and C must not even be fetched while parked behind active Blink preedit');
      assert.equal(duringDefer.isComposing, true);
      assert.equal(duringDefer.value, 'note-かな');
      assert.equal(duringDefer.focused, true);
      assert.equal(duringDefer.scrollTop, 48);
      assert.deepEqual(duringDefer.eventsDuringDefer, [], 'runtime must never fabricate compositionend or cause blur/focus churn');
      assert.equal(duringDefer.count, '2');

      // 4. Commit REAL Blink CDP preedit: replaces 'かな' with '漢字', emits real compositionend, flushes ONLY Candidate C!
      await cdp.send('Input.insertText', { text: '漢字' }, sessionId);

      await waitUntil(
        async () => (await evalJs('window.__lpSession.hmrWasmSwaps')) === 1,
        5000,
        'Candidate C activation after real Blink compositionend',
        async () => ({
          requestedCandidates,
          clientErrorReports,
          pageErrors,
          consoleErrors,
          page: await evalJs(`(() => {
            const input = document.querySelector('[data-bench-id="bench-input"]');
            return {
              swaps: window.__lpSession.hmrWasmSwaps,
              reload: window.__lpSession.hostEpoch.reload,
              isComposing: window.__lpSession.renderer.isComposing(),
              hasUnmigrated: window.__lpSession.renderer.hasUnmigratedInputState(),
              value: input?.value,
              imeEvents: window.__imeEvents,
              terminal: window.__lpSession.terminal,
            };
          })()`),
        }),
      );
      await new Promise((r) => setTimeout(r, 80));

      const afterSwap = await evalJs(`(() => {
        const input = document.querySelector('[data-bench-id="bench-input"]');
        const scroll = document.querySelector('[data-bench-id="bench-scroll"]');
        const link = document.querySelector('link[rel="stylesheet"][data-lakeport-css]');
        return {
          hmrWasmSwaps: window.__lpSession.hmrWasmSwaps,
          reload: window.__lpSession.hostEpoch.reload,
          isComposing: window.__lpSession.renderer.isComposing(),
          value: input.value,
          focused: document.activeElement === input,
          scrollTop: scroll.scrollTop,
          count: document.querySelector('[data-bench-state="true"]').textContent,
          cssHref: link?.getAttribute('href') ?? null,
          terminal: window.__lpSession.terminal,
        };
      })()`);

      assert.equal(afterSwap.terminal, null);
      assert.equal(afterSwap.hmrWasmSwaps, 1, 'strictly ONE swap (Candidate C only), never A then B then C');
      assert.equal(afterSwap.reload, 2);
      assert.deepEqual(requestedCandidates, ['C'], 'strict candidateANeverActivated & candidateBNeverActivated (zero HTTP fetch for A or B)');
      assert.equal(afterSwap.isComposing, false);
      assert.equal(afterSwap.value, 'note-漢字', 'Blink preedit かな replaced cleanly by 漢字 and migrated across Wasm swap');
      assert.equal(afterSwap.count, '2', 'proof-backed Lean checkpoint/restore preserved domain counter across Candidate C swap');
      assert.equal(afterSwap.focused, true, 'focus restored onto bench-input after swap');
      assert.equal(afterSwap.scrollTop, 48, 'scroll offset restored on bench-scroll after swap');
      assert.equal(afterSwap.cssHref, '/bundle.css?v=C');
      assert.deepEqual(clientErrorReports, [], 'superseded candidates must not emit client-error reports');
      assert.deepEqual(pageErrors, []);
      assert.deepEqual(consoleErrors, []);
    });
  });

  test('in-flight Candidate A superseded by real EventSource Candidate B when real Blink CDP preedit begins mid-fetch (serialized, zero parallel swaps)', async (t) => {
    if (skipOrFailIfMissing(t)) return;

    await withPage(async ({ evalJs, cdp, sessionId, pageErrors, consoleErrors }) => {
      let releaseA;
      let aArrived = false;
      const gatePromise = new Promise((r) => { releaseA = r; });
      heldCandidateGates.set('inflightA', {
        promise: gatePromise,
        onArrived: () => { aArrived = true; },
      });

      // Increment state so we verify migration survives in-flight supersession too.
      await evalJs(`(async () => {
        document.querySelector('[data-bench-inc="true"]').click();
        await new Promise((r) => setTimeout(r, 30));
      })()`);

      // 1. Not composing yet: send Candidate A over real HTTP SSE -> browser starts fetching /wasm/candidate-inflightA.js.
      broadcastSse({ type: 'wasm', reload: 1, url: '/wasm/candidate-inflightA.js', cssUrl: '/bundle.css?v=A', sha256: '1111aaaa' });
      await waitUntil(() => aArrived, 5000, 'in-flight Candidate A HTTP request');

      // 2. While A is in-flight, user starts real Blink CDP preedit and Candidate B arrives via SSE.
      await evalJs(`(() => {
        const input = document.querySelector('[data-bench-id="bench-input"]');
        input.focus();
        input.value = 'pre-';
        input.dispatchEvent(new InputEvent('input', { bubbles: true, data: 'pre-' }));
        input.setSelectionRange(input.value.length, input.value.length);
      })()`);
      await cdp.send('Input.imeSetComposition', { text: 'にほ', selectionStart: 2, selectionEnd: 2 }, sessionId);

      broadcastSse({ type: 'wasm', reload: 2, url: '/wasm/candidate-inflightB.js', cssUrl: '/bundle.css?v=B', sha256: '2222bbbb' });
      await waitUntil(async () => (await evalJs('window.__sseSeen.length')) >= 2, 5000, 'Candidate B SSE delivered');
      await new Promise((r) => setTimeout(r, 50));

      assert.deepEqual(requestedCandidates, ['inflightA'], 'Candidate B must NOT start fetching in parallel while A is still in-flight');

      // 3. Release A: A sees it is superseded, disposes its candidate runtime without publishing, and B parks deferred.
      releaseA();
      await new Promise((r) => setTimeout(r, 120));

      const afterReleaseA = await evalJs(`(() => {
        const input = document.querySelector('[data-bench-id="bench-input"]');
        return {
          hmrWasmSwaps: window.__lpSession.hmrWasmSwaps,
          reload: window.__lpSession.hostEpoch.reload,
          isComposing: window.__lpSession.renderer.isComposing(),
          value: input.value,
          count: document.querySelector('[data-bench-state="true"]').textContent,
        };
      })()`);
      assert.equal(afterReleaseA.hmrWasmSwaps, 0, 'superseded in-flight A must NOT publish and B must remain parked during Blink preedit');
      assert.equal(afterReleaseA.reload, 1);
      assert.equal(afterReleaseA.isComposing, true);
      assert.equal(afterReleaseA.value, 'pre-にほ');
      assert.deepEqual(requestedCandidates, ['inflightA'], 'Candidate B must stay parked (not fetched) until compositionend');

      // 4. Commit real Blink CDP preedit -> ONLY Candidate B fetches and activates!
      await cdp.send('Input.insertText', { text: '日本' }, sessionId);
      await waitUntil(async () => (await evalJs('window.__lpSession.hmrWasmSwaps')) === 1, 10000, 'Candidate B activation after compositionend');
      await new Promise((r) => setTimeout(r, 80));

      const finalState = await evalJs(`(() => {
        const input = document.querySelector('[data-bench-id="bench-input"]');
        const link = document.querySelector('link[rel="stylesheet"][data-lakeport-css]');
        return {
          hmrWasmSwaps: window.__lpSession.hmrWasmSwaps,
          reload: window.__lpSession.hostEpoch.reload,
          isComposing: window.__lpSession.renderer.isComposing(),
          value: input.value,
          focused: document.activeElement === input,
          count: document.querySelector('[data-bench-state="true"]').textContent,
          cssHref: link?.getAttribute('href') ?? null,
          terminal: window.__lpSession.terminal,
        };
      })()`);

      assert.equal(finalState.terminal, null);
      assert.equal(finalState.hmrWasmSwaps, 1);
      assert.equal(finalState.reload, 2);
      assert.deepEqual(requestedCandidates, ['inflightA', 'inflightB']);
      assert.equal(finalState.isComposing, false);
      assert.equal(finalState.value, 'pre-日本');
      assert.equal(finalState.count, '1');
      assert.equal(finalState.focused, true);
      assert.equal(finalState.cssHref, '/bundle.css?v=B');
      assert.deepEqual(clientErrorReports, []);
      assert.deepEqual(pageErrors, []);
      assert.deepEqual(consoleErrors, []);
    });
  });
});
