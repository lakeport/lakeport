/**
 * Canonical schemas, constants, and classification enums for the Lakeport
 * build & edit-to-render benchmark harness.
 */

export const HARNESS_SCHEMA_VERSION = 'lakeport-benchmark-run/1';

export const CANONICAL_PHASES = Object.freeze([
  'save',
  'detect',
  'analyze',
  'check',
  'compile',
  'link',
  'transfer',
  'instantiate',
  'migrate',
  'publish',
  'frame',
]);

export const BUILD_CLASSES = Object.freeze([
  'cold_build',
  'warm_build',
]);

export const EDIT_CLASSES = Object.freeze([
  'edit_css',
  'edit_view_lp',
  'edit_lean_logic_proof',
  'edit_target_specific',
]);

export const LIFECYCLE_SCENARIO_CLASSES = Object.freeze([
  'edit_failure_retains_gen',
  'edit_slow_proof_retains_gen',
  'composition_defer_supersede',
]);

export const ALL_CLASSES = Object.freeze([
  ...BUILD_CLASSES,
  ...EDIT_CLASSES,
  ...LIFECYCLE_SCENARIO_CLASSES,
]);

export const CACHE_POLICIES = Object.freeze({
  'cold-project': {
    id: 'cold-project',
    coldDefinition:
      'Fresh disposable project copy with empty project .lakeport/ and dist/; shared toolchain and cross-project caches preserved untouched (never cleared).',
    clearsSharedCaches: false,
    disablesSharedCaches: false,
    usesIsolatedRuntimeCache: false,
  },
  'cold-all-isolated': {
    id: 'cold-all-isolated',
    coldDefinition:
      'Fresh disposable project copy with LAKEPORT_NO_SHARED_LEAN_CACHE=1, LAKEPORT_NO_SHARED_OBJ_CACHE=1, and isolated disposable LAKEPORT_RUNTIME_CACHE_DIR + LAKEPORT_TASK_DIR under disk-backed task dir; shared caches preserved untouched (never cleared).',
    clearsSharedCaches: false,
    disablesSharedCaches: true,
    usesIsolatedRuntimeCache: true,
  },
  'warm-project': {
    id: 'warm-project',
    coldDefinition:
      'Warm project copy reusing its own .lakeport/ build cache populated by an explicit warmup build; shared caches preserved untouched.',
    clearsSharedCaches: false,
    disablesSharedCaches: false,
    usesIsolatedRuntimeCache: false,
  },
  'warm-shared': {
    id: 'warm-shared',
    coldDefinition:
      'Fresh disposable project copy with empty project .lakeport/ consuming existing warm shared cross-project Lean/Wasm caches untouched.',
    clearsSharedCaches: false,
    disablesSharedCaches: false,
    usesIsolatedRuntimeCache: false,
  },
});

export const RELOAD_CLASSIFICATIONS = Object.freeze([
  'live_hmr_css',
  'live_hmr_wasm',
  'live_hmr_native_dlopen',
  'target_restart_full_reload',
  'retained_old_generation',
  'rejected_activation',
]);

export const EVIDENCE_CLASSES = Object.freeze({
  LAKEPORT_MEASURED: 'lakeport-measured-artifact-bound',
  PROTOCOL_FIXTURE: 'protocol-fixture-NOT-lakeport-timings',
});

export const REQUIRED_ASSERTION_KEYS = Object.freeze([
  'stateRetained',
  'focusRetained',
  'selectionRetained',
  'scrollRetained',
  'imePolicyVerified',
  'effectsReconciled',
]);

export const PRESENTATION_SEMANTICS = Object.freeze({
  method: 'headless-chromium-double-raf-commit-upper-bound-proxy',
  sseIsPresentation: false,
  domMutationIsPresentation: false,
  isPhysicalDisplayScanout: false,
  physicalDisplayGate: 'separate-unrun-gate',
  physicalImeHardwareGate: 'separate-unrun-gate',
  description:
    'Measured in headless Chromium via CDP by awaiting stylesheet/DOM commit, then double requestAnimationFrame (rAF1 pre-paint -> rAF2 post-compositor-commit) plus computed-style/DOM verification. This is an explicit headless compositor-commit upper-bound proxy, NOT physical display scanout or hardware IME latency.',
});

export function makePhaseEntry({
  durationMs,
  startMs = null,
  endMs = null,
  status = 'measured',
  source = 'harness',
  note = '',
}) {
  return {
    durationMs,
    startMs,
    endMs,
    status,
    source,
    note,
  };
}

export function emptyCacheStats() {
  return {
    leanHits: 0,
    leanSharedHits: 0,
    leanMisses: 0,
    objHits: 0,
    objSharedHits: 0,
    objMisses: 0,
    tailwindHit: null,
    invalidatedModules: [],
    removedArtifacts: [],
  };
}
