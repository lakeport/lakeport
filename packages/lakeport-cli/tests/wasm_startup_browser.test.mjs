/**
 * Real headless Chromium browser regression tests for streaming Wasm startup,
 * compressed Wasm responses, wrong-MIME buffered fallback, 404/corrupt/network-abort,
 * mount/unmount/remount supersession, strict CSP pass/block, real Service Worker
 * interception/offline failure, and malformed #lakeport-config auto-boot.
 *
 * Evidence class:
 *   [real Chromium browser + real compiled Lean wasm + HTTP]
 *   Exercises actual packages/lakeport-cli/web-runtime/*.mjs + real compiled Lean
 *   app_lp2.{js,wasm} inside headless Chromium via Chrome DevTools Protocol (CDP)
 *   using Node 22's built-in WebSocket (zero external npm dependencies).
 *
 * Scope bounds:
 *   - Verifies headless Chromium on Linux only; does NOT establish Firefox or Safari
 *     (desktop/iOS) behavior.
 *   - Uses a single Chromium instance with per-test isolated BrowserContexts and a
 *     disk-backed --user-data-dir (never /dev/shm; --disable-dev-shm-usage enabled).
 *   - Fails loudly when LAKEPORT_REQUIRE_BROWSER=1 or LAKEPORT_REQUIRE_REAL_WASM=1
 *     and the required binary/fixture is missing.
 */
import { describe, test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { spawn } from 'node:child_process';
import {createHash} from 'node:crypto';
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
import { gzipSync, brotliCompressSync, constants as zlibConstants } from 'node:zlib';

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = join(HERE, '../../..');
const RUNTIME_DIR = join(REPO, 'packages/lakeport-cli/web-runtime');

const CORRUPT_WASM = Buffer.from([0x00, 0x61, 0x73, 0x6d, 0xff, 0xff, 0xff, 0xff]);

function findRealCompiledLeanWasmDir() {
  const candidates = [
    process.env.LAKEPORT_REAL_WASM_DIR,
    join(REPO, 'examples/workspace-board/dist/web/wasm'),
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
    || join(process.env.XDG_CACHE_HOME || join(process.env.HOME || '.', '.cache'), 'lakeport/tasks/web-browser-test');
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

describe('[real Chromium browser + real compiled Lean wasm + HTTP] startup, fallback, CSP, SW, and cancellation', () => {
  const realWasmDir = findRealCompiledLeanWasmDir();
  const chromiumBin = findChromiumBinary();
  const requireReal = process.env.LAKEPORT_REQUIRE_REAL_WASM === '1';
  const requireBrowser = process.env.LAKEPORT_REQUIRE_BROWSER === '1';

  let server;
  let baseUrl;
  let leanJsText;
  let leanWasmBytes;
  let leanWasmGzip;
  let leanWasmBrotli;
  let browser;
  let userDataDir;
  let slowResponses = [];
  let slowAbortedCount = 0;
  let wasmRequestLog = [];
  let splitManifest, splitDescriptor, emittedShell, emittedDescriptor, emittedRoot;
  let useEmittedRuntime = false;
  let splitMode = 'valid', splitRequests = [];
  const splitFiles = new Map();

  before(async () => {
    if (!realWasmDir || !chromiumBin) return;

    leanJsText = readFileSync(join(realWasmDir, 'app_lp2.js'), 'utf8');
    leanWasmBytes = readFileSync(join(realWasmDir, 'app_lp2.wasm'));
    leanWasmGzip = gzipSync(leanWasmBytes, { level: 6 });
    leanWasmBrotli = brotliCompressSync(leanWasmBytes, {
      params: { [zlibConstants.BROTLI_PARAM_QUALITY]: 4 },
    });

    if (process.env.LAKEPORT_SPLIT_WASM_DIST) {
      const dir = resolve(process.env.LAKEPORT_SPLIT_WASM_DIST);
      emittedRoot = dir; emittedShell = readFileSync(join(dir,'index.html'),'utf8');
      emittedDescriptor = JSON.parse(emittedShell.match(/id="lakeport-config"[^>]*>(.*?)<\/script>/s)[1]).splitStartup;
      const bytes = readFileSync(join(dir, 'hydration-manifest.json'));
      splitManifest = JSON.parse(bytes);
      splitDescriptor = {schema:'lakeport-split-startup/1',mode:'verified-eager',initializationChunks:['core','deferred'],progressive:false,
        url:'/hydration-manifest.json',sha256:createHash('sha256').update(bytes).digest('hex')};
      assert.equal(createHash('sha256').update(leanJsText).digest('hex'), splitManifest.core_chunk.js_sha256);
      splitFiles.set('/hydration-manifest.json', bytes);
      if(emittedDescriptor)splitFiles.set(emittedDescriptor.url,bytes);
      if(splitManifest.core_chunk.js !== '/wasm/app_lp2.js') splitFiles.set(splitManifest.core_chunk.js,Buffer.from(leanJsText));
      for (const rel of [splitManifest.core_chunk.wasm, splitManifest.deferred_chunks[0].wasm,
          splitManifest.deferred_chunks[0].placeholder_map]) splitFiles.set(rel, readFileSync(join(dir,rel)));
    }

    const sendHtml = (res, html, extraHeaders = {}) => {
      res.writeHead(200, {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-store',
        ...extraHeaders,
      });
      res.end(html);
    };

    const shellPage = ({
      cfgJson,
      preload = false,
      manualMount = true,
      bootScriptSrc = null,
      inlineScript = null,
      extraHead = '',
    }) => [
      '<!doctype html><html lang="en"><head><meta charset="utf-8">',
      '<title>Lakeport Browser Test</title>',
      preload ? '<link rel="preload" href="/wasm/app_lp2.wasm" as="fetch" type="application/wasm" crossorigin>' : '',
      preload ? '<link rel="modulepreload" href="/runtime/boot.mjs">' : '',
      preload ? '<link rel="modulepreload" href="/runtime/hydration-scheduler.mjs">' : '',
      preload ? '<link rel="modulepreload" href="/wasm/app_lp2.js">' : '',
      extraHead,
      `<script type="application/json" id="lakeport-config"${manualMount ? ' data-manual-mount' : ''}>${cfgJson}</script>`,
      bootScriptSrc ? `<script type="module" src="${bootScriptSrc}"></script>` : '',
      inlineScript ? `<script type="module">${inlineScript}</script>` : '',
      '</head><body>',
      '<div id="lakeport-root"><p id="stale">Stale pre-mount child</p></div>',
      '<div id="lakeport-status" role="status">Loading…</div>',
      '</body></html>',
    ].join('\n');

    server = createServer((req, res) => {
      const reqUrl = new URL(req.url, 'http://127.0.0.1');
      const p = reqUrl.pathname;
      splitRequests.push(p);
      if(p === '/page/emitted-split' && emittedShell){sendHtml(res,emittedShell);return;}
      if (p === '/page/split' || p === '/page/split-csp-block') {
        sendHtml(res, shellPage({cfgJson: JSON.stringify({app:'split-browser',wasm:'/wasm/app_lp2.js',hmr:false,failure:'Split startup failed.'})}), {
          'Content-Security-Policy': "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'" +
            (p === '/page/split' ? " blob:" : "") + "; style-src 'self' 'unsafe-inline'",
        });
        return;
      }
      if (splitFiles.has(p)) {
        if (splitMode === 'missing-secondary' && p === splitManifest.deferred_chunks[0].wasm) {
          res.writeHead(404);res.end('missing');return;
        }
        let bytes = splitFiles.get(p);
        if ((splitMode === 'corrupt-secondary' && p === splitManifest.deferred_chunks[0].wasm) || (splitMode === 'corrupt-factory' && p === splitManifest.core_chunk.js)) {
          bytes=Buffer.from(bytes);bytes[bytes.length-1]^=1;
        }
        res.writeHead(200,{'Content-Type':p.endsWith('.wasm')?'application/wasm':/\.m?js$/.test(p)?'text/javascript':'application/octet-stream','Cache-Control':'no-store'});
        res.end(bytes);return;
      }

      if (p.startsWith('/runtime/') && p.endsWith('.mjs')) {
        const name = p.slice('/runtime/'.length);
        const filePath = join(useEmittedRuntime ? join(emittedRoot,'runtime') : RUNTIME_DIR, name);
        if (!name.includes('/') && !name.includes('..') && existsSync(filePath)) {
          res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
          res.end(readFileSync(filePath));
          return;
        }
      }

      if (p === '/wasm/app_lp2.js') {
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(splitMode === 'corrupt-factory' ? leanJsText.slice(0,-1)+'?' : leanJsText);
        return;
      }

      if (p === '/wasm/app_lp2.wasm') {
        wasmRequestLog.push({ path: p, secFetchMode: req.headers['sec-fetch-mode'] || null });
        res.writeHead(200, { 'Content-Type': 'application/wasm', 'Cache-Control': 'max-age=60' });
        res.end(leanWasmBytes);
        return;
      }

      if (p === '/wasm/app_lp2_gzip.wasm') {
        res.writeHead(200, {
          'Content-Type': 'application/wasm',
          'Content-Encoding': 'gzip',
          'Cache-Control': 'no-store',
        });
        res.end(leanWasmGzip);
        return;
      }

      if (p === '/wasm/app_lp2_br.wasm') {
        res.writeHead(200, {
          'Content-Type': 'application/wasm',
          'Content-Encoding': 'br',
          'Cache-Control': 'no-store',
        });
        res.end(leanWasmBrotli);
        return;
      }

      if (p === '/wasm/app_lp2_octet.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/octet-stream', 'Cache-Control': 'no-store' });
        res.end(leanWasmBytes);
        return;
      }

      if (p === '/wasm/app_lp2_charset.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/wasm; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(leanWasmBytes);
        return;
      }

      if (p === '/wasm/missing.wasm') {
        res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end('Not Found');
        return;
      }

      if (p === '/wasm/corrupt.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/wasm', 'Cache-Control': 'no-store' });
        res.end(CORRUPT_WASM);
        return;
      }

      if (p === '/wasm/abort-midbody.wasm') {
        res.writeHead(200, {
          'Content-Type': 'application/wasm',
          'Content-Length': String(leanWasmBytes.length),
          'Cache-Control': 'no-store',
        });
        res.write(Buffer.from([0x00, 0x61, 0x73, 0x6d]));
        setTimeout(() => {
          try { res.socket?.destroy(); } catch {}
        }, 25);
        return;
      }

      if (p === '/wasm/slow.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/wasm', 'Cache-Control': 'no-store' });
        res.write(Buffer.from([0x00, 0x61, 0x73, 0x6d]));
        req.on('close', () => {
          if (!res.writableEnded) slowAbortedCount += 1;
        });
        slowResponses.push(res);
        return;
      }

      // External harness module used by CSP tests (no inline scripts needed)
      if (p === '/csp-boot.mjs') {
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end([
          "import { mount } from '/runtime/boot.mjs';",
          'const errors = [];',
          'window.__TEST_STATE__ = { done: false, ok: false, errors };',
          'mount({ hmr: false, logError: false, onError: (e) => errors.push(String(e?.message || e)) }).then((s) => {',
          '  window.__TEST_STATE__ = { done: true, ok: !!s, errors, roots: s ? s.mirror.roots().length : 0 };',
          '});',
        ].join('\n'));
        return;
      }

      // Service Worker script
      if (p === '/sw.js') {
        res.writeHead(200, {
          'Content-Type': 'text/javascript; charset=utf-8',
          'Cache-Control': 'no-store',
          'Service-Worker-Allowed': '/',
        });
        res.end([
          'self.addEventListener("install", (e) => { e.waitUntil(self.skipWaiting()); });',
          'self.addEventListener("activate", (e) => { e.waitUntil(self.clients.claim()); });',
          'self.addEventListener("fetch", (e) => {',
          '  const u = new URL(e.request.url);',
          '  if (u.pathname === "/wasm/sw-offline.wasm") {',
          '    e.respondWith(new Response("Service Worker offline", { status: 503, statusText: "Service Unavailable", headers: { "Content-Type": "text/plain" } }));',
          '    return;',
          '  }',
          '  if (u.pathname === "/wasm/sw-online.wasm") {',
          '    e.respondWith(fetch("/wasm/app_lp2.wasm").then((r) => {',
          '      const h = new Headers(r.headers);',
          '      h.set("X-SW-Intercepted", "1");',
          '      return new Response(r.body, { status: r.status, statusText: r.statusText, headers: h });',
          '    }));',
          '    return;',
          '  }',
          '});',
        ].join('\n'));
        return;
      }

      if (p === '/page/preload') {
        sendHtml(res, shellPage({
          preload: true,
          cfgJson: JSON.stringify({ app: 'browser-test', wasm: '/wasm/app_lp2.js', hmr: false, failure: 'Preload failed.' }),
        }));
        return;
      }

      if (p === '/page/manual') {
        sendHtml(res, shellPage({
          preload: false,
          cfgJson: JSON.stringify({ app: 'browser-test', wasm: '/wasm/app_lp2.js', hmr: false, failure: 'Browser startup failed.' }),
        }));
        return;
      }

      if (p === '/page/csp-allow') {
        sendHtml(res, shellPage({
          preload: false,
          manualMount: true,
          bootScriptSrc: '/csp-boot.mjs',
          cfgJson: JSON.stringify({ app: 'csp-allow', wasm: '/wasm/app_lp2.js', hmr: false, failure: 'CSP allow failed.' }),
        }), {
          'Content-Security-Policy': "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'",
        });
        return;
      }

      if (p === '/page/csp-block') {
        sendHtml(res, shellPage({
          preload: false,
          manualMount: true,
          bootScriptSrc: '/csp-boot.mjs',
          cfgJson: JSON.stringify({ app: 'csp-block', wasm: '/wasm/app_lp2.js', hmr: false, failure: 'Blocked by CSP.' }),
        }), {
          'Content-Security-Policy': "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'",
        });
        return;
      }

      if (p === '/page/bad-config-autoboot') {
        sendHtml(res, shellPage({
          preload: false,
          manualMount: false,
          bootScriptSrc: '/runtime/boot.mjs',
          cfgJson: '{malformed-json',
        }));
        return;
      }

      res.writeHead(404);
      res.end('not found');
    });

    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    baseUrl = `http://127.0.0.1:${server.address().port}`;

    const tmpRoot = getDiskBackedTempRoot();
    userDataDir = mkdtempSync(join(tmpRoot, 'chromium-profile-'));
    browser = await launchHeadlessChromium(chromiumBin, userDataDir);
  });

  after(async () => {
    for (const res of slowResponses) {
      try { res.destroy(); } catch {}
    }
    slowResponses = [];
    if (browser) await browser.close();
    if (server) await new Promise((r) => server.close(r));
    if (userDataDir) {
      try { rmSync(userDataDir, { recursive: true, force: true }); } catch {}
    }
  });

  function guardBrowser(t) {
    if (browser && leanWasmBytes) return true;
    if (requireReal && !realWasmDir) {
      assert.fail('LAKEPORT_REQUIRE_REAL_WASM=1 set but no compiled Lean app_lp2.{js,wasm} found');
    }
    if (requireBrowser && !chromiumBin) {
      assert.fail('LAKEPORT_REQUIRE_BROWSER=1 set but no Chromium binary found (set LAKEPORT_CHROMIUM)');
    }
    t.skip('missing compiled Lean Wasm fixture or Chromium binary');
    return false;
  }

  /**
   * Run `fn(page)` inside an isolated Chromium BrowserContext (clean cache & SW storage)
   * and capture uncaught page exceptions + unhandledrejection events.
   */
  async function withIsolatedPage(url, fn) {
    const { browserContextId } = await browser.cdp.send('Target.createBrowserContext');
    const { targetId } = await browser.cdp.send('Target.createTarget', {
      url: 'about:blank',
      browserContextId,
    });
    const { sessionId } = await browser.cdp.send('Target.attachToTarget', {
      targetId,
      flatten: true,
    });

    const pageErrors = [];
    const consoleErrors = [];
    const unsub = browser.cdp.onEvent((ev) => {
      if (ev.sessionId !== sessionId) return;
      if (ev.method === 'Runtime.exceptionThrown') {
        const det = ev.params?.exceptionDetails;
        pageErrors.push(det?.exception?.description || det?.text || 'Runtime.exceptionThrown');
      } else if (ev.method === 'Runtime.consoleAPICalled' && ev.params?.type === 'error') {
        const text = (ev.params.args || []).map((a) => a.value ?? a.description ?? '').join(' ');
        consoleErrors.push(text);
      }
    });

    try {
      await browser.cdp.send('Page.enable', {}, sessionId);
      await browser.cdp.send('Runtime.enable', {}, sessionId);

      // Install early unhandledrejection collector before document scripts run.
      await browser.cdp.send('Page.addScriptToEvaluateOnNewDocument', {
        source: `
          window.__UNHANDLED_REJECTIONS__ = [];
          window.addEventListener('unhandledrejection', (e) => {
            window.__UNHANDLED_REJECTIONS__.push(String(e.reason?.message || e.reason));
          });
        `,
      }, sessionId);

      const loadDone = new Promise((resolveLoad, rejectLoad) => {
        const timer = setTimeout(() => rejectLoad(new Error(`Timed out loading ${url}`)), 15000);
        const off = browser.cdp.onEvent((ev) => {
          if (ev.sessionId === sessionId && ev.method === 'Page.loadEventFired') {
            clearTimeout(timer);
            off();
            resolveLoad();
          }
        });
      });

      await browser.cdp.send('Page.navigate', { url }, sessionId);
      await loadDone;

      const evaluate = async (expression) => {
        const res = await browser.cdp.send('Runtime.evaluate', {
          expression,
          awaitPromise: true,
          returnByValue: true,
        }, sessionId);
        if (res.exceptionDetails) {
          throw new Error(
            `Browser evaluate threw: ${res.exceptionDetails.exception?.description || res.exceptionDetails.text}`,
          );
        }
        return res.result?.value;
      };

      const unhandledRejections = async () => evaluate('window.__UNHANDLED_REJECTIONS__');

      return await fn({ evaluate, pageErrors, consoleErrors, unhandledRejections });
    } finally {
      unsub();
      try { await browser.cdp.send('Target.disposeBrowserContext', { browserContextId }); } catch {}
    }
  }

  function guardSplit(t) {
    if (!guardBrowser(t)) return false;
    if (splitDescriptor) return true;
    if (process.env.LAKEPORT_REQUIRE_VERIFIED_SPLIT === '1') assert.fail('required split fixture missing');
    t.skip('LAKEPORT_SPLIT_WASM_DIST not set');return false;
  }

  test('verified split startup executes exact factory blob and matches five real Lean browser states', async t => {
    if (!guardSplit(t)) return;
    splitMode='valid';let reference;
    for (const split of [false,true]) {
      splitRequests=[];
      await withIsolatedPage(`${baseUrl}/page/split`,async ({evaluate,pageErrors,unhandledRejections}) => {
        const result=await evaluate(`(async()=>{
          const {mount,unmount}=await import('/runtime/boot.mjs');const errors=[];
          const session=await mount({hmr:false,manageHistory:false,logError:false,onError:e=>errors.push(e.message),
            ...${JSON.stringify(split?{splitStartup:splitDescriptor}:{})}});
          if(!session)return {errors};
          const snapshot=()=>({state:structuredClone(session.session),nodes:structuredClone(session.mirror.roots().flatMap(n=>session.mirror.preorder(n.id)))});
          const rows=[snapshot()];
          for(const route of ['/motion','/router','/','/motion']){const r=session.navigate(route);if(r.class!=='installed')throw new Error(r.class);rows.push({...snapshot(),message:structuredClone(r.message)});}
          const text=document.getElementById('lakeport-root').textContent;
          unmount(document.getElementById('lakeport-root'));return {errors,rows,text};
        })()`);
        assert.deepEqual(result.errors,[]);assert(result.text.length>0);
        if(split)assert.deepEqual(result.rows,reference);else reference=result.rows;
        assert.deepEqual(result.rows.map(r=>r.nodes.length),[267,172,131,267,172]);
        assert.deepEqual(pageErrors,[]);assert.deepEqual(await unhandledRejections(),[]);
      });
      if(split){
        assert(!splitRequests.includes('/wasm/app_lp2.wasm'),'split browser must not fetch monolithic Wasm');
        for(const path of splitFiles.keys())if(path!==(emittedDescriptor?.url))assert.equal(splitRequests.filter(p=>p===path).length,1);
      }
    }
  });

  test('verified split browser failures and CSP denial settle visibly without monolithic fallback', async t => {
    if (!guardSplit(t)) return;
    for(const mode of ['missing-secondary','corrupt-secondary','corrupt-factory','csp-block']) {
      splitMode=mode;splitRequests=[];
      await withIsolatedPage(`${baseUrl}/page/${mode==='csp-block'?'split-csp-block':'split'}`,async ({evaluate,unhandledRejections})=>{
        const result=await evaluate(`(async()=>{
          const {mount,listSessions}=await import('/runtime/boot.mjs');const errors=[];
          const session=await mount({hmr:false,logError:false,splitStartup:${JSON.stringify(splitDescriptor)},onError:e=>errors.push(e.message)});
          const status=document.getElementById('lakeport-status');
          return {failed:session===null,errors,state:status.getAttribute('data-state'),text:status.textContent,sessions:listSessions().length};
        })()`);
        assert.equal(result.failed,true,mode);assert.equal(result.errors.length,1,mode);
        assert.match(result.errors[0],mode==='missing-secondary'?/404/:mode==='csp-block'?/import|module|fetch/i:/digest mismatch/);
        assert.equal(result.state,'error');assert.equal(result.text,'Split startup failed.');assert.equal(result.sessions,0);
        assert.deepEqual(await unhandledRejections(),[]);
      });
      assert(!splitRequests.includes('/wasm/app_lp2.wasm'),mode+': no monolithic fallback');
    }
    splitMode='valid';
  });

  test('fresh emitted page auto-boots its shipped split runtime without monolithic preload or fetch',async t=>{
    if(!guardSplit(t))return;
    if(!emittedDescriptor){
      if(process.env.LAKEPORT_REQUIRE_EMITTED_SPLIT==='1')assert.fail('fresh emitted split startup descriptor required');
      t.skip('retained fixture predates emitted split startup');return;
    }
    splitMode='valid';splitRequests=[];useEmittedRuntime=true;
    try{
      await withIsolatedPage(`${baseUrl}/page/emitted-split`,async ({evaluate,pageErrors,unhandledRejections})=>{
        const result=await evaluate(`(async()=>{
          const {getSession,unmount}=await import('/runtime/boot.mjs');
          const root=document.getElementById('lakeport-root'),status=document.getElementById('lakeport-status');
          const session=await new Promise((resolve,reject)=>{
            const stop=()=>{clearTimeout(timer);observer.disconnect();};
            const check=()=>{const s=getSession(root);if(s&&!s.terminal&&s.mirror.roots().length&&status.hidden){stop();resolve(s);}else if(status.getAttribute('data-state')==='error'){stop();reject(new Error(status.textContent));}};
            const observer=new MutationObserver(check);const timer=setTimeout(()=>{stop();reject(new Error('emitted split page did not become ready'));},10000);
            observer.observe(document.body,{attributes:true,childList:true,subtree:true});check();
          });
          const result={nodes:session.mirror.roots().flatMap(n=>session.mirror.preorder(n.id)).length,text:root.textContent};
          unmount(root);return result;
        })()`);
        assert(result.nodes>0);assert(result.text.length>0);
        assert.deepEqual(pageErrors,[]);assert.deepEqual(await unhandledRejections(),[]);
        console.log(JSON.stringify({status:'EMITTED_SPLIT_BROWSER_AUTO_BOOT_PASS',nodes:result.nodes,requests:splitRequests}));
      });
      assert(!splitRequests.includes('/wasm/app_lp2.wasm'),'emitted split page must not preload/fetch monolithic Wasm');
      assert(!splitRequests.includes('/wasm/app_lp2.js'),'emitted split page uses the admitted content-addressed factory');
      assert(splitRequests.includes(emittedDescriptor.url));
      for(const path of [splitManifest.core_chunk.wasm,splitManifest.core_chunk.js,splitManifest.deferred_chunks[0].wasm])assert(splitRequests.includes(path));
    }finally{useEmittedRuntime=false;}
  });

  test('streaming mount with <link rel="preload" as="fetch" crossorigin> renders live Lean DOM cleanly', async (t) => {
    if (!guardBrowser(t)) return;
    wasmRequestLog = [];

    await withIsolatedPage(`${baseUrl}/page/preload`, async ({ evaluate, pageErrors, unhandledRejections }) => {
      const result = await evaluate(`(async () => {
        const { mount } = await import('/runtime/boot.mjs');
        const { createStreamingWasmHook } = await import('/runtime/hydration-scheduler.mjs');
        const hook = createStreamingWasmHook('/wasm/app_lp2.wasm', { logError: false });
        const session = await mount({ instantiateWasm: hook, hmr: false, logError: false });
        const root = document.getElementById('lakeport-root');
        const status = document.getElementById('lakeport-status');
        const info = {
          mounted: !!session,
          hookState: hook.state,
          hookMode: hook.mode,
          deliverCount: hook.deliverCount,
          statusHidden: status.hidden,
          rootChildren: root.childNodes.length,
          rootTextLen: (root.textContent || '').trim().length,
          mirrorRoots: session ? session.mirror.roots().length : 0,
        };
        session?.dispose('browser-test');
        return info;
      })()`);

      assert.equal(result.mounted, true, 'compiled Lean Wasm must mount in real Chromium');
      assert.equal(result.hookState, 'ready');
      assert.equal(result.hookMode, 'streaming');
      assert.equal(result.deliverCount, 1);
      assert.equal(result.statusHidden, true);
      assert.ok(result.mirrorRoots > 0, 'non-empty Lean view mirror');
      assert.ok(result.rootChildren > 0, 'rendered live DOM nodes');
      assert.deepEqual(await unhandledRejections(), []);
      assert.deepEqual(pageErrors, []);
      assert.equal(wasmRequestLog.length, 1, 'preload crossorigin should match fetch credentials without double-fetching');
    });
  });

  test('compressed application/wasm responses (gzip and brotli) stream-mount compiled Lean Wasm cleanly', async (t) => {
    if (!guardBrowser(t)) return;

    for (const [label, path] of [['gzip', '/wasm/app_lp2_gzip.wasm'], ['brotli', '/wasm/app_lp2_br.wasm']]) {
      await withIsolatedPage(`${baseUrl}/page/manual`, async ({ evaluate, pageErrors, unhandledRejections }) => {
        const result = await evaluate(`(async () => {
          const { mount } = await import('/runtime/boot.mjs');
          const { createStreamingWasmHook } = await import('/runtime/hydration-scheduler.mjs');
          const hook = createStreamingWasmHook(${JSON.stringify(path)}, { logError: false });
          const session = await mount({ instantiateWasm: hook, hmr: false, logError: false });
          const info = {
            mounted: !!session,
            hookState: hook.state,
            hookMode: hook.mode,
            deliverCount: hook.deliverCount,
            statusHidden: document.getElementById('lakeport-status').hidden,
            mirrorRoots: session ? session.mirror.roots().length : 0,
          };
          session?.dispose('browser-test');
          return info;
        })()`);

        assert.equal(result.mounted, true, `${label}: must mount compiled Lean Wasm`);
        assert.equal(result.hookState, 'ready', `${label}: hook ready`);
        assert.equal(result.hookMode, 'streaming', `${label}: must use streaming instantiation`);
        assert.equal(result.deliverCount, 1);
        assert.equal(result.statusHidden, true);
        assert.ok(result.mirrorRoots > 0);
        assert.deepEqual(await unhandledRejections(), []);
        assert.deepEqual(pageErrors, []);
      });
    }
  });

  test('wrong MIME (application/octet-stream and application/wasm; charset=utf-8) mounts via buffered compiled Wasm', async (t) => {
    if (!guardBrowser(t)) return;

    for (const [label, path] of [
      ['octet-stream', '/wasm/app_lp2_octet.wasm'],
      ['wasm-with-charset', '/wasm/app_lp2_charset.wasm'],
    ]) {
      await withIsolatedPage(`${baseUrl}/page/manual`, async ({ evaluate, pageErrors, unhandledRejections }) => {
        const result = await evaluate(`(async () => {
          const { mount } = await import('/runtime/boot.mjs');
          const { createStreamingWasmHook } = await import('/runtime/hydration-scheduler.mjs');
          const hook = createStreamingWasmHook(${JSON.stringify(path)}, { logError: false });
          const session = await mount({ instantiateWasm: hook, hmr: false, logError: false });
          const info = {
            mounted: !!session,
            hookState: hook.state,
            hookMode: hook.mode,
            deliverCount: hook.deliverCount,
            statusHidden: document.getElementById('lakeport-status').hidden,
            mirrorRoots: session ? session.mirror.roots().length : 0,
          };
          session?.dispose('browser-test');
          return info;
        })()`);

        assert.equal(result.mounted, true, `${label}: must mount via buffered compiled Wasm`);
        assert.equal(result.hookState, 'ready');
        assert.equal(result.hookMode, 'buffered', `${label}: must fall back to buffered compiled Wasm`);
        assert.equal(result.deliverCount, 1);
        assert.equal(result.statusHidden, true);
        assert.ok(result.mirrorRoots > 0);
        assert.deepEqual(await unhandledRejections(), []);
        assert.deepEqual(pageErrors, []);
      });
    }
  });

  test('404, corrupt Wasm, and mid-body network abort settle visibly in error state without hanging', async (t) => {
    if (!guardBrowser(t)) return;

    const cases = [
      { label: '404', path: '/wasm/missing.wasm', matchErr: /404/ },
      { label: 'corrupt', path: '/wasm/corrupt.wasm', matchErr: /CompileError|wasm|magic|version/i },
      { label: 'network-abort', path: '/wasm/abort-midbody.wasm', matchErr: /fetch|network|aborted|CompileError|WebAssembly|unexpected|EOF/i },
    ];

    for (const c of cases) {
      await withIsolatedPage(`${baseUrl}/page/manual`, async ({ evaluate, pageErrors, unhandledRejections }) => {
        const result = await evaluate(`(async () => {
          const { mount, getSession } = await import('/runtime/boot.mjs');
          const errs = [];
          const session = await mount({
            wasmBinaryUrl: ${JSON.stringify(c.path)},
            hmr: false,
            logError: false,
            onError: (e) => errs.push(String(e?.name || '') + ': ' + String(e?.message || e)),
          });
          const root = document.getElementById('lakeport-root');
          const status = document.getElementById('lakeport-status');
          return {
            sessionNull: session === null,
            errCount: errs.length,
            errText: errs[0] || '',
            statusHidden: status.hidden,
            statusState: status.getAttribute('data-state'),
            statusText: status.textContent,
            rootChildren: root.childNodes.length,
            hasSession: getSession(root) !== null,
          };
        })()`);

        assert.equal(result.sessionNull, true, `${c.label}: mount must resolve to null`);
        assert.equal(result.errCount, 1, `${c.label}: onError fires once`);
        assert.match(result.errText, c.matchErr, `${c.label}: error matches expected failure`);
        assert.equal(result.statusHidden, false, `${c.label}: error banner visible`);
        assert.equal(result.statusState, 'error');
        assert.equal(result.statusText, 'Browser startup failed.');
        assert.equal(result.rootChildren, 0, `${c.label}: stale root cleared`);
        assert.equal(result.hasSession, false);
        assert.deepEqual(await unhandledRejections(), []);
        assert.deepEqual(pageErrors, []);
      });
    }
  });

  test('mount -> remount supersession and unmount(root) preserve winning DOM and abort stalled fetch', async (t) => {
    if (!guardBrowser(t)) return;
    const beforeAbortCount = slowAbortedCount;

    await withIsolatedPage(`${baseUrl}/page/manual`, async ({ evaluate, pageErrors, unhandledRejections }) => {
      const result = await evaluate(`(async () => {
        const { mount, unmount, getSession } = await import('/runtime/boot.mjs');
        const root = document.getElementById('lakeport-root');
        const status = document.getElementById('lakeport-status');

        const p1 = mount({ wasmBinaryUrl: '/wasm/slow.wasm', hmr: false, logError: false });
        await new Promise((r) => setTimeout(r, 40));
        const p2 = mount({ wasmBinaryUrl: '/wasm/app_lp2.wasm', hmr: false, logError: false });

        const [s1, s2] = await Promise.all([p1, p2]);
        const mid = {
          s1Null: s1 === null,
          s2Ok: !!s2,
          ownerMatches: getSession(root) === s2,
          statusHidden: status.hidden,
          rootChildren: root.childNodes.length,
        };
        const sched = s2?.hydrationScheduler;
        unmount(root, 'browser-unmount');
        return {
          ...mid,
          afterSessionNull: getSession(root) === null,
          schedulerDisposed: sched?.disposed === true,
        };
      })()`);

      assert.equal(result.s1Null, true);
      assert.equal(result.s2Ok, true);
      assert.equal(result.ownerMatches, true);
      assert.equal(result.statusHidden, true);
      assert.ok(result.rootChildren > 0);
      assert.equal(result.afterSessionNull, true);
      assert.equal(result.schedulerDisposed, true);
      assert.deepEqual(await unhandledRejections(), []);
      assert.deepEqual(pageErrors, []);
    });

    await new Promise((r) => setTimeout(r, 50));
    assert.ok(slowAbortedCount > beforeAbortCount, 'server observed real browser abort on superseded slow fetch');
  });

  test('strict CSP pass (wasm-unsafe-eval) mounts cleanly and strict CSP block fails visibly without hanging', async (t) => {
    if (!guardBrowser(t)) return;

    // 1. Strict CSP with 'wasm-unsafe-eval' succeeds.
    await withIsolatedPage(`${baseUrl}/page/csp-allow`, async ({ evaluate, pageErrors, unhandledRejections }) => {
      const state = await evaluate(`(async () => {
        const deadline = Date.now() + 8000;
        while (!window.__TEST_STATE__?.done && Date.now() < deadline) {
          await new Promise((r) => setTimeout(r, 20));
        }
        return {
          ...window.__TEST_STATE__,
          statusHidden: document.getElementById('lakeport-status').hidden,
          rootChildren: document.getElementById('lakeport-root').childNodes.length,
        };
      })()`);

      assert.equal(state.done, true, 'CSP allow must settle');
      assert.equal(state.ok, true, 'CSP allow with wasm-unsafe-eval must mount');
      assert.equal(state.statusHidden, true);
      assert.ok(state.roots > 0);
      assert.ok(state.rootChildren > 0);
      assert.deepEqual(state.errors, []);
      assert.deepEqual(await unhandledRejections(), []);
      assert.deepEqual(pageErrors, []);
    });

    // 2. Strict CSP without 'wasm-unsafe-eval' blocks Wasm and fails visibly without hanging.
    await withIsolatedPage(`${baseUrl}/page/csp-block`, async ({ evaluate, pageErrors, unhandledRejections }) => {
      const state = await evaluate(`(async () => {
        const deadline = Date.now() + 8000;
        while (!window.__TEST_STATE__?.done && Date.now() < deadline) {
          await new Promise((r) => setTimeout(r, 20));
        }
        const status = document.getElementById('lakeport-status');
        return {
          ...window.__TEST_STATE__,
          statusHidden: status.hidden,
          statusState: status.getAttribute('data-state'),
          statusText: status.textContent,
          rootChildren: document.getElementById('lakeport-root').childNodes.length,
        };
      })()`);

      assert.equal(state.done, true, 'CSP block must settle without hanging');
      assert.equal(state.ok, false, 'CSP without wasm-unsafe-eval must block Wasm');
      assert.equal(state.errors.length, 1);
      assert.equal(state.statusHidden, false);
      assert.equal(state.statusState, 'error');
      assert.equal(state.statusText, 'Blocked by CSP.');
      assert.equal(state.rootChildren, 0);
      assert.deepEqual(await unhandledRejections(), []);
      assert.deepEqual(pageErrors, []);
    });
  });

  test('real Service Worker intercepts online Wasm mount and offline 503 failure cleanly', async (t) => {
    if (!guardBrowser(t)) return;

    await withIsolatedPage(`${baseUrl}/page/manual`, async ({ evaluate, pageErrors, unhandledRejections }) => {
      const result = await evaluate(`(async () => {
        const reg = await navigator.serviceWorker.register('/sw.js', { scope: '/' });
        await navigator.serviceWorker.ready;
        if (!navigator.serviceWorker.controller) {
          await new Promise((resolve) => {
            navigator.serviceWorker.addEventListener('controllerchange', resolve, { once: true });
          });
        }
        const controlled = !!navigator.serviceWorker.controller;

        // Verify SW interception header directly and mount via SW-served Wasm
        const probeResp = await fetch('/wasm/sw-online.wasm');
        const swHeader = probeResp.headers.get('X-SW-Intercepted');
        await probeResp.body?.cancel?.();

        const { mount } = await import('/runtime/boot.mjs');
        const { createStreamingWasmHook } = await import('/runtime/hydration-scheduler.mjs');

        const hookOnline = createStreamingWasmHook('/wasm/sw-online.wasm', { logError: false });
        const sOnline = await mount({ instantiateWasm: hookOnline, hmr: false, logError: false });
        const onlineInfo = {
          mounted: !!sOnline,
          hookMode: hookOnline.mode,
          mirrorRoots: sOnline ? sOnline.mirror.roots().length : 0,
        };
        sOnline?.dispose('sw-online-done');

        const offlineErrs = [];
        const sOffline = await mount({
          wasmBinaryUrl: '/wasm/sw-offline.wasm',
          hmr: false,
          logError: false,
          onError: (e) => offlineErrs.push(String(e?.message || e)),
        });
        const status = document.getElementById('lakeport-status');
        await reg.unregister();

        return {
          controlled,
          swHeader,
          onlineInfo,
          offlineNull: sOffline === null,
          offlineErr: offlineErrs[0] || '',
          statusHidden: status.hidden,
          statusState: status.getAttribute('data-state'),
        };
      })()`);

      assert.equal(result.controlled, true, 'page must be controlled by real Service Worker');
      assert.equal(result.swHeader, '1', 'Service Worker intercepted Wasm fetch');
      assert.equal(result.onlineInfo.mounted, true);
      assert.equal(result.onlineInfo.hookMode, 'streaming');
      assert.ok(result.onlineInfo.mirrorRoots > 0);
      assert.equal(result.offlineNull, true);
      assert.match(result.offlineErr, /503/);
      assert.equal(result.statusHidden, false);
      assert.equal(result.statusState, 'error');
      assert.deepEqual(await unhandledRejections(), []);
      assert.deepEqual(pageErrors, []);
    });
  });

  test('malformed #lakeport-config JSON via auto-boot renders error banner with zero unhandled rejections', async (t) => {
    if (!guardBrowser(t)) return;

    await withIsolatedPage(`${baseUrl}/page/bad-config-autoboot`, async ({ evaluate, pageErrors, unhandledRejections }) => {
      const state = await evaluate(`(async () => {
        const deadline = Date.now() + 3000;
        const status = document.getElementById('lakeport-status');
        while (status.getAttribute('data-state') !== 'error' && Date.now() < deadline) {
          await new Promise((r) => setTimeout(r, 20));
        }
        return {
          statusHidden: status.hidden,
          statusState: status.getAttribute('data-state'),
          statusText: status.textContent,
          rootChildren: document.getElementById('lakeport-root').childNodes.length,
        };
      })()`);

      assert.equal(state.statusHidden, false);
      assert.equal(state.statusState, 'error');
      assert.ok(state.statusText.length > 0);
      assert.equal(state.rootChildren, 0);
      assert.deepEqual(await unhandledRejections(), []);
      assert.deepEqual(pageErrors, []);
    });
  });
});
