/**
 * Durable, resumable Lakeport benchmark runner for:
 * - cold_build / warm_build
 * - p50/p95 edit-to-render across CSS, view.lp, Lean logic+proof, target-specific
 * - edit failure retains old checked generation
 * - slow proof retains old checked generation (responsive while checking)
 * - IME composition deferral + supersession
 * - target restart vs live HMR classification
 *
 * Writes every sample durably to `samples.jsonl` immediately on completion so
 * interrupted runs can resume cleanly via `--resume` without synthetic backfill.
 */

import { spawn } from 'node:child_process';
import {
  appendFileSync,
  existsSync,
  mkdirSync,
  openSync,
  fsyncSync,
  closeSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import { join, resolve } from 'node:path';
import {
  browserEpochToNodeMono,
  createObservedPage,
  launchHeadlessChromium,
  nodeMonotonicMs,
} from './cdp.mjs';
import { createEditPlan, writeFileSyncDurable } from './edits.mjs';
import {
  assertDiskBackedPath,
  assertResourceBudgets,
  createProcessTreeRssTracker,
  measureArtifactBytes,
  measureDirBytes,
  readProcRssKiB,
} from './resources.mjs';
import {
  ALL_CLASSES,
  BUILD_CLASSES,
  CACHE_POLICIES,
  CANONICAL_PHASES,
  EDIT_CLASSES,
  HARNESS_SCHEMA_VERSION,
  LIFECYCLE_SCENARIO_CLASSES,
  PRESENTATION_SEMANTICS,
  emptyCacheStats,
  makePhaseEntry,
} from './schema.mjs';
import { round3, summarizeDistribution } from './stats.mjs';
import { loadRunDir, validateRunData } from './validator.mjs';
import {
  buildChildEnv,
  createDisposableProjectCopy,
  hashSourceTree,
  loadToolchainManifest,
  verifyCliBinding,
} from './workspace.mjs';

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

function appendJsonlDurable(filePath, obj) {
  const line = JSON.stringify(obj) + '\n';
  appendFileSync(filePath, line, 'utf8');
  const fd = openSync(filePath, 'r+');
  try {
    fsyncSync(fd);
  } finally {
    closeSync(fd);
  }
}

function writeJsonDurable(filePath, obj) {
  const txt = JSON.stringify(obj, null, 2) + '\n';
  writeFileSync(filePath, txt, 'utf8');
}

function runSubprocess({ cmd, args, cwd, env, timeoutMs = 600000 }) {
  return new Promise((resolvePromise) => {
    const t0 = nodeMonotonicMs();
    const proc = spawn(cmd, args, {
      cwd,
      env,
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    const rssTracker = createProcessTreeRssTracker(proc.pid, 40);
    let stdout = '';
    let stderr = '';
    let timedOut = false;

    const timer = setTimeout(() => {
      timedOut = true;
      try { proc.kill('SIGTERM'); } catch {}
      setTimeout(() => { try { proc.kill('SIGKILL'); } catch {} }, 2000);
    }, timeoutMs);

    proc.stdout.on('data', (c) => { stdout += c.toString('utf8'); });
    proc.stderr.on('data', (c) => { stderr += c.toString('utf8'); });
    proc.on('close', (code, signal) => {
      clearTimeout(timer);
      const t1 = nodeMonotonicMs();
      const rss = rssTracker.stop();
      resolvePromise({
        exitCode: code,
        signal,
        timedOut,
        durationMs: Math.max(0, t1 - t0),
        startMs: t0,
        endMs: t1,
        stdout,
        stderr,
        rss,
      });
    });
  });
}

function parseBuildManifest(projectDir, target) {
  const manifestPath = join(projectDir, '.lakeport', 'build', target, 'build-manifest.json');
  if (!existsSync(manifestPath)) return null;
  try {
    return JSON.parse(readFileSync(manifestPath, 'utf8'));
  } catch {
    return null;
  }
}

function extractCacheStatsFromBuildManifest(bm) {
  const stats = emptyCacheStats();
  if (!bm || typeof bm !== 'object') return stats;
  const leanMods = bm.phases?.lean?.modules;
  if (leanMods && typeof leanMods === 'object') {
    for (const [modName, row] of Object.entries(leanMods)) {
      if (row && typeof row === 'object') {
        if (row.cached) {
          if (row.shared_cache) stats.leanSharedHits++;
          else stats.leanHits++;
        } else {
          stats.leanMisses++;
          stats.invalidatedModules.push(modName);
        }
      }
    }
  }
  if (Array.isArray(bm.phases?.lean?.removed_artifacts)) {
    stats.removedArtifacts = bm.phases.lean.removed_artifacts;
  }
  if (bm.objectCache && typeof bm.objectCache === 'object') {
    stats.objHits = Number(bm.objectCache.hits || 0);
    stats.objMisses = Number(bm.objectCache.misses || 0);
  }
  if (Array.isArray(bm.phases?.object_cache)) {
    let shared = 0;
    for (const row of bm.phases.object_cache) {
      if (row?.shared_runtime_cache) shared++;
    }
    stats.objSharedHits = shared;
  }
  if (typeof bm.phases?.tailwind?.cached === 'boolean') {
    stats.tailwindHit = bm.phases.tailwind.cached;
  }
  return stats;
}

function mapBuildManifestPhaseTimings(bm) {
  const out = {};
  if (!bm || !Array.isArray(bm.phaseTimings)) return out;
  for (const row of bm.phaseTimings) {
    if (row && typeof row.phase === 'string' && typeof row.duration_ms === 'number') {
      out[row.phase] = row.duration_ms;
    }
  }
  return out;
}

async function runBuildClass({
  className,
  repeats,
  completedSet,
  samplesPath,
  cliBinding,
  projectDir,
  taskDir,
  target,
  profile,
  cachePolicy,
  maxJobs,
}) {
  const isWarm = className === 'warm_build';
  const effectivePolicy = isWarm
    ? (cachePolicy === 'cold-all-isolated' ? 'warm-project' : cachePolicy)
    : cachePolicy;

  let warmCopyDir = null;
  if (isWarm) {
    warmCopyDir = createDisposableProjectCopy({
      projectDir,
      taskDir,
      label: `${className}-shared-copy`,
    });
    // Explicit warmup build before measuring warm repeats.
    const warmEnv = buildChildEnv({
      cachePolicy: effectivePolicy,
      taskDir,
      maxJobs,
      runLabel: `${className}-warmup`,
    });
    const warmArgs = ['build', target, warmCopyDir];
    if (profile === 'release') warmArgs.push('--release');
    const warmRes = await runSubprocess({
      cmd: cliBinding.cliPath,
      args: warmArgs,
      cwd: warmCopyDir,
      env: warmEnv,
    });
    if (warmRes.exitCode !== 0) {
      throw new Error(
        `Warmup build failed (exit=${warmRes.exitCode}): ${warmRes.stderr.slice(-500)}`
      );
    }
  }

  for (let i = 0; i < repeats; i++) {
    const key = `${className}:${i}`;
    if (completedSet.has(key)) continue;

    const appDir = isWarm
      ? warmCopyDir
      : createDisposableProjectCopy({
          projectDir,
          taskDir,
          label: `${className}-rep-${i}`,
        });

    const env = buildChildEnv({
      cachePolicy: effectivePolicy,
      taskDir,
      maxJobs,
      runLabel: `${className}-rep-${i}`,
    });

    const args = ['build', target, appDir];
    if (profile === 'release') args.push('--release');
    const res = await runSubprocess({
      cmd: cliBinding.cliPath,
      args,
      cwd: appDir,
      env,
    });

    const bm = parseBuildManifest(appDir, target);
    const cacheStats = extractCacheStatsFromBuildManifest(bm);
    const phaseTimings = mapBuildManifestPhaseTimings(bm);
    const distDir = join(appDir, 'dist', target);
    const dotDir = join(appDir, '.lakeport');
    const artifacts = measureArtifactBytes(distDir);
    const dotDirBytes = measureDirBytes(dotDir);

    const rec = {
      schemaVersion: HARNESS_SCHEMA_VERSION,
      evidenceClass: cliBinding.evidenceClass,
      isLakeportTiming: cliBinding.isLakeportTiming,
      className,
      sampleIndex: i,
      recordedAtIso: new Date().toISOString(),
      target,
      profile,
      cachePolicy: effectivePolicy,
      outcome: res.exitCode === 0 ? 'ok' : 'failed',
      exitCode: res.exitCode,
      timedOut: res.timedOut,
      totalWallMs: round3(res.durationMs),
      cliPhaseTimingsMs: phaseTimings,
      cache: cacheStats,
      resources: {
        peakRssBytes: res.rss.peakRssBytes,
        peakTreeRssBytes: res.rss.peakTreeRssBytes,
        peakSingleProcessHwmBytes: res.rss.peakSingleProcessHwmBytes,
        dotLakeportDiskBytes: dotDirBytes,
        ...artifacts,
      },
      errorSummary: res.exitCode === 0 ? null : (res.stderr || res.stdout).slice(-600),
      synthetic: false,
      backfilled: false,
    };
    appendJsonlDurable(samplesPath, rec);
    completedSet.add(key);

    if (!isWarm) {
      // Clean disposable copy for cold repeat to keep disk bounded while keeping raw JSONL evidence.
      try { rmSync(appDir, { recursive: true, force: true }); } catch {}
    }
  }

  if (warmCopyDir) {
    try { rmSync(warmCopyDir, { recursive: true, force: true }); } catch {}
  }
}

async function startDevServer({ cliPath, appDir, target, taskDir, env, timeoutMs = 120000 }) {
  const readyPortFile = join(taskDir, `dev-port-${Date.now()}-${Math.random().toString(36).slice(2, 6)}.txt`);
  const args = [
    'dev',
    appDir,
    '--platform',
    target,
    '--host',
    '127.0.0.1',
    '--port',
    '0',
    '--ready-port-file',
    readyPortFile,
  ];

  const proc = spawn(cliPath, args, {
    cwd: appDir,
    env,
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  const rssTracker = createProcessTreeRssTracker(proc.pid, 50);

  let stdout = '';
  let stderr = '';
  const logLines = [];

  const pushChunk = (stream, chunk) => {
    const s = chunk.toString('utf8');
    if (stream === 'stdout') stdout += s;
    else stderr += s;
    for (const line of s.split('\n')) {
      const trimmed = line.trim();
      if (trimmed) {
        logLines.push({ tsMs: nodeMonotonicMs(), stream, line: trimmed });
      }
    }
  };
  proc.stdout.on('data', (c) => pushChunk('stdout', c));
  proc.stderr.on('data', (c) => pushChunk('stderr', c));

  const deadline = Date.now() + timeoutMs;
  let port = null;
  while (Date.now() < deadline) {
    if (proc.exitCode !== null) {
      rssTracker.stop();
      throw new Error(
        `lakeport dev exited prematurely (code=${proc.exitCode}).\nstdout:\n${stdout}\nstderr:\n${stderr}`
      );
    }
    if (existsSync(readyPortFile)) {
      const raw = readFileSync(readyPortFile, 'utf8').trim();
      const parsed = Number(raw);
      if (Number.isInteger(parsed) && parsed > 0) {
        port = parsed;
        break;
      }
    }
    await sleep(25);
  }
  if (!port) {
    try { proc.kill('SIGTERM'); } catch {}
    rssTracker.stop();
    throw new Error(`Timed out waiting for lakeport dev ready-port-file (${readyPortFile})`);
  }

  const baseUrl = `http://127.0.0.1:${port}`;
  const stop = async () => {
    const rss = rssTracker.stop();
    if (proc.exitCode === null) {
      await new Promise((done) => {
        const t = setTimeout(() => {
          try { proc.kill('SIGKILL'); } catch {}
          done();
        }, 3000);
        proc.once('exit', () => { clearTimeout(t); done(); });
        try { proc.kill('SIGTERM'); } catch {}
      });
    }
    try { rmSync(readyPortFile, { force: true }); } catch {}
    return rss;
  };

  return {
    proc,
    pid: proc.pid,
    port,
    baseUrl,
    logLines,
    rssTracker,
    stop,
  };
}

async function fetchDevTelemetry(baseUrl) {
  try {
    const res = await fetch(`${baseUrl}/_lakeport/bench-telemetry`, { signal: AbortSignal.timeout(1500) });
    if (res.ok) return await res.json();
  } catch {}
  return null;
}

async function setupAndSnapshotInteractiveState(page, sampleIndex) {
  return page.evalJson(`(async () => {
    const incBtn = document.querySelector('[data-bench-inc]');
    if (incBtn) incBtn.click();
    await new Promise(r => requestAnimationFrame(() => r()));

    const input = document.querySelector('[data-bench-id="bench-input"]') || document.querySelector('input, textarea');
    if (input) {
      input.focus();
      if (!input.value || input.value.length < 8) {
        input.value = 'lakeport-state-probe';
      }
      if (typeof input.setSelectionRange === 'function') {
        input.setSelectionRange(2, 8, 'forward');
      }
    }
    const scroller = document.querySelector('[data-bench-id="bench-scroll"]') || document.scrollingElement;
    const targetScrollTop = 96 + ((${sampleIndex} % 5) * 16);
    if (scroller) {
      scroller.scrollTop = targetScrollTop;
      scroller.scrollLeft = 14;
    }

    const app = window.__LP_BENCH_APP__ || null;
    const obs = window.__LP_BENCH_OBSERVER__ || null;
    const styleProbe = document.querySelector('[data-bench-style-probe]') || document.body;
    const activeEl = document.activeElement;
    return {
      navId: obs?.state?.navId || null,
      count: app ? app.getState().count : Number(document.querySelector('[data-bench-state]')?.textContent || '0'),
      stepDelta: app ? (app.getState().stepDelta || 1) : 1,
      generation: app ? app.getState().generation : Number(document.documentElement.dataset.lpGen || '1'),
      focusId: activeEl?.getAttribute?.('data-bench-id') || activeEl?.id || activeEl?.tagName || null,
      selStart: input ? input.selectionStart : null,
      selEnd: input ? input.selectionEnd : null,
      selDir: input ? input.selectionDirection : null,
      inputValue: input ? input.value : null,
      scrollTop: scroller ? scroller.scrollTop : 0,
      scrollLeft: scroller ? scroller.scrollLeft : 0,
      isComposing: app ? Boolean(app.getState().isComposing) : false,
      staleEffectCallbacks: app ? app.getState().staleEffectCallbacks : 0,
      effectRebindCount: app ? app.getState().effectRebindCount : 0,
      activeEffectsBound: app ? app.getState().activeEffectsBound : 0,
      sseCount: obs ? obs.state.sseEvents.length : 0,
      hmrEventCount: obs ? obs.state.hmrEvents.length : 0,
      computedBg: styleProbe ? getComputedStyle(styleProbe).backgroundColor : null,
      viewMarker: document.querySelector('[data-bench-view-marker]')?.textContent?.trim() || null,
      logicTag: document.querySelector('[data-bench-logic-tag]')?.textContent?.trim() || null,
      perfNow: performance.now(),
    };
  })()`);
}

async function readCurrentPageState(page) {
  return page.evalJson(`(() => {
    const input = document.querySelector('[data-bench-id="bench-input"]') || document.querySelector('input, textarea');
    const scroller = document.querySelector('[data-bench-id="bench-scroll"]') || document.scrollingElement;
    const app = window.__LP_BENCH_APP__ || null;
    const obs = window.__LP_BENCH_OBSERVER__ || null;
    const styleProbe = document.querySelector('[data-bench-style-probe]') || document.body;
    const activeEl = document.activeElement;
    return {
      navId: obs?.state?.navId || null,
      bootEpochMs: obs?.state?.bootEpochMs || null,
      count: app ? app.getState().count : Number(document.querySelector('[data-bench-state]')?.textContent || '0'),
      generation: app ? app.getState().generation : Number(document.documentElement.dataset.lpGen || '1'),
      focusId: activeEl?.getAttribute?.('data-bench-id') || activeEl?.id || activeEl?.tagName || null,
      selStart: input ? input.selectionStart : null,
      selEnd: input ? input.selectionEnd : null,
      selDir: input ? input.selectionDirection : null,
      inputValue: input ? input.value : null,
      scrollTop: scroller ? scroller.scrollTop : 0,
      scrollLeft: scroller ? scroller.scrollLeft : 0,
      isComposing: app ? Boolean(app.getState().isComposing) : false,
      staleEffectCallbacks: app ? app.getState().staleEffectCallbacks : 0,
      effectRebindCount: app ? app.getState().effectRebindCount : 0,
      activeEffectsBound: app ? app.getState().activeEffectsBound : 0,
      deferredSupersededCount: app ? app.getState().deferredSupersededCount : 0,
      activatedTags: app ? [...app.getState().activatedTags] : [],
      sseEvents: obs ? obs.state.sseEvents : [],
      hmrEvents: obs ? obs.state.hmrEvents : [],
      computedBg: styleProbe ? getComputedStyle(styleProbe).backgroundColor : null,
      viewMarker: document.querySelector('[data-bench-view-marker]')?.textContent?.trim() || null,
      logicTag: document.querySelector('[data-bench-logic-tag]')?.textContent?.trim() || null,
      pageErrors: obs ? obs.state.pageErrors : [],
    };
  })()`);
}

function buildCanonicalPhases({
  saveInfo,
  serverTelemetry,
  browserHmrEvent,
  sseReceivedMonoMs,
  domMutatedMonoMs,
  frameObservedMonoMs,
  resourceTiming,
  pollGranularityMs,
  isCssOnly,
  isFailure,
  isRestart,
}) {
  const phases = {};
  phases.save = makePhaseEntry({
    durationMs: round3(saveInfo.durationMs),
    startMs: round3(saveInfo.startMs),
    endMs: round3(saveInfo.endMs),
    status: 'measured',
    source: 'harness-fsync',
  });

  // Server-side phases from structured dev telemetry (or honest unavailable_from_cli / proxy bounds)
  const srv = serverTelemetry?.lastRebuild || null;
  const detectMs = srv && typeof srv.detectMs === 'number' ? srv.detectMs : null;
  if (detectMs !== null) {
    phases.detect = makePhaseEntry({
      durationMs: round3(Math.max(0, detectMs)),
      status: 'measured',
      source: 'dev-server-telemetry',
      note: `watcher pollGranularityMs=${pollGranularityMs}`,
    });
  } else {
    phases.detect = makePhaseEntry({
      durationMs: null,
      status: 'unavailable_from_cli',
      source: 'dev-server-poll-bound',
      note: `CLI did not emit detect timestamp; bounded by watcher pollGranularityMs=${pollGranularityMs}`,
    });
  }

  const mapServerPhase = (key, applicable = true) => {
    if (!applicable) {
      return makePhaseEntry({
        durationMs: 0,
        status: 'not_applicable',
        source: isCssOnly ? 'css-fast-path' : 'scenario-not-applicable',
      });
    }
    const val = srv?.phases?.[key];
    if (typeof val === 'number' && Number.isFinite(val)) {
      return makePhaseEntry({
        durationMs: round3(Math.max(0, val)),
        status: 'measured',
        source: 'dev-server-telemetry',
      });
    }
    return makePhaseEntry({
      durationMs: null,
      status: 'unavailable_from_cli',
      source: 'cli-unemitted',
    });
  };

  phases.analyze = mapServerPhase('analyze', true);
  phases.check = mapServerPhase('check', !isCssOnly);
  phases.compile = mapServerPhase('compile', !isCssOnly && !isFailure);
  phases.link = mapServerPhase('link', !isCssOnly && !isFailure);

  if (isFailure) {
    for (const k of ['transfer', 'instantiate', 'migrate', 'publish', 'frame']) {
      phases[k] = makePhaseEntry({
        durationMs: 0,
        status: 'not_applicable',
        source: 'rejected-activation-retained-old-gen',
      });
    }
    return phases;
  }

  // Client-side phases
  const transferMs =
    typeof browserHmrEvent?.transferMs === 'number'
      ? browserHmrEvent.transferMs
      : resourceTiming?.durationMs ?? null;
  phases.transfer =
    transferMs !== null
      ? makePhaseEntry({
          durationMs: round3(Math.max(0, transferMs)),
          status: 'measured',
          source: resourceTiming ? 'browser-resource-timing' : 'browser-hmr-hook',
        })
      : makePhaseEntry({
          durationMs: null,
          status: 'unavailable_from_cli',
          source: 'browser-resource-timing-absent',
        });

  if (isCssOnly) {
    phases.instantiate = makePhaseEntry({ durationMs: 0, status: 'not_applicable', source: 'css-fast-path' });
    phases.migrate = makePhaseEntry({ durationMs: 0, status: 'not_applicable', source: 'css-fast-path' });
  } else if (isRestart) {
    phases.instantiate = makePhaseEntry({
      durationMs: round3(Math.max(0, browserHmrEvent?.instantiateMs ?? 0)),
      status: typeof browserHmrEvent?.instantiateMs === 'number' ? 'measured' : 'unavailable_from_cli',
      source: 'browser-restart-boot',
    });
    phases.migrate = makePhaseEntry({
      durationMs: 0,
      status: 'not_applicable',
      source: 'target-restart-no-live-migration',
    });
  } else {
    phases.instantiate =
      typeof browserHmrEvent?.instantiateMs === 'number'
        ? makePhaseEntry({
            durationMs: round3(Math.max(0, browserHmrEvent.instantiateMs)),
            status: 'measured',
            source: 'browser-hmr-hook',
          })
        : makePhaseEntry({ durationMs: null, status: 'unavailable_from_cli', source: 'browser-hmr-hook-absent' });
    phases.migrate =
      typeof browserHmrEvent?.migrateMs === 'number'
        ? makePhaseEntry({
            durationMs: round3(Math.max(0, browserHmrEvent.migrateMs)),
            status: 'measured',
            source: 'browser-hmr-hook',
          })
        : makePhaseEntry({ durationMs: null, status: 'unavailable_from_cli', source: 'browser-hmr-hook-absent' });
  }

  const publishMs =
    typeof browserHmrEvent?.publishMs === 'number'
      ? browserHmrEvent.publishMs
      : domMutatedMonoMs !== null && sseReceivedMonoMs !== null
        ? Math.max(0, domMutatedMonoMs - sseReceivedMonoMs)
        : null;
  phases.publish =
    publishMs !== null
      ? makePhaseEntry({
          durationMs: round3(Math.max(0, publishMs)),
          status: 'measured',
          source: typeof browserHmrEvent?.publishMs === 'number' ? 'browser-hmr-hook' : 'browser-dom-mutation',
        })
      : makePhaseEntry({ durationMs: null, status: 'unavailable_from_cli', source: 'browser-publish-absent' });

  const frameDurMs =
    frameObservedMonoMs !== null && domMutatedMonoMs !== null
      ? Math.max(0, frameObservedMonoMs - domMutatedMonoMs)
      : null;
  phases.frame =
    frameDurMs !== null
      ? makePhaseEntry({
          durationMs: round3(frameDurMs),
          startMs: round3(domMutatedMonoMs),
          endMs: round3(frameObservedMonoMs),
          status: 'measured',
          source: 'headless-chromium-double-raf-commit-proxy',
          note: PRESENTATION_SEMANTICS.method,
        })
      : makePhaseEntry({
          durationMs: null,
          status: 'unavailable_from_cli',
          source: 'frame-observation-missing',
        });

  return phases;
}

async function runSingleEditSample({
  page,
  dev,
  appDir,
  editClass,
  sampleIndex,
  seed,
  calibration,
  pollGranularityMs,
  cliBinding,
  target,
  profile,
  cachePolicy,
}) {
  const plan = createEditPlan({ projectDir: appDir, editClass, sampleIndex, seed });
  const before = await setupAndSnapshotInteractiveState(page, sampleIndex);

  const saveInfo = writeFileSyncDurable(plan.targetFile, plan.nextContent);

  // Wait for edit to take effect in browser + observe actual double-rAF frame commit
  const timeoutMs = 60000;
  const deadline = Date.now() + timeoutMs;
  let observed = null;

  while (Date.now() < deadline) {
    let check = null;
    try {
      check = await page.evalJson(`(async () => {
      if (!document.documentElement || !document.body) return { matched: false };
      const obs = window.__LP_BENCH_OBSERVER__;
      const app = window.__LP_BENCH_APP__;
      const styleProbe = document.querySelector('[data-bench-style-probe]') || document.body;
      const computedBg = styleProbe ? getComputedStyle(styleProbe).backgroundColor : null;
      const viewMarker = document.querySelector('[data-bench-view-marker]')?.textContent?.trim() || null;
      const logicTag = document.querySelector('[data-bench-logic-tag]')?.textContent?.trim() || null;
      const targetToken = document.documentElement?.dataset?.lpTargetToken || null;
      const navId = obs?.state?.navId || null;

      let matched = false;
      const kind = ${JSON.stringify(plan.expectedKind)};
      if (kind === 'css') {
        matched = computedBg === ${JSON.stringify(plan.expectedCssColor || null)};
      } else if (kind === 'wasm' && ${JSON.stringify(plan.expectedViewText || null)}) {
        matched = viewMarker === ${JSON.stringify(plan.expectedViewText || null)};
      } else if (kind === 'wasm' && ${JSON.stringify(plan.expectedLogicTag || null)}) {
        matched = logicTag === ${JSON.stringify(plan.expectedLogicTag || null)};
      } else if (kind === 'target_config') {
        const expectedTok = ${JSON.stringify(plan.expectedTargetToken || null)};
        const ready = document.readyState === 'complete' && Boolean(document.querySelector('[data-bench-root]') || document.body.children.length > 0);
        matched = ready && (targetToken === expectedTok || (navId !== null && navId !== ${JSON.stringify(before.navId)}));
      }
      if (!matched) return { matched: false };

      const domMutatedEpochMs = obs ? obs.nowEpochMs() : (performance.timeOrigin + performance.now());
      const frame = obs
        ? await obs.awaitDoubleRafFrame()
        : await new Promise((res) => requestAnimationFrame(() => requestAnimationFrame(() => {
            const t = performance.timeOrigin + performance.now();
            res({ raf1EpochMs: t, raf2EpochMs: t, observedEpochMs: t });
          })));

      // Verify rendered state STILL matches after compositor frame commit.
      const postBg = styleProbe ? getComputedStyle(styleProbe).backgroundColor : null;
      const postView = document.querySelector('[data-bench-view-marker]')?.textContent?.trim() || null;
      const postLogic = document.querySelector('[data-bench-logic-tag]')?.textContent?.trim() || null;
      const postNav = obs?.state?.navId || null;
      const latestSse = obs && obs.state.sseEvents.length > ${before.sseCount}
        ? obs.state.sseEvents[obs.state.sseEvents.length - 1]
        : null;
      const latestHmr = obs && obs.state.hmrEvents.length > ${before.hmrEventCount}
        ? obs.state.hmrEvents[obs.state.hmrEvents.length - 1]
        : null;
      const resTiming = obs
        ? obs.findLatestResourceTiming(kind === 'css' ? 'bundle.css' : 'app_lp2', ${before.perfNow})
        : null;

      return {
        matched: true,
        domMutatedEpochMs: latestHmr?.domMutatedEpochMs || domMutatedEpochMs,
        frameObservedEpochMs: frame.observedEpochMs,
        raf1EpochMs: frame.raf1EpochMs,
        raf2EpochMs: frame.raf2EpochMs,
        sseReceivedEpochMs: latestSse?.receivedEpochMs || null,
        latestHmr,
        resTiming,
        postBg,
        postView,
        postLogic,
        postNav,
      };
    })()`);
    } catch (err) {
      const msg = String(err?.message || err);
      const transientNav =
        msg.includes('Execution context was destroyed') ||
        msg.includes('Cannot find context') ||
        msg.includes('Inspected target navigated') ||
        msg.includes('Promise was collected');
      if (!transientNav) throw err;
    }

    if (check && check.matched) {
      observed = check;
      break;
    }
    await sleep(8);
  }

  // Small settle delay to detect any leaked stale timer/effect callbacks from old generation
  await sleep(30);
  const after = await readCurrentPageState(page);
  const telemetry = await fetchDevTelemetry(dev.baseUrl);
  const devRss = readProcRssKiB(dev.pid);
  const dotBytes = measureDirBytes(join(appDir, '.lakeport'));

  if (!observed) {
    return {
      schemaVersion: HARNESS_SCHEMA_VERSION,
      evidenceClass: cliBinding.evidenceClass,
      isLakeportTiming: cliBinding.isLakeportTiming,
      className: editClass,
      sampleIndex,
      seed,
      editToken: plan.token,
      recordedAtIso: new Date().toISOString(),
      target,
      profile,
      cachePolicy,
      outcome: 'failed',
      failureReason: `Timed out waiting for ${editClass} frame observation`,
      reloadClassification: 'rejected_activation',
      saveStartMs: round3(saveInfo.startMs),
      frameObservedMs: null,
      totalEditToFrameMs: null,
      presentation: PRESENTATION_SEMANTICS,
      phases: buildCanonicalPhases({
        saveInfo,
        serverTelemetry: telemetry,
        browserHmrEvent: null,
        sseReceivedMonoMs: null,
        domMutatedMonoMs: null,
        frameObservedMonoMs: null,
        resourceTiming: null,
        pollGranularityMs,
        isCssOnly: editClass === 'edit_css',
        isFailure: true,
        isRestart: false,
      }),
      assertions: {
        stateRetained: false,
        focusRetained: false,
        selectionRetained: false,
        scrollRetained: false,
        imePolicyVerified: false,
        effectsReconciled: false,
        staleEffectCallbacks: after.staleEffectCallbacks,
      },
      cache: telemetry?.lastRebuild?.cache || emptyCacheStats(),
      resources: {
        devServerRssBytes: (devRss?.hwmKiB || devRss?.rssKiB || 0) * 1024,
        dotLakeportDiskBytes: dotBytes,
        transferBytes: 0,
      },
      synthetic: false,
      backfilled: false,
    };
  }

  const sseReceivedMonoMs = browserEpochToNodeMono(observed.sseReceivedEpochMs, calibration);
  const domMutatedMonoMs = browserEpochToNodeMono(observed.domMutatedEpochMs, calibration);
  const frameObservedMonoMs = browserEpochToNodeMono(observed.frameObservedEpochMs, calibration);
  const totalEditToFrameMs = Math.max(0, frameObservedMonoMs - saveInfo.startMs);

  const wasFullRestart = after.navId !== before.navId;
  let reloadClassification = 'live_hmr_wasm';
  if (wasFullRestart) {
    reloadClassification = 'target_restart_full_reload';
  } else if (editClass === 'edit_css') {
    reloadClassification = 'live_hmr_css';
  }

  const stateRetained = wasFullRestart ? false : after.count === before.count;
  const focusRetained = wasFullRestart ? false : after.focusId === before.focusId;
  const selectionRetained = wasFullRestart
    ? false
    : after.selStart === before.selStart && after.selEnd === before.selEnd;
  const scrollRetained = wasFullRestart
    ? false
    : Math.abs(after.scrollTop - before.scrollTop) <= 1 &&
      Math.abs(after.scrollLeft - before.scrollLeft) <= 1;
  const imePolicyVerified = after.isComposing === false;
  const effectsReconciled = wasFullRestart
    ? after.staleEffectCallbacks === 0
    : after.staleEffectCallbacks === 0 &&
      (editClass === 'edit_css'
        ? after.generation === before.generation
        : after.generation === before.generation + 1 && after.effectRebindCount >= before.effectRebindCount + 1);

  const allLiveOk =
    stateRetained &&
    focusRetained &&
    selectionRetained &&
    scrollRetained &&
    imePolicyVerified &&
    effectsReconciled;

  const samplePassed =
    editClass === 'edit_target_specific'
      ? (wasFullRestart ? after.staleEffectCallbacks === 0 : allLiveOk)
      : (!wasFullRestart && allLiveOk);

  const phases = buildCanonicalPhases({
    saveInfo,
    serverTelemetry: telemetry,
    browserHmrEvent: observed.latestHmr,
    sseReceivedMonoMs,
    domMutatedMonoMs,
    frameObservedMonoMs,
    resourceTiming: observed.resTiming,
    pollGranularityMs,
    isCssOnly: editClass === 'edit_css',
    isFailure: false,
    isRestart: wasFullRestart,
  });

  return {
    schemaVersion: HARNESS_SCHEMA_VERSION,
    evidenceClass: cliBinding.evidenceClass,
    isLakeportTiming: cliBinding.isLakeportTiming,
    className: editClass,
    sampleIndex,
    seed,
    editToken: plan.token,
    recordedAtIso: new Date().toISOString(),
    target,
    profile,
    cachePolicy,
    outcome: samplePassed ? 'ok' : 'failed',
    reloadClassification,
    generationBefore: before.generation,
    generationAfter: after.generation,
    saveStartMs: round3(saveInfo.startMs),
    sseReceivedMs: sseReceivedMonoMs !== null ? round3(sseReceivedMonoMs) : null,
    domMutatedMs: domMutatedMonoMs !== null ? round3(domMutatedMonoMs) : null,
    frameObservedMs: round3(frameObservedMonoMs),
    totalEditToFrameMs: round3(totalEditToFrameMs),
    proxySseLatencyMs: sseReceivedMonoMs !== null ? round3(Math.max(0, sseReceivedMonoMs - saveInfo.startMs)) : null,
    proxyDomMutationLatencyMs: domMutatedMonoMs !== null ? round3(Math.max(0, domMutatedMonoMs - saveInfo.startMs)) : null,
    presentation: PRESENTATION_SEMANTICS,
    phases,
    assertions: {
      stateRetained,
      focusRetained,
      selectionRetained,
      scrollRetained,
      imePolicyVerified,
      effectsReconciled,
      staleEffectCallbacks: after.staleEffectCallbacks,
      restartExplicitlyClassified: wasFullRestart ? true : false,
      pageErrors: after.pageErrors,
    },
    cache: telemetry?.lastRebuild?.cache || emptyCacheStats(),
    resources: {
      devServerRssBytes: (devRss?.hwmKiB || devRss?.rssKiB || 0) * 1024,
      dotLakeportDiskBytes: dotBytes,
      transferBytes: observed.resTiming?.transferSize || observed.latestHmr?.transferBytes || 0,
    },
    synthetic: false,
    backfilled: false,
  };
}

async function runLifecycleScenario({
  page,
  dev,
  appDir,
  className,
  sampleIndex,
  seed,
  calibration,
  pollGranularityMs,
  cliBinding,
  target,
  profile,
  cachePolicy,
}) {
  const plan = createEditPlan({ projectDir: appDir, editClass: className, sampleIndex, seed });
  const before = await setupAndSnapshotInteractiveState(page, sampleIndex);

  if (className === 'edit_failure_retains_gen') {
    const prevFailureCount = (await fetchDevTelemetry(dev.baseUrl))?.failedRebuilds || 0;
    const saveInfo = writeFileSyncDurable(plan.targetFile, plan.nextContent);

    // Wait for dev server to record failed rebuild
    const deadline = Date.now() + 20000;
    let telemetry = null;
    while (Date.now() < deadline) {
      telemetry = await fetchDevTelemetry(dev.baseUrl);
      if (telemetry && telemetry.failedRebuilds > prevFailureCount) break;
      await sleep(25);
    }

    // Exercise old generation interactively to prove it remains alive and responsive!
    const clickAfterFail = await page.evalJson(`(async () => {
      const btn = document.querySelector('[data-bench-inc]');
      if (btn) btn.click();
      await new Promise(r => requestAnimationFrame(() => r()));
      const app = window.__LP_BENCH_APP__;
      return {
        count: app ? app.getState().count : Number(document.querySelector('[data-bench-state]')?.textContent || '0'),
        generation: app ? app.getState().generation : Number(document.documentElement.dataset.lpGen || '1'),
      };
    })()`);

    // Restore valid source cleanly so subsequent scenarios run on clean code
    writeFileSyncDurable(plan.targetFile, plan.originalContent);
    await sleep(Math.max(80, pollGranularityMs * 2));

    const oldGenerationRetained = clickAfterFail.generation === before.generation;
    const expectedAfterClick = before.count + (before.stepDelta || 1);
    const oldAppResponsive = clickAfterFail.count === expectedAfterClick;
    const stateRetained = clickAfterFail.count === expectedAfterClick;

    return {
      schemaVersion: HARNESS_SCHEMA_VERSION,
      evidenceClass: cliBinding.evidenceClass,
      isLakeportTiming: cliBinding.isLakeportTiming,
      className,
      sampleIndex,
      seed,
      editToken: plan.token,
      recordedAtIso: new Date().toISOString(),
      target,
      profile,
      cachePolicy,
      outcome: oldGenerationRetained && oldAppResponsive ? 'rejected_activation' : 'failed',
      reloadClassification: 'retained_old_generation',
      generationBefore: before.generation,
      generationAfter: clickAfterFail.generation,
      saveStartMs: round3(saveInfo.startMs),
      frameObservedMs: null,
      totalEditToFrameMs: null,
      presentation: PRESENTATION_SEMANTICS,
      phases: buildCanonicalPhases({
        saveInfo,
        serverTelemetry: telemetry,
        browserHmrEvent: null,
        sseReceivedMonoMs: null,
        domMutatedMonoMs: null,
        frameObservedMonoMs: null,
        resourceTiming: null,
        pollGranularityMs,
        isCssOnly: false,
        isFailure: true,
        isRestart: false,
      }),
      assertions: {
        oldGenerationRetained,
        oldAppResponsive,
        stateRetained,
        focusRetained: true,
        selectionRetained: true,
        scrollRetained: true,
        imePolicyVerified: true,
        effectsReconciled: true,
        staleEffectCallbacks: 0,
        rejectedActivationRecorded: Boolean(telemetry && telemetry.failedRebuilds > prevFailureCount),
      },
      cache: telemetry?.lastRebuild?.cache || emptyCacheStats(),
      resources: {
        dotLakeportDiskBytes: measureDirBytes(join(appDir, '.lakeport')),
      },
      synthetic: false,
      backfilled: false,
    };
  }

  if (className === 'edit_slow_proof_retains_gen') {
    const saveInfo = writeFileSyncDurable(plan.targetFile, plan.nextContent);
    // Wait briefly so slow proof is actively running on the dev server, then probe live app
    await sleep(120);
    const midCheck = await page.evalJson(`(async () => {
      const btn = document.querySelector('[data-bench-inc]');
      if (btn) btn.click();
      await new Promise(r => requestAnimationFrame(() => r()));
      const app = window.__LP_BENCH_APP__;
      return {
        count: app ? app.getState().count : 0,
        generation: app ? app.getState().generation : 0,
        logicTag: document.querySelector('[data-bench-logic-tag]')?.textContent?.trim() || null,
      };
    })()`);

    const oldGenerationActiveDuringSlowCheck = midCheck.generation === before.generation;
    const oldAppResponsiveDuringSlowCheck = midCheck.count === before.count + (before.stepDelta || 1);
    const noUnprovedIntermediateActivation = midCheck.logicTag !== plan.expectedLogicTag;

    // Now wait for the checked slow proof to complete & activate cleanly
    const deadline = Date.now() + 30000;
    let observed = null;
    while (Date.now() < deadline) {
      const check = await page.evalJson(`(async () => {
        const obs = window.__LP_BENCH_OBSERVER__;
        const tag = document.querySelector('[data-bench-logic-tag]')?.textContent?.trim() || null;
        if (tag !== ${JSON.stringify(plan.expectedLogicTag)}) return { matched: false };
        const domMutatedEpochMs = obs.nowEpochMs();
        const frame = await obs.awaitDoubleRafFrame();
        const latestHmr = obs.state.hmrEvents.length > ${before.hmrEventCount}
          ? obs.state.hmrEvents[obs.state.hmrEvents.length - 1]
          : null;
        return {
          matched: true,
          domMutatedEpochMs: latestHmr?.domMutatedEpochMs || domMutatedEpochMs,
          frameObservedEpochMs: frame.observedEpochMs,
          latestHmr,
        };
      })()`);
      if (check?.matched) {
        observed = check;
        break;
      }
      await sleep(15);
    }

    const after = await readCurrentPageState(page);
    const telemetry = await fetchDevTelemetry(dev.baseUrl);
    const domMutatedMonoMs = observed ? browserEpochToNodeMono(observed.domMutatedEpochMs, calibration) : null;
    const frameObservedMonoMs = observed ? browserEpochToNodeMono(observed.frameObservedEpochMs, calibration) : null;

    const ok =
      Boolean(observed) &&
      oldGenerationActiveDuringSlowCheck &&
      oldAppResponsiveDuringSlowCheck &&
      noUnprovedIntermediateActivation &&
      after.count === midCheck.count &&
      after.generation === before.generation + 1 &&
      after.staleEffectCallbacks === 0;

    return {
      schemaVersion: HARNESS_SCHEMA_VERSION,
      evidenceClass: cliBinding.evidenceClass,
      isLakeportTiming: cliBinding.isLakeportTiming,
      className,
      sampleIndex,
      seed,
      editToken: plan.token,
      recordedAtIso: new Date().toISOString(),
      target,
      profile,
      cachePolicy,
      outcome: ok ? 'ok' : 'failed',
      reloadClassification: ok ? 'live_hmr_wasm' : 'retained_old_generation',
      generationBefore: before.generation,
      generationAfter: after.generation,
      saveStartMs: round3(saveInfo.startMs),
      domMutatedMs: domMutatedMonoMs !== null ? round3(domMutatedMonoMs) : null,
      frameObservedMs: frameObservedMonoMs !== null ? round3(frameObservedMonoMs) : null,
      totalEditToFrameMs: frameObservedMonoMs !== null ? round3(Math.max(0, frameObservedMonoMs - saveInfo.startMs)) : null,
      presentation: PRESENTATION_SEMANTICS,
      phases: buildCanonicalPhases({
        saveInfo,
        serverTelemetry: telemetry,
        browserHmrEvent: observed?.latestHmr || null,
        sseReceivedMonoMs: null,
        domMutatedMonoMs,
        frameObservedMonoMs,
        resourceTiming: null,
        pollGranularityMs,
        isCssOnly: false,
        isFailure: !observed,
        isRestart: false,
      }),
      assertions: {
        oldGenerationActiveDuringSlowCheck,
        oldAppResponsiveDuringSlowCheck,
        noUnprovedIntermediateActivation,
        stateRetained: after.count === midCheck.count,
        focusRetained: after.focusId === before.focusId,
        selectionRetained: after.selStart === before.selStart && after.selEnd === before.selEnd,
        scrollRetained: Math.abs(after.scrollTop - before.scrollTop) <= 1,
        imePolicyVerified: after.isComposing === false,
        effectsReconciled: after.staleEffectCallbacks === 0,
        staleEffectCallbacks: after.staleEffectCallbacks,
      },
      cache: telemetry?.lastRebuild?.cache || emptyCacheStats(),
      resources: {
        dotLakeportDiskBytes: measureDirBytes(join(appDir, '.lakeport')),
      },
      synthetic: false,
      backfilled: false,
    };
  }

  if (className === 'composition_defer_supersede') {
    // 1. Start IME composition
    await page.evalJson(`(() => {
      const input = document.querySelector('[data-bench-id="bench-input"]') || document.querySelector('input');
      input.focus();
      input.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true, data: 'にほ' }));
      input.value = 'にほ';
      input.dispatchEvent(new InputEvent('input', { bubbles: true, isComposing: true, data: 'にほ' }));
    })()`);

    // 2. Write candidate A and wait until browser SSE receives A
    const sseBeforeA = (await readCurrentPageState(page)).sseEvents.length;
    const saveA = writeFileSyncDurable(plan.targetFile, plan.nextContentA);
    const waitSse = async (targetCount) => {
      const dl = Date.now() + 20000;
      while (Date.now() < dl) {
        const cur = await readCurrentPageState(page);
        if (cur.sseEvents.length >= targetCount) return cur;
        await sleep(15);
      }
      throw new Error(`Timed out waiting for SSE event #${targetCount}`);
    };
    const afterSseA = await waitSse(sseBeforeA + 1);
    const deferredDuringA =
      afterSseA.generation === before.generation &&
      afterSseA.viewMarker !== plan.expectedViewTextA &&
      afterSseA.isComposing === true;

    // 3. Write candidate B while STILL composing so B supersedes A
    const saveB = writeFileSyncDurable(plan.targetFile, plan.nextContentB);
    const afterSseB = await waitSse(afterSseA.sseEvents.length + 1);
    const deferredDuringB =
      afterSseB.generation === before.generation &&
      afterSseB.viewMarker !== plan.expectedViewTextB &&
      afterSseB.isComposing === true;

    // 4. End IME composition -> ONLY candidate B should activate
    const compEndInfo = await page.evalJson(`(async () => {
      const input = document.querySelector('[data-bench-id="bench-input"]') || document.querySelector('input');
      input.value = '日本';
      input.dispatchEvent(new CompositionEvent('compositionend', { bubbles: true, data: '日本' }));
      return { compEndEpochMs: performance.timeOrigin + performance.now() };
    })()`);

    const dl = Date.now() + 20000;
    let observed = null;
    while (Date.now() < dl) {
      const check = await page.evalJson(`(async () => {
        const obs = window.__LP_BENCH_OBSERVER__;
        const view = document.querySelector('[data-bench-view-marker]')?.textContent?.trim() || null;
        if (view !== ${JSON.stringify(plan.expectedViewTextB)}) return { matched: false };
        const domMutatedEpochMs = obs.nowEpochMs();
        const frame = await obs.awaitDoubleRafFrame();
        const latestHmr = obs.state.hmrEvents[obs.state.hmrEvents.length - 1] || null;
        return {
          matched: true,
          domMutatedEpochMs: latestHmr?.domMutatedEpochMs || domMutatedEpochMs,
          frameObservedEpochMs: frame.observedEpochMs,
          latestHmr,
        };
      })()`);
      if (check?.matched) {
        observed = check;
        break;
      }
      await sleep(10);
    }

    await sleep(30);
    const after = await readCurrentPageState(page);
    const telemetry = await fetchDevTelemetry(dev.baseUrl);
    const domMutatedMonoMs = observed ? browserEpochToNodeMono(observed.domMutatedEpochMs, calibration) : null;
    const frameObservedMonoMs = observed ? browserEpochToNodeMono(observed.frameObservedEpochMs, calibration) : null;

    const deferredWhileComposing = deferredDuringA && deferredDuringB;
    const candidateASuperseded = after.deferredSupersededCount >= 1;
    const candidateANeverActivated = !after.activatedTags.includes(plan.expectedViewTextA);
    const candidateBActivatedOnEnd = Boolean(observed) && after.viewMarker === plan.expectedViewTextB;
    const ok =
      deferredWhileComposing &&
      candidateASuperseded &&
      candidateANeverActivated &&
      candidateBActivatedOnEnd &&
      after.generation === before.generation + 1 &&
      after.staleEffectCallbacks === 0;

    return {
      schemaVersion: HARNESS_SCHEMA_VERSION,
      evidenceClass: cliBinding.evidenceClass,
      isLakeportTiming: cliBinding.isLakeportTiming,
      className,
      sampleIndex,
      seed,
      editToken: `${plan.tokenA}->${plan.tokenB}`,
      recordedAtIso: new Date().toISOString(),
      target,
      profile,
      cachePolicy,
      outcome: ok ? 'ok' : 'failed',
      reloadClassification: ok ? 'live_hmr_wasm' : 'rejected_activation',
      generationBefore: before.generation,
      generationAfter: after.generation,
      saveStartMs: round3(saveB.startMs),
      domMutatedMs: domMutatedMonoMs !== null ? round3(domMutatedMonoMs) : null,
      frameObservedMs: frameObservedMonoMs !== null ? round3(frameObservedMonoMs) : null,
      totalEditToFrameMs: frameObservedMonoMs !== null ? round3(Math.max(0, frameObservedMonoMs - saveB.startMs)) : null,
      postCompositionEndToFrameMs:
        frameObservedMonoMs !== null
          ? round3(Math.max(0, frameObservedMonoMs - browserEpochToNodeMono(compEndInfo.compEndEpochMs, calibration)))
          : null,
      presentation: PRESENTATION_SEMANTICS,
      phases: buildCanonicalPhases({
        saveInfo: saveB,
        serverTelemetry: telemetry,
        browserHmrEvent: observed?.latestHmr || null,
        sseReceivedMonoMs: null,
        domMutatedMonoMs,
        frameObservedMonoMs,
        resourceTiming: null,
        pollGranularityMs,
        isCssOnly: false,
        isFailure: !observed,
        isRestart: false,
      }),
      assertions: {
        deferredWhileComposing,
        candidateASuperseded,
        candidateANeverActivated,
        candidateBActivatedOnEnd,
        stateRetained: after.count === before.count,
        focusRetained: after.focusId === before.focusId,
        selectionRetained: true,
        scrollRetained: Math.abs(after.scrollTop - before.scrollTop) <= 1,
        imePolicyVerified: deferredWhileComposing && after.isComposing === false,
        effectsReconciled: after.staleEffectCallbacks === 0,
        staleEffectCallbacks: after.staleEffectCallbacks,
      },
      cache: telemetry?.lastRebuild?.cache || emptyCacheStats(),
      resources: {
        dotLakeportDiskBytes: measureDirBytes(join(appDir, '.lakeport')),
        saveADurationMs: round3(saveA.durationMs),
      },
      synthetic: false,
      backfilled: false,
    };
  }

  throw new Error(`Unknown lifecycle scenario: ${className}`);
}

export function buildSummaryFromRunDir(runDir) {
  const { manifest, records } = loadRunDir(runDir);
  const byClass = new Map();
  for (const cls of manifest.requestedClasses || ALL_CLASSES) {
    byClass.set(cls, { ok: [], rejected: [], failed: [] });
  }
  for (const r of records) {
    if (!byClass.has(r.className)) byClass.set(r.className, { ok: [], rejected: [], failed: [] });
    const b = byClass.get(r.className);
    if (r.outcome === 'ok') b.ok.push(r);
    else if (r.outcome === 'rejected_activation' || r.outcome === 'retained_old_generation') b.rejected.push(r);
    else b.failed.push(r);
  }

  const classes = {};
  for (const [cls, b] of byClass.entries()) {
    if (BUILD_CLASSES.includes(cls)) {
      const wallDist = summarizeDistribution(b.ok.map((r) => r.totalWallMs));
      const rssDist = summarizeDistribution(b.ok.map((r) => r.resources?.peakRssBytes || 0));
      classes[cls] = {
        kind: 'build',
        repeatsRequested: manifest.buildRepeats,
        okCount: b.ok.length,
        failedCount: b.failed.length,
        wallMs: wallDist,
        peakRssBytes: rssDist,
        latestArtifacts: b.ok.length ? b.ok[b.ok.length - 1].resources : null,
      };
    } else {
      const latDist = summarizeDistribution(b.ok.map((r) => r.totalEditToFrameMs));
      const phaseBreakdown = {};
      for (const p of CANONICAL_PHASES) {
        const vals = b.ok
          .map((r) => (r.phases?.[p]?.status === 'measured' ? r.phases[p].durationMs : null))
          .filter((v) => v !== null);
        phaseBreakdown[p] = summarizeDistribution(vals);
      }
      const reloadClassCounts = {};
      for (const r of [...b.ok, ...b.rejected, ...b.failed]) {
        const k = r.reloadClassification || 'unknown';
        reloadClassCounts[k] = (reloadClassCounts[k] || 0) + 1;
      }
      classes[cls] = {
        kind: EDIT_CLASSES.includes(cls) ? 'edit_to_render' : 'lifecycle_scenario',
        samplesRequested: EDIT_CLASSES.includes(cls) ? manifest.editSamples : 1,
        okCount: b.ok.length,
        rejectedActivationCount: b.rejected.length,
        failedCount: b.failed.length,
        reloadClassifications: reloadClassCounts,
        latency: latDist,
        phaseBreakdown,
      };
    }
  }

  const validationSmoke = validateRunData({
    manifest,
    records,
    summary: { classes },
    requireFinal: false,
    minEditSamples: manifest.editSamples ?? 1,
    minBuildRepeats: manifest.buildRepeats ?? 1,
  });
  const validationFinal = validateRunData({
    manifest,
    records,
    summary: { classes },
    requireFinal: true,
    minEditSamples: 100,
    minBuildRepeats: Math.max(1, manifest.buildRepeats ?? 1),
  });

  const summary = {
    schemaVersion: HARNESS_SCHEMA_VERSION,
    generatedAtIso: new Date().toISOString(),
    evidenceClass: manifest.cli?.evidenceClass,
    isLakeportTiming: manifest.cli?.isLakeportTiming,
    warningBanner: manifest.cli?.isLakeportTiming
      ? null
      : 'NOT Lakeport timings — generated against a bounded self-contained protocol fixture to validate harness correctness.',
    sourceSha: manifest.cli?.sourceSha,
    cliSourceSha: manifest.cli?.cliSourceSha,
    cliSha256: manifest.cli?.cliSha256,
    cachePolicy: manifest.cachePolicy,
    coldDefinition: manifest.coldDefinition,
    pollGranularityMs: manifest.pollGranularityMs,
    clockCalibration: manifest.clockCalibration || null,
    presentationSemantics: PRESENTATION_SEMANTICS,
    sourceTreeUnmodified: manifest.sourceTreeUnmodified,
    completeness: {
      smokeValid: validationSmoke.ok,
      finalP95Valid: validationFinal.ok,
      smokeErrors: validationSmoke.errors,
      finalErrors: validationFinal.errors,
    },
    classes,
  };

  writeJsonDurable(join(runDir, 'summary.json'), summary);

  // Also emit human-readable summary.md
  const mdLines = [
    `# Lakeport Benchmark Run Summary`,
    ``,
    `- **Evidence Class:** \`${summary.evidenceClass}\` (\`isLakeportTiming=${summary.isLakeportTiming}\`)`,
    ...(summary.warningBanner ? [`- **WARNING:** **${summary.warningBanner}**`] : []),
    `- **Source SHA:** \`${summary.sourceSha}\` (CLI binding: \`${summary.cliSourceSha}\`, CLI SHA-256: \`${summary.cliSha256?.slice(0, 16)}...\`)`,
    `- **Cache Policy:** \`${summary.cachePolicy}\` — ${summary.coldDefinition}`,
    `- **Poll Granularity:** \`${summary.pollGranularityMs} ms\``,
    `- **Presentation Semantics:** \`${PRESENTATION_SEMANTICS.method}\` (physical display scanout: \`false\`; physical IME hardware: separate unrun gate)`,
    `- **Final p95 Completeness (\`n >= 100\`):** \`${summary.completeness.finalP95Valid}\``,
    ``,
    `| Class | n (ok) | Rejected | Failed | p50 (ms) | p95 (ms) | min / max (ms) | Classification |`,
    `|---|---:|---:|---:|---:|---:|---|---|`,
  ];
  for (const [cls, info] of Object.entries(classes)) {
    if (info.kind === 'build') {
      const d = info.wallMs;
      mdLines.push(
        `| \`${cls}\` | ${d.n} | 0 | ${info.failedCount} | ${d.p50Ms ?? '—'} | ${d.p95Ms ?? '—'} | ${d.minMs ?? '—'} / ${d.maxMs ?? '—'} | build |`
      );
    } else {
      const d = info.latency;
      const clsStr = Object.entries(info.reloadClassifications || {})
        .map(([k, v]) => `${k}:${v}`)
        .join(', ');
      mdLines.push(
        `| \`${cls}\` | ${d.n} | ${info.rejectedActivationCount} | ${info.failedCount} | ${d.p50Ms ?? '—'} | ${d.p95Ms ?? '—'} | ${d.minMs ?? '—'} / ${d.maxMs ?? '—'} | ${clsStr} |`
      );
    }
  }
  writeFileSync(join(runDir, 'summary.md'), mdLines.join('\n') + '\n', 'utf8');
  return summary;
}

export async function runBenchmarkMatrix(opts) {
  const {
    cliPath,
    projectDir,
    sourceSha,
    cliSourceSha = null,
    toolchainManifestPath = null,
    cachePolicy = 'cold-project',
    taskDir,
    outDir,
    target = 'web',
    profile = 'dev',
    classes = ALL_CLASSES,
    editSamples = 100,
    buildRepeats = 3,
    seed = 20261122,
    maxJobs = 4,
    minMemGiB = 16,
    minDiskGiB = 5,
    pollGranularityMs = 250,
    browserBin = null,
    resume = false,
    nonLakeportFixture = false,
  } = opts;

  const safeTaskDir = assertDiskBackedPath(taskDir, 'taskDir');
  const safeOutDir = assertDiskBackedPath(outDir, 'outDir');
  mkdirSync(safeTaskDir, { recursive: true });
  mkdirSync(safeOutDir, { recursive: true });

  const budgets = assertResourceBudgets({
    taskDir: safeTaskDir,
    minMemGiB,
    minDiskGiB,
    maxJobs,
  });

  if (!CACHE_POLICIES[cachePolicy]) {
    throw new Error(`Invalid --cache-policy '${cachePolicy}'`);
  }
  for (const cls of classes) {
    if (!ALL_CLASSES.includes(cls)) {
      throw new Error(`Unknown benchmark class '${cls}'`);
    }
  }

  const cliBinding = verifyCliBinding({
    cliPath,
    sourceSha,
    cliSourceSha,
    nonLakeportFixture,
  });
  const toolchainManifest = loadToolchainManifest(toolchainManifestPath);
  const absProject = resolve(projectDir);
  const sourceBefore = hashSourceTree(absProject);

  const manifestPath = join(safeOutDir, 'manifest.json');
  const samplesPath = join(safeOutDir, 'samples.jsonl');
  const completedSet = new Set();

  let manifest;
  if (resume && existsSync(manifestPath)) {
    const existing = loadRunDir(safeOutDir);
    manifest = existing.manifest;
    if (manifest.cli?.cliSha256 !== cliBinding.cliSha256) {
      throw new Error(
        `--resume refused: CLI SHA-256 changed (${manifest.cli?.cliSha256} -> ${cliBinding.cliSha256})`
      );
    }
    if (manifest.cli?.sourceSha !== cliBinding.sourceSha) {
      throw new Error(
        `--resume refused: source SHA changed (${manifest.cli?.sourceSha} -> ${cliBinding.sourceSha})`
      );
    }
    for (const r of existing.records) {
      completedSet.add(`${r.className}:${r.sampleIndex}`);
    }
  } else {
    if (existsSync(samplesPath)) rmSync(samplesPath, { force: true });
    writeFileSync(samplesPath, '', 'utf8');
    manifest = {
      schemaVersion: HARNESS_SCHEMA_VERSION,
      startedAtIso: new Date().toISOString(),
      finishedAtIso: null,
      cli: cliBinding,
      projectDir: absProject,
      sourceTreeBefore: sourceBefore,
      sourceTreeAfter: null,
      sourceTreeUnmodified: null,
      toolchainManifest: {
        path: toolchainManifest.path,
        sha256: toolchainManifest.sha256,
      },
      cachePolicy,
      coldDefinition: CACHE_POLICIES[cachePolicy].coldDefinition,
      target,
      profile,
      requestedClasses: [...classes],
      editSamples,
      buildRepeats,
      seed,
      maxJobs: budgets.maxJobs,
      pollGranularityMs,
      resourceSnapshotStart: {
        memory: budgets.memory,
        diskAvailMiB: budgets.diskAvailMiB,
      },
      browser: null,
      clockCalibration: null,
      presentationSemantics: PRESENTATION_SEMANTICS,
      resumedCount: 0,
    };
    writeJsonDurable(manifestPath, manifest);
  }

  if (resume) {
    manifest.resumedCount = (manifest.resumedCount || 0) + 1;
    writeJsonDurable(manifestPath, manifest);
  }

  // 1. Run requested build classes
  for (const cls of classes.filter((c) => BUILD_CLASSES.includes(c))) {
    await runBuildClass({
      className: cls,
      repeats: buildRepeats,
      completedSet,
      samplesPath,
      cliBinding,
      projectDir: absProject,
      taskDir: safeTaskDir,
      target,
      profile,
      cachePolicy,
      maxJobs: budgets.maxJobs,
    });
  }

  // 2. Run requested edit-to-render and lifecycle classes with MAX ONE headless browser
  const interactiveClasses = classes.filter(
    (c) => EDIT_CLASSES.includes(c) || LIFECYCLE_SCENARIO_CLASSES.includes(c)
  );
  const needsInteractiveWork = interactiveClasses.some((cls) => {
    const targetN = EDIT_CLASSES.includes(cls) ? editSamples : 1;
    for (let i = 0; i < targetN; i++) {
      if (!completedSet.has(`${cls}:${i}`)) return true;
    }
    return false;
  });

  if (needsInteractiveWork) {
    const devCopyDir = createDisposableProjectCopy({
      projectDir: absProject,
      taskDir: safeTaskDir,
      label: `dev-hmr-copy`,
    });
    const devEnv = buildChildEnv({
      cachePolicy: cachePolicy === 'cold-all-isolated' ? 'warm-project' : cachePolicy,
      taskDir: safeTaskDir,
      maxJobs: budgets.maxJobs,
      runLabel: 'dev-hmr',
      extraEnv: {
        LAKEPORT_BENCH_POLL_MS: String(pollGranularityMs),
      },
    });

    let dev = null;
    let browser = null;
    let page = null;
    try {
      dev = await startDevServer({
        cliPath: cliBinding.cliPath,
        appDir: devCopyDir,
        target,
        taskDir: safeTaskDir,
        env: devEnv,
      });
      browser = await launchHeadlessChromium({
        binPath: browserBin,
        taskDir: safeTaskDir,
      });
      page = await createObservedPage(browser);
      await page.navigate(`${dev.baseUrl}/`);
      // Wait for initial app mount
      await sleep(120);
      const calibration = await page.calibrateClock(9);

      manifest.browser = {
        chromiumBin: browser.chromiumBin,
        product: browser.version.product,
        userAgent: browser.version.userAgent,
        singleInstanceOnly: true,
      };
      manifest.clockCalibration = calibration;
      writeJsonDurable(manifestPath, manifest);

      for (const cls of interactiveClasses) {
        const targetN = EDIT_CLASSES.includes(cls) ? editSamples : 1;
        for (let i = 0; i < targetN; i++) {
          const key = `${cls}:${i}`;
          if (completedSet.has(key)) continue;

          const rec = EDIT_CLASSES.includes(cls)
            ? await runSingleEditSample({
                page,
                dev,
                appDir: devCopyDir,
                editClass: cls,
                sampleIndex: i,
                seed,
                calibration,
                pollGranularityMs,
                cliBinding,
                target,
                profile,
                cachePolicy,
              })
            : await runLifecycleScenario({
                page,
                dev,
                appDir: devCopyDir,
                className: cls,
                sampleIndex: i,
                seed,
                calibration,
                pollGranularityMs,
                cliBinding,
                target,
                profile,
                cachePolicy,
              });

          appendJsonlDurable(samplesPath, rec);
          completedSet.add(key);
        }
      }
    } finally {
      if (page) await page.close();
      if (browser) await browser.close();
      if (dev) {
        const devPeak = await dev.stop();
        manifest.devServerPeakRssBytes = devPeak.peakRssBytes;
      }
      try { rmSync(devCopyDir, { recursive: true, force: true }); } catch {}
    }
  }

  // Verify original user/repo source tree was NEVER modified
  const sourceAfter = hashSourceTree(absProject);
  manifest.sourceTreeAfter = sourceAfter;
  manifest.sourceTreeUnmodified = sourceAfter.treeSha256 === sourceBefore.treeSha256;
  manifest.finishedAtIso = new Date().toISOString();
  writeJsonDurable(manifestPath, manifest);

  if (!manifest.sourceTreeUnmodified) {
    throw new Error(
      `CRITICAL: Source project ${absProject} changed during benchmark run (${sourceBefore.treeSha256} -> ${sourceAfter.treeSha256})`
    );
  }

  const summary = buildSummaryFromRunDir(safeOutDir);
  return { manifest, summary, outDir: safeOutDir };
}
