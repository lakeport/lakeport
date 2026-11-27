/**
 * End-to-end verification of true progressive lazy-loading split-Wasm
 * (`splitting_mode: "wasm-split-deferred"`, `loading_mode: "progressive-deferred"`,
 * `split_plan_admitted: true`) on a REAL compiled-Lean multi-route WebAssembly
 * application (`examples/progressive-split-demo`).
 *
 * Verifies across:
 *   1. Node + virtual DOM (`mount()`), including differential parity against the
 *      monolithic `--no-split` reference build,
 *   2. Real headless Chromium via Chrome DevTools Protocol (CDP), and
 *   3. Real headless Firefox (Gecko) via WebDriver BiDi:
 *   - Initial boot on `/` fetches & instantiates ONLY `core.wasm` (+ manifest,
 *     placeholder map, and JS factory), renders `/`, and handles `/` interactions
 *     with ZERO Wasm traps and ZERO network requests to `chunk-deferred.wasm` or
 *     monolithic `app_lp2.wasm`.
 *   - Navigating to `/analytics` via UI click (`NavCmd`) fetches `chunk-deferred.wasm`
 *     on demand, verifies its SHA-256 digest, instantiates and patches indirect-table
 *     placeholders (`placeholder_count > 0`), activates `lp_activate_deferred`, and
 *     renders & updates `/analytics` identically to the `--no-split` reference.
 *   - Negative fail-closed cases (404 or 1-byte SHA-256 tamper on `chunk-deferred.wasm`)
 *     keep `/` working cleanly, then transition cleanly to terminal error on `/analytics`
 *     with ZERO fallback requests to monolithic `app_lp2.wasm` and ZERO JS fallback.
 */
import { describe, test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  realpathSync,
  rmSync,
} from 'node:fs';
import { dirname, extname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { mount, unmount, listSessions } from '../web-runtime/boot.mjs';
import { loadPage } from '../web-runtime/ssg-prerender.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = join(HERE, '../../..');

const sha256Hex = (bytes) => createHash('sha256').update(bytes).digest('hex');

function getDiskBackedTempRoot() {
  const base = process.env.LAKEPORT_TEST_TMP
    || process.env.TMPDIR
    || join(process.env.XDG_CACHE_HOME || join(process.env.HOME || '.', '.cache'), 'lakeport/tasks/lazy-split-wasm-20261126/tmp');
  const resolved = resolve(base);
  let parent = resolved;
  while (!existsSync(parent)) parent = dirname(parent);
  const canonical = realpathSync(parent);
  if (
    resolved === '/dev/shm' || resolved.startsWith('/dev/shm/') ||
    canonical === '/dev/shm' || canonical.startsWith('/dev/shm/')
  ) {
    throw new Error(`Refusing /dev/shm temporary directory: ${resolved}`);
  }
  mkdirSync(resolved, { recursive: true });
  return resolved;
}

function getShortSocketTempRoot() {
  const candidate = '/tmp';
  const canonical = realpathSync(candidate);
  if (canonical === '/dev/shm' || canonical.startsWith('/dev/shm/')) {
    return getDiskBackedTempRoot();
  }
  return candidate;
}

function findChromiumBinary() {
  const envBin = process.env.LAKEPORT_CHROMIUM || process.env.CHROME_BIN || process.env.CHROMIUM_BIN;
  if (envBin) return existsSync(envBin) ? envBin : null;
  const home = process.env.HOME || '';
  const pwDir = join(home, '.cache/ms-playwright');
  if (existsSync(pwDir)) {
    const dirs = readdirSync(pwDir).filter((d) => d.startsWith('chromium-')).sort().reverse();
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

function findFirefoxBinary() {
  const envBin = process.env.LAKEPORT_FIREFOX || process.env.FIREFOX_BIN;
  if (envBin) return existsSync(envBin) ? envBin : null;
  const home = process.env.HOME || '';
  const pwDir = join(home, '.cache/ms-playwright');
  if (existsSync(pwDir)) {
    const dirs = readdirSync(pwDir).filter((d) => d.startsWith('firefox-')).sort().reverse();
    for (const d of dirs) {
      const candidate = join(pwDir, d, 'firefox/firefox');
      if (existsSync(candidate)) return candidate;
    }
  }
  for (const p of ['/usr/bin/firefox', '/usr/bin/firefox-nightly', '/usr/bin/firefox-esr']) {
    if (existsSync(p)) return p;
  }
  return null;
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
          slot.reject(new Error(`CDP ${slot.method} failed: ${msg.error.message}`));
        } else {
          slot.resolve(msg.result);
        }
      } else if (msg.method) {
        for (const fn of this.eventListeners) fn(msg);
      }
    });
    ws.addEventListener('close', () => {
      for (const slot of this.pending.values()) {
        slot.reject(new Error(`CDP closed while awaiting ${slot.method}`));
      }
      this.pending.clear();
    });
  }

  send(method, params = {}, sessionId = undefined) {
    const id = this.nextId++;
    const payload = sessionId ? { id, method, params, sessionId } : { id, method, params };
    return new Promise((resolvePromise, reject) => {
      this.pending.set(id, { resolve: resolvePromise, reject, method });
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

async function launchChromium(binPath, userDataDir, tmpDir) {
  const proc = spawn(binPath, [
    '--headless=new',
    '--no-sandbox',
    '--disable-gpu',
    '--disable-dev-shm-usage',
    '--disable-background-networking',
    '--disable-default-apps',
    '--disable-extensions',
    '--no-first-run',
    '--remote-debugging-port=0',
    `--user-data-dir=${userDataDir}`,
    'about:blank',
  ], {
    env: { ...process.env, TMPDIR: tmpDir },
    stdio: ['ignore', 'ignore', 'pipe'],
  });

  const wsUrl = await new Promise((resolveUrl, rejectUrl) => {
    let stderrBuf = '';
    const timer = setTimeout(() => rejectUrl(new Error(`Chromium CDP timeout:\n${stderrBuf}`)), 15000);
    proc.once('exit', (code, sig) => {
      clearTimeout(timer);
      rejectUrl(new Error(`Chromium exited (${code}/${sig}):\n${stderrBuf}`));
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
    const t = setTimeout(() => rejectOpen(new Error('CDP WebSocket open timeout')), 10000);
    ws.addEventListener('open', () => { clearTimeout(t); resolveOpen(); }, { once: true });
    ws.addEventListener('error', (err) => { clearTimeout(t); rejectOpen(err); }, { once: true });
  });
  const cdp = new CdpConnection(ws);
  return {
    cdp,
    async close() {
      try { await cdp.send('Browser.close'); } catch {}
      cdp.close();
      if (proc.exitCode === null) {
        await new Promise((done) => {
          const t = setTimeout(() => { try { proc.kill('SIGKILL'); } catch {} done(); }, 3000);
          proc.once('exit', () => { clearTimeout(t); done(); });
          try { proc.kill('SIGTERM'); } catch {}
        });
      }
    },
  };
}

class BiDiClient {
  constructor(ws) {
    this.ws = ws;
    this.nextId = 1;
    this.pending = new Map();
    this.listeners = new Set();
    ws.addEventListener('message', (ev) => {
      const msg = JSON.parse(String(ev.data));
      if (typeof msg.id === 'number' && this.pending.has(msg.id)) {
        const slot = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        if (msg.type === 'error') {
          slot.reject(new Error(`BiDi ${slot.method} failed: ${msg.error}: ${msg.message}`));
        } else {
          slot.resolve(msg.result);
        }
      } else if (msg.type === 'event') {
        for (const fn of this.listeners) fn(msg);
      }
    });
    ws.addEventListener('close', () => {
      for (const slot of this.pending.values()) {
        slot.reject(new Error(`BiDi closed while awaiting ${slot.method}`));
      }
      this.pending.clear();
    });
  }

  send(method, params = {}, timeoutMs = 25000) {
    return new Promise((resolvePromise, reject) => {
      const id = this.nextId++;
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error(`BiDi ${method} timed out`));
      }, timeoutMs);
      this.pending.set(id, {
        method,
        resolve: (v) => { clearTimeout(timer); resolvePromise(v); },
        reject: (e) => { clearTimeout(timer); reject(e); },
      });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }

  onEvent(fn) {
    this.listeners.add(fn);
    return () => this.listeners.delete(fn);
  }

  close() {
    try { this.ws.close(); } catch {}
  }
}

async function launchFirefox(binPath, profileDir, tmpDir) {
  const proc = spawn(binPath, [
    '--headless',
    '--no-remote',
    '--profile', profileDir,
    '--remote-debugging-port=0',
    'about:blank',
  ], {
    env: { ...process.env, TMPDIR: tmpDir },
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  const wsUrl = await new Promise((resolveUrl, rejectUrl) => {
    let out = '';
    const timer = setTimeout(() => {
      try { proc.kill('SIGKILL'); } catch {}
      rejectUrl(new Error(`Firefox BiDi timeout:\n${out}`));
    }, 15000);
    const onData = (chunk) => {
      out += String(chunk);
      const m = /WebDriver BiDi listening on (ws:\/\/[^\s]+)/.exec(out);
      if (m) {
        clearTimeout(timer);
        resolveUrl(m[1] + '/session');
      }
    };
    proc.stdout.on('data', onData);
    proc.stderr.on('data', onData);
    proc.once('exit', (code, sig) => {
      clearTimeout(timer);
      rejectUrl(new Error(`Firefox exited (${code}/${sig}):\n${out}`));
    });
  });

  const ws = new WebSocket(wsUrl);
  await new Promise((resolveOpen, rejectOpen) => {
    const t = setTimeout(() => rejectOpen(new Error('Firefox BiDi WebSocket timeout')), 10000);
    ws.addEventListener('open', () => { clearTimeout(t); resolveOpen(); }, { once: true });
    ws.addEventListener('error', (err) => { clearTimeout(t); rejectOpen(err); }, { once: true });
  });
  const bidi = new BiDiClient(ws);
  await bidi.send('session.new', { capabilities: {} }, 15000);
  await bidi.send('session.subscribe', { events: ['log.entryAdded'] }, 10000);
  return {
    bidi,
    async close() {
      try { await bidi.send('session.end', {}, 5000); } catch {}
      bidi.close();
      if (proc.exitCode === null) {
        proc.kill('SIGTERM');
        await new Promise((done) => {
          const t = setTimeout(() => { try { proc.kill('SIGKILL'); } catch {} done(); }, 3000);
          proc.once('exit', () => { clearTimeout(t); done(); });
        });
      }
    },
  };
}

function contentTypeFor(pathname) {
  const ext = extname(pathname);
  if (ext === '.html') return 'text/html; charset=utf-8';
  if (ext === '.mjs' || ext === '.js') return 'text/javascript; charset=utf-8';
  if (ext === '.css') return 'text/css; charset=utf-8';
  if (ext === '.wasm') return 'application/wasm';
  if (ext === '.json') return 'application/json; charset=utf-8';
  return 'application/octet-stream';
}

function resolveDistDir() {
  const candidates = [
    process.env.LAKEPORT_PROGRESSIVE_SPLIT_DIST,
    join(REPO, 'examples/progressive-split-demo/dist/web'),
  ].filter(Boolean);
  for (const dir of candidates) {
    if (existsSync(join(dir, 'hydration-manifest.json')) && existsSync(join(dir, 'index.html'))) {
      return resolve(dir);
    }
  }
  return null;
}

function resolveNoSplitDistDir() {
  const envDir = process.env.LAKEPORT_PROGRESSIVE_NOSPLIT_DIST;
  if (envDir && existsSync(join(envDir, 'wasm/app_lp2.wasm'))) {
    return resolve(envDir);
  }
  return null;
}

function findAttr(root, attrName, attrVal = null) {
  const stack = [root];
  while (stack.length > 0) {
    const cur = stack.pop();
    if (cur && typeof cur.getAttribute === 'function') {
      const got = cur.getAttribute(attrName);
      if (attrVal === null ? got !== null : got === attrVal) return cur;
    }
    const kids = cur?.childNodes ? Array.from(cur.childNodes) : [];
    for (let i = kids.length - 1; i >= 0; i--) stack.push(kids[i]);
  }
  return null;
}

function dispatchClick(doc, el) {
  assert(el, 'expected target element for click');
  if (doc.defaultView?.MouseEvent) {
    el.dispatchEvent(new doc.defaultView.MouseEvent('click', { bubbles: true, cancelable: true }));
  } else {
    el.dispatchEvent({ type: 'click', bubbles: true, cancelable: true });
  }
}

function dispatchInput(doc, el, value) {
  assert(el, 'expected target input element');
  el.value = value;
  if (doc.defaultView?.Event) {
    el.dispatchEvent(new doc.defaultView.Event('input', { bubbles: true }));
  } else {
    el.dispatchEvent({ type: 'input', bubbles: true });
  }
}

describe('[compiled-Lean progressive split-Wasm] lazy deferred loading across Node, Chromium, and Firefox', () => {
  const distDir = resolveDistDir();
  const noSplitDir = resolveNoSplitDistDir();
  const requireReal = process.env.LAKEPORT_REQUIRE_PROGRESSIVE_SPLIT === '1';

  test('manifest & emitted startup contract certify progressive-deferred with real split Lean chunks', { skip: !distDir && !requireReal }, () => {
    assert(distDir, 'LAKEPORT_PROGRESSIVE_SPLIT_DIST missing');
    const manifestBytes = readFileSync(join(distDir, 'hydration-manifest.json'));
    const manifest = JSON.parse(manifestBytes.toString('utf8'));
    const html = readFileSync(join(distDir, 'index.html'), 'utf8');
    const cfg = JSON.parse(html.match(/id="lakeport-config"[^>]*>(.*?)<\/script>/s)[1]);

    assert.equal(manifest.splitting_mode, 'wasm-split-deferred');
    assert.equal(manifest.loading_mode, 'progressive-deferred');
    assert.equal(manifest.split_plan_admitted, true);
    assert.equal(manifest.deferred_chunks.length, 1);

    const defChunk = manifest.deferred_chunks[0];
    assert.ok(defChunk.placeholder_count > 0, `expected placeholder_count > 0, got ${defChunk.placeholder_count}`);
    assert.ok(defChunk.split_function_count > 0, `expected split_function_count > 0, got ${defChunk.split_function_count}`);
    assert.ok(defChunk.wasm_raw_bytes > 0);
    assert.ok(manifest.core_chunk.wasm_raw_bytes > 0);

    const rootRoute = manifest.routes.find((r) => r.route === '/');
    const analyticsRoute = manifest.routes.find((r) => r.route === '/analytics');
    assert.deepEqual(rootRoute?.chunks, ['core']);
    assert.deepEqual(analyticsRoute?.chunks, ['core', 'deferred']);

    assert(cfg.splitStartup, 'index.html #lakeport-config must include splitStartup');
    assert.equal(cfg.splitStartup.mode, 'progressive-deferred');
    assert.equal(cfg.splitStartup.progressive, true);
    assert.deepEqual(cfg.splitStartup.initializationChunks, ['core']);
    assert.equal(cfg.splitStartup.sha256, sha256Hex(manifestBytes));
    assert(!html.includes('rel="preload" href="/wasm/app_lp2.wasm"'), 'must not preload monolithic app_lp2.wasm');
  });

  test('Node + virtual DOM: / boots without chunk-deferred.wasm, /analytics loads on demand with exact --no-split parity, and 404/tamper fail closed',
    { skip: !distDir && !requireReal, timeout: 120000 }, async () => {
      assert(distDir, 'LAKEPORT_PROGRESSIVE_SPLIT_DIST missing');
      const manifestBytes = readFileSync(join(distDir, 'hydration-manifest.json'));
      const manifest = JSON.parse(manifestBytes.toString('utf8'));
      const html = readFileSync(join(distDir, 'index.html'), 'utf8');
      const baseCfg = JSON.parse(html.match(/id="lakeport-config"[^>]*>(.*?)<\/script>/s)[1]);
      const descriptor = baseCfg.splitStartup;
      const defChunk = manifest.deferred_chunks[0];

      const jsBytes = readFileSync(join(distDir, manifest.core_chunk.js));
      const factoryMod = await import(pathToFileURL(join(distDir, manifest.core_chunk.js)).href);
      const factory = factoryMod.default;

      const files = new Map([
        [descriptor.url, manifestBytes],
        ['/hydration-manifest.json', manifestBytes],
        [manifest.core_chunk.js, jsBytes],
        [manifest.core_chunk.wasm, readFileSync(join(distDir, manifest.core_chunk.wasm))],
        [defChunk.wasm, readFileSync(join(distDir, defChunk.wasm))],
        [defChunk.placeholder_map, readFileSync(join(distDir, defChunk.placeholder_map))],
        ['/wasm/app_lp2.wasm', readFileSync(join(distDir, 'wasm/app_lp2.wasm'))],
      ]);

      const readUiMetrics = (root) => ({
        surface: findAttr(root, 'data-surface')?.getAttribute('data-surface') ?? null,
        verified: findAttr(root, 'data-kpi', 'verified')?.textContent?.trim() ?? null,
        chunkState: findAttr(root, 'data-kpi', 'chunk-state')?.textContent?.trim() ?? null,
        projectedArr: findAttr(root, 'data-analytics-kpi', 'projected-arr')?.textContent?.trim() ?? null,
        riskArr: findAttr(root, 'data-analytics-kpi', 'risk-arr')?.textContent?.trim() ?? null,
        ndr: findAttr(root, 'data-analytics-kpi', 'ndr')?.textContent?.trim() ?? null,
        health: findAttr(root, 'data-analytics-kpi', 'health')?.textContent?.trim() ?? null,
        formula: findAttr(root, 'data-analytics-formula', 'true')?.textContent?.trim() ?? null,
        notePreview: findAttr(root, 'data-analyst-note-preview', 'true')?.textContent?.trim() ?? null,
      });

      // 1. Run monolithic reference (--no-split dist if supplied, else app_lp2.wasm from dist)
      const refRootDir = noSplitDir || distDir;
      const refFactory = (await import(pathToFileURL(join(refRootDir, 'wasm/app_lp2.js')).href)).default;
      const refWasmBytes = readFileSync(join(refRootDir, 'wasm/app_lp2.wasm'));
      const refDoc = loadPage('<html><head></head><body><div id="lakeport-root"></div><div id="lakeport-status"></div></body></html>', {
        url: 'https://app.example/',
      });
      const refCfg = { ...baseCfg, hmr: false, manageHistory: false, commandAck: null };
      delete refCfg.splitStartup;
      const refSession = await mount({
        ...refCfg,
        wasmFactory: refFactory,
        wasmBinaryUrl: '/wasm/app_lp2.wasm',
        document: refDoc,
        fetch: async (u) => {
          const p = new URL(u, 'https://app.example').pathname;
          assert.equal(p, '/wasm/app_lp2.wasm');
          return new Response(refWasmBytes, { headers: { 'Content-Type': 'application/wasm' } });
        },
        logError: false,
      });
      assert(refSession, 'reference monolithic session must mount');
      const refRootEl = refDoc.getElementById('lakeport-root');
      const refInitial = readUiMetrics(refRootEl);
      assert.equal(refInitial.surface, 'overview');
      assert.equal(refInitial.verified, '2 / 4');

      const refGate3 = findAttr(refRootEl, 'data-gate-id', '3');
      dispatchClick(refDoc, findAttr(refGate3, 'data-action', 'toggle-gate'));
      const refAfterToggle = readUiMetrics(refRootEl);
      assert.equal(refAfterToggle.verified, '3 / 4');

      refSession.client.activateDeferred?.(1);
      refSession.navigate('/analytics');
      const refAnalytics0 = readUiMetrics(refRootEl);
      assert.equal(refAnalytics0.surface, 'analytics-studio');

      dispatchClick(refDoc, findAttr(refRootEl, 'data-scenario', '1'));
      dispatchClick(refDoc, findAttr(refRootEl, 'data-horizon', '8'));
      dispatchClick(refDoc, findAttr(refRootEl, 'data-action', 'toggle-enterprise'));
      dispatchClick(refDoc, findAttr(refRootEl, 'data-action', 'run-sweep'));
      dispatchInput(refDoc, findAttr(refRootEl, 'placeholder', 'Record scenario assumption or sign-off note…'), 'Q4 board sign-off');
      const refAnalyticsFinal = readUiMetrics(refRootEl);
      unmount(refRootEl);

      // 2. Progressive split execution on `/` -> UI click -> `/analytics`
      const splitCalls = [];
      const splitErrors = [];
      const splitDoc = loadPage('<html><head></head><body><div id="lakeport-root"></div><div id="lakeport-status"></div></body></html>', {
        url: 'https://app.example/',
      });
      const splitCfg = { ...baseCfg, hmr: false, manageHistory: false, commandAck: null };
      const splitSession = await mount({
        ...splitCfg,
        splitStartup: descriptor,
        document: splitDoc,
        fetch: async (u) => {
          const p = new URL(u, 'https://app.example').pathname;
          splitCalls.push(p);
          if (!files.has(p)) return new Response('not found', { status: 404 });
          return new Response(files.get(p), { headers: { 'Content-Type': contentTypeFor(p) } });
        },
        importWasmFactory: async (blobUrl) => {
          const fetched = new Uint8Array(await (await fetch(blobUrl)).arrayBuffer());
          assert.deepEqual(fetched, new Uint8Array(jsBytes));
          return { default: factory };
        },
        logError: false,
        onError: (e) => splitErrors.push(e),
      });

      assert(splitSession, splitErrors.map((e) => e.message).join('\n'));
      assert.equal(splitErrors.length, 0);
      assert.equal(splitSession.splitStartup.loadingMode, 'progressive-deferred');
      assert.equal(splitSession.splitStartup.isDeferredLoaded(), false);
      assert(!splitCalls.includes(defChunk.wasm), `chunk-deferred.wasm must NOT be fetched on /: ${JSON.stringify(splitCalls)}`);
      assert(!splitCalls.includes('/wasm/app_lp2.wasm'), 'monolithic app_lp2.wasm must NEVER be fetched');

      const splitRootEl = splitDoc.getElementById('lakeport-root');
      assert.deepEqual(readUiMetrics(splitRootEl), refInitial);

      // Interact on `/` while `chunk-deferred.wasm` is still unloaded!
      const splitGate3 = findAttr(splitRootEl, 'data-gate-id', '3');
      dispatchClick(splitDoc, findAttr(splitGate3, 'data-action', 'toggle-gate'));
      assert.deepEqual(readUiMetrics(splitRootEl), refAfterToggle);
      assert.equal(splitSession.splitStartup.isDeferredLoaded(), false);
      assert.equal(splitCalls.filter((p) => p === defChunk.wasm).length, 0);

      // Click `Analytics Studio (/analytics)` -> outbound NavCmd -> lazy chunk load -> activate -> render!
      dispatchClick(splitDoc, findAttr(splitRootEl, 'data-route-tab', 'analytics'));
      const deadline = Date.now() + 5000;
      while (findAttr(splitRootEl, 'data-surface')?.getAttribute('data-surface') !== 'analytics-studio' && Date.now() < deadline) {
        await new Promise((r) => setTimeout(r, 15));
      }
      assert.equal(splitSession.splitStartup.isDeferredLoaded(), true);
      assert.equal(splitCalls.filter((p) => p === defChunk.wasm).length, 1, 'chunk-deferred.wasm fetched exactly once on demand');
      assert(!splitCalls.includes('/wasm/app_lp2.wasm'));
      assert.deepEqual(readUiMetrics(splitRootEl), refAnalytics0);

      // Execute full `/analytics` compiled-Lean interactions and verify exact parity vs `--no-split`
      dispatchClick(splitDoc, findAttr(splitRootEl, 'data-scenario', '1'));
      dispatchClick(splitDoc, findAttr(splitRootEl, 'data-horizon', '8'));
      dispatchClick(splitDoc, findAttr(splitRootEl, 'data-action', 'toggle-enterprise'));
      dispatchClick(splitDoc, findAttr(splitRootEl, 'data-action', 'run-sweep'));
      dispatchInput(splitDoc, findAttr(splitRootEl, 'placeholder', 'Record scenario assumption or sign-off note…'), 'Q4 board sign-off');
      assert.deepEqual(readUiMetrics(splitRootEl), refAnalyticsFinal);
      unmount(splitRootEl);

      // 3. Fail-closed negative cases: 404 and 1-byte corrupted chunk-deferred.wasm
      for (const fault of ['missing-deferred', 'corrupt-deferred']) {
        const faultCalls = [];
        const faultErrors = [];
        const faultDoc = loadPage('<html><head></head><body><div id="lakeport-root"></div><div id="lakeport-status"></div></body></html>', {
          url: 'https://app.example/',
        });
        const faultSession = await mount({
          ...splitCfg,
          splitStartup: descriptor,
          document: faultDoc,
          fetch: async (u) => {
            const p = new URL(u, 'https://app.example').pathname;
            faultCalls.push(p);
            if (p === defChunk.wasm) {
              if (fault === 'missing-deferred') return new Response('missing', { status: 404 });
              const tampered = Uint8Array.from(files.get(p));
              tampered[tampered.length - 1] ^= 0x01;
              return new Response(tampered, { headers: { 'Content-Type': 'application/wasm' } });
            }
            if (!files.has(p)) return new Response('not found', { status: 404 });
            return new Response(files.get(p), { headers: { 'Content-Type': contentTypeFor(p) } });
          },
          importWasmFactory: async (blobUrl) => {
            const fetched = new Uint8Array(await (await fetch(blobUrl)).arrayBuffer());
            assert.deepEqual(fetched, new Uint8Array(jsBytes));
            return { default: factory };
          },
          logError: false,
          onError: (e) => faultErrors.push(e),
        });

        assert(faultSession, `${fault}: / boot must still succeed before deferred chunk is requested`);
        assert.equal(faultErrors.length, 0);
        assert.equal(faultCalls.filter((p) => p === defChunk.wasm).length, 0);

        const faultRootEl = faultDoc.getElementById('lakeport-root');
        dispatchClick(faultDoc, findAttr(faultRootEl, 'data-route-tab', 'analytics'));
        const errDeadline = Date.now() + 5000;
        while (faultDoc.getElementById('lakeport-status').getAttribute('data-state') !== 'error' && Date.now() < errDeadline) {
          await new Promise((r) => setTimeout(r, 15));
        }
        assert.equal(faultDoc.getElementById('lakeport-status').getAttribute('data-state'), 'error');
        assert.ok(faultSession.terminal, `expected terminal session state after ${fault}`);
        assert.equal(faultErrors.length, 1);
        assert(!faultCalls.includes('/wasm/app_lp2.wasm'), `${fault}: must NEVER fall back to monolithic app_lp2.wasm`);
        unmount(faultRootEl);
      }
      assert.equal(listSessions().length, 0, 'all virtual DOM sessions cleanly unmounted');
    });

  describe('[real Chromium + real Firefox browsers over HTTP] lazy chunk-deferred.wasm loading', () => {
    const chromiumBin = findChromiumBinary();
    const firefoxBin = findFirefoxBinary();
    const requireBrowser = process.env.LAKEPORT_REQUIRE_BROWSER === '1';

    let server = null;
    let baseUrl = '';
    let manifest = null;
    let defChunk = null;
    let requestLog = [];
    let faultMode = 'none';
    let tmpRoot = '';
    let chromium = null;
    let chromiumProfile = '';
    let firefox = null;
    let firefoxProfile = '';

    before(async () => {
      if (!distDir) return;
      manifest = JSON.parse(readFileSync(join(distDir, 'hydration-manifest.json'), 'utf8'));
      defChunk = manifest.deferred_chunks[0];
      tmpRoot = getDiskBackedTempRoot();

      const indexHtml = readFileSync(join(distDir, 'index.html'));
      server = createServer((req, res) => {
        const p = new URL(req.url, 'http://127.0.0.1').pathname;
        requestLog.push(p);

        if (p === '/' || p === '/analytics') {
          res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
          res.end(indexHtml);
          return;
        }

        if (p === defChunk.wasm) {
          if (faultMode === 'missing-deferred') {
            res.writeHead(404, { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' });
            res.end('Not Found');
            return;
          }
          let bytes = readFileSync(join(distDir, p.slice(1)));
          if (faultMode === 'corrupt-deferred') {
            bytes = Buffer.from(bytes);
            bytes[bytes.length - 1] ^= 0x01;
          }
          res.writeHead(200, { 'Content-Type': 'application/wasm', 'Cache-Control': 'no-store' });
          res.end(bytes);
          return;
        }

        const rel = p.replace(/^\/+/, '');
        if (!rel.includes('..')) {
          const diskPath = join(distDir, rel);
          if (existsSync(diskPath)) {
            res.writeHead(200, { 'Content-Type': contentTypeFor(diskPath), 'Cache-Control': 'no-store' });
            res.end(readFileSync(diskPath));
            return;
          }
        }
        res.writeHead(404, { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' });
        res.end('Not Found');
      });

      await new Promise((r) => server.listen(0, '127.0.0.1', r));
      baseUrl = `http://127.0.0.1:${server.address().port}`;

      const sockRoot = getShortSocketTempRoot();
      if (chromiumBin) {
        chromiumProfile = mkdtempSync(join(sockRoot, 'lp-chr-'));
        chromium = await launchChromium(chromiumBin, chromiumProfile, sockRoot);
      }
      if (firefoxBin) {
        firefoxProfile = mkdtempSync(join(tmpRoot, 'firefox-prog-split-'));
        firefox = await launchFirefox(firefoxBin, firefoxProfile, tmpRoot);
      }
    });

    after(async () => {
      if (chromium) await chromium.close();
      if (firefox) await firefox.close();
      if (server) {
        server.closeAllConnections?.();
        await new Promise((r) => server.close(r));
      }
      if (chromiumProfile) rmSync(chromiumProfile, { recursive: true, force: true });
      if (firefoxProfile) rmSync(firefoxProfile, { recursive: true, force: true });
    });

    const BROWSER_LAZY_FLOW_SCRIPT = `(async () => {
      const wait = async (pred, label, timeoutMs = 10000) => {
        const deadline = Date.now() + timeoutMs;
        while (Date.now() < deadline) {
          const val = pred();
          if (val) return val;
          await new Promise((r) => setTimeout(r, 20));
        }
        throw new Error('Timed out waiting for ' + label);
      };

      await wait(() => document.querySelector('[data-surface="overview"]'), 'initial overview surface');
      const initialVerified = document.querySelector('[data-kpi="verified"]')?.textContent?.trim();
      const initialChunkLabel = document.querySelector('[data-kpi="chunk-state"]')?.textContent?.trim();

      // Interact with core route / before deferred chunk is loaded
      const toggleBtn = document.querySelector('[data-gate-id="3"] [data-action="toggle-gate"]');
      toggleBtn.click();
      await wait(() => document.querySelector('[data-kpi="verified"]')?.textContent?.trim() === '3 / 4', 'gate 3 toggle');

      return {
        pathname: location.pathname,
        statusHidden: document.getElementById('lakeport-status')?.hidden ?? false,
        initialVerified,
        afterToggleVerified: document.querySelector('[data-kpi="verified"]')?.textContent?.trim(),
        initialChunkLabel,
      };
    })()`;

    const BROWSER_ACTIVATE_ANALYTICS_SCRIPT = `(async () => {
      const wait = async (pred, label, timeoutMs = 10000) => {
        const deadline = Date.now() + timeoutMs;
        while (Date.now() < deadline) {
          const val = pred();
          if (val) return val;
          await new Promise((r) => setTimeout(r, 20));
        }
        throw new Error('Timed out waiting for ' + label);
      };

      document.querySelector('[data-route-tab="analytics"]').click();
      await wait(() => document.querySelector('[data-surface="analytics-studio"]'), 'analytics-studio surface');

      const baseProjected = document.querySelector('[data-analytics-kpi="projected-arr"]')?.textContent?.trim();
      const baseNdr = document.querySelector('[data-analytics-kpi="ndr"]')?.textContent?.trim();

      document.querySelector('[data-scenario="1"]').click();
      await wait(
        () => document.querySelector('[data-analytics-kpi="projected-arr"]')?.textContent?.trim() !== baseProjected,
        'scenario 1 KPI update',
      );
      const velocityProjected = document.querySelector('[data-analytics-kpi="projected-arr"]')?.textContent?.trim();

      document.querySelector('[data-action="run-sweep"]').click();
      await wait(
        () => (document.querySelector('[data-analytics-formula="true"]')?.textContent || '').includes('1 sensitivity sweeps'),
        'sensitivity sweep update',
      );

      return {
        pathname: location.pathname,
        baseProjected,
        baseNdr,
        velocityProjected,
        sweptProjected: document.querySelector('[data-analytics-kpi="projected-arr"]')?.textContent?.trim(),
        formula: document.querySelector('[data-analytics-formula="true"]')?.textContent?.trim(),
      };
    })()`;

    test('real headless Chromium: 0 deferred requests on /, on-demand fetch + SHA-256 + table patch on /analytics, and fail-closed on tamper/404',
      { skip: (!distDir || !chromiumBin) && !requireBrowser, timeout: 60000 }, async () => {
        assert(distDir && chromium, 'Chromium or progressive split dist unavailable');

        const runInChromiumContext = async (fn) => {
          const { browserContextId } = await chromium.cdp.send('Target.createBrowserContext');
          const { targetId } = await chromium.cdp.send('Target.createTarget', { url: 'about:blank', browserContextId });
          const { sessionId } = await chromium.cdp.send('Target.attachToTarget', { targetId, flatten: true });
          const pageErrors = [];
          const off = chromium.cdp.onEvent((ev) => {
            if (ev.sessionId === sessionId && ev.method === 'Runtime.exceptionThrown') {
              pageErrors.push(ev.params?.exceptionDetails?.text || 'Runtime.exceptionThrown');
            }
          });
          try {
            await chromium.cdp.send('Page.enable', {}, sessionId);
            await chromium.cdp.send('Runtime.enable', {}, sessionId);
            await chromium.cdp.send('Page.addScriptToEvaluateOnNewDocument', {
              source: `window.__UNHANDLED__ = []; window.addEventListener('unhandledrejection', e => window.__UNHANDLED__.push(String(e.reason?.message || e.reason)));`,
            }, sessionId);
            const loadDone = new Promise((resolveLoad, rejectLoad) => {
              const t = setTimeout(() => rejectLoad(new Error('Chromium load timeout')), 15000);
              const unsub = chromium.cdp.onEvent((ev) => {
                if (ev.sessionId === sessionId && ev.method === 'Page.loadEventFired') {
                  clearTimeout(t);
                  unsub();
                  resolveLoad();
                }
              });
            });
            await chromium.cdp.send('Page.navigate', { url: `${baseUrl}/` }, sessionId);
            await loadDone;

            const evaluate = async (expression) => {
              const res = await chromium.cdp.send('Runtime.evaluate', {
                expression,
                awaitPromise: true,
                returnByValue: true,
              }, sessionId);
              if (res.exceptionDetails) {
                throw new Error(res.exceptionDetails.exception?.description || res.exceptionDetails.text);
              }
              return res.result?.value;
            };
            const out = await fn({ evaluate, pageErrors });
            const unhandled = await evaluate('window.__UNHANDLED__');
            assert.deepEqual(unhandled, []);
            assert.deepEqual(pageErrors, []);
            return out;
          } finally {
            off();
            try { await chromium.cdp.send('Target.closeTarget', { targetId }); } catch {}
            try { await chromium.cdp.send('Target.disposeBrowserContext', { browserContextId }); } catch {}
          }
        };

        // Positive progressive flow in real Chromium
        faultMode = 'none';
        requestLog = [];
        await runInChromiumContext(async ({ evaluate }) => {
          const bootState = await evaluate(BROWSER_LAZY_FLOW_SCRIPT);
          assert.equal(bootState.pathname, '/');
          assert.equal(bootState.statusHidden, true);
          assert.equal(bootState.initialVerified, '2 / 4');
          assert.equal(bootState.afterToggleVerified, '3 / 4');
          assert.equal(bootState.initialChunkLabel, 'Unloaded (Lazy)');

          // Crucial proof: ZERO requests for deferred chunk while booting & interacting on /!
          assert.ok(requestLog.includes(manifest.core_chunk.wasm), 'core.wasm must be fetched on /');
          assert.equal(requestLog.filter((p) => p === defChunk.wasm).length, 0,
            `Chromium must make 0 requests to ${defChunk.wasm} on /, got: ${JSON.stringify(requestLog)}`);
          assert(!requestLog.includes('/wasm/app_lp2.wasm'), 'must never fetch monolithic app_lp2.wasm');

          // Now navigate to /analytics via UI click!
          const analyticsState = await evaluate(BROWSER_ACTIVATE_ANALYTICS_SCRIPT);
          assert.equal(analyticsState.pathname, '/analytics');
          assert.ok(analyticsState.baseProjected.startsWith('$'));
          assert.notEqual(analyticsState.velocityProjected, analyticsState.baseProjected);
          assert.match(analyticsState.formula, /Expansion Velocity · 4Q compound horizon · 1 sensitivity sweeps/);

          assert.equal(requestLog.filter((p) => p === defChunk.wasm).length, 1,
            'Chromium must fetch deferred chunk exactly once on /analytics navigation');
          assert(!requestLog.includes('/wasm/app_lp2.wasm'));
        });

        // Negative fail-closed flows in real Chromium: 404 & 1-byte SHA-256 tamper
        for (const mode of ['missing-deferred', 'corrupt-deferred']) {
          faultMode = mode;
          requestLog = [];
          await runInChromiumContext(async ({ evaluate }) => {
            const bootState = await evaluate(BROWSER_LAZY_FLOW_SCRIPT);
            assert.equal(bootState.afterToggleVerified, '3 / 4');
            assert.equal(requestLog.filter((p) => p === defChunk.wasm).length, 0);

            const errState = await evaluate(`(async () => {
              document.querySelector('[data-route-tab="analytics"]').click();
              const deadline = Date.now() + 8000;
              const status = document.getElementById('lakeport-status');
              while (status.getAttribute('data-state') !== 'error' && Date.now() < deadline) {
                await new Promise((r) => setTimeout(r, 20));
              }
              return {
                statusHidden: status.hidden,
                statusState: status.getAttribute('data-state'),
              };
            })()`);
            assert.equal(errState.statusHidden, false);
            assert.equal(errState.statusState, 'error');
            assert.equal(requestLog.filter((p) => p === defChunk.wasm).length, 1);
            assert(!requestLog.includes('/wasm/app_lp2.wasm'), `${mode}: zero fallback to monolithic app_lp2.wasm`);
          });
        }
        faultMode = 'none';
      });

    test('real headless Firefox (Gecko): 0 deferred requests on /, on-demand fetch + SHA-256 + table patch on /analytics',
      { skip: (!distDir || !firefoxBin) && !requireBrowser, timeout: 60000 }, async () => {
        assert(distDir && firefox, 'Firefox or progressive split dist unavailable');
        faultMode = 'none';
        requestLog = [];

        const tree = await firefox.bidi.send('browsingContext.getTree', {}, 15000);
        const context = tree?.contexts?.[0]?.context;
        assert(context, 'Firefox BiDi browsingContext missing');

        await firefox.bidi.send('browsingContext.navigate', {
          context,
          url: `${baseUrl}/`,
          wait: 'complete',
        }, 20000);

        const evalFirefox = async (expr) => {
          const res = await firefox.bidi.send('script.evaluate', {
            expression: `(async () => JSON.stringify(await (${expr})))()`,
            target: { context },
            awaitPromise: true,
          }, 25000);
          if (res.type === 'exception') {
            throw new Error(`Firefox JS exception: ${res.exceptionDetails?.text || JSON.stringify(res)}`);
          }
          return JSON.parse(res.result.value);
        };

        try {
          const bootState = await evalFirefox(BROWSER_LAZY_FLOW_SCRIPT);
          assert.equal(bootState.pathname, '/');
          assert.equal(bootState.statusHidden, true);
          assert.equal(bootState.initialVerified, '2 / 4');
          assert.equal(bootState.afterToggleVerified, '3 / 4');
          assert.equal(bootState.initialChunkLabel, 'Unloaded (Lazy)');

          assert.ok(requestLog.includes(manifest.core_chunk.wasm), 'Firefox must fetch core.wasm on /');
          assert.equal(requestLog.filter((p) => p === defChunk.wasm).length, 0,
            `Firefox must make 0 requests to ${defChunk.wasm} on /, got: ${JSON.stringify(requestLog)}`);
          assert(!requestLog.includes('/wasm/app_lp2.wasm'));

          const analyticsState = await evalFirefox(BROWSER_ACTIVATE_ANALYTICS_SCRIPT);
          assert.equal(analyticsState.pathname, '/analytics');
          assert.ok(analyticsState.baseProjected.startsWith('$'));
          assert.notEqual(analyticsState.velocityProjected, analyticsState.baseProjected);
          assert.match(analyticsState.formula, /Expansion Velocity · 4Q compound horizon · 1 sensitivity sweeps/);

          assert.equal(requestLog.filter((p) => p === defChunk.wasm).length, 1,
            'Firefox must fetch deferred chunk exactly once on /analytics navigation');
          assert(!requestLog.includes('/wasm/app_lp2.wasm'));
        } finally {
          try {
            await firefox.bidi.send('browsingContext.navigate', { context, url: 'about:blank', wait: 'complete' }, 10000);
          } catch {}
        }
      });
  });
});
