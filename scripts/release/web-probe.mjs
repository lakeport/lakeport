#!/usr/bin/env node
/**
 * Lakeport consumer-canary Web probe.
 *
 * Loads a built dist/web URL in headless Chromium, verifies Lean Wasm boots
 * without page errors, asserts expected template test IDs are present in the
 * rendered DOM, and captures a PNG screenshot.
 *
 * Strategy:
 *   1. If the `playwright` npm package is resolvable, drive Chromium through it.
 *   2. Otherwise, drive the Playwright-cached (or system) Chromium binary directly
 *      over Chrome DevTools Protocol (CDP) using Node 22's built-in WebSocket.
 *
 * Exit codes:
 *   0 - passed (Wasm booted, all expected test IDs found, screenshot written)
 *   1 - failed (boot error, page error, or missing test IDs)
 *   3 - blocked (no headless Chromium binary found on this host)
 */

import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, join, resolve } from 'node:path';

function parseArgs(argv) {
  const opts = {
    url: '',
    screenshot: '',
    tmpDir: '',
    testIds: ['mobile-home-title', 'mobile-tab-bar', 'mobile-capability-1'],
    timeoutMs: 25000,
    chromium: '',
    realHome: process.env.REAL_HOME || process.env.HOME || process.env.USERPROFILE || '',
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--url' && i + 1 < argv.length) {
      opts.url = argv[++i];
    } else if (a === '--screenshot' && i + 1 < argv.length) {
      opts.screenshot = argv[++i];
    } else if (a === '--tmp' && i + 1 < argv.length) {
      opts.tmpDir = argv[++i];
    } else if (a === '--test-ids' && i + 1 < argv.length) {
      opts.testIds = argv[++i].split(',').map((s) => s.trim()).filter(Boolean);
    } else if (a === '--timeout-ms' && i + 1 < argv.length) {
      opts.timeoutMs = Math.max(2000, Number(argv[++i]) || 25000);
    } else if (a === '--chromium' && i + 1 < argv.length) {
      opts.chromium = argv[++i];
    } else if (a === '--real-home' && i + 1 < argv.length) {
      opts.realHome = argv[++i];
    } else if (a === '--help' || a === '-h') {
      console.log('Usage: web-probe.mjs --url <url> --screenshot <png> --tmp <dir> [--test-ids a,b,c] [--timeout-ms 25000] [--chromium <bin>]');
      process.exit(0);
    } else {
      throw new Error(`Unknown option: ${a}`);
    }
  }
  if (!opts.url) throw new Error('--url is required');
  if (!opts.screenshot) throw new Error('--screenshot is required');
  if (!opts.tmpDir) throw new Error('--tmp is required');
  const absTmp = resolve(opts.tmpDir);
  if (absTmp === '/dev/shm' || absTmp.startsWith('/dev/shm/')) {
    throw new Error(`Refusing /dev/shm temp directory: ${absTmp}`);
  }
  opts.tmpDir = absTmp;
  return opts;
}

function findChromiumBinary(explicit, realHome) {
  const envCandidates = [
    explicit,
    process.env.LAKEPORT_CHROMIUM,
    process.env.CHROME_BIN,
    process.env.CHROMIUM_BIN,
  ].filter(Boolean);
  for (const p of envCandidates) {
    if (existsSync(p)) return p;
  }

  const pwDirs = [];
  if (process.env.PLAYWRIGHT_BROWSERS_PATH) {
    pwDirs.push(process.env.PLAYWRIGHT_BROWSERS_PATH);
  }
  if (realHome) {
    pwDirs.push(join(realHome, '.cache', 'ms-playwright'));
    pwDirs.push(join(realHome, 'Library', 'Caches', 'ms-playwright'));
    pwDirs.push(join(realHome, 'AppData', 'Local', 'ms-playwright'));
  }

  const relCandidates = [
    'chrome-linux64/chrome',
    'chrome-linux/chrome',
    'chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing',
    'chrome-mac/Chromium.app/Contents/MacOS/Chromium',
    'chrome-win64/chrome.exe',
    'chrome-win/chrome.exe',
  ];

  for (const pwDir of pwDirs) {
    if (!existsSync(pwDir)) continue;
    let dirs = [];
    try {
      dirs = readdirSync(pwDir)
        .filter((d) => d.startsWith('chromium-'))
        .sort()
        .reverse();
    } catch {
      continue;
    }
    for (const d of dirs) {
      for (const rel of relCandidates) {
        const cand = join(pwDir, d, rel);
        if (existsSync(cand)) return cand;
      }
    }
  }

  const sysCandidates = [
    '/usr/bin/chromium',
    '/usr/bin/chromium-browser',
    '/usr/bin/google-chrome',
    '/usr/bin/google-chrome-stable',
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/Applications/Chromium.app/Contents/MacOS/Chromium',
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
  ];
  for (const p of sysCandidates) {
    if (existsSync(p)) return p;
  }
  return null;
}

function makeInspectExpression(testIds) {
  return `(() => {
    const ids = ${JSON.stringify(testIds)};
    const found = {};
    const missing = [];
    for (const id of ids) {
      const sel = '[data-testid="' + id + '"]';
      const el = document.querySelector(sel);
      if (el) {
        found[id] = {
          tag: el.tagName.toLowerCase(),
          text: (el.textContent || '').trim().slice(0, 120),
          dataTestId: el.getAttribute('data-testid'),
          domId: el.getAttribute('id'),
          ariaLabel: el.getAttribute('aria-label'),
        };
      } else {
        missing.push(id);
      }
    }
    const root = document.querySelector('#app, #root, main, body');
    const bodyText = (document.body?.innerText || '').trim().slice(0, 300);
    const nodeCount = document.querySelectorAll('[data-node]').length;
    return {
      readyState: document.readyState,
      nodeCount,
      rootHtmlLen: root ? root.innerHTML.length : 0,
      bodyText,
      found,
      missing,
    };
  })()`;
}

async function tryPlaywrightProbe(opts, chromiumBin) {
  let pw = null;
  try {
    const req = createRequire(import.meta.url);
    pw = req('playwright');
  } catch {
    return null;
  }
  if (!pw?.chromium) return null;

  const browser = await pw.chromium.launch({
    headless: true,
    executablePath: chromiumBin || undefined,
    args: ['--no-sandbox', '--disable-gpu', '--disable-dev-shm-usage'],
  });
  const pageErrors = [];
  const consoleErrors = [];
  try {
    const context = await browser.newContext({ viewport: { width: 430, height: 932 } });
    const page = await context.newPage();
    page.on('pageerror', (err) => pageErrors.push(String(err?.message || err)));
    page.on('console', (msg) => {
      if (msg.type() === 'error') consoleErrors.push(msg.text());
    });
    await page.goto(opts.url, { waitUntil: 'domcontentloaded', timeout: opts.timeoutMs });

    const deadline = Date.now() + opts.timeoutMs;
    const expr = makeInspectExpression(opts.testIds);
    let snap = null;
    while (Date.now() < deadline) {
      snap = await page.evaluate(expr);
      if (snap && snap.missing.length === 0 && snap.nodeCount > 0) break;
      await new Promise((r) => setTimeout(r, 200));
    }
    mkdirSync(dirname(opts.screenshot), { recursive: true });
    await page.screenshot({ path: opts.screenshot, fullPage: true });
    return {
      driver: 'playwright',
      chromiumBin: chromiumBin || 'playwright-default',
      snap,
      pageErrors,
      consoleErrors,
    };
  } finally {
    await browser.close();
  }
}

class CdpClient {
  constructor(ws) {
    this.ws = ws;
    this.nextId = 1;
    this.pending = new Map();
    this.listeners = new Set();
    ws.addEventListener('message', (ev) => {
      const msg = JSON.parse(String(ev.data));
      if (typeof msg.id === 'number') {
        const slot = this.pending.get(msg.id);
        if (!slot) return;
        this.pending.delete(msg.id);
        if (msg.error) slot.reject(new Error(`CDP ${slot.method}: ${msg.error.message}`));
        else slot.resolve(msg.result);
      } else if (msg.method) {
        for (const fn of this.listeners) fn(msg);
      }
    });
    ws.addEventListener('close', () => {
      for (const slot of this.pending.values()) {
        slot.reject(new Error(`CDP socket closed awaiting ${slot.method}`));
      }
      this.pending.clear();
    });
  }
  send(method, params = {}, sessionId = undefined) {
    const id = this.nextId++;
    const body = sessionId ? { id, method, params, sessionId } : { id, method, params };
    return new Promise((resolveFn, rejectFn) => {
      this.pending.set(id, { resolve: resolveFn, reject: rejectFn, method });
      this.ws.send(JSON.stringify(body));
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

async function runCdpProbe(opts, chromiumBin) {
  if (typeof WebSocket !== 'function') {
    throw new Error(`Node ${process.version} lacks global WebSocket required for CDP probe`);
  }
  mkdirSync(opts.tmpDir, { recursive: true });
  const userDataDir = mkdtempSync(join(opts.tmpDir, 'lp-prof-'));
  // Linux AF_UNIX sun_path is capped at 108 bytes; Chromium places
  // `org.chromium.Chromium.XXXXXX/SingletonSocket` (~46 chars) under TMPDIR.
  // Pick a short disk-backed base (never /dev/shm) when opts.tmpDir is long.
  let tmpBase = opts.tmpDir;
  if (process.platform !== 'win32' && tmpBase.length > 48) {
    const shortCache = opts.realHome ? join(opts.realHome, '.cache', 'lakeport', 't') : '';
    if (shortCache && shortCache.length <= 48 && !shortCache.startsWith('/dev/shm')) {
      tmpBase = shortCache;
    } else {
      tmpBase = '/tmp';
    }
    mkdirSync(tmpBase, { recursive: true });
  }
  const browserTmp = mkdtempSync(join(tmpBase, 'lp-'));

  const args = [
    '--headless=new',
    '--no-sandbox',
    '--disable-gpu',
    '--disable-dev-shm-usage',
    '--disable-background-networking',
    '--disable-default-apps',
    '--disable-extensions',
    '--disable-sync',
    '--no-first-run',
    '--window-size=430,932',
    '--remote-debugging-port=0',
    `--user-data-dir=${userDataDir}`,
    'about:blank',
  ];

  const proc = spawn(chromiumBin, args, {
    stdio: ['ignore', 'ignore', 'pipe'],
    env: { ...process.env, TMPDIR: browserTmp },
  });

  const killProc = async () => {
    if (proc.exitCode === null) {
      try { proc.kill('SIGTERM'); } catch {}
      await new Promise((r) => setTimeout(r, 400));
      if (proc.exitCode === null) {
        try { proc.kill('SIGKILL'); } catch {}
      }
    }
    try { rmSync(userDataDir, { recursive: true, force: true }); } catch {}
    try { rmSync(browserTmp, { recursive: true, force: true }); } catch {}
  };

  let cdp = null;
  const pageErrors = [];
  const consoleErrors = [];
  try {
    // The endpoint comes from stderr ("DevTools listening on ws://...") or from the
    // DevToolsActivePort file Chromium writes into the profile with --remote-debugging-port=0
    // (hosted Windows Chrome may print nothing to stderr). Cold starts on hosted runners can
    // exceed 15 s, so allow 60 s.
    const wsUrl = await new Promise((resolveUrl, rejectUrl) => {
      let errBuf = '';
      let settled = false;
      const finish = (fn, v) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        clearInterval(poll);
        fn(v);
      };
      const timer = setTimeout(() => {
        finish(rejectUrl, new Error(`Timed out waiting for Chromium DevTools URL. stderr:\n${errBuf}`));
      }, 60000);
      const poll = setInterval(() => {
        try {
          const lines = readFileSync(join(userDataDir, 'DevToolsActivePort'), 'utf8').split(/\r?\n/);
          const port = Number.parseInt(lines[0], 10);
          if (Number.isInteger(port) && port > 0 && lines[1]) {
            finish(resolveUrl, `ws://127.0.0.1:${port}${lines[1].trim()}`);
          }
        } catch {}
      }, 250);
      proc.once('exit', (code, sig) => {
        finish(rejectUrl, new Error(`Chromium exited prematurely (code=${code}, sig=${sig}). stderr:\n${errBuf}`));
      });
      proc.stderr.on('data', (chunk) => {
        errBuf += chunk.toString('utf8');
        const m = errBuf.match(/DevTools listening on (ws:\/\/[^\s]+)/);
        if (m) finish(resolveUrl, m[1]);
      });
    });

    const ws = new WebSocket(wsUrl);
    await new Promise((res, rej) => {
      const t = setTimeout(() => rej(new Error('Timed out opening CDP WebSocket')), 10000);
      ws.addEventListener('open', () => { clearTimeout(t); res(); }, { once: true });
      ws.addEventListener('error', (e) => { clearTimeout(t); rej(e); }, { once: true });
    });
    cdp = new CdpClient(ws);

    const { browserContextId } = await cdp.send('Target.createBrowserContext');
    const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank', browserContextId });
    const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });

    await cdp.send('Page.enable', {}, sessionId);
    await cdp.send('Runtime.enable', {}, sessionId);
    await cdp.send('Emulation.setDeviceMetricsOverride', {
      width: 430,
      height: 932,
      deviceScaleFactor: 2,
      mobile: true,
    }, sessionId);

    cdp.onEvent((ev) => {
      if (ev.sessionId !== sessionId) return;
      if (ev.method === 'Runtime.exceptionThrown') {
        const d = ev.params?.exceptionDetails;
        pageErrors.push(d?.exception?.description || d?.text || 'Runtime.exceptionThrown');
      } else if (ev.method === 'Runtime.consoleAPICalled' && ev.params?.type === 'error') {
        const text = (ev.params.args || []).map((a) => a.value ?? a.description ?? '').join(' ');
        consoleErrors.push(text);
      }
    });

    await cdp.send('Page.navigate', { url: opts.url }, sessionId);

    const deadline = Date.now() + opts.timeoutMs;
    const expr = makeInspectExpression(opts.testIds);
    let snap = null;
    while (Date.now() < deadline) {
      try {
        const res = await cdp.send('Runtime.evaluate', {
          expression: expr,
          awaitPromise: true,
          returnByValue: true,
        }, sessionId);
        if (!res.exceptionDetails && res.result?.value) {
          snap = res.result.value;
          if (snap.missing.length === 0 && snap.nodeCount > 0) break;
        }
      } catch {}
      await new Promise((r) => setTimeout(r, 200));
    }

    const shot = await cdp.send('Page.captureScreenshot', { format: 'png' }, sessionId);
    mkdirSync(dirname(opts.screenshot), { recursive: true });
    writeFileSync(opts.screenshot, Buffer.from(shot.data, 'base64'));

    try { await cdp.send('Browser.close'); } catch {}
    cdp.close();
    return {
      driver: 'cdp',
      chromiumBin,
      snap,
      pageErrors,
      consoleErrors,
    };
  } finally {
    try { cdp?.close(); } catch {}
    await killProc();
  }
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  const chromiumBin = findChromiumBinary(opts.chromium, opts.realHome);

  let result = await tryPlaywrightProbe(opts, chromiumBin);
  if (!result) {
    if (!chromiumBin) {
      const payload = {
        status: 'blocked',
        reason: 'no headless Chromium binary found (checked playwright, ~/.cache/ms-playwright, and system paths)',
      };
      console.log(JSON.stringify(payload, null, 2));
      process.exit(3);
    }
    result = await runCdpProbe(opts, chromiumBin);
  }

  const snap = result.snap || { nodeCount: 0, missing: opts.testIds, found: {}, bodyText: '' };
  const ok =
    snap.nodeCount > 0 &&
    Array.isArray(snap.missing) &&
    snap.missing.length === 0 &&
    result.pageErrors.length === 0;

  const out = {
    status: ok ? 'passed' : 'failed',
    driver: result.driver,
    chromium: result.chromiumBin,
    url: opts.url,
    screenshot: opts.screenshot,
    nodeCount: snap.nodeCount,
    foundTestIds: Object.keys(snap.found || {}),
    missingTestIds: snap.missing || [],
    pageErrors: result.pageErrors,
    consoleErrors: result.consoleErrors,
    bodyTextPreview: snap.bodyText || '',
    reason: ok
      ? `Wasm booted (${snap.nodeCount} DOM nodes) and matched ${opts.testIds.length}/${opts.testIds.length} test IDs`
      : result.pageErrors.length > 0
        ? `page error during Wasm boot: ${result.pageErrors[0]}`
        : snap.nodeCount === 0
          ? 'Wasm app did not render any [data-node] elements before timeout'
          : `missing expected test IDs: ${(snap.missing || []).join(', ')}`,
  };
  console.log(JSON.stringify(out, null, 2));
  process.exit(ok ? 0 : 1);
}

main().catch((err) => {
  console.error(JSON.stringify({ status: 'failed', reason: String(err?.stack || err) }));
  process.exit(1);
});
