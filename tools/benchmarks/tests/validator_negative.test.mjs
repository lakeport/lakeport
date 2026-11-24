import { describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  CANONICAL_PHASES,
  EVIDENCE_CLASSES,
  HARNESS_SCHEMA_VERSION,
  IME_INPUT_SEMANTICS,
  PRESENTATION_SEMANTICS,
  TRUST_BOUNDARY_KINDS,
  makePhaseEntry,
} from '../lib/schema.mjs';
import {
  DEFAULT_TASK_ROOT,
  assertBoundedJobs,
  assertDiskBackedPath,
  assertResourceBudgets,
} from '../lib/resources.mjs';
import {
  extractCacheStatsFromBuildManifest,
  mapBuildManifestPhaseTimings,
  runBenchmarkMatrix,
} from '../lib/runner.mjs';
import { summarizeDistribution } from '../lib/stats.mjs';
import { validateRunData } from '../lib/validator.mjs';
import {
  assertDisjointWorkspacePaths,
  buildChildEnv,
  createCliBuildReceipt,
  createDisposableProjectCopy,
  hashSourceTree,
  verifyCliBinding,
} from '../lib/workspace.mjs';
import {
  computeSlowProofExpected,
  createEditPlan,
  discoverEditableFiles,
} from '../lib/edits.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const FIXTURE_DIR = join(HERE, '../fixtures');
const MOCK_CLI = join(FIXTURE_DIR, 'mock-lakeport-cli.mjs');
const SAMPLE_APP = join(FIXTURE_DIR, 'sample-app');
const REPO_ROOT = join(HERE, '../../..');
const CONFORMANCE_APP = join(REPO_ROOT, 'examples/benchmark-conformance');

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

function makeValidRetentionEvidence(overrides = {}) {
  return {
    runtimeDetected: true,
    runtimeKind: 'fixture-bench-app',
    countBefore: 1,
    countAfter: 1,
    focusBeforeId: 'bench-input',
    focusAfterId: 'bench-input',
    selectionBefore: { start: 2, end: 8, dir: 'forward' },
    selectionAfter: { start: 2, end: 8, dir: 'forward' },
    scrollBefore: { top: 96, left: 14 },
    scrollAfter: { top: 96, left: 14 },
    composingBefore: false,
    composingAfter: false,
    ...overrides,
  };
}

function makeValidManifest(overrides = {}) {
  return {
    schemaVersion: HARNESS_SCHEMA_VERSION,
    target: 'web',
    cli: {
      cliPath: MOCK_CLI,
      cliSha256: 'a'.repeat(64),
      sourceSha: '549b9516deadbeef',
      cliSourceSha: '549b9516deadbeef',
      evidenceClass: EVIDENCE_CLASSES.PROTOCOL_FIXTURE,
      isLakeportTiming: false,
      trustBoundary: {
        kind: TRUST_BOUNDARY_KINDS.PROTOCOL_FIXTURE,
        cryptographicallySigned: false,
      },
    },
    cachePolicy: 'cold-project',
    coldDefinition: 'Fresh disposable copy; shared caches disabled and untouched.',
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
    retentionEvidence: makeValidRetentionEvidence(),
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
  test('artifact paths reject dangling and multi-hop shared-memory links before mkdir', () => {
    const work = join(DEFAULT_TASK_ROOT, `bench-path-guard-${process.pid}-${Date.now()}`);
    mkdirSync(work, { recursive: true });
    const target = `/dev/shm/lakeport-bench-must-not-create-${process.pid}`;
    try {
      assert.equal(existsSync(target), false);
      const link = join(work, 'link');
      const alias = join(work, 'alias');
      symlinkSync(target, link);
      symlinkSync(link, alias);
      for (const path of [link, join(link, 'child'), join(alias, 'child')]) {
        assert.throws(() => assertDiskBackedPath(path), /\/dev\/shm/);
      }
      assert.equal(existsSync(target), false);
      symlinkSync('cycle', join(work, 'cycle'));
      assert.throws(() => assertDiskBackedPath(join(work, 'cycle', 'child')), /cycle|ELOOP/);
    } finally { rmSync(work, { recursive: true, force: true }); }
  });

  test('retention admission: rejects impossible caret offsets and changed direction', () => {
    const manifest = makeValidManifest({ requestedClasses: ['edit_css'], editSamples: 1 });
    const selection = { start: 2, end: 8, dir: 'forward' };
    for (const [before, after] of [
      [{ ...selection, start: -1 }, { ...selection, start: -1 }],
      [{ ...selection, start: 2.5 }, { ...selection, start: 2.5 }],
      [{ ...selection, end: Number.MAX_SAFE_INTEGER + 1 }, { ...selection, end: Number.MAX_SAFE_INTEGER + 1 }],
      [selection, { ...selection, dir: 'backward' }],
      [{ ...selection, dir: 'invalid' }, { ...selection, dir: 'invalid' }],
    ]) {
      const record = makeValidEditRecord('edit_css', 0, {
        retentionEvidence: makeValidRetentionEvidence({ selectionBefore: before, selectionAfter: after }),
      });
      const result = validateRunData({ manifest, records: [record], minEditSamples: 1 });
      assert.equal(result.ok, false, JSON.stringify({ before, after }));
      assert.ok(result.errors.some(e => /selection|caret/.test(e)), result.errors.join('; '));
    }
  });

  test('retention admission: composition requires the committed input and bounded caret', () => {
    const manifest = makeValidManifest({ requestedClasses: ['composition_defer_supersede'], editSamples: 1 });
    const makeRecord = (evidence = {}) => makeValidEditRecord('composition_defer_supersede', 0, {
      imeInputSemantics: { ...IME_INPUT_SEMANTICS },
      assertions: { ...makeValidEditRecord('edit_css', 0).assertions,
        deferredWhileComposing: true, candidateASuperseded: true,
        candidateANeverActivated: true, candidateBActivatedOnEnd: true },
      retentionEvidence: makeValidRetentionEvidence({ committedInputValue: '日本',
        selectionAfter: { start: 2, end: 2, dir: 'none' }, ...evidence }),
    });
    assert.equal(validateRunData({ manifest, records: [makeRecord()], minEditSamples: 1 }).ok, true);
    for (const bad of [
      { committedInputValue: undefined }, { committedInputValue: 'lost draft' },
      { selectionAfter: { start: 3, end: 3, dir: 'none' } },
      { selectionAfter: { start: 1.5, end: 1.5, dir: 'none' } },
    ]) {
      const result = validateRunData({ manifest, records: [makeRecord(bad)], minEditSamples: 1 });
      assert.equal(result.ok, false, JSON.stringify(bad));
      assert.ok(result.errors.some(e => /selection|caret|committed/.test(e)), result.errors.join('; '));
    }
    for (const key of ['stateRetained', 'focusRetained', 'selectionRetained', 'scrollRetained', 'imePolicyVerified']) {
      const record = makeRecord();
      record.assertions[key] = false;
      const result = validateRunData({ manifest, records: [record], minEditSamples: 1 });
      assert.equal(result.ok, false, key);
      assert.ok(result.errors.some(e => e.includes(`required assertion '${key}'`)), result.errors.join('; '));
    }
  });

  test('admission selection: rejects empty, unknown or duplicate requested classes', () => {
    for (const requireFinal of [false, true]) for (const requestedClasses of [undefined, [], ['unknown_class'], ['edit_css', 'edit_css']]) {
      const result = validateRunData({
        manifest: makeValidManifest({ requestedClasses }), records: [], minEditSamples: 1, requireFinal,
      });
      assert.equal(result.ok, false, JSON.stringify(requestedClasses));
      assert.ok(result.errors.some((e) => e.includes('requestedClasses')), result.errors.join('; '));
    }
  });

  test('admission selection: cannot hide a failed record in an unrequested known class', () => {
    const result = validateRunData({
      manifest: makeValidManifest({ requestedClasses: ['edit_css'] }),
      records: [makeValidEditRecord('edit_css', 0), makeValidEditRecord('edit_css', 1),
        { className: 'warm_build', sampleIndex: 0, outcome: 'failed', exitCode: 1 }],
      minEditSamples: 2,
    });
    assert.equal(result.ok, false);
    assert.ok(result.errors.some((e) => e.includes('unrequested')), result.errors.join('; '));
  });

  test('admission selection: rejects malformed sample counts and missing sample indices', () => {
    for (const editSamples of ['not-a-count', -1, 1.5, Number.NaN]) {
      const result = validateRunData({
        manifest: makeValidManifest({ requestedClasses: ['edit_css'], editSamples }),
        records: [], minEditSamples: 1,
      });
      assert.equal(result.ok, false, String(editSamples));
      assert.ok(result.errors.some((e) => e.includes('editSamples')), result.errors.join('; '));
    }
    for (const indices of [[-1, 0], [0, 2], [0, Number.MAX_SAFE_INTEGER + 1]]) {
      const result = validateRunData({
        manifest: makeValidManifest({ requestedClasses: ['edit_css'] }),
        records: indices.map((i) => makeValidEditRecord('edit_css', i)), minEditSamples: 2,
      });
      assert.equal(result.ok, false, JSON.stringify(indices));
      assert.ok(result.errors.some((e) => /sampleIndex|sample_indices/.test(e)), result.errors.join('; '));
    }
  });

  test('admission selection: ok build outcome cannot conceal nonzero exit or timeout', () => {
    for (const bad of [{ exitCode: 1 }, { exitCode: 0, timedOut: true }]) {
      const result = validateRunData({
        manifest: makeValidManifest({ requestedClasses: ['cold_build'] }),
        records: [{ className: 'cold_build', sampleIndex: 0, outcome: 'ok', totalWallMs: 10,
          resources: { peakRssBytes: 1024 }, exitCode: 0, timedOut: false, ...bad }],
      });
      assert.equal(result.ok, false, JSON.stringify(bad));
      assert.ok(result.errors.some((e) => e.includes('build_outcome')), result.errors.join('; '));
    }
  });

  test('accepts a valid calibrated, phase-complete, non-vacuous state-retaining record set', () => {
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

  test('NEGATIVE: bad clock (non-monotonic, excessive uncertainty, mismatched total, phase-sum overflow) fails', () => {
    const badCalManifest = makeValidManifest({
      clockCalibration: {
        pings: 9,
        minRttMs: 140,
        clockUncertaintyMs: 70,
        browserEpochMinusNodeMonoMs: 0,
        monotonicVerified: false,
      },
    });
    const badRec = makeValidEditRecord('edit_css', 0);
    badRec.phases.compile.durationMs = -3.5;
    badRec.phases.frame.endMs = badRec.phases.frame.startMs - 5;
    badRec.frameObservedMs = badRec.domMutatedMs - 2;

    const badTotalRec = makeValidEditRecord('edit_view_lp', 0);
    badTotalRec.totalEditToFrameMs = 9999;

    const badSumRec = makeValidEditRecord('edit_view_lp', 1);
    badSumRec.phases.compile.durationMs = 500;

    const res = validateRunData({
      manifest: badCalManifest,
      records: [badRec, makeValidEditRecord('edit_css', 1), badTotalRec, badSumRec],
      requireFinal: false,
      minEditSamples: 2,
    });
    assert.equal(res.ok, false);
    assert.ok(res.errors.some((e) => e.includes('bad_clock: clockCalibration.monotonicVerified')));
    assert.ok(res.errors.some((e) => e.includes('exceeds max allowed')));
    assert.ok(res.errors.some((e) => e.includes('bad_clock: edit_css#0.compile')));
    assert.ok(res.errors.some((e) => e.includes('bad_clock: edit_css#0.frame')));
    assert.ok(res.errors.some((e) => e.includes('frameObservedMs') && e.includes('precedes domMutatedMs')));
    assert.ok(res.errors.some((e) => e.includes('disagrees with frameObservedMs-saveStartMs')));
    assert.ok(res.errors.some((e) => e.includes('sum of measured phases')));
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

  test('NEGATIVE: claiming presentation from SSE or DOM mutation or physical scanout fails validation', () => {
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

  test('NEGATIVE: vacuous retention probes (BODY focus, null selection, scrollTop=0, missing evidence) fail validation', () => {
    const manifest = makeValidManifest();
    const missingEv = makeValidEditRecord('edit_css', 0);
    delete missingEv.retentionEvidence;

    const vacuousBody = makeValidEditRecord('edit_css', 1, {
      retentionEvidence: makeValidRetentionEvidence({
        runtimeDetected: false,
        countBefore: 0,
        countAfter: 0,
        focusBeforeId: 'BODY',
        focusAfterId: 'BODY',
        selectionBefore: { start: null, end: null, dir: null },
        selectionAfter: { start: null, end: null, dir: null },
        scrollBefore: { top: 0, left: 0 },
        scrollAfter: { top: 0, left: 0 },
      }),
    });

    const res = validateRunData({
      manifest,
      records: [missingEv, vacuousBody, makeValidEditRecord('edit_view_lp', 0), makeValidEditRecord('edit_view_lp', 1)],
      requireFinal: false,
      minEditSamples: 2,
    });
    assert.equal(res.ok, false);
    assert.ok(res.errors.some((e) => e.includes('missing_retention_evidence')));
    assert.ok(res.errors.some((e) => e.includes('runtimeDetected is not true')));
    assert.ok(res.errors.some((e) => e.includes("focusBeforeId='BODY'")));
    assert.ok(res.errors.some((e) => e.includes('requires numeric selectionBefore/selectionAfter')));
    assert.ok(res.errors.some((e) => e.includes('scrollBefore.top > 0')));
    assert.ok(res.errors.some((e) => e.includes('non-zero countBefore')));
  });

  test('NEGATIVE: synthetic CDP IME cannot claim physical OS IME', () => {
    const manifest = makeValidManifest({ requestedClasses: ['composition_defer_supersede'] });
    const badIme = makeValidEditRecord('composition_defer_supersede', 0, {
      imeInputSemantics: {
        ...IME_INPUT_SEMANTICS,
        isPhysicalOsIme: true,
      },
      assertions: {
        deferredWhileComposing: true,
        candidateASuperseded: true,
        candidateANeverActivated: true,
        candidateBActivatedOnEnd: true,
        stateRetained: true,
        focusRetained: true,
        selectionRetained: true,
        scrollRetained: true,
        imePolicyVerified: true,
        effectsReconciled: true,
        staleEffectCallbacks: 0,
      },
    });
    const res = validateRunData({ manifest, records: [badIme], requireFinal: false, minEditSamples: 1 });
    assert.equal(res.ok, false);
    assert.ok(res.errors.some((e) => e.includes('invalid_ime_claim') && e.includes('isPhysicalOsIme')));
  });

  test('NEGATIVE: incorrect state retention and silent restart fail validation', () => {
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

  test('NEGATIVE: incomplete percentile data, censored failed samples, and tampered summary fail', () => {
    const manifest = makeValidManifest({ editSamples: 100 });
    const failedSample = makeValidEditRecord('edit_view_lp', 1, { outcome: 'failed' });
    const records = [
      makeValidEditRecord('edit_css', 0),
      makeValidEditRecord('edit_css', 1, { synthetic: true }),
      makeValidEditRecord('edit_view_lp', 0),
      failedSample,
    ];
    const tamperedSummary = {
      classes: {
        edit_css: { latency: { n: 2, p50Ms: 0.01, p95Ms: 0.02 }, failedCount: 0, rejectedActivationCount: 0 },
        edit_view_lp: { latency: { n: 1, p50Ms: 28.5, p95Ms: 28.5 }, failedCount: 0, rejectedActivationCount: 0 },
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
    assert.ok(res.errors.some((e) => e.includes('censored_samples') && e.includes('edit_view_lp')));
    assert.ok(res.errors.some((e) => e.includes('summary_mismatch') && e.includes('failedCount')));
    assert.ok(res.errors.some((e) => e.includes('--require-final rejects non-Lakeport protocol fixture')));
  });

  test('NEGATIVE: replayable CLI build receipt required, rejects modified binary, mismatched SHA, legacy v1, or false signed claim', () => {
    const workDir = join(DEFAULT_TASK_ROOT, `bench-receipt-test-${process.pid}`);
    const repoDir = join(workDir, 'repo');
    mkdirSync(join(repoDir, 'packages/lakeport-cli/src'), { recursive: true });
    const gitEnv = { ...process.env };
    delete gitEnv.GIT_DIR;
    delete gitEnv.GIT_WORK_TREE;
    delete gitEnv.GIT_INDEX_FILE;
    const runGit = (...args) =>
      execFileSync('git', ['-C', repoDir, ...args], { encoding: 'utf8', env: gitEnv }).trim();
    try {
      writeFileSync(join(repoDir, 'packages/lakeport-cli/src/Main.lean'), '-- cli stub\n', 'utf8');
      runGit('init');
      runGit('add', '.');
      runGit('-c', 'user.name=Bench Test', '-c', 'user.email=bench@example.invalid', 'commit', '-m', 'init');
      const headSha = runGit('rev-parse', 'HEAD');

      // Fixture CLI without --non-lakeport-fixture must fail
      assert.throws(
        () => verifyCliBinding({ cliPath: MOCK_CLI, sourceSha: headSha, nonLakeportFixture: false }),
        /PROTOCOL_FIXTURE_NOT_LAKEPORT/
      );

      // Fake real binary (prints non-fixture version) without receipt must fail
      const fakeBin = join(workDir, 'fake-lakeport');
      writeFileSync(fakeBin, '#!/bin/sh\necho "lakeport 0.1.0"\n', { mode: 0o755 });
      assert.throws(
        () => verifyCliBinding({ cliPath: fakeBin, sourceSha: headSha, nonLakeportFixture: false }),
        /--cli-receipt PATH is required/
      );

      // Legacy v1 receipt must fail with actionable migration diagnostic
      const legacyPath = join(workDir, 'legacy-v1-receipt.json');
      writeFileSync(
        legacyPath,
        JSON.stringify({
          schemaVersion: 'lakeport-cli-build-receipt/1',
          cliPath: fakeBin,
          sourceSha: headSha,
        }),
        'utf8'
      );
      assert.throws(
        () =>
          verifyCliBinding({
            cliPath: fakeBin,
            sourceSha: headSha,
            cliReceiptPath: legacyPath,
            nonLakeportFixture: false,
          }),
        /legacy schemaVersion 'lakeport-cli-build-receipt\/1'.*capture-build/
      );

      // Valid manual v2 receipt created via createCliBuildReceipt succeeds for non-final smoke
      // with explicit operator-asserted-manual unsigned trust boundary (rejected by --require-final)
      const receipt = createCliBuildReceipt({
        cliPath: fakeBin,
        sourceRoot: repoDir,
        sourceSha: headSha,
        sourceTreeDirty: false,
        inputPaths: ['packages/lakeport-cli/src'],
        toolchain: {
          compiler: 'lean 4.35.0 + emcc 3.1.44',
          manifestPath: join(FIXTURE_DIR, 'toolchain-manifest.json'),
          manifestSha256: 'c'.repeat(64),
        },
        buildCommand: ['bash', 'packages/lakeport-cli/build.sh'],
        buildOutput: {
          exitCode: 0,
          summary: `Manual smoke build of ${fakeBin}`,
        },
      });
      const receiptPath = join(workDir, 'cli-receipt.json');
      writeFileSync(receiptPath, JSON.stringify(receipt, null, 2), 'utf8');

      const binding = verifyCliBinding({
        cliPath: fakeBin,
        sourceSha: headSha,
        cliReceiptPath: receiptPath,
        toolchainManifestSha256: receipt.toolchain.manifestSha256,
        nonLakeportFixture: false,
      });
      assert.equal(binding.isLakeportTiming, true);
      assert.equal(binding.trustBoundary.kind, TRUST_BOUNDARY_KINDS.OPERATOR_ASSERTED_LOCAL_RECEIPT);
      assert.equal(binding.trustBoundary.cryptographicallySigned, false);
      assert.equal(binding.trustBoundary.eligibleForFinal, false);

      // Mismatched sourceSha fails
      assert.throws(
        () =>
          verifyCliBinding({
            cliPath: fakeBin,
            sourceSha: 'different9999',
            cliReceiptPath: receiptPath,
            toolchainManifestSha256: receipt.toolchain.manifestSha256,
            nonLakeportFixture: false,
          }),
        /source SHA mismatch/
      );

      // Mutating binary after receipt creation MUST fail (binary SHA-256 mismatch)
      writeFileSync(fakeBin, '#!/bin/sh\necho "lakeport 0.1.0-tampered"\n', { mode: 0o755 });
      assert.throws(
        () =>
          verifyCliBinding({
            cliPath: fakeBin,
            sourceSha: headSha,
            cliReceiptPath: receiptPath,
            toolchainManifestSha256: receipt.toolchain.manifestSha256,
            nonLakeportFixture: false,
          }),
        /binary digest mismatch/
      );

      // False cryptographicallySigned=true claim fails validator
      const signedLieManifest = makeValidManifest({
        cli: {
          ...binding,
          trustBoundary: { ...binding.trustBoundary, cryptographicallySigned: true },
        },
      });
      const res = validateRunData({
        manifest: signedLieManifest,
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
      assert.ok(res.errors.some((e) => e.includes('cryptographicallySigned=true')));
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  test('NEGATIVE: native target fails closed for browser classes (both runner and validator)', async () => {
    const workDir = join(DEFAULT_TASK_ROOT, `bench-native-reject-${process.pid}`);
    try {
      await assert.rejects(
        () =>
          runBenchmarkMatrix({
            cliPath: MOCK_CLI,
            projectDir: SAMPLE_APP,
            sourceSha: 'fixture-rev',
            cachePolicy: 'cold-project',
            taskDir: join(workDir, 'task'),
            outDir: join(workDir, 'out'),
            target: 'linux',
            classes: ['edit_css'],
            editSamples: 1,
            nonLakeportFixture: true,
          }),
        /cannot run browser edit-to-render\/lifecycle classes/
      );

      const nativeManifest = makeValidManifest({ target: 'linux' });
      const res = validateRunData({
        manifest: nativeManifest,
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
      assert.ok(res.errors.some((e) => e.includes('target_mismatch')));
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  test('NEGATIVE: env leakage sanitization, cold-cache violation detection, and resource guards', () => {
    const guardDir = join(DEFAULT_TASK_ROOT, `bench-unit-guard-check-${process.pid}`);
    const savedEnv = {
      LAKEPORT_NO_SHARED_LEAN_CACHE: process.env.LAKEPORT_NO_SHARED_LEAN_CACHE,
      LAKEPORT_NO_SHARED_OBJ_CACHE: process.env.LAKEPORT_NO_SHARED_OBJ_CACHE,
      LAKEPORT_RUNTIME_CACHE_DIR: process.env.LAKEPORT_RUNTIME_CACHE_DIR,
    };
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

      // Inject leaky inherited cache env vars and verify warm-project strips them
      process.env.LAKEPORT_NO_SHARED_LEAN_CACHE = '1';
      process.env.LAKEPORT_NO_SHARED_OBJ_CACHE = '1';
      process.env.LAKEPORT_RUNTIME_CACHE_DIR = '/tmp/leaky-cache';

      const warmEnv = buildChildEnv({ cachePolicy: 'warm-project', taskDir: guardDir, maxJobs: 4, runLabel: 'w' });
      assert.equal(warmEnv.LAKEPORT_NO_SHARED_LEAN_CACHE, undefined);
      assert.equal(warmEnv.LAKEPORT_NO_SHARED_OBJ_CACHE, undefined);
      assert.equal(warmEnv.LAKEPORT_RUNTIME_CACHE_DIR, undefined);

      const coldProjEnv = buildChildEnv({ cachePolicy: 'cold-project', taskDir: guardDir, maxJobs: 4, runLabel: 'cp' });
      assert.equal(coldProjEnv.LAKEPORT_NO_SHARED_LEAN_CACHE, '1');
      assert.equal(coldProjEnv.LAKEPORT_NO_SHARED_OBJ_CACHE, '1');
      assert.equal(coldProjEnv.LAKEPORT_RUNTIME_CACHE_DIR, undefined);

      const coldIsoEnv = buildChildEnv({ cachePolicy: 'cold-all-isolated', taskDir: guardDir, maxJobs: 4, runLabel: 'ci' });
      assert.equal(coldIsoEnv.LAKEPORT_NO_SHARED_LEAN_CACHE, '1');
      assert.equal(coldIsoEnv.LAKEPORT_NO_SHARED_OBJ_CACHE, '1');
      assert.ok(coldIsoEnv.LAKEPORT_RUNTIME_CACHE_DIR.includes('isolated-caches'));
      assert.ok(!coldIsoEnv.TMPDIR.startsWith('/dev/shm'));
      assert.equal(coldIsoEnv.XDG_CACHE_HOME, process.env.XDG_CACHE_HOME);

      // Cold build recording shared cache hit MUST fail validation
      const buildManifest = makeValidManifest({ requestedClasses: ['cold_build'], buildRepeats: 1 });
      const badColdRec = {
        className: 'cold_build',
        sampleIndex: 0,
        cachePolicy: 'cold-project',
        outcome: 'ok',
        exitCode: 0,
        timedOut: false,
        totalWallMs: 500,
        resources: { peakRssBytes: 1024 * 1024 },
        cache: { leanHits: 0, leanSharedHits: 2, leanMisses: 0, objHits: 0, objSharedHits: 0, objMisses: 1 },
        synthetic: false,
        backfilled: false,
      };
      const valRes = validateRunData({ manifest: buildManifest, records: [badColdRec], minBuildRepeats: 1 });
      assert.equal(valRes.ok, false);
      assert.ok(valRes.errors.some((e) => e.includes('cache_policy_violation')));
    } finally {
      for (const [k, v] of Object.entries(savedEnv)) {
        if (v === undefined) delete process.env[k];
        else process.env[k] = v;
      }
      rmSync(guardDir, { recursive: true, force: true });
    }
  });

  test('NEGATIVE: symlink escape and overlapping workspace/outDir/taskDir hazards fail closed', () => {
    const workDir = join(DEFAULT_TASK_ROOT, `bench-hazard-test-${process.pid}`);
    const projDir = join(workDir, 'proj');
    const outsideFile = join(workDir, 'secret-outside.txt');
    mkdirSync(projDir, { recursive: true });
    writeFileSync(outsideFile, 'outside', 'utf8');
    writeFileSync(join(projDir, 'app.css'), 'body {}', 'utf8');
    try {
      assert.throws(
        () =>
          assertDisjointWorkspacePaths({
            projectDir: projDir,
            taskDir: join(workDir, 'task'),
            outDir: join(projDir, 'nested-out'),
          }),
        /Destination hazard/
      );
      assert.throws(
        () =>
          assertDisjointWorkspacePaths({
            projectDir: projDir,
            taskDir: join(projDir, 'nested-task'),
            outDir: join(workDir, 'out'),
          }),
        /Destination hazard/
      );

      // Intra-project symlink is allowed and preserved
      symlinkSync('app.css', join(projDir, 'link-inside.css'));
      const h1 = hashSourceTree(projDir);
      assert.equal(h1.fileCount, 1);
      assert.equal(h1.symlinkCount, 1);

      // Escaping symlink MUST fail closed in both hashSourceTree and createDisposableProjectCopy
      symlinkSync(outsideFile, join(projDir, 'escape-link.txt'));
      assert.throws(() => hashSourceTree(projDir), /resolves outside project root/);
      assert.throws(
        () => createDisposableProjectCopy({ projectDir: projDir, taskDir: join(workDir, 'task'), label: 'esc' }),
        /resolves outside project root/
      );
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  test('real CLI build-manifest.json schema parser handles phase_timings, pruned_obsolete_artifacts, and object_cache object', () => {
    const realStyleManifest = {
      pipeline: { tailwindActive: true },
      phase_timings: [
        { phase: 'lean', duration_ms: 142.5, detail: '2 modules' },
        { phase: 'wasm_link', duration_ms: 88.2, detail: 'emcc' },
      ],
      phases: {
        lean: {
          modules: {
            'Domain.BenchState': { cached: true, shared_cache: true },
            App: { cached: false, shared_cache: false },
          },
          pruned_obsolete_artifacts: ['OldMod.olean'],
        },
        object_cache: {
          dir: '/proj/.lakeport/cache/obj',
          shared_dir: '/home/ubuntu/.cache/lakeport/obj',
          hits: 5,
          fast_hits: 2,
          shared_hits: 3,
          misses: 1,
          objects: { a: { cached: true, shared_runtime_cache: true } },
        },
      },
    };
    const cache = extractCacheStatsFromBuildManifest(realStyleManifest);
    assert.equal(cache.leanHits, 0);
    assert.equal(cache.leanSharedHits, 1);
    assert.equal(cache.leanMisses, 1);
    assert.deepEqual(cache.invalidatedModules, ['App']);
    assert.deepEqual(cache.removedArtifacts, ['OldMod.olean']);
    assert.equal(cache.objSharedHits, 3);
    assert.equal(cache.objHits, 2); // 5 total - 3 shared = 2 local (no double count!)
    assert.equal(cache.objMisses, 1);

    const timings = mapBuildManifestPhaseTimings(realStyleManifest);
    assert.equal(timings.lean, 142.5);
    assert.equal(timings.wasm_link, 88.2);
  });

  test('deterministic distinct edits work on both sample-app and real examples/benchmark-conformance', () => {
    assert.ok(existsSync(CONFORMANCE_APP), 'examples/benchmark-conformance must exist');
    const discovered = discoverEditableFiles(CONFORMANCE_APP);
    assert.ok(discovered.cssFile.endsWith('examples/benchmark-conformance/app.css'));
    assert.ok(discovered.lpFile.endsWith('examples/benchmark-conformance/src/App.lp'));
    assert.ok(discovered.leanLogicFile.endsWith('examples/benchmark-conformance/src/Domain/BenchState.lean'));
    assert.ok(discovered.targetConfigFile.endsWith('examples/benchmark-conformance/lakefile.toml'));

    for (const cls of [
      'edit_css',
      'edit_view_lp',
      'edit_lean_logic_proof',
      'edit_target_specific',
      'edit_failure_retains_gen',
      'edit_slow_proof_retains_gen',
      'composition_defer_supersede',
    ]) {
      const p0 = createEditPlan({ projectDir: CONFORMANCE_APP, editClass: cls, sampleIndex: 0, seed: 20261122 });
      const p1 = createEditPlan({ projectDir: CONFORMANCE_APP, editClass: cls, sampleIndex: 1, seed: 20261122 });
      if (cls === 'composition_defer_supersede') {
        assert.notEqual(p0.nextContentA, p0.originalContent);
        assert.notEqual(p0.nextContentB, p0.nextContentA);
        assert.notEqual(p0.nextContentB, p1.nextContentB);
      } else {
        assert.notEqual(p0.nextContent, p0.originalContent);
        assert.notEqual(p0.nextContent, p1.nextContent);
      }
      if (cls === 'edit_failure_retains_gen') {
        // Must be a real Lean proof error (not warning-only `sorry`)!
        assert.ok(!/\bsorry\b/.test(p0.nextContent));
        assert.ok(p0.nextContent.includes('def benchStepDelta : Nat := 0'));
        assert.ok(p0.nextContent.includes('by decide'));
      }
      if (cls === 'edit_slow_proof_retains_gen') {
        assert.equal(p0.slowProofExpected, computeSlowProofExpected(p0.slowProofSteps, p0.slowProofSeed));
        assert.ok(p0.nextContent.includes('theorem benchSlowProof_check'));
      }
      if (cls === 'edit_target_specific') {
        assert.ok(p0.expectedPageTitle && p0.expectedPageTitle.includes(p0.token));
      }
    }

    // Also check exact percentile math
    const dist = summarizeDistribution([10, 20, 30, 40, 50, 60, 70, 80, 90, 100]);
    assert.equal(dist.n, 10);
    assert.equal(dist.minMs, 10);
    assert.equal(dist.maxMs, 100);
    assert.equal(dist.p50Ms, 55);
    assert.equal(dist.p50NearestRankMs, 50);
    assert.equal(dist.p95Ms, 95.5);
    assert.equal(dist.p95NearestRankMs, 100);
    void copyFileSync;
  });
});
