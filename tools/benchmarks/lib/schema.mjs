/**
 * Canonical schemas, constants, trust boundaries, and classification enums for
 * the Lakeport build & edit-to-render benchmark harness.
 */

export const HARNESS_SCHEMA_VERSION = 'lakeport-benchmark-run/2';
export const CLI_RECEIPT_SCHEMA_VERSION = 'lakeport-cli-build-receipt/2';
export const LEGACY_CLI_RECEIPT_SCHEMA_VERSIONS = Object.freeze([
  'lakeport-cli-build-receipt/1',
]);

export const RECEIPT_CAPTURE_MODES = Object.freeze({
  OBSERVED_BUILD_CAPTURE: 'observed-build-capture',
  OPERATOR_ASSERTED_MANUAL: 'operator-asserted-manual',
});

export const SOURCE_BINDING_MODES = Object.freeze({
  EXACT_COMMIT: 'exact-commit',
  EXACT_INPUT_CLOSURE_REUSE: 'exact-input-closure-reuse',
  PROTOCOL_FIXTURE: 'protocol-fixture',
});

export const KNOWN_CLI_BUILD_RECIPES = Object.freeze({
  'lakeport-cli-sh': Object.freeze({
    id: 'lakeport-cli-sh',
    description: 'Native Linux/macOS Lakeport CLI build via packages/lakeport-cli/build.sh',
    argv: Object.freeze(['bash', 'packages/lakeport-cli/build.sh']),
    declaredOutputRelPath: 'packages/lakeport-cli/bin/lakeport',
    closureKind: 'lakeport-cli-recipe-v1',
    inputPaths: Object.freeze([
      'packages/lakeport-cli/build.sh',
      'packages/lakeport-cli/c',
      'packages/lakeport-cli/src',
    ]),
  }),
  'lakeport-cli-ps1': Object.freeze({
    id: 'lakeport-cli-ps1',
    description: 'Native Windows Lakeport CLI build via packages/lakeport-cli/build.ps1',
    argv: Object.freeze([
      'pwsh',
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      'packages/lakeport-cli/build.ps1',
    ]),
    declaredOutputRelPath: 'packages/lakeport-cli/bin/lakeport.exe',
    closureKind: 'lakeport-cli-recipe-v1',
    inputPaths: Object.freeze([
      'packages/lakeport-cli/build.ps1',
      'packages/lakeport-cli/c',
      'packages/lakeport-cli/src',
    ]),
  }),
});

export const DEFAULT_CLI_INPUT_CLOSURE_PATHS = Object.freeze([
  'packages/lakeport-cli/build.sh',
  'packages/lakeport-cli/build.ps1',
  'packages/lakeport-cli/c',
  'packages/lakeport-cli/src',
]);

export const DEFAULT_RUNTIME_ASSET_INPUT_PATHS = Object.freeze([
  'packages/lakeport-cli/web-runtime',
  'packages/lakeport-web/host',
]);

export const RUNTIME_ASSET_BINDING_MODES = Object.freeze({
  EXACT_MATCH: 'exact-match',
  EXPLICIT_DRIFT_DIAGNOSTIC: 'explicit-drift-diagnostic',
  UNBOUND_NOT_APPLICABLE: 'unbound-not-applicable',
});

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

export const SUPPORTED_TARGETS = Object.freeze([
  'web',
  'linux',
  'macos',
  'windows',
  'android',
  'ios',
]);

export const BROWSER_MEASURABLE_TARGETS = Object.freeze(['web']);

export const REAL_CLI_DEV_POLL_MS = 250;

export const CACHE_POLICIES = Object.freeze({
  'cold-project': {
    id: 'cold-project',
    coldDefinition:
      'Fresh disposable project copy per repeat with empty project .lakeport/ and dist/, plus LAKEPORT_NO_SHARED_LEAN_CACHE=1 and LAKEPORT_NO_SHARED_OBJ_CACHE=1 so each cold repeat compiles project modules/objects without cross-project cache hits; shared caches are preserved untouched (never cleared) and default Emscripten runtime/sysroot cache remains intact.',
    clearsSharedCaches: false,
    disablesSharedCaches: true,
    usesIsolatedRuntimeCache: false,
    usesFreshProjectPerWarmRepeat: false,
  },
  'cold-all-isolated': {
    id: 'cold-all-isolated',
    coldDefinition:
      'Fresh disposable project copy per repeat with LAKEPORT_NO_SHARED_LEAN_CACHE=1, LAKEPORT_NO_SHARED_OBJ_CACHE=1, and fresh per-repeat isolated LAKEPORT_RUNTIME_CACHE_DIR + LAKEPORT_TASK_DIR under disk-backed task dir (removed after each repeat); shared caches are preserved untouched (never cleared). Note: WasmCache.ensureWarmEmCache may still seed prebuilt Emscripten sysroot archives from the installed SDK/runtime archive while zero project .lakeport/.olean/.c/.o artifacts are reused.',
    clearsSharedCaches: false,
    disablesSharedCaches: true,
    usesIsolatedRuntimeCache: true,
    usesFreshProjectPerWarmRepeat: false,
  },
  'warm-project': {
    id: 'warm-project',
    coldDefinition:
      'Persistent disposable project copy populated by an explicit unmeasured warmup build first; measured repeats reuse both project .lakeport/ and shared caches untouched.',
    clearsSharedCaches: false,
    disablesSharedCaches: false,
    usesIsolatedRuntimeCache: false,
    usesFreshProjectPerWarmRepeat: false,
  },
  'warm-shared': {
    id: 'warm-shared',
    coldDefinition:
      'Explicit unmeasured warmup build populates shared caches on a separate disposable copy; each measured repeat runs on a fresh disposable project copy (empty project .lakeport/ and dist/) with shared cross-project Lean/Wasm caches enabled and untouched.',
    clearsSharedCaches: false,
    disablesSharedCaches: false,
    usesIsolatedRuntimeCache: false,
    usesFreshProjectPerWarmRepeat: true,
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

export const TRUST_BOUNDARY_KINDS = Object.freeze({
  OBSERVED_LOCAL_BUILD_RECEIPT: 'observed-local-build-receipt',
  OPERATOR_ASSERTED_LOCAL_RECEIPT: 'operator-asserted-local-receipt',
  LEGACY_LOCAL_BUILD_RECEIPT: 'replayable-local-build-receipt',
  PROTOCOL_FIXTURE: 'protocol-fixture-non-lakeport',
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

export const COMPOSITION_COMMIT_TEXT = '日本';

export const IME_INPUT_SEMANTICS = Object.freeze({
  imeInputMethod: 'synthetic-cdp-dom-composition-events',
  isPhysicalOsIme: false,
  physicalImeHardwareGate: 'separate-unrun-gate',
  description:
    'Composition deferral and supersession are driven via synthetic DOM CompositionEvent/InputEvent dispatch over CDP in headless Chromium. This validates browser-runtime composition deferral semantics only and is NOT physical OS/hardware IME evidence.',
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
