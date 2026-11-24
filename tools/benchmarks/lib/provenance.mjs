/**
 * Observed CLI build capture, source input-closure hashing, compiler/toolchain
 * executable identity probing, log import/integrity checks, strict v2 receipt
 * validation, and immutable bound-CLI snapshot & mid-run revalidation.
 *
 * Explicit trust boundary:
 * - Local unsigned JSON receipts are tamper-detectable against accidental drift,
 *   stale binaries, failed builds, missing outputs, and mid-run binary replacement.
 * - They are NOT cryptographically signed attestations (e.g. SLSA/Sigstore) and
 *   cannot prevent a host operator with write access from forging unsigned JSON.
 * - Source SHA / input-closure identity does NOT prove compiler semantics,
 *   bit-for-bit reproducibility, or Lean formal verification of the CLI binary.
 */

import { createHash } from 'node:crypto';
import { execFileSync, spawn } from 'node:child_process';
import {
  chmodSync,
  closeSync,
  copyFileSync,
  existsSync,
  lstatSync,
  mkdirSync,
  openSync,
  readdirSync,
  readFileSync,
  readlinkSync,
  realpathSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
  writeSync,
} from 'node:fs';
import { basename, dirname, isAbsolute, join, relative, resolve } from 'node:path';
import { assertDiskBackedPath, DEFAULT_TASK_ROOT, killProcessTree } from './resources.mjs';
import {
  CLI_RECEIPT_SCHEMA_VERSION,
  DEFAULT_RUNTIME_ASSET_INPUT_PATHS,
  KNOWN_CLI_BUILD_RECIPES,
  LEGACY_CLI_RECEIPT_SCHEMA_VERSIONS,
  RECEIPT_CAPTURE_MODES,
  RUNTIME_ASSET_BINDING_MODES,
  SOURCE_BINDING_MODES,
  TRUST_BOUNDARY_KINDS,
} from './schema.mjs';

const SHA256_RE = /^[0-9a-f]{64}$/;
const GIT_SHA40_RE = /^[0-9a-f]{40}$/;
const CLOSURE_EXCLUDED_DIRS = new Set(['.git', '.lake', '.lakeport', 'dist', 'node_modules', 'bin']);
const PLACEHOLDER_COMPILER_STRINGS = new Set(['', 'unknown', 'none', 'n/a', 'placeholder']);

function retainedBuildManifestSnapshot(filePath) {
  const path = assertDiskBackedPath(filePath, 'retainedBuildManifestPath');
  const stat = lstatSync(path);
  if (!stat.isFile() || stat.isSymbolicLink()) {
    throw new Error('retained build manifest must be a regular non-symlink file');
  }
  return { schema: 'lakeport.cli-retained-build-manifest/1', path: realpathSync(path),
    sizeBytes: stat.size, sha256: sha256File(path) };
}

export function sha256File(filePath) {
  const hash = createHash('sha256');
  hash.update(readFileSync(filePath));
  return hash.digest('hex');
}

export function sha256Buffer(buf) {
  return createHash('sha256').update(buf).digest('hex');
}

export function sha256String(text) {
  return createHash('sha256').update(text, 'utf8').digest('hex');
}

function canonicalizeWithMissingLeaf(targetPath) {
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

function normalizePosixRel(p) {
  return String(p || '')
    .replace(/\\/g, '/')
    .replace(/^\.\//, '')
    .replace(/\/+$/, '');
}

function sanitizedGitEnv() {
  const env = { ...process.env };
  delete env.GIT_DIR;
  delete env.GIT_WORK_TREE;
  delete env.GIT_INDEX_FILE;
  delete env.GIT_COMMON_DIR;
  return env;
}

/**
 * Inspects actual git repository state at `sourceRoot` via structured `git` argv
 * without ambient GIT_DIR/GIT_WORK_TREE spoofing.
 */
export function inspectGitState(sourceRoot) {
  if (!sourceRoot || typeof sourceRoot !== 'string') {
    return {
      isGitRepo: false,
      sourceRoot: null,
      gitTopLevel: null,
      gitHead: null,
      gitDirty: null,
      dirtyFiles: [],
      error: 'sourceRoot must be a non-empty path',
    };
  }
  const absRoot = resolve(sourceRoot);
  if (!existsSync(absRoot)) {
    return {
      isGitRepo: false,
      sourceRoot: absRoot,
      gitTopLevel: null,
      gitHead: null,
      gitDirty: null,
      dirtyFiles: [],
      error: `sourceRoot does not exist: ${absRoot}`,
    };
  }
  const realRoot = realpathSync(absRoot);
  const env = sanitizedGitEnv();

  try {
    const topRaw = execFileSync('git', ['-C', realRoot, 'rev-parse', '--show-toplevel'], {
      encoding: 'utf8',
      timeout: 10000,
      env,
      stdio: ['ignore', 'pipe', 'pipe'],
    }).trim();
    const gitTopLevel = realpathSync(resolve(topRaw));
    const gitHead = execFileSync('git', ['-C', realRoot, 'rev-parse', 'HEAD'], {
      encoding: 'utf8',
      timeout: 10000,
      env,
      stdio: ['ignore', 'pipe', 'pipe'],
    }).trim();
    const statusBuf = execFileSync('git', ['-C', realRoot, 'status', '--porcelain=v1', '-z', '-uall'], {
      timeout: 10000,
      env,
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    const dirtySet = new Set();
    const rawTokens = statusBuf.toString('utf8').split('\0');
    for (let i = 0; i < rawTokens.length; i++) {
      const entry = rawTokens[i];
      if (!entry) continue;
      const xy = entry.slice(0, 2);
      const pathA = normalizePosixRel(entry.slice(3));
      if (pathA) dirtySet.add(pathA);
      if (xy.includes('R') || xy.includes('C')) {
        const pathB = normalizePosixRel(rawTokens[i + 1] || '');
        if (pathB) dirtySet.add(pathB);
        i++;
      }
    }
    const dirtyFiles = Array.from(dirtySet).sort();
    return {
      isGitRepo: true,
      sourceRoot: realRoot,
      gitTopLevel,
      gitHead,
      gitDirty: dirtyFiles.length > 0,
      dirtyFiles,
      error: null,
    };
  } catch (err) {
    return {
      isGitRepo: false,
      sourceRoot: realRoot,
      gitTopLevel: null,
      gitHead: null,
      gitDirty: null,
      dirtyFiles: [],
      error: `git inspection failed at ${realRoot}: ${err.message}`,
    };
  }
}

/**
 * Deterministically hashes an explicit list of source input paths relative to
 * `sourceRoot`. Fails closed on missing paths, escaping paths/symlinks, or an
 * empty input closure.
 */
export function hashInputClosure(sourceRoot, includedPaths) {
  if (!sourceRoot || typeof sourceRoot !== 'string') {
    throw new Error('hashInputClosure requires explicit sourceRoot path');
  }
  const absRoot = resolve(sourceRoot);
  if (!existsSync(absRoot)) {
    throw new Error(`sourceRoot does not exist: ${absRoot}`);
  }
  const realRoot = realpathSync(absRoot);

  if (!Array.isArray(includedPaths) || includedPaths.length === 0) {
    throw new Error('hashInputClosure requires a non-empty includedPaths array');
  }

  const normalizedSet = new Set();
  for (const rawPath of includedPaths) {
    if (typeof rawPath !== 'string' || rawPath.trim().length === 0) {
      throw new Error(`Invalid empty input closure path: ${JSON.stringify(rawPath)}`);
    }
    const candidate = isAbsolute(rawPath) ? relative(realRoot, resolve(rawPath)) : rawPath;
    const norm = normalizePosixRel(candidate);
    if (!norm || norm === '.' || norm.startsWith('..') || norm.includes('/../')) {
      throw new Error(
        `Input closure path '${rawPath}' must stay strictly inside sourceRoot (${realRoot})`
      );
    }
    const resolvedFull = resolve(realRoot, norm);
    if (!isSameOrInside(resolvedFull, realRoot)) {
      throw new Error(
        `Input closure path '${rawPath}' resolves outside sourceRoot (${realRoot})`
      );
    }
    if (!existsSync(resolvedFull)) {
      throw new Error(
        `Declared build input closure path does not exist: '${norm}' under ${realRoot}`
      );
    }
    normalizedSet.add(norm);
  }

  const sortedIncluded = Array.from(normalizedSet).sort();
  const seenEntries = new Map();

  const visitPath = (fullPath) => {
    const st = lstatSync(fullPath);
    const rel = normalizePosixRel(relative(realRoot, fullPath));
    if (st.isSymbolicLink()) {
      const rawTarget = readlinkSync(fullPath);
      const canonTarget = canonicalizeWithMissingLeaf(resolve(dirname(fullPath), rawTarget));
      if (!isSameOrInside(canonTarget, realRoot)) {
        throw new Error(
          `Symlink hazard in CLI input closure: '${rel}' -> '${rawTarget}' resolves outside sourceRoot (${realRoot})`
        );
      }
      seenEntries.set(`symlink:${rel}`, { kind: 'symlink', rel, target: rawTarget });
      return;
    }
    if (st.isDirectory()) {
      const children = readdirSync(fullPath, { withFileTypes: true }).sort((a, b) =>
        a.name < b.name ? -1 : a.name > b.name ? 1 : 0
      );
      for (const child of children) {
        if (CLOSURE_EXCLUDED_DIRS.has(child.name)) continue;
        visitPath(join(fullPath, child.name));
      }
      return;
    }
    if (st.isFile()) {
      seenEntries.set(`file:${rel}`, { kind: 'file', rel, full: fullPath });
    }
  };

  for (const relPath of sortedIncluded) {
    visitPath(resolve(realRoot, relPath));
  }

  const ordered = Array.from(seenEntries.values()).sort((a, b) =>
    a.rel < b.rel ? -1 : a.rel > b.rel ? 1 : a.kind < b.kind ? -1 : a.kind > b.kind ? 1 : 0
  );

  const master = createHash('sha256');
  let fileCount = 0;
  let symlinkCount = 0;
  for (const item of ordered) {
    if (item.kind === 'file') {
      const fHash = sha256File(item.full);
      master.update(`file\0${item.rel}\0${fHash}\n`);
      fileCount++;
    } else {
      master.update(`symlink\0${item.rel}\0${item.target}\n`);
      symlinkCount++;
    }
  }

  if (fileCount === 0) {
    throw new Error(
      `Build input closure under ${realRoot} matched 0 regular files (includedPaths=${JSON.stringify(sortedIncluded)})`
    );
  }

  return {
    sourceRoot: realRoot,
    includedPaths: sortedIncluded,
    fileCount,
    symlinkCount,
    inputTreeSha256: master.digest('hex'),
  };
}

function pathMatchesClosure(relFromSourceRoot, includedPaths) {
  const norm = normalizePosixRel(relFromSourceRoot);
  for (const inc of includedPaths) {
    if (norm === inc || norm.startsWith(`${inc}/`)) {
      return true;
    }
  }
  return false;
}

/**
 * Computes an explicit, observed snapshot of git HEAD, dirty files, dirty files
 * intersecting the declared CLI input closure, and the deterministic SHA-256
 * digest of the declared CLI input closure.
 */
export function computeSourceInputsSnapshot({
  sourceRoot,
  includedPaths,
  closureKind = 'custom-paths',
}) {
  const gitState = inspectGitState(sourceRoot);
  if (!gitState.isGitRepo || !GIT_SHA40_RE.test(gitState.gitHead || '')) {
    throw new Error(
      `Source capture requires a valid git checkout with a committed HEAD at ${resolve(sourceRoot || '')}: ${gitState.error || 'missing HEAD'}`
    );
  }
  const closure = hashInputClosure(gitState.sourceRoot, includedPaths);
  const relSourceFromTop = normalizePosixRel(relative(gitState.gitTopLevel, gitState.sourceRoot));

  const dirtyFilesInClosure = [];
  for (const dirtyRelFromTop of gitState.dirtyFiles) {
    let relFromSource = dirtyRelFromTop;
    if (relSourceFromTop && relSourceFromTop !== '.') {
      if (dirtyRelFromTop === relSourceFromTop) {
        relFromSource = '';
      } else if (dirtyRelFromTop.startsWith(`${relSourceFromTop}/`)) {
        relFromSource = dirtyRelFromTop.slice(relSourceFromTop.length + 1);
      } else {
        continue;
      }
    }
    if (relFromSource && pathMatchesClosure(relFromSource, closure.includedPaths)) {
      dirtyFilesInClosure.push(relFromSource);
    }
  }
  dirtyFilesInClosure.sort();

  return {
    sourceRoot: closure.sourceRoot,
    gitTopLevel: gitState.gitTopLevel,
    gitHead: gitState.gitHead,
    gitDirty: gitState.gitDirty,
    dirtyFiles: gitState.dirtyFiles,
    dirtyFilesInClosure,
    closureDirty: dirtyFilesInClosure.length > 0,
    closureKind: String(closureKind || 'custom-paths'),
    includedPaths: closure.includedPaths,
    fileCount: closure.fileCount,
    symlinkCount: closure.symlinkCount,
    inputTreeSha256: closure.inputTreeSha256,
  };
}

/**
 * Computes a deterministic SHA-256 snapshot of the runtime assets consumed at
 * app-build / dev-server execution time (e.g. `packages/lakeport-cli/web-runtime`
 * and `packages/lakeport-web/host`) separately from the compiled CLI binary's
 * own Lean/C source closure.
 */
export function computeRuntimeAssetsSnapshot({
  sourceRoot,
  includedPaths = null,
  required = false,
}) {
  if (!sourceRoot || typeof sourceRoot !== 'string') {
    throw new Error('computeRuntimeAssetsSnapshot requires explicit sourceRoot');
  }
  const absRoot = resolve(sourceRoot);
  if (!existsSync(absRoot)) {
    throw new Error(`computeRuntimeAssetsSnapshot: sourceRoot does not exist: ${absRoot}`);
  }
  const realRoot = realpathSync(absRoot);
  const explicitPaths = Array.isArray(includedPaths) && includedPaths.length > 0;
  const candidatePaths = explicitPaths
    ? includedPaths
    : DEFAULT_RUNTIME_ASSET_INPUT_PATHS.filter((rel) => existsSync(resolve(realRoot, rel)));

  if (candidatePaths.length === 0) {
    if (required) {
      throw new Error(
        `Required runtime assets not found under ${realRoot} (checked: ${DEFAULT_RUNTIME_ASSET_INPUT_PATHS.join(', ')})`
      );
    }
    const gitState = inspectGitState(realRoot);
    return {
      present: false,
      sourceRoot: realRoot,
      gitHead: gitState.gitHead || null,
      includedPaths: [],
      fileCount: 0,
      symlinkCount: 0,
      treeSha256: null,
      closureDirty: false,
      dirtyFilesInClosure: [],
    };
  }

  const snap = computeSourceInputsSnapshot({
    sourceRoot: realRoot,
    includedPaths: candidatePaths,
    closureKind: 'lakeport-runtime-assets-v1',
  });
  return {
    present: true,
    sourceRoot: snap.sourceRoot,
    gitHead: snap.gitHead,
    includedPaths: snap.includedPaths,
    fileCount: snap.fileCount,
    symlinkCount: snap.symlinkCount,
    treeSha256: snap.inputTreeSha256,
    closureDirty: snap.closureDirty,
    dirtyFilesInClosure: snap.dirtyFilesInClosure,
  };
}

/**
 * Inspects the state of a declared binary output path before or after a build.
 */
export function inspectBinarySnapshot(filePath) {
  const absPath = resolve(filePath);
  if (!existsSync(absPath)) {
    return {
      path: absPath,
      realPath: null,
      exists: false,
      isFile: false,
      sha256: null,
      sizeBytes: null,
      mtimeIso: null,
    };
  }
  const st = statSync(absPath);
  const realPath = realpathSync(absPath);
  if (!st.isFile()) {
    return {
      path: absPath,
      realPath,
      exists: true,
      isFile: false,
      sha256: null,
      sizeBytes: st.size,
      mtimeIso: st.mtime.toISOString(),
    };
  }
  return {
    path: absPath,
    realPath,
    exists: true,
    isFile: true,
    sha256: sha256File(realPath),
    sizeBytes: st.size,
    mtimeIso: st.mtime.toISOString(),
  };
}

/**
 * Probes an executable compiler/tool binary directly via structured argv
 * (`shell: false`), capturing canonical realPath, SHA-256, byte size, and
 * observed `--version` output.
 */
export function probeCompilerExecutable({ role, binPath, versionArgs = ['--version'] }) {
  if (!role || typeof role !== 'string' || role.trim().length === 0) {
    throw new Error('probeCompilerExecutable requires a non-empty role string');
  }
  if (!binPath || typeof binPath !== 'string' || binPath.trim().length === 0) {
    throw new Error(`probeCompilerExecutable('${role}') requires a non-empty binPath`);
  }
  const absPath = resolve(binPath);
  if (!existsSync(absPath)) {
    throw new Error(`Compiler executable '${role}' not found at ${absPath}`);
  }
  const realPath = realpathSync(absPath);
  const st = statSync(realPath);
  if (!st.isFile()) {
    throw new Error(`Compiler executable '${role}' is not a regular file: ${realPath}`);
  }
  const args = Array.isArray(versionArgs) && versionArgs.length > 0 ? versionArgs : ['--version'];
  let versionOutput = '';
  try {
    versionOutput = execFileSync(realPath, args, {
      encoding: 'utf8',
      timeout: 10000,
      stdio: ['ignore', 'pipe', 'pipe'],
    }).trim();
  } catch (err) {
    throw new Error(
      `Failed probing compiler executable '${role}' (${realPath} ${args.join(' ')}): ${err.message}`
    );
  }
  if (!versionOutput) {
    throw new Error(
      `Compiler executable '${role}' (${realPath}) produced empty version output`
    );
  }
  const firstLine = versionOutput.split(/\r?\n/)[0].trim();
  return {
    role: role.trim(),
    path: absPath,
    realPath,
    sha256: sha256File(realPath),
    sizeBytes: st.size,
    versionOutput: firstLine,
  };
}

/**
 * Probes compiler executable identities from explicit `--compiler-bin` specs
 * and/or known executable paths declared in a toolchain manifest JSON.
 */
export function probeToolchainCompilers({ toolchainManifest = null, compilerBins = [] } = {}) {
  const candidates = [];
  for (const spec of compilerBins || []) {
    if (!spec || typeof spec !== 'object') {
      throw new Error('Each compilerBins entry must be { role, path, versionArgs? }');
    }
    candidates.push(spec);
  }

  const content = toolchainManifest?.content;
  if (candidates.length === 0 && content && typeof content === 'object') {
    if (typeof content.leanTcDir === 'string' && content.leanTcDir.trim()) {
      const leanBin = join(content.leanTcDir, 'bin', 'lean');
      const leancBin = join(content.leanTcDir, 'bin', 'leanc');
      if (existsSync(leanBin)) candidates.push({ role: 'lean', path: leanBin });
      if (existsSync(leancBin)) candidates.push({ role: 'leanc', path: leancBin });
    }
    if (typeof content.leanBin === 'string' && existsSync(content.leanBin)) {
      candidates.push({ role: 'lean', path: content.leanBin });
    }
    if (typeof content.emccBin === 'string' && existsSync(content.emccBin)) {
      candidates.push({ role: 'emcc', path: content.emccBin });
    } else if (typeof content.emcc === 'string' && isAbsolute(content.emcc) && existsSync(content.emcc)) {
      candidates.push({ role: 'emcc', path: content.emcc });
    }
    if (typeof content.ccBin === 'string' && existsSync(content.ccBin)) {
      candidates.push({ role: 'cc', path: content.ccBin });
    }
  }

  const probed = [];
  const seen = new Set();
  for (const c of candidates) {
    const rec = probeCompilerExecutable({
      role: c.role,
      binPath: c.path,
      versionArgs: c.versionArgs,
    });
    const dedupKey = `${rec.role}:${rec.realPath}`;
    if (seen.has(dedupKey)) continue;
    seen.add(dedupKey);
    probed.push(rec);
  }
  probed.sort((a, b) => (a.role < b.role ? -1 : a.role > b.role ? 1 : a.realPath < b.realPath ? -1 : 1));
  return probed;
}

/**
 * Loads and validates a build log file (plain text or structured `.json` log).
 * Fails closed if the file does not exist, is not a regular file, or if a `.json`
 * log file is malformed/corrupt JSON. Never silently returns null for missing logs.
 */
export function importBuildLog(logPath) {
  if (!logPath || typeof logPath !== 'string') {
    throw new Error('importBuildLog requires a non-empty logPath');
  }
  const absPath = resolve(logPath);
  if (!existsSync(absPath)) {
    throw new Error(`Build log file not found: ${absPath}`);
  }
  const st = statSync(absPath);
  if (!st.isFile()) {
    throw new Error(`Build log path is not a regular file: ${absPath}`);
  }
  const rawBuf = readFileSync(absPath);
  const sha256 = sha256Buffer(rawBuf);
  let parsedJson = null;
  if (absPath.toLowerCase().endsWith('.json')) {
    try {
      parsedJson = JSON.parse(rawBuf.toString('utf8'));
    } catch (err) {
      throw new Error(`Corrupt structured build log JSON (${absPath}): ${err.message}`);
    }
    if (!parsedJson || typeof parsedJson !== 'object' || Array.isArray(parsedJson)) {
      throw new Error(`Corrupt structured build log JSON (${absPath}): root must be a JSON object`);
    }
  }
  return {
    path: absPath,
    sizeBytes: st.size,
    sha256,
    parsedJson,
  };
}

/**
 * Constructs an explicit, honest trust-boundary descriptor stating both what the
 * local receipt checks and what it does NOT prove.
 */
export function buildTrustBoundary({
  captureMode,
  sourceTreeDirty = null,
  closureDirty = null,
  sourceBindingMode = SOURCE_BINDING_MODES.EXACT_COMMIT,
  runtimeAssetBindingMode = RUNTIME_ASSET_BINDING_MODES.EXACT_MATCH,
  runtimeAssetsDrift = false,
  liveBinaryDigestVerified = false,
  liveLogFilesVerified = false,
}) {
  const isObserved = captureMode === RECEIPT_CAPTURE_MODES.OBSERVED_BUILD_CAPTURE;
  const eligibleForFinal = isObserved && !runtimeAssetsDrift;
  const driftNote = runtimeAssetsDrift
    ? ' Cross-revision runtime assets differ from CLI capture commit (explicit-drift-diagnostic); explicitly ineligible for --require-final.'
    : '';
  return {
    kind: isObserved
      ? TRUST_BOUNDARY_KINDS.OBSERVED_LOCAL_BUILD_RECEIPT
      : TRUST_BOUNDARY_KINDS.OPERATOR_ASSERTED_LOCAL_RECEIPT,
    captureMode,
    cryptographicallySigned: false,
    eligibleForFinal,
    sourceBindingMode,
    runtimeAssetBindingMode,
    runtimeAssetsDrift: Boolean(runtimeAssetsDrift),
    sourceTreeDirty,
    closureDirty,
    verifies: {
      binaryDigestMatchesReceipt: true,
      liveBinaryDigestVerified: Boolean(liveBinaryDigestVerified),
      liveLogFilesVerified: Boolean(liveLogFilesVerified),
      sourceHeadMatchesCapturedRepo: isObserved,
      inputClosureUnchangedDuringBuild: isObserved,
      runtimeAssetsMatchCliCapture: !runtimeAssetsDrift,
      buildCommandObservedExitZero: isObserved,
      compilerExecutablesHashed: isObserved,
    },
    trustedAssumptions: [
      'Trusted local OS, kernel, filesystem, process table, and SHA-256 implementation.',
      'Trusted build recipe and completeness of the declared CLI source input closure.',
      'Trusted Lean/C/Emscripten compiler executables, linker, and host runtime libraries.',
      'Honest local host operator: unsigned local JSON guards against stale binaries, failed builds, missing outputs, and accidental drift, NOT adversarial forgery by a host operator with write access.',
    ],
    doesNotProve: [
      'Cryptographic authenticity or tamper resistance against a host operator editing unsigned JSON or local binaries.',
      'Compiler, linker, OS, or build-recipe semantic correctness.',
      'Independent Lean kernel proof replay or formal verification of the compiled CLI executable.',
      'Bit-for-bit deterministic build reproducibility across different hosts or toolchains.',
    ],
    limitation: (isObserved
      ? 'Unsigned local observed-build-capture receipt produced by executing structured argv without shell interpolation and hashing declared source inputs, compiler executables, logs, and output binary. Not a cryptographically signed attestation (SLSA/Sigstore) and does not prove compiler semantics or Lean verification.'
      : 'Operator-asserted post-hoc manual receipt: the harness did NOT observe execution of the build command. Explicitly ineligible for --require-final benchmark admission.') + driftNote,
  };
}

function validateStructuredArgv(buildArgv, label = 'buildCommand') {
  if (!Array.isArray(buildArgv) || buildArgv.length === 0) {
    throw new Error(
      `${label} must be a non-empty structured argv array (shell string commands are rejected to avoid shell interpolation)`
    );
  }
  const normalized = [];
  for (let i = 0; i < buildArgv.length; i++) {
    const arg = buildArgv[i];
    if (typeof arg !== 'string' || arg.length === 0) {
      throw new Error(`${label}[${i}] must be a non-empty string`);
    }
    normalized.push(arg);
  }
  return normalized;
}

function loadRequiredToolchainManifest(manifestPath) {
  if (!manifestPath || typeof manifestPath !== 'string') {
    throw new Error('Explicit --toolchain-manifest PATH is required for observed build capture');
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
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new Error(`--toolchain-manifest (${abs}) must contain a JSON object`);
  }
  return {
    path: abs,
    sha256: sha256File(abs),
    content: parsed,
  };
}

function deriveCompilerLabel(compilerLabel, compilerExecutables) {
  if (typeof compilerLabel === 'string' && compilerLabel.trim().length > 0) {
    return compilerLabel.trim();
  }
  if (Array.isArray(compilerExecutables) && compilerExecutables.length > 0) {
    return compilerExecutables.map((c) => `${c.role}: ${c.versionOutput}`).join(' | ');
  }
  return null;
}

/**
 * Executes a structured build command (`shell: false`), observes actual start/end
 * timestamps, exit status, signal/timeout, stdout/stderr log digests, binary
 * before/after digests, actual git HEAD, dirty files, declared CLI input closure
 * before/after digests, toolchain manifest digest, and compiler executable
 * identities.
 *
 * Fails closed before writing an admissible receipt on:
 * - non-zero exit status, signal, timeout, or spawn error
 * - missing/non-regular declared output binary or failed `--version` probe
 * - source HEAD or declared input closure changing during the build
 * - mismatched `--source-sha` vs actual repo `HEAD`
 * - missing/invalid toolchain manifest or zero observed compiler executable identities
 *
 * Incremental builds that exit 0 and return an identical binary digest for
 * unchanged inputs are explicitly supported (timestamp freshness or changed
 * binary digest is NOT treated as universal correctness proof).
 */
export async function captureCliBuild({
  sourceRoot,
  recipe = null,
  buildArgv = null,
  cwd = null,
  declaredOutputPath = null,
  inputPaths = null,
  closureKind = null,
  expectedSourceSha = null,
  toolchainManifestPath,
  compilerBins = [],
  compilerLabel = null,
  taskDir = join(DEFAULT_TASK_ROOT, 'cli-build-capture'),
  outPath = null,
  logDir = null,
  allowDirty = false,
  allowUnrelatedDirty = false,
  baseEnv = process.env,
  extraEnv = {},
  timeoutMs = 1800000,
  writeFailedReceipt = false,
  retainedBuildManifestPath = null,
}) {
  if (!sourceRoot || typeof sourceRoot !== 'string') {
    throw new Error('captureCliBuild requires explicit sourceRoot');
  }
  const absSourceRoot = realpathSync(resolve(sourceRoot));
  const safeTaskDir = assertDiskBackedPath(taskDir, 'taskDir');
  if (outPath) assertDiskBackedPath(outPath, 'outPath');
  if (retainedBuildManifestPath !== null) assertDiskBackedPath(retainedBuildManifestPath, 'retainedBuildManifestPath');

  let recipeDef = null;
  if (recipe) {
    recipeDef = KNOWN_CLI_BUILD_RECIPES[recipe];
    if (!recipeDef) {
      throw new Error(
        `Unknown build recipe '${recipe}'. Supported recipes: ${Object.keys(KNOWN_CLI_BUILD_RECIPES).join(', ')}`
      );
    }
  }

  const effectiveArgv = validateStructuredArgv(
    buildArgv || (recipeDef ? [...recipeDef.argv] : null),
    'buildArgv'
  );
  const effectiveOutputPath = declaredOutputPath
    ? resolve(declaredOutputPath)
    : recipeDef
      ? resolve(absSourceRoot, recipeDef.declaredOutputRelPath)
      : null;
  if (!effectiveOutputPath) {
    throw new Error('captureCliBuild requires declaredOutputPath (or a known --recipe)');
  }
  assertDiskBackedPath(effectiveOutputPath, 'declaredOutputPath');

  const effectiveInputPaths =
    Array.isArray(inputPaths) && inputPaths.length > 0
      ? inputPaths
      : recipeDef
        ? [...recipeDef.inputPaths]
        : null;
  if (!effectiveInputPaths || effectiveInputPaths.length === 0) {
    throw new Error('captureCliBuild requires non-empty inputPaths (or a known --recipe)');
  }
  const effectiveClosureKind =
    closureKind || (recipeDef ? recipeDef.closureKind : 'custom-paths');

  const effectiveCwd = cwd ? resolve(cwd) : absSourceRoot;
  if (!existsSync(effectiveCwd)) {
    throw new Error(`Build cwd does not exist: ${effectiveCwd}`);
  }

  const tc = loadRequiredToolchainManifest(toolchainManifestPath);
  const compilerExecutables = probeToolchainCompilers({
    toolchainManifest: tc,
    compilerBins,
  });
  if (compilerExecutables.length === 0) {
    throw new Error(
      'Observed build capture requires at least one probed compiler executable identity (pass --compiler-bin role=/path/to/bin or include leanTcDir/leanBin/emccBin/ccBin in --toolchain-manifest)'
    );
  }
  const resolvedCompilerLabel = deriveCompilerLabel(compilerLabel, compilerExecutables);

  const sourceBefore = computeSourceInputsSnapshot({
    sourceRoot: absSourceRoot,
    includedPaths: effectiveInputPaths,
    closureKind: effectiveClosureKind,
  });

  if (expectedSourceSha && expectedSourceSha.trim() !== sourceBefore.gitHead) {
    throw new Error(
      `Source revision mismatch before build capture: --source-sha (${expectedSourceSha.trim()}) != actual git HEAD (${sourceBefore.gitHead}) at ${absSourceRoot}`
    );
  }
  if (sourceBefore.closureDirty && !allowDirty) {
    throw new Error(
      `Refusing build capture: declared CLI input closure has dirty files (${sourceBefore.dirtyFilesInClosure.join(', ')}); commit/clean or pass --allow-dirty (dirty receipts fail --require-final)`
    );
  }
  if (sourceBefore.gitDirty && !allowDirty && !(allowUnrelatedDirty && !sourceBefore.closureDirty)) {
    throw new Error(
      `Refusing build capture: git worktree at ${absSourceRoot} is dirty (${sourceBefore.dirtyFiles.slice(0, 10).join(', ')}); commit/clean, pass --allow-unrelated-dirty (if outside CLI closure), or pass --allow-dirty (dirty receipts fail --require-final)`
    );
  }

  const runtimeAssetsBefore = computeRuntimeAssetsSnapshot({
    sourceRoot: absSourceRoot,
  });

  const outputBefore = inspectBinarySnapshot(effectiveOutputPath);

  const captureId = `capture-${Date.now()}-${process.pid}-${Math.random().toString(36).slice(2, 8)}`;
  const effectiveLogDir = assertDiskBackedPath(
    logDir || join(safeTaskDir, 'build-capture-logs', captureId),
    'logDir'
  );
  const tmpDir = join(safeTaskDir, 'tmp');
  mkdirSync(effectiveLogDir, { recursive: true });
  mkdirSync(tmpDir, { recursive: true });

  const stdoutLogPath = join(effectiveLogDir, 'stdout.log');
  const stderrLogPath = join(effectiveLogDir, 'stderr.log');
  const combinedLogPath = join(effectiveLogDir, 'combined.log');

  const childEnv = { ...baseEnv };
  childEnv.TMPDIR = tmpDir;
  childEnv.TEMP = tmpDir;
  childEnv.TMP = tmpDir;
  for (const [k, v] of Object.entries(extraEnv || {})) {
    if (v === undefined || v === null) delete childEnv[k];
    else childEnv[k] = String(v);
  }

  const startedAtIso = new Date().toISOString();
  const startNs = process.hrtime.bigint();

  const stdoutFd = openSync(stdoutLogPath, 'w');
  const stderrFd = openSync(stderrLogPath, 'w');
  const combinedFd = openSync(combinedLogPath, 'w');

  let stdoutBytes = 0;
  let stderrBytes = 0;
  let combinedTail = '';
  let exitCode = null;
  let signal = null;
  let timedOut = false;
  let spawnError = null;

  try {
    await new Promise((resolveDone) => {
      let settled = false;
      const finish = () => {
        if (settled) return;
        settled = true;
        resolveDone();
      };

      const proc = spawn(effectiveArgv[0], effectiveArgv.slice(1), {
        cwd: effectiveCwd,
        env: childEnv,
        stdio: ['ignore', 'pipe', 'pipe'],
        detached: true,
        shell: false,
      });

      const timer = setTimeout(() => {
        timedOut = true;
        if (proc.pid) {
          killProcessTree(proc.pid, { graceMs: 2000, detachedGroup: true }).catch(() => {});
        }
      }, timeoutMs);

      const appendTail = (buf) => {
        const s = buf.toString('utf8');
        combinedTail = (combinedTail + s).slice(-1024);
      };

      proc.stdout?.on('data', (chunk) => {
        stdoutBytes += chunk.length;
        writeSync(stdoutFd, chunk);
        writeSync(combinedFd, chunk);
        appendTail(chunk);
      });
      proc.stderr?.on('data', (chunk) => {
        stderrBytes += chunk.length;
        writeSync(stderrFd, chunk);
        writeSync(combinedFd, chunk);
        appendTail(chunk);
      });
      proc.on('error', (err) => {
        clearTimeout(timer);
        spawnError = err.message;
        finish();
      });
      proc.on('close', (code, sig) => {
        clearTimeout(timer);
        exitCode = typeof code === 'number' ? code : null;
        signal = sig || null;
        finish();
      });
    });
  } finally {
    closeSync(stdoutFd);
    closeSync(stderrFd);
    closeSync(combinedFd);
  }

  const finishedAtIso = new Date().toISOString();
  const durationMs = Number(process.hrtime.bigint() - startNs) / 1e6;

  const stdoutSha256 = sha256File(stdoutLogPath);
  const stderrSha256 = sha256File(stderrLogPath);
  const combinedLogSha256 = sha256File(combinedLogPath);

  const sourceAfter = computeSourceInputsSnapshot({
    sourceRoot: absSourceRoot,
    includedPaths: effectiveInputPaths,
    closureKind: effectiveClosureKind,
  });
  const changedDuringBuild =
    sourceBefore.gitHead !== sourceAfter.gitHead ||
    sourceBefore.inputTreeSha256 !== sourceAfter.inputTreeSha256 ||
    JSON.stringify(sourceBefore.dirtyFilesInClosure) !== JSON.stringify(sourceAfter.dirtyFilesInClosure);

  const runtimeAssetsAfter = computeRuntimeAssetsSnapshot({
    sourceRoot: absSourceRoot,
    includedPaths: runtimeAssetsBefore.present ? runtimeAssetsBefore.includedPaths : null,
  });
  const runtimeAssetsChangedDuringBuild =
    runtimeAssetsBefore.present !== runtimeAssetsAfter.present ||
    runtimeAssetsBefore.treeSha256 !== runtimeAssetsAfter.treeSha256;

  const outputAfter = inspectBinarySnapshot(effectiveOutputPath);
  let retainedBuildManifest = null;
  let retainedManifestError = null;
  if (retainedBuildManifestPath !== null) {
    try { retainedBuildManifest = retainedBuildManifestSnapshot(retainedBuildManifestPath); }
    catch (error) { retainedManifestError = error.message; }
  }
  let versionOutput = '';
  let versionCheckError = null;
  if (outputAfter.exists && outputAfter.isFile && exitCode === 0 && !signal && !timedOut && !spawnError) {
    try {
      versionOutput = execFileSync(outputAfter.path, ['--version'], {
        encoding: 'utf8',
        timeout: 10000,
        stdio: ['ignore', 'pipe', 'pipe'],
      }).trim();
    } catch (err) {
      versionCheckError = err.message;
    }
  }

  const leanCompiler = compilerExecutables.find((c) => c.role === 'lean');
  const emccCompiler = compilerExecutables.find((c) => c.role === 'emcc');

  const receipt = {
    schemaVersion: CLI_RECEIPT_SCHEMA_VERSION,
    captureMode: RECEIPT_CAPTURE_MODES.OBSERVED_BUILD_CAPTURE,
    builtAtIso: finishedAtIso,
    recipe: recipeDef ? recipeDef.id : null,
    cliPath: effectiveOutputPath,
    cliSha256: outputAfter.sha256,
    cliSizeBytes: outputAfter.sizeBytes,
    retainedBuildManifest,
    versionOutput,
    sourceRoot: absSourceRoot,
    sourceSha: sourceBefore.gitHead,
    sourceTreeSha256: sourceBefore.inputTreeSha256,
    sourceTreeDirty: sourceBefore.gitDirty || sourceAfter.gitDirty,
    sourceInputs: {
      sourceRoot: absSourceRoot,
      gitTopLevel: sourceBefore.gitTopLevel,
      closureKind: effectiveClosureKind,
      includedPaths: sourceBefore.includedPaths,
      before: {
        gitHead: sourceBefore.gitHead,
        gitDirty: sourceBefore.gitDirty,
        dirtyFiles: sourceBefore.dirtyFiles,
        dirtyFilesInClosure: sourceBefore.dirtyFilesInClosure,
        closureDirty: sourceBefore.closureDirty,
        inputTreeSha256: sourceBefore.inputTreeSha256,
        fileCount: sourceBefore.fileCount,
        symlinkCount: sourceBefore.symlinkCount,
      },
      after: {
        gitHead: sourceAfter.gitHead,
        gitDirty: sourceAfter.gitDirty,
        dirtyFiles: sourceAfter.dirtyFiles,
        dirtyFilesInClosure: sourceAfter.dirtyFilesInClosure,
        closureDirty: sourceAfter.closureDirty,
        inputTreeSha256: sourceAfter.inputTreeSha256,
        fileCount: sourceAfter.fileCount,
        symlinkCount: sourceAfter.symlinkCount,
      },
      changedDuringBuild,
    },
    runtimeAssets: runtimeAssetsBefore.present
      ? {
          sourceRoot: absSourceRoot,
          includedPaths: runtimeAssetsBefore.includedPaths,
          before: {
            gitHead: runtimeAssetsBefore.gitHead,
            closureDirty: runtimeAssetsBefore.closureDirty,
            dirtyFilesInClosure: runtimeAssetsBefore.dirtyFilesInClosure,
            treeSha256: runtimeAssetsBefore.treeSha256,
            fileCount: runtimeAssetsBefore.fileCount,
            symlinkCount: runtimeAssetsBefore.symlinkCount,
          },
          after: {
            gitHead: runtimeAssetsAfter.gitHead,
            closureDirty: runtimeAssetsAfter.closureDirty,
            dirtyFilesInClosure: runtimeAssetsAfter.dirtyFilesInClosure,
            treeSha256: runtimeAssetsAfter.treeSha256,
            fileCount: runtimeAssetsAfter.fileCount,
            symlinkCount: runtimeAssetsAfter.symlinkCount,
          },
          changedDuringBuild: runtimeAssetsChangedDuringBuild,
        }
      : null,
    toolchain: {
      compiler: resolvedCompilerLabel,
      leanVersion: leanCompiler?.versionOutput || tc.content.leanVersion || null,
      emccVersion: emccCompiler?.versionOutput || tc.content.emccVersion || null,
      manifestPath: tc.path,
      manifestSha256: tc.sha256,
      compilerExecutables,
    },
    buildCommand: [...effectiveArgv],
    buildCwd: effectiveCwd,
    buildObservation: {
      observedByHarness: true,
      shellInterpolationUsed: false,
      declaredOutputPath: effectiveOutputPath,
      outputBefore,
      outputAfter,
      outputExistedBefore: outputBefore.exists,
      outputDigestChanged:
        outputBefore.exists && outputAfter.exists ? outputBefore.sha256 !== outputAfter.sha256 : null,
      outputMtimeChanged:
        outputBefore.exists && outputAfter.exists ? outputBefore.mtimeIso !== outputAfter.mtimeIso : null,
      incrementalOutputNote:
        'Unchanged output digest after an exit-0 incremental build is permitted when declared source inputs and toolchain are unchanged; timestamp freshness or changed binary digest alone is neither necessary nor sufficient proof of build correctness.',
    },
    buildOutput: {
      startedAtIso,
      finishedAtIso,
      durationMs: Math.round(durationMs * 1000) / 1000,
      exitCode,
      signal,
      timedOut,
      spawnError,
      stdoutBytes,
      stderrBytes,
      stdoutSha256,
      stderrSha256,
      combinedLogSha256,
      stdoutLogPath,
      stderrLogPath,
      logPath: combinedLogPath,
      summary:
        combinedTail.trim().split(/\r?\n/).slice(-3).join(' | ') ||
        `Observed exit=${exitCode} durationMs=${Math.round(durationMs)}`,
    },
    trustBoundary: buildTrustBoundary({
      captureMode: RECEIPT_CAPTURE_MODES.OBSERVED_BUILD_CAPTURE,
      sourceTreeDirty: sourceBefore.gitDirty || sourceAfter.gitDirty,
      closureDirty: sourceBefore.closureDirty || sourceAfter.closureDirty,
      sourceBindingMode: SOURCE_BINDING_MODES.EXACT_COMMIT,
      liveBinaryDigestVerified: Boolean(outputAfter.exists && outputAfter.isFile),
      liveLogFilesVerified: true,
    }),
  };

  const failureReasons = [];
  if (retainedManifestError) failureReasons.push(`retained build manifest capture failed: ${retainedManifestError}`);
  if (spawnError) failureReasons.push(`build spawn error: ${spawnError}`);
  if (timedOut) failureReasons.push(`build command timed out after ${timeoutMs}ms`);
  if (signal !== null) failureReasons.push(`build command terminated by signal ${signal}`);
  if (exitCode !== 0) failureReasons.push(`build command exited with status ${exitCode} (expected 0)`);
  if (changedDuringBuild) {
    failureReasons.push(
      `source inputs changed during build capture (gitHead ${sourceBefore.gitHead} -> ${sourceAfter.gitHead}, inputTreeSha256 ${sourceBefore.inputTreeSha256} -> ${sourceAfter.inputTreeSha256})`
    );
  }
  if (runtimeAssetsChangedDuringBuild) {
    failureReasons.push(
      `runtime assets changed during build capture (${runtimeAssetsBefore.treeSha256} -> ${runtimeAssetsAfter.treeSha256})`
    );
  }
  if (!outputAfter.exists || !outputAfter.isFile) {
    failureReasons.push(`declared CLI output missing or not a regular file after build: ${effectiveOutputPath}`);
  }
  if (versionCheckError) {
    failureReasons.push(`built CLI failed '--version' probe: ${versionCheckError}`);
  }

  if (failureReasons.length === 0) {
    const selfCheck = validateCliBuildReceipt(receipt, {
      expectedCliSha256: outputAfter.sha256,
      expectedCliSizeBytes: outputAfter.sizeBytes,
      expectedSourceSha: sourceBefore.gitHead,
      expectedToolchainManifestSha256: tc.sha256,
      requireObservedCapture: true,
      verifyLogFiles: true,
      expectedRetainedBuildManifestPath: retainedBuildManifestPath,
    });
    if (!selfCheck.ok) {
      failureReasons.push(...selfCheck.errors);
    }
  }

  if (failureReasons.length > 0) {
    let failedReceiptPath = null;
    if (writeFailedReceipt && outPath) {
      failedReceiptPath = `${resolve(outPath)}.failed.json`;
      mkdirSync(dirname(failedReceiptPath), { recursive: true });
      writeFileSync(failedReceiptPath, JSON.stringify(receipt, null, 2) + '\n', 'utf8');
    }
    const err = new Error(`Observed build capture failed closed:\n  - ${failureReasons.join('\n  - ')}`);
    err.captureFailure = true;
    err.failureReasons = failureReasons;
    err.receipt = receipt;
    err.failedReceiptPath = failedReceiptPath;
    throw err;
  }

  let resolvedOutPath = null;
  if (outPath) {
    resolvedOutPath = resolve(outPath);
    mkdirSync(dirname(resolvedOutPath), { recursive: true });
    const tmpOut = `${resolvedOutPath}.tmp-${process.pid}`;
    writeFileSync(tmpOut, JSON.stringify(receipt, null, 2) + '\n', 'utf8');
    renameSync(tmpOut, resolvedOutPath);
  }

  return {
    ok: true,
    outPath: resolvedOutPath,
    receipt,
  };
}

/**
 * Creates a post-hoc manual operator-asserted build receipt (`operator-asserted-manual`).
 *
 * Unlike `captureCliBuild`, this helper does NOT execute `buildCommand` and NEVER
 * defaults `exitCode` to `0`, `sourceTreeDirty` to `false`, or `summary` to a
 * fabricated string. Receipts created here are explicitly marked
 * `captureMode: 'operator-asserted-manual'` and `trustBoundary.eligibleForFinal: false`,
 * and are ALWAYS rejected by `--require-final`.
 */
export function createCliBuildReceipt({
  cliPath,
  sourceRoot,
  sourceSha,
  sourceTreeDirty,
  sourceInputs = null,
  inputPaths = null,
  closureKind = 'custom-paths',
  recipe = null,
  toolchain = {},
  buildCommand,
  buildOutput = {},
  builtAtIso = new Date().toISOString(),
}) {
  if (!cliPath || typeof cliPath !== 'string') {
    throw new Error('createCliBuildReceipt requires explicit cliPath');
  }
  const absCli = resolve(cliPath);
  if (!existsSync(absCli)) {
    throw new Error(`Cannot record build receipt: CLI binary not found at ${absCli}`);
  }
  const st = statSync(absCli);
  if (!st.isFile()) {
    throw new Error(`Cannot record build receipt: CLI path is not a regular file (${absCli})`);
  }

  if (typeof sourceTreeDirty !== 'boolean') {
    throw new Error(
      'createCliBuildReceipt requires explicit boolean sourceTreeDirty (no implicit false default)'
    );
  }
  if (!buildOutput || typeof buildOutput !== 'object') {
    throw new Error('createCliBuildReceipt requires explicit buildOutput object');
  }
  if (!Number.isInteger(buildOutput.exitCode)) {
    throw new Error(
      `createCliBuildReceipt requires explicit integer buildOutput.exitCode (no implicit 0 default; got ${buildOutput.exitCode})`
    );
  }

  const structuredCmd = validateStructuredArgv(buildCommand, 'buildCommand');

  let resolvedSourceRoot = sourceRoot ? realpathSync(resolve(sourceRoot)) : null;
  let resolvedSourceInputs = sourceInputs;

  if (!resolvedSourceInputs) {
    if (!resolvedSourceRoot) {
      throw new Error(
        'createCliBuildReceipt requires explicit sourceRoot (and inputPaths or precomputed sourceInputs)'
      );
    }
    const recipeDef = recipe ? KNOWN_CLI_BUILD_RECIPES[recipe] : null;
    const effectivePaths =
      Array.isArray(inputPaths) && inputPaths.length > 0
        ? inputPaths
        : recipeDef
          ? [...recipeDef.inputPaths]
          : null;
    if (!effectivePaths || effectivePaths.length === 0) {
      throw new Error('createCliBuildReceipt requires non-empty inputPaths (or recipe / sourceInputs)');
    }
    const snap = computeSourceInputsSnapshot({
      sourceRoot: resolvedSourceRoot,
      includedPaths: effectivePaths,
      closureKind: recipeDef ? recipeDef.closureKind : closureKind,
    });
    if (String(sourceSha || '').trim() !== snap.gitHead) {
      throw new Error(
        `Source revision mismatch: --source-sha (${sourceSha}) != actual git HEAD (${snap.gitHead}) at ${resolvedSourceRoot}`
      );
    }
    resolvedSourceInputs = {
      sourceRoot: snap.sourceRoot,
      gitTopLevel: snap.gitTopLevel,
      closureKind: snap.closureKind,
      includedPaths: snap.includedPaths,
      before: {
        gitHead: snap.gitHead,
        gitDirty: snap.gitDirty,
        dirtyFiles: snap.dirtyFiles,
        dirtyFilesInClosure: snap.dirtyFilesInClosure,
        closureDirty: snap.closureDirty,
        inputTreeSha256: snap.inputTreeSha256,
        fileCount: snap.fileCount,
        symlinkCount: snap.symlinkCount,
      },
      after: null,
      changedDuringBuild: null,
    };
  } else if (!resolvedSourceRoot && resolvedSourceInputs.sourceRoot) {
    resolvedSourceRoot = resolvedSourceInputs.sourceRoot;
  }

  let logInfo = null;
  if (buildOutput.logPath) {
    logInfo = importBuildLog(buildOutput.logPath);
  }
  const summaryText = typeof buildOutput.summary === 'string' ? buildOutput.summary.trim() : '';
  if (!logInfo && !buildOutput.stdoutSha256 && !buildOutput.combinedLogSha256 && !summaryText) {
    throw new Error(
      'createCliBuildReceipt requires a verified --build-log or explicit non-empty buildOutput.summary (no fabricated default summary)'
    );
  }

  const cliSha256 = sha256File(absCli);
  let versionOutput = '';
  try {
    versionOutput = execFileSync(absCli, ['--version'], {
      encoding: 'utf8',
      timeout: 10000,
      stdio: ['ignore', 'pipe', 'pipe'],
    }).trim();
  } catch (err) {
    throw new Error(`Failed running '${absCli} --version' while recording receipt: ${err.message}`);
  }

  const closureDirty = resolvedSourceInputs?.before?.closureDirty ?? sourceTreeDirty;
  const compilerExecutables = Array.isArray(toolchain.compilerExecutables)
    ? toolchain.compilerExecutables
    : [];
  const runtimeAssetsSnap =
    resolvedSourceRoot && existsSync(resolvedSourceRoot)
      ? computeRuntimeAssetsSnapshot({ sourceRoot: resolvedSourceRoot })
      : { present: false };

  return {
    schemaVersion: CLI_RECEIPT_SCHEMA_VERSION,
    captureMode: RECEIPT_CAPTURE_MODES.OPERATOR_ASSERTED_MANUAL,
    builtAtIso,
    recipe: recipe || null,
    cliPath: absCli,
    cliSha256,
    cliSizeBytes: st.size,
    versionOutput,
    sourceRoot: resolvedSourceRoot,
    sourceSha: String(sourceSha || '').trim(),
    sourceTreeSha256: resolvedSourceInputs?.before?.inputTreeSha256 || null,
    sourceTreeDirty,
    sourceInputs: resolvedSourceInputs,
    runtimeAssets: runtimeAssetsSnap.present
      ? {
          sourceRoot: runtimeAssetsSnap.sourceRoot,
          includedPaths: runtimeAssetsSnap.includedPaths,
          before: {
            gitHead: runtimeAssetsSnap.gitHead,
            closureDirty: runtimeAssetsSnap.closureDirty,
            dirtyFilesInClosure: runtimeAssetsSnap.dirtyFilesInClosure,
            treeSha256: runtimeAssetsSnap.treeSha256,
            fileCount: runtimeAssetsSnap.fileCount,
            symlinkCount: runtimeAssetsSnap.symlinkCount,
          },
          after: null,
          changedDuringBuild: null,
        }
      : null,
    toolchain: {
      compiler: typeof toolchain.compiler === 'string' && toolchain.compiler.trim()
        ? toolchain.compiler.trim()
        : null,
      leanVersion: toolchain.leanVersion || null,
      emccVersion: toolchain.emccVersion || null,
      manifestPath: toolchain.manifestPath ? resolve(toolchain.manifestPath) : null,
      manifestSha256: toolchain.manifestSha256 || null,
      compilerExecutables,
    },
    buildCommand: structuredCmd,
    buildCwd: resolvedSourceRoot,
    buildObservation: {
      observedByHarness: false,
      shellInterpolationUsed: false,
      declaredOutputPath: absCli,
      outputBefore: null,
      outputAfter: inspectBinarySnapshot(absCli),
      outputExistedBefore: null,
      outputDigestChanged: null,
      outputMtimeChanged: null,
      incrementalOutputNote:
        'Manual post-hoc receipt: build command execution was NOT observed by the harness. Ineligible for --require-final.',
    },
    buildOutput: {
      startedAtIso: buildOutput.startedAtIso || null,
      finishedAtIso: buildOutput.finishedAtIso || null,
      durationMs: typeof buildOutput.durationMs === 'number' ? buildOutput.durationMs : null,
      exitCode: buildOutput.exitCode,
      signal: buildOutput.signal ?? null,
      timedOut: Boolean(buildOutput.timedOut),
      spawnError: buildOutput.spawnError ?? null,
      stdoutBytes: typeof buildOutput.stdoutBytes === 'number' ? buildOutput.stdoutBytes : null,
      stderrBytes: typeof buildOutput.stderrBytes === 'number' ? buildOutput.stderrBytes : null,
      stdoutSha256: buildOutput.stdoutSha256 || null,
      stderrSha256: buildOutput.stderrSha256 || null,
      combinedLogSha256: buildOutput.combinedLogSha256 || logInfo?.sha256 || null,
      stdoutLogPath: buildOutput.stdoutLogPath || null,
      stderrLogPath: buildOutput.stderrLogPath || null,
      logPath: logInfo?.path || null,
      summary: summaryText,
    },
    trustBoundary: buildTrustBoundary({
      captureMode: RECEIPT_CAPTURE_MODES.OPERATOR_ASSERTED_MANUAL,
      sourceTreeDirty,
      closureDirty,
      sourceBindingMode: SOURCE_BINDING_MODES.EXACT_COMMIT,
      liveBinaryDigestVerified: true,
      liveLogFilesVerified: Boolean(logInfo),
    }),
  };
}

function validateCompilerExecutableEntry(entry, idx, errors) {
  if (!entry || typeof entry !== 'object' || Array.isArray(entry)) {
    errors.push(`cli_receipt: toolchain.compilerExecutables[${idx}] must be an object`);
    return;
  }
  if (typeof entry.role !== 'string' || entry.role.trim().length === 0) {
    errors.push(`cli_receipt: toolchain.compilerExecutables[${idx}] missing role`);
  }
  if (typeof entry.path !== 'string' || entry.path.trim().length === 0) {
    errors.push(`cli_receipt: toolchain.compilerExecutables[${idx}] missing path`);
  }
  if (typeof entry.sha256 !== 'string' || !SHA256_RE.test(entry.sha256)) {
    errors.push(`cli_receipt: toolchain.compilerExecutables[${idx}] has invalid sha256 (${entry.sha256})`);
  }
  if (!Number.isInteger(entry.sizeBytes) || entry.sizeBytes <= 0) {
    errors.push(`cli_receipt: toolchain.compilerExecutables[${idx}] has invalid sizeBytes (${entry.sizeBytes})`);
  }
  if (typeof entry.versionOutput !== 'string' || entry.versionOutput.trim().length === 0) {
    errors.push(`cli_receipt: toolchain.compilerExecutables[${idx}] missing versionOutput`);
  }
}

/**
 * Validates a `lakeport-cli-build-receipt/2` receipt against live binary digest/size,
 * source SHA (or verified exact input-closure reuse), expected toolchain manifest
 * digest, compiler executable identities, build execution exit/log digests, and
 * final-mode observed-capture admission requirements.
 */
export function validateCliBuildReceipt(
  receipt,
  {
    expectedCliSha256 = null,
    expectedCliSizeBytes = null,
    expectedSourceSha = null,
    expectedToolchainManifestSha256 = null,
    expectedInputClosureSha256 = null,
    expectedInputClosurePaths = null,
    expectedRuntimeAssetsSha256 = null,
    expectedRuntimeAssetsPaths = null,
    allowInputClosureReuse = false,
    allowRuntimeAssetDrift = false,
    requireObservedCapture = false,
    requireFinal = false,
    verifyLogFiles = false,
    expectedRetainedBuildManifestPath = null,
    requireRetainedBuildManifest = false,
  } = {}
) {
  const errors = [];
  if (!receipt || typeof receipt !== 'object' || Array.isArray(receipt)) {
    return {
      ok: false,
      errors: ['cli_receipt: receipt must be a JSON object'],
      sourceBindingMode: null,
      runtimeAssetBindingMode: null,
      runtimeAssetsDrift: false,
    };
  }

  // Actionable migration diagnostic for legacy v1 receipts
  if (LEGACY_CLI_RECEIPT_SCHEMA_VERSIONS.includes(receipt.schemaVersion)) {
    return {
      ok: false,
      errors: [
        `cli_receipt: legacy schemaVersion '${receipt.schemaVersion}' is no longer admissible (lacks observed build capture, source input closure hashes, and compiler executable identities). Migrate by re-capturing with 'node tools/benchmarks/run-benchmark.mjs capture-build --recipe lakeport-cli-sh --toolchain-manifest .lakeport/toolchain.json --out <receipt.json>'.`,
      ],
      sourceBindingMode: null,
    };
  }

  if (receipt.schemaVersion !== CLI_RECEIPT_SCHEMA_VERSION) {
    errors.push(
      `cli_receipt: schemaVersion must be '${CLI_RECEIPT_SCHEMA_VERSION}' (got '${receipt.schemaVersion}')`
    );
  }

  const mustBeObserved = Boolean(requireFinal || requireObservedCapture);
  const captureMode = receipt.captureMode;
  const isObserved = captureMode === RECEIPT_CAPTURE_MODES.OBSERVED_BUILD_CAPTURE;
  const isManual = captureMode === RECEIPT_CAPTURE_MODES.OPERATOR_ASSERTED_MANUAL;

  const retained = receipt.retainedBuildManifest;
  if (requireRetainedBuildManifest || expectedRetainedBuildManifestPath !== null || retained != null) {
    if (!isObserved) errors.push('cli_receipt: retained build manifest requires observed build capture');
    const valid = retained && retained.schema === 'lakeport.cli-retained-build-manifest/1' &&
      typeof retained.path === 'string' && isAbsolute(retained.path) &&
      typeof retained.sha256 === 'string' && SHA256_RE.test(retained.sha256) &&
      Number.isSafeInteger(retained.sizeBytes) && retained.sizeBytes > 0;
    if (!valid) {
      errors.push('cli_receipt: missing or malformed retained build manifest binding; re-capture with --retained-build-manifest');
    } else {
      try {
        if (expectedRetainedBuildManifestPath !== null &&
            realpathSync(expectedRetainedBuildManifestPath) !== retained.path) {
          errors.push('cli_receipt: retained build manifest path differs from selected build directory');
        }
        if (verifyLogFiles || requireRetainedBuildManifest || expectedRetainedBuildManifestPath !== null) {
          const actual = retainedBuildManifestSnapshot(retained.path);
          if (actual.sha256 !== retained.sha256 || actual.sizeBytes !== retained.sizeBytes) {
            errors.push('cli_receipt: retained build manifest digest/size mismatch');
          }
        }
      } catch (error) { errors.push(`cli_receipt: retained build manifest verification failed: ${error.message}`); }
    }
  }

  if (!isObserved && !isManual) {
    errors.push(
      `cli_receipt: invalid captureMode '${captureMode}' (expected '${RECEIPT_CAPTURE_MODES.OBSERVED_BUILD_CAPTURE}' or '${RECEIPT_CAPTURE_MODES.OPERATOR_ASSERTED_MANUAL}')`
    );
  }
  if (mustBeObserved && !isObserved) {
    errors.push(
      `cli_receipt: ${requireFinal ? '--require-final' : 'observed-capture admission'} rejects captureMode='${captureMode}'; operator-asserted manual receipts cannot be promoted to observed build provenance — run 'capture-build' instead`
    );
  }

  // Trust boundary honesty checks
  if (!receipt.trustBoundary || typeof receipt.trustBoundary !== 'object') {
    errors.push('cli_receipt: missing trustBoundary metadata');
  } else {
    if (receipt.trustBoundary.cryptographicallySigned === true) {
      errors.push(
        'cli_receipt: falsely claims cryptographicallySigned=true; harness only supports unsigned local build receipts'
      );
    } else if (receipt.trustBoundary.cryptographicallySigned !== false) {
      errors.push('cli_receipt: trustBoundary.cryptographicallySigned must explicitly be false');
    }
    if (isObserved) {
      if (receipt.trustBoundary.kind !== TRUST_BOUNDARY_KINDS.OBSERVED_LOCAL_BUILD_RECEIPT) {
        errors.push(
          `cli_receipt: observed receipt must declare trustBoundary.kind='${TRUST_BOUNDARY_KINDS.OBSERVED_LOCAL_BUILD_RECEIPT}' (got '${receipt.trustBoundary.kind}')`
        );
      }
      if (receipt.trustBoundary.eligibleForFinal !== true) {
        errors.push('cli_receipt: observed receipt must declare trustBoundary.eligibleForFinal=true');
      }
    } else if (isManual) {
      if (receipt.trustBoundary.kind !== TRUST_BOUNDARY_KINDS.OPERATOR_ASSERTED_LOCAL_RECEIPT) {
        errors.push(
          `cli_receipt: manual receipt must declare trustBoundary.kind='${TRUST_BOUNDARY_KINDS.OPERATOR_ASSERTED_LOCAL_RECEIPT}' (got '${receipt.trustBoundary.kind}')`
        );
      }
      if (receipt.trustBoundary.eligibleForFinal !== false) {
        errors.push('cli_receipt: operator-asserted manual receipt cannot claim trustBoundary.eligibleForFinal=true');
      }
    }
  }

  // Binary digest & size checks
  if (typeof receipt.cliPath !== 'string' || !isAbsolute(receipt.cliPath)) {
    errors.push(`cli_receipt: cliPath must be an absolute path (got '${receipt.cliPath}')`);
  }
  if (typeof receipt.cliSha256 !== 'string' || !SHA256_RE.test(receipt.cliSha256)) {
    errors.push(`cli_receipt: invalid cliSha256 (${receipt.cliSha256})`);
  } else if (expectedCliSha256 && receipt.cliSha256 !== expectedCliSha256) {
    errors.push(
      `cli_receipt: binary digest mismatch — live --cli SHA-256 (${expectedCliSha256}) != receipt.cliSha256 (${receipt.cliSha256}); refusing modified or stale binary`
    );
  }
  if (!Number.isInteger(receipt.cliSizeBytes) || receipt.cliSizeBytes <= 0) {
    errors.push(`cli_receipt: cliSizeBytes must be a positive integer (got ${receipt.cliSizeBytes})`);
  } else if (expectedCliSizeBytes !== null && receipt.cliSizeBytes !== expectedCliSizeBytes) {
    errors.push(
      `cli_receipt: binary size mismatch — live --cli size (${expectedCliSizeBytes}) != receipt.cliSizeBytes (${receipt.cliSizeBytes})`
    );
  }

  // Source root, git HEAD, source input closure & change-during-build checks
  if (typeof receipt.sourceRoot !== 'string' || !isAbsolute(receipt.sourceRoot)) {
    errors.push(`cli_receipt: sourceRoot must be an explicit absolute path (got '${receipt.sourceRoot}')`);
  }
  if (typeof receipt.sourceSha !== 'string' || receipt.sourceSha.trim().length < 7) {
    errors.push(`cli_receipt: missing or invalid sourceSha (${receipt.sourceSha})`);
  } else if (isObserved && !GIT_SHA40_RE.test(receipt.sourceSha.trim())) {
    errors.push(`cli_receipt: observed receipt sourceSha must be a full 40-hex git commit SHA (got '${receipt.sourceSha}')`);
  }
  if (typeof receipt.sourceTreeDirty !== 'boolean') {
    errors.push('cli_receipt: sourceTreeDirty must be an explicit boolean');
  }

  const si = receipt.sourceInputs;
  if (!si || typeof si !== 'object' || Array.isArray(si)) {
    errors.push('cli_receipt: missing sourceInputs object with declared input closure');
  } else {
    if (si.sourceRoot !== receipt.sourceRoot) {
      errors.push('cli_receipt: sourceInputs.sourceRoot must match receipt.sourceRoot');
    }
    if (!Array.isArray(si.includedPaths) || si.includedPaths.length === 0) {
      errors.push('cli_receipt: sourceInputs.includedPaths must be a non-empty array');
    }
    if (!si.before || typeof si.before !== 'object') {
      errors.push('cli_receipt: missing sourceInputs.before snapshot');
    } else {
      if (typeof si.before.inputTreeSha256 !== 'string' || !SHA256_RE.test(si.before.inputTreeSha256)) {
        errors.push(`cli_receipt: invalid sourceInputs.before.inputTreeSha256 (${si.before.inputTreeSha256})`);
      }
      if (!Number.isInteger(si.before.fileCount) || si.before.fileCount < 1) {
        errors.push(`cli_receipt: sourceInputs.before.fileCount must be >= 1 (got ${si.before.fileCount})`);
      }
      if (typeof si.before.gitHead !== 'string' || si.before.gitHead.trim() !== String(receipt.sourceSha || '').trim()) {
        errors.push(
          `cli_receipt: sourceInputs.before.gitHead (${si.before.gitHead}) != receipt.sourceSha (${receipt.sourceSha})`
        );
      }
      if (typeof si.before.closureDirty !== 'boolean') {
        errors.push('cli_receipt: sourceInputs.before.closureDirty must be an explicit boolean');
      }
    }

    if (isObserved) {
      if (!si.after || typeof si.after !== 'object') {
        errors.push('cli_receipt: observed receipt missing sourceInputs.after snapshot');
      } else {
        if (typeof si.after.inputTreeSha256 !== 'string' || !SHA256_RE.test(si.after.inputTreeSha256)) {
          errors.push(`cli_receipt: invalid sourceInputs.after.inputTreeSha256 (${si.after.inputTreeSha256})`);
        }
        if (si.before && si.before.inputTreeSha256 !== si.after.inputTreeSha256) {
          errors.push(
            `cli_receipt: source input closure changed during build (${si.before.inputTreeSha256} -> ${si.after.inputTreeSha256})`
          );
        }
        if (si.before && si.before.gitHead !== si.after.gitHead) {
          errors.push(
            `cli_receipt: git HEAD changed during build (${si.before.gitHead} -> ${si.after.gitHead})`
          );
        }
        if (typeof si.after.closureDirty !== 'boolean') {
          errors.push('cli_receipt: sourceInputs.after.closureDirty must be an explicit boolean');
        }
      }
      if (si.changedDuringBuild !== false) {
        errors.push(
          `cli_receipt: source inputs changed during observed build (changedDuringBuild=${si.changedDuringBuild})`
        );
      }
    } else if (si.changedDuringBuild === true) {
      errors.push('cli_receipt: source inputs marked changedDuringBuild=true');
    }
  }

  // Exact commit vs verified input-closure reuse check
  let sourceBindingMode = SOURCE_BINDING_MODES.EXACT_COMMIT;
  if (expectedSourceSha && typeof receipt.sourceSha === 'string') {
    if (receipt.sourceSha.trim() !== expectedSourceSha.trim()) {
      const canReuse =
        allowInputClosureReuse === true &&
        typeof expectedInputClosureSha256 === 'string' &&
        SHA256_RE.test(expectedInputClosureSha256) &&
        si?.before?.inputTreeSha256 === expectedInputClosureSha256 &&
        (!isObserved || (si?.after?.inputTreeSha256 === expectedInputClosureSha256 && si?.changedDuringBuild === false)) &&
        si?.before?.closureDirty === false &&
        (!isObserved || si?.after?.closureDirty === false) &&
        (!expectedInputClosurePaths ||
          JSON.stringify([...expectedInputClosurePaths].sort()) ===
            JSON.stringify([...(si?.includedPaths || [])].sort()));

      if (canReuse) {
        sourceBindingMode = SOURCE_BINDING_MODES.EXACT_INPUT_CLOSURE_REUSE;
      } else {
        errors.push(
          `cli_receipt: source SHA mismatch — receipt.sourceSha (${receipt.sourceSha}) != --source-sha (${expectedSourceSha})` +
            (allowInputClosureReuse
              ? ` and live CLI input closure digest (${expectedInputClosureSha256 || 'unavailable'}) did not match clean receipt input closure (${si?.before?.inputTreeSha256 || 'missing'})`
              : ' (pass --repo-dir and --allow-input-closure-reuse only when CLI implementation inputs are byte-identical across unrelated doc/fixture commits)')
        );
      }
    } else if (
      typeof expectedInputClosureSha256 === 'string' &&
      SHA256_RE.test(expectedInputClosureSha256) &&
      si?.before?.inputTreeSha256 &&
      si.before.inputTreeSha256 !== expectedInputClosureSha256
    ) {
      errors.push(
        `cli_receipt: live CLI input closure digest (${expectedInputClosureSha256}) != receipt.sourceInputs.before.inputTreeSha256 (${si.before.inputTreeSha256}) at commit ${expectedSourceSha}`
      );
    }
  }

  if (requireFinal) {
    if (receipt.sourceTreeDirty === true) {
      errors.push('cli_receipt: --require-final rejects dirty source tree (sourceTreeDirty=true)');
    }
    if (si?.before?.closureDirty === true || si?.after?.closureDirty === true) {
      errors.push('cli_receipt: --require-final rejects dirty CLI input closure (closureDirty=true)');
    }
  }

  // Runtime assets (web-runtime / host C) hash binding & drift admission/rejection
  let runtimeAssetBindingMode = RUNTIME_ASSET_BINDING_MODES.UNBOUND_NOT_APPLICABLE;
  let runtimeAssetsDrift = false;
  const ra = receipt.runtimeAssets;
  if (ra !== null && ra !== undefined) {
    if (typeof ra !== 'object' || Array.isArray(ra)) {
      errors.push('cli_receipt: malformed runtimeAssets object');
    } else {
      const recRaSha = ra.before?.treeSha256 || ra.treeSha256 || null;
      if (typeof recRaSha !== 'string' || !SHA256_RE.test(recRaSha)) {
        errors.push(`cli_receipt: invalid runtimeAssets.before.treeSha256 (${recRaSha})`);
      }
      if (ra.changedDuringBuild === true) {
        errors.push('cli_receipt: runtimeAssets changed during build (changedDuringBuild=true)');
      }
      if (isObserved && ra.after && ra.before?.treeSha256 && ra.after.treeSha256 !== ra.before.treeSha256) {
        errors.push(
          `cli_receipt: runtimeAssets changed during observed build (${ra.before.treeSha256} -> ${ra.after.treeSha256})`
        );
      }
      if (requireFinal && (ra.before?.closureDirty === true || ra.after?.closureDirty === true)) {
        errors.push('cli_receipt: --require-final rejects dirty runtimeAssets closure');
      }
      if (typeof expectedRuntimeAssetsSha256 === 'string' && SHA256_RE.test(expectedRuntimeAssetsSha256)) {
        const pathsMatch =
          !expectedRuntimeAssetsPaths ||
          !Array.isArray(ra.includedPaths) ||
          JSON.stringify([...expectedRuntimeAssetsPaths].sort()) ===
            JSON.stringify([...ra.includedPaths].sort());
        if (recRaSha === expectedRuntimeAssetsSha256 && pathsMatch) {
          runtimeAssetBindingMode = RUNTIME_ASSET_BINDING_MODES.EXACT_MATCH;
        } else if (allowRuntimeAssetDrift === true && !requireFinal) {
          runtimeAssetBindingMode = RUNTIME_ASSET_BINDING_MODES.EXPLICIT_DRIFT_DIAGNOSTIC;
          runtimeAssetsDrift = true;
        } else {
          errors.push(
            `cli_receipt: runtime assets digest mismatch — live repo runtime assets (${expectedRuntimeAssetsSha256}) != receipt runtime assets (${recRaSha})` +
              (requireFinal
                ? ' (--require-final forbids cross-revision runtime-asset drift; rebuild CLI on the exact target commit)'
                : ' (pass --allow-runtime-asset-drift only for explicitly non-final diagnostic bootstrap runs)')
          );
        }
      } else if (typeof recRaSha === 'string' && SHA256_RE.test(recRaSha)) {
        runtimeAssetBindingMode = RUNTIME_ASSET_BINDING_MODES.EXACT_MATCH;
      }
    }
  } else if (
    sourceBindingMode === SOURCE_BINDING_MODES.EXACT_INPUT_CLOSURE_REUSE &&
    typeof expectedRuntimeAssetsSha256 === 'string' &&
    SHA256_RE.test(expectedRuntimeAssetsSha256)
  ) {
    // Receipt predates runtimeAssets capture while executing on a different commit with live runtime assets.
    if (allowRuntimeAssetDrift === true && !requireFinal) {
      runtimeAssetBindingMode = RUNTIME_ASSET_BINDING_MODES.EXPLICIT_DRIFT_DIAGNOSTIC;
      runtimeAssetsDrift = true;
    } else {
      errors.push(
        'cli_receipt: input-closure reuse across commits with live runtime assets requires receipt.runtimeAssets digest match (pass --allow-runtime-asset-drift only for non-final diagnostic runs; --require-final requires exact runtime-asset binding)'
      );
    }
  }

  // Toolchain manifest & compiler executable identity checks
  if (!receipt.toolchain || typeof receipt.toolchain !== 'object' || Array.isArray(receipt.toolchain)) {
    errors.push('cli_receipt: missing toolchain metadata object');
  } else {
    const compStr = typeof receipt.toolchain.compiler === 'string' ? receipt.toolchain.compiler.trim() : '';
    if (!compStr || PLACEHOLDER_COMPILER_STRINGS.has(compStr.toLowerCase())) {
      errors.push(`cli_receipt: missing or placeholder toolchain.compiler ('${receipt.toolchain.compiler}')`);
    }

    const recManifestSha = receipt.toolchain.manifestSha256;
    if (expectedToolchainManifestSha256) {
      // CRITICAL: missing/null receipt manifestSha256 MUST fail closed when expected digest is known!
      if (typeof recManifestSha !== 'string' || !SHA256_RE.test(recManifestSha)) {
        errors.push(
          `cli_receipt: missing or invalid toolchain.manifestSha256 (${recManifestSha}) while expected --toolchain-manifest SHA-256 is ${expectedToolchainManifestSha256}`
        );
      } else if (recManifestSha !== expectedToolchainManifestSha256) {
        errors.push(
          `cli_receipt: toolchain manifest SHA-256 mismatch — receipt (${recManifestSha}) != --toolchain-manifest (${expectedToolchainManifestSha256})`
        );
      }
    } else if (recManifestSha !== null && recManifestSha !== undefined) {
      if (typeof recManifestSha !== 'string' || !SHA256_RE.test(recManifestSha)) {
        errors.push(`cli_receipt: malformed toolchain.manifestSha256 (${recManifestSha})`);
      }
    }

    if (mustBeObserved || isObserved) {
      if (typeof recManifestSha !== 'string' || !SHA256_RE.test(recManifestSha)) {
        errors.push(
          `cli_receipt: observed/final receipt requires valid 64-hex toolchain.manifestSha256 (got ${recManifestSha})`
        );
      }
      if (typeof receipt.toolchain.manifestPath !== 'string' || !receipt.toolchain.manifestPath.trim()) {
        errors.push('cli_receipt: observed/final receipt requires non-empty toolchain.manifestPath');
      }
      if (
        !Array.isArray(receipt.toolchain.compilerExecutables) ||
        receipt.toolchain.compilerExecutables.length === 0
      ) {
        errors.push(
          'cli_receipt: observed/final receipt requires non-empty toolchain.compilerExecutables with real hashed executable identities'
        );
      } else {
        receipt.toolchain.compilerExecutables.forEach((entry, idx) =>
          validateCompilerExecutableEntry(entry, idx, errors)
        );
      }
    } else if (Array.isArray(receipt.toolchain.compilerExecutables)) {
      receipt.toolchain.compilerExecutables.forEach((entry, idx) =>
        validateCompilerExecutableEntry(entry, idx, errors)
      );
    }
  }

  // Structured build command check (reject shell strings in v2)
  const validBuildArgv =
    Array.isArray(receipt.buildCommand) &&
    receipt.buildCommand.length > 0 &&
    receipt.buildCommand.every((s) => typeof s === 'string' && s.length > 0);
  if (!validBuildArgv) {
    errors.push(
      'cli_receipt: buildCommand must be a non-empty structured argv array of non-empty strings (no shell string)'
    );
  }

  // Build observation checks (outputBefore / outputAfter)
  if (isObserved) {
    const obs = receipt.buildObservation;
    if (!obs || typeof obs !== 'object') {
      errors.push('cli_receipt: observed receipt missing buildObservation metadata');
    } else {
      if (obs.observedByHarness !== true) {
        errors.push('cli_receipt: observed receipt must set buildObservation.observedByHarness=true');
      }
      if (obs.shellInterpolationUsed !== false) {
        errors.push('cli_receipt: observed receipt must set buildObservation.shellInterpolationUsed=false');
      }
      if (obs.declaredOutputPath !== receipt.cliPath) {
        errors.push('cli_receipt: buildObservation.declaredOutputPath must match receipt.cliPath');
      }
      if (!obs.outputBefore || typeof obs.outputBefore.exists !== 'boolean') {
        errors.push('cli_receipt: observed receipt missing buildObservation.outputBefore snapshot');
      }
      if (!obs.outputAfter || obs.outputAfter.exists !== true || obs.outputAfter.isFile !== true) {
        errors.push('cli_receipt: observed receipt buildObservation.outputAfter must exist and be a regular file');
      } else {
        if (obs.outputAfter.sha256 !== receipt.cliSha256) {
          errors.push(
            `cli_receipt: buildObservation.outputAfter.sha256 (${obs.outputAfter.sha256}) != receipt.cliSha256 (${receipt.cliSha256})`
          );
        }
        if (obs.outputAfter.sizeBytes !== receipt.cliSizeBytes) {
          errors.push(
            `cli_receipt: buildObservation.outputAfter.sizeBytes (${obs.outputAfter.sizeBytes}) != receipt.cliSizeBytes (${receipt.cliSizeBytes})`
          );
        }
      }
    }
  }

  // Build output & exit code & log digest checks
  if (!receipt.buildOutput || typeof receipt.buildOutput !== 'object') {
    errors.push('cli_receipt: missing buildOutput object');
  } else {
    const bo = receipt.buildOutput;
    if (!Number.isInteger(bo.exitCode) || bo.exitCode !== 0) {
      errors.push(`cli_receipt: buildOutput.exitCode must be integer 0 (got ${bo.exitCode})`);
    }
    if (bo.signal !== null && bo.signal !== undefined) {
      errors.push(`cli_receipt: build command terminated by signal '${bo.signal}'`);
    }
    if (bo.timedOut === true) {
      errors.push('cli_receipt: build command timed out (timedOut=true)');
    }
    if (bo.spawnError) {
      errors.push(`cli_receipt: build command had spawnError (${bo.spawnError})`);
    }

    if (isObserved) {
      if (typeof bo.startedAtIso !== 'string' || Number.isNaN(Date.parse(bo.startedAtIso))) {
        errors.push(`cli_receipt: observed receipt invalid buildOutput.startedAtIso (${bo.startedAtIso})`);
      }
      if (typeof bo.finishedAtIso !== 'string' || Number.isNaN(Date.parse(bo.finishedAtIso))) {
        errors.push(`cli_receipt: observed receipt invalid buildOutput.finishedAtIso (${bo.finishedAtIso})`);
      }
      if (
        typeof bo.startedAtIso === 'string' &&
        typeof bo.finishedAtIso === 'string' &&
        !Number.isNaN(Date.parse(bo.startedAtIso)) &&
        !Number.isNaN(Date.parse(bo.finishedAtIso)) &&
        Date.parse(bo.finishedAtIso) < Date.parse(bo.startedAtIso)
      ) {
        errors.push('cli_receipt: buildOutput.finishedAtIso precedes startedAtIso');
      }
      if (typeof bo.durationMs !== 'number' || !Number.isFinite(bo.durationMs) || bo.durationMs < 0) {
        errors.push(`cli_receipt: observed receipt invalid buildOutput.durationMs (${bo.durationMs})`);
      }
      for (const digestField of ['stdoutSha256', 'stderrSha256', 'combinedLogSha256']) {
        if (typeof bo[digestField] !== 'string' || !SHA256_RE.test(bo[digestField])) {
          errors.push(`cli_receipt: observed receipt missing/invalid buildOutput.${digestField} (${bo[digestField]})`);
        }
      }
      if (!Number.isInteger(bo.stdoutBytes) || bo.stdoutBytes < 0) {
        errors.push(`cli_receipt: observed receipt invalid buildOutput.stdoutBytes (${bo.stdoutBytes})`);
      }
      if (!Number.isInteger(bo.stderrBytes) || bo.stderrBytes < 0) {
        errors.push(`cli_receipt: observed receipt invalid buildOutput.stderrBytes (${bo.stderrBytes})`);
      }
    } else {
      for (const digestField of ['stdoutSha256', 'stderrSha256', 'combinedLogSha256']) {
        if (bo[digestField] !== null && bo[digestField] !== undefined) {
          if (typeof bo[digestField] !== 'string' || !SHA256_RE.test(bo[digestField])) {
            errors.push(`cli_receipt: malformed buildOutput.${digestField} (${bo[digestField]})`);
          }
        }
      }
      const hasOutputEvidence =
        (typeof bo.combinedLogSha256 === 'string' && SHA256_RE.test(bo.combinedLogSha256)) ||
        (typeof bo.stdoutSha256 === 'string' && SHA256_RE.test(bo.stdoutSha256)) ||
        (typeof bo.stderrSha256 === 'string' && SHA256_RE.test(bo.stderrSha256)) ||
        (typeof bo.summary === 'string' && bo.summary.trim().length > 0);
      if (!hasOutputEvidence) {
        errors.push('cli_receipt: buildOutput must include a valid log digest or non-empty summary');
      }
    }

    if (verifyLogFiles) {
      const logPairs = [
        ['logPath', 'combinedLogSha256'],
        ['stdoutLogPath', 'stdoutSha256'],
        ['stderrLogPath', 'stderrSha256'],
      ];
      for (const [pathField, shaField] of logPairs) {
        const lp = bo[pathField];
        const expectedDigest = bo[shaField];
        if (!lp) continue;
        if (!existsSync(lp)) {
          errors.push(`cli_receipt: build log file missing on disk (${pathField}=${lp})`);
          continue;
        }
        let st;
        try {
          st = statSync(lp);
        } catch (err) {
          errors.push(`cli_receipt: cannot stat build log (${pathField}=${lp}): ${err.message}`);
          continue;
        }
        if (!st.isFile()) {
          errors.push(`cli_receipt: build log path is not a regular file (${pathField}=${lp})`);
          continue;
        }
        if (typeof expectedDigest === 'string' && SHA256_RE.test(expectedDigest)) {
          const actualDigest = sha256File(lp);
          if (actualDigest !== expectedDigest) {
            errors.push(
              `cli_receipt: corrupt or modified build log (${pathField}=${lp}) — actual SHA-256 (${actualDigest}) != receipt.${shaField} (${expectedDigest})`
            );
          }
        }
      }
    }
  }

  if (typeof receipt.builtAtIso !== 'string' || Number.isNaN(Date.parse(receipt.builtAtIso))) {
    errors.push(`cli_receipt: invalid builtAtIso (${receipt.builtAtIso})`);
  }

  return {
    ok: errors.length === 0,
    errors,
    sourceBindingMode,
    runtimeAssetBindingMode,
    runtimeAssetsDrift,
  };
}

/**
 * Creates a read-only (`0o555`) immutable copy of the bound CLI binary inside
 * the disk-backed task directory, verifies its SHA-256 matches the bound digest,
 * and resolves `LAKEPORT_CLI_DIR` from `selectedRepoDir/packages/lakeport-cli`
 * first (falling back to the original CLI's sibling `web-runtime/boot.mjs` only
 * when `selectedRepoDir` is not supplied or lacks `web-runtime/boot.mjs`).
 */
export function createImmutableBoundCliCopy({
  cliPath,
  expectedCliSha256,
  expectedCliSizeBytes = null,
  selectedRepoDir = null,
  taskDir,
  runLabel = 'run',
}) {
  const absCli = resolve(cliPath);
  const safeTaskDir = assertDiskBackedPath(taskDir, 'taskDir');
  if (!existsSync(absCli)) {
    throw new Error(`Cannot snapshot bound CLI: file not found at ${absCli}`);
  }
  const preSha = sha256File(absCli);
  const preSize = statSync(absCli).size;
  if (preSha !== expectedCliSha256) {
    throw new Error(
      `mid_run_cli_replacement: CLI binary changed before snapshot (${expectedCliSha256} -> ${preSha})`
    );
  }
  if (expectedCliSizeBytes !== null && preSize !== expectedCliSizeBytes) {
    throw new Error(
      `mid_run_cli_replacement: CLI binary size changed before snapshot (${expectedCliSizeBytes} -> ${preSize})`
    );
  }

  const snapshotDir = join(
    safeTaskDir,
    'bound-cli',
    `${runLabel}-${expectedCliSha256.slice(0, 16)}-${process.pid}-${Date.now()}`
  );
  mkdirSync(snapshotDir, { recursive: true });
  const snapshotPath = join(snapshotDir, basename(absCli));
  copyFileSync(absCli, snapshotPath);
  chmodSync(snapshotPath, 0o555);

  const copiedSha = sha256File(snapshotPath);
  const copiedSize = statSync(snapshotPath).size;
  if (copiedSha !== expectedCliSha256 || (expectedCliSizeBytes !== null && copiedSize !== expectedCliSizeBytes)) {
    try {
      chmodSync(snapshotPath, 0o700);
      rmSync(snapshotDir, { recursive: true, force: true });
    } catch {}
    throw new Error(
      `Immutable CLI snapshot verification failed: expected ${expectedCliSha256}, got ${copiedSha}`
    );
  }

  // Prefer the verified selectedRepoDir's packages/lakeport-cli so reused CLI
  // binaries do NOT accidentally stage stale web-runtime assets from an older checkout.
  let cliDirEnv = null;
  let cliDirSource = null;
  if (selectedRepoDir) {
    const repoCliDir = join(resolve(selectedRepoDir), 'packages', 'lakeport-cli');
    if (existsSync(join(repoCliDir, 'web-runtime', 'boot.mjs'))) {
      cliDirEnv = realpathSync(repoCliDir);
      cliDirSource = 'selected-repo-dir';
    }
  }
  if (!cliDirEnv) {
    const maybeCliDir = dirname(dirname(absCli));
    if (existsSync(join(maybeCliDir, 'web-runtime', 'boot.mjs'))) {
      cliDirEnv = realpathSync(maybeCliDir);
      cliDirSource = 'cli-binary-sibling';
    }
  }

  return {
    originalCliPath: absCli,
    snapshotPath,
    snapshotDir,
    sha256: copiedSha,
    sizeBytes: copiedSize,
    cliDirEnv,
    cliDirSource,
    cleanup() {
      try {
        if (existsSync(snapshotPath)) chmodSync(snapshotPath, 0o700);
      } catch {}
      try {
        rmSync(snapshotDir, { recursive: true, force: true });
      } catch {}
    },
  };
}

/**
 * Revalidates the execution CLI binary (and original CLI path) mid-run or at
 * run end to detect mid-run binary replacement or tampering.
 */
export function verifyBoundCliIntegrity({
  originalCliPath,
  executionCliPath,
  expectedCliSha256,
  expectedCliSizeBytes = null,
}) {
  const errors = [];
  let executionSha256 = null;
  let originalSha256 = null;
  let executionMatches = false;
  let originalMatches = false;

  if (!executionCliPath || !existsSync(executionCliPath)) {
    errors.push(`mid_run_cli_replacement: execution CLI binary missing (${executionCliPath})`);
  } else {
    executionSha256 = sha256File(executionCliPath);
    const execSize = statSync(executionCliPath).size;
    executionMatches =
      executionSha256 === expectedCliSha256 &&
      (expectedCliSizeBytes === null || execSize === expectedCliSizeBytes);
    if (!executionMatches) {
      errors.push(
        `mid_run_cli_replacement: execution CLI binary (${executionCliPath}) changed mid-run — expected ${expectedCliSha256} (${expectedCliSizeBytes}B), got ${executionSha256} (${execSize}B)`
      );
    }
  }

  if (originalCliPath) {
    if (!existsSync(originalCliPath)) {
      errors.push(`mid_run_cli_replacement: original --cli binary disappeared mid-run (${originalCliPath})`);
    } else {
      originalSha256 = sha256File(originalCliPath);
      const origSize = statSync(originalCliPath).size;
      originalMatches =
        originalSha256 === expectedCliSha256 &&
        (expectedCliSizeBytes === null || origSize === expectedCliSizeBytes);
      if (!originalMatches) {
        const shielded = executionCliPath !== originalCliPath && executionMatches;
        errors.push(
          `mid_run_cli_replacement: original --cli binary (${originalCliPath}) was replaced mid-run — expected ${expectedCliSha256}, got ${originalSha256}` +
            (shielded ? ' (immutable execution snapshot shielded executed commands, failing closed to prevent mixed provenance)' : '')
        );
      }
    }
  } else {
    originalMatches = executionMatches;
    originalSha256 = executionSha256;
  }

  return {
    ok: errors.length === 0,
    executionMatches,
    originalMatches,
    executionSha256,
    originalSha256,
    errors,
  };
}
