#!/usr/bin/env node
/**
 * Zero-dependency Chromium CDP Layout & Cascade Oracle (`chromium_oracle.mjs`).
 *
 * - Spawns local headless Chromium with `--remote-debugging-port=0` and disk-only user-data-dir
 *   (`--disable-dev-shm-usage`, zero `/dev/shm` writes).
 * - Drives raw Chrome DevTools Protocol over Node 22 built-in `WebSocket`.
 * - Loads `assets/fonts/Ahem.ttf` via `@font-face` (`await document.fonts.ready`) and asserts
 *   `"XXXX"` at `20px/1 Ahem` measures exact `80x20`.
 * - Applies `Emulation.setDeviceMetricsOverride`, `Emulation.setEmulatedMedia`, and
 *   `CSS.forcePseudoState` when `pseudo` bits are specified on a node.
 * - Measures every node (`getBoundingClientRect()`, `::before`/`::after` computed boxes, and
 *   computed `backgroundColor`, `color`, `zIndex`).
 * - Verifies all `reftestPairs` (`subject` vs `reference`) have exact `0.0px` delta in Chromium.
 * - Lowers `data-lp-svg="minX minY w h"` nodes to real inline `<svg viewBox>` elements so SVG boxes
 *   are measured as SVG, applies per-node `scrollTop` / `scrollLeft` after first layout (fails if the
 *   engine cannot apply the exact offset), and fails if any CSS animation is unfinished at measure time.
 * - Records `suiteSha256`, `boxCount`, Chromium version and per-pair reftest results in the output so the
 *   comparator can bind results to the exact suite revision measured.
 */
import fs from 'node:fs';
import path from 'node:path';
import { spawn } from 'node:child_process';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

const CHROME_BIN = process.env.CHROME_BIN ||
  '/home/ubuntu/.cache/ms-playwright/chromium-1254/chrome-linux64/chrome';
const DEFAULT_CASES = path.resolve(__dirname, 'cases.json');
const DEFAULT_AHEM = path.resolve(__dirname, '../assets/fonts/Ahem.ttf');
const DEFAULT_OUT = path.resolve(__dirname, 'chromium-results.json');
// Disk-backed scratch (never /dev/shm). Override with LP_ORACLE_WORK; defaults to TMPDIR when set.
const DISK_WORK = process.env.LP_ORACLE_WORK || process.env.TMPDIR ||
  '/home/ubuntu/.cache/lakeport/tasks/effects-desktop-gallery-v1/gallery';
if (DISK_WORK.startsWith('/dev/shm')) throw new Error('Refusing to use /dev/shm for oracle scratch');

function parseArgs(argv) {
  const opts = { cases: DEFAULT_CASES, ahem: DEFAULT_AHEM, out: DEFAULT_OUT };
  for (let i = 2; i < argv.length; i++) {
    if (argv[i] === '--cases' && argv[i + 1]) opts.cases = path.resolve(argv[++i]);
    else if (argv[i] === '--ahem' && argv[i + 1]) opts.ahem = path.resolve(argv[++i]);
    else if (argv[i] === '--out' && argv[i + 1]) opts.out = path.resolve(argv[++i]);
  }
  return opts;
}

function roundMilli(n) {
  const r = Math.round(n * 1000) / 1000;
  return Object.is(r, -0) ? 0 : r;
}

function findNode(node, id) {
  if (!node) return null;
  if (node.id === id) return node;
  for (const ch of node.children || []) {
    const f = findNode(ch, id);
    if (f) return f;
  }
  return null;
}

function collectPseudoNodes(node, out = []) {
  const cdpSupported = new Set(['active', 'focus', 'focus-within', 'focus-visible', 'hover', 'target', 'visited']);
  const forced = (node.pseudo || []).filter(p => cdpSupported.has(p));
  if (forced.length > 0) {
    out.push({ id: node.id, forced });
  }
  for (const child of node.children || []) {
    collectPseudoNodes(child, out);
  }
  return out;
}

async function launchCdpChrome(userDataDir, sockTmpDir) {
  fs.rmSync(userDataDir, { recursive: true, force: true });
  fs.mkdirSync(userDataDir, { recursive: true });
  fs.rmSync(sockTmpDir, { recursive: true, force: true });
  fs.mkdirSync(sockTmpDir, { recursive: true });

  const env = { ...process.env, TMPDIR: sockTmpDir, TEMP: sockTmpDir, TMP: sockTmpDir };
  delete env.LEAN_SYSROOT;
  delete env.LD_PRELOAD;
  delete env.LD_AUDIT;

  const proc = spawn(CHROME_BIN, [
    '--headless=new',
    '--no-sandbox',
    '--disable-gpu',
    '--disable-dev-shm-usage',
    '--hide-scrollbars',
    '--font-render-hinting=none',
    '--disable-font-subpixel-positioning',
    '--remote-debugging-port=0',
    `--user-data-dir=${userDataDir}`,
    'about:blank',
  ], { stdio: ['ignore', 'pipe', 'pipe'], env });

  const browserWsUrl = await new Promise((resolve, reject) => {
    let stderr = '';
    const timer = setTimeout(() => reject(new Error(`Timed out waiting for Chrome DevTools: ${stderr}`)), 15000);
    proc.stderr.on('data', chunk => {
      stderr += chunk.toString();
      const m = stderr.match(/DevTools listening on (ws:\/\/127\.0\.0\.1:\d+\/[^\s]+)/);
      if (m) {
        clearTimeout(timer);
        resolve(m[1]);
      }
    });
    proc.on('exit', code => {
      clearTimeout(timer);
      reject(new Error(`Chrome exited early (${code}): ${stderr}`));
    });
  });

  const port = new URL(browserWsUrl).port;
  const targets = await fetch(`http://127.0.0.1:${port}/json/list`).then(r => r.json());
  const pageTarget = targets.find(t => t.type === 'page');
  if (!pageTarget) throw new Error('No page target found in Chromium');

  const ws = new WebSocket(pageTarget.webSocketDebuggerUrl);
  await new Promise((res, rej) => {
    ws.onopen = res;
    ws.onerror = err => rej(err);
  });

  let nextId = 0;
  const pending = new Map();
  ws.onmessage = ev => {
    const msg = JSON.parse(ev.data);
    if (msg.id && pending.has(msg.id)) {
      const { res, rej } = pending.get(msg.id);
      pending.delete(msg.id);
      if (msg.error) rej(new Error(`CDP ${msg.error.code}: ${msg.error.message}`));
      else res(msg.result);
    }
  };

  const send = (method, params = {}) =>
    new Promise((res, rej) => {
      const id = ++nextId;
      pending.set(id, { res, rej });
      ws.send(JSON.stringify({ id, method, params }));
    });

  return { proc, ws, send };
}

async function main() {
  const opts = parseArgs(process.argv);
  const rawCases = JSON.parse(fs.readFileSync(opts.cases, 'utf8'));
  const cases = Array.isArray(rawCases) ? rawCases : rawCases.cases;
  if (!Array.isArray(cases) || cases.length === 0) {
    throw new Error(`No cases found in ${opts.cases}`);
  }
  const ahemBase64 = fs.readFileSync(opts.ahem).toString('base64');

  const pid = process.pid;
  const userDataDir = path.join(DISK_WORK, `chrome-oracle-${pid}`);
  // Chromium singleton sockets need a short path (sun_path limit); /tmp is disk-backed here (not tmpfs).
  const sockTmpDir = process.env.LP_ORACLE_SOCK_DIR || `/tmp/lp-chr-${pid}`;
  if (sockTmpDir.startsWith("/dev/shm")) throw new Error("Refusing to use /dev/shm for Chromium sockets");

  const { proc, ws, send } = await launchCdpChrome(userDataDir, sockTmpDir);
  try {
    await send('Page.enable');
    await send('Runtime.enable');
    await send('DOM.enable');
    await send('CSS.enable');

    const hostHtml = `<!doctype html>
<html>
<head>
<meta charset="utf-8">
<style id="ahem-face">
@font-face {
  font-family: "Ahem";
  src: url("data:font/ttf;base64,${ahemBase64}") format("truetype");
  font-weight: 100 900;
  font-style: normal;
}
</style>
<style id="case-style"></style>
</head>
<body><div id="oracle-mount"></div></body>
</html>`;

    const frameTree = await send('Page.getFrameTree');
    await send('Page.setDocumentContent', {
      frameId: frameTree.frameTree.frame.id,
      html: hostHtml,
    });

    // Install reusable DOM builder & measurer in page context and verify Ahem metrics
    const initEval = await send('Runtime.evaluate', {
      expression: `(async () => {
        const probe = document.createElement('span');
        probe.style.cssText = 'display:inline-block;font:20px/1 Ahem;margin:0;padding:0;border:0;';
        probe.textContent = 'XXXX';
        document.body.appendChild(probe);
        await document.fonts.load('20px Ahem');
        await document.fonts.ready;
        const pr = probe.getBoundingClientRect();
        const ahemLoaded = document.fonts.check('20px Ahem');
        probe.remove();

        window.__mountCase = function(cssText, rootSpec) {
          document.getElementById('case-style').textContent = cssText;
          const mount = document.getElementById('oracle-mount');
          mount.replaceChildren();

          const SVG_NS = 'http://www.w3.org/2000/svg';
          const scrollers = [];
          function build(spec) {
            // Lakeport data-lp-svg="minX minY w h" lowers to a real inline <svg viewBox>.
            const svgViewBox = spec.attrs && spec.attrs['data-lp-svg'];
            const el = svgViewBox
              ? document.createElementNS(SVG_NS, 'svg')
              : document.createElement(spec.tag || 'div');
            if (svgViewBox) el.setAttribute('viewBox', svgViewBox);
            el.setAttribute('data-oracle-id', spec.id);
            if (spec.className) el.setAttribute('class', spec.className);
            if (typeof spec.scrollTop === 'number' || typeof spec.scrollLeft === 'number') {
              scrollers.push({ el, top: spec.scrollTop || 0, left: spec.scrollLeft || 0 });
            }
            if (spec.attrs) {
              for (const [k, v] of Object.entries(spec.attrs)) {
                if (k === 'disabled') {
                  if (v === 'true' || v === '') el.disabled = true;
                } else {
                  el.setAttribute(k, v);
                }
              }
            }
            if (Array.isArray(spec.pseudo) && spec.pseudo.includes('disabled')) {
              el.disabled = true;
            }
            if (spec.vars) {
              for (const [k, v] of Object.entries(spec.vars)) {
                el.style.setProperty(k, v);
              }
            }
            if (spec.text !== null && spec.text !== undefined) {
              if (spec.tag === 'input') {
                el.value = spec.text;
              } else {
                el.textContent = spec.text;
              }
            }
            if (Array.isArray(spec.children)) {
              for (const ch of spec.children) {
                el.appendChild(build(ch));
              }
            }
            return el;
          }

          mount.appendChild(build(rootSpec));
          void document.body.offsetHeight;
          // Apply scroll offsets outermost-first after initial layout (document order).
          const scrollApplied = [];
          for (const s of scrollers) {
            s.el.scrollTop = s.top;
            s.el.scrollLeft = s.left;
            scrollApplied.push({ id: s.el.getAttribute('data-oracle-id'), top: s.el.scrollTop, left: s.el.scrollLeft });
          }
          void document.body.offsetHeight;
          return { scrollApplied };
        };

        window.__caseDiagnostics = function() {
          const anims = document.getAnimations();
          return {
            animations: anims.length,
            unfinishedAnimations: anims.filter(a => a.playState !== 'finished').length,
          };
        };

        window.__measureCase = function() {
          const out = {};
          const els = document.querySelectorAll('[data-oracle-id]');
          for (const el of els) {
            const id = el.getAttribute('data-oracle-id');
            const r = el.getBoundingClientRect();
            const cs = getComputedStyle(el);
            const entry = {
              tag: el.tagName.toLowerCase(),
              x: Math.round(r.left * 1000) / 1000,
              y: Math.round(r.top * 1000) / 1000,
              w: Math.round(r.width * 1000) / 1000,
              h: Math.round(r.height * 1000) / 1000,
              styles: {
                backgroundColor: cs.backgroundColor,
                color: cs.color,
                zIndex: cs.zIndex,
                display: cs.display,
                visibility: cs.visibility,
              },
            };
            for (const pe of ['::before', '::after']) {
              const pcs = getComputedStyle(el, pe);
              if (pcs.content && pcs.content !== 'none' && pcs.content !== 'normal') {
                entry[pe === '::before' ? 'before' : 'after'] = {
                  content: pcs.content,
                  width: pcs.width,
                  height: pcs.height,
                  backgroundColor: pcs.backgroundColor,
                };
              }
            }
            out[id] = entry;
          }
          return out;
        };

        return { loaded: ahemLoaded, width: pr.width, height: pr.height };
      })()`,
      awaitPromise: true,
      returnByValue: true,
    });

    const ahemInfo = initEval.result.value;
    if (!ahemInfo.loaded || ahemInfo.width !== 80 || ahemInfo.height !== 20) {
      throw new Error(`Ahem font check failed: ${JSON.stringify(ahemInfo)}`);
    }

    let curVpKey = '';
    const results = {};
    let reftestPairCount = 0;
    let reftestPassed = 0;
    let maxReftestDelta = 0;
    const reftestFailures = [];
    const reftestPairs = [];
    const scrollFailures = [];
    const animationFailures = [];

    for (const c of cases) {
      const vp = c.viewport || { width: 1280, height: 800, dark: false };
      const vpKey = `${vp.width}x${vp.height}:${vp.dark ? 'dark' : 'light'}`;
      if (vpKey !== curVpKey) {
        await send('Emulation.setDeviceMetricsOverride', {
          width: vp.width,
          height: vp.height,
          deviceScaleFactor: 1,
          mobile: false,
        });
        await send('Emulation.setEmulatedMedia', {
          features: [{ name: 'prefers-color-scheme', value: vp.dark ? 'dark' : 'light' }],
        });
        curVpKey = vpKey;
      }

      const mountRes = await send('Runtime.evaluate', {
        expression: `window.__mountCase(${JSON.stringify(c.css)}, ${JSON.stringify(c.root)})`,
        returnByValue: true,
      });
      const mountInfo = (mountRes.result && mountRes.result.value) || {};
      const scrollMismatch = (mountInfo.scrollApplied || []).filter(sa => {
        const want = findNode(c.root, sa.id);
        return want && ((want.scrollTop || 0) !== sa.top || (want.scrollLeft || 0) !== sa.left);
      });
      if (scrollMismatch.length > 0) {
        scrollFailures.push({ caseId: c.id, scrollMismatch });
      }

      const pseudoNodes = collectPseudoNodes(c.root);
      const forcedNodeIds = [];
      if (pseudoNodes.length > 0) {
        const doc = await send('DOM.getDocument', { depth: 1 });
        for (const pn of pseudoNodes) {
          const q = await send('DOM.querySelector', {
            nodeId: doc.root.nodeId,
            selector: `[data-oracle-id="${pn.id}"]`,
          });
          if (q && q.nodeId) {
            await send('CSS.forcePseudoState', {
              nodeId: q.nodeId,
              forcedPseudoClasses: pn.forced,
            });
            forcedNodeIds.push(q.nodeId);
          }
        }
      }

      const meas = await send('Runtime.evaluate', {
        expression: `window.__measureCase()`,
        returnByValue: true,
      });
      const nodes = meas.result.value;
      const diag = (await send('Runtime.evaluate', {
        expression: `window.__caseDiagnostics()`,
        returnByValue: true,
      })).result.value;
      if (diag.unfinishedAnimations > 0) {
        animationFailures.push({ caseId: c.id, ...diag });
      }

      for (const nid of forcedNodeIds) {
        await send('CSS.forcePseudoState', { nodeId: nid, forcedPseudoClasses: [] });
      }

      if (Array.isArray(c.reftestPairs)) {
        for (const [subjId, refId] of c.reftestPairs) {
          reftestPairCount++;
          const s = nodes[subjId];
          const r = nodes[refId];
          if (!s || !r) {
            reftestFailures.push({ caseId: c.id, subjId, refId, reason: 'missing node' });
            continue;
          }
          const dx = roundMilli(Math.abs(s.x - r.x));
          const dy = roundMilli(Math.abs(s.y - r.y));
          const dw = roundMilli(Math.abs(s.w - r.w));
          const dh = roundMilli(Math.abs(s.h - r.h));
          const dMax = Math.max(dx, dy, dw, dh);
          if (dMax > maxReftestDelta) maxReftestDelta = dMax;
          reftestPairs.push({ caseId: c.id, subject: subjId, reference: refId, status: dMax === 0 ? 'match' : 'mismatch', maxDeltaPx: dMax });
          if (dMax === 0) {
            reftestPassed++;
          } else {
            reftestFailures.push({ caseId: c.id, subjId, refId, subject: s, reference: r, delta: { dx, dy, dw, dh } });
          }
        }
      }

      results[c.id] = {
        viewport: { width: vp.width, height: vp.height, dark: Boolean(vp.dark) },
        ...(mountInfo.scrollApplied && mountInfo.scrollApplied.length ? { scrollApplied: mountInfo.scrollApplied } : {}),
        ...(diag.animations ? { animations: diag } : {}),
        nodes,
      };
    }

    if (scrollFailures.length > 0) {
      throw new Error(`Chromium could not apply requested scroll offsets (${scrollFailures.length}): ${JSON.stringify(scrollFailures.slice(0, 5))}`);
    }
    if (animationFailures.length > 0) {
      throw new Error(`Chromium had unfinished animations at measurement time (${animationFailures.length}): ${JSON.stringify(animationFailures.slice(0, 5))}`);
    }
    if (reftestFailures.length > 0) {
      throw new Error(`Chromium internal reftest failures (${reftestFailures.length}): ${JSON.stringify(reftestFailures.slice(0, 5))}`);
    }

    const output = {
      schema: 'lakeport-layout-oracle/1',
      engine: 'chromium',
      caseCount: cases.length,
      boxCount: Object.values(results).reduce((n, r) => n + Object.keys(r.nodes).length, 0),
      chromeBinary: CHROME_BIN,
      chromeVersion: await send('Browser.getVersion').then(v => v.product).catch(() => 'unknown'),
      suiteSha256: crypto.createHash('sha256').update(fs.readFileSync(opts.cases)).digest('hex'),
      ahemCheck: { loaded: true, xxxx20px: { width: ahemInfo.width, height: ahemInfo.height } },
      reftestSummary: {
        pairCount: reftestPairCount,
        passed: reftestPassed,
        maxDeltaPx: maxReftestDelta,
        pairs: reftestPairs,
      },
      results,
    };

    fs.mkdirSync(path.dirname(opts.out), { recursive: true });
    fs.writeFileSync(opts.out, JSON.stringify(output, null, 2) + '\n');
    console.log(
      `Chromium oracle measured ${cases.length} cases (${reftestPassed}/${reftestPairCount} reftests at ${maxReftestDelta}px max delta) -> ${opts.out}`
    );
  } finally {
    try { ws.close(); } catch {}
    try { proc.kill('SIGKILL'); } catch {}
    fs.rmSync(userDataDir, { recursive: true, force: true });
    fs.rmSync(sockTmpDir, { recursive: true, force: true });
  }
}

main().catch(err => {
  console.error(err);
  process.exit(1);
});
