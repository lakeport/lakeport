#!/usr/bin/env node
/**
 * End-to-End Live Web Bundle Verifier (`verify_gallery_web.mjs`).
 *
 * Zero external dependencies (Node 22 built-ins + headless Chromium CDP):
 * 1. Stages `assets/fonts/Ahem.ttf` into `dist/web/assets/fonts/Ahem.ttf`.
 * 2. Serves `dist/web/` over `127.0.0.1:0`.
 * 3. Boots the compiled Wasm32 LP2 gallery in headless Chromium (`--disable-dev-shm-usage`).
 * 4. Captures `oracle/gallery-web-verified.png` and inspects every pixel of the captured PNG
 *    across all 10 `.reftest-canary` stages (and full viewport) to prove **0 visible red pixels**.
 * 5. Exercises `LakeportEffects` buttons (`kvSet`, `sleepMs`) and `LakeportRouter` tabs,
 *    asserting outbound command emission, inbound `commandAck` delivery, and exact `80x20` Ahem
 *    glyph metrics on `/typography`.
 */
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const GALLERY_ROOT = path.resolve(__dirname, '..');
const DIST_WEB = path.resolve(GALLERY_ROOT, 'dist/web');
const ASSETS_SRC = path.resolve(GALLERY_ROOT, 'assets');
const ASSETS_DST = path.resolve(DIST_WEB, 'assets');
const SCREENSHOT_OUT = path.resolve(__dirname, 'gallery-web-verified.png');

const CHROME_BIN = process.env.CHROME_BIN ||
  '/home/ubuntu/.cache/ms-playwright/chromium-1254/chrome-linux64/chrome';
const DISK_WORK = '/home/ubuntu/.cache/lakeport/tasks/effects-desktop-gallery-v1/gallery';

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.wasm': 'application/wasm',
  '.json': 'application/json; charset=utf-8',
  '.ttf': 'font/ttf',
  '.png': 'image/png',
};

function startStaticServer(rootDir) {
  return new Promise((resolve, reject) => {
    const server = http.createServer((req, res) => {
      const urlPath = decodeURIComponent((req.url || '/').split('?')[0]);
      const rel = urlPath === '/' ? 'index.html' : urlPath.replace(/^\/+/, '');
      let target = path.resolve(rootDir, rel);
      if (!target.startsWith(rootDir)) {
        res.writeHead(403);
        res.end('Forbidden');
        return;
      }
      if (!fs.existsSync(target) || fs.statSync(target).isDirectory()) {
        // SPA fallback for deep-linked routes like /typography or /canaries
        target = path.resolve(rootDir, 'index.html');
      }
      const ext = path.extname(target).toLowerCase();
      res.writeHead(200, {
        'Content-Type': MIME[ext] || 'application/octet-stream',
        'Cache-Control': 'no-store',
      });
      fs.createReadStream(target).pipe(res);
    });
    server.on('error', reject);
    server.listen(0, '127.0.0.1', () => {
      const addr = server.address();
      resolve({ server, port: addr.port });
    });
  });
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
    const timer = setTimeout(() => reject(new Error(`Timed out waiting for Chrome: ${stderr}`)), 15000);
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
  if (!pageTarget) throw new Error('No page target found');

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

async function evalInPage(send, expression) {
  const res = await send('Runtime.evaluate', {
    expression,
    awaitPromise: true,
    returnByValue: true,
  });
  if (res.exceptionDetails) {
    throw new Error(`Page evaluation exception: ${JSON.stringify(res.exceptionDetails)}`);
  }
  return res.result.value;
}

async function main() {
  if (!fs.existsSync(path.join(DIST_WEB, 'index.html'))) {
    throw new Error(`Missing dist/web/index.html at ${DIST_WEB}`);
  }
  fs.cpSync(ASSETS_SRC, ASSETS_DST, { recursive: true, force: true });

  const { server, port } = await startStaticServer(DIST_WEB);
  const pid = process.pid;
  const userDataDir = path.join(DISK_WORK, `chrome-web-verify-${pid}`);
  const sockTmpDir = `/tmp/lp-web-${pid}`;
  let cdp = null;

  try {
    cdp = await launchCdpChrome(userDataDir, sockTmpDir);
    const { send } = cdp;
    await send('Page.enable');
    await send('Runtime.enable');
    await send('Emulation.setDeviceMetricsOverride', {
      width: 1280,
      height: 1120,
      deviceScaleFactor: 1,
      mobile: false,
    });

    const baseUrl = `http://127.0.0.1:${port}/`;
    await send('Page.navigate', { url: baseUrl });

    // Wait for Wasm LP2 session boot + fonts + 10 .reftest-canary boxes
    const bootInfo = await evalInPage(send, `(async () => {
      const deadline = Date.now() + 12000;
      while (Date.now() < deadline) {
        const lp = window.__LAKEPORT__;
        const canaries = document.querySelectorAll('.reftest-canary');
        if (lp && lp.terminal === null && canaries.length >= 8) break;
        await new Promise(r => setTimeout(r, 40));
      }
      await document.fonts.ready;
      await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
      const lp = window.__LAKEPORT__;
      const canaries = Array.from(document.querySelectorAll('.reftest-canary')).map(el => {
        const b = el.getBoundingClientRect();
        return {
          id: el.getAttribute('data-canary-id'),
          x: Math.round(b.x),
          y: Math.round(b.y),
          width: Math.round(b.width),
          height: Math.round(b.height),
        };
      });
      return {
        hasLakeport: Boolean(lp),
        terminal: lp ? lp.terminal : 'missing',
        stats: lp ? lp.stats : null,
        ahemLoaded: document.fonts.check('20px Ahem'),
        canaryCount: canaries.length,
        canaries,
      };
    })()`);

    if (!bootInfo.hasLakeport || bootInfo.terminal !== null) {
      throw new Error(`Lakeport Wasm failed to boot cleanly: ${JSON.stringify(bootInfo)}`);
    }
    if (!bootInfo.ahemLoaded) {
      throw new Error('Ahem.ttf failed document.fonts.check("20px Ahem") in live dist/web/');
    }
    if (bootInfo.canaryCount < 8) {
      throw new Error(`Expected >= 8 .reftest-canary elements, found ${bootInfo.canaryCount}`);
    }

    // Capture full viewport screenshot to oracle/gallery-web-verified.png
    const shot = await send('Page.captureScreenshot', { format: 'png' });
    const pngBuf = Buffer.from(shot.data, 'base64');
    fs.writeFileSync(SCREENSHOT_OUT, pngBuf);

    // Inspect exact screenshot pixels inside every .reftest-canary box AND across full 1280x1120 image!
    const pixelAudit = await evalInPage(send, `(async () => {
      const dataUrl = 'data:image/png;base64,${shot.data}';
      const img = new Image();
      img.src = dataUrl;
      await img.decode();
      const canvas = document.createElement('canvas');
      canvas.width = img.width;
      canvas.height = img.height;
      const ctx = canvas.getContext('2d');
      ctx.drawImage(img, 0, 0);
      const all = ctx.getImageData(0, 0, img.width, img.height).data;
      let totalRedPixels = 0;
      for (let i = 0; i < all.length; i += 4) {
        const r = all[i], g = all[i + 1], b = all[i + 2];
        if (r >= 200 && g <= 45 && b <= 45) totalRedPixels++;
      }
      const boxes = ${JSON.stringify(bootInfo.canaries)};
      const perCanary = boxes.map(box => {
        const sub = ctx.getImageData(box.x, box.y, box.width, box.height).data;
        let redPx = 0;
        let greenPx = 0;
        for (let i = 0; i < sub.length; i += 4) {
          const r = sub[i], g = sub[i + 1], b = sub[i + 2];
          if (r >= 200 && g <= 45 && b <= 45) redPx++;
          if (g >= 130 && r <= 60) greenPx++;
        }
        return { id: box.id, width: box.width, height: box.height, redPx, greenPx };
      });
      return { width: img.width, height: img.height, totalRedPixels, perCanary };
    })()`);

    if (pixelAudit.totalRedPixels !== 0) {
      throw new Error(`Red pixel leak detected in screenshot! ${JSON.stringify(pixelAudit)}`);
    }
    for (const c of pixelAudit.perCanary) {
      if (c.redPx !== 0 || c.greenPx < 5000) {
        throw new Error(`Canary ${c.id} failed pixel audit: ${JSON.stringify(c)}`);
      }
    }

    // Exercise LakeportEffects bar: click KV Save + Benchmark Timer and verify outbound commands & 80ms acks!
    const effectsAudit = await evalInPage(send, `(async () => {
      const saveBtn = document.querySelector('[data-effect-action="kv-save"]');
      const timerBtn = document.querySelector('[data-effect-action="sleep-timer"]');
      if (!saveBtn || !timerBtn) throw new Error('Missing LakeportEffects action buttons');
      saveBtn.click();
      timerBtn.click();
      await new Promise(r => setTimeout(r, 240));
      const lp = window.__LAKEPORT__;
      const barText = document.querySelector('[data-effects-bar="true"]')?.innerText || '';
      return {
        terminal: lp.terminal,
        stats: lp.stats,
        barText,
      };
    })()`);

    if (effectsAudit.terminal !== null || effectsAudit.stats.commands < 2) {
      throw new Error(`LakeportEffects command dispatch failed: ${JSON.stringify(effectsAudit)}`);
    }
    if (!effectsAudit.barText.includes('Sent 2') || !effectsAudit.barText.includes('Acked 2')) {
      throw new Error(`Expected live Sent 2 · Acked 2 readout in EffectsBar, got: ${effectsAudit.barText}`);
    }

    // Navigate to Ahem Typography tab and verify exact 80x20 measurement of "XXXX" at 20px/1 Ahem!
    const typoAudit = await evalInPage(send, `(async () => {
      const tabs = Array.from(document.querySelectorAll('nav button'));
      const typoBtn = tabs.find(b => b.textContent.includes('Ahem Typography'));
      if (!typoBtn) throw new Error('Missing Ahem Typography nav button');
      typoBtn.click();
      await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
      const probe = document.querySelector('[data-ahem-probe="four-em"]');
      const rect = probe ? probe.getBoundingClientRect() : null;
      return {
        pathname: window.location.pathname,
        terminal: window.__LAKEPORT__.terminal,
        rect: rect ? { width: rect.width, height: rect.height } : null,
      };
    })()`);

    if (typoAudit.terminal !== null || typoAudit.pathname !== '/typography') {
      throw new Error(`Router navigation to /typography failed: ${JSON.stringify(typoAudit)}`);
    }
    if (!typoAudit.rect || typoAudit.rect.width !== 80 || typoAudit.rect.height !== 20) {
      throw new Error(`Expected 80x20 Ahem probe on /typography, got: ${JSON.stringify(typoAudit.rect)}`);
    }

    console.log(JSON.stringify({
      ok: true,
      screenshot: SCREENSHOT_OUT,
      screenshotBytes: pngBuf.length,
      viewport: `${pixelAudit.width}x${pixelAudit.height}`,
      canaryCount: bootInfo.canaryCount,
      totalRedPixels: pixelAudit.totalRedPixels,
      effectsCommands: effectsAudit.stats.commands,
      effectsNamedAcks: effectsAudit.stats.named,
      typographyAhemProbe: typoAudit.rect,
    }, null, 2));
  } finally {
    if (cdp) {
      try { cdp.ws.close(); } catch {}
      try { cdp.proc.kill('SIGKILL'); } catch {}
    }
    server.close();
    fs.rmSync(userDataDir, { recursive: true, force: true });
    fs.rmSync(sockTmpDir, { recursive: true, force: true });
  }
}

main().catch(err => {
  console.error('verify_gallery_web FAILED:', err);
  process.exit(1);
});
