/**
 * Durable, resumable Lakeport benchmark runner for:
 * - cold_build / warm_build
 * - p50/p95 edit-to-render across CSS, view.lp, Lean logic+proof, target-specific
 * - edit failure retains old checked generation
 * - slow proof retains old checked generation (responsive while checking)
 * - IME composition deferral + supersession (synthetic CDP DOM events, never claimed as physical OS IME)
 * - target restart vs live HMR classification
 *
 * Supports BOTH:
 * - Real Lakeport CLI (`packages/lakeport-cli`) + `window.__LAKEPORT__` (`boot.mjs`)
 * - Bounded self-contained protocol fixture (`--non-lakeport-fixture`, stamped NOT Lakeport timings)
 *
 * Writes every sample durably to `samples.jsonl` immediately on completion so
 * interrupted runs can resume cleanly via `--resume` without synthetic backfill.
 */

import { spawn } from 'node:child_process';
import {
  appendFileSync,
  closeSync,
  existsSync,
  fsyncSync,
  mkdirSync,
  openSync,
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
  killProcessTree,
  measureArtifactBytes,
  measureDirBytes,
  readProcRssKiB,
} from './resources.mjs';
import {
  ALL_CLASSES,
  BROWSER_MEASURABLE_TARGETS,
  BUILD_CLASSES,
  CACHE_POLICIES,
  CANONICAL_PHASES,
  COMPOSITION_COMMIT_TEXT,
  EDIT_CLASSES,
  HARNESS_SCHEMA_VERSION,
  IME_INPUT_SEMANTICS,
  LIFECYCLE_SCENARIO_CLASSES,
  PRESENTATION_SEMANTICS,
  REAL_CLI_DEV_POLL_MS,
  RECEIPT_CAPTURE_MODES,
  SUPPORTED_TARGETS,
  emptyCacheStats,
  makePhaseEntry,
} from './schema.mjs';
import { round3, summarizeDistribution } from './stats.mjs';
import { loadRunDir, validateRunData } from './validator.mjs';
import {
  assertDisjointWorkspacePaths,
  buildChildEnv,
  computeRuntimeAssetsSnapshot,
  createDisposableProjectCopy,
  createImmutableBoundCliCopy,
  getIsolatedCacheDir,
  hashSourceTree,
  loadToolchainManifest,
  resolveExecutionBinding,
  sha256File,
  verifyBoundCliIntegrity,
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

function createCleanupRegistry() {
  const activePids = new Map();
  const cleanupHooks = new Set();
  const disposableDirs = new Set();

  return {
    trackPid(pid, detachedGroup = true) {
      if (Number.isInteger(pid) && pid > 1) activePids.set(pid, detachedGroup);
    },
    untrackPid(pid) {
      activePids.delete(pid);
    },
    trackDir(dirPath) {
      if (dirPath) disposableDirs.add(dirPath);
    },
    untrackDir(dirPath) {
      disposableDirs.delete(dirPath);
    },
    addHook(fn) {
      cleanupHooks.add(fn);
      return () => cleanupHooks.delete(fn);
    },
    async cleanupAll() {
      const hooks = [...cleanupHooks];
      cleanupHooks.clear();
      for (const fn of hooks) {
        try {
          await fn();
        } catch {}
      }
      const pids = [...activePids.entries()];
      activePids.clear();
      await Promise.all(
        pids.map(([pid, detachedGroup]) =>
          killProcessTree(pid, { graceMs: 1500, detachedGroup }).catch(() => {})
        )
      );
      for (const dir of [...disposableDirs]) {
        disposableDirs.delete(dir);
        try {
          rmSync(dir, { recursive: true, force: true });
        } catch {}
      }
    },
  };
}

function runSubprocess({ cmd, args, cwd, env, timeoutMs = 600000, cleanupRegistry = null }) {
  return new Promise((resolvePromise) => {
    const t0 = nodeMonotonicMs();
    const proc = spawn(cmd, args, {
      cwd,
      env,
      stdio: ['ignore', 'pipe', 'pipe'],
      detached: true,
    });
    cleanupRegistry?.trackPid(proc.pid, true);
    const rssTracker = createProcessTreeRssTracker(proc.pid, 40);
    let stdout = '';
    let stderr = '';
    let timedOut = false;

    const timer = setTimeout(() => {
      timedOut = true;
      killProcessTree(proc.pid, { graceMs: 2000, detachedGroup: true }).catch(() => {});
    }, timeoutMs);

    proc.stdout.on('data', (c) => { stdout += c.toString('utf8'); });
    proc.stderr.on('data', (c) => { stderr += c.toString('utf8'); });
    proc.on('close', (code, signal) => {
      clearTimeout(timer);
      cleanupRegistry?.untrackPid(proc.pid);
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

/**
 * Parses BOTH the real Lakeport CLI `build-manifest.json` schema
 * (`phases.lean.pruned_obsolete_artifacts`, `phases.object_cache` object with
 * `{ hits, fast_hits, shared_hits, misses, objects }`, `pipeline.tailwindActive`)
 * and legacy/fixture fields cleanly without fabricating counts.
 */
export function extractCacheStatsFromBuildManifest(bm) {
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

  if (Array.isArray(bm.phases?.lean?.pruned_obsolete_artifacts)) {
    stats.removedArtifacts = bm.phases.lean.pruned_obsolete_artifacts;
  } else if (Array.isArray(bm.phases?.lean?.removed_artifacts)) {
    stats.removedArtifacts = bm.phases.lean.removed_artifacts;
  }

  const oc = bm.phases?.object_cache;
  if (oc && typeof oc === 'object' && !Array.isArray(oc)) {
    // Real Lakeport CLI schema (WasmCache.lean:415-422, 519-536):
    // `shared_hits` is a subset of `hits`.
    const sharedHits = Number(oc.shared_hits || 0);
    const totalHits = Number(oc.hits || 0);
    stats.objSharedHits = sharedHits;
    stats.objHits = Math.max(0, totalHits - sharedHits);
    stats.objMisses = Number(oc.misses || 0);
  } else {
    if (bm.objectCache && typeof bm.objectCache === 'object') {
      stats.objHits = Number(bm.objectCache.hits || 0);
      stats.objMisses = Number(bm.objectCache.misses || 0);
    }
    if (Array.isArray(oc)) {
      let shared = 0;
      for (const row of oc) {
        if (row?.shared_runtime_cache) shared++;
      }
      stats.objSharedHits = shared;
      stats.objHits = Math.max(0, stats.objHits - shared);
    }
  }

  if (typeof bm.phases?.tailwind?.cached === 'boolean') {
    stats.tailwindHit = bm.phases.tailwind.cached;
  } else if (typeof bm.pipeline?.tailwindActive === 'boolean') {
    stats.tailwindHit = bm.pipeline.tailwindActive ? null : false;
  }
  return stats;
}

/**
 * Real Lakeport CLI emits `phase_timings: [{ phase, duration_ms, detail }]`
 * (`Build/Common.lean:226`, `WebBuild.lean:1098`).
 */
export function mapBuildManifestPhaseTimings(bm) {
  const out = {};
  const list = Array.isArray(bm?.phase_timings)
    ? bm.phase_timings
    : Array.isArray(bm?.phaseTimings)
      ? bm.phaseTimings
      : [];
  for (const row of list) {
    if (row && typeof row.phase === 'string' && typeof row.duration_ms === 'number') {
      out[row.phase] = row.duration_ms;
    }
  }
  return out;
}

function removeDirSafe(dirPath, cleanupRegistry = null) {
  if (!dirPath) return;
  cleanupRegistry?.untrackDir(dirPath);
  try {
    rmSync(dirPath, { recursive: true, force: true });
  } catch {}
}

async function runBuildClass({
  className,
  repeats,
  completedSet,
  samplesPath,
  cliBinding,
  executionCliPath = null,
  cliExtraEnv = {},
  revalidateCli = null,
  projectDir,
  taskDir,
  target,
  profile,
  cachePolicy,
  maxJobs,
  cleanupRegistry = null,
}) {
  const effectiveCliPath = executionCliPath || cliBinding.cliPath;
  const isWarm = className === 'warm_build';
  const policyDef = CACHE_POLICIES[cachePolicy];

  // Determine honest per-class policy behavior without silently leaking shared caches:
  // - cold_build: ALWAYS runs on a fresh disposable project copy per repeat.
  //   Under cold-project / cold-all-isolated, shared caches are disabled; under
  //   cold-all-isolated, each repeat gets its own isolated runtime/task cache dir
  //   that is deleted immediately after the repeat.
  // - warm_build:
  //   - warm-shared: unmeasured warmup populates shared caches on a separate copy
  //     (then deleted); each measured repeat runs on a FRESH disposable project copy
  //     with shared caches enabled.
  //   - warm-project: unmeasured warmup builds persistent warmCopyDir; measured repeats
  //     reuse warmCopyDir + untouched shared caches.
  //   - cold-project / cold-all-isolated: warm_build uses a persistent warmCopyDir
  //     with shared caches disabled (and for cold-all-isolated a dedicated per-class
  //     isolated runtime cache dir shared only between warmup and warm_build repeats,
  //     deleted right after), recorded transparently as cachePolicy='warm-project' with
  //     warmScope noting shared caches stayed disabled.
  let warmCopyDir = null;
  let warmClassIsolatedCacheDir = null;
  const effectivePolicy = !isWarm
    ? cachePolicy
    : cachePolicy === 'warm-shared'
      ? 'warm-shared'
      : 'warm-project';
  const warmDisablesShared = isWarm && policyDef.disablesSharedCaches;
  const warmUsesIsolatedRuntime = isWarm && policyDef.usesIsolatedRuntimeCache;

  const buildWarmEnv = (runLabel) => {
    if (warmUsesIsolatedRuntime) {
      return buildChildEnv({
        cachePolicy: 'cold-all-isolated',
        taskDir,
        maxJobs,
        runLabel,
        isolatedCacheDir: warmClassIsolatedCacheDir,
        extraEnv: cliExtraEnv,
      });
    }
    if (warmDisablesShared) {
      return buildChildEnv({
        cachePolicy: 'cold-project',
        taskDir,
        maxJobs,
        runLabel,
        extraEnv: cliExtraEnv,
      });
    }
    return buildChildEnv({
      cachePolicy: effectivePolicy,
      taskDir,
      maxJobs,
      runLabel,
      extraEnv: cliExtraEnv,
    });
  };

  try {
    if (isWarm) {
      if (warmUsesIsolatedRuntime) {
        warmClassIsolatedCacheDir = getIsolatedCacheDir(taskDir, `${className}-isolated`);
        cleanupRegistry?.trackDir(warmClassIsolatedCacheDir);
      }

      if (effectivePolicy === 'warm-shared') {
        const warmupCopyDir = createDisposableProjectCopy({
          projectDir,
          taskDir,
          label: `${className}-shared-warmup`,
        });
        cleanupRegistry?.trackDir(warmupCopyDir);
        try {
          revalidateCli?.(`${className}:shared-warmup`);
          const warmEnv = buildWarmEnv(`${className}-shared-warmup`);
          const warmArgs = ['build', target, warmupCopyDir];
          if (profile === 'release') warmArgs.push('--release');
          const warmRes = await runSubprocess({
            cmd: effectiveCliPath,
            args: warmArgs,
            cwd: warmupCopyDir,
            env: warmEnv,
            cleanupRegistry,
          });
          if (warmRes.exitCode !== 0) {
            throw new Error(
              `Warmup build (warm-shared) failed (exit=${warmRes.exitCode}): ${warmRes.stderr.slice(-500)}`
            );
          }
        } finally {
          removeDirSafe(warmupCopyDir, cleanupRegistry);
        }
      } else {
        warmCopyDir = createDisposableProjectCopy({
          projectDir,
          taskDir,
          label: `${className}-persistent-copy`,
        });
        cleanupRegistry?.trackDir(warmCopyDir);
        revalidateCli?.(`${className}:warmup`);
        const warmEnv = buildWarmEnv(`${className}-warmup`);
        const warmArgs = ['build', target, warmCopyDir];
        if (profile === 'release') warmArgs.push('--release');
        const warmRes = await runSubprocess({
          cmd: effectiveCliPath,
          args: warmArgs,
          cwd: warmCopyDir,
          env: warmEnv,
          cleanupRegistry,
        });
        if (warmRes.exitCode !== 0) {
          throw new Error(
            `Warmup build failed (exit=${warmRes.exitCode}): ${warmRes.stderr.slice(-500)}`
          );
        }
      }
    }

    for (let i = 0; i < repeats; i++) {
      const key = `${className}:${i}`;
      if (completedSet.has(key)) continue;

      const usesFreshCopy = !isWarm || effectivePolicy === 'warm-shared';
      const appDir = usesFreshCopy
        ? createDisposableProjectCopy({
            projectDir,
            taskDir,
            label: `${className}-rep-${i}`,
          })
        : warmCopyDir;
      if (usesFreshCopy) cleanupRegistry?.trackDir(appDir);

      let repeatIsolatedCacheDir = null;
      if (!isWarm && policyDef.usesIsolatedRuntimeCache) {
        repeatIsolatedCacheDir = getIsolatedCacheDir(taskDir, `${className}-rep-${i}`);
        cleanupRegistry?.trackDir(repeatIsolatedCacheDir);
      }

      try {
        revalidateCli?.(`${className}:rep-${i}`);
        const env = isWarm
          ? buildWarmEnv(`${className}-rep-${i}`)
          : buildChildEnv({
              cachePolicy: effectivePolicy,
              taskDir,
              maxJobs,
              runLabel: `${className}-rep-${i}`,
              isolatedCacheDir: repeatIsolatedCacheDir,
              extraEnv: cliExtraEnv,
            });

        const args = ['build', target, appDir];
        if (profile === 'release') args.push('--release');
        const res = await runSubprocess({
          cmd: effectiveCliPath,
          args,
          cwd: appDir,
          env,
          cleanupRegistry,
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
          requestedCachePolicy: cachePolicy,
          cachePolicy: effectivePolicy,
          sharedCachesDisabled: isWarm ? warmDisablesShared : policyDef.disablesSharedCaches,
          isolatedRuntimeCacheUsed: isWarm ? warmUsesIsolatedRuntime : policyDef.usesIsolatedRuntimeCache,
          freshProjectCopyUsed: usesFreshCopy,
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
      } finally {
        if (usesFreshCopy) removeDirSafe(appDir, cleanupRegistry);
        if (repeatIsolatedCacheDir) removeDirSafe(repeatIsolatedCacheDir, cleanupRegistry);
      }
    }
  } finally {
    removeDirSafe(warmCopyDir, cleanupRegistry);
    removeDirSafe(warmClassIsolatedCacheDir, cleanupRegistry);
  }
}

async function startDevServer({
  cliPath,
  appDir,
  target,
  taskDir,
  env,
  timeoutMs = 120000,
  cleanupRegistry = null,
}) {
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
    detached: true,
  });
  cleanupRegistry?.trackPid(proc.pid, true);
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

  let stopped = false;
  const stop = async () => {
    if (stopped) return rssTracker.stop();
    stopped = true;
    const rss = rssTracker.stop();
    if (proc.exitCode === null) {
      await killProcessTree(proc.pid, { graceMs: 3000, detachedGroup: true });
    }
    cleanupRegistry?.untrackPid(proc.pid);
    try { rmSync(readyPortFile, { force: true }); } catch {}
    return rss;
  };

  const deadline = Date.now() + timeoutMs;
  let port = null;
  while (Date.now() < deadline) {
    if (proc.exitCode !== null) {
      await stop();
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
    await stop();
    throw new Error(`Timed out waiting for lakeport dev ready-port-file (${readyPortFile})`);
  }

  const baseUrl = `http://127.0.0.1:${port}`;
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

/**
 * Calls real Lakeport CLI dev server MCP JSON-RPC endpoint (`POST /_lakeport/mcp`,
 * DevEndpoint.lean:607-676) to query `get_errors` / `get_project_metadata` when
 * `/_lakeport/bench-telemetry` is absent.
 */
async function callDevMcpTool(baseUrl, toolName, args = {}) {
  try {
    const res = await fetch(`${baseUrl}/_lakeport/mcp`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        jsonrpc: '2.0',
        id: 1,
        method: 'tools/call',
        params: { name: toolName, arguments: args },
      }),
      signal: AbortSignal.timeout(1500),
    });
    if (!res.ok) return null;
    const payload = await res.json();
    const text = payload?.result?.content?.[0]?.text;
    if (typeof text === 'string') {
      try {
        return JSON.parse(text);
      } catch {
        return { rawText: text };
      }
    }
    return payload?.result || null;
  } catch {
    return null;
  }
}

async function waitForAppReady(page, timeoutMs = 20000) {
  const deadline = Date.now() + timeoutMs;
  let lastState = null;
  while (Date.now() < deadline) {
    try {
      const state = await page.evalJson(`(() => {
        const root = Boolean(document.querySelector('[data-bench-root]'));
        const input = Boolean(document.querySelector('[data-bench-id="bench-input"]'));
        const scroller = Boolean(document.querySelector('[data-bench-id="bench-scroll"]'));
        const stateEl = Boolean(document.querySelector('[data-bench-state]'));
        const incBtn = Boolean(document.querySelector('[data-bench-inc]'));
        const styleProbe = Boolean(document.querySelector('[data-bench-style-probe]'));
        const viewMarker = Boolean(document.querySelector('[data-bench-view-marker]'));
        const logicTag = Boolean(document.querySelector('[data-bench-logic-tag]'));
        const hasFixture = Boolean(window.__LP_BENCH_APP__);
        const hasLakeport = Boolean(window.__LAKEPORT__ && window.__LAKEPORT__.session && window.__LAKEPORT__.session.started);
        const obs = window.__LP_BENCH_OBSERVER__;
        if (obs && typeof obs.recordCurrentMarkers === 'function') obs.recordCurrentMarkers();
        return {
          readyState: document.readyState,
          root, input, scroller, stateEl, incBtn, styleProbe, viewMarker, logicTag,
          hasFixture, hasLakeport,
          ready: root && input && scroller && stateEl && incBtn && styleProbe && viewMarker && logicTag && (hasFixture || hasLakeport),
        };
      })()`);
      lastState = state;
      if (state?.ready) return state;
    } catch {}
    await sleep(50);
  }
  throw new Error(
    `App did not mount required Lakeport benchmark conformance probes within ${timeoutMs}ms. ` +
      `Ensure --project points to a conformance fixture (e.g. examples/benchmark-conformance). ` +
      `Last probe state: ${JSON.stringify(lastState)}`
  );
}

async function setupAndSnapshotInteractiveState(page, sampleIndex) {
  const snap = await page.evalJson(`(async () => {
    const incBtn = document.querySelector('[data-bench-inc]');
    if (incBtn) incBtn.click();
    await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(() => r())));

    const input = document.querySelector('[data-bench-id="bench-input"]');
    if (input) {
      input.focus();
      if (!input.value || input.value.length < 8) {
        input.value = 'lakeport-state-probe';
        input.dispatchEvent(new InputEvent('input', {
          bubbles: true,
          inputType: 'insertText',
          data: input.value,
        }));
        await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(() => r())));
        input.focus();
      }
      if (typeof input.setSelectionRange === 'function') {
        input.setSelectionRange(2, 8, 'forward');
      }
    }
    const scroller = document.querySelector('[data-bench-id="bench-scroll"]');
    const targetScrollTop = 96 + ((${sampleIndex} % 5) * 16);
    if (scroller) {
      scroller.scrollTop = targetScrollTop;
      scroller.scrollLeft = 14;
    }

    const fixtureApp = window.__LP_BENCH_APP__ || null;
    const lpSession = window.__LAKEPORT__ || null;
    const runtimeKind = fixtureApp ? 'fixture-bench-app' : (lpSession ? 'lakeport-boot-session' : 'none');
    const obs = window.__LP_BENCH_OBSERVER__ || null;
    if (obs && typeof obs.recordCurrentMarkers === 'function') obs.recordCurrentMarkers();
    const styleProbe = document.querySelector('[data-bench-style-probe]');
    const activeEl = document.activeElement;
    const rawFocusId = activeEl?.getAttribute?.('data-bench-id') || activeEl?.id || null;
    const focusId = rawFocusId && rawFocusId !== 'BODY' && rawFocusId !== 'HTML' ? rawFocusId : null;

    const countText = document.querySelector('[data-bench-state]')?.textContent?.trim() ?? '';
    const parsedCount = Number(countText);
    const stepText = document.querySelector('[data-bench-step-delta]')?.textContent?.trim() ?? '';
    const parsedStep = Number(stepText);

    const hmrWasmSwaps = lpSession ? Number(lpSession.hmrWasmSwaps || 0) : null;
    const generation = fixtureApp
      ? fixtureApp.getState().generation
      : (lpSession ? (1 + Number(lpSession.hmrWasmSwaps ?? 0)) : null);
    const isComposing = fixtureApp
      ? Boolean(fixtureApp.getState().isComposing)
      : (lpSession && typeof lpSession.renderer?.isComposing === 'function'
          ? Boolean(lpSession.renderer.isComposing())
          : null);
    const staleEffectCallbacks = fixtureApp
      ? fixtureApp.getState().staleEffectCallbacks
      : (lpSession ? ((lpSession.terminal || lpSession.lastRefusal) ? 1 : 0) : null);
    const activeEffectsBound = fixtureApp
      ? fixtureApp.getState().activeEffectsBound
      : (lpSession
          ? (typeof lpSession.effectsInFlight === 'boolean'
              ? (lpSession.effectsInFlight ? 1 : 0)
              : Number(lpSession.effectsInFlight?.size || 0))
          : null);

    return {
      runtimeKind,
      runtimeDetected: runtimeKind !== 'none',
      navId: obs?.state?.navId || null,
      count: fixtureApp ? fixtureApp.getState().count : (Number.isFinite(parsedCount) ? parsedCount : null),
      stepDelta: fixtureApp ? (fixtureApp.getState().stepDelta || 1) : (Number.isFinite(parsedStep) && parsedStep > 0 ? parsedStep : 1),
      generation,
      hmrWasmSwaps,
      focusId,
      selStart: input ? input.selectionStart : null,
      selEnd: input ? input.selectionEnd : null,
      selDir: input ? input.selectionDirection : null,
      inputValue: input ? input.value : null,
      scrollTop: scroller ? scroller.scrollTop : null,
      scrollLeft: scroller ? scroller.scrollLeft : null,
      isComposing,
      staleEffectCallbacks,
      effectRebindCount: fixtureApp ? fixtureApp.getState().effectRebindCount : hmrWasmSwaps,
      activeEffectsBound,
      sseCount: obs ? obs.state.sseEvents.length : 0,
      hmrEventCount: obs ? obs.state.hmrEvents.length : 0,
      computedBg: styleProbe ? getComputedStyle(styleProbe).backgroundColor : null,
      viewMarker: document.querySelector('[data-bench-view-marker]')?.textContent?.trim() || null,
      logicTag: document.querySelector('[data-bench-logic-tag]')?.textContent?.trim() || null,
      docTitle: document.title || '',
      perfNow: performance.now(),
    };
  })()`);

  if (!snap.runtimeDetected) {
    throw new Error('Benchmark probe error: neither window.__LAKEPORT__ nor window.__LP_BENCH_APP__ is present');
  }
  if (!snap.focusId) {
    throw new Error('Benchmark probe error: failed to focus [data-bench-id="bench-input"] before edit');
  }
  if (!(typeof snap.selStart === 'number' && typeof snap.selEnd === 'number' && snap.selEnd > snap.selStart)) {
    throw new Error(`Benchmark probe error: failed to establish non-empty selection on bench-input (${snap.selStart}..${snap.selEnd})`);
  }
  if (!(typeof snap.scrollTop === 'number' && snap.scrollTop > 0)) {
    throw new Error(`Benchmark probe error: [data-bench-id="bench-scroll"] is not scrollable (scrollTop=${snap.scrollTop})`);
  }
  if (!(typeof snap.count === 'number' && snap.count > 0)) {
    throw new Error(`Benchmark probe error: clicking [data-bench-inc] did not produce non-zero state count (${snap.count})`);
  }
  return snap;
}

async function readCurrentPageState(page) {
  return page.evalJson(`(() => {
    const input = document.querySelector('[data-bench-id="bench-input"]');
    const scroller = document.querySelector('[data-bench-id="bench-scroll"]');
    const fixtureApp = window.__LP_BENCH_APP__ || null;
    const lpSession = window.__LAKEPORT__ || null;
    const runtimeKind = fixtureApp ? 'fixture-bench-app' : (lpSession ? 'lakeport-boot-session' : 'none');
    const obs = window.__LP_BENCH_OBSERVER__ || null;
    if (obs && typeof obs.recordCurrentMarkers === 'function') obs.recordCurrentMarkers();
    const styleProbe = document.querySelector('[data-bench-style-probe]');
    const activeEl = document.activeElement;
    const rawFocusId = activeEl?.getAttribute?.('data-bench-id') || activeEl?.id || null;
    const focusId = rawFocusId && rawFocusId !== 'BODY' && rawFocusId !== 'HTML' ? rawFocusId : null;

    const countText = document.querySelector('[data-bench-state]')?.textContent?.trim() ?? '';
    const parsedCount = Number(countText);
    const stepText = document.querySelector('[data-bench-step-delta]')?.textContent?.trim() ?? '';
    const parsedStep = Number(stepText);

    const hmrWasmSwaps = lpSession ? Number(lpSession.hmrWasmSwaps || 0) : null;
    const generation = fixtureApp
      ? fixtureApp.getState().generation
      : (lpSession ? (1 + Number(lpSession.hmrWasmSwaps ?? 0)) : null);
    const isComposing = fixtureApp
      ? Boolean(fixtureApp.getState().isComposing)
      : (lpSession && typeof lpSession.renderer?.isComposing === 'function'
          ? Boolean(lpSession.renderer.isComposing())
          : null);
    const staleEffectCallbacks = fixtureApp
      ? fixtureApp.getState().staleEffectCallbacks
      : (lpSession ? ((lpSession.terminal || lpSession.lastRefusal) ? 1 : 0) : null);
    const activeEffectsBound = fixtureApp
      ? fixtureApp.getState().activeEffectsBound
      : (lpSession
          ? (typeof lpSession.effectsInFlight === 'boolean'
              ? (lpSession.effectsInFlight ? 1 : 0)
              : Number(lpSession.effectsInFlight?.size || 0))
          : null);

    return {
      runtimeKind,
      runtimeDetected: runtimeKind !== 'none',
      navId: obs?.state?.navId || null,
      bootEpochMs: obs?.state?.bootEpochMs || null,
      count: fixtureApp ? fixtureApp.getState().count : (Number.isFinite(parsedCount) ? parsedCount : null),
      stepDelta: fixtureApp ? (fixtureApp.getState().stepDelta || 1) : (Number.isFinite(parsedStep) && parsedStep > 0 ? parsedStep : 1),
      generation,
      hmrWasmSwaps,
      focusId,
      selStart: input ? input.selectionStart : null,
      selEnd: input ? input.selectionEnd : null,
      selDir: input ? input.selectionDirection : null,
      inputValue: input ? input.value : null,
      scrollTop: scroller ? scroller.scrollTop : null,
      scrollLeft: scroller ? scroller.scrollLeft : null,
      isComposing,
      staleEffectCallbacks,
      effectRebindCount: fixtureApp ? fixtureApp.getState().effectRebindCount : hmrWasmSwaps,
      activeEffectsBound,
      deferredSupersededCount: fixtureApp ? fixtureApp.getState().deferredSupersededCount : null,
      activatedTags: fixtureApp ? [...fixtureApp.getState().activatedTags] : [],
      observedViewMarkers: obs ? [...obs.state.observedViewMarkers] : [],
      observedLogicTags: obs ? [...obs.state.observedLogicTags] : [],
      sseEvents: obs ? obs.state.sseEvents : [],
      hmrEvents: obs ? obs.state.hmrEvents : [],
      computedBg: styleProbe ? getComputedStyle(styleProbe).backgroundColor : null,
      viewMarker: document.querySelector('[data-bench-view-marker]')?.textContent?.trim() || null,
      logicTag: document.querySelector('[data-bench-logic-tag]')?.textContent?.trim() || null,
      docTitle: document.title || '',
      pageErrors: obs ? obs.state.pageErrors : [],
      lastRefusal: lpSession?.lastRefusal ? String(lpSession.lastRefusal) : null,
      terminal: Boolean(lpSession?.terminal),
    };
  })()`);
}

function makeRetentionEvidence(before, after, extra = {}) {
  return {
    runtimeDetected: Boolean(before?.runtimeDetected && after?.runtimeDetected),
    runtimeKind: after?.runtimeKind || before?.runtimeKind || 'none',
    countBefore: before?.count ?? null,
    countAfter: after?.count ?? null,
    focusBeforeId: before?.focusId ?? null,
    focusAfterId: after?.focusId ?? null,
    selectionBefore: {
      start: before?.selStart ?? null,
      end: before?.selEnd ?? null,
      dir: before?.selDir ?? null,
    },
    selectionAfter: {
      start: after?.selStart ?? null,
      end: after?.selEnd ?? null,
      dir: after?.selDir ?? null,
    },
    scrollBefore: {
      top: before?.scrollTop ?? null,
      left: before?.scrollLeft ?? null,
    },
    scrollAfter: {
      top: after?.scrollTop ?? null,
      left: after?.scrollLeft ?? null,
    },
    composingBefore: before?.isComposing ?? null,
    composingAfter: after?.isComposing ?? null,
    ...extra,
  };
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

  // Server-side phases from structured dev telemetry (or honest unavailable_from_cli)
  const srv = serverTelemetry?.lastRebuild || null;
  const hasTopTelemetry =
    serverTelemetry &&
    typeof serverTelemetry === 'object' &&
    typeof serverTelemetry.epoch === 'number' &&
    serverTelemetry.epoch > 0;
  const detectMs =
    srv && typeof srv.detectMs === 'number' && Number.isFinite(srv.detectMs)
      ? srv.detectMs
      : hasTopTelemetry && typeof serverTelemetry.detectMs === 'number' && Number.isFinite(serverTelemetry.detectMs)
        ? serverTelemetry.detectMs
        : null;
  if (detectMs !== null) {
    phases.detect = makePhaseEntry({
      durationMs: round3(Math.max(0, detectMs)),
      status: 'measured',
      source: 'dev-server-telemetry',
      note: `watcher pollGranularityMs=${serverTelemetry?.pollIntervalMs ?? pollGranularityMs}`,
    });
  } else {
    phases.detect = makePhaseEntry({
      durationMs: null,
      status: 'unavailable_from_cli',
      source: 'dev-server-poll-bound',
      note: `CLI did not emit detect timestamp; bounded by watcher pollGranularityMs=${pollGranularityMs}`,
    });
  }

  const topPhaseFallback = {
    analyze: hasTopTelemetry ? serverTelemetry.transpileMs : null,
    check: hasTopTelemetry ? serverTelemetry.leanMs : null,
    compile: hasTopTelemetry ? serverTelemetry.codegenMs : null,
    link: hasTopTelemetry ? serverTelemetry.wasmMs : null,
  };

  const mapServerPhase = (key, applicable = true) => {
    if (!applicable) {
      return makePhaseEntry({
        durationMs: 0,
        status: 'not_applicable',
        source: isCssOnly ? 'css-fast-path' : 'scenario-not-applicable',
      });
    }
    const val =
      typeof srv?.phases?.[key] === 'number' && Number.isFinite(srv.phases[key])
        ? srv.phases[key]
        : typeof topPhaseFallback[key] === 'number' && Number.isFinite(topPhaseFallback[key])
          ? topPhaseFallback[key]
          : null;
    if (val !== null) {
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
      durationMs: typeof browserHmrEvent?.instantiateMs === 'number' ? round3(Math.max(0, browserHmrEvent.instantiateMs)) : null,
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
  const timeoutMs = cliBinding.isLakeportTiming ? 300000 : 60000;
  const deadline = Date.now() + timeoutMs;
  let observed = null;

  while (Date.now() < deadline) {
    let check = null;
    try {
      check = await page.evalJson(`(async () => {
      if (!document.documentElement || !document.body) return { matched: false };
      const obs = window.__LP_BENCH_OBSERVER__;
      if (obs && typeof obs.recordCurrentMarkers === 'function') obs.recordCurrentMarkers();
      const styleProbe = document.querySelector('[data-bench-style-probe]');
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
        const expectedTitle = ${JSON.stringify(plan.expectedPageTitle || null)};
        const lpSession = window.__LAKEPORT__ || null;
        const hasRuntime = Boolean(window.__LP_BENCH_APP__) || Boolean(lpSession?.session?.started);
        const ready = document.readyState === 'complete' && Boolean(document.querySelector('[data-bench-root]')) && hasRuntime;
        const beforeSwaps = ${JSON.stringify(before.hmrWasmSwaps)};
        const wasmSwapped = Boolean(
          lpSession &&
          typeof beforeSwaps === 'number' &&
          Number(lpSession.hmrWasmSwaps || 0) > beforeSwaps
        );
        matched = ready && (
          targetToken === expectedTok ||
          (expectedTitle && document.title === expectedTitle) ||
          (navId !== null && navId !== ${JSON.stringify(before.navId)}) ||
          wasmSwapped
        );
      }
      if (!matched) return { matched: false };

      const markerTsKey =
        kind === 'wasm' && ${JSON.stringify(plan.expectedViewText || null)}
          ? 'view:' + ${JSON.stringify(plan.expectedViewText || null)}
          : kind === 'wasm' && ${JSON.stringify(plan.expectedLogicTag || null)}
            ? 'logic:' + ${JSON.stringify(plan.expectedLogicTag || null)}
            : null;
      const observedMarkerTs = markerTsKey ? obs?.state?.markerTimestamps?.[markerTsKey] : null;
      const domMutatedEpochMs = observedMarkerTs || (obs ? obs.nowEpochMs() : (performance.timeOrigin + performance.now()));

      const frame = obs
        ? await obs.awaitDoubleRafFrame()
        : await new Promise((res) => requestAnimationFrame(() => requestAnimationFrame(() => {
            const t = performance.timeOrigin + performance.now();
            res({ raf1EpochMs: t, raf2EpochMs: t, observedEpochMs: t });
          })));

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
        ? (obs.findLatestResourceTiming(kind === 'css' ? '.css' : '.wasm', ${before.perfNow}) ||
           obs.findLatestResourceTiming(kind === 'css' ? 'bundle.css' : 'app_lp2', ${before.perfNow}))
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
  const retentionEvidence = makeRetentionEvidence(before, after);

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
      retentionEvidence,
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

  const stateRetained = wasFullRestart
    ? false
    : typeof before.count === 'number' && before.count > 0 && after.count === before.count;
  const focusRetained = wasFullRestart
    ? false
    : Boolean(before.focusId) && after.focusId === before.focusId;
  const selectionRetained = wasFullRestart
    ? false
    : typeof before.selStart === 'number' &&
      typeof before.selEnd === 'number' &&
      before.selEnd > before.selStart &&
      after.selStart === before.selStart &&
      after.selEnd === before.selEnd;
  const scrollRetained = wasFullRestart
    ? false
    : typeof before.scrollTop === 'number' &&
      before.scrollTop > 0 &&
      typeof after.scrollTop === 'number' &&
      Math.abs(after.scrollTop - before.scrollTop) <= 1 &&
      Math.abs((after.scrollLeft ?? 0) - (before.scrollLeft ?? 0)) <= 1;
  const imePolicyVerified = after.isComposing === false;
  const effectsReconciled = wasFullRestart
    ? after.staleEffectCallbacks === 0 && !after.terminal && !after.lastRefusal
    : after.staleEffectCallbacks === 0 &&
      !after.terminal &&
      !after.lastRefusal &&
      (editClass === 'edit_css'
        ? after.generation === before.generation
        : after.generation === before.generation + 1 &&
          (after.runtimeKind === 'fixture-bench-app'
            ? after.effectRebindCount >= before.effectRebindCount + 1
            : true));

  const allLiveOk =
    stateRetained &&
    focusRetained &&
    selectionRetained &&
    scrollRetained &&
    imePolicyVerified &&
    effectsReconciled &&
    after.pageErrors.length === 0;

  const samplePassed =
    editClass === 'edit_target_specific'
      ? (wasFullRestart ? after.staleEffectCallbacks === 0 && after.pageErrors.length === 0 : allLiveOk)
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
    retentionEvidence,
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
    const prevLogLen = dev.logLines.length;
    const saveInfo = writeFileSyncDurable(plan.targetFile, plan.nextContent);

    // Wait for dev server to record failed rebuild via either:
    // 1. Fixture /_lakeport/bench-telemetry failedRebuilds counter
    // 2. Real CLI MCP POST /_lakeport/mcp get_errors (buildStatus === 'error' or non-empty diagnostics)
    // 3. Real CLI dev server stderr log mentioning rebuild failure
    const failTimeoutMs = cliBinding.isLakeportTiming ? 300000 : 30000;
    const deadline = Date.now() + failTimeoutMs;
    let telemetry = null;
    let failureObserved = false;
    let failureSource = null;
    while (Date.now() < deadline) {
      telemetry = await fetchDevTelemetry(dev.baseUrl);
      if (telemetry && telemetry.failedRebuilds > prevFailureCount) {
        failureObserved = true;
        failureSource = 'bench-telemetry';
        break;
      }
      const mcpErrors = await callDevMcpTool(dev.baseUrl, 'get_errors');
      if (
        mcpErrors &&
        (mcpErrors.buildStatus === 'error' ||
          (Array.isArray(mcpErrors.compilerDiagnostics) && mcpErrors.compilerDiagnostics.length > 0))
      ) {
        failureObserved = true;
        failureSource = 'mcp-get_errors';
        break;
      }
      const newLogs = dev.logLines.slice(prevLogLen);
      if (newLogs.some((l) => /rebuild failed|\[hmr\].*error|build failed/i.test(l.line))) {
        failureObserved = true;
        failureSource = 'dev-stderr';
        break;
      }
      await sleep(35);
    }

    // First snapshot interactive state BEFORE clicking button so focus/selection/scroll
    // retention across the failed rebuild is genuinely measured (not disturbed by button click).
    const afterFailPreClick = await readCurrentPageState(page);

    // Now exercise old generation interactively to prove it remains alive and responsive!
    const clickAfterFail = await page.evalJson(`(async () => {
      const btn = document.querySelector('[data-bench-inc]');
      if (btn) btn.click();
      await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(() => r())));
      const fixtureApp = window.__LP_BENCH_APP__ || null;
      const lpSession = window.__LAKEPORT__ || null;
      const countText = document.querySelector('[data-bench-state]')?.textContent?.trim() ?? '';
      const parsedCount = Number(countText);
      const generation = fixtureApp
        ? fixtureApp.getState().generation
        : (lpSession ? (1 + Number(lpSession.hmrWasmSwaps ?? 0)) : null);
      return {
        count: fixtureApp ? fixtureApp.getState().count : (Number.isFinite(parsedCount) ? parsedCount : null),
        generation,
      };
    })()`);

    // Restore valid source cleanly so subsequent scenarios run on clean code
    writeFileSyncDurable(plan.targetFile, plan.originalContent);
    // Wait for clean rebuild to clear any error state (and settle post-recovery Wasm swap on real CLI)
    const recoverTimeoutMs = cliBinding.isLakeportTiming ? 300000 : 30000;
    const recoverDeadline = Date.now() + recoverTimeoutMs;
    if (cliBinding.isLakeportTiming) {
      await sleep(Math.max(150, pollGranularityMs + 50));
    }
    while (Date.now() < recoverDeadline) {
      const mcpErrors = await callDevMcpTool(dev.baseUrl, 'get_errors');
      if (!mcpErrors || mcpErrors.buildStatus === 'ok') {
        await sleep(Math.max(80, pollGranularityMs * 2));
        break;
      }
      await sleep(75);
    }

    const oldGenerationRetained =
      afterFailPreClick.generation === before.generation &&
      clickAfterFail.generation === before.generation;
    const expectedAfterClick = before.count + (before.stepDelta || 1);
    const oldAppResponsive = clickAfterFail.count === expectedAfterClick;
    const stateRetained = afterFailPreClick.count === before.count && oldAppResponsive;
    const focusRetained =
      Boolean(before.focusId) && afterFailPreClick.focusId === before.focusId;
    const selectionRetained =
      typeof before.selStart === 'number' &&
      typeof before.selEnd === 'number' &&
      before.selEnd > before.selStart &&
      afterFailPreClick.selStart === before.selStart &&
      afterFailPreClick.selEnd === before.selEnd;
    const scrollRetained =
      typeof before.scrollTop === 'number' &&
      before.scrollTop > 0 &&
      typeof afterFailPreClick.scrollTop === 'number' &&
      Math.abs(afterFailPreClick.scrollTop - before.scrollTop) <= 1;
    const imePolicyVerified = afterFailPreClick.isComposing === false;
    const effectsReconciled =
      afterFailPreClick.staleEffectCallbacks === 0 &&
      !afterFailPreClick.terminal &&
      !afterFailPreClick.lastRefusal;

    const scenarioPassed =
      failureObserved &&
      oldGenerationRetained &&
      oldAppResponsive &&
      stateRetained &&
      focusRetained &&
      selectionRetained &&
      scrollRetained &&
      imePolicyVerified &&
      effectsReconciled;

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
      outcome: scenarioPassed ? 'rejected_activation' : 'failed',
      reloadClassification: 'retained_old_generation',
      generationBefore: before.generation,
      generationAfter: clickAfterFail.generation,
      saveStartMs: round3(saveInfo.startMs),
      frameObservedMs: null,
      totalEditToFrameMs: null,
      presentation: PRESENTATION_SEMANTICS,
      retentionEvidence: makeRetentionEvidence(before, afterFailPreClick, {
        countAfterInteractiveClick: clickAfterFail.count,
        failureSource,
      }),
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
        focusRetained,
        selectionRetained,
        scrollRetained,
        imePolicyVerified,
        effectsReconciled,
        staleEffectCallbacks: afterFailPreClick.staleEffectCallbacks,
        rejectedActivationRecorded: failureObserved,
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
    // Wait past watcher poll granularity so slow proof is actively running on the dev server, then probe live app
    const midDelayMs = cliBinding.isLakeportTiming
      ? Math.min(1200, Math.max(350, pollGranularityMs + 150))
      : 120;
    await sleep(midDelayMs);
    const midCheck = await page.evalJson(`(async () => {
      const btn = document.querySelector('[data-bench-inc]');
      if (btn) btn.click();
      await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(() => r())));
      const fixtureApp = window.__LP_BENCH_APP__ || null;
      const lpSession = window.__LAKEPORT__ || null;
      const countText = document.querySelector('[data-bench-state]')?.textContent?.trim() ?? '';
      const parsedCount = Number(countText);
      const generation = fixtureApp
        ? fixtureApp.getState().generation
        : (lpSession ? (1 + Number(lpSession.hmrWasmSwaps ?? 0)) : null);
      const logicTag = document.querySelector('[data-bench-logic-tag]')?.textContent?.trim() || null;

      // Restore input focus/selection after clicking increment button so post-swap retention is genuinely verified.
      const input = document.querySelector('[data-bench-id="bench-input"]');
      if (input) {
        input.focus();
        if (typeof input.setSelectionRange === 'function') {
          input.setSelectionRange(${before.selStart}, ${before.selEnd}, 'forward');
        }
      }
      return {
        count: fixtureApp ? fixtureApp.getState().count : (Number.isFinite(parsedCount) ? parsedCount : null),
        generation,
        logicTag,
      };
    })()`);

    const oldGenerationActiveDuringSlowCheck = midCheck.generation === before.generation;
    const oldAppResponsiveDuringSlowCheck = midCheck.count === before.count + (before.stepDelta || 1);
    const noUnprovedIntermediateActivation = midCheck.logicTag !== plan.expectedLogicTag;

    // Now wait for the checked slow proof to complete & activate cleanly
    const deadline = Date.now() + (cliBinding.isLakeportTiming ? 300000 : 60000);
    let observed = null;
    while (Date.now() < deadline) {
      const check = await page.evalJson(`(async () => {
        const obs = window.__LP_BENCH_OBSERVER__;
        if (obs && typeof obs.recordCurrentMarkers === 'function') obs.recordCurrentMarkers();
        const tag = document.querySelector('[data-bench-logic-tag]')?.textContent?.trim() || null;
        if (tag !== ${JSON.stringify(plan.expectedLogicTag)}) return { matched: false };
        const observedMarkerTs = obs?.state?.markerTimestamps?.['logic:' + tag] || null;
        const domMutatedEpochMs = observedMarkerTs || obs.nowEpochMs();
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

    await sleep(30);
    const after = await readCurrentPageState(page);
    const telemetry = await fetchDevTelemetry(dev.baseUrl);
    const domMutatedMonoMs = observed ? browserEpochToNodeMono(observed.domMutatedEpochMs, calibration) : null;
    const frameObservedMonoMs = observed ? browserEpochToNodeMono(observed.frameObservedEpochMs, calibration) : null;

    const stateRetained = after.count === midCheck.count;
    const focusRetained = Boolean(before.focusId) && after.focusId === before.focusId;
    const selectionRetained =
      after.selStart === before.selStart && after.selEnd === before.selEnd;
    const scrollRetained =
      typeof before.scrollTop === 'number' &&
      before.scrollTop > 0 &&
      typeof after.scrollTop === 'number' &&
      Math.abs(after.scrollTop - before.scrollTop) <= 1;
    const imePolicyVerified = after.isComposing === false;
    const effectsReconciled =
      after.staleEffectCallbacks === 0 && !after.terminal && !after.lastRefusal;

    const ok =
      Boolean(observed) &&
      oldGenerationActiveDuringSlowCheck &&
      oldAppResponsiveDuringSlowCheck &&
      noUnprovedIntermediateActivation &&
      stateRetained &&
      focusRetained &&
      selectionRetained &&
      scrollRetained &&
      imePolicyVerified &&
      effectsReconciled &&
      after.generation === before.generation + 1;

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
      retentionEvidence: makeRetentionEvidence(before, after, {
        countDuringSlowCheck: midCheck.count,
      }),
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
        stateRetained,
        focusRetained,
        selectionRetained,
        scrollRetained,
        imePolicyVerified,
        effectsReconciled,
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
    // 1. Start synthetic CDP DOM IME composition (explicitly tagged non-physical-OS-IME)
    await page.evalJson(`(() => {
      const input = document.querySelector('[data-bench-id="bench-input"]');
      input.focus();
      input.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true, data: 'にほ' }));
      input.value = 'にほ';
      input.dispatchEvent(new InputEvent('input', { bubbles: true, isComposing: true, data: 'にほ' }));
    })()`);

    // 2. Write candidate A and wait until browser SSE receives a wasm candidate event
    const countWasmSse = (evts) =>
      (Array.isArray(evts) ? evts : []).filter((e) => e?.parsed?.type === 'wasm').length;
    const compTimeoutMs = cliBinding.isLakeportTiming ? 300000 : 30000;
    const sseBeforeA = countWasmSse((await readCurrentPageState(page)).sseEvents);
    const saveA = writeFileSyncDurable(plan.targetFile, plan.nextContentA);
    const waitWasmSse = async (targetCount) => {
      const dl = Date.now() + compTimeoutMs;
      while (Date.now() < dl) {
        const cur = await readCurrentPageState(page);
        if (countWasmSse(cur.sseEvents) >= targetCount) return cur;
        await sleep(20);
      }
      throw new Error(`Timed out waiting for wasm SSE event #${targetCount}`);
    };
    const afterSseA = await waitWasmSse(sseBeforeA + 1);
    const deferredDuringA =
      afterSseA.generation === before.generation &&
      afterSseA.viewMarker !== plan.expectedViewTextA &&
      afterSseA.isComposing === true;

    // 3. Write candidate B while STILL composing so B supersedes A
    const saveB = writeFileSyncDurable(plan.targetFile, plan.nextContentB);
    const afterSseB = await waitWasmSse(countWasmSse(afterSseA.sseEvents) + 1);
    const deferredDuringB =
      afterSseB.generation === before.generation &&
      afterSseB.viewMarker !== plan.expectedViewTextB &&
      afterSseB.isComposing === true;

    // 4. End synthetic composition -> ONLY candidate B should activate
    const compEndInfo = await page.evalJson(`(async () => {
      const input = document.querySelector('[data-bench-id="bench-input"]');
      input.value = ${JSON.stringify(COMPOSITION_COMMIT_TEXT)};
      if (typeof input.setSelectionRange === 'function') {
        input.setSelectionRange(input.value.length, input.value.length);
      }
      input.dispatchEvent(new CompositionEvent('compositionend', { bubbles: true, data: ${JSON.stringify(COMPOSITION_COMMIT_TEXT)} }));
      return { compEndEpochMs: performance.timeOrigin + performance.now() };
    })()`);

    const dl = Date.now() + compTimeoutMs;
    let observed = null;
    while (Date.now() < dl) {
      const check = await page.evalJson(`(async () => {
        const obs = window.__LP_BENCH_OBSERVER__;
        if (obs && typeof obs.recordCurrentMarkers === 'function') obs.recordCurrentMarkers();
        const view = document.querySelector('[data-bench-view-marker]')?.textContent?.trim() || null;
        if (view !== ${JSON.stringify(plan.expectedViewTextB)}) return { matched: false };
        const observedMarkerTs = obs?.state?.markerTimestamps?.['view:' + view] || null;
        const domMutatedEpochMs = observedMarkerTs || obs.nowEpochMs();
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
    const candidateANeverActivated =
      !after.activatedTags.includes(plan.expectedViewTextA) &&
      !after.observedViewMarkers.includes(plan.expectedViewTextA);
    const candidateBActivatedOnEnd = Boolean(observed) && after.viewMarker === plan.expectedViewTextB;
    const candidateASuperseded =
      after.runtimeKind === 'fixture-bench-app'
        ? after.deferredSupersededCount >= 1
        : countWasmSse(afterSseB.sseEvents) >= countWasmSse(afterSseA.sseEvents) + 1 &&
          after.generation === before.generation + 1 &&
          candidateANeverActivated &&
          candidateBActivatedOnEnd;

    const stateRetained = after.count === before.count;
    const focusRetained = Boolean(before.focusId) && after.focusId === before.focusId;
    const selectionRetained =
      after.inputValue === COMPOSITION_COMMIT_TEXT &&
      Number.isSafeInteger(after.selStart) &&
      Number.isSafeInteger(after.selEnd) &&
      after.selStart >= 0 &&
      after.selEnd >= after.selStart &&
      after.selEnd <= COMPOSITION_COMMIT_TEXT.length;
    const scrollRetained =
      typeof before.scrollTop === 'number' &&
      before.scrollTop > 0 &&
      typeof after.scrollTop === 'number' &&
      Math.abs(after.scrollTop - before.scrollTop) <= 1;
    const imePolicyVerified = deferredWhileComposing && after.isComposing === false;
    const effectsReconciled =
      after.staleEffectCallbacks === 0 && !after.terminal && !after.lastRefusal;

    const ok =
      deferredWhileComposing &&
      candidateASuperseded &&
      candidateANeverActivated &&
      candidateBActivatedOnEnd &&
      stateRetained &&
      focusRetained &&
      selectionRetained &&
      scrollRetained &&
      imePolicyVerified &&
      effectsReconciled &&
      after.generation === before.generation + 1;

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
      imeInputSemantics: IME_INPUT_SEMANTICS,
      retentionEvidence: makeRetentionEvidence(before, after, {
        committedInputValue: after.inputValue,
        observedViewMarkersCount: after.observedViewMarkers.length,
      }),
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
        stateRetained,
        focusRetained,
        selectionRetained,
        scrollRetained,
        imePolicyVerified,
        effectsReconciled,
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

  const isOperatorAssertedReceipt =
    manifest.cli?.isLakeportTiming === true &&
    manifest.cli?.receipt?.captureMode === RECEIPT_CAPTURE_MODES.OPERATOR_ASSERTED_MANUAL;
  const hasRuntimeDrift = Boolean(manifest.cli?.runtimeAssetsDrift);
  const warningBanner = !manifest.cli?.isLakeportTiming
    ? 'NOT Lakeport timings — generated against a bounded self-contained protocol fixture to validate harness correctness.'
    : isOperatorAssertedReceipt && hasRuntimeDrift
      ? 'NON_FINAL_DIAGNOSTIC_WARNING — CLI receipt is operator-asserted-manual AND selected repo runtime assets differ from CLI capture commit; INELIGIBLE for --require-final.'
      : isOperatorAssertedReceipt
        ? 'OPERATOR_ASSERTED_RECEIPT_WARNING — CLI receipt was recorded manually without observed build execution and is NOT eligible for --require-final.'
        : hasRuntimeDrift
          ? 'RUNTIME_ASSET_DRIFT_WARNING — Selected repo runtime assets differ from CLI capture commit (explicit-drift-diagnostic); INELIGIBLE for --require-final.'
          : null;

  const summary = {
    schemaVersion: HARNESS_SCHEMA_VERSION,
    generatedAtIso: new Date().toISOString(),
    evidenceClass: manifest.cli?.evidenceClass,
    isLakeportTiming: manifest.cli?.isLakeportTiming,
    trustBoundary: manifest.cli?.trustBoundary || null,
    warningBanner,
    sourceSha: manifest.cli?.sourceSha,
    cliSourceSha: manifest.cli?.cliSourceSha,
    sourceBindingMode: manifest.cli?.sourceBindingMode || null,
    runtimeAssetBindingMode: manifest.cli?.runtimeAssetBindingMode || null,
    runtimeAssetsDrift: hasRuntimeDrift,
    cliCaptureMode: manifest.cli?.receipt?.captureMode || null,
    cliSha256: manifest.cli?.cliSha256,
    cliReceiptSha256: manifest.cli?.receiptSha256 || null,
    executionBinding: manifest.executionBinding || null,
    cliIntegrity: manifest.cliIntegrity || null,
    cachePolicy: manifest.cachePolicy,
    coldDefinition: manifest.coldDefinition,
    pollGranularityMs: manifest.pollGranularityMs,
    clockCalibration: manifest.clockCalibration || null,
    presentationSemantics: PRESENTATION_SEMANTICS,
    imeInputSemantics: IME_INPUT_SEMANTICS,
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
    `- **Trust Boundary:** \`${summary.trustBoundary?.kind || 'unknown'}\` (\`captureMode=${summary.cliCaptureMode || 'protocol-fixture'}\`, \`eligibleForFinal=${Boolean(summary.trustBoundary?.eligibleForFinal)}\`, \`cryptographicallySigned=${Boolean(summary.trustBoundary?.cryptographicallySigned)}\`)`,
    ...(summary.warningBanner ? [`- **WARNING:** **${summary.warningBanner}**`] : []),
    `- **Source SHA:** \`${summary.sourceSha}\` (CLI commit: \`${summary.cliSourceSha}\`, binding: \`${summary.sourceBindingMode || 'unknown'}\`, runtime assets: \`${summary.runtimeAssetBindingMode || 'unknown'}\`, CLI SHA-256: \`${summary.cliSha256?.slice(0, 16)}...\`, Receipt SHA-256: \`${summary.cliReceiptSha256 ? summary.cliReceiptSha256.slice(0, 16) + '...' : 'none (fixture)'}\`)`,
    ...(summary.executionBinding?.isLakeportTiming
      ? [
          `- **Execution Binding:** \`LAKEPORT_REPO=${summary.executionBinding.repoDir}\`, \`LAKEPORT_CLI_DIR=${summary.executionBinding.cliDir || 'none'}\`, \`LAKEPORT_TOOLCHAIN_CONFIG=${summary.executionBinding.toolchainConfigPath || 'none'}\``,
        ]
      : []),
    ...(summary.cliIntegrity
      ? [
          `- **Bound CLI Integrity:** \`snapshotUsed=${Boolean(summary.cliIntegrity.snapshotUsed)}\`, \`cliUnmodifiedDuringRun=${Boolean(summary.cliIntegrity.cliUnmodifiedDuringRun)}\`, \`revalidationChecks=${summary.cliIntegrity.revalidationChecks}\``,
        ]
      : []),
    `- **Cache Policy:** \`${summary.cachePolicy}\` — ${summary.coldDefinition}`,
    `- **Poll Granularity:** \`${summary.pollGranularityMs} ms\``,
    `- **Presentation Semantics:** \`${PRESENTATION_SEMANTICS.method}\` (physical display scanout: \`false\`)`,
    `- **IME Semantics:** \`${IME_INPUT_SEMANTICS.imeInputMethod}\` (physical OS/hardware IME: \`false\` — separate unrun gate)`,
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

function assertResumeIdentityMatches(existingManifest, candidate) {
  const checks = [
    ['cli.cliSha256', existingManifest.cli?.cliSha256, candidate.cliBinding.cliSha256],
    ['cli.sourceSha', existingManifest.cli?.sourceSha, candidate.cliBinding.sourceSha],
    ['cli.cliSourceSha', existingManifest.cli?.cliSourceSha, candidate.cliBinding.cliSourceSha],
    ['cli.sourceBindingMode', existingManifest.cli?.sourceBindingMode || null, candidate.cliBinding.sourceBindingMode || null],
    ['cli.runtimeAssetBindingMode', existingManifest.cli?.runtimeAssetBindingMode || null, candidate.cliBinding.runtimeAssetBindingMode || null],
    ['cli.liveRuntimeAssets.treeSha256', existingManifest.cli?.liveRuntimeAssets?.treeSha256 || null, candidate.cliBinding.liveRuntimeAssets?.treeSha256 || null],
    ['cli.receiptSha256', existingManifest.cli?.receiptSha256 || null, candidate.cliBinding.receiptSha256 || null],
    ['cli.receipt.captureMode', existingManifest.cli?.receipt?.captureMode || null, candidate.cliBinding.receipt?.captureMode || null],
    [
      'cli.receipt.inputTreeSha256',
      existingManifest.cli?.receipt?.sourceInputs?.before?.inputTreeSha256 || null,
      candidate.cliBinding.receipt?.sourceInputs?.before?.inputTreeSha256 || null,
    ],
    ['executionBinding.repoDir', existingManifest.executionBinding?.repoDir || null, candidate.executionBinding?.repoDir || null],
    ['executionBinding.cliDir', existingManifest.executionBinding?.cliDir || null, candidate.executionBinding?.cliDir || null],
    ['executionBinding.toolchainConfigPath', existingManifest.executionBinding?.toolchainConfigPath || null, candidate.executionBinding?.toolchainConfigPath || null],
    ['cli.isLakeportTiming', Boolean(existingManifest.cli?.isLakeportTiming), Boolean(candidate.cliBinding.isLakeportTiming)],
    ['projectDir', existingManifest.projectDir, candidate.absProject],
    ['sourceTreeBefore.treeSha256', existingManifest.sourceTreeBefore?.treeSha256, candidate.sourceBefore.treeSha256],
    ['toolchainManifest.sha256', existingManifest.toolchainManifest?.sha256 || null, candidate.toolchainManifest.sha256 || null],
    ['cachePolicy', existingManifest.cachePolicy, candidate.cachePolicy],
    ['target', existingManifest.target, candidate.target],
    ['profile', existingManifest.profile, candidate.profile],
    ['seed', existingManifest.seed, candidate.seed],
    ['pollGranularityMs', existingManifest.pollGranularityMs, candidate.pollGranularityMs],
    ['editSamples', existingManifest.editSamples, candidate.editSamples],
    ['buildRepeats', existingManifest.buildRepeats, candidate.buildRepeats],
    ['requestedClasses', JSON.stringify(existingManifest.requestedClasses || []), JSON.stringify([...candidate.classes])],
  ];
  for (const [field, beforeVal, nowVal] of checks) {
    if (beforeVal !== nowVal) {
      throw new Error(
        `--resume refused: run identity field '${field}' changed (${beforeVal} -> ${nowVal}). Start a new --out directory instead.`
      );
    }
  }
}

export async function runBenchmarkMatrix(opts) {
  const {
    cliPath,
    projectDir,
    sourceSha,
    cliReceiptPath = null,
    cliSourceSha = null,
    toolchainManifestPath = null,
    repoDir = null,
    allowInputClosureReuse = false,
    allowRuntimeAssetDrift = false,
    requireObservedCapture = false,
    useImmutableCliCopy = null,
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
    pollGranularityMs = REAL_CLI_DEV_POLL_MS,
    browserBin = null,
    resume = false,
    nonLakeportFixture = false,
  } = opts;

  if (!SUPPORTED_TARGETS.includes(target)) {
    throw new Error(`Unsupported --target '${target}'. Supported: ${SUPPORTED_TARGETS.join(', ')}`);
  }
  if (!CACHE_POLICIES[cachePolicy]) {
    throw new Error(`Invalid --cache-policy '${cachePolicy}'`);
  }
  for (const cls of classes) {
    if (!ALL_CLASSES.includes(cls)) {
      throw new Error(`Unknown benchmark class '${cls}'`);
    }
  }

  const interactiveClasses = classes.filter(
    (c) => EDIT_CLASSES.includes(c) || LIFECYCLE_SCENARIO_CLASSES.includes(c)
  );
  if (interactiveClasses.length > 0 && !BROWSER_MEASURABLE_TARGETS.includes(target)) {
    throw new Error(
      `Target '${target}' cannot run browser edit-to-render/lifecycle classes (${interactiveClasses.join(', ')}). ` +
        `Native target HMR/rendering requires a native target harness and cannot silently fall back to headless Chromium web.`
    );
  }

  const absProject = resolve(projectDir);
  const safeTaskDir = assertDiskBackedPath(taskDir, 'taskDir');
  const safeOutDir = assertDiskBackedPath(outDir, 'outDir');
  assertDisjointWorkspacePaths({
    projectDir: absProject,
    taskDir: safeTaskDir,
    outDir: safeOutDir,
  });

  mkdirSync(safeTaskDir, { recursive: true });
  mkdirSync(safeOutDir, { recursive: true });

  const budgets = assertResourceBudgets({
    taskDir: safeTaskDir,
    minMemGiB,
    minDiskGiB,
    maxJobs,
  });

  const toolchainManifest = loadToolchainManifest(toolchainManifestPath);
  const cliBinding = verifyCliBinding({
    cliPath,
    sourceSha,
    cliReceiptPath,
    cliSourceSha,
    toolchainManifest,
    repoDir,
    allowInputClosureReuse,
    allowRuntimeAssetDrift,
    requireObservedCapture,
    verifyLogFiles: true,
    nonLakeportFixture,
  });

  if (
    cliBinding.isLakeportTiming &&
    interactiveClasses.length > 0 &&
    (!Number.isInteger(pollGranularityMs) || pollGranularityMs < 25 || pollGranularityMs > 5000)
  ) {
    throw new Error(
      `Invalid --poll-ms ${pollGranularityMs} for real Lakeport CLI: LAKEPORT_DEV_POLL_MS in DevServer.lean accepts integers in 25..5000 ms (default ${REAL_CLI_DEV_POLL_MS}ms).`
    );
  }

  const preExecutionBinding = resolveExecutionBinding({
    cliBinding,
    repoDir,
    toolchainManifest,
  });

  const sourceBefore = hashSourceTree(absProject);
  const manifestPath = join(safeOutDir, 'manifest.json');
  const samplesPath = join(safeOutDir, 'samples.jsonl');
  const completedSet = new Set();

  let manifest;
  if (resume && existsSync(manifestPath)) {
    const existing = loadRunDir(safeOutDir);
    manifest = existing.manifest;
    assertResumeIdentityMatches(manifest, {
      cliBinding,
      executionBinding: preExecutionBinding,
      absProject,
      sourceBefore,
      toolchainManifest,
      cachePolicy,
      target,
      profile,
      seed,
      pollGranularityMs,
      editSamples,
      buildRepeats,
      classes,
    });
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
      executionBinding: preExecutionBinding,
      cliIntegrity: null,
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
      pollGranularitySource: cliBinding.isLakeportTiming
        ? 'real-cli-env-LAKEPORT_DEV_POLL_MS'
        : 'protocol-fixture-env-LAKEPORT_BENCH_POLL_MS',
      resourceSnapshotStart: {
        memory: budgets.memory,
        diskAvailMiB: budgets.diskAvailMiB,
      },
      browser: null,
      clockCalibration: null,
      presentationSemantics: PRESENTATION_SEMANTICS,
      imeInputSemantics: IME_INPUT_SEMANTICS,
      resumedCount: 0,
    };
    writeJsonDurable(manifestPath, manifest);
  }

  if (resume) {
    manifest.resumedCount = (manifest.resumedCount || 0) + 1;
    writeJsonDurable(manifestPath, manifest);
  }

  const cleanupRegistry = createCleanupRegistry();
  let signalHandling = false;
  const onSignal = (sig) => {
    if (signalHandling) return;
    signalHandling = true;
    const code = sig === 'SIGINT' ? 130 : 143;
    cleanupRegistry
      .cleanupAll()
      .catch(() => {})
      .finally(() => {
        process.exit(code);
      });
  };
  process.once('SIGINT', onSignal);
  process.once('SIGTERM', onSignal);

  // Create read-only immutable bound CLI snapshot for real Lakeport runs (or when explicitly enabled)
  // to shield executed subprocesses from mid-run replacement of --cli on disk.
  const shouldSnapshotCli =
    typeof useImmutableCliCopy === 'boolean' ? useImmutableCliCopy : cliBinding.isLakeportTiming;
  let boundCliCopy = null;
  if (shouldSnapshotCli) {
    boundCliCopy = createImmutableBoundCliCopy({
      cliPath: cliBinding.cliPath,
      expectedCliSha256: cliBinding.cliSha256,
      expectedCliSizeBytes: cliBinding.cliSizeBytes,
      selectedRepoDir: cliBinding.selectedRepoDir,
      taskDir: safeTaskDir,
      runLabel: 'bound-cli',
    });
    cleanupRegistry.addHook(() => {
      boundCliCopy?.cleanup();
    });
  }

  const executionCliPath = boundCliCopy ? boundCliCopy.snapshotPath : cliBinding.cliPath;
  const executionBinding = resolveExecutionBinding({
    cliBinding,
    repoDir,
    toolchainManifest,
    boundCliCopy,
  });
  const cliExtraEnv = { ...executionBinding.envVars };
  manifest.executionBinding = executionBinding;

  const cliIntegrity = {
    snapshotUsed: Boolean(boundCliCopy),
    snapshotPath: boundCliCopy ? boundCliCopy.snapshotPath : null,
    originalCliPath: cliBinding.cliPath,
    sha256Before: cliBinding.cliSha256,
    sha256After: null,
    snapshotSha256After: null,
    toolchainManifestSha256Before: toolchainManifest.sha256 || null,
    toolchainManifestSha256After: null,
    toolchainManifestUnmodifiedDuringRun: null,
    runtimeAssetsSha256Before: cliBinding.liveRuntimeAssets?.present
      ? cliBinding.liveRuntimeAssets.treeSha256
      : null,
    runtimeAssetsSha256After: null,
    runtimeAssetsUnmodifiedDuringRun: null,
    revalidationChecks: 0,
    midRunReplacementDetected: false,
    cliUnmodifiedDuringRun: null,
  };
  manifest.cliIntegrity = cliIntegrity;
  writeJsonDurable(manifestPath, manifest);

  const revalidateCli = (stage) => {
    const check = verifyBoundCliIntegrity({
      originalCliPath: cliBinding.cliPath,
      executionCliPath,
      expectedCliSha256: cliBinding.cliSha256,
      expectedCliSizeBytes: cliBinding.cliSizeBytes,
    });
    const extraErrors = [];

    if (toolchainManifest.path && toolchainManifest.sha256) {
      if (!existsSync(toolchainManifest.path)) {
        cliIntegrity.toolchainManifestUnmodifiedDuringRun = false;
        extraErrors.push(`mid_run_toolchain_manifest_missing: ${toolchainManifest.path}`);
      } else {
        const tcShaNow = sha256File(toolchainManifest.path);
        cliIntegrity.toolchainManifestSha256After = tcShaNow;
        if (tcShaNow !== toolchainManifest.sha256) {
          cliIntegrity.toolchainManifestUnmodifiedDuringRun = false;
          extraErrors.push(
            `mid_run_toolchain_manifest_modified: ${toolchainManifest.path} (${toolchainManifest.sha256} -> ${tcShaNow})`
          );
        } else {
          cliIntegrity.toolchainManifestUnmodifiedDuringRun = true;
        }
      }
    }

    if (cliBinding.liveRuntimeAssets?.present && cliBinding.selectedRepoDir) {
      const raNow = computeRuntimeAssetsSnapshot({
        sourceRoot: cliBinding.selectedRepoDir,
        includedPaths: cliBinding.liveRuntimeAssets.includedPaths,
        required: true,
      });
      cliIntegrity.runtimeAssetsSha256After = raNow.treeSha256;
      if (raNow.treeSha256 !== cliBinding.liveRuntimeAssets.treeSha256) {
        cliIntegrity.runtimeAssetsUnmodifiedDuringRun = false;
        extraErrors.push(
          `mid_run_runtime_assets_modified: ${cliBinding.selectedRepoDir} (${cliBinding.liveRuntimeAssets.treeSha256} -> ${raNow.treeSha256})`
        );
      } else {
        cliIntegrity.runtimeAssetsUnmodifiedDuringRun = true;
      }
    }

    cliIntegrity.revalidationChecks++;
    cliIntegrity.sha256After = check.originalSha256;
    cliIntegrity.snapshotSha256After = boundCliCopy ? check.executionSha256 : null;
    if (!check.ok || extraErrors.length > 0) {
      cliIntegrity.midRunReplacementDetected = true;
      cliIntegrity.cliUnmodifiedDuringRun = false;
      manifest.cliIntegrity = cliIntegrity;
      manifest.finishedAtIso = new Date().toISOString();
      writeJsonDurable(manifestPath, manifest);
      throw new Error(
        `Bound CLI/input revalidation failed at '${stage}':\n  - ${[...check.errors, ...extraErrors].join('\n  - ')}`
      );
    }
  };

  try {
    revalidateCli('pre-run');

    // 1. Run requested build classes
    for (const cls of classes.filter((c) => BUILD_CLASSES.includes(c))) {
      await runBuildClass({
        className: cls,
        repeats: buildRepeats,
        completedSet,
        samplesPath,
        cliBinding,
        executionCliPath,
        cliExtraEnv,
        revalidateCli,
        projectDir: absProject,
        taskDir: safeTaskDir,
        target,
        profile,
        cachePolicy,
        maxJobs: budgets.maxJobs,
        cleanupRegistry,
      });
    }

    // 2. Run requested edit-to-render and lifecycle classes with MAX ONE headless browser
    const needsInteractiveWork = interactiveClasses.some((cls) => {
      const targetN = EDIT_CLASSES.includes(cls) ? editSamples : 1;
      for (let i = 0; i < targetN; i++) {
        if (!completedSet.has(`${cls}:${i}`)) return true;
      }
      return false;
    });

    if (needsInteractiveWork) {
      revalidateCli('pre-dev-server');
      const devCopyDir = createDisposableProjectCopy({
        projectDir: absProject,
        taskDir: safeTaskDir,
        label: `dev-hmr-copy`,
      });
      cleanupRegistry.trackDir(devCopyDir);

      let devIsolatedCacheDir = null;
      if (CACHE_POLICIES[cachePolicy].usesIsolatedRuntimeCache) {
        devIsolatedCacheDir = getIsolatedCacheDir(safeTaskDir, 'dev-hmr');
        cleanupRegistry.trackDir(devIsolatedCacheDir);
      }

      const devEnv = buildChildEnv({
        cachePolicy,
        taskDir: safeTaskDir,
        maxJobs: budgets.maxJobs,
        runLabel: 'dev-hmr',
        isolatedCacheDir: devIsolatedCacheDir,
        extraEnv: {
          ...cliExtraEnv,
          ...(cliBinding.isLakeportTiming
            ? { LAKEPORT_DEV_POLL_MS: String(pollGranularityMs) }
            : { LAKEPORT_BENCH_POLL_MS: String(pollGranularityMs) }),
        },
      });

      let dev = null;
      let browser = null;
      let page = null;
      const removeDevHook = cleanupRegistry.addHook(async () => {
        if (page) {
          await page.close().catch(() => {});
          page = null;
        }
        if (browser) {
          await browser.close().catch(() => {});
          browser = null;
        }
        if (dev) {
          await dev.stop().catch(() => {});
          dev = null;
        }
      });

      try {
        dev = await startDevServer({
          cliPath: executionCliPath,
          appDir: devCopyDir,
          target,
          taskDir: safeTaskDir,
          env: devEnv,
          timeoutMs: cliBinding.isLakeportTiming ? 420000 : 120000,
          cleanupRegistry,
        });
        browser = await launchHeadlessChromium({
          binPath: browserBin,
          taskDir: safeTaskDir,
        });
        cleanupRegistry.trackPid(browser.pid, true);
        page = await createObservedPage(browser);
        await page.navigate(`${dev.baseUrl}/`);
        await waitForAppReady(page, cliBinding.isLakeportTiming ? 60000 : 20000);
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
        removeDevHook();
        if (page) await page.close().catch(() => {});
        if (browser) {
          cleanupRegistry.untrackPid(browser.pid);
          await browser.close().catch(() => {});
        }
        if (dev) {
          const devPeak = await dev.stop().catch(() => ({ peakRssBytes: 0 }));
          manifest.devServerPeakRssBytes = devPeak.peakRssBytes;
        }
        removeDirSafe(devCopyDir, cleanupRegistry);
        removeDirSafe(devIsolatedCacheDir, cleanupRegistry);
      }
    }

    revalidateCli('post-run');
    cliIntegrity.cliUnmodifiedDuringRun = true;
    cliIntegrity.midRunReplacementDetected = false;
  } finally {
    process.removeListener('SIGINT', onSignal);
    process.removeListener('SIGTERM', onSignal);
    await cleanupRegistry.cleanupAll();
  }

  // Verify original user/repo source tree was NEVER modified
  const sourceAfter = hashSourceTree(absProject);
  manifest.sourceTreeAfter = sourceAfter;
  manifest.sourceTreeUnmodified = sourceAfter.treeSha256 === sourceBefore.treeSha256;
  manifest.cliIntegrity = cliIntegrity;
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
