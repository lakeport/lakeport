#!/usr/bin/env node
/**
 * Self-contained protocol fixture CLI (`PROTOCOL_FIXTURE_NOT_LAKEPORT`).
 *
 * Implements the stable Lakeport CLI command surface (`--version`, `build`, `dev`)
 * over loopback HTTP/SSE so the benchmark harness, CDP frame/paint observer,
 * clock calibration, state/IME/effect assertions, resume flow, and completeness
 * validator can be verified end-to-end without running C/Lean/emcc compilations.
 *
 * EXPLICITLY NOT LAKEPORT TIMINGS.
 */

import { createHash } from 'node:crypto';
import { createServer } from 'node:http';
import {
  existsSync,
  mkdirSync,
  readFileSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const BROWSER_RUNTIME_SRC = readFileSync(join(HERE, 'fixture-browser-runtime.mjs'), 'utf8');

function sha256Str(s) {
  return createHash('sha256').update(s).digest('hex');
}

function nowMs() {
  return Number(process.hrtime.bigint()) / 1e6;
}

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

function parseProjectState(projectDir) {
  const cssPath = join(projectDir, 'app.css');
  const lpPath = join(projectDir, 'src/App.lp');
  const logicPath = existsSync(join(projectDir, 'src/Domain/BenchLaws.lean'))
    ? join(projectDir, 'src/Domain/BenchLaws.lean')
    : join(projectDir, 'src/Logic.lean');
  const tomlPath = join(projectDir, 'lakefile.toml');

  const css = existsSync(cssPath) ? readFileSync(cssPath, 'utf8') : '';
  const lp = existsSync(lpPath) ? readFileSync(lpPath, 'utf8') : '';
  const logic = existsSync(logicPath) ? readFileSync(logicPath, 'utf8') : '';
  const toml = existsSync(tomlPath) ? readFileSync(tomlPath, 'utf8') : '';

  const viewM = lp.match(/LP_BENCH_VIEW_MARKER:[A-Za-z0-9_-]+/);
  const tagM = logic.match(/def\s+benchLogicTag\s*:\s*String\s*:=\s*"([^"]+)"/);
  const deltaM = logic.match(/def\s+benchStepDelta\s*:\s*Nat\s*:=\s*(\d+)/);
  const slowM = logic.match(/LP_BENCH_SLOW_PROOF_MS:(\d+)/);
  const targetM = toml.match(/target-specific-rev\s*=\s*"([^"]+)"/);
  const titleM = toml.match(/^\s*title\s*=\s*"([^"]+)"/m);

  const hasError = /\bsorry\b/.test(logic) || logic.includes('INTENTIONAL_BENCH_FAILURE');
  return {
    css,
    cssSha: sha256Str(css),
    lpSha: sha256Str(lp),
    logicSha: sha256Str(logic),
    tomlSha: sha256Str(toml),
    viewMarker: viewM ? viewM[0] : 'LP_BENCH_VIEW_MARKER:initial',
    logicTag: tagM ? tagM[1] : 'initial-logic',
    stepDelta: deltaM ? Number(deltaM[1]) : 1,
    slowProofMs: slowM ? Number(slowM[1]) : 0,
    targetToken: targetM ? targetM[1] : (titleM ? titleM[1] : 'initial'),
    pageTitle: titleM ? titleM[1] : 'Lakeport Protocol Fixture (NOT Lakeport Timings)',
    hasError,
  };
}

function buildHtml(state) {
  const initialCandidate = JSON.stringify({
    viewMarker: state.viewMarker,
    logicTag: state.logicTag,
    stepDelta: state.stepDelta,
  });
  return `<!doctype html>
<html lang="en" data-lp-gen="1" data-lp-target-token="${state.targetToken}">
<head>
  <meta charset="utf-8" />
  <title>${state.pageTitle}</title>
  <link rel="stylesheet" data-lakeport-css href="./bundle.css?v=${state.cssSha.slice(0, 12)}" />
</head>
<body>
  <div id="lakeport-root"></div>
  <script type="module">
    import { bootFixtureApp } from './runtime/fixture-browser-runtime.mjs';
    bootFixtureApp(${initialCandidate});
  </script>
</body>
</html>
`;
}

function cmdBuild(args) {
  let target = null;
  let projectDir = null;
  let release = false;
  for (const a of args) {
    if (a === '--release') release = true;
    else if (!a.startsWith('-')) {
      if (!target) target = a;
      else if (!projectDir) projectDir = a;
    }
  }
  if (!target || !projectDir) {
    console.error('usage: mock-lakeport-cli build <target> <project-dir> [--release]');
    process.exit(2);
  }
  const absProj = resolve(projectDir);
  const st = parseProjectState(absProj);
  if (st.hasError) {
    console.error('mock-lakeport-cli build: FAILED in lean (proof error)');
    process.exit(1);
  }

  const noSharedLean = process.env.LAKEPORT_NO_SHARED_LEAN_CACHE === '1';
  const noSharedObj = process.env.LAKEPORT_NO_SHARED_OBJ_CACHE === '1';
  const sharedFixtureDir = process.env.LAKEPORT_FIXTURE_SHARED_CACHE_DIR || null;

  const cacheStampPath = join(absProj, '.lakeport', 'cache', 'fixture-stamp.json');
  const prevLocal = existsSync(cacheStampPath) ? JSON.parse(readFileSync(cacheStampPath, 'utf8')) : null;
  const localLeanHit = Boolean(prevLocal && prevLocal.logicSha === st.logicSha && prevLocal.lpSha === st.lpSha);
  const localObjHit = localLeanHit;

  const sharedStampPath = sharedFixtureDir ? join(sharedFixtureDir, 'fixture-shared-stamp.json') : null;
  const prevShared = sharedStampPath && existsSync(sharedStampPath)
    ? JSON.parse(readFileSync(sharedStampPath, 'utf8'))
    : null;
  const sharedLeanHit =
    !localLeanHit &&
    !noSharedLean &&
    Boolean(prevShared && prevShared.logicSha === st.logicSha && prevShared.lpSha === st.lpSha);
  const sharedObjHit =
    !localObjHit &&
    !noSharedObj &&
    Boolean(prevShared && prevShared.logicSha === st.logicSha && prevShared.lpSha === st.lpSha);

  const leanCached = localLeanHit || sharedLeanHit;
  const objCached = localObjHit || sharedObjHit;

  const distDir = join(absProj, 'dist', target);
  const wasmDir = join(distDir, 'wasm');
  const buildDir = join(absProj, '.lakeport', 'build', target);
  mkdirSync(wasmDir, { recursive: true });
  mkdirSync(buildDir, { recursive: true });
  mkdirSync(join(absProj, '.lakeport', 'cache'), { recursive: true });

  const candidateJson = JSON.stringify({
    viewMarker: st.viewMarker,
    logicTag: st.logicTag,
    stepDelta: st.stepDelta,
    release,
  });

  writeFileSync(join(distDir, 'index.html'), buildHtml(st), 'utf8');
  writeFileSync(join(distDir, 'bundle.css'), st.css, 'utf8');
  writeFileSync(join(distDir, 'bundle.lpcss'), Buffer.from('LPCSS_FIXTURE_V1'));
  writeFileSync(join(wasmDir, 'app_lp2.js'), `export default () => (${candidateJson});\n`, 'utf8');
  writeFileSync(join(wasmDir, 'app_lp2.wasm'), Buffer.from([0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]));
  const stampPayload = JSON.stringify({ logicSha: st.logicSha, lpSha: st.lpSha, cssSha: st.cssSha });
  writeFileSync(cacheStampPath, stampPayload, 'utf8');
  if (sharedStampPath && (!noSharedLean || !noSharedObj)) {
    mkdirSync(sharedFixtureDir, { recursive: true });
    writeFileSync(sharedStampPath, stampPayload, 'utf8');
  }

  // Matches real Lakeport CLI build-manifest.json schema (WebBuild.lean:1084-1110, WasmCache.lean:519-536)
  const manifest = {
    schema: 'lakeport-fixture-build-manifest/2',
    profile: release ? 'release' : 'debug',
    release,
    pipeline: {
      tailwindActive: false,
    },
    phase_timings: [
      { phase: 'analyze', duration_ms: 2, detail: 'fixture' },
      { phase: 'lean', duration_ms: leanCached ? 1 : 12, detail: 'fixture' },
      { phase: 'wasm_link', duration_ms: objCached ? 1 : 8, detail: 'fixture' },
    ],
    phases: {
      lean: {
        modules: {
          Logic: { cached: leanCached, shared_cache: sharedLeanHit },
          App: { cached: leanCached, shared_cache: sharedLeanHit },
        },
        pruned_obsolete_artifacts: [],
      },
      object_cache: {
        dir: join(absProj, '.lakeport', 'cache', 'obj'),
        shared_dir: sharedFixtureDir || '',
        hits: objCached ? 1 : 0,
        fast_hits: localObjHit ? 1 : 0,
        shared_hits: sharedObjHit ? 1 : 0,
        misses: objCached ? 0 : 1,
        objects: {
          'fixture-obj': {
            cached: objCached,
            shared_runtime_cache: sharedObjHit,
          },
        },
      },
      tailwind: { cached: Boolean(prevLocal && prevLocal.cssSha === st.cssSha) },
    },
    wasmBytes: 8,
  };
  writeFileSync(join(buildDir, 'build-manifest.json'), JSON.stringify(manifest, null, 2), 'utf8');
  console.log(`mock-lakeport-cli build ${target} (${release ? 'release' : 'debug'}): ok -> ${distDir}`);
}

async function cmdDev(args) {
  let projectDir = null;
  let host = '127.0.0.1';
  let port = 0;
  let readyPortFile = null;
  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (a === '--host') { host = args[++i]; }
    else if (a === '--port') { port = Number(args[++i]); }
    else if (a === '--ready-port-file') { readyPortFile = args[++i]; }
    else if (a === '--platform') { i++; }
    else if (!a.startsWith('-') && !projectDir) { projectDir = a; }
  }
  if (!projectDir) {
    console.error('usage: mock-lakeport-cli dev <project-dir> [--host H] [--port P] [--ready-port-file F]');
    process.exit(2);
  }
  const absProj = resolve(projectDir);
  const pollMs = Math.max(10, Number(process.env.LAKEPORT_BENCH_POLL_MS || '20'));

  let current = parseProjectState(absProj);
  let reload = 1;
  let failedRebuilds = 0;
  let lastRebuild = null;
  const generations = new Map();
  const sseClients = new Set();

  const broadcastSse = (payloadObj) => {
    const data = `data: ${JSON.stringify(payloadObj)}\n\n`;
    for (const res of sseClients) {
      try { res.write(data); } catch {}
    }
  };

  const server = createServer((req, res) => {
    const url = new URL(req.url, `http://${host}`);
    if (url.pathname === '/__lakeport_hmr') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream',
        'Cache-Control': 'no-cache',
        Connection: 'keep-alive',
      });
      res.write(': connected\n\n');
      sseClients.add(res);
      req.on('close', () => sseClients.delete(res));
      return;
    }
    if (url.pathname === '/_lakeport/bench-telemetry') {
      res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify({
        fixture: true,
        reload,
        failedRebuilds,
        pollMs,
        lastRebuild,
      }));
      return;
    }
    if (url.pathname === '/runtime/fixture-browser-runtime.mjs') {
      res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(BROWSER_RUNTIME_SRC);
      return;
    }
    if (url.pathname === '/bundle.css') {
      res.writeHead(200, { 'Content-Type': 'text/css; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(current.css);
      return;
    }
    if (url.pathname.startsWith('/__lakeport_generations/')) {
      const cand = generations.get(url.pathname);
      if (!cand) {
        res.writeHead(404);
        res.end('Not found');
        return;
      }
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(cand);
      return;
    }
    if (url.pathname === '/' || url.pathname === '/index.html') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(buildHtml(current));
      return;
    }
    res.writeHead(404);
    res.end('Not Found');
  });

  await new Promise((resolveListen) => server.listen(port, host, resolveListen));
  const actualPort = server.address().port;
  if (readyPortFile) {
    mkdirSync(dirname(resolve(readyPortFile)), { recursive: true });
    writeFileSync(readyPortFile, `${actualPort}\n`, 'utf8');
  }
  console.log(`mock-lakeport-cli dev: ready -> http://${host}:${actualPort} (PROTOCOL_FIXTURE_NOT_LAKEPORT)`);

  let building = false;
  let dirty = false;

  const getMaxMtimeMs = () => {
    let maxM = 0;
    for (const rel of ['app.css', 'src/App.lp', 'src/Logic.lean', 'lakefile.toml']) {
      const p = join(absProj, rel);
      if (existsSync(p)) {
        const m = statSync(p).mtimeMs;
        if (m > maxM) maxM = m;
      }
    }
    return maxM;
  };

  const handleChange = async () => {
    if (building) {
      dirty = true;
      return;
    }
    building = true;
    try {
      const tDetectStart = nowMs();
      const mtimeMs = getMaxMtimeMs();
      const detectMs = Math.max(0, Math.min(pollMs, Date.now() - mtimeMs));
      const next = parseProjectState(absProj);

      const cssChanged = next.cssSha !== current.cssSha;
      const lpChanged = next.lpSha !== current.lpSha;
      const logicChanged = next.logicSha !== current.logicSha;
      const tomlChanged = next.tomlSha !== current.tomlSha;

      if (!cssChanged && !lpChanged && !logicChanged && !tomlChanged) {
        return;
      }

      if (cssChanged && !lpChanged && !logicChanged && !tomlChanged) {
        const tAn0 = nowMs();
        current = next;
        const tAn1 = nowMs();
        lastRebuild = {
          kind: 'css',
          detectMs,
          phases: { analyze: Math.max(0.1, tAn1 - tAn0) },
          cache: {
            leanHits: 2,
            leanSharedHits: 0,
            leanMisses: 0,
            objHits: 1,
            objSharedHits: 0,
            objMisses: 0,
            tailwindHit: true,
            invalidatedModules: [],
            removedArtifacts: [],
          },
        };
        broadcastSse({
          type: 'css',
          sha256: current.cssSha,
          cssBytes: Buffer.byteLength(current.css, 'utf8'),
          elapsedMs: Math.round(tAn1 - tAn0),
        });
        return;
      }

      if (tomlChanged) {
        const tAn0 = nowMs();
        await sleep(5);
        current = next;
        const tAn1 = nowMs();
        reload += 1;
        lastRebuild = {
          kind: 'target-restart',
          detectMs,
          phases: {
            analyze: 1.5,
            check: 2.0,
            compile: 2.0,
            link: Math.max(0.5, tAn1 - tAn0),
          },
          cache: {
            leanHits: 0,
            leanSharedHits: 0,
            leanMisses: 2,
            objHits: 0,
            objSharedHits: 0,
            objMisses: 1,
            tailwindHit: false,
            invalidatedModules: ['Logic', 'App'],
            removedArtifacts: [],
          },
        };
        broadcastSse({ type: 'target-restart', token: current.targetToken });
        return;
      }

      // .lp or .lean edit -> analyze -> check -> compile -> link
      const tAnalyze0 = nowMs();
      const invalidated = [];
      if (logicChanged) invalidated.push('Logic');
      if (lpChanged || logicChanged) invalidated.push('App');
      const tAnalyze1 = nowMs();

      const tCheck0 = nowMs();
      if (next.slowProofMs > 0) {
        await sleep(next.slowProofMs);
      } else {
        await sleep(4);
      }
      const tCheck1 = nowMs();

      if (next.hasError) {
        failedRebuilds += 1;
        lastRebuild = {
          kind: 'failure',
          detectMs,
          phases: {
            analyze: Math.max(0.1, tAnalyze1 - tAnalyze0),
            check: Math.max(0.1, tCheck1 - tCheck0),
          },
          cache: {
            leanHits: logicChanged ? 0 : 1,
            leanSharedHits: 0,
            leanMisses: invalidated.length,
            objHits: 0,
            objSharedHits: 0,
            objMisses: 0,
            tailwindHit: true,
            invalidatedModules: invalidated,
            removedArtifacts: [],
          },
        };
        // CRITICAL: Do NOT update `current` or emit activation SSE on failed proof/check!
        return;
      }

      const tCompile0 = nowMs();
      await sleep(3);
      const tCompile1 = nowMs();

      const tLink0 = nowMs();
      await sleep(2);
      reload += 1;
      current = next;
      const candUrl = `/__lakeport_generations/${reload}/app_lp2.json`;
      const candBody = JSON.stringify({
        reload,
        viewMarker: current.viewMarker,
        logicTag: current.logicTag,
        stepDelta: current.stepDelta,
      });
      generations.set(candUrl, candBody);
      const tLink1 = nowMs();

      lastRebuild = {
        kind: 'wasm',
        detectMs,
        phases: {
          analyze: Math.max(0.1, tAnalyze1 - tAnalyze0),
          check: Math.max(0.1, tCheck1 - tCheck0),
          compile: Math.max(0.1, tCompile1 - tCompile0),
          link: Math.max(0.1, tLink1 - tLink0),
        },
        cache: {
          leanHits: logicChanged ? 0 : 1,
          leanSharedHits: 0,
          leanMisses: invalidated.length,
          objHits: logicChanged ? 0 : 1,
          objSharedHits: 0,
          objMisses: 1,
          tailwindHit: true,
          invalidatedModules: invalidated,
          removedArtifacts: [],
        },
      };
      broadcastSse({
        type: 'wasm',
        platform: 'web',
        admitted: false,
        url: `.${candUrl}`,
        reload,
        sha256: sha256Str(candBody),
      });
      void tDetectStart;
    } finally {
      building = false;
      if (dirty) {
        dirty = false;
        setImmediate(() => void handleChange());
      }
    }
  };

  const timer = setInterval(() => {
    const next = parseProjectState(absProj);
    if (
      next.cssSha !== current.cssSha ||
      next.lpSha !== current.lpSha ||
      next.logicSha !== current.logicSha ||
      next.tomlSha !== current.tomlSha
    ) {
      void handleChange();
    }
  }, pollMs);

  const shutdown = () => {
    clearInterval(timer);
    for (const res of sseClients) {
      try { res.end(); } catch {}
    }
    server.close(() => process.exit(0));
    setTimeout(() => process.exit(0), 500).unref();
  };
  process.on('SIGTERM', shutdown);
  process.on('SIGINT', shutdown);
}

const argv = process.argv.slice(2);
if (argv[0] === '--version' || argv[0] === '-V') {
  console.log('lakeport-protocol-fixture 0.0.0 (PROTOCOL_FIXTURE_NOT_LAKEPORT)');
  process.exit(0);
}
if (argv[0] === 'build') {
  cmdBuild(argv.slice(1));
} else if (argv[0] === 'dev') {
  await cmdDev(argv.slice(1));
} else {
  console.error(`mock-lakeport-cli: unsupported command '${argv[0]}'`);
  process.exit(2);
}
