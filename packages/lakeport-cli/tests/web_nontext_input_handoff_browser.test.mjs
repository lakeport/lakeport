/**
 * Real headless Chromium 159 (Blink + CDP) and Firefox 159 (Gecko + WebDriver BiDi)
 * browser E2E regression tests for:
 *   1. All non-text web input handoff predicates in real browser DOMs:
 *      - Checkbox default/on submission value, native click activation, indeterminate state
 *      - Radio native group unchecking side effects & partial/complete commit gating
 *      - File input native DataTransfer FileList refusal & clear recovery
 *      - Native value sanitization (number, date, range, range min/max/step clamping,
 *        email, textarea newline normalization) via detached-clone projection
 *      - Single and multiple <select> detached projection (partial ack, cleared-multiple
 *        canonical write, missing value, option reorder/removal, cross-select optgroup move,
 *        foreign selected option refusal, multiple toggle, connected moveBefore reorder)
 *      - Controlled valueWrite=[1] vs preserve valueWrite=[0], disabled & readOnly preservation
 *      - SSG hydration adoption of untouched non-text & browser-sanitized inputs (zero bogus
 *        preHydrationEdits while genuine pre-hydration user edits are preserved)
 *   2. Real browser keyboard automation for <input type="number"> badInput ('-' then Backspace)
 *      in BOTH Chromium (CDP Input.dispatchKeyEvent) and Firefox (BiDi input.performActions).
 *   3. End-to-end HMR staging & publication handoff protocol (refusal preserving live DOM
 *      and acceptance preserving focus/state across tree replacement) in BOTH browsers.
 *   4. Wave 2 site/dist/web real headless Chromium E2E verification:
 *      - Pre-hydration native <a> navigation (with Wasm blocked)
 *      - Post-hydration SPA routing without reload
 *      - Modifier-click (Ctrl/Meta) native anchor preservation
 *      - Back/forward browser history & document.title synchronization across routes
 *
 * Scope & safety:
 *   - Uses Node 22 built-in WebSocket and http (zero external npm dependencies).
 *   - Disk-backed browser profile/user-data directories only (never /dev/shm).
 *   - Explicit fail-closed behavior when LAKEPORT_REQUIRE_BROWSER=1.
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
  statSync,
} from 'node:fs';
import { dirname, extname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = join(HERE, '../../..');
const RUNTIME_DIR = join(REPO, 'packages/lakeport-cli/web-runtime');
const FIXTURE_FILE = join(HERE, 'nontext_input_handoff_browser_fixture.mjs');

const MIME_TYPES = Object.freeze({
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.wasm': 'application/wasm',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.woff2': 'font/woff2',
  '.txt': 'text/plain; charset=utf-8',
  '.xml': 'application/xml; charset=utf-8',
});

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

function findSiteDistWeb() {
  const candidates = [
    process.env.LAKEPORT_SITE_DIST_WEB,
    join(process.env.HOME || '', '.cache/lakeport/tasks/wave2-integration-20261125/site-dist-web'),
    join(REPO, 'site/dist/web'),
  ].filter(Boolean);
  for (const dir of candidates) {
    if (existsSync(join(dir, 'index.html')) && existsSync(join(dir, 'wasm/app_lp2.wasm'))) {
      return dir;
    }
  }
  return null;
}

function getDiskBackedTempRoot() {
  const base = process.env.LAKEPORT_TEST_TMP
    || process.env.TMPDIR
    || join(process.env.XDG_CACHE_HOME || join(process.env.HOME || '.', '.cache'), 'lakeport/tasks/web-nontext-browser-test');
  const resolved = resolve(base);
  let parent = resolved;
  while (!existsSync(parent)) parent = dirname(parent);
  const canonical = realpathSync(parent);
  if (resolved === '/dev/shm' || resolved.startsWith('/dev/shm/') || canonical === '/dev/shm' || canonical.startsWith('/dev/shm/')) {
    throw new Error(`Refusing to place browser profile under /dev/shm (${resolved})`);
  }
  mkdirSync(resolved, { recursive: true });
  return resolved;
}

/* ==========================================================================
 * Chromium CDP driver
 * ========================================================================== */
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

async function launchChromium(binPath, userDataDir, tmpDir) {
  const proc = spawn(binPath, [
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
  ], {
    env: { ...process.env, TMPDIR: tmpDir },
    stdio: ['ignore', 'ignore', 'pipe'],
  });

  const wsUrl = await new Promise((resolveUrl, rejectUrl) => {
    let stderrBuf = '';
    const timer = setTimeout(() => {
      rejectUrl(new Error(`Timed out waiting for Chromium DevTools URL.\nstderr:\n${stderrBuf}`));
    }, 15000);
    proc.once('exit', (code, sig) => {
      clearTimeout(timer);
      rejectUrl(new Error(`Chromium exited prematurely (code=${code}, sig=${sig}).\nstderr:\n${stderrBuf}`));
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
    const timer = setTimeout(() => rejectOpen(new Error('Timed out opening Chromium CDP WebSocket')), 10000);
    ws.addEventListener('open', () => { clearTimeout(timer); resolveOpen(); }, { once: true });
    ws.addEventListener('error', (err) => { clearTimeout(timer); rejectOpen(err); }, { once: true });
  });

  const cdp = new CdpConnection(ws);
  const version = await cdp.send('Browser.getVersion');

  return {
    cdp,
    version,
    async withPage(url, fn) {
      const { browserContextId } = await cdp.send('Target.createBrowserContext');
      const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank', browserContextId });
      const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
      const pageErrors = [];
      const off = cdp.onEvent((msg) => {
        if (msg.sessionId !== sessionId) return;
        if (msg.method === 'Runtime.exceptionThrown') {
          pageErrors.push(msg.params?.exceptionDetails?.text || JSON.stringify(msg.params));
        }
      });
      try {
        await cdp.send('Page.enable', {}, sessionId);
        await cdp.send('Runtime.enable', {}, sessionId);
        const loadDone = new Promise((resolveLoad) => {
          const unsub = cdp.onEvent((msg) => {
            if (msg.sessionId === sessionId && msg.method === 'Page.loadEventFired') {
              unsub();
              resolveLoad();
            }
          });
        });
        await cdp.send('Page.navigate', { url }, sessionId);
        await loadDone;
        const evalJson = async (expr) => {
          const res = await cdp.send('Runtime.evaluate', {
            expression: `(async () => JSON.stringify(await (${expr})))()`,
            awaitPromise: true,
            returnByValue: true,
          }, sessionId);
          if (res.exceptionDetails) {
            throw new Error(`Chromium JS exception: ${res.exceptionDetails.exception?.description || res.exceptionDetails.text}`);
          }
          return JSON.parse(res.result.value);
        };
        return await fn({ cdp, sessionId, evalJson, pageErrors });
      } finally {
        off();
        try { await cdp.send('Target.closeTarget', { targetId }); } catch {}
        try { await cdp.send('Target.disposeBrowserContext', { browserContextId }); } catch {}
      }
    },
    async close() {
      try { await cdp.send('Browser.close'); } catch {}
      cdp.close();
      if (proc.exitCode === null && proc.signalCode === null) {
        await new Promise((done) => {
          const killTimer = setTimeout(() => { try { proc.kill('SIGKILL'); } catch {} done(); }, 3000);
          proc.once('exit', () => { clearTimeout(killTimer); done(); });
          try { proc.kill('SIGTERM'); } catch {}
        });
      }
    },
  };
}

/* ==========================================================================
 * Firefox WebDriver BiDi driver
 * ========================================================================== */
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
      rejectUrl(new Error(`Timed out waiting for Firefox WebDriver BiDi endpoint.\nOutput:\n${out}`));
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
      rejectUrl(new Error(`Firefox exited prematurely (code=${code}, sig=${sig}).\nOutput:\n${out}`));
    });
  });

  const ws = new WebSocket(wsUrl);
  await new Promise((resolveOpen, rejectOpen) => {
    const t = setTimeout(() => rejectOpen(new Error('Timed out opening Firefox BiDi WebSocket')), 10000);
    ws.addEventListener('open', () => { clearTimeout(t); resolveOpen(); }, { once: true });
    ws.addEventListener('error', (e) => { clearTimeout(t); rejectOpen(new Error(`BiDi WebSocket error: ${e?.message ?? e}`)); }, { once: true });
  });

  const bidi = new BiDiClient(ws);
  const sessionInfo = await bidi.send('session.new', { capabilities: {} }, 15000);
  await bidi.send('session.subscribe', { events: ['log.entryAdded'] }, 10000);

  return {
    bidi,
    sessionInfo,
    async withPage(url, fn) {
      const tree = await bidi.send('browsingContext.getTree', {}, 15000);
      const context = tree?.contexts?.[0]?.context;
      if (!context) throw new Error('Firefox BiDi returned no browsing context');
      const errors = [];
      const off = bidi.onEvent((msg) => {
        if (msg.method === 'log.entryAdded' && msg.params?.source?.context === context && msg.params.level === 'error') {
          errors.push(msg.params.text || JSON.stringify(msg.params));
        }
      });
      try {
        await bidi.send('browsingContext.navigate', { context, url, wait: 'complete' }, 20000);
        const evalJson = async (expr) => {
          const res = await bidi.send('script.evaluate', {
            expression: `(async () => JSON.stringify(await (${expr})))()`,
            target: { context },
            awaitPromise: true,
          }, 25000);
          if (res.type === 'exception') {
            throw new Error(`Firefox JS exception: ${res.exceptionDetails?.text ?? JSON.stringify(res)}`);
          }
          return JSON.parse(res.result.value);
        };
        return await fn({ bidi, context, evalJson, errors });
      } finally {
        off();
        try { await bidi.send('browsingContext.navigate', { context, url: 'about:blank', wait: 'complete' }, 10000); } catch {}
      }
    },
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

/* ==========================================================================
 * Shared HTML test harness served to BOTH Chromium 159 and Firefox 159
 * ========================================================================== */
const HARNESS_HTML = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>Lakeport Non-Text Input Handoff Browser Harness</title>
</head>
<body>
  <div id="harness-root"></div>
  <script type="module">
    import { DomRenderer } from '/runtime/dom-renderer.mjs';
    import { decodeElementProps } from '/runtime/element.mjs';
    import { runInputHandoffBrowserCases } from '/fixture/nontext_input_handoff_browser_fixture.mjs';

    const makeProps = (content, { enabled = true, id = null } = {}) =>
      decodeElementProps([content, '', enabled, [], null, null, ['', [], []], null, null,
        id ? [id, null, null, null, null, null, null, null, null, null, null, null, null, null, null, null, null] : null]);
    const input = (type, value = '', { checked = false, indeterminate = false, enabled = true, readOnly = false, name = null, id = null } = {}) =>
      makeProps([2, value, null, '', 0, [type, checked, indeterminate, null, null, null, false, readOnly, null, name, null]], { enabled, id });
    const select = (value = 'a', multiple = false, { enabled = true, id = null } = {}) =>
      makeProps([8, [value, null, multiple, false, null, null]], { enabled, id });
    const option = (value, selected = false, disabled = false) =>
      makeProps([9, [value, selected, disabled]]);
    const create = (id, props) => ({ op: { type: 'createElement', id, props } });
    const set = (id, props, valueWrite = [0]) => ({ op: { type: 'setElement', id, props, valueWrite } });
    const place = (id, parent, index) => ({ op: { type: 'place', id, parent, index } });

    window.__runAllFixtureCases = () => runInputHandoffBrowserCases(DomRenderer, decodeElementProps, document);

    // Prepare a real <input type="number"> for keyboard badInput verification
    let badInputRenderer = null;
    let badInputHost = null;
    window.__setupBadInputControl = () => {
      if (badInputRenderer) { badInputRenderer.dispose(); badInputHost.remove(); }
      badInputHost = document.createElement('div');
      document.body.appendChild(badInputHost);
      badInputRenderer = new DomRenderer(badInputHost, { document });
      badInputRenderer.commit([create(1, input(3, '', { id: 'num-badinput' })), place(1, null, 0)]);
      const el = badInputRenderer.element(1);
      el.focus();
      return { focused: document.activeElement === el, value: el.value, badInput: el.validity.badInput };
    };
    window.__observeBadInput = (doEmptyCommit = false) => {
      if (doEmptyCommit) badInputRenderer.commit([]);
      const el = badInputRenderer.element(1);
      return {
        value: el.value,
        badInput: Boolean(el.validity?.badInput),
        hasUnmigrated: badInputRenderer.hasUnmigratedInputState(),
      };
    };

    // Exercises the exact boot.mjs HMR handoff gate + staging + rebind + interactive-state restore
    // protocol in a real browser DOM across checkbox, radio, single/multi select, range, file,
    // disabled, and readOnly controls.
    window.__runHmrHandoffProtocol = () => {
      const container = document.createElement('section');
      document.body.appendChild(container);
      let state = {
        cbChecked: false,
        cbIndeterminate: false,
        radioIdx: 0,
        selValue: 'a',
        multiB: false,
        multiC: false,
        rangeVal: '',
        textVal: 'clean',
        textReadOnly: true,
        cbDisabled: false,
      };
      const buildFrame = (s) => [
        create(1, input(8, '', { checked: s.cbChecked, indeterminate: s.cbIndeterminate, enabled: !s.cbDisabled, id: 'hmr-cb' })),
        create(2, input(9, '', { checked: s.radioIdx === 0, name: 'hmr-r', id: 'hmr-r0' })),
        create(3, input(9, '', { checked: s.radioIdx === 1, name: 'hmr-r', id: 'hmr-r1' })),
        create(4, select(s.selValue, false, { id: 'hmr-sel-single' })),
        create(5, option('a', s.selValue === 'a')),
        create(6, option('b', s.selValue === 'b')),
        create(7, select('a', true, { id: 'hmr-sel-multi' })),
        create(8, option('a', true)),
        create(9, option('b', s.multiB)),
        create(10, option('c', s.multiC)),
        create(11, input(10, s.rangeVal, { id: 'hmr-range' })),
        create(12, input(11, '', { id: 'hmr-file' })),
        create(13, input(0, s.textVal, { readOnly: s.textReadOnly, id: 'hmr-text' })),
        place(1, null, 0), place(2, null, 1), place(3, null, 2),
        place(4, null, 3), place(5, 4, 0), place(6, 4, 1),
        place(7, null, 4), place(8, 7, 0), place(9, 7, 1), place(10, 7, 2),
        place(11, null, 5), place(12, null, 6), place(13, null, 7),
      ];

      let active = new DomRenderer(container, { document });
      active.commit(buildFrame(state));

      const tryHmrSwap = (nextState) => {
        if (active.hasUnmigratedInputState()) {
          return { ok: false, reason: 'HMR input state needs a supported handoff' };
        }
        const staging = document.createElement('section');
        const staged = new DomRenderer(staging, { document });
        staged.commit(buildFrame(nextState));
        if (active.hasUnmigratedInputState() || staged.hasUnmigratedInputState()) {
          staged.dispose();
          return { ok: false, reason: 'staged handoff guard refused' };
        }
        const snap = active.captureInteractiveState();
        const roots = Array.from(staging.childNodes);
        staged.rebindContainer(container);
        container.replaceChildren(...roots);
        active.dispose();
        active = staged;
        active.restoreInteractiveState(snap);
        return { ok: true };
      };

      const log = {};
      try {
        // 1. Clean initial state (default checkbox 'on', midpoint range '50') swaps cleanly + restores focus
        active.element(1).focus();
        const swap1 = tryHmrSwap(state);
        log.cleanSwap = {
          ok: swap1.ok,
          cbValue: active.element(1).value,
          rangeValue: active.element(11).value,
          readOnlyPreserved: active.element(13).readOnly,
          focusRestoredId: document.activeElement?.id ?? null,
        };

        // 2. Unreported checkbox click refuses HMR without replacing live DOM node
        const liveCbBefore = active.element(1);
        liveCbBefore.click();
        const refuseCb = tryHmrSwap(state);
        log.refuseUnreportedCheckbox = {
          ok: refuseCb.ok,
          sameLiveNode: active.element(1) === liveCbBefore,
          checkedStillTrue: active.element(1).checked,
        };
        // Commit checkbox checked -> HMR succeeds
        state = { ...state, cbChecked: true };
        active.commit([set(1, input(8, '', { checked: true, id: 'hmr-cb' }))]);
        const swapAfterCb = tryHmrSwap(state);
        log.acceptCommittedCheckbox = { ok: swapAfterCb.ok, checkedAfterSwap: active.element(1).checked };

        // 3. Unreported indeterminate refuses -> committed indeterminate succeeds
        active.element(1).indeterminate = true;
        const refuseIndet = tryHmrSwap(state);
        state = { ...state, cbIndeterminate: true };
        active.commit([set(1, input(8, '', { checked: true, indeterminate: true, id: 'hmr-cb' }))]);
        const swapAfterIndet = tryHmrSwap(state);
        log.indeterminateFlow = {
          refused: !refuseIndet.ok,
          accepted: swapAfterIndet.ok,
          indeterminateAfterSwap: active.element(1).indeterminate,
        };

        // 4. Native radio group click refuses until BOTH members are committed
        active.element(3).click();
        const refuseRadio0 = tryHmrSwap(state);
        active.commit([set(3, input(9, '', { checked: true, name: 'hmr-r', id: 'hmr-r1' }))]);
        const refuseRadioPartial = tryHmrSwap(state);
        state = { ...state, radioIdx: 1 };
        active.commit([set(2, input(9, '', { checked: false, name: 'hmr-r', id: 'hmr-r0' }))]);
        const swapAfterRadio = tryHmrSwap(state);
        log.radioGroupFlow = {
          refusedBeforeAck: !refuseRadio0.ok,
          refusedPartialAck: !refuseRadioPartial.ok,
          acceptedFullAck: swapAfterRadio.ok,
          radioStatesAfterSwap: [active.element(2).checked, active.element(3).checked],
        };

        // 5. Single & multiple select unreported edits refuse; partial ack still refuses; full ack swaps cleanly
        active.element(4).value = 'b';
        const refuseSingleSel = tryHmrSwap(state);
        state = { ...state, selValue: 'b' };
        active.commit([
          set(4, select('b', false, { id: 'hmr-sel-single' })),
          set(5, option('a', false)),
          set(6, option('b', true)),
        ]);
        const swapAfterSingleSel = tryHmrSwap(state);

        active.element(9).selected = true;
        active.element(10).selected = true;
        const refuseMultiSel0 = tryHmrSwap(state);
        active.commit([set(9, option('b', true))]);
        const refuseMultiSelPartial = tryHmrSwap(state);
        state = { ...state, multiB: true, multiC: true };
        active.commit([set(10, option('c', true))]);
        const swapAfterMultiSel = tryHmrSwap(state);
        log.selectFlow = {
          singleRefused: !refuseSingleSel.ok,
          singleAccepted: swapAfterSingleSel.ok,
          singleValueAfterSwap: active.element(4).value,
          multiRefused: !refuseMultiSel0.ok,
          multiPartialRefused: !refuseMultiSelPartial.ok,
          multiAccepted: swapAfterMultiSel.ok,
          multiSelectedAfterSwap: Array.from(active.element(7).options, (o) => o.selected),
        };

        // 6. Native FileList refuses HMR until cleared
        const dt = new DataTransfer();
        dt.items.add(new File(['hello'], 'doc.txt', { type: 'text/plain' }));
        active.element(12).files = dt.files;
        const refuseFile = tryHmrSwap(state);
        active.element(12).value = '';
        const swapAfterFileClear = tryHmrSwap(state);
        log.fileFlow = {
          refusedWithFile: !refuseFile.ok,
          acceptedAfterClear: swapAfterFileClear.ok,
        };
      } finally {
        active.dispose();
        container.remove();
      }
      return { ok: true, log };
    };

    window.__harnessReady = true;
  </script>
</body>
</html>`;

function createHarnessServer() {
  return new Promise((resolveServer) => {
    const srv = createServer((req, res) => {
      const p = new URL(req.url, 'http://127.0.0.1').pathname;
      if (p === '/') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(HARNESS_HTML);
        return;
      }
      if (p.startsWith('/runtime/') && p.endsWith('.mjs')) {
        const name = p.slice('/runtime/'.length);
        const filePath = join(RUNTIME_DIR, name);
        if (!name.includes('/') && !name.includes('..') && existsSync(filePath)) {
          res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
          res.end(readFileSync(filePath));
          return;
        }
      }
      if (p === '/fixture/nontext_input_handoff_browser_fixture.mjs') {
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(readFileSync(FIXTURE_FILE));
        return;
      }
      res.writeHead(404);
      res.end('not found');
    });
    srv.listen(0, '127.0.0.1', () => {
      resolveServer({ server: srv, baseUrl: `http://127.0.0.1:${srv.address().port}` });
    });
  });
}

function createStaticSiteServer(distDir, { blockWasm = false } = {}) {
  return new Promise((resolveServer) => {
    const srv = createServer((req, res) => {
      const p = new URL(req.url, 'http://127.0.0.1').pathname;
      if (blockWasm && (p.startsWith('/wasm/') || p.startsWith('/runtime/'))) {
        res.writeHead(503, { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' });
        res.end('Wasm blocked for pre-hydration test');
        return;
      }
      const clean = p.replace(/^\/+/, '');
      const candidates = clean === ''
        ? [join(distDir, 'index.html')]
        : [join(distDir, clean), join(distDir, clean, 'index.html')];
      for (const filePath of candidates) {
        if (existsSync(filePath) && statSync(filePath).isFile()) {
          const ext = extname(filePath);
          res.writeHead(200, {
            'Content-Type': MIME_TYPES[ext] || 'application/octet-stream',
            'Cache-Control': 'no-store',
          });
          res.end(readFileSync(filePath));
          return;
        }
      }
      res.writeHead(404, { 'Content-Type': 'text/plain' });
      res.end('Not found');
    });
    srv.listen(0, '127.0.0.1', () => {
      resolveServer({ server: srv, baseUrl: `http://127.0.0.1:${srv.address().port}` });
    });
  });
}

const WAIT_HARNESS_READY = `new Promise((resolve, reject) => {
  const deadline = Date.now() + 10000;
  const poll = () => {
    if (window.__harnessReady) return resolve(true);
    if (Date.now() > deadline) return reject(new Error('Timed out waiting for __harnessReady'));
    setTimeout(poll, 15);
  };
  poll();
})`;

function assertHmrProtocolResult(res, engineLabel) {
  assert.equal(res.ok, true, `${engineLabel}: HMR protocol harness ok`);
  const { log } = res;
  assert.equal(log.cleanSwap.ok, true, `${engineLabel}: clean initial swap with default checkbox/range succeeds`);
  assert.equal(log.cleanSwap.cbValue, 'on', `${engineLabel}: checkbox keeps default/on value`);
  assert.equal(log.cleanSwap.rangeValue, '50', `${engineLabel}: range keeps native midpoint`);
  assert.equal(log.cleanSwap.readOnlyPreserved, true, `${engineLabel}: readOnly preserved across HMR`);
  assert.equal(log.cleanSwap.focusRestoredId, 'hmr-cb', `${engineLabel}: focus restored to checkbox across HMR`);

  assert.equal(log.refuseUnreportedCheckbox.ok, false, `${engineLabel}: unreported checkbox click refuses HMR`);
  assert.equal(log.refuseUnreportedCheckbox.sameLiveNode, true, `${engineLabel}: refused HMR keeps live DOM node`);
  assert.equal(log.refuseUnreportedCheckbox.checkedStillTrue, true, `${engineLabel}: refused HMR keeps live checked state`);
  assert.equal(log.acceptCommittedCheckbox.ok, true, `${engineLabel}: committed checkbox allows HMR`);
  assert.equal(log.acceptCommittedCheckbox.checkedAfterSwap, true, `${engineLabel}: swapped checkbox retains checked=true`);

  assert.deepEqual(log.indeterminateFlow, {
    refused: true,
    accepted: true,
    indeterminateAfterSwap: true,
  }, `${engineLabel}: indeterminate refusal and acceptance`);

  assert.deepEqual(log.radioGroupFlow, {
    refusedBeforeAck: true,
    refusedPartialAck: true,
    acceptedFullAck: true,
    radioStatesAfterSwap: [false, true],
  }, `${engineLabel}: radio group refusal, partial ack refusal, and full ack swap`);

  assert.deepEqual(log.selectFlow, {
    singleRefused: true,
    singleAccepted: true,
    singleValueAfterSwap: 'b',
    multiRefused: true,
    multiPartialRefused: true,
    multiAccepted: true,
    multiSelectedAfterSwap: [true, true, true],
  }, `${engineLabel}: single & multiple select handoff`);

  assert.deepEqual(log.fileFlow, {
    refusedWithFile: true,
    acceptedAfterClear: true,
  }, `${engineLabel}: file input handoff refusal & clear recovery`);
}

/* ==========================================================================
 * Suite 1: Headless Chromium 159 (Blink + CDP)
 * ========================================================================== */
describe('[real headless Chromium 159 + CDP] non-text input handoff E2E', () => {
  const chromiumBin = findChromiumBinary();
  const requireBrowser = process.env.LAKEPORT_REQUIRE_BROWSER === '1';
  let harness;
  let browser;
  let userDataDir;

  before(async () => {
    if (!chromiumBin) return;
    harness = await createHarnessServer();
    const tmpRoot = getDiskBackedTempRoot();
    userDataDir = mkdtempSync(join(tmpRoot, 'chromium-nontext-'));
    browser = await launchChromium(chromiumBin, userDataDir, tmpRoot);
  });

  after(async () => {
    if (browser) await browser.close();
    if (harness) {
      harness.server.closeAllConnections?.();
      await new Promise((r) => harness.server.close(r));
    }
    if (userDataDir) rmSync(userDataDir, { recursive: true, force: true, maxRetries: 8, retryDelay: 100 });
  });

  function guardBrowser(t) {
    if (!chromiumBin) {
      if (requireBrowser) assert.fail('LAKEPORT_REQUIRE_BROWSER=1 but no Chromium binary found');
      t.skip('no Chromium binary found');
      return false;
    }
    return true;
  }

  test('all 18 native non-text input handoff cases pass in real Chromium DOM', async (t) => {
    if (!guardBrowser(t)) return;
    await browser.withPage(harness.baseUrl, async ({ evalJson, pageErrors }) => {
      await evalJson(WAIT_HARNESS_READY);
      const res = await evalJson('window.__runAllFixtureCases()');
      assert.equal(pageErrors.length, 0, `unexpected Chromium page errors: ${pageErrors.join('; ')}`);
      assert.equal(res.cases.length, 18, 'expected 18 native browser handoff cases');
      const failures = res.cases.filter((c) => !c.ok);
      assert.deepEqual(failures, [], `Chromium fixture failures: ${JSON.stringify(failures)}`);
      assert.equal(res.ok, true);
    });
  });

  test('real Chromium keyboard automation reproduces number badInput refusal and Backspace recovery', async (t) => {
    if (!guardBrowser(t)) return;
    await browser.withPage(harness.baseUrl, async ({ cdp, sessionId, evalJson, pageErrors }) => {
      await evalJson(WAIT_HARNESS_READY);
      const init = await evalJson('window.__setupBadInputControl()');
      assert.equal(init.focused, true);
      assert.equal(init.badInput, false);

      // Type '-' into focused <input type="number"> via real CDP keyboard dispatch
      await cdp.send('Input.dispatchKeyEvent', { type: 'keyDown', key: '-', text: '-', unmodifiedText: '-' }, sessionId);
      await cdp.send('Input.dispatchKeyEvent', { type: 'keyUp', key: '-' }, sessionId);

      const afterMinus = await evalJson('window.__observeBadInput(false)');
      assert.equal(afterMinus.value, '', 'public value remains empty on incomplete "-"');
      assert.equal(afterMinus.badInput, true, 'native validity.badInput is true');
      assert.equal(afterMinus.hasUnmigrated, true, 'badInput refuses handoff');

      const afterEmptyCommit = await evalJson('window.__observeBadInput(true)');
      assert.equal(afterEmptyCommit.badInput, true);
      assert.equal(afterEmptyCommit.hasUnmigrated, true, 'empty commit cannot clear badInput refusal');

      // Backspace clears incomplete edit
      await cdp.send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Backspace', code: 'Backspace', windowsVirtualKeyCode: 8 }, sessionId);
      await cdp.send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Backspace', code: 'Backspace', windowsVirtualKeyCode: 8 }, sessionId);

      const afterBackspace = await evalJson('window.__observeBadInput(false)');
      assert.equal(afterBackspace.value, '');
      assert.equal(afterBackspace.badInput, false);
      assert.equal(afterBackspace.hasUnmigrated, false, 'clearing badInput restores clean handoff');
      assert.equal(pageErrors.length, 0);
    });
  });

  test('HMR handoff gating, refusal, and post-commit swap succeed in real Chromium DOM', async (t) => {
    if (!guardBrowser(t)) return;
    await browser.withPage(harness.baseUrl, async ({ evalJson, pageErrors }) => {
      await evalJson(WAIT_HARNESS_READY);
      const res = await evalJson('window.__runHmrHandoffProtocol()');
      assert.equal(pageErrors.length, 0);
      assertHmrProtocolResult(res, 'Chromium');
    });
  });
});

/* ==========================================================================
 * Suite 2: Headless Firefox 159 (Gecko + WebDriver BiDi)
 * ========================================================================== */
describe('[real headless Firefox 159 + WebDriver BiDi] non-text input handoff E2E', () => {
  const firefoxBin = findFirefoxBinary();
  const requireBrowser = process.env.LAKEPORT_REQUIRE_BROWSER === '1' || process.env.LAKEPORT_REQUIRE_FIREFOX === '1';
  let harness;
  let browser;
  let profileDir;

  before(async () => {
    if (!firefoxBin) return;
    harness = await createHarnessServer();
    const tmpRoot = getDiskBackedTempRoot();
    profileDir = mkdtempSync(join(tmpRoot, 'firefox-nontext-'));
    browser = await launchFirefox(firefoxBin, profileDir, tmpRoot);
  });

  after(async () => {
    if (browser) await browser.close();
    if (harness) {
      harness.server.closeAllConnections?.();
      await new Promise((r) => harness.server.close(r));
    }
    if (profileDir) rmSync(profileDir, { recursive: true, force: true, maxRetries: 8, retryDelay: 100 });
  });

  function guardBrowser(t) {
    if (!firefoxBin) {
      if (requireBrowser) assert.fail('LAKEPORT_REQUIRE_BROWSER=1 but no Firefox binary found');
      t.skip('no Firefox binary found');
      return false;
    }
    return true;
  }

  test('all 18 native non-text input handoff cases pass in real Firefox (Gecko) DOM', async (t) => {
    if (!guardBrowser(t)) return;
    await browser.withPage(harness.baseUrl, async ({ evalJson, errors }) => {
      await evalJson(WAIT_HARNESS_READY);
      const res = await evalJson('window.__runAllFixtureCases()');
      assert.equal(errors.length, 0, `unexpected Firefox console errors: ${errors.join('; ')}`);
      assert.equal(res.cases.length, 18, 'expected 18 native browser handoff cases');
      const failures = res.cases.filter((c) => !c.ok);
      assert.deepEqual(failures, [], `Firefox fixture failures: ${JSON.stringify(failures)}`);
      assert.equal(res.ok, true);
    });
  });

  test('real Firefox keyboard automation reproduces number badInput refusal and Backspace recovery', async (t) => {
    if (!guardBrowser(t)) return;
    await browser.withPage(harness.baseUrl, async ({ bidi, context, evalJson, errors }) => {
      await evalJson(WAIT_HARNESS_READY);
      const init = await evalJson('window.__setupBadInputControl()');
      assert.equal(init.focused, true);
      assert.equal(init.badInput, false);

      // Type '-' into focused <input type="number"> via real WebDriver BiDi keyboard action
      await bidi.send('input.performActions', {
        context,
        actions: [{
          type: 'key',
          id: 'kbd',
          actions: [
            { type: 'keyDown', value: '-' },
            { type: 'keyUp', value: '-' },
          ],
        }],
      });

      const afterMinus = await evalJson('window.__observeBadInput(false)');
      assert.equal(afterMinus.value, '', 'Firefox public value remains empty on incomplete "-"');
      assert.equal(afterMinus.badInput, true, 'Firefox native validity.badInput is true');
      assert.equal(afterMinus.hasUnmigrated, true, 'Firefox badInput refuses handoff');

      const afterEmptyCommit = await evalJson('window.__observeBadInput(true)');
      assert.equal(afterEmptyCommit.badInput, true);
      assert.equal(afterEmptyCommit.hasUnmigrated, true, 'Firefox empty commit cannot clear badInput refusal');

      // Backspace (\uE003 in WebDriver) clears incomplete edit
      await bidi.send('input.performActions', {
        context,
        actions: [{
          type: 'key',
          id: 'kbd',
          actions: [
            { type: 'keyDown', value: '\uE003' },
            { type: 'keyUp', value: '\uE003' },
          ],
        }],
      });

      const afterBackspace = await evalJson('window.__observeBadInput(false)');
      assert.equal(afterBackspace.value, '');
      assert.equal(afterBackspace.badInput, false);
      assert.equal(afterBackspace.hasUnmigrated, false, 'Firefox clearing badInput restores clean handoff');
      assert.equal(errors.length, 0);
    });
  });

  test('HMR handoff gating, refusal, and post-commit swap succeed in real Firefox (Gecko) DOM', async (t) => {
    if (!guardBrowser(t)) return;
    await browser.withPage(harness.baseUrl, async ({ evalJson, errors }) => {
      await evalJson(WAIT_HARNESS_READY);
      const res = await evalJson('window.__runHmrHandoffProtocol()');
      assert.equal(errors.length, 0);
      assertHmrProtocolResult(res, 'Firefox');
    });
  });
});

/* ==========================================================================
 * Suite 3: Bonus Wave 2 site/dist/web real Chromium 159 E2E verification
 * ========================================================================== */
describe('[real headless Chromium 159 + Wave 2 site/dist/web] pre/post-hydration routing & title sync E2E', () => {
  const chromiumBin = findChromiumBinary();
  const siteDistDir = findSiteDistWeb();
  const requireBrowser = process.env.LAKEPORT_REQUIRE_BROWSER === '1';
  let liveSite;
  let blockedSite;
  let browser;
  let userDataDir;

  before(async () => {
    if (!chromiumBin || !siteDistDir) return;
    liveSite = await createStaticSiteServer(siteDistDir, { blockWasm: false });
    blockedSite = await createStaticSiteServer(siteDistDir, { blockWasm: true });
    const tmpRoot = getDiskBackedTempRoot();
    userDataDir = mkdtempSync(join(tmpRoot, 'chromium-site-e2e-'));
    browser = await launchChromium(chromiumBin, userDataDir, tmpRoot);
  });

  after(async () => {
    if (browser) await browser.close();
    for (const s of [liveSite, blockedSite]) {
      if (s) {
        s.server.closeAllConnections?.();
        await new Promise((r) => s.server.close(r));
      }
    }
    if (userDataDir) rmSync(userDataDir, { recursive: true, force: true, maxRetries: 8, retryDelay: 100 });
  });

  function guardSite(t) {
    if (!chromiumBin) {
      if (requireBrowser) assert.fail('LAKEPORT_REQUIRE_BROWSER=1 but no Chromium binary found');
      t.skip('no Chromium binary found');
      return false;
    }
    if (!siteDistDir) {
      t.skip('no built site/dist/web directory found');
      return false;
    }
    return true;
  }

  test('pre-hydration native <a> click navigates across SSG routes without JS/Wasm', async (t) => {
    if (!guardSite(t)) return;
    await browser.withPage(blockedSite.baseUrl + '/', async ({ cdp, sessionId, evalJson }) => {
      const beforeState = await evalJson(`({
        pathname: location.pathname,
        title: document.title,
        ssgRoute: document.getElementById('lakeport-root')?.getAttribute('data-lp-ssg-route'),
        hydrated: document.getElementById('lakeport-root')?.getAttribute('data-lp-hydrated'),
        hasDocsLink: Boolean(document.querySelector('a[href="/docs"]')),
      })`);
      assert.equal(beforeState.pathname, '/');
      assert.equal(beforeState.title, 'Lakeport | Apps your agents can prove');
      assert.equal(beforeState.ssgRoute, '/');
      assert.equal(beforeState.hydrated, null, 'must remain unhydrated when Wasm is blocked');
      assert.equal(beforeState.hasDocsLink, true);

      const navDone = new Promise((resolveNav) => {
        const unsub = cdp.onEvent((msg) => {
          if (msg.sessionId === sessionId && msg.method === 'Page.loadEventFired') {
            unsub();
            resolveNav();
          }
        });
      });
      await evalJson(`(() => { document.querySelector('a[href="/docs"]').click(); return true; })()`);
      await navDone;

      const afterState = await evalJson(`({
        pathname: location.pathname,
        title: document.title,
        ssgRoute: document.getElementById('lakeport-root')?.getAttribute('data-lp-ssg-route'),
      })`);
      assert.equal(afterState.pathname, '/docs');
      assert.equal(afterState.title, 'Documentation Manual | Lakeport Docs');
      assert.equal(afterState.ssgRoute, '/docs');
    });
  });

  test('post-hydration SPA routing, modifier-click preservation, back/forward history, and document.title sync', async (t) => {
    if (!guardSite(t)) return;
    await browser.withPage(liveSite.baseUrl + '/', async ({ evalJson, pageErrors }) => {
      // Wait for real Wasm hydration to complete
      const hydrated = await evalJson(`new Promise((resolve, reject) => {
        const deadline = Date.now() + 20000;
        const poll = () => {
          const root = document.getElementById('lakeport-root');
          if (root?.hasAttribute('data-lp-hydrated')) {
            return resolve({
              hydratedRoute: root.getAttribute('data-lp-hydrated'),
              title: document.title,
              pathname: location.pathname,
            });
          }
          if (Date.now() > deadline) return reject(new Error('Timed out waiting for site hydration'));
          setTimeout(poll, 25);
        };
        poll();
      })`);
      assert.equal(hydrated.hydratedRoute, '/');
      assert.equal(hydrated.title, 'Lakeport | Apps your agents can prove');

      // Mark document instance so any accidental full page reload is caught immediately
      await evalJson(`(() => { window.__spaDocToken = 'alive-v1'; return true; })()`);

      // 1. Unmodified click on /why-lean performs SPA navigation + updates document.title
      await evalJson(`(() => {
        const link = document.querySelector('a[href="/why-lean"]');
        if (!link) throw new Error('missing /why-lean link');
        link.click();
        return true;
      })()`);
      const onWhyLean = await evalJson(`new Promise((resolve, reject) => {
        const deadline = Date.now() + 5000;
        const poll = () => {
          if (location.pathname === '/why-lean' && document.title === 'Why Lean? | Lakeport') {
            return resolve({ pathname: location.pathname, title: document.title, token: window.__spaDocToken });
          }
          if (Date.now() > deadline) return reject(new Error('Timed out navigating to /why-lean: ' + location.pathname + ' / ' + document.title));
          setTimeout(poll, 15);
        };
        poll();
      })`);
      assert.equal(onWhyLean.token, 'alive-v1', 'SPA route change must not reload document');
      assert.equal(onWhyLean.pathname, '/why-lean');
      assert.equal(onWhyLean.title, 'Why Lean? | Lakeport');

      // 2. Unmodified click on /docs performs SPA navigation + updates document.title
      await evalJson(`(() => {
        const link = document.querySelector('a[href="/docs"]');
        if (!link) throw new Error('missing /docs link');
        link.click();
        return true;
      })()`);
      const onDocs = await evalJson(`new Promise((resolve, reject) => {
        const deadline = Date.now() + 5000;
        const poll = () => {
          if (location.pathname === '/docs' && document.title === 'Documentation Manual | Lakeport Docs') {
            return resolve({ pathname: location.pathname, title: document.title, token: window.__spaDocToken });
          }
          if (Date.now() > deadline) return reject(new Error('Timed out navigating to /docs: ' + location.pathname + ' / ' + document.title));
          setTimeout(poll, 15);
        };
        poll();
      })`);
      assert.equal(onDocs.token, 'alive-v1');
      assert.equal(onDocs.title, 'Documentation Manual | Lakeport Docs');

      // 3. Modifier-click (Ctrl+click / Meta+click) must NOT be intercepted by SPA router
      const modClick = await evalJson(`(() => {
        const link = document.querySelector('a[href="/showcase"]');
        if (!link) throw new Error('missing /showcase link');
        let spaPreventedCtrl = null;
        let spaPreventedMeta = null;
        // Observe whether Lakeport's click listener called preventDefault(), then prevent default in bubble on window
        // so headless browser does not open an extra background tab.
        const stopNav = (ev) => { ev.preventDefault(); };
        window.addEventListener('click', stopNav);
        try {
          const evCtrl = new MouseEvent('click', { bubbles: true, cancelable: true, button: 0, ctrlKey: true });
          link.addEventListener('click', (e) => { spaPreventedCtrl = e.defaultPrevented; }, { once: true });
          link.dispatchEvent(evCtrl);

          const evMeta = new MouseEvent('click', { bubbles: true, cancelable: true, button: 0, metaKey: true });
          link.addEventListener('click', (e) => { spaPreventedMeta = e.defaultPrevented; }, { once: true });
          link.dispatchEvent(evMeta);
        } finally {
          window.removeEventListener('click', stopNav);
        }
        return {
          spaPreventedCtrl,
          spaPreventedMeta,
          pathnameAfter: location.pathname,
          titleAfter: document.title,
        };
      })()`);
      assert.equal(modClick.spaPreventedCtrl, false, 'Ctrl+click must not be prevented by SPA link handler');
      assert.equal(modClick.spaPreventedMeta, false, 'Meta+click must not be prevented by SPA link handler');
      assert.equal(modClick.pathnameAfter, '/docs', 'modifier-click must not mutate current route');

      // 4. Back & forward history navigation synchronizes route and document.title
      await evalJson('(() => { history.back(); return true; })()');
      const afterBack = await evalJson(`new Promise((resolve, reject) => {
        const deadline = Date.now() + 5000;
        const poll = () => {
          if (location.pathname === '/why-lean' && document.title === 'Why Lean? | Lakeport') {
            return resolve({ pathname: location.pathname, title: document.title, token: window.__spaDocToken });
          }
          if (Date.now() > deadline) return reject(new Error('Timed out on history.back(): ' + location.pathname + ' / ' + document.title));
          setTimeout(poll, 15);
        };
        poll();
      })`);
      assert.equal(afterBack.token, 'alive-v1');
      assert.equal(afterBack.pathname, '/why-lean');
      assert.equal(afterBack.title, 'Why Lean? | Lakeport');

      await evalJson('(() => { history.forward(); return true; })()');
      const afterForward = await evalJson(`new Promise((resolve, reject) => {
        const deadline = Date.now() + 5000;
        const poll = () => {
          if (location.pathname === '/docs' && document.title === 'Documentation Manual | Lakeport Docs') {
            return resolve({ pathname: location.pathname, title: document.title, token: window.__spaDocToken });
          }
          if (Date.now() > deadline) return reject(new Error('Timed out on history.forward(): ' + location.pathname + ' / ' + document.title));
          setTimeout(poll, 15);
        };
        poll();
      })`);
      assert.equal(afterForward.token, 'alive-v1');
      assert.equal(afterForward.pathname, '/docs');
      assert.equal(afterForward.title, 'Documentation Manual | Lakeport Docs');
      assert.equal(pageErrors.length, 0, `unexpected Chromium page errors: ${pageErrors.join('; ')}`);
    });
  });
});
