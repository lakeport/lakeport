/**
 * Strict completeness, clock-integrity, phase-schema, state-retention,
 * non-vacuous probe evidence, percentile-data, build-receipt, and provenance
 * validator for benchmark runs.
 */

import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import {
  BROWSER_MEASURABLE_TARGETS,
  BUILD_CLASSES,
  CANONICAL_PHASES,
  CLI_RECEIPT_SCHEMA_VERSION,
  COMPOSITION_COMMIT_TEXT,
  EDIT_CLASSES,
  EVIDENCE_CLASSES,
  IME_INPUT_SEMANTICS,
  LIFECYCLE_SCENARIO_CLASSES,
  RECEIPT_CAPTURE_MODES,
  RELOAD_CLASSIFICATIONS,
  REQUIRED_ASSERTION_KEYS,
  RUNTIME_ASSET_BINDING_MODES,
  SOURCE_BINDING_MODES,
  TRUST_BOUNDARY_KINDS,
} from './schema.mjs';
import { summarizeDistribution } from './stats.mjs';
import { validateCliBuildReceipt } from './workspace.mjs';

const VALID_PHASE_STATUSES = new Set(['measured', 'not_applicable', 'unavailable_from_cli']);
const FORBIDDEN_FRAME_SOURCES = new Set(['sse', 'sse-receipt', 'dom-mutation', 'dom_mutation']);
const INVALID_FOCUS_IDS = new Set(['', 'BODY', 'HTML', 'DOCUMENT', '#document']);
const MAX_CLOCK_UNCERTAINTY_MS = 50;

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
  } else if (cal.clockUncertaintyMs > MAX_CLOCK_UNCERTAINTY_MS) {
    errors.push(
      `bad_clock: clockCalibration.clockUncertaintyMs (${cal.clockUncertaintyMs}ms) exceeds max allowed ${MAX_CLOCK_UNCERTAINTY_MS}ms`
    );
  }
  if (!isFiniteNum(cal.browserEpochMinusNodeMonoMs)) {
    errors.push('bad_clock: invalid clockCalibration.browserEpochMinusNodeMonoMs');
  }
  if (!Number.isInteger(cal.pings) || cal.pings < 3) {
    errors.push(`bad_clock: clockCalibration.pings must be >= 3 (got ${cal.pings})`);
  }
}

function validateNonVacuousRetentionEvidence(rec, errors) {
  const id = `${rec.className}#${rec.sampleIndex}`;
  const a = rec.assertions || {};
  const ev = rec.retentionEvidence;

  // For full restart, live interactive retention is not expected to be true.
  const isRestart = rec.reloadClassification === 'target_restart_full_reload';
  if (isRestart) return;

  const claimsAnyRetention =
    a.stateRetained === true ||
    a.focusRetained === true ||
    a.selectionRetained === true ||
    a.scrollRetained === true ||
    a.imePolicyVerified === true;

  if (!claimsAnyRetention) return;

  if (!ev || typeof ev !== 'object') {
    errors.push(`missing_retention_evidence: ${id} claims retention assertions without retentionEvidence payload`);
    return;
  }

  if (ev.runtimeDetected !== true) {
    errors.push(`vacuous_probe: ${id} claims retention assertions while retentionEvidence.runtimeDetected is not true`);
  }

  if (a.stateRetained === true) {
    if (!isFiniteNum(ev.countBefore) || ev.countBefore <= 0 || !isFiniteNum(ev.countAfter)) {
      errors.push(
        `vacuous_probe: ${id} stateRetained=true requires non-zero countBefore (${ev.countBefore}) and finite countAfter (${ev.countAfter})`
      );
    } else if (
      rec.className !== 'edit_failure_retains_gen' &&
      rec.className !== 'edit_slow_proof_retains_gen' &&
      ev.countAfter !== ev.countBefore
    ) {
      errors.push(
        `state_retention: ${id} stateRetained=true contradicts countBefore=${ev.countBefore} vs countAfter=${ev.countAfter}`
      );
    }
  }

  if (a.focusRetained === true) {
    const beforeId = typeof ev.focusBeforeId === 'string' ? ev.focusBeforeId.trim() : '';
    const afterId = typeof ev.focusAfterId === 'string' ? ev.focusAfterId.trim() : '';
    if (!beforeId || INVALID_FOCUS_IDS.has(beforeId.toUpperCase())) {
      errors.push(
        `vacuous_probe: ${id} focusRetained=true with invalid/vacuous focusBeforeId='${ev.focusBeforeId}'`
      );
    } else if (beforeId !== afterId) {
      errors.push(
        `state_retention: ${id} focusRetained=true contradicts focusBeforeId='${beforeId}' vs focusAfterId='${afterId}'`
      );
    }
  }

  if (a.selectionRetained === true) {
    const sb = ev.selectionBefore;
    const sa = ev.selectionAfter;
    const validNums =
      sb &&
      sa &&
      isFiniteNum(sb.start) &&
      isFiniteNum(sb.end) &&
      isFiniteNum(sa.start) &&
      isFiniteNum(sa.end);
    if (!validNums) {
      errors.push(`vacuous_probe: ${id} selectionRetained=true requires numeric selectionBefore/selectionAfter`);
    } else if (![sb, sa].every(s => Number.isSafeInteger(s.start) && Number.isSafeInteger(s.end) &&
      s.start >= 0 && s.end >= s.start && ['forward', 'backward', 'none'].includes(s.dir))) {
      errors.push(`state_retention: ${id} selection/caret must use nonnegative safe integer offsets, ordered bounds and a valid direction`);
    } else if (rec.className === 'composition_defer_supersede') {
      // DOM selection offsets are UTF-16 code units, matching JavaScript string.length.
      if (ev.committedInputValue !== COMPOSITION_COMMIT_TEXT) {
        errors.push(`state_retention: ${id} committed input does not match the composition scenario`);
      } else if (sa.end > ev.committedInputValue.length) {
        errors.push(`state_retention: ${id} post-composition caret exceeds committed input length`);
      }
    } else {
      if (sb.end <= sb.start) {
        errors.push(
          `vacuous_probe: ${id} selectionRetained=true requires non-empty selection range before edit (got ${sb.start}..${sb.end})`
        );
      }
      if (sa.start !== sb.start || sa.end !== sb.end || sa.dir !== sb.dir) {
        errors.push(
          `state_retention: ${id} selectionRetained=true contradicts before=${sb.start}..${sb.end} vs after=${sa.start}..${sa.end}`
        );
      }
    }
  }

  if (a.scrollRetained === true) {
    const scb = ev.scrollBefore;
    const sca = ev.scrollAfter;
    if (!scb || !sca || !isFiniteNum(scb.top) || !isFiniteNum(sca.top)) {
      errors.push(`vacuous_probe: ${id} scrollRetained=true requires numeric scrollBefore/scrollAfter`);
    } else if (scb.top <= 0) {
      errors.push(
        `vacuous_probe: ${id} scrollRetained=true requires non-zero scrollBefore.top > 0 (got ${scb.top})`
      );
    } else if (Math.abs(sca.top - scb.top) > 1) {
      errors.push(
        `state_retention: ${id} scrollRetained=true contradicts scrollBefore.top=${scb.top} vs scrollAfter.top=${sca.top}`
      );
    }
  }

  if (a.imePolicyVerified === true) {
    if (typeof ev.composingAfter !== 'boolean' || ev.composingAfter !== false) {
      errors.push(
        `vacuous_probe: ${id} imePolicyVerified=true requires explicit composingAfter=false (got ${ev.composingAfter})`
      );
    }
  }
}

export function validateEditSample(rec, errors, { clockUncertaintyMs = 0 } = {}) {
  const id = `${rec.className}#${rec.sampleIndex}`;

  if (rec.synthetic === true || rec.backfilled === true) {
    errors.push(`synthetic_data: ${id} is marked synthetic/backfilled`);
  }

  if (!RELOAD_CLASSIFICATIONS.includes(rec.reloadClassification)) {
    errors.push(`invalid_classification: ${id} has unknown reloadClassification '${rec.reloadClassification}'`);
  }

  // 1. Validate all 11 canonical phases exist and have monotonic timestamps/durations.
  let measuredNonOverlappingSum = 0;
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
        } else if (phaseName !== 'detect') {
          // detect can overlap with save fsync boundary on some watchers; sum remaining sequential phases
          measuredNonOverlappingSum += p.durationMs;
        }
        if (p.startMs !== null && p.endMs !== null) {
          if (!isFiniteNum(p.startMs) || !isFiniteNum(p.endMs)) {
            errors.push(`bad_clock: ${id}.${phaseName} has non-finite startMs/endMs`);
          } else if (p.endMs < p.startMs) {
            errors.push(`bad_clock: ${id}.${phaseName} endMs (${p.endMs}) < startMs (${p.startMs})`);
          } else if (p.startMs < prevEndMs - 0.5) {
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
      } else if (isFiniteNum(rec.totalEditToFrameMs)) {
        const expectedTotal = rec.frameObservedMs - rec.saveStartMs;
        if (Math.abs(rec.totalEditToFrameMs - expectedTotal) > 0.25) {
          errors.push(
            `bad_clock: ${id} totalEditToFrameMs (${rec.totalEditToFrameMs}) disagrees with frameObservedMs-saveStartMs (${expectedTotal.toFixed(3)})`
          );
        }
      }
    }
    if (isFiniteNum(rec.domMutatedMs) && isFiniteNum(rec.frameObservedMs)) {
      if (rec.frameObservedMs < rec.domMutatedMs - 0.05) {
        errors.push(`bad_clock: ${id} frameObservedMs (${rec.frameObservedMs}) precedes domMutatedMs (${rec.domMutatedMs})`);
      }
    }
    // Note: in composition_defer_supersede, totalEditToFrameMs starts at saveB while
    // browser transfer/instantiate/publish may include post-composition deferral; skip tight phase-sum check there.
    if (
      rec.className !== 'composition_defer_supersede' &&
      isFiniteNum(rec.totalEditToFrameMs) &&
      measuredNonOverlappingSum > rec.totalEditToFrameMs + Math.max(5, clockUncertaintyMs * 2) + 2.0
    ) {
      errors.push(
        `bad_clock: ${id} sum of measured phases (${measuredNonOverlappingSum.toFixed(2)}ms) exceeds totalEditToFrameMs (${rec.totalEditToFrameMs}ms) beyond uncertainty margin`
      );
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

  validateNonVacuousRetentionEvidence(rec, errors);

  if ((rec.outcome === 'ok' && EDIT_CLASSES.includes(rec.className)) ||
      LIFECYCLE_SCENARIO_CLASSES.includes(rec.className)) {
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
    if (a.rejectedActivationRecorded !== true) {
      errors.push(`state_retention: ${id} dev server failed-rebuild rejection was not actually observed`);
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
    // Enforce synthetic CDP IME honesty — never allow headless CDP to claim physical OS IME!
    const ime = rec.imeInputSemantics;
    if (!ime || typeof ime !== 'object') {
      errors.push(`invalid_ime_claim: ${id} missing imeInputSemantics metadata`);
    } else {
      if (ime.isPhysicalOsIme !== false) {
        errors.push(`invalid_ime_claim: ${id} synthetic CDP composition test cannot claim isPhysicalOsIme=true`);
      }
      if (ime.imeInputMethod !== IME_INPUT_SEMANTICS.imeInputMethod) {
        errors.push(
          `invalid_ime_claim: ${id} imeInputMethod must be '${IME_INPUT_SEMANTICS.imeInputMethod}' (got '${ime.imeInputMethod}')`
        );
      }
    }
  }
}

export function validateBuildSample(rec, errors, warnings = []) {
  const id = `${rec.className}#${rec.sampleIndex}`;
  if (rec.synthetic === true || rec.backfilled === true) {
    errors.push(`synthetic_data: ${id} is marked synthetic/backfilled`);
  }
  if (rec.outcome === 'ok') {
    if (rec.exitCode !== 0 || rec.timedOut !== false) {
      errors.push(`build_outcome: ${id} ok requires exitCode=0 and timedOut=false`);
    }
    if (!isFiniteNum(rec.totalWallMs) || rec.totalWallMs < 0) {
      errors.push(`bad_clock: ${id} invalid totalWallMs (${rec.totalWallMs})`);
    }
    if (!rec.resources || !isFiniteNum(rec.resources.peakRssBytes) || rec.resources.peakRssBytes <= 0) {
      errors.push(`missing_resource: ${id} missing valid peakRssBytes`);
    }
    if (
      rec.className === 'cold_build' &&
      (rec.cachePolicy === 'cold-project' || rec.cachePolicy === 'cold-all-isolated') &&
      rec.cache
    ) {
      const unexpectedHits =
        (rec.cache.leanHits || 0) +
        (rec.cache.leanSharedHits || 0) +
        (rec.cache.objHits || 0) +
        (rec.cache.objSharedHits || 0);
      if (unexpectedHits > 0) {
        errors.push(
          `cache_policy_violation: ${id} under '${rec.cachePolicy}' recorded ${unexpectedHits} unexpected cache hit(s)`
        );
      }
    }
    if (rec.className === 'warm_build' && rec.cachePolicy === 'warm-project' && rec.cache) {
      const totalHits = (rec.cache.leanHits || 0) + (rec.cache.objHits || 0);
      if (totalHits === 0 && (rec.cache.leanMisses || 0) + (rec.cache.objMisses || 0) > 0) {
        warnings.push(`cache_policy_warning: ${id} under 'warm-project' recorded 0 local cache hits`);
      }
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
  if (!Array.isArray(records)) {
    return { ok: false, errors: ['schema: sample records must be an array'], warnings, counts: {} };
  }
  for (const [name, value] of Object.entries({ minEditSamples, minBuildRepeats })) {
    if (!Number.isSafeInteger(value) || value < 1) {
      errors.push(`schema: ${name} must be a positive safe integer`);
    }
  }
  for (const name of ['editSamples', 'buildRepeats']) {
    const value = manifest[name];
    if (value !== undefined && (!Number.isSafeInteger(value) || value < 0)) {
      errors.push(`schema: ${name} must be a nonnegative safe integer`);
    }
  }

  // Provenance, build receipt & trust-boundary checks
  if (!manifest.cli || !manifest.cli.cliSha256 || !manifest.cli.cliPath) {
    errors.push('provenance: manifest missing cli.cliPath / cli.cliSha256');
  }
  if (!manifest.cli?.sourceSha) {
    errors.push('provenance: manifest missing cli.sourceSha');
  }
  if (manifest.cli?.trustBoundary?.cryptographicallySigned === true) {
    errors.push(
      'provenance: manifest falsely claims trustBoundary.cryptographicallySigned=true without signed attestation support'
    );
  }
  if (manifest.cli?.isLakeportTiming === true) {
    if (manifest.cli.evidenceClass !== EVIDENCE_CLASSES.LAKEPORT_MEASURED) {
      errors.push('provenance: isLakeportTiming=true requires evidenceClass=lakeport-measured-artifact-bound');
    }

    const bindingMode = manifest.cli.sourceBindingMode || SOURCE_BINDING_MODES.EXACT_COMMIT;
    const allowInputClosureReuse = bindingMode === SOURCE_BINDING_MODES.EXACT_INPUT_CLOSURE_REUSE;

    if (allowInputClosureReuse) {
      const liveInputs = manifest.cli.liveSourceInputs;
      if (!liveInputs || typeof liveInputs !== 'object') {
        errors.push(
          'provenance: sourceBindingMode=exact-input-closure-reuse requires manifest.cli.liveSourceInputs snapshot'
        );
      } else if (liveInputs.gitHead !== manifest.cli.sourceSha) {
        errors.push(
          `provenance: liveSourceInputs.gitHead (${liveInputs.gitHead}) != cli.sourceSha (${manifest.cli.sourceSha})`
        );
      }
      if (manifest.cli.receipt && manifest.cli.cliSourceSha !== manifest.cli.receipt.sourceSha) {
        errors.push(
          `provenance: input-closure reuse must preserve receipt.sourceSha (${manifest.cli.receipt.sourceSha}) in cliSourceSha rather than relabeling (${manifest.cli.cliSourceSha})`
        );
      }
    } else if (manifest.cli.cliSourceSha !== manifest.cli.sourceSha) {
      errors.push(
        `provenance: stale/mismatched CLI binding (cliSourceSha=${manifest.cli.cliSourceSha} != sourceSha=${manifest.cli.sourceSha})`
      );
    }

    const runtimeAssetBindingMode =
      manifest.cli.runtimeAssetBindingMode ||
      (manifest.cli.liveRuntimeAssets?.present
        ? RUNTIME_ASSET_BINDING_MODES.EXACT_MATCH
        : RUNTIME_ASSET_BINDING_MODES.UNBOUND_NOT_APPLICABLE);
    const allowRuntimeAssetDrift =
      runtimeAssetBindingMode === RUNTIME_ASSET_BINDING_MODES.EXPLICIT_DRIFT_DIAGNOSTIC;

    if (!manifest.cli.receiptSha256) {
      errors.push('provenance: real Lakeport run missing CLI build receipt digest (cli.receiptSha256)');
    }
    if (!manifest.cli.receipt) {
      errors.push(
        'provenance: real Lakeport run missing CLI build receipt object (cli.receipt)'
      );
    } else {
      const rc = validateCliBuildReceipt(manifest.cli.receipt, {
        expectedCliSha256: manifest.cli.cliSha256,
        expectedCliSizeBytes: manifest.cli.cliSizeBytes ?? null,
        expectedSourceSha: manifest.cli.sourceSha,
        expectedToolchainManifestSha256: manifest.toolchainManifest?.sha256 || null,
        expectedInputClosureSha256: allowInputClosureReuse
          ? manifest.cli.liveSourceInputs?.inputTreeSha256 || null
          : null,
        expectedInputClosurePaths: allowInputClosureReuse
          ? manifest.cli.liveSourceInputs?.includedPaths || null
          : null,
        allowInputClosureReuse,
        expectedRuntimeAssetsSha256: manifest.cli.liveRuntimeAssets?.present
          ? manifest.cli.liveRuntimeAssets.treeSha256
          : null,
        expectedRuntimeAssetsPaths: manifest.cli.liveRuntimeAssets?.present
          ? manifest.cli.liveRuntimeAssets.includedPaths
          : null,
        allowRuntimeAssetDrift,
        requireObservedCapture: requireFinal,
        requireFinal,
        verifyLogFiles: false,
      });
      if (!rc.ok) {
        for (const e of rc.errors) errors.push(`provenance: ${e}`);
      }
      if (manifest.cli.receipt.captureMode === RECEIPT_CAPTURE_MODES.OPERATOR_ASSERTED_MANUAL) {
        warnings.push(
          'PROVENANCE_WARNING: CLI build receipt is operator-asserted-manual (not observed build capture) and is ineligible for --require-final.'
        );
      }
      const hasRuntimeAssetDrift =
        manifest.cli.runtimeAssetsDrift === true ||
        allowRuntimeAssetDrift ||
        rc.runtimeAssetsDrift === true;
      if (hasRuntimeAssetDrift) {
        if (requireFinal) {
          errors.push(
            'provenance: --require-final rejects runtime-asset drift between CLI build receipt and selected runtime assets'
          );
        } else {
          warnings.push(
            'PROVENANCE_WARNING: selected repo runtime assets differ from CLI build receipt (explicit-drift-diagnostic; ineligible for --require-final).'
          );
        }
      }
    }

    if (manifest.executionBinding && typeof manifest.executionBinding === 'object') {
      const eb = manifest.executionBinding;
      const ebEnv = eb.envVars && typeof eb.envVars === 'object' ? eb.envVars : {};
      if (manifest.cli.selectedRepoDir && ebEnv.LAKEPORT_REPO && ebEnv.LAKEPORT_REPO !== manifest.cli.selectedRepoDir) {
        errors.push(
          `provenance: executionBinding.envVars.LAKEPORT_REPO (${ebEnv.LAKEPORT_REPO}) != cli.selectedRepoDir (${manifest.cli.selectedRepoDir})`
        );
      }
      if (
        manifest.toolchainManifest?.path &&
        ebEnv.LAKEPORT_TOOLCHAIN_CONFIG &&
        ebEnv.LAKEPORT_TOOLCHAIN_CONFIG !== manifest.toolchainManifest.path
      ) {
        errors.push(
          `provenance: executionBinding.envVars.LAKEPORT_TOOLCHAIN_CONFIG (${ebEnv.LAKEPORT_TOOLCHAIN_CONFIG}) != toolchainManifest.path (${manifest.toolchainManifest.path})`
        );
      }
    }

    const tbKind = manifest.cli.trustBoundary?.kind;
    if (tbKind === TRUST_BOUNDARY_KINDS.LEGACY_LOCAL_BUILD_RECEIPT) {
      errors.push(
        `provenance: legacy trustBoundary.kind='${tbKind}' is superseded; re-capture CLI build with 'capture-build' to obtain '${TRUST_BOUNDARY_KINDS.OBSERVED_LOCAL_BUILD_RECEIPT}'`
      );
    } else if (requireFinal) {
      if (tbKind !== TRUST_BOUNDARY_KINDS.OBSERVED_LOCAL_BUILD_RECEIPT) {
        errors.push(
          `provenance: --require-final requires trustBoundary.kind='${TRUST_BOUNDARY_KINDS.OBSERVED_LOCAL_BUILD_RECEIPT}' (got '${tbKind}')`
        );
      }
      if (manifest.cli.trustBoundary?.eligibleForFinal !== true) {
        errors.push('provenance: --require-final requires trustBoundary.eligibleForFinal=true');
      }
    } else if (
      tbKind !== TRUST_BOUNDARY_KINDS.OBSERVED_LOCAL_BUILD_RECEIPT &&
      tbKind !== TRUST_BOUNDARY_KINDS.OPERATOR_ASSERTED_LOCAL_RECEIPT
    ) {
      errors.push(
        `provenance: real Lakeport run must declare trustBoundary.kind='${TRUST_BOUNDARY_KINDS.OBSERVED_LOCAL_BUILD_RECEIPT}' or '${TRUST_BOUNDARY_KINDS.OPERATOR_ASSERTED_LOCAL_RECEIPT}' (got '${tbKind}')`
      );
    }

    // Mid-run CLI binary replacement / immutable snapshot integrity check
    const ci = manifest.cliIntegrity;
    if (ci && typeof ci === 'object') {
      if (ci.midRunReplacementDetected === true) {
        errors.push('provenance: mid_run_cli_replacement detected during benchmark execution');
      }
      if (ci.cliUnmodifiedDuringRun !== true) {
        errors.push(
          `provenance: cliIntegrity.cliUnmodifiedDuringRun is not true (${ci.cliUnmodifiedDuringRun})`
        );
      }
      if (ci.sha256Before && ci.sha256Before !== manifest.cli.cliSha256) {
        errors.push('provenance: cliIntegrity.sha256Before disagrees with manifest.cli.cliSha256');
      }
      if (ci.sha256After && ci.sha256After !== manifest.cli.cliSha256) {
        errors.push('provenance: cliIntegrity.sha256After disagrees with manifest.cli.cliSha256');
      }
      if (ci.toolchainManifestUnmodifiedDuringRun === false) {
        errors.push('provenance: cliIntegrity.toolchainManifestUnmodifiedDuringRun is false');
      }
      if (
        ci.toolchainManifestSha256Before &&
        ci.toolchainManifestSha256After &&
        ci.toolchainManifestSha256Before !== ci.toolchainManifestSha256After
      ) {
        errors.push('provenance: cliIntegrity toolchain manifest digest changed during run');
      }
      if (ci.runtimeAssetsUnmodifiedDuringRun === false) {
        errors.push('provenance: cliIntegrity.runtimeAssetsUnmodifiedDuringRun is false');
      }
      if (
        ci.runtimeAssetsSha256Before &&
        ci.runtimeAssetsSha256After &&
        ci.runtimeAssetsSha256Before !== ci.runtimeAssetsSha256After
      ) {
        errors.push('provenance: cliIntegrity runtime assets digest changed during run');
      }
    } else if (requireFinal) {
      errors.push(
        'provenance: --require-final requires manifest.cliIntegrity confirming no mid-run CLI binary replacement'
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

  const knownClasses = new Set([...BUILD_CLASSES, ...EDIT_CLASSES, ...LIFECYCLE_SCENARIO_CLASSES]);
  const declaredClasses = Array.isArray(manifest.requestedClasses) ? manifest.requestedClasses : [];
  if (declaredClasses.length === 0 || declaredClasses.some((c) => !knownClasses.has(c)) ||
      new Set(declaredClasses).size !== declaredClasses.length) {
    errors.push('schema: requestedClasses must be a nonempty array of unique supported class names');
  }
  const requestedClasses = [...new Set(declaredClasses.filter((c) => knownClasses.has(c)))];
  if (requestedClasses.some((c) => BUILD_CLASSES.includes(c)) && manifest.buildRepeats === 0) {
    errors.push('schema: buildRepeats must be positive when build classes are requested');
  }
  if (requestedClasses.some((c) => EDIT_CLASSES.includes(c)) && manifest.editSamples === 0) {
    errors.push('schema: editSamples must be positive when edit classes are requested');
  }
  const hasBrowserClasses = requestedClasses.some(
    (c) => EDIT_CLASSES.includes(c) || LIFECYCLE_SCENARIO_CLASSES.includes(c)
  );
  if (hasBrowserClasses) {
    if (manifest.target && !BROWSER_MEASURABLE_TARGETS.includes(manifest.target)) {
      errors.push(
        `target_mismatch: target '${manifest.target}' cannot claim headless-browser edit-to-render/lifecycle measurements`
      );
    }
    validateClockCalibration(manifest.clockCalibration, errors);
  }

  const clockUncertaintyMs = isFiniteNum(manifest.clockCalibration?.clockUncertaintyMs)
    ? manifest.clockCalibration.clockUncertaintyMs
    : 0;

  // Record-level checks & deduplication
  const seenKeys = new Set();
  const byClass = new Map();
  for (const cls of requestedClasses) {
    byClass.set(cls, { ok: [], failed: [], rejected: [], all: [] });
  }

  for (const rec of records) {
    if (!rec || typeof rec !== 'object' || !rec.className ||
        !Number.isSafeInteger(rec.sampleIndex) || rec.sampleIndex < 0) {
      errors.push('schema: malformed sample record; className and nonnegative safe integer sampleIndex required');
      continue;
    }
    if (!byClass.has(rec.className)) {
      errors.push(`schema: sample belongs to unrequested class '${rec.className}'`);
      continue;
    }
    const key = `${rec.className}:${rec.sampleIndex}`;
    if (seenKeys.has(key)) {
      errors.push(`duplicate_sample: duplicate record for ${key}`);
      continue;
    }
    seenKeys.add(key);

    const bucket = byClass.get(rec.className);
    bucket.all.push(rec);

    if (BUILD_CLASSES.includes(rec.className)) {
      validateBuildSample(rec, errors, warnings);
      if (rec.outcome === 'ok') bucket.ok.push(rec);
      else bucket.failed.push(rec);
    } else if (EDIT_CLASSES.includes(rec.className) || LIFECYCLE_SCENARIO_CLASSES.includes(rec.className)) {
      validateEditSample(rec, errors, { clockUncertaintyMs });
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

  // Completeness, censored-sample & percentile data checks
  const effectiveMinEdit = requireFinal ? Math.max(100, minEditSamples) : minEditSamples;
  const counts = {};

  for (const cls of requestedClasses) {
    const bucket = byClass.get(cls);
    const orderedIndices = bucket.all.map((rec) => rec.sampleIndex).sort((a, b) => a - b);
    if (orderedIndices.some((value, index) => value !== index)) {
      errors.push(`sample_indices: class '${cls}' must retain contiguous sampleIndex values starting at zero`);
    }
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
      if (requireFinal && bucket.failed.length > 0) {
        errors.push(
          `censored_samples: build class '${cls}' has ${bucket.failed.length} failed repeat(s); final runs cannot ignore failed repeats`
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
      if (requireFinal && (bucket.failed.length > 0 || bucket.rejected.length > 0)) {
        errors.push(
          `censored_samples: edit class '${cls}' has failed=${bucket.failed.length}, rejected=${bucket.rejected.length}; final runs cannot silently censor failed/rejected samples`
        );
      }
    } else if (LIFECYCLE_SCENARIO_CLASSES.includes(cls)) {
      const validLifecycle = cls === 'edit_failure_retains_gen' ? bucket.rejected.length : bucket.ok.length;
      if (validLifecycle < 1) {
        errors.push(`incomplete_data: lifecycle class '${cls}' has 0 passing verification records`);
      }
      if (bucket.failed.length > 0) {
        errors.push(`censored_samples: lifecycle class '${cls}' has ${bucket.failed.length} failed record(s)`);
      }
    }
  }

  // Cross-check summary.json against raw JSONL (including failed/rejected counts so nothing is hidden)
  if (summary && typeof summary === 'object' && summary.classes) {
    for (const [cls, bucket] of byClass.entries()) {
      const repCls = summary.classes[cls];
      if (!repCls) continue;
      if (typeof repCls.failedCount === 'number' && repCls.failedCount !== bucket.failed.length) {
        errors.push(
          `summary_mismatch: ${cls} reported failedCount=${repCls.failedCount} != raw failed=${bucket.failed.length}`
        );
      }
      if (
        !BUILD_CLASSES.includes(cls) &&
        typeof repCls.rejectedActivationCount === 'number' &&
        repCls.rejectedActivationCount !== bucket.rejected.length
      ) {
        errors.push(
          `summary_mismatch: ${cls} reported rejectedActivationCount=${repCls.rejectedActivationCount} != raw rejected=${bucket.rejected.length}`
        );
      }
      if (EDIT_CLASSES.includes(cls)) {
        const rawVals = bucket.ok.map((r) => r.totalEditToFrameMs);
        const recomputed = summarizeDistribution(rawVals);
        const reported = repCls.latency;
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
  }

  if (manifest.cli?.isLakeportTiming === false) {
    warnings.push('EVIDENCE_WARNING: This run used a protocol fixture (NOT Lakeport timings).');
  }

  return {
    ok: errors.length === 0,
    errors,
    warnings,
    counts,
    evidenceClass: manifest.cli?.evidenceClass || 'unknown',
    isLakeportTiming: Boolean(manifest.cli?.isLakeportTiming),
    receiptSchemaVersion: manifest.cli?.receipt?.schemaVersion || null,
    expectedReceiptSchemaVersion: CLI_RECEIPT_SCHEMA_VERSION,
  };
}

export function loadRunDir(runDir) {
  const manifestPath = join(runDir, 'manifest.json');
  const samplesPath = join(runDir, 'samples.jsonl');
  const summaryPath = join(runDir, 'summary.json');

  const manifest = existsSync(manifestPath)
    ? JSON.parse(readFileSync(manifestPath, 'utf8'))
    : null;
  const summary = existsSync(summaryPath)
    ? JSON.parse(readFileSync(summaryPath, 'utf8'))
    : null;
  const records = [];
  if (existsSync(samplesPath)) {
    const raw = readFileSync(samplesPath, 'utf8');
    for (const line of raw.split('\n')) {
      const trimmed = line.trim();
      if (!trimmed) continue;
      records.push(JSON.parse(trimmed));
    }
  }
  return { manifest, records, summary };
}

export function validateRunDir(runDir, options = {}) {
  const { manifest, records, summary } = loadRunDir(runDir);
  return validateRunData({ manifest, records, summary, ...options });
}
