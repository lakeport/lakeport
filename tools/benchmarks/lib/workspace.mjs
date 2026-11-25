/**
 * Disposable workspace copying, source immutability hashing (including symlink
 * and destination-overlap guards), replayable CLI build-receipt verification
 * with explicit trust boundary, and sanitized cache-policy environment setup
 * (NEVER clears shared caches or alters compile lock identity).
 */

import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import {
  cpSync,
  existsSync,
  lstatSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  readlinkSync,
  realpathSync,
  rmSync,
  statSync,
} from 'node:fs';
import { dirname, isAbsolute, join, relative, resolve } from 'node:path';
import { assertBoundedJobs, assertDiskBackedPath } from './resources.mjs';
import {
  CACHE_POLICIES,
  EVIDENCE_CLASSES,
  RUNTIME_ASSET_BINDING_MODES,
  SOURCE_BINDING_MODES,
  TRUST_BOUNDARY_KINDS,
} from './schema.mjs';
import {
  buildTrustBoundary,
  captureCliBuild,
  computeRuntimeAssetsSnapshot,
  computeSourceInputsSnapshot,
  createCliBuildReceipt,
  createImmutableBoundCliCopy,
  hashInputClosure,
  importBuildLog,
  inspectBinarySnapshot,
  inspectGitState,
  probeCompilerExecutable,
  probeToolchainCompilers,
  sha256Buffer,
  sha256File,
  sha256String,
  validateCliBuildReceipt,
  verifyBoundCliIntegrity,
} from './provenance.mjs';

export {
  buildTrustBoundary,
  captureCliBuild,
  computeRuntimeAssetsSnapshot,
  computeSourceInputsSnapshot,
  createCliBuildReceipt,
  createImmutableBoundCliCopy,
  hashInputClosure,
  importBuildLog,
  inspectBinarySnapshot,
  inspectGitState,
  probeCompilerExecutable,
  probeToolchainCompilers,
  sha256Buffer,
  sha256File,
  sha256String,
  validateCliBuildReceipt,
  verifyBoundCliIntegrity,
};

const EXCLUDED_DIRS = new Set(['.git', '.lake', '.lakeport', 'dist', 'node_modules']);

/**
 * Environment variables that could leak caller cache/job/poll/repo/CLI/SDK
 * policy into a benchmark child process. Always stripped before applying the
 * explicit verified execution binding and cache policy.
 * Note: XDG_CACHE_HOME is intentionally NOT modified so compile lock identity
 * under ~/.cache/lakeport/locks/* remains intact.
 */
export const SANITIZED_CACHE_ENV_KEYS = Object.freeze([
  'LAKEPORT_NO_SHARED_LEAN_CACHE',
  'LAKEPORT_NO_SHARED_OBJ_CACHE',
  'LAKEPORT_RUNTIME_CACHE_DIR',
  'LAKEPORT_TASK_DIR',
  'EM_CACHE',
  'EMCC_CORES',
  'EMSDK',
  'LAKEPORT_LEAN_JOBS',
  'LAKEPORT_JOBS',
  'LAKEPORT_BENCH_POLL_MS',
  'LAKEPORT_DEV_POLL_MS',
  'LAKEPORT_REPO',
  'LAKEPORT_CLI_DIR',
  'LAKEPORT_TOOLCHAIN_CONFIG',
  'LAKEPORT_S3_TASK_CACHE',
  'LAKEPORT_S3B_TASK_CACHE',
  'LAKEPORT_OLEAN_BASE_SOURCE',
  'LAKEPORT_CLOSURE_RELEASE_DIR',
  'LAKEPORT_CLOSURE_ARCHIVE',
  'LAKEPORT_STD_ARCHIVE',
  'LAKEPORT_WEBRT_DIR',
  'LAKEPORT_LEAN_TC_DIR',
  'LAKEPORT_EMSDK_DIR',
  'LAKEPORT_EM_CACHE_SOURCE',
]);

/**
 * Resolves a path to its canonical real path even when leaf directories do not
 * exist yet (resolving the nearest existing ancestor via realpathSync).
 */
export function canonicalizePathWithMissingLeaf(targetPath) {
  const abs = resolve(targetPath);
  const missingSegs = [];
  let cur = abs;
  while (!existsSync(cur)) {
    const parent = dirname(cur);
    if (parent === cur) break;
    missingSegs.unshift(relative(parent, cur));
    cur = parent;
  }
  const realBase = existsSync(cur) ? realpathSync(cur) : cur;
  return missingSegs.length ? join(realBase, ...missingSegs) : realBase;
}

function isSameOrInside(child, parent) {
  const rel = relative(parent, child);
  return rel === '' || (!rel.startsWith('..') && !isAbsolute(rel));
}

/**
 * Prevents destructive or source-mutating path overlaps between projectDir,
 * taskDir, and outDir (accounting for symlinks on existing ancestors).
 */
export function assertDisjointWorkspacePaths({ projectDir, taskDir, outDir }) {
  const canonProj = canonicalizePathWithMissingLeaf(projectDir);
  const canonTask = canonicalizePathWithMissingLeaf(taskDir);
  const canonOut = canonicalizePathWithMissingLeaf(outDir);

  if (isSameOrInside(canonTask, canonProj)) {
    throw new Error(
      `Destination hazard: --task-dir (${canonTask}) must not be inside or equal to --project (${canonProj})`
    );
  }
  if (isSameOrInside(canonProj, canonTask)) {
    throw new Error(
      `Destination hazard: --project (${canonProj}) must not be inside --task-dir (${canonTask}) because disposable workspace cleanup deletes under task-dir`
    );
  }
  if (isSameOrInside(canonOut, canonProj)) {
    throw new Error(
      `Destination hazard: --out (${canonOut}) must not be inside or equal to --project (${canonProj}) (would mutate source tree)`
    );
  }
  if (isSameOrInside(canonProj, canonOut)) {
    throw new Error(
      `Destination hazard: --project (${canonProj}) must not be inside --out (${canonOut})`
    );
  }
  if (canonTask === canonOut) {
    throw new Error(
      `Destination hazard: --task-dir and --out must be distinct directories (${canonOut})`
    );
  }
  const disposableRoot = join(canonTask, 'disposable-apps');
  const isoCacheRoot = join(canonTask, 'isolated-caches');
  if (isSameOrInside(canonOut, disposableRoot) || isSameOrInside(canonOut, isoCacheRoot)) {
    throw new Error(
      `Destination hazard: --out (${canonOut}) must not reside inside disposable work subdirs of --task-dir (${canonTask})`
    );
  }
  return { canonProj, canonTask, canonOut };
}

/**
 * Hashes the full source tree deterministically, including regular files AND
 * intra-project symlinks. Fails closed on any symlink whose target escapes
 * `rootDir` so symlinks cannot silently bypass source immutability checks or
 * expose external files to mutation.
 */
export function hashSourceTree(rootDir) {
  const absRoot = resolve(rootDir);
  if (!existsSync(absRoot)) {
    throw new Error(`Project directory does not exist: ${absRoot}`);
  }
  const realRoot = realpathSync(absRoot);
  const entries = [];

  const walk = (dir) => {
    const dirEntries = readdirSync(dir, { withFileTypes: true }).sort((a, b) =>
      a.name < b.name ? -1 : a.name > b.name ? 1 : 0
    );
    for (const ent of dirEntries) {
      if (EXCLUDED_DIRS.has(ent.name)) continue;
      const full = join(dir, ent.name);
      const rel = relative(realRoot, full).split('\\').join('/');
      if (ent.isSymbolicLink()) {
        const rawTarget = readlinkSync(full);
        const resolvedTarget = resolve(dirname(full), rawTarget);
        const canonTarget = canonicalizePathWithMissingLeaf(resolvedTarget);
        if (!isSameOrInside(canonTarget, realRoot)) {
          throw new Error(
            `Symlink hazard in project source tree: '${rel}' -> '${rawTarget}' resolves outside project root (${realRoot})`
          );
        }
        entries.push({ kind: 'symlink', rel, target: rawTarget });
      } else if (ent.isDirectory()) {
        walk(full);
      } else if (ent.isFile()) {
        entries.push({ kind: 'file', rel, full });
      }
    }
  };
  walk(realRoot);

  const master = createHash('sha256');
  let fileCount = 0;
  let symlinkCount = 0;
  for (const item of entries) {
    if (item.kind === 'file') {
      const fHash = sha256File(item.full);
      master.update(`file\0${item.rel}\0${fHash}\n`);
      fileCount++;
    } else {
      master.update(`symlink\0${item.rel}\0${item.target}\n`);
      symlinkCount++;
    }
  }
  return {
    fileCount,
    symlinkCount,
    treeSha256: master.digest('hex'),
  };
}

/**
 * Copies the source project into a disposable directory under the disk-backed
 * task directory, excluding build outputs/caches so the user project is NEVER edited.
 * Fails closed on escaping symlinks and copies intra-project symlinks verbatim.
 */
export function createDisposableProjectCopy({ projectDir, taskDir, label }) {
  const safeTaskDir = assertDiskBackedPath(taskDir, 'taskDir');
  const srcReal = realpathSync(resolve(projectDir));
  const dstDir = join(safeTaskDir, 'disposable-apps', label);
  const canonDst = canonicalizePathWithMissingLeaf(dstDir);
  if (isSameOrInside(canonDst, srcReal) || isSameOrInside(srcReal, canonDst)) {
    throw new Error(`Destination hazard: disposable copy (${canonDst}) overlaps source project (${srcReal})`);
  }
  // Enforce symlink safety before copying
  hashSourceTree(srcReal);

  if (existsSync(dstDir)) {
    rmSync(dstDir, { recursive: true, force: true });
  }
  mkdirSync(dstDir, { recursive: true });

  cpSync(srcReal, dstDir, {
    recursive: true,
    verbatimSymlinks: true,
    filter: (src) => {
      if (src === srcReal) return true;
      const rel = relative(srcReal, src);
      const top = rel.split(/[\\/]/)[0];
      if (EXCLUDED_DIRS.has(top)) return false;
      const st = lstatSync(src);
      if (st.isSymbolicLink()) {
        const rawTarget = readlinkSync(src);
        const canonTarget = canonicalizePathWithMissingLeaf(resolve(dirname(src), rawTarget));
        if (!isSameOrInside(canonTarget, srcReal)) {
          throw new Error(`Refusing escaping symlink during workspace copy: ${rel} -> ${rawTarget}`);
        }
      }
      return true;
    },
  });
  return dstDir;
}

/**
 * Inspects and validates the explicit `--cli PATH` binary, its SHA-256, version,
 * live build logs, optional live repo input closure, and v2 build receipt binding.
 * Refuses to treat an unbound, modified, stale, or mismatched CLI binary as a
 * valid current-source Lakeport measurement.
 */
export function verifyCliBinding({
  cliPath,
  sourceSha,
  cliReceiptPath = null,
  cliSourceSha = null,
  toolchainManifest = null,
  toolchainManifestSha256 = null,
  repoDir = null,
  allowInputClosureReuse = false,
  allowRuntimeAssetDrift = false,
  requireObservedCapture = false,
  requireFinal = false,
  verifyLogFiles = true,
  nonLakeportFixture = false,
}) {
  if (!cliPath) {
    throw new Error('Explicit --cli PATH is required (no silent PATH lookup)');
  }
  const absCli = resolve(cliPath);
  if (!existsSync(absCli)) {
    throw new Error(`--cli binary not found: ${absCli}`);
  }
  const st = statSync(absCli);
  if (!st.isFile()) {
    throw new Error(`--cli path is not a regular file: ${absCli}`);
  }
  const cliSha256 = sha256File(absCli);

  let versionOutput = '';
  try {
    versionOutput = execFileSync(absCli, ['--version'], {
      encoding: 'utf8',
      timeout: 10000,
    }).trim();
  } catch (err) {
    throw new Error(`Failed running '${absCli} --version': ${err.message}`);
  }

  const isFixtureCli = versionOutput.includes('PROTOCOL_FIXTURE_NOT_LAKEPORT');
  if (isFixtureCli && !nonLakeportFixture) {
    throw new Error(
      `CLI '${absCli}' reports PROTOCOL_FIXTURE_NOT_LAKEPORT; pass --non-lakeport-fixture explicitly so timings are stamped NOT Lakeport timings`
    );
  }
  if (!isFixtureCli && nonLakeportFixture) {
    throw new Error(
      `--non-lakeport-fixture was passed, but '${absCli}' does not report PROTOCOL_FIXTURE_NOT_LAKEPORT (${versionOutput})`
    );
  }

  if (!sourceSha || typeof sourceSha !== 'string' || sourceSha.trim().length < 7) {
    throw new Error('--source-sha must be provided (git commit SHA or fixture revision id)');
  }

  const expectedTcSha = toolchainManifest?.sha256 || toolchainManifestSha256 || null;

  let receipt = null;
  let receiptPath = null;
  let receiptSha256 = null;
  let trustBoundary;
  let sourceBindingMode = SOURCE_BINDING_MODES.PROTOCOL_FIXTURE;
  let runtimeAssetBindingMode = RUNTIME_ASSET_BINDING_MODES.UNBOUND_NOT_APPLICABLE;
  let runtimeAssetsDrift = false;
  let liveSourceInputs = null;
  let liveRuntimeAssets = null;
  let selectedRepoDir = null;

  if (!isFixtureCli) {
    if (!cliReceiptPath) {
      throw new Error(
        `Refusing unbound Lakeport CLI '${absCli}': --cli-receipt PATH is required (a bare --cli-source-sha operator string is insufficient). Generate an observed build receipt with 'node tools/benchmarks/run-benchmark.mjs capture-build --recipe lakeport-cli-sh --toolchain-manifest .lakeport/toolchain.json --out <receipt.json>'.`
      );
    }
    receiptPath = resolve(cliReceiptPath);
    if (!existsSync(receiptPath)) {
      throw new Error(`--cli-receipt not found: ${receiptPath}`);
    }
    try {
      receipt = JSON.parse(readFileSync(receiptPath, 'utf8'));
    } catch (err) {
      throw new Error(`Invalid JSON in --cli-receipt (${receiptPath}): ${err.message}`);
    }
    receiptSha256 = sha256File(receiptPath);

    if (repoDir) {
      const absRepo = resolve(repoDir);
      if (!existsSync(absRepo)) {
        throw new Error(`--repo-dir does not exist: ${absRepo}`);
      }
      selectedRepoDir = realpathSync(absRepo);
    } else if (receipt?.sourceRoot && existsSync(receipt.sourceRoot)) {
      selectedRepoDir = realpathSync(resolve(receipt.sourceRoot));
    }

    let expectedInputClosureSha256 = null;
    let expectedInputClosurePaths = null;
    if (repoDir && receipt?.sourceInputs?.includedPaths?.length > 0) {
      liveSourceInputs = computeSourceInputsSnapshot({
        sourceRoot: selectedRepoDir,
        includedPaths: receipt.sourceInputs.includedPaths,
        closureKind: receipt.sourceInputs.closureKind || 'custom-paths',
      });
      if (liveSourceInputs.gitHead !== sourceSha.trim()) {
        throw new Error(
          `Source revision mismatch: --source-sha (${sourceSha.trim()}) != actual git HEAD (${liveSourceInputs.gitHead}) at --repo-dir ${liveSourceInputs.sourceRoot}`
        );
      }
      if (liveSourceInputs.closureDirty) {
        throw new Error(
          `Live CLI input closure at --repo-dir (${liveSourceInputs.sourceRoot}) has uncommitted dirty files (${liveSourceInputs.dirtyFilesInClosure.join(', ')}); rebuild or clean before binding`
        );
      }
      expectedInputClosureSha256 = liveSourceInputs.inputTreeSha256;
      expectedInputClosurePaths = liveSourceInputs.includedPaths;
    }

    if (selectedRepoDir) {
      liveRuntimeAssets = computeRuntimeAssetsSnapshot({
        sourceRoot: selectedRepoDir,
      });
      if (liveRuntimeAssets.present && liveRuntimeAssets.closureDirty) {
        throw new Error(
          `Live runtime assets at selected repo (${selectedRepoDir}) have uncommitted dirty files (${liveRuntimeAssets.dirtyFilesInClosure.join(', ')}); commit or clean before binding`
        );
      }
    }

    const check = validateCliBuildReceipt(receipt, {
      expectedCliSha256: cliSha256,
      expectedCliSizeBytes: st.size,
      expectedSourceSha: sourceSha.trim(),
      expectedToolchainManifestSha256: expectedTcSha,
      expectedInputClosureSha256,
      expectedInputClosurePaths,
      expectedRuntimeAssetsSha256: liveRuntimeAssets?.present ? liveRuntimeAssets.treeSha256 : null,
      expectedRuntimeAssetsPaths: liveRuntimeAssets?.present ? liveRuntimeAssets.includedPaths : null,
      allowInputClosureReuse,
      allowRuntimeAssetDrift,
      requireObservedCapture,
      requireFinal,
      verifyLogFiles,
    });
    if (!check.ok) {
      throw new Error(`CLI build receipt verification failed:\n  - ${check.errors.join('\n  - ')}`);
    }

    sourceBindingMode = check.sourceBindingMode;
    runtimeAssetBindingMode = check.runtimeAssetBindingMode;
    runtimeAssetsDrift = Boolean(check.runtimeAssetsDrift);

    if (cliSourceSha && cliSourceSha.trim() !== receipt.sourceSha.trim()) {
      throw new Error(
        `CLI source binding mismatch: --cli-source-sha (${cliSourceSha}) != receipt.sourceSha (${receipt.sourceSha})`
      );
    }

    trustBoundary = buildTrustBoundary({
      captureMode: receipt.captureMode,
      sourceTreeDirty: receipt.sourceTreeDirty,
      closureDirty: receipt.sourceInputs?.before?.closureDirty ?? receipt.sourceTreeDirty,
      sourceBindingMode,
      runtimeAssetBindingMode,
      runtimeAssetsDrift,
      liveBinaryDigestVerified: true,
      liveLogFilesVerified: Boolean(verifyLogFiles && receipt.buildOutput?.logPath),
    });
  } else {
    trustBoundary = {
      kind: TRUST_BOUNDARY_KINDS.PROTOCOL_FIXTURE,
      captureMode: 'protocol-fixture',
      cryptographicallySigned: false,
      eligibleForFinal: false,
      sourceBindingMode: SOURCE_BINDING_MODES.PROTOCOL_FIXTURE,
      runtimeAssetBindingMode: RUNTIME_ASSET_BINDING_MODES.UNBOUND_NOT_APPLICABLE,
      runtimeAssetsDrift: false,
      verifies: {
        binaryDigestMatchesReceipt: false,
        liveBinaryDigestVerified: false,
        liveLogFilesVerified: false,
        sourceHeadMatchesCapturedRepo: false,
        inputClosureUnchangedDuringBuild: false,
        runtimeAssetsMatchCliCapture: false,
        buildCommandObservedExitZero: false,
        compilerExecutablesHashed: false,
      },
      limitation: 'Protocol fixture CLI (NOT Lakeport timings); exercises harness plumbing only.',
    };
  }

  return {
    cliPath: absCli,
    cliSha256,
    cliSizeBytes: st.size,
    cliMtimeIso: st.mtime.toISOString(),
    versionOutput,
    sourceSha: sourceSha.trim(),
    cliSourceSha: receipt ? receipt.sourceSha.trim() : (cliSourceSha || sourceSha).trim(),
    sourceBindingMode,
    runtimeAssetBindingMode,
    runtimeAssetsDrift,
    selectedRepoDir,
    liveSourceInputs,
    liveRuntimeAssets,
    receiptPath,
    receiptSha256,
    receipt,
    trustBoundary,
    evidenceClass: isFixtureCli
      ? EVIDENCE_CLASSES.PROTOCOL_FIXTURE
      : EVIDENCE_CLASSES.LAKEPORT_MEASURED,
    isLakeportTiming: !isFixtureCli,
  };
}

/**
 * Computes the explicit, verified child-process execution binding (`LAKEPORT_REPO`,
 * `LAKEPORT_CLI_DIR`, `LAKEPORT_TOOLCHAIN_CONFIG`) for real Lakeport runs so
 * disposable app builds and `lakeport dev` never fall back to ambient
 * `LAKEPORT_REPO`, cached SDK repos, or an older CLI branch's `web-runtime`.
 */
export function resolveExecutionBinding({
  cliBinding,
  repoDir = null,
  toolchainManifest = null,
  boundCliCopy = null,
}) {
  if (!cliBinding?.isLakeportTiming) {
    return {
      isLakeportTiming: false,
      repoDir: null,
      cliDir: null,
      cliDirSource: null,
      toolchainConfigPath: null,
      toolchainManifestSha256: toolchainManifest?.sha256 || null,
      runtimeAssetBindingMode: RUNTIME_ASSET_BINDING_MODES.UNBOUND_NOT_APPLICABLE,
      runtimeAssetsDrift: false,
      runtimeAssets: null,
      envVars: {},
    };
  }

  const selectedRepoDir =
    cliBinding.selectedRepoDir ||
    (repoDir && existsSync(resolve(repoDir)) ? realpathSync(resolve(repoDir)) : null) ||
    (cliBinding.receipt?.sourceRoot && existsSync(cliBinding.receipt.sourceRoot)
      ? realpathSync(resolve(cliBinding.receipt.sourceRoot))
      : null);

  if (!selectedRepoDir || !existsSync(selectedRepoDir)) {
    throw new Error(
      `Real Lakeport execution requires an existing verified repo checkout (--repo-dir or receipt.sourceRoot); got '${selectedRepoDir}'`
    );
  }

  let selectedCliDir = boundCliCopy?.cliDirEnv || null;
  let cliDirSource = boundCliCopy?.cliDirSource || null;
  const repoCliDir = join(selectedRepoDir, 'packages', 'lakeport-cli');
  if (existsSync(join(repoCliDir, 'web-runtime', 'boot.mjs'))) {
    selectedCliDir = realpathSync(repoCliDir);
    cliDirSource = 'selected-repo-dir';
  } else if (!selectedCliDir) {
    const fallbackCliDir = dirname(dirname(resolve(cliBinding.cliPath)));
    if (existsSync(join(fallbackCliDir, 'web-runtime', 'boot.mjs'))) {
      selectedCliDir = realpathSync(fallbackCliDir);
      cliDirSource = 'cli-binary-sibling';
    }
  }

  const toolchainConfigPath =
    toolchainManifest?.path && existsSync(toolchainManifest.path)
      ? realpathSync(resolve(toolchainManifest.path))
      : null;

  const envVars = {
    LAKEPORT_REPO: selectedRepoDir,
  };
  if (selectedCliDir) {
    envVars.LAKEPORT_CLI_DIR = selectedCliDir;
  }
  if (toolchainConfigPath) {
    envVars.LAKEPORT_TOOLCHAIN_CONFIG = toolchainConfigPath;
  }

  return {
    isLakeportTiming: true,
    repoDir: selectedRepoDir,
    cliDir: selectedCliDir,
    cliDirSource,
    toolchainConfigPath,
    toolchainManifestSha256: toolchainManifest?.sha256 || null,
    runtimeAssetBindingMode: cliBinding.runtimeAssetBindingMode || RUNTIME_ASSET_BINDING_MODES.UNBOUND_NOT_APPLICABLE,
    runtimeAssetsDrift: Boolean(cliBinding.runtimeAssetsDrift),
    runtimeAssets: cliBinding.liveRuntimeAssets?.present
      ? {
          includedPaths: cliBinding.liveRuntimeAssets.includedPaths,
          fileCount: cliBinding.liveRuntimeAssets.fileCount,
          treeSha256: cliBinding.liveRuntimeAssets.treeSha256,
        }
      : null,
    envVars,
  };
}

export function loadToolchainManifest(manifestPath) {
  if (!manifestPath) {
    return {
      path: null,
      sha256: null,
      content: null,
    };
  }
  const abs = resolve(manifestPath);
  if (!existsSync(abs)) {
    throw new Error(`--toolchain-manifest not found: ${abs}`);
  }
  const raw = readFileSync(abs, 'utf8');
  let parsed;
  try {
    parsed = JSON.parse(raw);
  } catch (err) {
    throw new Error(`Invalid JSON in --toolchain-manifest (${abs}): ${err.message}`);
  }
  return {
    path: abs,
    sha256: sha256File(abs),
    content: parsed,
  };
}

export function getIsolatedCacheDir(taskDir, runLabel) {
  const safeTaskDir = assertDiskBackedPath(taskDir, 'taskDir');
  return join(safeTaskDir, 'isolated-caches', runLabel);
}

/**
 * Builds a sanitized child process environment for a given cache policy.
 * Guarantees:
 * - Conflicting caller cache/job/poll/repo/CLI/toolchain/SDK env vars are
 *   stripped before applying verified execution bindings and cache policy so
 *   inherited shell environment cannot silently hijack repo/SDK/cache truth.
 * - XDG_CACHE_HOME is NOT modified, preserving compile lock identity.
 * - TMPDIR is disk-backed under taskDir/tmp (never /dev/shm).
 * - Compiler jobs capped via LAKEPORT_LEAN_JOBS, LAKEPORT_JOBS, and EMCC_CORES <= maxJobs (<= 4).
 * - Shared caches are NEVER deleted; cold policies instead disable shared
 *   Lean/Wasm object cache lookups and (for cold-all-isolated) redirect
 *   LAKEPORT_RUNTIME_CACHE_DIR + LAKEPORT_TASK_DIR to disposable subdirs.
 */
export function buildChildEnv({
  cachePolicy,
  taskDir,
  maxJobs,
  runLabel,
  isolatedCacheDir = null,
  extraEnv = {},
  baseEnv = process.env,
}) {
  const policy = CACHE_POLICIES[cachePolicy];
  if (!policy) {
    throw new Error(
      `Unknown --cache-policy '${cachePolicy}' (expected: ${Object.keys(CACHE_POLICIES).join(', ')})`
    );
  }
  const safeTaskDir = assertDiskBackedPath(taskDir, 'taskDir');
  const boundedJobs = assertBoundedJobs(maxJobs);
  const tmpDir = join(safeTaskDir, 'tmp');
  mkdirSync(tmpDir, { recursive: true });

  const env = { ...baseEnv };
  for (const key of SANITIZED_CACHE_ENV_KEYS) {
    delete env[key];
  }

  env.TMPDIR = tmpDir;
  env.TEMP = tmpDir;
  env.TMP = tmpDir;
  env.LAKEPORT_LEAN_JOBS = String(boundedJobs);
  env.LAKEPORT_JOBS = String(boundedJobs);
  env.EMCC_CORES = String(boundedJobs);

  if (policy.disablesSharedCaches) {
    env.LAKEPORT_NO_SHARED_LEAN_CACHE = '1';
    env.LAKEPORT_NO_SHARED_OBJ_CACHE = '1';
  }
  if (policy.usesIsolatedRuntimeCache) {
    const isoRoot = isolatedCacheDir || getIsolatedCacheDir(safeTaskDir, runLabel);
    const isoRuntime = join(isoRoot, 'runtime-cache');
    const isoTask = join(isoRoot, 'cli-task');
    mkdirSync(isoRuntime, { recursive: true });
    mkdirSync(isoTask, { recursive: true });
    env.LAKEPORT_RUNTIME_CACHE_DIR = isoRuntime;
    env.LAKEPORT_TASK_DIR = isoTask;
  }

  for (const [k, v] of Object.entries(extraEnv || {})) {
    if (v === undefined || v === null) delete env[k];
    else env[k] = String(v);
  }

  return env;
}
