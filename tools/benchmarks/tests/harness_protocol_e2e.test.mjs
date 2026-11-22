/**
 * End-to-end harness verification using the self-contained protocol fixture CLI
 * (PROTOCOL_FIXTURE_NOT_LAKEPORT) and MAX ONE real headless Chromium instance
 * over CDP on loopback 127.0.0.1.
 *
 * Verifies:
 * - Cold/warm build accounting + distinct cache policy behavior (cold-project vs warm-shared vs warm-project)
 * - All 4 edit classes (CSS, view.lp, Lean logic+proof, target-specific)
 * - All 11 canonical phases + monotonic clock calibration + double-rAF frame observation
 * - Non-vacuous retentionEvidence + synthetic CDP IME metadata
 * - Edit failure retains old checked generation & stays responsive (genuinely measured focus/selection/scroll)
 * - Slow proof keeps old checked generation active & responsive (no unproved intermediate activation)
 * - Target restart vs live HMR classification
 * - Durable JSONL --resume without synthetic backfill + strict resume identity enforcement
 * - Final p95 completeness gate rejects small smoke runs (n < 100)
 * - Process-tree cleanup terminates detached parent+child processes cleanly
 */

import { describe, test, after } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findChromiumBinary } from '../lib/cdp.mjs';
import { DEFAULT_TASK_ROOT, killProcessTree } from '../lib/resources.mjs';
import { ALL_CLASSES, EVIDENCE_CLASSES, IME_INPUT_SEMANTICS } from '../lib/schema.mjs';
import { runBenchmarkMatrix } from '../lib/runner.mjs';
import { loadRunDir, validateRunDir } from '../lib/validator.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const FIXTURE_DIR = join(HERE, '../fixtures');
const MOCK_CLI = join(FIXTURE_DIR, 'mock-lakeport-cli.mjs');
const SAMPLE_APP = join(FIXTURE_DIR, 'sample-app');
const TOOLCHAIN_MANIFEST = join(FIXTURE_DIR, 'toolchain-manifest.json');

const TEST_TASK_DIR = join(DEFAULT_TASK_ROOT, `bench-harness-e2e-${process.pid}`);
const RUN_OUT_DIR = join(TEST_TASK_DIR, 'run-e2e');

describe('[real headless Chromium + loopback protocol fixture — NOT Lakeport timings] full harness E2E & resume', () => {
  after(() => {
    try { rmSync(TEST_TASK_DIR, { recursive: true, force: true }); } catch {}
  });

  test('executes full matrix, verifies non-vacuous retention & classifications, enforces final gate & strict --resume', async (t) => {
    const chromium = findChromiumBinary();
    if (!chromium) {
      t.skip('No headless Chromium binary found on host');
      return;
    }
    mkdirSync(TEST_TASK_DIR, { recursive: true });

    const { manifest, summary } = await runBenchmarkMatrix({
      cliPath: MOCK_CLI,
      projectDir: SAMPLE_APP,
      sourceSha: 'fixture-protocol-rev-1',
      toolchainManifestPath: TOOLCHAIN_MANIFEST,
      cachePolicy: 'cold-all-isolated',
      taskDir: TEST_TASK_DIR,
      outDir: RUN_OUT_DIR,
      target: 'web',
      profile: 'dev',
      classes: [...ALL_CLASSES],
      editSamples: 3,
      buildRepeats: 2,
      seed: 20261122,
      maxJobs: 4,
      minMemGiB: 16,
      minDiskGiB: 1,
      pollGranularityMs: 20,
      nonLakeportFixture: true,
    });

    // Provenance & explicit non-Lakeport labeling
    assert.equal(manifest.cli.evidenceClass, EVIDENCE_CLASSES.PROTOCOL_FIXTURE);
    assert.equal(manifest.cli.isLakeportTiming, false);
    assert.equal(manifest.cli.trustBoundary.cryptographicallySigned, false);
    assert.equal(manifest.sourceTreeUnmodified, true);
    assert.equal(manifest.browser.singleInstanceOnly, true);
    assert.equal(manifest.clockCalibration.monotonicVerified, true);
    assert.ok(summary.warningBanner.includes('NOT Lakeport timings'));

    // Smoke validation passes (n=3), final p95 validation MUST FAIL (n=3 < 100)
    assert.equal(summary.completeness.smokeValid, true, `Smoke errors: ${summary.completeness.smokeErrors.join('; ')}`);
    assert.equal(summary.completeness.finalP95Valid, false);
    assert.ok(summary.completeness.finalErrors.some((e) => e.includes('incomplete_percentile_data')));

    // Verify exact classifications per class
    assert.equal(summary.classes.cold_build.wallMs.n, 2);
    assert.equal(summary.classes.warm_build.wallMs.n, 2);
    assert.equal(summary.classes.edit_css.latency.n, 3);
    assert.equal(summary.classes.edit_css.reloadClassifications.live_hmr_css, 3);
    assert.equal(summary.classes.edit_view_lp.latency.n, 3);
    assert.equal(summary.classes.edit_view_lp.reloadClassifications.live_hmr_wasm, 3);
    assert.equal(summary.classes.edit_lean_logic_proof.latency.n, 3);
    assert.equal(summary.classes.edit_lean_logic_proof.reloadClassifications.live_hmr_wasm, 3);
    assert.equal(summary.classes.edit_target_specific.latency.n, 3);
    assert.equal(summary.classes.edit_target_specific.reloadClassifications.target_restart_full_reload, 3);
    assert.equal(summary.classes.edit_failure_retains_gen.rejectedActivationCount, 1);
    assert.equal(summary.classes.edit_failure_retains_gen.okCount, 0);
    assert.equal(summary.classes.edit_slow_proof_retains_gen.okCount, 1);
    assert.equal(summary.classes.composition_defer_supersede.okCount, 1);

    // Verify raw JSONL contains non-vacuous retentionEvidence & honest synthetic IME metadata
    const loaded = loadRunDir(RUN_OUT_DIR);
    const imeRec = loaded.records.find((r) => r.className === 'composition_defer_supersede');
    assert.equal(imeRec.imeInputSemantics.isPhysicalOsIme, false);
    assert.equal(imeRec.imeInputSemantics.imeInputMethod, IME_INPUT_SEMANTICS.imeInputMethod);
    assert.equal(imeRec.retentionEvidence.focusBeforeId, 'bench-input');
    const failRec = loaded.records.find((r) => r.className === 'edit_failure_retains_gen');
    assert.equal(failRec.retentionEvidence.focusBeforeId, 'bench-input');
    assert.equal(failRec.retentionEvidence.focusAfterId, 'bench-input');
    assert.ok(failRec.retentionEvidence.scrollBefore.top > 0);

    // Strict --resume identity enforcement: changing seed or cachePolicy MUST be refused
    await assert.rejects(
      () =>
        runBenchmarkMatrix({
          cliPath: MOCK_CLI,
          projectDir: SAMPLE_APP,
          sourceSha: 'fixture-protocol-rev-1',
          toolchainManifestPath: TOOLCHAIN_MANIFEST,
          cachePolicy: 'warm-project',
          taskDir: TEST_TASK_DIR,
          outDir: RUN_OUT_DIR,
          target: 'web',
          profile: 'dev',
          classes: [...ALL_CLASSES],
          editSamples: 3,
          buildRepeats: 2,
          seed: 20261122,
          maxJobs: 4,
          minMemGiB: 16,
          minDiskGiB: 1,
          pollGranularityMs: 20,
          resume: true,
          nonLakeportFixture: true,
        }),
      /run identity field 'cachePolicy' changed/
    );

    // Test durable --resume: drop 2 samples from samples.jsonl and verify resume fills ONLY missing ones
    const samplesPath = join(RUN_OUT_DIR, 'samples.jsonl');
    const lines = readFileSync(samplesPath, 'utf8').trim().split('\n');
    const filtered = lines.filter((l) => {
      const r = JSON.parse(l);
      return !(r.className === 'edit_css' && r.sampleIndex === 2) &&
             !(r.className === 'edit_view_lp' && r.sampleIndex === 2);
    });
    assert.equal(filtered.length, lines.length - 2);
    writeFileSync(samplesPath, filtered.join('\n') + '\n', 'utf8');

    const preResumeVal = validateRunDir(RUN_OUT_DIR, { requireFinal: false, minEditSamples: 3, minBuildRepeats: 2 });
    assert.equal(preResumeVal.ok, false);
    assert.ok(preResumeVal.errors.some((e) => e.includes('incomplete_percentile_data') && e.includes('edit_css')));
    assert.ok(preResumeVal.errors.some((e) => e.includes('incomplete_percentile_data') && e.includes('edit_view_lp')));

    const resumed = await runBenchmarkMatrix({
      cliPath: MOCK_CLI,
      projectDir: SAMPLE_APP,
      sourceSha: 'fixture-protocol-rev-1',
      toolchainManifestPath: TOOLCHAIN_MANIFEST,
      cachePolicy: 'cold-all-isolated',
      taskDir: TEST_TASK_DIR,
      outDir: RUN_OUT_DIR,
      target: 'web',
      profile: 'dev',
      classes: [...ALL_CLASSES],
      editSamples: 3,
      buildRepeats: 2,
      seed: 20261122,
      maxJobs: 4,
      minMemGiB: 16,
      minDiskGiB: 1,
      pollGranularityMs: 20,
      resume: true,
      nonLakeportFixture: true,
    });

    assert.equal(resumed.manifest.resumedCount, 1);
    assert.equal(resumed.summary.completeness.smokeValid, true);
    const postLines = readFileSync(samplesPath, 'utf8').trim().split('\n');
    assert.equal(postLines.length, lines.length);
    assert.ok(existsSync(join(RUN_OUT_DIR, 'summary.md')));
  });

  test('cache policies exercise distinct behavior: cold-project (0 hits each repeat) vs warm-shared (shared hits on fresh copies) vs warm-project (local hits)', async () => {
    mkdirSync(TEST_TASK_DIR, { recursive: true });
    const sharedDir = join(TEST_TASK_DIR, 'fixture-shared-cache');
    const prevSharedEnv = process.env.LAKEPORT_FIXTURE_SHARED_CACHE_DIR;
    process.env.LAKEPORT_FIXTURE_SHARED_CACHE_DIR = sharedDir;
    try {
      // 1. warm-shared: warmup populates shared cache; measured repeats run on FRESH copies -> shared hits > 0, local hits == 0
      const warmSharedOut = join(TEST_TASK_DIR, 'run-warm-shared');
      await runBenchmarkMatrix({
        cliPath: MOCK_CLI,
        projectDir: SAMPLE_APP,
        sourceSha: 'fixture-cache-test',
        cachePolicy: 'warm-shared',
        taskDir: TEST_TASK_DIR,
        outDir: warmSharedOut,
        classes: ['warm_build'],
        buildRepeats: 2,
        minMemGiB: 16,
        minDiskGiB: 1,
        nonLakeportFixture: true,
      });
      const wsRecs = loadRunDir(warmSharedOut).records;
      assert.equal(wsRecs.length, 2);
      for (const r of wsRecs) {
        assert.equal(r.freshProjectCopyUsed, true);
        assert.equal(r.cache.leanHits, 0);
        assert.ok(r.cache.leanSharedHits > 0, 'warm-shared must exercise shared Lean cache');
        assert.equal(r.cache.objHits, 0);
        assert.ok(r.cache.objSharedHits > 0, 'warm-shared must exercise shared object cache');
      }

      // 2. cold-project AFTER shared cache is already populated: MUST disable shared caches -> 0 hits on every repeat, AND preserve sharedDir untouched!
      const coldProjOut = join(TEST_TASK_DIR, 'run-cold-project');
      await runBenchmarkMatrix({
        cliPath: MOCK_CLI,
        projectDir: SAMPLE_APP,
        sourceSha: 'fixture-cache-test',
        cachePolicy: 'cold-project',
        taskDir: TEST_TASK_DIR,
        outDir: coldProjOut,
        classes: ['cold_build'],
        buildRepeats: 2,
        minMemGiB: 16,
        minDiskGiB: 1,
        nonLakeportFixture: true,
      });
      const cpRecs = loadRunDir(coldProjOut).records;
      assert.equal(cpRecs.length, 2);
      for (const r of cpRecs) {
        assert.equal(r.sharedCachesDisabled, true);
        assert.equal(r.cache.leanHits, 0);
        assert.equal(r.cache.leanSharedHits, 0);
        assert.equal(r.cache.objHits, 0);
        assert.equal(r.cache.objSharedHits, 0);
      }
      assert.ok(existsSync(join(sharedDir, 'fixture-shared-stamp.json')), 'cold-project must NOT delete shared caches');

      // 3. warm-project: persistent copy -> local hits > 0
      const warmProjOut = join(TEST_TASK_DIR, 'run-warm-project');
      await runBenchmarkMatrix({
        cliPath: MOCK_CLI,
        projectDir: SAMPLE_APP,
        sourceSha: 'fixture-cache-test',
        cachePolicy: 'warm-project',
        taskDir: TEST_TASK_DIR,
        outDir: warmProjOut,
        classes: ['warm_build'],
        buildRepeats: 2,
        minMemGiB: 16,
        minDiskGiB: 1,
        nonLakeportFixture: true,
      });
      const wpRecs = loadRunDir(warmProjOut).records;
      assert.equal(wpRecs.length, 2);
      for (const r of wpRecs) {
        assert.equal(r.freshProjectCopyUsed, false);
        assert.ok(r.cache.leanHits > 0);
        assert.ok(r.cache.objHits > 0);
      }
    } finally {
      if (prevSharedEnv === undefined) delete process.env.LAKEPORT_FIXTURE_SHARED_CACHE_DIR;
      else process.env.LAKEPORT_FIXTURE_SHARED_CACHE_DIR = prevSharedEnv;
    }
  });

  test('killProcessTree terminates detached parent and grandchild processes cleanly', async () => {
    const child = spawn(
      process.execPath,
      [
        '-e',
        'const { spawn } = require("node:child_process"); const g = spawn(process.execPath, ["-e", "setInterval(() => {}, 1000)"], { stdio: "ignore" }); console.log(g.pid); setInterval(() => {}, 1000);',
      ],
      { stdio: ['ignore', 'pipe', 'ignore'], detached: true }
    );

    const grandchildPid = await new Promise((resolvePid, rejectPid) => {
      let buf = '';
      const timer = setTimeout(() => rejectPid(new Error('Timed out waiting for grandchild PID')), 5000);
      child.stdout.on('data', (d) => {
        buf += d.toString('utf8');
        const m = buf.match(/(\d+)/);
        if (m) {
          clearTimeout(timer);
          resolvePid(Number(m[1]));
        }
      });
    });

    await killProcessTree(child.pid, { graceMs: 1000, detachedGroup: true });
    // Verify neither parent nor grandchild is alive
    let parentAlive = true;
    try { process.kill(child.pid, 0); } catch { parentAlive = false; }
    let grandchildAlive = true;
    try { process.kill(grandchildPid, 0); } catch { grandchildAlive = false; }
    assert.equal(parentAlive, false, 'Parent process must be terminated');
    assert.equal(grandchildAlive, false, 'Grandchild process must be terminated');
  });
});
