import { describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { rmSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  CANONICAL_PHASES,
  EVIDENCE_CLASSES,
  PRESENTATION_SEMANTICS,
  makePhaseEntry,
} from '../lib/schema.mjs';
import {
  assertBoundedJobs,
  assertDiskBackedPath,
  assertResourceBudgets,
} from '../lib/resources.mjs';
import { summarizeDistribution } from '../lib/stats.mjs';
import { validateRunData } from '../lib/validator.mjs';
import { buildChildEnv, verifyCliBinding } from '../lib/workspace.mjs';
import { createEditPlan } from '../lib/edits.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const FIXTURE_DIR = join(HERE, '../fixtures');
const MOCK_CLI = join(FIXTURE_DIR, 'mock-lakeport-cli.mjs');
const SAMPLE_APP = join(FIXTURE_DIR, 'sample-app');

function makeValidPhases(baseMs = 1000) {
  const out = {};
  let cursor = baseMs;
  for (const p of CANONICAL_PHASES) {
    const dur = p === 'frame' ? 8.5 : 2.0;
    out[p] = makePhaseEntry({
      durationMs: dur,
      startMs: cursor,
      endMs: cursor + dur,
      status: 'measured',
      source: p === 'frame' ? 'headless-chromium-double-raf-commit-proxy' : 'test-fixture',
    });
    cursor += dur;
  }
  return { phases: out, endMs: cursor };
}

function makeValidManifest(overrides = {}) {
  return {
    schemaVersion: 'lakeport-benchmark-run/1',
    cli: {
      cliPath: MOCK_CLI,
      cliSha256: 'a'.repeat(64),
      sourceSha: '549b9516deadbeef',
      cliSourceSha: '549b9516deadbeef',
      evidenceClass: EVIDENCE_CLASSES.PROTOCOL_FIXTURE,
      isLakeportTiming: false,
    },
    cachePolicy: 'cold-project',
    coldDefinition: 'Fresh disposable copy; shared caches untouched.',
    requestedClasses: ['edit_css', 'edit_view_lp'],
    editSamples: 2,
    buildRepeats: 1,
    pollGranularityMs: 25,
    sourceTreeUnmodified: true,
    clockCalibration: {
      calibratedAtIso: '2026-11-22T20:00:00Z',
      pings: 9,
      minRttMs: 0.4,
      medianRttMs: 0.7,
      clockUncertaintyMs: 0.2,
      browserEpochMinusNodeMonoMs: 1700000000000,
      monotonicVerified: true,
    },
    ...overrides,
  };
}

function makeValidEditRecord(className, sampleIndex, overrides = {}) {
  const { phases, endMs } = makeValidPhases(1000 + sampleIndex * 100);
  const saveStart = phases.save.startMs;
  const domMut = phases.publish.endMs;
  return {
    className,
    sampleIndex,
    outcome: 'ok',
    reloadClassification: className === 'edit_css' ? 'live_hmr_css' : 'live_hmr_wasm',
    saveStartMs: saveStart,
    domMutatedMs: domMut,
    frameObservedMs: endMs,
    totalEditToFrameMs: endMs - saveStart,
    presentation: { ...PRESENTATION_SEMANTICS },
    phases,
    assertions: {
      stateRetained: true,
      focusRetained: true,
      selectionRetained: true,
      scrollRetained: true,
      imePolicyVerified: true,
      effectsReconciled: true,
      staleEffectCallbacks: 0,
    },
    synthetic: false,
    backfilled: false,
    ...overrides,
  };
}

describe('benchmark harness validator & negative fixture checks', () => {
  test('accepts a valid calibrated, phase-complete, state-retaining record set', () => {
    const manifest = makeValidManifest();
    const records = [
      makeValidEditRecord('edit_css', 0),
      makeValidEditRecord('edit_css', 1),
      makeValidEditRecord('edit_view_lp', 0),
      makeValidEditRecord('edit_view_lp', 1),
    ];
    const res = validateRunData({ manifest, records, requireFinal: false, minEditSamples: 2 });
    assert.equal(res.ok, true, `Expected valid run, got errors: ${res.errors.join('; ')}`);
  });

  test('NEGATIVE: bad clock (non-monotonic calibration, negative phase duration, frame before DOM mutation) fails', () => {
    const badCalManifest = makeValidManifest({
      clockCalibration: {
        pings: 9,
        minRttMs: -1,
        clockUncertaintyMs: -0.5,
        browserEpochMinusNodeMonoMs: 0,
        monotonicVerified: false,
      },
    });
    const badRec = makeValidEditRecord('edit_css', 0);
    badRec.phases.compile.durationMs = -3.5;
    badRec.phases.frame.endMs = badRec.phases.frame.startMs - 5;
    badRec.frameObservedMs = badRec.domMutatedMs - 2;

    const res = validateRunData({
      manifest: badCalManifest,
      records: [badRec, makeValidEditRecord('edit_css', 1), makeValidEditRecord('edit_view_lp', 0), makeValidEditRecord('edit_view_lp', 1)],
      requireFinal: false,
      minEditSamples: 2,
    });
    assert.equal(res.ok, false);
    assert.ok(res.errors.some((e) => e.includes('bad_clock: clockCalibration.monotonicVerified')));
    assert.ok(res.errors.some((e) => e.includes('bad_clock: edit_css#0.compile')));
    assert.ok(res.errors.some((e) => e.includes('bad_clock: edit_css#0.frame')));
    assert.ok(res.errors.some((e) => e.includes('frameObservedMs') && e.includes('precedes domMutatedMs')));
  });

  test('NEGATIVE: missing canonical phase (migrate / frame) fails validation', () => {
    const manifest = makeValidManifest();
    const rec = makeValidEditRecord('edit_view_lp', 0);
    delete rec.phases.migrate;
    delete rec.phases.frame;

    const res = validateRunData({
      manifest,
      records: [makeValidEditRecord('edit_css', 0), makeValidEditRecord('edit_css', 1), rec, makeValidEditRecord('edit_view_lp', 1)],
      requireFinal: false,
      minEditSamples: 2,
    });
    assert.equal(res.ok, false);
    assert.ok(res.errors.some((e) => e.includes("missing canonical phase 'migrate'")));
    assert.ok(res.errors.some((e) => e.includes("missing canonical phase 'frame'")));
  });

  test('NEGATIVE: claiming presentation from SSE or DOM mutation fails validation', () => {
    const manifest = makeValidManifest();
    const rec = makeValidEditRecord('edit_css', 0);
    rec.phases.frame.source = 'sse';
    rec.presentation.sseIsPresentation = true;
    rec.presentation.isPhysicalDisplayScanout = true;

    const res = validateRunData({
      manifest,
      records: [rec, makeValidEditRecord('edit_css', 1), makeValidEditRecord('edit_view_lp', 0), makeValidEditRecord('edit_view_lp', 1)],
      requireFinal: false,
      minEditSamples: 2,
    });
    assert.equal(res.ok, false);
    assert.ok(res.errors.some((e) => e.includes('invalid_presentation') && e.includes('sse')));
    assert.ok(res.errors.some((e) => e.includes('sseIsPresentation must be false')));
    assert.ok(res.errors.some((e) => e.includes('physical display scanout')));
  });

  test('NEGATIVE: incorrect state retention (focus, selection, scroll, stale effect, silent restart) fails', () => {
    const manifest = makeValidManifest();
    const badFocus = makeValidEditRecord('edit_view_lp', 0, {
      assertions: {
        stateRetained: true,
        focusRetained: false,
        selectionRetained: false,
        scrollRetained: false,
        imePolicyVerified: true,
        effectsReconciled: true,
        staleEffectCallbacks: 2,
      },
    });
    const silentRestart = makeValidEditRecord('edit_view_lp', 1, {
      reloadClassification: 'target_restart_full_reload',
    });

    const res = validateRunData({
      manifest,
      records: [makeValidEditRecord('edit_css', 0), makeValidEditRecord('edit_css', 1), badFocus, silentRestart],
      requireFinal: false,
      minEditSamples: 2,
    });
    assert.equal(res.ok, false);
    assert.ok(res.errors.some((e) => e.includes("required assertion 'focusRetained' failed")));
    assert.ok(res.errors.some((e) => e.includes("required assertion 'selectionRetained' failed")));
    assert.ok(res.errors.some((e) => e.includes("required assertion 'scrollRetained' failed")));
    assert.ok(res.errors.some((e) => e.includes('staleEffectCallbacks must be 0')));
    assert.ok(res.errors.some((e) => e.includes('target_restart_full_reload instead of live HMR')));
  });

  test('NEGATIVE: incomplete percentile data (n < 100 for final, synthetic backfill, tampered summary) fails', () => {
    const manifest = makeValidManifest({ editSamples: 100 });
    const records = [
      makeValidEditRecord('edit_css', 0),
      makeValidEditRecord('edit_css', 1, { synthetic: true }),
      makeValidEditRecord('edit_view_lp', 0),
    ];
    const tamperedSummary = {
      classes: {
        edit_css: { latency: { n: 2, p50Ms: 0.01, p95Ms: 0.02 } },
      },
    };
    const res = validateRunData({
      manifest,
      records,
      summary: tamperedSummary,
      requireFinal: true,
      minEditSamples: 100,
    });
    assert.equal(res.ok, false);
    assert.ok(res.errors.some((e) => e.includes('synthetic_data')));
    assert.ok(res.errors.some((e) => e.includes('incomplete_percentile_data') && e.includes('edit_css')));
    assert.ok(res.errors.some((e) => e.includes('incomplete_percentile_data') && e.includes('edit_view_lp')));
    assert.ok(res.errors.some((e) => e.includes('summary_mismatch')));
    assert.ok(res.errors.some((e) => e.includes('--require-final rejects non-Lakeport protocol fixture')));
  });

  test('NEGATIVE: stale/mismatched CLI-to-source binding and unlabeled fixture CLI fail closed', () => {
    // Fixture CLI without --non-lakeport-fixture must fail
    assert.throws(
      () => verifyCliBinding({ cliPath: MOCK_CLI, sourceSha: '549b9516', nonLakeportFixture: false }),
      /PROTOCOL_FIXTURE_NOT_LAKEPORT/
    );

    // Mismatched cliSourceSha != sourceSha in manifest must fail validator
    const staleManifest = makeValidManifest({
      cli: {
        cliPath: '/fake/old/lakeport',
        cliSha256: 'b'.repeat(64),
        sourceSha: '549b9516',
        cliSourceSha: '0b182784',
        evidenceClass: EVIDENCE_CLASSES.LAKEPORT_MEASURED,
        isLakeportTiming: true,
      },
    });
    const res = validateRunData({
      manifest: staleManifest,
      records: [
        makeValidEditRecord('edit_css', 0),
        makeValidEditRecord('edit_css', 1),
        makeValidEditRecord('edit_view_lp', 0),
        makeValidEditRecord('edit_view_lp', 1),
      ],
      requireFinal: false,
      minEditSamples: 2,
    });
    assert.equal(res.ok, false);
    assert.ok(res.errors.some((e) => e.includes('stale/mismatched CLI binding')));
  });

  test('NEGATIVE: resource guards reject /dev/shm, > 4 jobs, and < 16 GiB headroom', () => {
    const guardDir = `/home/ubuntu/.cache/lakeport/tasks/bench-unit-guard-check-${process.pid}`;
    try {
      assert.throws(() => assertDiskBackedPath('/dev/shm/lakeport-bench', 'taskDir'), /\/dev\/shm/);
      assert.throws(() => assertBoundedJobs(8), /1\.\.4/);
      assert.throws(() => assertBoundedJobs(0), /1\.\.4/);
      assert.throws(
        () =>
          assertResourceBudgets({
            taskDir: guardDir,
            minMemGiB: 16,
            maxJobs: 4,
            memoryProbe: () => ({ hostMemAvailableMiB: 12000, cgroupHeadroomMiB: 12000, effectiveHeadroomMiB: 12000 }),
            diskProbe: () => 50000,
          }),
        /Insufficient memory headroom/
      );

      const env = buildChildEnv({
        cachePolicy: 'cold-all-isolated',
        taskDir: guardDir,
        maxJobs: 4,
        runLabel: 'unit-cold',
      });
      assert.equal(env.LAKEPORT_NO_SHARED_LEAN_CACHE, '1');
      assert.equal(env.LAKEPORT_NO_SHARED_OBJ_CACHE, '1');
      assert.equal(env.LAKEPORT_LEAN_JOBS, '4');
      assert.ok(!env.TMPDIR.startsWith('/dev/shm'));
      assert.ok(env.LAKEPORT_RUNTIME_CACHE_DIR.includes('isolated-caches'));
    } finally {
      rmSync(guardDir, { recursive: true, force: true });
    }
  });

  test('deterministic edit seeds and exact percentile math', () => {
    const a1 = createEditPlan({ projectDir: SAMPLE_APP, editClass: 'edit_css', sampleIndex: 7, seed: 20261122 });
    const a2 = createEditPlan({ projectDir: SAMPLE_APP, editClass: 'edit_css', sampleIndex: 7, seed: 20261122 });
    const b1 = createEditPlan({ projectDir: SAMPLE_APP, editClass: 'edit_css', sampleIndex: 8, seed: 20261122 });
    assert.equal(a1.nextContent, a2.nextContent);
    assert.notEqual(a1.nextContent, b1.nextContent);

    const dist = summarizeDistribution([10, 20, 30, 40, 50, 60, 70, 80, 90, 100]);
    assert.equal(dist.n, 10);
    assert.equal(dist.minMs, 10);
    assert.equal(dist.maxMs, 100);
    assert.equal(dist.p50Ms, 55);
    assert.equal(dist.p50NearestRankMs, 50);
    assert.equal(dist.p95Ms, 95.5);
    assert.equal(dist.p95NearestRankMs, 100);
  });
});
