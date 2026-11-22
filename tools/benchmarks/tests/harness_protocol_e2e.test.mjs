/**
 * End-to-end harness verification using the self-contained protocol fixture CLI
 * (PROTOCOL_FIXTURE_NOT_LAKEPORT) and ONE real headless Chromium instance over CDP
 * on loopback 127.0.0.1.
 *
 * Verifies:
 * - Cold/warm build accounting + RSS/disk/artifact bytes
 * - All 4 edit classes (CSS, view.lp, Lean logic+proof, target-specific)
 * - All 11 canonical phases + monotonic clock calibration + double-rAF frame observation
 * - State, focus, selection, scroll, IME composition deferral+supersession, effect cancel-and-rebind
 * - Edit failure retains old checked generation & stays responsive
 * - Slow proof keeps old checked generation active & responsive (no unproved intermediate activation)
 * - Target restart vs live HMR classification
 * - Durable JSONL --resume without synthetic backfill
 * - Final p95 completeness gate rejects small smoke runs (n < 100)
 */

import { describe, test, after } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findChromiumBinary } from '../lib/cdp.mjs';
import { DEFAULT_TASK_ROOT } from '../lib/resources.mjs';
import { ALL_CLASSES, EVIDENCE_CLASSES } from '../lib/schema.mjs';
import { runBenchmarkMatrix } from '../lib/runner.mjs';
import { validateRunDir } from '../lib/validator.mjs';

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

  test('executes full matrix, verifies all assertions/classifications, enforces final n>=100 gate, and supports clean --resume', async (t) => {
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

    // Before resume, smoke validation MUST fail due to incomplete edit_css and edit_view_lp
    const preResumeVal = validateRunDir(RUN_OUT_DIR, { requireFinal: false, minEditSamples: 3, minBuildRepeats: 2 });
    assert.equal(preResumeVal.ok, false);
    assert.ok(preResumeVal.errors.some((e) => e.includes('incomplete_percentile_data') && e.includes('edit_css')));
    assert.ok(preResumeVal.errors.some((e) => e.includes('incomplete_percentile_data') && e.includes('edit_view_lp')));

    // Resume and verify exact restoration without duplicates or synthetic backfill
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
});
