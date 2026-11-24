/**
 * Real headless Chromium browser regression tests for keyed child reordering,
 * LIS minimal placement, state-preserving DOM movement (`moveBefore` + compatibility
 * fallback), focus, text selection, scroll offsets, live IME composition/drafts,
 * and kept-input physical write suppression.
 *
 * Evidence class:
 *   [real Chromium browser + freshly linked compiled Lean wasm + HTTP]
 *   Exercises actual packages/lakeport-cli/web-runtime/*.mjs + freshly compiled
 *   KeyedReorderRoot app_lp2.{js,wasm} (built against current Entry2.Root /
 *   CompleteDiff / FastPlacement closure and current lakeport_runtime.c) inside
 *   headless Chromium via Chrome DevTools Protocol (CDP), including real Blink
 *   IME composition (`Input.imeSetComposition`).
 *
 * Scope bounds (finite empirical evidence, NOT universal cross-host proof):
 *   - Verifies headless Chromium on Linux only; does NOT establish Firefox,
 *     WebKit/Safari (desktop/iOS), or native Android/Apple host behavior.
 *   - Uses ONE single Chromium instance with per-test isolated BrowserContexts
 *     and a disk-backed --user-data-dir (never /dev/shm; --disable-dev-shm-usage).
 *   - Fails loudly when LAKEPORT_REQUIRE_BROWSER=1 or LAKEPORT_REQUIRE_REAL_WASM=1
 *     and the required binary/fixture is missing.
 */
import { describe, test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { spawn } from 'node:child_process';
import {
  existsSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  mkdirSync,
} from 'node:fs';
import { join, dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = join(HERE, '../../..');
const RUNTIME_DIR = join(REPO, 'packages/lakeport-cli/web-runtime');

function findCompiledKeyedReorderWasmDir() {
  const candidates = [
    process.env.LAKEPORT_KEYED_REORDER_WASM_DIR,
    process.env.LAKEPORT_REAL_WASM_DIR,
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
    || join(process.env.XDG_CACHE_HOME || join(process.env.HOME || '.', '.cache'), 'lakeport/tasks/keyed-reorder-browser-test');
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
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject, method });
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

describe('[real Chromium browser + freshly linked compiled Lean wasm + HTTP] keyed reorder focus, selection, IME, scroll, and kept-input writes', () => {
  const wasmDir = findCompiledKeyedReorderWasmDir();
  const chromiumBin = findChromiumBinary();
  const requireReal = process.env.LAKEPORT_REQUIRE_REAL_WASM === '1';
  const requireBrowser = process.env.LAKEPORT_REQUIRE_BROWSER === '1';

  let server;
  let baseUrl;
  let leanJsText;
  let leanWasmBytes;
  let browser;
  let userDataDir;

  before(async () => {
    if (!wasmDir || !chromiumBin) return;
    leanJsText = readFileSync(join(wasmDir, 'app_lp2.js'), 'utf8');
    leanWasmBytes = readFileSync(join(wasmDir, 'app_lp2.wasm'));

    const pageHtml = (disableMoveBefore) => `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>Keyed Reorder Browser Validation</title>
  <style>
    body { margin: 12px; font-family: sans-serif; }
    .keyed-list { max-height: 220px; overflow-y: auto; border: 1px solid #999; padding: 6px; }
    .row-card { border: 1px solid #ccc; margin: 6px 0; padding: 6px; }
    .row-scroll { height: 48px; overflow-y: auto; border: 1px solid #ddd; margin-top: 4px; }
    .row-scroll-inner { height: 220px; padding: 4px; }
  </style>
  ${disableMoveBefore ? `<script>
    try { delete Element.prototype.moveBefore; } catch {}
    try { delete Document.prototype.moveBefore; } catch {}
    try { delete DocumentFragment.prototype.moveBefore; } catch {}
    Object.defineProperty(Element.prototype, 'moveBefore', { value: undefined, configurable: true, writable: true });
  </script>` : ''}
  <script type="application/json" id="lakeport-config" data-manual-mount>
    {"app":"keyed-reorder-validation","wasm":"/wasm/app_lp2.js","hostEpoch":{"owner":42,"lifetime":1,"reload":1}}
  </script>
</head>
<body>
  <div id="lakeport-root"></div>
  <div id="lakeport-status" role="status">Loading...</div>
  <script type="module">
    import { mount } from '/runtime/boot.mjs';

    const valueDescriptor = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
    const physicalValueWrites = [];
    let spyEnabled = false;
    Object.defineProperty(HTMLInputElement.prototype, 'value', {
      configurable: true,
      enumerable: valueDescriptor.enumerable,
      get() { return valueDescriptor.get.call(this); },
      set(v) {
        if (spyEnabled) {
          physicalValueWrites.push({
            rowInput: this.getAttribute('data-row-input'),
            nodeId: this.getAttribute('data-node'),
            value: String(v),
          });
        }
        return valueDescriptor.set.call(this, v);
      },
    });

    const commitLog = [];
    const session = await mount({
      container: document.getElementById('lakeport-root'),
      status: document.getElementById('lakeport-status'),
      config: {
        app: 'keyed-reorder-validation',
        wasm: '/wasm/app_lp2.js',
        hostEpoch: { owner: 42, lifetime: 1, reload: 1 },
      },
    });

    const origCommit = session.renderer.commit.bind(session.renderer);
    session.renderer.commit = (applied) => {
      const ops = applied.map(({ op }) => ({
        type: op.type,
        id: op.id,
        parent: op.parent ?? null,
        index: op.index ?? null,
        valueWrite: op.valueWrite ?? null,
      }));
      const beforeMoved = session.renderer.stats.moved;
      const beforeAtomic = session.renderer.stats.movedAtomic;
      const beforeFallback = session.renderer.stats.movedFallback;
      const beforeFallbackAnchored = session.renderer.stats.movedFallbackAnchored ?? 0;
      const res = origCommit(applied);
      commitLog.push({
        ops,
        placeOps: ops.filter((o) => o.type === 'place'),
        setElementOps: ops.filter((o) => o.type === 'setElement'),
        movedDelta: session.renderer.stats.moved - beforeMoved,
        atomicDelta: session.renderer.stats.movedAtomic - beforeAtomic,
        fallbackDelta: session.renderer.stats.movedFallback - beforeFallback,
        fallbackAnchoredDelta: (session.renderer.stats.movedFallbackAnchored ?? 0) - beforeFallbackAnchored,
      });
      return res;
    };

    window.__lp = {
      session,
      renderer: session.renderer,
      commitLog,
      physicalValueWrites,
      hasMoveBefore: typeof Element.prototype.moveBefore === 'function',
      resetSpies() {
        commitLog.length = 0;
        physicalValueWrites.length = 0;
        spyEnabled = true;
      },
      stopSpy() { spyEnabled = false; },
      rowOrder() {
        return Array.from(document.querySelectorAll('[data-role="keyed-list"] > [data-row-key]'))
          .map((el) => el.getAttribute('data-row-key'));
      },
      domTreeIntegrity() {
        const listEl = document.querySelector('[data-role="keyed-list"]');
        const listNode = [...session.renderer.nodes.values()].find((n) => n.el === listEl);
        if (!listNode) return { ok: false, reason: 'missing-list-node' };
        const domIds = Array.from(listEl.childNodes).map((ch) => Number(ch.getAttribute?.('data-node')));
        const mirrorIds = listNode.lpChildren.slice();
        if (domIds.length !== mirrorIds.length) return { ok: false, reason: 'length-mismatch', domIds, mirrorIds };
        for (let i = 0; i < domIds.length; i++) {
          if (domIds[i] !== mirrorIds[i]) return { ok: false, reason: 'order-mismatch', domIds, mirrorIds };
          const chNode = session.renderer.nodes.get(mirrorIds[i]);
          if (!chNode || chNode.parentId !== listNode.id || chNode.el !== listEl.childNodes[i]) {
            return { ok: false, reason: 'parent-or-el-mismatch', id: mirrorIds[i], parentId: chNode?.parentId, listId: listNode.id };
          }
        }
        return { ok: true, domIds, mirrorIds };
      },
      setValueBypassSpy(el, val) {
        const prev = spyEnabled;
        spyEnabled = false;
        try { valueDescriptor.set.call(el, val); } finally { spyEnabled = prev; }
      },
    };
    window.__lpReady = true;
  </script>
</body>
</html>`;

    server = createServer((req, res) => {
      const p = new URL(req.url, 'http://127.0.0.1').pathname;
      if (p.startsWith('/runtime/') && p.endsWith('.mjs')) {
        const name = p.slice('/runtime/'.length);
        const filePath = join(RUNTIME_DIR, name);
        if (!name.includes('/') && !name.includes('..') && existsSync(filePath)) {
          res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
          res.end(readFileSync(filePath));
          return;
        }
      }
      if (p === '/wasm/app_lp2.js') {
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(leanJsText);
        return;
      }
      if (p === '/wasm/app_lp2.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/wasm', 'Cache-Control': 'no-store' });
        res.end(leanWasmBytes);
        return;
      }
      if (p === '/native') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(pageHtml(false));
        return;
      }
      if (p === '/fallback') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(pageHtml(true));
        return;
      }
      res.writeHead(404);
      res.end('Not found');
    });

    await new Promise((resolveListen) => server.listen(0, '127.0.0.1', resolveListen));
    baseUrl = `http://127.0.0.1:${server.address().port}`;
    userDataDir = mkdtempSync(join(getDiskBackedTempRoot(), 'chromium-keyed-'));
    browser = await launchHeadlessChromium(chromiumBin, userDataDir);
  });

  after(async () => {
    if (browser) await browser.close();
    if (server) await new Promise((r) => server.close(r));
    if (userDataDir) {
      for (let attempt = 0; attempt < 5; attempt++) {
        try {
          rmSync(userDataDir, { recursive: true, force: true });
          break;
        } catch {
          await new Promise((r) => setTimeout(r, 100));
        }
      }
      try { rmSync(userDataDir, { recursive: true, force: true }); } catch {}
    }
  });

  async function withPage(path, fn) {
    const { browserContextId } = await browser.cdp.send('Target.createBrowserContext');
    const { targetId } = await browser.cdp.send('Target.createTarget', {
      url: 'about:blank',
      browserContextId,
    });
    const { sessionId } = await browser.cdp.send('Target.attachToTarget', {
      targetId,
      flatten: true,
    });

    const consoleErrors = [];
    const pageErrors = [];
    const off = browser.cdp.onEvent((msg) => {
      if (msg.sessionId !== sessionId) return;
      if (msg.method === 'Runtime.exceptionThrown') {
        const d = msg.params?.exceptionDetails;
        pageErrors.push(d?.exception?.description || d?.text || 'Runtime.exceptionThrown');
      }
      if (msg.method === 'Runtime.consoleAPICalled' && msg.params?.type === 'error') {
        consoleErrors.push((msg.params.args || []).map((a) => a.value ?? a.description ?? '').join(' '));
      }
    });

    const evalJs = async (expression) => {
      const res = await browser.cdp.send(
        'Runtime.evaluate',
        { expression, awaitPromise: true, returnByValue: true },
        sessionId,
      );
      if (res.exceptionDetails) {
        throw new Error(`Page eval error: ${res.exceptionDetails.exception?.description || res.exceptionDetails.text}`);
      }
      return res.result?.value;
    };

    try {
      await browser.cdp.send('Page.enable', {}, sessionId);
      await browser.cdp.send('Runtime.enable', {}, sessionId);
      await browser.cdp.send('Emulation.setDeviceMetricsOverride', {
        width: 960, height: 800, deviceScaleFactor: 1, mobile: false,
      }, sessionId);

      const loadDone = new Promise((resolveLoad) => {
        const offLoad = browser.cdp.onEvent((msg) => {
          if (msg.sessionId === sessionId && msg.method === 'Page.loadEventFired') {
            offLoad();
            resolveLoad();
          }
        });
      });
      await browser.cdp.send('Page.navigate', { url: `${baseUrl}${path}` }, sessionId);
      await loadDone;

      await evalJs(`new Promise((resolve, reject) => {
        const t0 = Date.now();
        const tick = () => {
          if (window.__lpReady) return resolve(true);
          if (Date.now() - t0 > 15000) return reject(new Error('Timed out waiting for __lpReady'));
          setTimeout(tick, 20);
        };
        tick();
      })`);

      return await fn({ evalJs, cdp: browser.cdp, sessionId, consoleErrors, pageErrors });
    } finally {
      off();
      try { await browser.cdp.send('Target.closeTarget', { targetId }); } catch {}
      try { await browser.cdp.send('Target.disposeBrowserContext', { browserContextId }); } catch {}
    }
  }

  function skipOrFailIfMissing(t) {
    if (!wasmDir) {
      if (requireReal) assert.fail('LAKEPORT_REQUIRE_REAL_WASM=1 but no freshly linked KeyedReorderRoot app_lp2.{js,wasm} was provided');
      t.skip('no compiled KeyedReorderRoot app_lp2.{js,wasm}; set LAKEPORT_KEYED_REORDER_WASM_DIR to run');
      return true;
    }
    if (!chromiumBin) {
      if (requireBrowser) assert.fail('LAKEPORT_REQUIRE_BROWSER=1 but no Chromium binary found');
      t.skip('no Chromium binary found');
      return true;
    }
    return false;
  }

  test('focused FIRST item (Row 1, moved by LIS head-to-tail) preserves focus, selection, scroll, and zero physical input writes via native moveBefore', async (t) => {
    if (skipOrFailIfMissing(t)) return;
    await withPage('/native', async ({ evalJs, pageErrors, consoleErrors }) => {
      const res = await evalJs(`(async () => {
        const lp = window.__lp;
        const list = document.querySelector('[data-role="keyed-list"]');
        const row1 = document.querySelector('[data-row-key="1"]');
        const row1Input = document.querySelector('[data-row-input="1"]');
        const row1Scroll = document.querySelector('[data-row-scroll="1"]');
        const row3Input = document.querySelector('[data-row-input="3"]');
        const row3Scroll = document.querySelector('[data-row-scroll="3"]');

        let blurCount = 0;
        let focusCount = 0;
        row1Input.addEventListener('blur', () => { blurCount++; });
        row1Input.addEventListener('focus', () => { focusCount++; });

        list.scrollTop = 30;
        row1Scroll.scrollTop = 45;
        row3Scroll.scrollTop = 50;
        row1Input.focus();
        row1Input.setSelectionRange(1, 4, 'forward');
        const beforeFocus = focusCount;
        const beforeBlur = blurCount;

        lp.resetSpies();
        document.querySelector('[data-action="head-to-tail"]').click();
        await new Promise((r) => setTimeout(r, 30));
        lp.stopSpy();

        const commit = lp.commitLog[0];
        return {
          hasMoveBefore: lp.hasMoveBefore,
          order: lp.rowOrder(),
          sameRow1El: document.querySelector('[data-row-key="1"]') === row1,
          sameRow1Input: document.querySelector('[data-row-input="1"]') === row1Input,
          sameRow3Input: document.querySelector('[data-row-input="3"]') === row3Input,
          activeIsRow1: document.activeElement === row1Input,
          selectionStart: row1Input.selectionStart,
          selectionEnd: row1Input.selectionEnd,
          selectionDirection: row1Input.selectionDirection,
          row1ScrollTop: row1Scroll.scrollTop,
          row3ScrollTop: row3Scroll.scrollTop,
          listScrollTop: list.scrollTop,
          blurDelta: blurCount - beforeBlur,
          focusDelta: focusCount - beforeFocus,
          commitCount: lp.commitLog.length,
          commitOps: lp.commitLog.map((c) => ({ place: c.placeOps.length, setEl: c.setElementOps.length })),
          placeOpCount: commit?.placeOps?.length ?? -1,
          movedDelta: commit?.movedDelta ?? -1,
          atomicDelta: commit?.atomicDelta ?? -1,
          fallbackDelta: commit?.fallbackDelta ?? -1,
          physicalValueWrites: lp.physicalValueWrites,
          valueWritePolicies: (commit?.setElementOps ?? []).filter((o) => o.valueWrite).map((o) => o.valueWrite),
        };
      })()`);

      assert.deepEqual(pageErrors, []);
      assert.deepEqual(consoleErrors, []);
      assert.equal(res.hasMoveBefore, true, 'expected Chrome 159 to expose Element.prototype.moveBefore');
      assert.deepEqual(res.order, ['2', '3', '4', '5', '1']);
      assert.equal(res.sameRow1El, true);
      assert.equal(res.sameRow1Input, true);
      assert.equal(res.sameRow3Input, true);
      assert.ok(res.commitCount >= 1);
      assert.equal(res.placeOpCount, 1, 'LIS head-to-tail must emit exactly 1 .place op');
      assert.equal(res.movedDelta, 1);
      assert.equal(res.atomicDelta, 1, 'native path must use atomic moveBefore');
      assert.equal(res.fallbackDelta, 0);
      assert.equal(res.activeIsRow1, true, 'focused FIRST item (Row 1) must stay focused across LIS head-to-tail move');
      assert.equal(res.selectionStart, 1);
      assert.equal(res.selectionEnd, 4);
      assert.equal(res.selectionDirection, 'forward');
      assert.equal(res.row1ScrollTop, 45, 'moved Row 1 scrollTop must survive moveBefore');
      assert.equal(res.row3ScrollTop, 50, 'stationary Row 3 scrollTop must survive');
      // Outer keyed-list container is allowed to scroll to keep focused Row 1 anchored in view.
      assert.ok(res.listScrollTop >= 0, 'outer keyed-list remains scrollable');
      assert.equal(res.blurDelta, 0, 'atomic moveBefore must not fire blur on moved Row 1');
      assert.equal(res.focusDelta, 0, 'atomic moveBefore must not fire redundant focus on moved Row 1');
      assert.deepEqual(res.physicalValueWrites, [], 'kept inputs must receive zero physical DOM value writes');
      for (const vw of res.valueWritePolicies) {
        assert.equal(vw[0], 0, 'every kept input setElement op must carry valueWrite=keep ([0])');
      }
    });
  });

  test('focused FIRST item (Row 1, moved by LIS head-to-tail) preserves REAL Blink IME composition via native moveBefore', async (t) => {
    if (skipOrFailIfMissing(t)) return;
    await withPage('/native', async ({ evalJs, cdp, sessionId, pageErrors, consoleErrors }) => {
      await evalJs(`(() => {
        const row1Input = document.querySelector('[data-row-input="1"]');
        const row1Scroll = document.querySelector('[data-row-scroll="1"]');
        row1Scroll.scrollTop = 45;
        row1Input.focus();
        row1Input.setSelectionRange(row1Input.value.length, row1Input.value.length);
        window.__imeEvents = [];
        for (const ev of ['compositionstart', 'compositionupdate', 'compositionend', 'blur']) {
          row1Input.addEventListener(ev, (e) => window.__imeEvents.push({ type: ev, data: e.data ?? null }));
        }
      })()`);

      // Start a real Blink IME composition session via CDP Input.imeSetComposition.
      await cdp.send('Input.imeSetComposition', {
        text: 'かな',
        selectionStart: 2,
        selectionEnd: 2,
      }, sessionId);

      const beforeReorder = await evalJs(`(() => {
        const row1Input = document.querySelector('[data-row-input="1"]');
        return {
          value: row1Input.value,
          isComposing: window.__lp.renderer.isComposing(),
          hasUnmigrated: window.__lp.renderer.hasUnmigratedInputState(),
          events: window.__imeEvents.slice(),
        };
      })()`);
      assert.equal(beforeReorder.value, 'alphaかな');
      assert.equal(beforeReorder.isComposing, true);
      assert.equal(beforeReorder.hasUnmigrated, true);

      // Reorder head-to-tail (moves Row 1 to tail via atomic moveBefore).
      const afterReorder = await evalJs(`(async () => {
        const lp = window.__lp;
        const row1Input = document.querySelector('[data-row-input="1"]');
        const row1Scroll = document.querySelector('[data-row-scroll="1"]');
        const eventsBefore = window.__imeEvents.length;
        lp.resetSpies();
        document.querySelector('[data-action="head-to-tail"]').click();
        await new Promise((r) => setTimeout(r, 30));
        lp.stopSpy();
        return {
          order: lp.rowOrder(),
          activeIsRow1: document.activeElement === row1Input,
          value: row1Input.value,
          scrollTop: row1Scroll.scrollTop,
          isComposing: lp.renderer.isComposing(),
          hasUnmigrated: lp.renderer.hasUnmigratedInputState(),
          eventsDuringReorder: window.__imeEvents.slice(eventsBefore),
          placeOpCount: lp.commitLog[0]?.placeOps?.length ?? -1,
          atomicDelta: lp.commitLog[0]?.atomicDelta ?? -1,
          physicalValueWrites: lp.physicalValueWrites,
        };
      })()`);

      assert.deepEqual(pageErrors, []);
      assert.deepEqual(consoleErrors, []);
      assert.deepEqual(afterReorder.order, ['2', '3', '4', '5', '1']);
      assert.equal(afterReorder.placeOpCount, 1);
      assert.equal(afterReorder.atomicDelta, 1);
      assert.equal(afterReorder.activeIsRow1, true);
      assert.equal(afterReorder.value, 'alphaかな', 'uncommitted IME draft on moved Row 1 must stay intact');
      assert.equal(afterReorder.scrollTop, 45);
      assert.equal(afterReorder.isComposing, true, 'live Blink IME composition on moved Row 1 must survive moveBefore');
      assert.equal(afterReorder.hasUnmigrated, true);
      assert.deepEqual(afterReorder.eventsDuringReorder, [], 'moveBefore must not fire compositionend or blur');
      assert.deepEqual(afterReorder.physicalValueWrites, []);

      // Commit the still-live IME composition after the reorder and verify Lean accepts the final text.
      await cdp.send('Input.insertText', { text: '漢字' }, sessionId);
      const afterCommit = await evalJs(`(async () => {
        await new Promise((r) => setTimeout(r, 30));
        const row1Input = document.querySelector('[data-row-input="1"]');
        const node = [...window.__lp.renderer.nodes.values()].find((n) => n.el === row1Input);
        return {
          value: row1Input.value,
          modelValue: node?.props?.content?.value ?? null,
          isComposing: window.__lp.renderer.isComposing(),
        };
      })()`);
      assert.equal(afterCommit.value, 'alpha漢字', 'committing live IME composition after moveBefore must replace preedit text');
      assert.equal(afterCommit.modelValue, 'alpha漢字', 'committed IME text must replay cleanly into Lean model');
      assert.equal(afterCommit.isComposing, false);
    });
  });

  test('focused STATIONARY sibling (Row 3, LIS-kept) preserves focus, selection, scroll, and live Blink IME composition on head-to-tail reorder', async (t) => {
    if (skipOrFailIfMissing(t)) return;
    await withPage('/native', async ({ evalJs, cdp, sessionId, pageErrors, consoleErrors }) => {
      // Part A: selection + scroll on stationary Row 3
      const selRes = await evalJs(`(async () => {
        const lp = window.__lp;
        const row3Input = document.querySelector('[data-row-input="3"]');
        const row3Scroll = document.querySelector('[data-row-scroll="3"]');
        row3Scroll.scrollTop = 55;
        row3Input.focus();
        row3Input.setSelectionRange(1, 4, 'forward');

        lp.resetSpies();
        document.querySelector('[data-action="head-to-tail"]').click();
        await new Promise((r) => setTimeout(r, 30));
        lp.stopSpy();

        return {
          order: lp.rowOrder(),
          activeIsRow3: document.activeElement === row3Input,
          selectionStart: row3Input.selectionStart,
          selectionEnd: row3Input.selectionEnd,
          scrollTop: row3Scroll.scrollTop,
          placeOpCount: lp.commitLog[0]?.placeOps?.length ?? -1,
          physicalValueWrites: lp.physicalValueWrites,
        };
      })()`);
      assert.deepEqual(selRes.order, ['2', '3', '4', '5', '1']);
      assert.equal(selRes.placeOpCount, 1);
      assert.equal(selRes.activeIsRow3, true);
      assert.equal(selRes.selectionStart, 1);
      assert.equal(selRes.selectionEnd, 4);
      assert.equal(selRes.scrollTop, 55);
      assert.deepEqual(selRes.physicalValueWrites, []);

      // Part B: live IME composition on stationary Row 3 across another head-to-tail reorder
      await evalJs(`(() => {
        const row3Input = document.querySelector('[data-row-input="3"]');
        row3Input.focus();
        row3Input.setSelectionRange(row3Input.value.length, row3Input.value.length);
        window.__row3ImeEvents = [];
        for (const ev of ['compositionstart', 'compositionend', 'blur']) {
          row3Input.addEventListener(ev, () => window.__row3ImeEvents.push(ev));
        }
      })()`);
      await cdp.send('Input.imeSetComposition', { text: 'てすと', selectionStart: 3, selectionEnd: 3 }, sessionId);

      const imeRes = await evalJs(`(async () => {
        const lp = window.__lp;
        const row3Input = document.querySelector('[data-row-input="3"]');
        const eventsBefore = window.__row3ImeEvents.length;
        lp.resetSpies();
        document.querySelector('[data-action="head-to-tail"]').click();
        await new Promise((r) => setTimeout(r, 30));
        lp.stopSpy();
        return {
          order: lp.rowOrder(),
          activeIsRow3: document.activeElement === row3Input,
          value: row3Input.value,
          isComposing: lp.renderer.isComposing(),
          eventsDuringReorder: window.__row3ImeEvents.slice(eventsBefore),
          placeOpCount: lp.commitLog[0]?.placeOps?.length ?? -1,
          physicalValueWrites: lp.physicalValueWrites,
        };
      })()`);
      assert.deepEqual(pageErrors, []);
      assert.deepEqual(consoleErrors, []);
      assert.deepEqual(imeRes.order, ['3', '4', '5', '1', '2']);
      assert.equal(imeRes.placeOpCount, 1);
      assert.equal(imeRes.activeIsRow3, true);
      assert.equal(imeRes.value, 'gammaてすと');
      assert.equal(imeRes.isComposing, true);
      assert.deepEqual(imeRes.eventsDuringReorder, []);
      assert.deepEqual(imeRes.physicalValueWrites, []);
    });
  });

  test('compatibility fallback (moveBefore unavailable): state-preserving same-parent sibling relocation preserves focus, selection, scroll, zero blur/focus churn, and live Blink CDP preedit on moved Row 1 and Row 3', async (t) => {
    if (skipOrFailIfMissing(t)) return;
    await withPage('/fallback', async ({ evalJs, cdp, sessionId, pageErrors, consoleErrors }) => {
      // Part A: Moved Row 1 with focus, selection, scroll, and uncommitted draft value.
      // Same-parent fallback keeps Row 1 connected and relocates intervening siblings [2,3,4,5] before Row 1.
      const movedFallback = await evalJs(`(async () => {
        const lp = window.__lp;
        const row1Input = document.querySelector('[data-row-input="1"]');
        const row1Scroll = document.querySelector('[data-row-scroll="1"]');
        const row3Scroll = document.querySelector('[data-row-scroll="3"]');
        lp.setValueBypassSpy(row1Input, 'alpha-draft');
        row1Scroll.scrollTop = 45;
        row3Scroll.scrollTop = 37;
        row1Input.focus();
        row1Input.setSelectionRange(2, 7, 'forward');

        let blurCount = 0;
        let focusCount = 0;
        row1Input.addEventListener('blur', () => { blurCount++; });
        row1Input.addEventListener('focus', () => { focusCount++; });

        lp.resetSpies();
        document.querySelector('[data-action="head-to-tail"]').click();
        await new Promise((r) => setTimeout(r, 30));
        lp.stopSpy();

        const commit = lp.commitLog[0];
        return {
          hasMoveBefore: lp.hasMoveBefore,
          order: lp.rowOrder(),
          integrity: lp.domTreeIntegrity(),
          activeIsRow1: document.activeElement === row1Input,
          selectionStart: row1Input.selectionStart,
          selectionEnd: row1Input.selectionEnd,
          selectionDirection: row1Input.selectionDirection,
          value: row1Input.value,
          row1ScrollTop: row1Scroll.scrollTop,
          row3ScrollTop: row3Scroll.scrollTop,
          blurCount,
          focusCount,
          placeOpCount: commit?.placeOps?.length ?? -1,
          atomicDelta: commit?.atomicDelta ?? -1,
          fallbackDelta: commit?.fallbackDelta ?? -1,
          fallbackAnchoredDelta: commit?.fallbackAnchoredDelta ?? -1,
          physicalValueWrites: lp.physicalValueWrites,
        };
      })()`);

      assert.equal(movedFallback.hasMoveBefore, false, 'fallback page must disable Element.prototype.moveBefore');
      assert.deepEqual(movedFallback.order, ['2', '3', '4', '5', '1']);
      assert.equal(movedFallback.integrity.ok, true, JSON.stringify(movedFallback.integrity));
      assert.equal(movedFallback.placeOpCount, 1);
      assert.equal(movedFallback.atomicDelta, 0);
      assert.equal(movedFallback.fallbackDelta, 1);
      assert.equal(movedFallback.fallbackAnchoredDelta, 1, 'same-parent active move must use anchored sibling relocation');
      assert.equal(movedFallback.activeIsRow1, true, 'anchored fallback must keep moved Row 1 continuously focused');
      assert.equal(movedFallback.blurCount, 0, 'anchored fallback must fire zero blur events');
      assert.equal(movedFallback.focusCount, 0, 'anchored fallback must fire zero redundant focus events');
      assert.equal(movedFallback.selectionStart, 2);
      assert.equal(movedFallback.selectionEnd, 7);
      assert.equal(movedFallback.selectionDirection, 'forward');
      assert.equal(movedFallback.value, 'alpha-draft', 'fallback must not overwrite uncommitted input draft');
      assert.equal(movedFallback.row1ScrollTop, 45, 'anchored Row 1 scrollTop must survive');
      assert.equal(movedFallback.row3ScrollTop, 37, 'relocated intervening sibling Row 3 scrollTop must survive');
      assert.deepEqual(movedFallback.physicalValueWrites, []);

      // Part B: Stationary LIS-kept sibling (Row 3) keeps LIVE Blink CDP preedit without moveBefore.
      // Note: CDP Input.imeSetComposition exercises real Blink preedit state, distinct from physical OS IME.
      await evalJs(`(() => {
        const row3Input = document.querySelector('[data-row-input="3"]');
        const row3Scroll = document.querySelector('[data-row-scroll="3"]');
        row3Scroll.scrollTop = 50;
        row3Input.focus();
        row3Input.setSelectionRange(row3Input.value.length, row3Input.value.length);
        window.__fbRow3Ime = [];
        for (const ev of ['compositionstart', 'compositionend', 'blur', 'focus']) {
          row3Input.addEventListener(ev, () => window.__fbRow3Ime.push(ev));
        }
      })()`);
      await cdp.send('Input.imeSetComposition', { text: 'かな', selectionStart: 2, selectionEnd: 2 }, sessionId);

      const stationaryFallbackIme = await evalJs(`(async () => {
        const lp = window.__lp;
        const row3Input = document.querySelector('[data-row-input="3"]');
        const row3Scroll = document.querySelector('[data-row-scroll="3"]');
        const before = window.__fbRow3Ime.length;
        lp.resetSpies();
        document.querySelector('[data-action="head-to-tail"]').click(); // moves Row 2 (current head), Row 3 stays stationary!
        await new Promise((r) => setTimeout(r, 30));
        lp.stopSpy();
        return {
          order: lp.rowOrder(),
          integrity: lp.domTreeIntegrity(),
          activeIsRow3: document.activeElement === row3Input,
          value: row3Input.value,
          scrollTop: row3Scroll.scrollTop,
          isComposing: lp.renderer.isComposing(),
          eventsDuringReorder: window.__fbRow3Ime.slice(before),
          physicalValueWrites: lp.physicalValueWrites,
        };
      })()`);
      assert.deepEqual(stationaryFallbackIme.order, ['3', '4', '5', '1', '2']);
      assert.equal(stationaryFallbackIme.integrity.ok, true);
      assert.equal(stationaryFallbackIme.activeIsRow3, true);
      assert.equal(stationaryFallbackIme.value, 'gammaかな');
      assert.equal(stationaryFallbackIme.scrollTop, 50);
      assert.equal(stationaryFallbackIme.isComposing, true, 'LIS-kept stationary sibling preserves live Blink preedit in fallback');
      assert.deepEqual(stationaryFallbackIme.eventsDuringReorder, []);
      assert.deepEqual(stationaryFallbackIme.physicalValueWrites, []);

      // Part C: MOVED head item (now Row 3!) is actively composing without moveBefore.
      // Anchored same-parent relocation keeps Row 3 connected and moves intervening siblings [4,5,1,2]
      // before Row 3, preserving live Blink CDP preedit so Input.insertText REPLACES 'かな' with '漢字'.
      const movedFallbackIme = await evalJs(`(async () => {
        const lp = window.__lp;
        const row3Input = document.querySelector('[data-row-input="3"]');
        const row3Scroll = document.querySelector('[data-row-scroll="3"]');
        const row4Scroll = document.querySelector('[data-row-scroll="4"]');
        row4Scroll.scrollTop = 41;
        const before = window.__fbRow3Ime.length;
        lp.resetSpies();
        document.querySelector('[data-action="head-to-tail"]').click(); // moves Row 3 head->tail via anchored sibling relocation!
        await new Promise((r) => setTimeout(r, 30));
        lp.stopSpy();
        return {
          order: lp.rowOrder(),
          integrity: lp.domTreeIntegrity(),
          activeIsRow3: document.activeElement === row3Input,
          value: row3Input.value,
          row3ScrollTop: row3Scroll.scrollTop,
          row4ScrollTop: row4Scroll.scrollTop,
          isComposing: lp.renderer.isComposing(),
          hasUnmigrated: lp.renderer.hasUnmigratedInputState(),
          eventsDuringReorder: window.__fbRow3Ime.slice(before),
          fallbackDelta: lp.commitLog[0]?.fallbackDelta ?? -1,
          fallbackAnchoredDelta: lp.commitLog[0]?.fallbackAnchoredDelta ?? -1,
          physicalValueWrites: lp.physicalValueWrites,
        };
      })()`);
      assert.deepEqual(pageErrors, []);
      assert.deepEqual(consoleErrors, []);
      assert.deepEqual(movedFallbackIme.order, ['4', '5', '1', '2', '3']);
      assert.equal(movedFallbackIme.integrity.ok, true, JSON.stringify(movedFallbackIme.integrity));
      assert.equal(movedFallbackIme.fallbackDelta, 1);
      assert.equal(movedFallbackIme.fallbackAnchoredDelta, 1);
      assert.equal(movedFallbackIme.activeIsRow3, true, 'anchored fallback keeps moved composing Row 3 focused');
      assert.equal(movedFallbackIme.value, 'gammaかな', 'anchored fallback preserves uncommitted preedit text without DOM overwrite');
      assert.equal(movedFallbackIme.row3ScrollTop, 50);
      assert.equal(movedFallbackIme.row4ScrollTop, 41, 'relocated intervening sibling scrollTop preserved');
      assert.equal(movedFallbackIme.isComposing, true, 'same-parent anchored fallback must keep live Blink preedit active');
      assert.equal(movedFallbackIme.hasUnmigrated, true, 'unreported preedit draft registers as unmigrated input state');
      assert.deepEqual(movedFallbackIme.eventsDuringReorder, [], 'zero compositionend/blur/focus events during anchored same-parent reorder');
      assert.deepEqual(movedFallbackIme.physicalValueWrites, []);

      // Commit the still-live Blink CDP preedit: must REPLACE 'かな' with '漢字' ('gamma漢字', not 'gammaかな漢字')
      // and replay the committed text into the compiled Lean model.
      await cdp.send('Input.insertText', { text: '漢字' }, sessionId);
      const afterFallbackInsert = await evalJs(`(async () => {
        await new Promise((r) => setTimeout(r, 30));
        const row3Input = document.querySelector('[data-row-input="3"]');
        const node = [...window.__lp.renderer.nodes.values()].find((n) => n.el === row3Input);
        return {
          value: row3Input.value,
          modelValue: node?.props?.content?.value ?? null,
          isComposing: window.__lp.renderer.isComposing(),
          allEvents: window.__fbRow3Ime.slice(),
        };
      })()`);
      assert.equal(afterFallbackInsert.value, 'gamma漢字', 'anchored same-parent fallback preserves Blink preedit range so insertText replaces かな with 漢字');
      assert.equal(afterFallbackInsert.modelValue, 'gamma漢字', 'committed IME text replays cleanly into compiled Lean model');
      assert.equal(afterFallbackInsert.isComposing, false);
    });
  });

  test('tail-to-head (1 op), reverse, bump-tick (0 moves, 0 input writes), and force-row-1 (1 targeted physical write only)', async (t) => {
    if (skipOrFailIfMissing(t)) return;
    await withPage('/native', async ({ evalJs, pageErrors, consoleErrors }) => {
      const res = await evalJs(`(async () => {
        const lp = window.__lp;

        lp.resetSpies();
        document.querySelector('[data-action="tail-to-head"]').click();
        await new Promise((r) => setTimeout(r, 30));
        const t2h = { order: lp.rowOrder(), placeOps: lp.commitLog[0]?.placeOps?.length, writes: lp.physicalValueWrites.slice() };

        lp.resetSpies();
        document.querySelector('[data-action="reverse"]').click();
        await new Promise((r) => setTimeout(r, 30));
        const rev = { order: lp.rowOrder(), placeOps: lp.commitLog[0]?.placeOps?.length, writes: lp.physicalValueWrites.slice() };

        lp.resetSpies();
        document.querySelector('[data-action="bump-tick"]').click();
        await new Promise((r) => setTimeout(r, 30));
        const tick = { order: lp.rowOrder(), placeOps: lp.commitLog[0]?.placeOps?.length, writes: lp.physicalValueWrites.slice() };

        lp.resetSpies();
        document.querySelector('[data-action="force-row-1"]').click();
        await new Promise((r) => setTimeout(r, 30));
        const force1 = {
          order: lp.rowOrder(),
          placeOps: lp.commitLog[0]?.placeOps?.length,
          writes: lp.physicalValueWrites.slice(),
          row1Value: document.querySelector('[data-row-input="1"]').value,
        };
        lp.stopSpy();

        return { t2h, rev, tick, force1 };
      })()`);

      assert.deepEqual(pageErrors, []);
      assert.deepEqual(consoleErrors, []);
      assert.deepEqual(res.t2h.order, ['5', '1', '2', '3', '4']);
      assert.equal(res.t2h.placeOps, 1);
      assert.deepEqual(res.t2h.writes, []);

      assert.deepEqual(res.rev.order, ['4', '3', '2', '1', '5']);
      assert.equal(res.rev.placeOps, 4);
      assert.deepEqual(res.rev.writes, []);

      assert.deepEqual(res.tick.order, ['4', '3', '2', '1', '5']);
      assert.equal(res.tick.placeOps, 0);
      assert.deepEqual(res.tick.writes, []);

      assert.equal(res.force1.placeOps, 0);
      assert.equal(res.force1.row1Value, 'synced-2');
      assert.equal(res.force1.writes.length, 1, 'explicit model value change on Row 1 must emit exactly 1 physical write');
      assert.equal(res.force1.writes[0].rowInput, '1');
      assert.equal(res.force1.writes[0].value, 'synced-2');
    });
  });

  test('tail-to-head (backward anchor) and reverse (4 ops) preserve live Blink CDP preedit, zero blur/focus churn, and scroll under BOTH /native moveBefore and /fallback anchored sibling relocation', async (t) => {
    if (skipOrFailIfMissing(t)) return;
    for (const mode of ['/native', '/fallback']) {
      await withPage(mode, async ({ evalJs, cdp, sessionId, pageErrors, consoleErrors }) => {
        await evalJs(`(() => {
          const row5Input = document.querySelector('[data-row-input="5"]');
          const row5Scroll = document.querySelector('[data-row-scroll="5"]');
          const row1Scroll = document.querySelector('[data-row-scroll="1"]');
          row5Scroll.scrollTop = 44;
          row1Scroll.scrollTop = 31;
          row5Input.focus();
          row5Input.setSelectionRange(row5Input.value.length, row5Input.value.length);
          window.__row5Events = [];
          for (const ev of ['compositionstart', 'compositionend', 'blur', 'focus']) {
            row5Input.addEventListener(ev, () => window.__row5Events.push(ev));
          }
        })()`);

        // Real Blink CDP preedit (distinct from physical OS IME).
        await cdp.send('Input.imeSetComposition', { text: 'かな', selectionStart: 2, selectionEnd: 2 }, sessionId);

        const afterT2H = await evalJs(`(async () => {
          const lp = window.__lp;
          const row5Input = document.querySelector('[data-row-input="5"]');
          const row5Scroll = document.querySelector('[data-row-scroll="5"]');
          const row1Scroll = document.querySelector('[data-row-scroll="1"]');
          const evBefore = window.__row5Events.length;
          lp.resetSpies();
          document.querySelector('[data-action="tail-to-head"]').click();
          await new Promise((r) => setTimeout(r, 30));
          lp.stopSpy();
          const c = lp.commitLog[0];
          return {
            order: lp.rowOrder(),
            integrity: lp.domTreeIntegrity(),
            activeIsRow5: document.activeElement === row5Input,
            value: row5Input.value,
            row5ScrollTop: row5Scroll.scrollTop,
            row1ScrollTop: row1Scroll.scrollTop,
            isComposing: lp.renderer.isComposing(),
            events: window.__row5Events.slice(evBefore),
            placeOps: c?.placeOps?.length ?? -1,
            atomicDelta: c?.atomicDelta ?? -1,
            fallbackAnchoredDelta: c?.fallbackAnchoredDelta ?? -1,
            writes: lp.physicalValueWrites.slice(),
          };
        })()`);

        assert.deepEqual(afterT2H.order, ['5', '1', '2', '3', '4'], `${mode} tail-to-head order`);
        assert.equal(afterT2H.integrity.ok, true, `${mode} integrity: ${JSON.stringify(afterT2H.integrity)}`);
        assert.equal(afterT2H.placeOps, 1);
        assert.equal(afterT2H.activeIsRow5, true);
        assert.equal(afterT2H.value, 'epsilonかな');
        assert.equal(afterT2H.row5ScrollTop, 44);
        assert.equal(afterT2H.row1ScrollTop, 31);
        assert.equal(afterT2H.isComposing, true);
        assert.deepEqual(afterT2H.events, []);
        assert.deepEqual(afterT2H.writes, []);
        if (mode === '/native') {
          assert.equal(afterT2H.atomicDelta, 1);
        } else {
          assert.equal(afterT2H.atomicDelta, 0);
          assert.equal(afterT2H.fallbackAnchoredDelta, 1, 'tail-to-head backward move must use anchored sibling relocation');
        }

        // Reverse (4 place ops in one commit) while Row 5 is STILL composing!
        const afterRev = await evalJs(`(async () => {
          const lp = window.__lp;
          const row5Input = document.querySelector('[data-row-input="5"]');
          const row5Scroll = document.querySelector('[data-row-scroll="5"]');
          const row1Scroll = document.querySelector('[data-row-scroll="1"]');
          const evBefore = window.__row5Events.length;
          lp.resetSpies();
          document.querySelector('[data-action="reverse"]').click();
          await new Promise((r) => setTimeout(r, 30));
          lp.stopSpy();
          const c = lp.commitLog[0];
          return {
            order: lp.rowOrder(),
            integrity: lp.domTreeIntegrity(),
            activeIsRow5: document.activeElement === row5Input,
            value: row5Input.value,
            row5ScrollTop: row5Scroll.scrollTop,
            row1ScrollTop: row1Scroll.scrollTop,
            isComposing: lp.renderer.isComposing(),
            events: window.__row5Events.slice(evBefore),
            placeOps: c?.placeOps?.length ?? -1,
            atomicDelta: c?.atomicDelta ?? -1,
            fallbackDelta: c?.fallbackDelta ?? -1,
            writes: lp.physicalValueWrites.slice(),
          };
        })()`);

        assert.deepEqual(pageErrors, []);
        assert.deepEqual(consoleErrors, []);
        assert.deepEqual(afterRev.order, ['4', '3', '2', '1', '5'], `${mode} reverse order`);
        assert.equal(afterRev.integrity.ok, true, `${mode} reverse integrity: ${JSON.stringify(afterRev.integrity)}`);
        assert.equal(afterRev.placeOps, 4);
        assert.equal(afterRev.activeIsRow5, true);
        assert.equal(afterRev.value, 'epsilonかな');
        assert.equal(afterRev.row5ScrollTop, 44);
        assert.equal(afterRev.row1ScrollTop, 31);
        assert.equal(afterRev.isComposing, true);
        assert.deepEqual(afterRev.events, []);
        assert.deepEqual(afterRev.writes, []);
        if (mode === '/native') {
          assert.equal(afterRev.atomicDelta, 4);
        } else {
          assert.equal(afterRev.atomicDelta, 0);
          assert.equal(afterRev.fallbackDelta, 4);
        }

        // Commit the still-live Blink CDP preedit and verify replacement + Lean model sync.
        await cdp.send('Input.insertText', { text: '漢字' }, sessionId);
        const afterCommit = await evalJs(`(async () => {
          await new Promise((r) => setTimeout(r, 30));
          const row5Input = document.querySelector('[data-row-input="5"]');
          const node = [...window.__lp.renderer.nodes.values()].find((n) => n.el === row5Input);
          return {
            value: row5Input.value,
            modelValue: node?.props?.content?.value ?? null,
            isComposing: window.__lp.renderer.isComposing(),
          };
        })()`);
        assert.equal(afterCommit.value, 'epsilon漢字', `${mode}: insertText must replace かな with 漢字`);
        assert.equal(afterCommit.modelValue, 'epsilon漢字', `${mode}: Lean model must accept replaced text`);
        assert.equal(afterCommit.isComposing, false);
      });
    }
  });

  test('cross-parent reparenting of live Blink CDP preedit: succeeds atomically via /native moveBefore; refused in preflight under /fallback without DOM mutation or dropped preedit', async (t) => {
    if (skipOrFailIfMissing(t)) return;
    for (const mode of ['/native', '/fallback']) {
      await withPage(mode, async ({ evalJs, cdp, sessionId, pageErrors, consoleErrors }) => {
        await evalJs(`(async () => {
          const { DomRenderer } = await import('/runtime/dom-renderer.mjs');
          const host = document.createElement('div');
          host.id = 'cross-parent-host';
          document.body.appendChild(host);
          const divProps = {
            content: { kind: 'container', role: 'box' },
            label: '', enabled: true, events: [], router: null, flip: null,
            presentation: { className: '', vars: [], attrs: [] },
            draggable: null, dropZone: null, a11y: null,
          };
          const inputProps = {
            content: { kind: 'input', value: 'seed', placeholder: null, field: 1, inputType: 'text', checked: false, indeterminate: false, min: null, max: null, step: null, maxLength: null, pattern: null, autocomplete: null, readonly: false, required: false },
            label: 'CrossParent', enabled: true, events: [], router: null, flip: null,
            presentation: { className: '', vars: [], attrs: [] },
            draggable: null, dropZone: null, a11y: null,
          };
          const events = [];
          const compEndCallbacks = [];
          const r = new DomRenderer(host, {
            document,
            onInput: () => {},
            onCompositionEnd: (id) => compEndCallbacks.push(id),
          });
          r.commit([
            { op: { type: 'createElement', id: 1, props: divProps } },
            { op: { type: 'createElement', id: 2, props: divProps } },
            { op: { type: 'createElement', id: 3, props: inputProps } },
            { op: { type: 'place', id: 1, parent: null, index: 0 } },
            { op: { type: 'place', id: 2, parent: null, index: 1 } },
            { op: { type: 'place', id: 3, parent: 1, index: 0 } },
          ]);
          const inp = r.element(3);
          inp.focus();
          inp.setSelectionRange(inp.value.length, inp.value.length);
          for (const ev of ['compositionstart', 'compositionend', 'blur', 'focus']) {
            inp.addEventListener(ev, () => events.push(ev));
          }
          window.__cp = { r, events, compEndCallbacks };
        })()`);

        await cdp.send('Input.imeSetComposition', { text: 'かな', selectionStart: 2, selectionEnd: 2 }, sessionId);

        const moveRes = await evalJs(`(() => {
          const { r, events, compEndCallbacks } = window.__cp;
          const evBefore = events.length;
          let err = null;
          try {
            r.commit([{ op: { type: 'place', id: 3, parent: 2, index: 0 } }]);
          } catch (e) {
            err = { code: e?.code ?? null, reason: e?.reason ?? null, message: String(e?.message ?? e) };
          }
          const c1 = r.element(1);
          const c2 = r.element(2);
          const inp = r.element(3);
          return {
            err,
            parentIsC1: inp.parentNode === c1,
            parentIsC2: inp.parentNode === c2,
            c1Len: c1.childNodes.length,
            c2Len: c2.childNodes.length,
            activeIsInput: document.activeElement === inp,
            value: inp.value,
            isComposing: r.isComposing(),
            eventsDuringMove: events.slice(evBefore),
            compEndCallbacks: compEndCallbacks.slice(),
            movedAtomic: r.stats.movedAtomic,
          };
        })()`);

        assert.deepEqual(pageErrors, []);
        assert.deepEqual(consoleErrors, []);
        if (mode === '/native') {
          assert.equal(moveRes.err, null, 'native moveBefore must atomically reparent live Blink preedit');
          assert.equal(moveRes.parentIsC2, true);
          assert.equal(moveRes.c1Len, 0);
          assert.equal(moveRes.c2Len, 1);
          assert.ok(moveRes.movedAtomic >= 1);
          assert.equal(moveRes.activeIsInput, true);
          assert.equal(moveRes.isComposing, true);
          assert.deepEqual(moveRes.eventsDuringMove, []);
          assert.deepEqual(moveRes.compEndCallbacks, []);
        } else {
          assert.equal(moveRes.err?.code, 'ERR_COMPOSITION_MOVE_UNSUPPORTED');
          assert.equal(moveRes.err?.reason, 'cross-parent-no-moveBefore');
          assert.equal(moveRes.parentIsC1, true, 'preflight refusal must leave input untouched in container 1');
          assert.equal(moveRes.parentIsC2, false);
          assert.equal(moveRes.c1Len, 1);
          assert.equal(moveRes.c2Len, 0);
          assert.equal(moveRes.activeIsInput, true);
          assert.equal(moveRes.isComposing, true, 'refusal must NOT clear node.composing');
          assert.deepEqual(moveRes.eventsDuringMove, [], 'refusal must NOT fire blur or compositionend');
          assert.deepEqual(moveRes.compEndCallbacks, [], 'refusal must NOT fabricate onCompositionEnd');
        }

        // In BOTH modes (atomic move on /native, untouched preflight refusal on /fallback),
        // the live Blink CDP preedit survived intact so insertText replaces 'かな' with '漢字'.
        await cdp.send('Input.insertText', { text: '漢字' }, sessionId);
        const afterCommit = await evalJs(`(() => {
          const { r } = window.__cp;
          return { value: r.element(3).value, isComposing: r.isComposing() };
        })()`);
        assert.equal(afterCommit.value, 'seed漢字', `${mode}: Blink preedit must still replace かな with 漢字`);
        assert.equal(afterCommit.isComposing, false);
      });
    }
  });
});
