/**
 * Disposable workspace copying, source immutability hashing, CLI artifact-binding
 * verification, and cache-policy environment setup (NEVER clears shared caches).
 */

import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import {
  cpSync,
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  rmSync,
  statSync,
} from 'node:fs';
import { join, relative, resolve } from 'node:path';
import { assertBoundedJobs, assertDiskBackedPath } from './resources.mjs';
import { CACHE_POLICIES, EVIDENCE_CLASSES } from './schema.mjs';

const EXCLUDED_DIRS = new Set(['.git', '.lake', '.lakeport', 'dist', 'node_modules']);

export function sha256File(filePath) {
  const hash = createHash('sha256');
  hash.update(readFileSync(filePath));
  return hash.digest('hex');
}

export function hashSourceTree(rootDir) {
  const absRoot = resolve(rootDir);
  if (!existsSync(absRoot)) {
    throw new Error(`Project directory does not exist: ${absRoot}`);
  }
  const files = [];
  const walk = (dir) => {
    const entries = readdirSync(dir, { withFileTypes: true }).sort((a, b) =>
      a.name < b.name ? -1 : a.name > b.name ? 1 : 0
    );
    for (const ent of entries) {
      if (EXCLUDED_DIRS.has(ent.name)) continue;
      if (ent.isSymbolicLink()) continue;
      const full = join(dir, ent.name);
      if (ent.isDirectory()) walk(full);
      else if (ent.isFile()) files.push(full);
    }
  };
  walk(absRoot);

  const master = createHash('sha256');
  for (const f of files) {
    const rel = relative(absRoot, f).split('\\').join('/');
    const fHash = sha256File(f);
    master.update(`${rel}\0${fHash}\n`);
  }
  return {
    fileCount: files.length,
    treeSha256: master.digest('hex'),
  };
}

/**
 * Copies the source project into a disposable directory under the disk-backed
 * task directory, excluding build outputs/caches so the user project is NEVER edited.
 */
export function createDisposableProjectCopy({ projectDir, taskDir, label }) {
  const safeTaskDir = assertDiskBackedPath(taskDir, 'taskDir');
  const srcAbs = resolve(projectDir);
  const dstDir = join(safeTaskDir, 'disposable-apps', label);
  if (existsSync(dstDir)) {
    rmSync(dstDir, { recursive: true, force: true });
  }
  mkdirSync(dstDir, { recursive: true });

  cpSync(srcAbs, dstDir, {
    recursive: true,
    filter: (src) => {
      if (src === srcAbs) return true;
      const rel = relative(srcAbs, src);
      const top = rel.split(/[\\/]/)[0];
      return !EXCLUDED_DIRS.has(top);
    },
  });
  return dstDir;
}

/**
 * Inspects and validates the explicit `--cli PATH` binary, its SHA-256, version,
 * and source-SHA binding. Refuses to treat an unbound or mismatched CLI binary
 * as a valid current-source Lakeport measurement.
 */
export function verifyCliBinding({
  cliPath,
  sourceSha,
  cliSourceSha = null,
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

  if (!isFixtureCli) {
    if (!cliSourceSha) {
      throw new Error(
        `Refusing unbound Lakeport CLI '${absCli}': pass --cli-source-sha matching --source-sha (${sourceSha}) so retained/old CLI binaries are never misattributed to current source`
      );
    }
    if (cliSourceSha.trim() !== sourceSha.trim()) {
      throw new Error(
        `CLI source binding mismatch: --cli-source-sha (${cliSourceSha}) != --source-sha (${sourceSha}). Do not treat an older CLI/Wasm build as a benchmark of current changed source.`
      );
    }
  }

  return {
    cliPath: absCli,
    cliSha256,
    cliSizeBytes: st.size,
    cliMtimeIso: st.mtime.toISOString(),
    versionOutput,
    sourceSha: sourceSha.trim(),
    cliSourceSha: (cliSourceSha || sourceSha).trim(),
    evidenceClass: isFixtureCli
      ? EVIDENCE_CLASSES.PROTOCOL_FIXTURE
      : EVIDENCE_CLASSES.LAKEPORT_MEASURED,
    isLakeportTiming: !isFixtureCli,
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

/**
 * Builds child process environment for a given cache policy.
 * Guarantees:
 * - TMPDIR is disk-backed under taskDir/tmp (never /dev/shm).
 * - Compiler jobs capped via LAKEPORT_LEAN_JOBS and LAKEPORT_JOBS <= maxJobs (<= 4).
 * - Shared caches are NEVER deleted or mutated when cold isolation is requested;
 *   cold-all-isolated instead disables shared cache lookups and redirects
 *   LAKEPORT_RUNTIME_CACHE_DIR / LAKEPORT_TASK_DIR to disposable subdirs.
 */
export function buildChildEnv({
  cachePolicy,
  taskDir,
  maxJobs,
  runLabel,
  extraEnv = {},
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

  const env = {
    ...process.env,
    TMPDIR: tmpDir,
    TEMP: tmpDir,
    TMP: tmpDir,
    LAKEPORT_LEAN_JOBS: String(boundedJobs),
    LAKEPORT_JOBS: String(boundedJobs),
    ...extraEnv,
  };

  if (policy.disablesSharedCaches) {
    env.LAKEPORT_NO_SHARED_LEAN_CACHE = '1';
    env.LAKEPORT_NO_SHARED_OBJ_CACHE = '1';
  }
  if (policy.usesIsolatedRuntimeCache) {
    const isoRuntime = join(safeTaskDir, 'isolated-caches', runLabel, 'runtime-cache');
    const isoTask = join(safeTaskDir, 'isolated-caches', runLabel, 'cli-task');
    mkdirSync(isoRuntime, { recursive: true });
    mkdirSync(isoTask, { recursive: true });
    env.LAKEPORT_RUNTIME_CACHE_DIR = isoRuntime;
    env.LAKEPORT_TASK_DIR = isoTask;
  }

  return env;
}
