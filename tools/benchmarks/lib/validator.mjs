/**
 * Strict completeness, clock-integrity, phase-schema, state-retention,
 * percentile-data, and provenance validator for benchmark runs.
 */

import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import {
  BUILD_CLASSES,
  CANONICAL_PHASES,
  EDIT_CLASSES,
  EVIDENCE_CLASSES,
  LIFECYCLE_SCENARIO_CLASSES,
  RELOAD_CLASSIFICATIONS,
  REQUIRED_ASSERTION_KEYS,
} from './schema.mjs';
import { summarizeDistribution } from './stats.mjs';

const VALID_PHASE_STATUSES = new Set(['measured', 'not_applicable', 'unavailable_from_cli']);
const FORBIDDEN_FRAME_SOURCES = new Set(['sse', 'sse-receipt', 'dom-mutation', 'dom_mutation']);

function isFiniteNum(v) {
  return typeof v === 'number' && Number.isFinite(v);
}

export function validateClockCalibration(cal, errors) {
  if (!cal || typeof cal !== 'object') {
    errors.push('bad_clock: missing clockCalibration in manifest');
    return;
  }
  if (cal.monotonicVerified !== true) {
    errors.push('bad_clock: clockCalibration.monotonicVerified must be true');
  }
  if (!isFiniteNum(cal.minRttMs) || cal.minRttMs < 0) {
    errors.push(`bad_clock: invalid clockCalibration.minRttMs (${cal.minRttMs})`);
  }
  if (!isFiniteNum(cal.clockUncertaintyMs) || cal.clockUncertaintyMs < 0) {
    errors.push(`bad_clock: invalid clockCalibration.clockUncertaintyMs (${cal.clockUncertaintyMs})`);
  }
  if (!isFiniteNum(cal.browserEpochMinusNodeMonoMs)) {
    errors.push('bad_clock: invalid clockCalibration.browserEpochMinusNodeMonoMs');
  }
  if (!Number.isInteger(cal.pings) || cal.pings < 3) {
    errors.push(`bad_clock: clockCalibration.pings must be >= 3 (got ${cal.pings})`);
  }
}

export function validateEditSample(rec, errors) {
  const id = `${rec.className}#${rec.sampleIndex}`;

  if (rec.synthetic === true || rec.backfilled === true) {
    errors.push(`synthetic_data: ${id} is marked synthetic/backfilled`);
  }

  if (!RELOAD_CLASSIFICATIONS.includes(rec.reloadClassification)) {
    errors.push(`invalid_classification: ${id} has unknown reloadClassification '${rec.reloadClassification}'`);
  }

  // 1. Validate all 11 canonical phases exist and have monotonic timestamps/durations.
  if (!rec.phases || typeof rec.phases !== 'object') {
    errors.push(`missing_phase: ${id} missing phases object`);
  } else {
    let prevEndMs = -Infinity;
    for (const phaseName of CANONICAL_PHASES) {
      const p = rec.phases[phaseName];
      if (!p || typeof p !== 'object') {
        errors.push(`missing_phase: ${id} missing canonical phase '${phaseName}'`);
        continue;
      }
      if (!VALID_PHASE_STATUSES.has(p.status)) {
        errors.push(`missing_phase: ${id}.${phaseName} has invalid status '${p.status}'`);
      }
      if (typeof p.source !== 'string' || p.source.length === 0) {
        errors.push(`missing_phase: ${id}.${phaseName} missing non-empty source`);
      }
      if (p.status === 'measured') {
        if (!isFiniteNum(p.durationMs) || p.durationMs < 0) {
          errors.push(`bad_clock: ${id}.${phaseName} has invalid negative/non-finite durationMs (${p.durationMs})`);
        }
        if (p.startMs !== null && p.endMs !== null) {
          if (!isFiniteNum(p.startMs) || !isFiniteNum(p.endMs)) {
            errors.push(`bad_clock: ${id}.${phaseName} has non-finite startMs/endMs`);
          } else if (p.endMs < p.startMs) {
            errors.push(`bad_clock: ${id}.${phaseName} endMs (${p.endMs}) < startMs (${p.startMs})`);
          } else if (p.startMs < prevEndMs - 0.5) {
            // Allow sub-0.5ms clock calibration tolerance only when crossing Node/Browser boundary
            const tol = phaseName === 'transfer' || phaseName === 'detect' ? 5.0 : 0.05;
            if (p.startMs < prevEndMs - tol) {
              errors.push(
                `bad_clock: ${id}.${phaseName} startMs (${p.startMs}) precedes prior phase endMs (${prevEndMs}) beyond tolerance ${tol}ms`
              );
            }
          }
          if (isFiniteNum(p.endMs) && p.endMs > prevEndMs) {
            prevEndMs = p.endMs;
          }
        }
      }
      if (phaseName === 'frame' && FORBIDDEN_FRAME_SOURCES.has(String(p.source).toLowerCase())) {
        errors.push(`invalid_presentation: ${id}.frame cannot claim presentation from '${p.source}'`);
      }
    }
  }

  // 2. Validate total latency clock integrity when outcome is ok.
  if (rec.outcome === 'ok') {
    if (!isFiniteNum(rec.totalEditToFrameMs) || rec.totalEditToFrameMs < 0) {
      errors.push(`bad_clock: ${id} invalid totalEditToFrameMs (${rec.totalEditToFrameMs})`);
    }
    const framePhase = rec.phases?.frame;
    if (!framePhase || framePhase.status !== 'measured') {
      errors.push(`missing_phase: ${id} succeeded but frame phase is not measured`);
    }
    if (isFiniteNum(rec.saveStartMs) && isFiniteNum(rec.frameObservedMs)) {
      if (rec.frameObservedMs < rec.saveStartMs) {
        errors.push(`bad_clock: ${id} frameObservedMs (${rec.frameObservedMs}) < saveStartMs (${rec.saveStartMs})`);
      }
    }
    if (isFiniteNum(rec.domMutatedMs) && isFiniteNum(rec.frameObservedMs)) {
      if (rec.frameObservedMs < rec.domMutatedMs - 0.05) {
        errors.push(`bad_clock: ${id} frameObservedMs (${rec.frameObservedMs}) precedes domMutatedMs (${rec.domMutatedMs})`);
      }
    }
  }

  // 3. Validate presentation semantics honesty.
  if (!rec.presentation || typeof rec.presentation !== 'object') {
    errors.push(`invalid_presentation: ${id} missing presentation metadata`);
  } else {
    if (rec.presentation.sseIsPresentation !== false) {
      errors.push(`invalid_presentation: ${id} sseIsPresentation must be false`);
    }
    if (rec.presentation.domMutationIsPresentation !== false) {
      errors.push(`invalid_presentation: ${id} domMutationIsPresentation must be false`);
    }
    if (rec.presentation.isPhysicalDisplayScanout !== false) {
      errors.push(`invalid_presentation: ${id} headless runner cannot claim physical display scanout`);
    }
  }

  // 4. Validate interactive state/focus/selection/scroll/IME/effect assertions.
  const a = rec.assertions;
  if (!a || typeof a !== 'object') {
    errors.push(`state_retention: ${id} missing assertions object`);
    return;
  }

  if (rec.outcome === 'ok' && EDIT_CLASSES.includes(rec.className)) {
    if (rec.className !== 'edit_target_specific') {
      for (const k of REQUIRED_ASSERTION_KEYS) {
        if (a[k] !== true) {
          errors.push(`state_retention: ${id} required assertion '${k}' failed (${a[k]})`);
        }
      }
      if (typeof a.staleEffectCallbacks !== 'number' || a.staleEffectCallbacks !== 0) {
        errors.push(`state_retention: ${id} staleEffectCallbacks must be 0 (got ${a.staleEffectCallbacks})`);
      }
      if (rec.reloadClassification === 'target_restart_full_reload') {
        errors.push(`state_retention: ${id} performed target_restart_full_reload instead of live HMR`);
      }
    } else {
      // Target-specific edits must explicitly classify live HMR vs full restart.
      if (rec.reloadClassification === 'target_restart_full_reload') {
        if (a.restartExplicitlyClassified !== true) {
          errors.push(`state_retention: ${id} target restart was not explicitly classified`);
        }
      } else {
        for (const k of REQUIRED_ASSERTION_KEYS) {
          if (a[k] !== true) {
            errors.push(`state_retention: ${id} live target edit failed assertion '${k}' (${a[k]})`);
          }
        }
      }
    }
  }

  if (rec.className === 'edit_failure_retains_gen') {
    if (rec.outcome !== 'rejected_activation' && rec.outcome !== 'retained_old_generation') {
      errors.push(`state_retention: ${id} failure scenario must record rejected_activation/retained_old_generation (got ${rec.outcome})`);
    }
    if (a.oldGenerationRetained !== true) {
      errors.push(`state_retention: ${id} edit failure did not retain old checked generation`);
    }
    if (a.oldAppResponsive !== true) {
      errors.push(`state_retention: ${id} old checked generation was not responsive during/after edit failure`);
    }
    if (a.stateRetained !== true) {
      errors.push(`state_retention: ${id} app state was lost on failed edit`);
    }
  }

  if (rec.className === 'edit_slow_proof_retains_gen') {
    if (a.oldGenerationActiveDuringSlowCheck !== true) {
      errors.push(`state_retention: ${id} old checked generation was not active during slow proof`);
    }
    if (a.oldAppResponsiveDuringSlowCheck !== true) {
      errors.push(`state_retention: ${id} old checked generation was not responsive during slow proof`);
    }
    if (a.noUnprovedIntermediateActivation !== true) {
      errors.push(`state_retention: ${id} unproved intermediate build activated during slow proof`);
    }
  }

  if (rec.className === 'composition_defer_supersede') {
    if (a.deferredWhileComposing !== true) {
      errors.push(`state_retention: ${id} HMR was not deferred during active IME composition`);
    }
    if (a.candidateASuperseded !== true) {
      errors.push(`state_retention: ${id} candidate A was not superseded by candidate B`);
    }
    if (a.candidateANeverActivated !== true) {
      errors.push(`state_retention: ${id} superseded candidate A unexpectedly activated`);
    }
    if (a.candidateBActivatedOnEnd !== true) {
      errors.push(`state_retention: ${id} candidate B did not activate on compositionend`);
    }
    if (a.effectsReconciled !== true || a.staleEffectCallbacks !== 0) {
      errors.push(`state_retention: ${id} effects were not reconciled cleanly after composition deferral`);
    }
  }
}

export function validateBuildSample(rec, errors) {
  const id = `${rec.className}#${rec.sampleIndex}`;
  if (rec.synthetic === true || rec.backfilled === true) {
    errors.push(`synthetic_data: ${id} is marked synthetic/backfilled`);
  }
  if (rec.outcome === 'ok') {
    if (!isFiniteNum(rec.totalWallMs) || rec.totalWallMs < 0) {
      errors.push(`bad_clock: ${id} invalid totalWallMs (${rec.totalWallMs})`);
    }
    if (!rec.resources || !isFiniteNum(rec.resources.peakRssBytes) || rec.resources.peakRssBytes <= 0) {
      errors.push(`missing_resource: ${id} missing valid peakRssBytes`);
    }
  }
}

export function validateRunData({
  manifest,
  records,
  summary = null,
  requireFinal = false,
  minEditSamples = 100,
  minBuildRepeats = 1,
}) {
  const errors = [];
  const warnings = [];

  if (!manifest || typeof manifest !== 'object') {
    return { ok: false, errors: ['missing_manifest: manifest.json missing or invalid'], warnings, counts: {} };
  }

  // Provenance & binding checks
  if (!manifest.cli || !manifest.cli.cliSha256 || !manifest.cli.cliPath) {
    errors.push('provenance: manifest missing cli.cliPath / cli.cliSha256');
  }
  if (!manifest.cli?.sourceSha) {
    errors.push('provenance: manifest missing cli.sourceSha');
  }
  if (manifest.cli?.isLakeportTiming === true) {
    if (manifest.cli.evidenceClass !== EVIDENCE_CLASSES.LAKEPORT_MEASURED) {
      errors.push('provenance: isLakeportTiming=true requires evidenceClass=lakeport-measured-artifact-bound');
    }
    if (manifest.cli.cliSourceSha !== manifest.cli.sourceSha) {
      errors.push(
        `provenance: stale/mismatched CLI binding (cliSourceSha=${manifest.cli.cliSourceSha} != sourceSha=${manifest.cli.sourceSha})`
      );
    }
  } else if (requireFinal) {
    errors.push(
      'provenance: --require-final rejects non-Lakeport protocol fixture runs (isLakeportTiming=false)'
    );
  }
  if (!manifest.cachePolicy || !manifest.coldDefinition) {
    errors.push('provenance: manifest missing cachePolicy or coldDefinition');
  }
  if (manifest.sourceTreeUnmodified !== true) {
    errors.push('workspace_integrity: sourceTreeUnmodified is not true (user app must never be edited)');
  }
  if (!isFiniteNum(manifest.pollGranularityMs) || manifest.pollGranularityMs < 0) {
    errors.push(`provenance: invalid pollGranularityMs (${manifest.pollGranularityMs})`);
  }

  const requestedClasses = Array.isArray(manifest.requestedClasses) ? manifest.requestedClasses : [];
  const hasBrowserClasses = requestedClasses.some(
    (c) => EDIT_CLASSES.includes(c) || LIFECYCLE_SCENARIO_CLASSES.includes(c)
  );
  if (hasBrowserClasses) {
    validateClockCalibration(manifest.clockCalibration, errors);
  }

  // Record-level checks & deduplication
  const seenKeys = new Set();
  const byClass = new Map();
  for (const cls of requestedClasses) {
    byClass.set(cls, { ok: [], failed: [], rejected: [], all: [] });
  }

  for (const rec of records) {
    if (!rec || typeof rec !== 'object' || !rec.className || !Number.isInteger(rec.sampleIndex)) {
      errors.push('schema: malformed sample record missing className or integer sampleIndex');
      continue;
    }
    const key = `${rec.className}:${rec.sampleIndex}`;
    if (seenKeys.has(key)) {
      errors.push(`duplicate_sample: duplicate record for ${key}`);
      continue;
    }
    seenKeys.add(key);

    if (!byClass.has(rec.className)) {
      byClass.set(rec.className, { ok: [], failed: [], rejected: [], all: [] });
    }
    const bucket = byClass.get(rec.className);
    bucket.all.push(rec);

    if (BUILD_CLASSES.includes(rec.className)) {
      validateBuildSample(rec, errors);
      if (rec.outcome === 'ok') bucket.ok.push(rec);
      else bucket.failed.push(rec);
    } else if (EDIT_CLASSES.includes(rec.className) || LIFECYCLE_SCENARIO_CLASSES.includes(rec.className)) {
      validateEditSample(rec, errors);
      if (rec.outcome === 'ok') bucket.ok.push(rec);
      else if (rec.outcome === 'rejected_activation' || rec.outcome === 'retained_old_generation') {
        bucket.rejected.push(rec);
      } else {
        bucket.failed.push(rec);
      }
    } else {
      errors.push(`schema: unknown className '${rec.className}'`);
    }
  }

  // Completeness & percentile data checks
  const effectiveMinEdit = requireFinal ? Math.max(100, minEditSamples) : minEditSamples;
  const counts = {};

  for (const cls of requestedClasses) {
    const bucket = byClass.get(cls);
    counts[cls] = {
      total: bucket.all.length,
      ok: bucket.ok.length,
      rejected: bucket.rejected.length,
      failed: bucket.failed.length,
    };

    if (BUILD_CLASSES.includes(cls)) {
      const targetN = manifest.buildRepeats ?? minBuildRepeats;
      if (bucket.ok.length < Math.max(minBuildRepeats, targetN)) {
        errors.push(
          `incomplete_data: build class '${cls}' has ${bucket.ok.length} ok samples < required ${Math.max(minBuildRepeats, targetN)}`
        );
      }
    } else if (EDIT_CLASSES.includes(cls)) {
      const targetN = requireFinal ? effectiveMinEdit : (manifest.editSamples ?? effectiveMinEdit);
      if (bucket.ok.length < targetN) {
        errors.push(
          `incomplete_percentile_data: edit class '${cls}' has ${bucket.ok.length} valid samples < required ${targetN}` +
            (requireFinal ? ' (final p95 requires >= 100 samples)' : '')
        );
      }
      if (requireFinal && bucket.ok.length < 100) {
        errors.push(`incomplete_percentile_data: edit class '${cls}' has n=${bucket.ok.length} < 100 for final p95`);
      }
    } else if (LIFECYCLE_SCENARIO_CLASSES.includes(cls)) {
      const validLifecycle = cls === 'edit_failure_retains_gen' ? bucket.rejected.length : bucket.ok.length;
      if (validLifecycle < 1) {
        errors.push(`incomplete_data: lifecycle class '${cls}' has 0 passing verification records`);
      }
    }
  }

  // Cross-check summary.json against raw JSONL if present
  if (summary && typeof summary === 'object' && summary.classes) {
    for (const cls of EDIT_CLASSES) {
      if (!summary.classes[cls]) continue;
      const bucket = byClass.get(cls);
      if (!bucket) continue;
      const rawVals = bucket.ok.map((r) => r.totalEditToFrameMs);
      const recomputed = summarizeDistribution(rawVals);
      const reported = summary.classes[cls].latency;
      if (!reported || reported.n !== recomputed.n) {
        errors.push(
          `summary_mismatch: ${cls} reported n=${reported?.n} != recomputed raw ok n=${recomputed.n}`
        );
      } else if (recomputed.n > 0) {
        if (Math.abs(reported.p50Ms - recomputed.p50Ms) > 0.01) {
          errors.push(`summary_mismatch: ${cls} reported p50Ms=${reported.p50Ms} != recomputed ${recomputed.p50Ms}`);
        }
        if (Math.abs(reported.p95Ms - recomputed.p95Ms) > 0.01) {
          errors.push(`summary_mismatch: ${cls} reported p95Ms=${reported.p95Ms} != recomputed ${recomputed.p95Ms}`);
        }
      }
    }
  }

  if (manifest.cli?.isLakeportTiming === false) {
    warnings.push('EVIDENCE_WARNING: This run used a protocol fixture (NOT Lakeport timings).');
  }

  return {
    ok: errors.length === 0,
    errors,
    warnings,
    counts,
  };
}

export function loadRunDir(runDir) {
  const manifestPath = join(runDir, 'manifest.json');
  const samplesPath = join(runDir, 'samples.jsonl');
  const summaryPath = join(runDir, 'summary.json');

  if (!existsSync(manifestPath)) {
    throw new Error(`Missing manifest.json in ${runDir}`);
  }
  const manifest = JSON.parse(readFileSync(manifestPath, 'utf8'));
  const records = [];
  if (existsSync(samplesPath)) {
    const lines = readFileSync(samplesPath, 'utf8').split('\n').filter((l) => l.trim().length > 0);
    for (let i = 0; i < lines.length; i++) {
      try {
        records.push(JSON.parse(lines[i]));
      } catch (err) {
        throw new Error(`Invalid JSON on line ${i + 1} of ${samplesPath}: ${err.message}`);
      }
    }
  }
  const summary = existsSync(summaryPath) ? JSON.parse(readFileSync(summaryPath, 'utf8')) : null;
  return { manifest, records, summary };
}

export function validateRunDir(runDir, options = {}) {
  const { manifest, records, summary } = loadRunDir(runDir);
  return validateRunData({ manifest, records, summary, ...options });
}
