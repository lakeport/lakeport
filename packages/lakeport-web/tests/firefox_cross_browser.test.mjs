/**
 * Bounded real headless Firefox (Gecko) cross-browser regression tests for:
 *   1. Compiled Lean Wasm startup (`workspace-board`: streaming, buffered fallback, 404).
 *   2. Real Gecko `Element.prototype.moveBefore` and anchored compatibility `/fallback`
 *      on compiled Lean `KeyedReorderRoot` Wasm (focus, selection, scroll, zero blur/focus
 *      churn, DOM/mirror parity, zero physical input writes).
 *   3. Cross-parent reparenting under real Gecko `moveBefore` vs prior-publication
 *      refusal (`ERR_COMPOSITION_MOVE_UNSUPPORTED`) under `/fallback`.
 *
 * Evidence class & explicit protocol boundary:
 *   [real Firefox Nightly (Gecko) browser + compiled Lean Wasm + HTTP via WebDriver BiDi]
 *   - Uses Node 22 built-in WebSocket against Firefox `--remote-debugging-port=0`
 *     (WebDriver BiDi, zero external npm dependencies) and a disk-backed `--profile`
 *     (never `/dev/shm`).
 *   - Protocol boundary: W3C WebDriver BiDi does NOT expose a native IME preedit API
 *     comparable to Chromium CDP `Input.imeSetComposition`. Therefore:
 *       * Real Gecko focus, selection, scroll, `blur`/`focus` non-churn, Wasm execution,
 *         and native `Element.prototype.moveBefore` behavior ARE directly verified in Gecko.
 *       * Composition-flag assertions in Firefox use synthetic DOM `CompositionEvent`
 *         dispatch and are explicitly labeled as weaker synthetic-event evidence, NOT
 *         native Gecko preedit or physical OS IME proof.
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
  realpathSync,
  rmSync,
} from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = join(HERE, '../../..');
const RUNTIME_DIR = join(REPO, 'packages/lakeport-cli/web-runtime');

function findFirefoxBinary() {
  const envBin = process.env.LAKEPORT_FIREFOX || process.env.FIREFOX_BIN;
  if (envBin) return existsSync(envBin) ? envBin : null;

  const home = process.env.HOME || '';
  const pwDir = join(home, '.cache/ms-playwright');
  if (existsSync(pwDir)) {
    const dirs = readdirSync(pwDir)
      .filter((d) => d.startsWith('firefox-'))
      .sort()
      .reverse();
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

function findDirWithWasm(candidates) {
  for (const dir of candidates.filter(Boolean)) {
    if (existsSync(join(dir, 'app_lp2.js')) && existsSync(join(dir, 'app_lp2.wasm'))) {
      return dir;
    }
  }
  return null;
}

function getDiskBackedTempRoot() {
  const base = process.env.LAKEPORT_TEST_TMP
    || process.env.TMPDIR
    || join(process.env.XDG_CACHE_HOME || join(process.env.HOME || '.', '.cache'), 'lakeport/tasks/web-browser-test');
  const resolved = resolve(base);
  let parent = resolved;
  while (!existsSync(parent)) parent = dirname(parent);
  const canonical = realpathSync(parent);
  if (resolved === '/dev/shm' || resolved.startsWith('/dev/shm/') || canonical === '/dev/shm' || canonical.startsWith('/dev/shm/')) {
    throw new Error(`Refusing to place Firefox profile under /dev/shm (${resolved})`);
  }
  mkdirSync(resolved, { recursive: true });
  return resolved;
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
        slot.reject(new Error(`BiDi socket closed while awaiting ${slot.method}`));
      }
      this.pending.clear();
    });
  }

  send(method, params = {}, timeoutMs = 25000) {
    return new Promise((resolvePromise, reject) => {
      const id = this.nextId++;
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error(`BiDi ${method} timed out after ${timeoutMs}ms`));
      }, timeoutMs);
      this.pending.set(id, {
        method,
        resolve: (val) => { clearTimeout(timer); resolvePromise(val); },
        reject: (err) => { clearTimeout(timer); reject(err); },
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

async function launchFirefox(bin, profileDir, tmpDir) {
  const proc = spawn(bin, [
    '--headless',
    '--no-remote',
    '--profile', profileDir,
    '--remote-debugging-port=0',
    'about:blank',
  ], {
    env: { ...process.env, TMPDIR: tmpDir },
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  const wsUrl = await new Promise((resolvePromise, reject) => {
    let out = '';
    const timer = setTimeout(() => {
      try { proc.kill('SIGKILL'); } catch {}
      reject(new Error(`Timed out waiting for Firefox WebDriver BiDi endpoint.\nOutput:\n${out}`));
    }, 15000);
    const onData = (chunk) => {
      out += String(chunk);
      const m = /WebDriver BiDi listening on (ws:\/\/[^\s]+)/.exec(out);
      if (m) {
        clearTimeout(timer);
        resolvePromise(m[1] + '/session');
      }
    };
    proc.stdout.on('data', onData);
    proc.stderr.on('data', onData);
    proc.once('exit', (code, signal) => {
      clearTimeout(timer);
      reject(new Error(`Firefox exited prematurely (code=${code}, signal=${signal}).\nOutput:\n${out}`));
    });
  });

  const ws = new WebSocket(wsUrl);
  await new Promise((resolvePromise, reject) => {
    const t = setTimeout(() => reject(new Error('Timed out opening Firefox BiDi WebSocket')), 10000);
    ws.addEventListener('open', () => { clearTimeout(t); resolvePromise(); }, { once: true });
    ws.addEventListener('error', (e) => { clearTimeout(t); reject(new Error(`BiDi WebSocket error: ${e?.message ?? e}`)); }, { once: true });
  });
  const bidi = new BiDiClient(ws);
  await bidi.send('session.new', { capabilities: {} }, 15000);
  await bidi.send('session.subscribe', { events: ['log.entryAdded'] }, 10000);

  return {
    proc,
    bidi,
    async close() {
      try { await bidi.send('session.end', {}, 5000); } catch {}
      bidi.close();
      if (proc.exitCode === null && proc.signalCode === null) {
        proc.kill('SIGTERM');
        await new Promise((r) => {
          const t = setTimeout(() => { try { proc.kill('SIGKILL'); } catch {} r(); }, 3000);
          proc.once('exit', () => { clearTimeout(t); r(); });
        });
      }
    },
  };
}

describe('[real Firefox Nightly (Gecko) + compiled Lean Wasm + HTTP via WebDriver BiDi] cross-browser acceptance', () => {
  const firefoxBin = findFirefoxBinary();
  const keyedWasmDir = findDirWithWasm([
    process.env.LAKEPORT_KEYED_REORDER_WASM_DIR,
  ]);
  const boardWasmDir = findDirWithWasm([
    process.env.LAKEPORT_REAL_WASM_DIR,
    process.env.LAKEPORT_SSG_REAL_DIST ? join(process.env.LAKEPORT_SSG_REAL_DIST, 'wasm') : null,
    join(REPO, 'examples/workspace-board/dist/web/wasm'),
  ]);
  const requireFirefox = process.env.LAKEPORT_REQUIRE_FIREFOX === '1' || process.env.LAKEPORT_REQUIRE_BROWSER === '1';
  const requireReal = process.env.LAKEPORT_REQUIRE_REAL_WASM === '1';

  let server;
  let baseUrl;
  let browser;
  let tmpRoot;
  let profileDir;
  const splitDir = process.env.LAKEPORT_SPLIT_WASM_DIST;
  const requireSplit = process.env.LAKEPORT_REQUIRE_VERIFIED_SPLIT === '1';
  let splitManifest, splitDescriptor, splitHtml;
  const splitFiles = new Map();
  let splitFault = 'valid', useShippedRuntime = false;
  let splitRequests = [];
  const stalledResponses = new Set();

  before(async () => {
    if (requireSplit && !splitDir) throw new Error('required emitted split fixture missing');
    if (!firefoxBin || (!keyedWasmDir && !boardWasmDir)) return;
    const keyedJs = keyedWasmDir ? readFileSync(join(keyedWasmDir, 'app_lp2.js'), 'utf8') : null;
    const keyedWasm = keyedWasmDir ? readFileSync(join(keyedWasmDir, 'app_lp2.wasm')) : null;
    const boardJs = boardWasmDir ? readFileSync(join(boardWasmDir, 'app_lp2.js'), 'utf8') : null;
    const boardWasm = boardWasmDir ? readFileSync(join(boardWasmDir, 'app_lp2.wasm')) : null;

    if (splitDir) {
      splitHtml = readFileSync(join(splitDir, 'index.html'), 'utf8');
      splitDescriptor = JSON.parse(splitHtml.match(/id="lakeport-config"[^>]*>(.*?)<\/script>/s)[1]).splitStartup;
      assert(splitDescriptor, 'split fixture must contain an emitted startup descriptor');
      const bytes = readFileSync(join(splitDir, splitDescriptor.url));
      splitManifest = JSON.parse(bytes);
      splitFiles.set(splitDescriptor.url, bytes);
      for (const path of [splitManifest.core_chunk.js, splitManifest.core_chunk.wasm,
        splitManifest.deferred_chunks[0].wasm, splitManifest.deferred_chunks[0].placeholder_map]) {
        splitFiles.set(path, readFileSync(join(splitDir, path)));
      }
    }

    const keyedHtml = (disableMoveBefore) => `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>Firefox Keyed Reorder Validation</title>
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
</head>
<body>
  <div id="lakeport-root"></div>
  <div id="lakeport-status" role="status">Loading...</div>
  <script type="module">
    import { mount } from '/runtime/boot.mjs';

    const valueDesc = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
    const physicalValueWrites = [];
    let spyEnabled = false;
    Object.defineProperty(HTMLInputElement.prototype, 'value', {
      configurable: true,
      enumerable: valueDesc.enumerable,
      get() { return valueDesc.get.call(this); },
      set(v) {
        if (spyEnabled) {
          physicalValueWrites.push({
            rowInput: this.getAttribute('data-row-input'),
            nodeId: this.getAttribute('data-node'),
            value: String(v),
          });
        }
        return valueDesc.set.call(this, v);
      },
    });

    const commitLog = [];
    let mountErr = null;
    try {
      const session = await mount({
        app: 'keyed-reorder-firefox',
        wasm: '/keyed-wasm/app_lp2.js',
        hmr: false,
        onError: (e) => { mountErr = e; },
      });
      if (!session) throw mountErr || new Error('mount() returned null');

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
        const beforeAnchored = session.renderer.stats.movedFallbackAnchored ?? 0;
        const res = origCommit(applied);
        commitLog.push({
          ops,
          placeOps: ops.filter((o) => o.type === 'place'),
          movedDelta: session.renderer.stats.moved - beforeMoved,
          atomicDelta: session.renderer.stats.movedAtomic - beforeAtomic,
          fallbackDelta: session.renderer.stats.movedFallback - beforeFallback,
          fallbackAnchoredDelta: (session.renderer.stats.movedFallbackAnchored ?? 0) - beforeAnchored,
        });
        return res;
      };

      window.__lp = {
        session,
        renderer: session.renderer,
        commitLog,
        physicalValueWrites,
        ua: navigator.userAgent,
        hasMoveBefore: typeof Element.prototype.moveBefore === 'function',
        resetSpies() { commitLog.length = 0; physicalValueWrites.length = 0; spyEnabled = true; },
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
              return { ok: false, reason: 'parent-or-el-mismatch', id: mirrorIds[i] };
            }
          }
          return { ok: true, domIds };
        },
        setValueBypassSpy(el, val) {
          const prev = spyEnabled;
          spyEnabled = false;
          try { valueDesc.set.call(el, val); } finally { spyEnabled = prev; }
        },
      };
      window.__lpReady = true;
    } catch (err) {
      window.__lpError = String(err?.stack ?? err?.message ?? err);
    }
  </script>
</body>
</html>`;

    const boardHtml = (wasmUrl) => `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>Firefox Workspace Board Startup</title>
</head>
<body>
  <div id="lakeport-root"></div>
  <div id="lakeport-status" role="status">Loading...</div>
  <script type="module">
    import { mount } from '/runtime/boot.mjs';
    window.__bootResult = (async () => {
      let mountErr = null;
      const session = await mount({
        app: 'workspace-board-firefox',
        wasm: ${JSON.stringify(wasmUrl)},
        hmr: false,
        failure: 'Board startup failed.',
        onError: (e) => { mountErr = e; },
      });
      if (!session) {
        return {
          ok: false,
          error: String(mountErr?.message ?? mountErr ?? 'mount returned null'),
          statusText: document.getElementById('lakeport-status').textContent,
          statusState: document.getElementById('lakeport-status').getAttribute('data-state'),
        };
      }
      return {
        ok: true,
        ua: navigator.userAgent,
        hasMoveBefore: typeof Element.prototype.moveBefore === 'function',
        nodeCount: session.renderer.nodes.size,
        rootTextLen: (document.getElementById('lakeport-root').textContent || '').trim().length,
        statusHidden: document.getElementById('lakeport-status').hidden,
      };
    })();
  </script>
</body>
</html>`;

    server = createServer((req, res) => {
      const p = new URL(req.url, 'http://127.0.0.1').pathname;
      splitRequests.push(p);
      if (p === '/split/emitted' && splitHtml) {
        res.writeHead(200, {'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store'});
        res.end(splitHtml); return;
      }
      if (p === '/split/manual' || p === '/split/csp-block') {
        res.writeHead(200, {'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store',
          'Content-Security-Policy': "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'" +
            (p === '/split/csp-block' ? '' : ' blob:') + "; style-src 'self' 'unsafe-inline'"});
        res.end('<!doctype html><html><body><div id="lakeport-root"></div><div id="lakeport-status"></div></body></html>'); return;
      }
      if (splitFiles.has(p)) {
        if (splitFault === 'stalled-secondary' && p === splitManifest.deferred_chunks[0].wasm) {
          // Headers are delivered, but the body stays pending until the caller aborts.
          // No timer/profile/process survives the test's abort or server teardown.
          stalledResponses.add(res);
          res.once('close', () => stalledResponses.delete(res));
          res.writeHead(200, {'Content-Type': 'application/wasm', 'Cache-Control': 'no-store'});
          res.flushHeaders(); return;
        }
        if (splitFault === 'missing-secondary' && p === splitManifest.deferred_chunks[0].wasm) {
          res.writeHead(404); res.end('missing'); return;
        }
        let bytes = splitFiles.get(p);
        const corrupt = {'corrupt-factory': splitManifest.core_chunk.js,
          'corrupt-secondary': splitManifest.deferred_chunks[0].wasm,
          'corrupt-map': splitManifest.deferred_chunks[0].placeholder_map,
          'corrupt-manifest': splitDescriptor.url}[splitFault];
        if (p === corrupt) {bytes = Buffer.from(bytes); bytes[bytes.length - 1] ^= 1;}
        res.writeHead(200, {'Content-Type': p.endsWith('.wasm') ? 'application/wasm' :
          p.endsWith('.mjs') ? 'text/javascript; charset=utf-8' : 'application/json', 'Cache-Control': 'no-store'});
        res.end(bytes); return;
      }

      if (p.startsWith('/runtime/') && p.endsWith('.mjs')) {
        const name = p.slice('/runtime/'.length);
        const filePath = join(useShippedRuntime ? join(splitDir, 'runtime') : RUNTIME_DIR, name);
        if (!name.includes('/') && !name.includes('..') && existsSync(filePath)) {
          res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
          res.end(readFileSync(filePath));
          return;
        }
      }
      if (p === '/keyed-wasm/app_lp2.js' && keyedJs) {
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(keyedJs);
        return;
      }
      if (p === '/keyed-wasm/app_lp2.wasm' && keyedWasm) {
        res.writeHead(200, { 'Content-Type': 'application/wasm', 'Cache-Control': 'no-store' });
        res.end(keyedWasm);
        return;
      }
      if (p === '/board-wasm/app_lp2.js' && boardJs) {
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(boardJs);
        return;
      }
      if (p === '/board-wasm/app_lp2.wasm' && boardWasm) {
        res.writeHead(200, { 'Content-Type': 'application/wasm', 'Cache-Control': 'no-store' });
        res.end(boardWasm);
        return;
      }
      if (p === '/board-wrong-mime/app_lp2.js' && boardJs) {
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(boardJs);
        return;
      }
      if (p === '/board-wrong-mime/app_lp2.wasm' && boardWasm) {
        res.writeHead(200, { 'Content-Type': 'application/octet-stream', 'Cache-Control': 'no-store' });
        res.end(boardWasm);
        return;
      }
      if (p === '/board-404/app_lp2.js' && boardJs) {
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(boardJs);
        return;
      }
      if (p === '/board-404/app_lp2.wasm') {
        res.writeHead(404, { 'Content-Type': 'text/plain' });
        res.end('Not Found');
        return;
      }
      if (p === '/keyed/native') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(keyedHtml(false));
        return;
      }
      if (p === '/keyed/fallback') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(keyedHtml(true));
        return;
      }
      if (p === '/board/stream') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(boardHtml('/board-wasm/app_lp2.js'));
        return;
      }
      if (p === '/board/wrong-mime') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(boardHtml('/board-wrong-mime/app_lp2.js'));
        return;
      }
      if (p === '/board/404') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(boardHtml('/board-404/app_lp2.js'));
        return;
      }
      res.writeHead(404);
      res.end('not found');
    });

    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    baseUrl = `http://127.0.0.1:${server.address().port}`;
    tmpRoot = getDiskBackedTempRoot();
    profileDir = mkdtempSync(join(tmpRoot, 'ff-profile-'));
    browser = await launchFirefox(firefoxBin, profileDir, tmpRoot);
    await browser.bidi.send('script.addPreloadScript', {functionDeclaration: `() => {
      window.__splitUnhandled = [];
      window.addEventListener('unhandledrejection', event => {
        window.__splitUnhandled.push(String(event.reason?.message ?? event.reason));
      });
    }`});
  });

  after(async () => {
    if (browser) await browser.close();
    if (server) {
      server.closeAllConnections?.();
      await new Promise((r) => server.close(r));
    }
    if (profileDir) rmSync(profileDir, { recursive: true, force: true });
  });

  async function withTab(pathname, fn) {
    const tree = await browser.bidi.send('browsingContext.getTree', {}, 15000);
    const context = tree?.contexts?.[0]?.context;
    if (!context) throw new Error('Firefox BiDi browsingContext.getTree returned no initial context');
    const errors = [];
    const off = browser.bidi.onEvent((msg) => {
      if (msg.method === 'log.entryAdded' && msg.params?.source?.context === context) {
        if (msg.params.level === 'error') {
          errors.push(msg.params.text || JSON.stringify(msg.params));
        }
      }
    });
    try {
      await browser.bidi.send('browsingContext.navigate', {
        context,
        url: `${baseUrl}${pathname}`,
        wait: 'complete',
      }, 20000);
      const evalJson = async (expr) => {
        const res = await browser.bidi.send('script.evaluate', {
          expression: `(async () => JSON.stringify(await (${expr})))()`,
          target: { context },
          awaitPromise: true,
        }, 25000);
        if (res.type === 'exception') {
          throw new Error(`Firefox JS exception: ${res.exceptionDetails?.text ?? JSON.stringify(res)}`);
        }
        return JSON.parse(res.result.value);
      };
      return await fn({ evalJson, errors });
    } finally {
      off();
      try {
        await browser.bidi.send('browsingContext.navigate', {
          context,
          url: 'about:blank',
          wait: 'complete',
        }, 10000);
      } catch {}
    }
  }

  const WAIT_LP_READY = `new Promise((resolve, reject) => {
    const deadline = Date.now() + 15000;
    const poll = () => {
      if (window.__lpError) return reject(new Error('mount failed: ' + window.__lpError));
      if (window.__lpReady) return resolve(true);
      if (Date.now() > deadline) return reject(new Error('Timed out waiting for window.__lpReady'));
      setTimeout(poll, 20);
    };
    poll();
  })`;

  function skipOrFail(t, needWasmDir, label) {
    if (!firefoxBin) {
      if (requireFirefox) assert.fail('LAKEPORT_REQUIRE_FIREFOX=1 but no Firefox binary found');
      t.skip('no Firefox binary found');
      return true;
    }
    if (!needWasmDir) {
      if (requireReal) assert.fail(`LAKEPORT_REQUIRE_REAL_WASM=1 but ${label} Wasm directory not provided`);
      t.skip(`${label} Wasm directory not provided`);
      return true;
    }
    return false;
  }

  function skipSplit(t) {
    if (skipOrFail(t, boardWasmDir, 'workspace-board')) return true;
    if (!splitDescriptor) {
      if (requireSplit) assert.fail('required emitted split fixture missing');
      t.skip('emitted split fixture not provided'); return true;
    }
    return false;
  }

  test('verified eager split matches five compiled-Lean states and typed route replies in Firefox', async t => {
    if (skipSplit(t)) return;
    splitFault = 'valid'; let reference;
    for (const split of [false, true]) {
      splitRequests = [];
      await withTab('/split/manual', async ({evalJson, errors}) => {
        const result = await evalJson(`(async () => {
          const {mount, unmount} = await import('/runtime/boot.mjs');
          const session = await mount({hmr:false,manageHistory:false,logError:false,
            wasm:'/board-wasm/app_lp2.js',...${JSON.stringify(split ? {splitStartup:splitDescriptor} : {})}});
          if (!session) throw new Error('mount failed');
          const snapshot = () => ({state:structuredClone(session.session),
            nodes:structuredClone(session.mirror.roots().flatMap(n => session.mirror.preorder(n.id)))});
          const rows = [snapshot()];
          for (const route of ['/motion','/router','/','/motion']) {
            const reply = session.navigate(route);
            if (reply.class !== 'installed') throw new Error('route refused: '+reply.class);
            rows.push({...snapshot(),message:structuredClone(reply.message)});
          }
          unmount(document.getElementById('lakeport-root')); return {rows,ua:navigator.userAgent};
        })()`);
        assert.deepEqual(errors, []);
        if (split) assert.deepEqual(result.rows, reference); else reference = result.rows;
        assert.deepEqual(result.rows.map(row => row.nodes.length), [267,172,131,267,172]);
        assert.match(result.ua, /Firefox\/159\./);
      });
      if (split) {
        assert(!splitRequests.includes('/board-wasm/app_lp2.wasm'));
        for (const path of splitFiles.keys()) assert.equal(splitRequests.filter(p => p === path).length, 1);
      }
    }
  });

  test('unchanged emitted split page auto-boots shipped runtime in Firefox without monolithic requests', async t => {
    if (skipSplit(t)) return;
    splitFault = 'valid'; splitRequests = []; useShippedRuntime = true;
    try {
      await withTab('/split/emitted', async ({evalJson, errors}) => {
        const result = await evalJson(`(async () => {
          const {getSession, unmount} = await import('/runtime/boot.mjs');
          const root = document.getElementById('lakeport-root'), status = document.getElementById('lakeport-status');
          const until = Date.now() + 10000;
          while (Date.now() < until) {
            const session = getSession(root);
            if (session && !session.terminal && status.hidden && session.mirror.roots().length) {
              const nodes = session.mirror.roots().flatMap(n => session.mirror.preorder(n.id)).length;
              unmount(root); return {nodes,text:root.textContent};
            }
            if (status.getAttribute('data-state') === 'error') throw new Error(status.textContent);
            await new Promise(resolve => setTimeout(resolve,20));
          }
          throw new Error('emitted split startup timeout');
        })()`);
        assert.equal(result.nodes, 267); assert.deepEqual(errors, []);
      });
      assert(!splitRequests.includes('/wasm/app_lp2.js'));
      assert(!splitRequests.includes('/wasm/app_lp2.wasm'));
      for (const path of splitFiles.keys()) assert(splitRequests.includes(path));
      console.log(JSON.stringify({status:'FIREFOX_EMITTED_SPLIT_AUTO_BOOT_PASS',requests:splitRequests}));
    } finally {useShippedRuntime = false;}
  });

  test('Firefox split digest, missing-secondary and Blob CSP failures settle without reference fallback', async t => {
    if (skipSplit(t)) return;
    try {
      for (const fault of ['missing-secondary','corrupt-secondary','corrupt-factory','corrupt-map','corrupt-manifest','csp-block']) {
        splitFault = fault; splitRequests = [];
        await withTab(fault === 'csp-block' ? '/split/csp-block' : '/split/manual', async ({evalJson}) => {
          const result = await evalJson(`(async () => {
            const {mount,listSessions} = await import('/runtime/boot.mjs'); const errors = [];
            const session = await mount({hmr:false,logError:false,splitStartup:${JSON.stringify(splitDescriptor)},
              failure:'Split startup failed.',onError:e => errors.push(e.message)});
            const status = document.getElementById('lakeport-status');
            return {failed:session===null,errors,state:status.getAttribute('data-state'),text:status.textContent,sessions:listSessions().length,unhandled:window.__splitUnhandled};
          })()`);
          assert.equal(result.failed,true,fault); assert.equal(result.errors.length,1,fault);
          assert.match(result.errors[0],fault==='missing-secondary'?/404/:fault==='csp-block'?/import|module|fetch/i:/digest mismatch/);
          assert.equal(result.state,'error');assert.equal(result.text,'Split startup failed.');assert.equal(result.sessions,0);assert.deepEqual(result.unhandled,[]);
        });
        assert(!splitRequests.includes('/wasm/app_lp2.wasm'));assert(!splitRequests.includes('/board-wasm/app_lp2.wasm'));
      }
    } finally {splitFault = 'valid';}
  });

  test('Firefox unmount and superseding remount abort a stalled split secondary without stale sessions', async t => {
    if (skipSplit(t)) return;
    try {
      for (const remount of [false,true]) {
        splitFault = 'stalled-secondary'; splitRequests = [];
        await withTab('/split/manual', async ({evalJson,errors}) => {
          await evalJson(`(async () => {
            const {mount} = await import('/runtime/boot.mjs'); window.__splitErrors = [];
            window.__pendingSplit = mount({hmr:false,logError:false,splitStartup:${JSON.stringify(splitDescriptor)},
              onError:e => window.__splitErrors.push(e.message)});
            return true;
          })()`);
          const until = Date.now() + 10000;
          while (!splitRequests.includes(splitManifest.deferred_chunks[0].wasm) && Date.now() < until) {
            await new Promise(resolve => setTimeout(resolve,20));
          }
          assert(splitRequests.includes(splitManifest.deferred_chunks[0].wasm),'secondary fetch must really be stalled');
          assert.equal(stalledResponses.size,1,'exactly one body must be pending before cancellation');
          const result = await evalJson(`(async () => {
            const {mount,unmount,listSessions,getSession} = await import('/runtime/boot.mjs');
            const root = document.getElementById('lakeport-root'); let winner;
            if (${remount}) winner = await mount({hmr:false,logError:false,wasm:'/board-wasm/app_lp2.js'});
            else unmount(root);
            const retired = await window.__pendingSplit;
            const nodes = winner?.mirror.roots().flatMap(n => winner.mirror.preorder(n.id)).length ?? 0;
            const state = {retiredNull:retired===null,winner:!!winner,nodes,
              sessions:listSessions().length,currentMatches:getSession(root)===winner,
              errors:window.__splitErrors,unhandled:window.__splitUnhandled};
            if (winner) unmount(root);
            state.afterCleanup = listSessions().length; return state;
          })()`);
          assert.equal(result.retiredNull,true); assert.equal(result.winner,remount);
          assert.equal(result.sessions,remount?1:0);assert.equal(result.afterCleanup,0);
          if (remount) {assert.equal(result.nodes,267);assert.equal(result.currentMatches,true);}
          assert.deepEqual(result.errors,[]);assert.deepEqual(result.unhandled,[]);assert.deepEqual(errors,[]);
          const closedBy = Date.now() + 3000;
          while (stalledResponses.size && Date.now() < closedBy) await new Promise(resolve => setTimeout(resolve,20));
          assert.equal(stalledResponses.size,0,'fetch must close before navigation or server teardown');
        });
      }
    } finally {splitFault = 'valid';}
  });

  test('workspace-board compiled Lean Wasm streaming mount, wrong-MIME buffered fallback, and 404 error settlement in real Firefox 159', async (t) => {
    if (skipOrFail(t, boardWasmDir, 'workspace-board')) return;

    await withTab('/board/stream', async ({ evalJson, errors }) => {
      const res = await evalJson('window.__bootResult');
      assert.deepEqual(errors, []);
      assert.equal(res.ok, true, JSON.stringify(res));
      assert.match(res.ua, /Firefox\/159\./);
      assert.equal(res.hasMoveBefore, true, 'Firefox 159 exposes Element.prototype.moveBefore natively');
      assert.ok(res.nodeCount >= 100, `expected full workspace-board Lean tree, got ${res.nodeCount} nodes`);
      assert.ok(res.rootTextLen > 50);
    });

    await withTab('/board/wrong-mime', async ({ evalJson, errors }) => {
      const res = await evalJson('window.__bootResult');
      assert.deepEqual(errors, []);
      assert.equal(res.ok, true, `buffered wrong-MIME fallback must mount cleanly in Firefox: ${JSON.stringify(res)}`);
      assert.ok(res.nodeCount >= 100);
    });

    await withTab('/board/404', async ({ evalJson }) => {
      const res = await evalJson('window.__bootResult');
      assert.equal(res.ok, false);
      assert.equal(res.statusState, 'error');
      assert.match(res.statusText, /Board startup failed/);
    });
  });

  test('KeyedReorderRoot compiled Lean Wasm under native Firefox 159 Element.prototype.moveBefore preserves focus, selection, scroll, and zero blur/focus churn', async (t) => {
    if (skipOrFail(t, keyedWasmDir, 'KeyedReorderRoot')) return;

    await withTab('/keyed/native', async ({ evalJson, errors }) => {
      await evalJson(WAIT_LP_READY);
      const res = await evalJson(`(async () => {
        const lp = window.__lp;
        const row1Input = document.querySelector('[data-row-input="1"]');
        const row1Scroll = document.querySelector('[data-row-scroll="1"]');
        const row3Scroll = document.querySelector('[data-row-scroll="3"]');
        row1Scroll.scrollTop = 45;
        row3Scroll.scrollTop = 50;
        row1Input.focus();
        row1Input.setSelectionRange(1, 4, 'forward');

        let blurCount = 0;
        let focusCount = 0;
        row1Input.addEventListener('blur', () => { blurCount++; });
        row1Input.addEventListener('focus', () => { focusCount++; });

        lp.resetSpies();
        document.querySelector('[data-action="head-to-tail"]').click();
        await new Promise((r) => setTimeout(r, 40));
        lp.stopSpy();
        const h2t = {
          hasMoveBefore: lp.hasMoveBefore,
          ua: lp.ua,
          order: lp.rowOrder(),
          integrity: lp.domTreeIntegrity(),
          activeIsRow1: document.activeElement === row1Input,
          selectionStart: row1Input.selectionStart,
          selectionEnd: row1Input.selectionEnd,
          row1ScrollTop: row1Scroll.scrollTop,
          row3ScrollTop: row3Scroll.scrollTop,
          blurCount,
          focusCount,
          placeOps: lp.commitLog[0]?.placeOps?.length ?? -1,
          atomicDelta: lp.commitLog[0]?.atomicDelta ?? -1,
          fallbackDelta: lp.commitLog[0]?.fallbackDelta ?? -1,
          writes: lp.physicalValueWrites.slice(),
        };

        // Tail-to-head while Row 1 (now tail) stays focused, then reverse (4 place ops)
        lp.resetSpies();
        document.querySelector('[data-action="tail-to-head"]').click();
        await new Promise((r) => setTimeout(r, 40));
        const t2h = {
          order: lp.rowOrder(),
          integrity: lp.domTreeIntegrity(),
          activeIsRow1: document.activeElement === row1Input,
          blurCount,
          focusCount,
          atomicDelta: lp.commitLog[0]?.atomicDelta ?? -1,
          writes: lp.physicalValueWrites.slice(),
        };

        lp.resetSpies();
        document.querySelector('[data-action="reverse"]').click();
        await new Promise((r) => setTimeout(r, 40));
        lp.stopSpy();
        const rev = {
          order: lp.rowOrder(),
          integrity: lp.domTreeIntegrity(),
          activeIsRow1: document.activeElement === row1Input,
          row1ScrollTop: row1Scroll.scrollTop,
          blurCount,
          focusCount,
          atomicDelta: lp.commitLog[0]?.atomicDelta ?? -1,
          writes: lp.physicalValueWrites.slice(),
        };
        return { h2t, t2h, rev };
      })()`);

      assert.deepEqual(errors, []);
      assert.equal(res.h2t.hasMoveBefore, true);
      assert.deepEqual(res.h2t.order, ['2', '3', '4', '5', '1']);
      assert.equal(res.h2t.integrity.ok, true);
      assert.equal(res.h2t.placeOps, 1);
      assert.equal(res.h2t.atomicDelta, 1);
      assert.equal(res.h2t.fallbackDelta, 0);
      assert.equal(res.h2t.activeIsRow1, true);
      assert.equal(res.h2t.selectionStart, 1);
      assert.equal(res.h2t.selectionEnd, 4);
      assert.equal(res.h2t.row1ScrollTop, 45);
      assert.equal(res.h2t.row3ScrollTop, 50);
      assert.equal(res.h2t.blurCount, 0);
      assert.equal(res.h2t.focusCount, 0);
      assert.deepEqual(res.h2t.writes, []);

      assert.deepEqual(res.t2h.order, ['1', '2', '3', '4', '5']);
      assert.equal(res.t2h.integrity.ok, true);
      assert.equal(res.t2h.activeIsRow1, true);
      assert.equal(res.t2h.atomicDelta, 1);
      assert.equal(res.t2h.blurCount, 0);
      assert.equal(res.t2h.focusCount, 0);

      assert.deepEqual(res.rev.order, ['5', '4', '3', '2', '1']);
      assert.equal(res.rev.integrity.ok, true);
      assert.equal(res.rev.activeIsRow1, true);
      assert.equal(res.rev.row1ScrollTop, 45);
      assert.equal(res.rev.atomicDelta, 4);
      assert.equal(res.rev.blurCount, 0);
      assert.equal(res.rev.focusCount, 0);
      assert.deepEqual(res.rev.writes, []);
    });
  });

  test('KeyedReorderRoot compiled Lean Wasm under forced /fallback (moveBefore removed) in Firefox 159 uses anchored sibling relocation with zero blur/focus churn', async (t) => {
    if (skipOrFail(t, keyedWasmDir, 'KeyedReorderRoot')) return;

    await withTab('/keyed/fallback', async ({ evalJson, errors }) => {
      await evalJson(WAIT_LP_READY);
      const res = await evalJson(`(async () => {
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
        let compEndCount = 0;
        row1Input.addEventListener('blur', () => { blurCount++; });
        row1Input.addEventListener('focus', () => { focusCount++; });
        row1Input.addEventListener('compositionend', () => { compEndCount++; });

        // Synthetic DOM CompositionEvent (explicitly weaker than native OS/Gecko preedit;
        // WebDriver BiDi has no native IME preedit command like CDP Input.imeSetComposition).
        row1Input.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true, data: '' }));

        lp.resetSpies();
        document.querySelector('[data-action="head-to-tail"]').click();
        await new Promise((r) => setTimeout(r, 40));
        const h2t = {
          hasMoveBefore: lp.hasMoveBefore,
          order: lp.rowOrder(),
          integrity: lp.domTreeIntegrity(),
          activeIsRow1: document.activeElement === row1Input,
          selectionStart: row1Input.selectionStart,
          selectionEnd: row1Input.selectionEnd,
          value: row1Input.value,
          row1ScrollTop: row1Scroll.scrollTop,
          row3ScrollTop: row3Scroll.scrollTop,
          isComposing: lp.renderer.isComposing(),
          blurCount,
          focusCount,
          compEndCount,
          atomicDelta: lp.commitLog[0]?.atomicDelta ?? -1,
          fallbackAnchoredDelta: lp.commitLog[0]?.fallbackAnchoredDelta ?? -1,
          writes: lp.physicalValueWrites.slice(),
        };

        // Backward tail-to-head while still anchored-composing, then reverse (4 place ops)
        lp.resetSpies();
        document.querySelector('[data-action="tail-to-head"]').click();
        await new Promise((r) => setTimeout(r, 40));
        const t2h = {
          order: lp.rowOrder(),
          integrity: lp.domTreeIntegrity(),
          activeIsRow1: document.activeElement === row1Input,
          isComposing: lp.renderer.isComposing(),
          fallbackAnchoredDelta: lp.commitLog[0]?.fallbackAnchoredDelta ?? -1,
          blurCount,
          focusCount,
          compEndCount,
        };

        lp.resetSpies();
        document.querySelector('[data-action="reverse"]').click();
        await new Promise((r) => setTimeout(r, 40));
        lp.stopSpy();
        const rev = {
          order: lp.rowOrder(),
          integrity: lp.domTreeIntegrity(),
          activeIsRow1: document.activeElement === row1Input,
          row1ScrollTop: row1Scroll.scrollTop,
          row3ScrollTop: row3Scroll.scrollTop,
          isComposing: lp.renderer.isComposing(),
          blurCount,
          focusCount,
          compEndCount,
          writes: lp.physicalValueWrites.slice(),
        };

        // End synthetic composition and confirm draft syncs to compiled Lean model
        lp.setValueBypassSpy(row1Input, 'alpha漢字');
        row1Input.dispatchEvent(new CompositionEvent('compositionend', { bubbles: true, data: '漢字' }));
        await new Promise((r) => setTimeout(r, 40));
        const node = [...lp.renderer.nodes.values()].find((n) => n.el === row1Input);
        return {
          h2t,
          t2h,
          rev,
          afterEnd: {
            isComposing: lp.renderer.isComposing(),
            modelValue: node?.props?.content?.value ?? null,
          },
        };
      })()`);

      assert.deepEqual(errors, []);
      assert.equal(res.h2t.hasMoveBefore, false);
      assert.deepEqual(res.h2t.order, ['2', '3', '4', '5', '1']);
      assert.equal(res.h2t.integrity.ok, true);
      assert.equal(res.h2t.atomicDelta, 0);
      assert.equal(res.h2t.fallbackAnchoredDelta, 1);
      assert.equal(res.h2t.activeIsRow1, true);
      assert.equal(res.h2t.selectionStart, 2);
      assert.equal(res.h2t.selectionEnd, 7);
      assert.equal(res.h2t.value, 'alpha-draft');
      assert.equal(res.h2t.row1ScrollTop, 45);
      assert.equal(res.h2t.row3ScrollTop, 37);
      assert.equal(res.h2t.isComposing, true);
      assert.equal(res.h2t.blurCount, 0);
      assert.equal(res.h2t.focusCount, 0);
      assert.equal(res.h2t.compEndCount, 0);
      assert.deepEqual(res.h2t.writes, []);

      assert.deepEqual(res.t2h.order, ['1', '2', '3', '4', '5']);
      assert.equal(res.t2h.integrity.ok, true);
      assert.equal(res.t2h.fallbackAnchoredDelta, 1);
      assert.equal(res.t2h.activeIsRow1, true);
      assert.equal(res.t2h.isComposing, true);
      assert.equal(res.t2h.blurCount, 0);
      assert.equal(res.t2h.focusCount, 0);

      assert.deepEqual(res.rev.order, ['5', '4', '3', '2', '1']);
      assert.equal(res.rev.integrity.ok, true);
      assert.equal(res.rev.activeIsRow1, true);
      assert.equal(res.rev.row1ScrollTop, 45);
      assert.equal(res.rev.row3ScrollTop, 37);
      assert.equal(res.rev.isComposing, true);
      assert.equal(res.rev.blurCount, 0);
      assert.equal(res.rev.focusCount, 0);
      assert.equal(res.rev.compEndCount, 0);
      assert.deepEqual(res.rev.writes, []);

      assert.equal(res.afterEnd.isComposing, false);
      assert.equal(res.afterEnd.modelValue, 'alpha漢字');
    });
  });

  test('cross-parent reparenting in Firefox 159: succeeds atomically via native Gecko moveBefore; refused in preflight under /fallback without DOM mutation', async (t) => {
    if (skipOrFail(t, keyedWasmDir, 'KeyedReorderRoot')) return;

    for (const mode of ['/keyed/native', '/keyed/fallback']) {
      await withTab(mode, async ({ evalJson, errors }) => {
        const res = await evalJson(`(async () => {
          const { DomRenderer } = await import('/runtime/dom-renderer.mjs');
          const host = document.createElement('div');
          document.body.appendChild(host);
          const divProps = {
            content: { kind: 'container', role: 'box' },
            label: '', enabled: true, events: [], router: null, flip: null,
            presentation: { className: '', vars: [], attrs: [] },
            draggable: null, dropZone: null, a11y: null,
          };
          const inputProps = {
            content: { kind: 'input', value: 'seed', placeholder: null, field: 1, inputType: 'text', checked: false, indeterminate: false, min: null, max: null, step: null, maxLength: null, pattern: null, autocomplete: null, readonly: false, required: false },
            label: 'CrossParentFF', enabled: true, events: [], router: null, flip: null,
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
          inp.setSelectionRange(1, 3, 'forward');
          for (const ev of ['blur', 'focus', 'compositionend']) {
            inp.addEventListener(ev, () => events.push(ev));
          }
          inp.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true, data: '' }));

          let err = null;
          try {
            r.commit([{ op: { type: 'place', id: 3, parent: 2, index: 0 } }]);
          } catch (e) {
            err = { code: e?.code ?? null, reason: e?.reason ?? null };
          }
          return {
            err,
            parentIsC1: inp.parentNode === r.element(1),
            parentIsC2: inp.parentNode === r.element(2),
            c1Len: r.element(1).childNodes.length,
            c2Len: r.element(2).childNodes.length,
            activeIsInput: document.activeElement === inp,
            selStart: inp.selectionStart,
            selEnd: inp.selectionEnd,
            isComposing: r.isComposing(),
            events,
            compEndCallbacks,
            movedAtomic: r.stats.movedAtomic,
          };
        })()`);

        assert.deepEqual(errors, []);
        if (mode === '/keyed/native') {
          assert.equal(res.err, null);
          assert.equal(res.parentIsC2, true);
          assert.equal(res.c1Len, 0);
          assert.equal(res.c2Len, 1);
          assert.ok(res.movedAtomic >= 1);
          assert.equal(res.activeIsInput, true);
          assert.equal(res.selStart, 1);
          assert.equal(res.selEnd, 3);
          assert.equal(res.isComposing, true);
          assert.deepEqual(res.events, []);
          assert.deepEqual(res.compEndCallbacks, []);
        } else {
          assert.equal(res.err?.code, 'ERR_COMPOSITION_MOVE_UNSUPPORTED');
          assert.equal(res.err?.reason, 'cross-parent-no-moveBefore');
          assert.equal(res.parentIsC1, true);
          assert.equal(res.parentIsC2, false);
          assert.equal(res.c1Len, 1);
          assert.equal(res.c2Len, 0);
          assert.equal(res.activeIsInput, true);
          assert.equal(res.isComposing, true);
          assert.deepEqual(res.events, []);
          assert.deepEqual(res.compEndCallbacks, []);
        }
      });
    }
  });
});
