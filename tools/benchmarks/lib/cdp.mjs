/**
 * Lightweight zero-dependency Chrome DevTools Protocol (CDP) client using
 * Node 22's built-in WebSocket.
 *
 * Reuses the exact single-browser, per-context, disk-backed --user-data-dir
 * (--disable-dev-shm-usage, --remote-debugging-port=0) launch pattern from
 * packages/lakeport-cli/tests/wasm_startup_browser.test.mjs (kept self-contained
 * here because packages/lakeport-cli/ is outside this benchmark wave's ownership).
 *
 * Adds:
 * - Monotonic Node-vs-Browser clock calibration with uncertainty bounds.
 * - Actual browser frame/paint observation via double-rAF compositor commit
 *   upper-bound proxy + computed-style/DOM verification (never treating SSE
 *   receipt or DOM mutation alone as presentation).
 */

import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readdirSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { assertDiskBackedPath, DEFAULT_TASK_ROOT, killProcessTree } from './resources.mjs';

export function nodeMonotonicMs() {
  return Number(process.hrtime.bigint()) / 1e6;
}

export function findChromiumBinary(explicitPath = null) {
  const envBin =
    explicitPath ||
    process.env.LAKEPORT_CHROMIUM ||
    process.env.CHROME_BIN ||
    process.env.CHROMIUM_BIN;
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

export class CdpConnection {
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
    try {
      this.ws.close();
    } catch {}
  }
}

export async function launchHeadlessChromium({ binPath, taskDir }) {
  const chromiumBin = findChromiumBinary(binPath);
  if (!chromiumBin) {
    throw new Error('Headless Chromium binary not found (set --browser-bin or LAKEPORT_CHROMIUM)');
  }
  const safeTaskDir = assertDiskBackedPath(taskDir, 'browser taskDir');
  mkdirSync(safeTaskDir, { recursive: true });
  const userDataDir = mkdtempSync(join(safeTaskDir, 'chromium-profile-'));
  // Chromium creates $TMPDIR/org.chromium.Chromium.XXXXXX/SingletonSocket;
  // Linux AF_UNIX sun_path is capped at 108 bytes, so keep TMPDIR short and disk-backed.
  // Budget: <tmpBase>/c-XXXXXX/com.google.Chrome.XXXXXX/SingletonSocket adds ~52 bytes, so tmpBase
  // must stay <= 50. CI runners set XDG_CACHE_HOME deep under the workspace, so fall back to a short
  // disk-backed /tmp dir (never /dev/shm) when both the task dir and the default task root are long.
  const tmpBase = [safeTaskDir, DEFAULT_TASK_ROOT, '/tmp/lakeport-cdp']
    .map((p) => assertDiskBackedPath(p, 'browser tmpBase'))
    .find((p) => p.length <= 50);
  mkdirSync(tmpBase, { recursive: true });
  const browserTmpDir = mkdtempSync(join(tmpBase, 'c-'));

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

  const proc = spawn(chromiumBin, args, {
    stdio: ['ignore', 'ignore', 'pipe'],
    env: { ...process.env, TMPDIR: browserTmpDir },
    detached: true,
  });

  const cleanupDirs = () => {
    try { rmSync(userDataDir, { recursive: true, force: true }); } catch {}
    try { rmSync(browserTmpDir, { recursive: true, force: true }); } catch {}
  };

  let cdp = null;
  let version = null;
  try {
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

    cdp = new CdpConnection(ws);
    version = await cdp.send('Browser.getVersion');
  } catch (err) {
    try { cdp?.close(); } catch {}
    await killProcessTree(proc.pid, { graceMs: 1500, detachedGroup: true });
    cleanupDirs();
    throw err;
  }

  let closed = false;
  const close = async () => {
    if (closed) return;
    closed = true;
    try { await cdp.send('Browser.close'); } catch {}
    cdp.close();
    if (proc.exitCode === null) {
      await killProcessTree(proc.pid, { graceMs: 3000, detachedGroup: true });
    }
    cleanupDirs();
  };

  return { proc, pid: proc.pid, cdp, version, chromiumBin, userDataDir, browserTmpDir, close };
}

/**
 * Injected page instrumentation script. Tracks:
 * - Page navigation instance id (distinguishes live HMR from full page reload)
 * - SSE /__lakeport_hmr message timestamps (explicitly labeled proxy, not presentation)
 * - CSS/Wasm/DOM publication timestamps + double-rAF compositor-commit observation
 * - DOM-observed view/logic markers via MutationObserver (works on real boot.mjs without app hooks)
 * - PerformanceResourceTiming transfer timings for reloaded assets
 */
export const PAGE_OBSERVER_SCRIPT = `(() => {
  if (window.__LP_BENCH_OBSERVER__) return;
  const navId = 'nav-' + Math.random().toString(36).slice(2, 10) + '-' + Date.now();
  const state = {
    navId,
    bootEpochMs: performance.timeOrigin + performance.now(),
    sseEvents: [],
    hmrEvents: [],
    observedViewMarkers: [],
    observedLogicTags: [],
    markerTimestamps: {},
    lastCssSwap: null,
    lastWasmSwap: null,
    lastFrameObservedEpochMs: null,
    consoleErrors: [],
    pageErrors: [],
  };

  window.addEventListener('error', (e) => {
    state.pageErrors.push(String(e?.message || e?.error || 'error'));
  });
  window.addEventListener('unhandledrejection', (e) => {
    state.pageErrors.push(String(e?.reason?.message || e?.reason || 'unhandledrejection'));
  });

  function nowEpochMs() {
    return performance.timeOrigin + performance.now();
  }

  function recordCurrentMarkers() {
    try {
      const vm = document.querySelector('[data-bench-view-marker]')?.textContent?.trim() || null;
      const lt = document.querySelector('[data-bench-logic-tag]')?.textContent?.trim() || null;
      const ts = nowEpochMs();
      if (vm && state.observedViewMarkers[state.observedViewMarkers.length - 1] !== vm) {
        state.observedViewMarkers.push(vm);
        state.markerTimestamps['view:' + vm] = ts;
      }
      if (lt && state.observedLogicTags[state.observedLogicTags.length - 1] !== lt) {
        state.observedLogicTags.push(lt);
        state.markerTimestamps['logic:' + lt] = ts;
      }
    } catch {}
  }

  function installMutationObserver() {
    if (!document.documentElement) return;
    recordCurrentMarkers();
    const mo = new MutationObserver(() => recordCurrentMarkers());
    mo.observe(document.documentElement, {
      subtree: true,
      childList: true,
      characterData: true,
      attributes: true,
    });
  }

  if (document.documentElement) {
    installMutationObserver();
  } else {
    document.addEventListener('DOMContentLoaded', installMutationObserver, { once: true });
  }

  // Wrap EventSource to observe /__lakeport_hmr SSE receipts without modifying semantics.
  const NativeEventSource = window.EventSource;
  if (typeof NativeEventSource === 'function') {
    class ObservedEventSource extends NativeEventSource {
      constructor(url, init) {
        super(url, init);
        const urlStr = String(url || '');
        if (urlStr.includes('__lakeport_hmr')) {
          this.addEventListener('message', (ev) => {
            const receivedEpochMs = performance.timeOrigin + performance.now();
            let parsed = null;
            try { parsed = JSON.parse(String(ev.data || '')); } catch {}
            state.sseEvents.push({
              receivedEpochMs,
              raw: String(ev.data || ''),
              parsed,
            });
          });
        }
      }
    }
    window.EventSource = ObservedEventSource;
  }

  function awaitDoubleRafFrame() {
    return new Promise((resolve) => {
      requestAnimationFrame((raf1Ts) => {
        requestAnimationFrame((raf2Ts) => {
          resolve({
            raf1EpochMs: performance.timeOrigin + raf1Ts,
            raf2EpochMs: performance.timeOrigin + raf2Ts,
            observedEpochMs: nowEpochMs(),
          });
        });
      });
    });
  }

  function findLatestResourceTiming(urlSubstring, afterPerfNow = 0) {
    const entries = performance.getEntriesByType('resource');
    let match = null;
    for (let i = entries.length - 1; i >= 0; i--) {
      const e = entries[i];
      if (e.name.includes(urlSubstring) && e.startTime >= afterPerfNow - 5) {
        match = {
          name: e.name,
          startEpochMs: performance.timeOrigin + e.startTime,
          responseEndEpochMs: performance.timeOrigin + e.responseEnd,
          durationMs: Math.max(0, e.responseEnd - e.startTime),
          transferSize: e.transferSize || 0,
          encodedBodySize: e.encodedBodySize || 0,
          decodedBodySize: e.decodedBodySize || 0,
        };
        break;
      }
    }
    return match;
  }

  window.__LP_BENCH_OBSERVER__ = {
    state,
    nowEpochMs,
    awaitDoubleRafFrame,
    findLatestResourceTiming,
    recordCurrentMarkers,
    recordHmrPhase(ev) {
      state.hmrEvents.push({ ...ev, recordedEpochMs: nowEpochMs() });
    },
  };
})();`;

export async function createObservedPage(browser) {
  const { browserContextId } = await browser.cdp.send('Target.createBrowserContext');
  const { targetId } = await browser.cdp.send('Target.createTarget', {
    url: 'about:blank',
    browserContextId,
  });
  const { sessionId } = await browser.cdp.send('Target.attachToTarget', {
    targetId,
    flatten: true,
  });

  await browser.cdp.send('Page.enable', {}, sessionId);
  await browser.cdp.send('Runtime.enable', {}, sessionId);
  await browser.cdp.send('Network.enable', {}, sessionId);
  await browser.cdp.send('Page.addScriptToEvaluateOnNewDocument', {
    source: PAGE_OBSERVER_SCRIPT,
  }, sessionId);

  const evalJson = async (expression) => {
    const res = await browser.cdp.send('Runtime.evaluate', {
      expression,
      awaitPromise: true,
      returnByValue: true,
    }, sessionId);
    if (res.exceptionDetails) {
      const msg = res.exceptionDetails.exception?.description || res.exceptionDetails.text || 'Runtime.evaluate exception';
      throw new Error(`Browser eval failed: ${msg}`);
    }
    return res.result?.value;
  };

  const navigate = async (url, timeoutMs = 15000) => {
    const loadDone = new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        off();
        reject(new Error(`Timed out navigating to ${url}`));
      }, timeoutMs);
      const off = browser.cdp.onEvent((ev) => {
        if (ev.sessionId === sessionId && ev.method === 'Page.loadEventFired') {
          clearTimeout(timer);
          off();
          resolve();
        }
      });
    });
    await browser.cdp.send('Page.navigate', { url }, sessionId);
    await loadDone;
  };

  /**
   * Calibrates Node monotonic clock (`hrtime.bigint() / 1e6`) against Chromium's
   * `performance.timeOrigin + performance.now()` over `pings` CDP round-trips.
   * Rejects non-monotonic clocks immediately.
   */
  const calibrateClock = async (pings = 9) => {
    const samples = [];
    let prevNode = -Infinity;
    let prevBrowser = -Infinity;
    for (let i = 0; i < pings; i++) {
      const t0 = nodeMonotonicMs();
      const browserEpochMs = await evalJson('performance.timeOrigin + performance.now()');
      const t1 = nodeMonotonicMs();
      if (typeof browserEpochMs !== 'number' || !Number.isFinite(browserEpochMs)) {
        throw new Error(`Clock calibration failed: invalid browser timestamp ${browserEpochMs}`);
      }
      if (t1 < t0 || t0 < prevNode) {
        throw new Error(`Clock calibration failed: non-monotonic Node clock (${prevNode} -> ${t0} -> ${t1})`);
      }
      if (browserEpochMs < prevBrowser) {
        throw new Error(`Clock calibration failed: non-monotonic browser clock (${prevBrowser} -> ${browserEpochMs})`);
      }
      prevNode = t1;
      prevBrowser = browserEpochMs;
      const rttMs = t1 - t0;
      const nodeMidMs = (t0 + t1) / 2;
      const offsetMs = browserEpochMs - nodeMidMs;
      samples.push({ t0, t1, rttMs, browserEpochMs, offsetMs });
    }
    samples.sort((a, b) => a.rttMs - b.rttMs);
    const best = samples[0];
    const median = samples[Math.floor(samples.length / 2)];
    return {
      calibratedAtIso: new Date().toISOString(),
      pings,
      minRttMs: Math.round(best.rttMs * 1000) / 1000,
      medianRttMs: Math.round(median.rttMs * 1000) / 1000,
      clockUncertaintyMs: Math.round((best.rttMs / 2) * 1000) / 1000,
      browserEpochMinusNodeMonoMs: best.offsetMs,
      monotonicVerified: true,
    };
  };

  const close = async () => {
    try { await browser.cdp.send('Target.disposeBrowserContext', { browserContextId }); } catch {}
  };

  return {
    browserContextId,
    targetId,
    sessionId,
    evalJson,
    navigate,
    calibrateClock,
    close,
  };
}

export function browserEpochToNodeMono(browserEpochMs, calibration) {
  if (typeof browserEpochMs !== 'number' || !Number.isFinite(browserEpochMs)) return null;
  if (!calibration || typeof calibration.browserEpochMinusNodeMonoMs !== 'number') return null;
  return browserEpochMs - calibration.browserEpochMinusNodeMonoMs;
}
