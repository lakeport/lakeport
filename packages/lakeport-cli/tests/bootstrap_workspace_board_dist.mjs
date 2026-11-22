#!/usr/bin/env node
/**
 * Durable, reproducible bootstrap & verifier for the real compiled Lean Wasm
 * `examples/workspace-board` dist used by `ssg_svg_release.test.mjs` and
 * `wasm_startup_browser.test.mjs`.
 *
 * Design guarantees:
 * - Stages `examples/workspace-board` + `examples/ui-kit` into an isolated
 *   disk-backed scratch workspace (NEVER mutates `examples/` in the git tree,
 *   NEVER uses `/dev/shm`, NEVER writes into read-only upstream closure/cache).
 * - Copies `em-cache` into the scratch workspace and writes a coherent private
 *   `toolchain.json` pinning the explicit closure archive SHA-256.
 * - Executes sequentially (`LAKEPORT_BUILD_JOBS=1`, `LEAN_NUM_THREADS=1`,
 *   `EMCC_CORES=1`) and verifies host `MemAvailable >= 16 GiB` before building.
 * - Fails closed if the real CLI, closure archive, or resulting compiled Lean
 *   Wasm outputs (`index.html`, `bundle.css`, `wasm/app_lp2.js`,
 *   `wasm/app_lp2.wasm`, `runtime/dom-renderer.mjs`, `runtime/boot.mjs`) are
 *   missing or fail digest/magic checks.
 * - Emits `bootstrap-receipt.json` recording separate component input digests
 *   (CLI binary vs checkout C runtime vs web-runtime JS vs 177-module closure).
 */
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import {
  cpSync,
  existsSync,
  mkdirSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const DEFAULT_REPO = resolve(HERE, '../../..');
const WASM_MAGIC = Buffer.from([0x00, 0x61, 0x73, 0x6d]);

export function sha256File(filePath) {
  return createHash('sha256').update(readFileSync(filePath)).digest('hex');
}

export function assertDiskBackedPath(label, dirPath) {
  const resolved = resolve(dirPath);
  if (resolved === '/dev/shm' || resolved.startsWith('/dev/shm/')) {
    throw new Error(`${label} must be disk-backed, never /dev/shm: ${resolved}`);
  }
  return resolved;
}

export function readMemAvailableGiB() {
  if (!existsSync('/proc/meminfo')) return null;
  const text = readFileSync('/proc/meminfo', 'utf8');
  const m = /^MemAvailable:\s+(\d+)\s+kB$/m.exec(text);
  if (!m) return null;
  return Number(m[1]) / (1024 * 1024);
}

export function validateRealDist(distDir, { expectSpa = true, repoDir = DEFAULT_REPO } = {}) {
  const required = [
    'index.html',
    'bundle.css',
    'wasm/app_lp2.js',
    'wasm/app_lp2.wasm',
    'runtime/boot.mjs',
    'runtime/dom-renderer.mjs',
  ];
  const missing = required.filter((rel) => !existsSync(join(distDir, rel)));
  if (missing.length > 0) {
    throw new Error(`Incomplete real workspace-board dist at ${distDir}; missing: ${missing.join(', ')}`);
  }
  const wasmPath = join(distDir, 'wasm/app_lp2.wasm');
  const wasmBuf = readFileSync(wasmPath);
  if (wasmBuf.length < 65536 || !wasmBuf.subarray(0, 4).equals(WASM_MAGIC)) {
    throw new Error(`Invalid or stub app_lp2.wasm at ${wasmPath} (${wasmBuf.length} bytes; expected compiled Lean Wasm >= 64 KiB)`);
  }
  const html = readFileSync(join(distDir, 'index.html'), 'utf8');
  if (!html.includes('id="lakeport-config"')) {
    throw new Error(`index.html at ${distDir} is missing #lakeport-config`);
  }
  if (expectSpa && html.includes('data-lp-ssg-route')) {
    throw new Error(`index.html at ${distDir} is pre-rendered SSG rather than a pristine SPA shell`);
  }
  const bundledRenderer = sha256File(join(distDir, 'runtime/dom-renderer.mjs'));
  const repoRendererPath = join(repoDir, 'packages/lakeport-cli/web-runtime/dom-renderer.mjs');
  const repoRenderer = existsSync(repoRendererPath) ? sha256File(repoRendererPath) : null;
  const bundledBoot = sha256File(join(distDir, 'runtime/boot.mjs'));
  const repoBootPath = join(repoDir, 'packages/lakeport-cli/web-runtime/boot.mjs');
  const repoBoot = existsSync(repoBootPath) ? sha256File(repoBootPath) : null;

  return {
    distDir: resolve(distDir),
    wasmBytes: wasmBuf.length,
    wasmSha256: sha256File(wasmPath),
    glueSha256: sha256File(join(distDir, 'wasm/app_lp2.js')),
    cssSha256: sha256File(join(distDir, 'bundle.css')),
    indexSha256: sha256File(join(distDir, 'index.html')),
    domRendererSha256: bundledRenderer,
    domRendererMatchesRepo: repoRenderer !== null && bundledRenderer === repoRenderer,
    bootSha256: bundledBoot,
    bootMatchesRepo: repoBoot !== null && bundledBoot === repoBoot,
  };
}

function discoverBaseToolchain(repoDir) {
  const candidates = [
    process.env.LAKEPORT_BASE_TOOLCHAIN_CONFIG,
    join(repoDir, '.lakeport/toolchain.json'),
  ].filter(Boolean);
  for (const c of candidates) {
    if (existsSync(c)) return resolve(c);
  }
  const gitRes = spawnSync('git', ['-C', repoDir, 'rev-parse', '--git-common-dir'], { encoding: 'utf8' });
  if (gitRes.status === 0) {
    const raw = gitRes.stdout.trim();
    if (raw) {
      const common = raw.startsWith('/') ? raw : resolve(repoDir, raw);
      const mainCfg = join(dirname(common), '.lakeport/toolchain.json');
      if (existsSync(mainCfg)) return mainCfg;
    }
  }
  return null;
}

export function bootstrapWorkspaceBoardDist(opts = {}) {
  const repoDir = resolve(opts.repoDir ?? DEFAULT_REPO);
  const taskDir = assertDiskBackedPath(
    'taskDir',
    opts.taskDir ?? process.env.LAKEPORT_BOOTSTRAP_TASK_DIR ?? join(process.env.XDG_CACHE_HOME || join(process.env.HOME || '.', '.cache'), 'lakeport/tasks/workspace-board-bootstrap'),
  );
  const outDir = assertDiskBackedPath(
    'outDir',
    opts.outDir ?? process.env.LAKEPORT_SSG_REAL_DIST ?? join(taskDir, 'dist/web'),
  );
  const mode = opts.mode ?? 'spa';
  if (mode !== 'spa' && mode !== 'ssg') {
    throw new Error(`Invalid --mode ${mode}; expected 'spa' or 'ssg'`);
  }

  if (opts.checkOnly) {
    const validation = validateRealDist(outDir, { expectSpa: mode === 'spa', repoDir });
    const receiptPath = join(dirname(outDir), 'bootstrap-receipt.json');
    const receipt = existsSync(receiptPath) ? JSON.parse(readFileSync(receiptPath, 'utf8')) : null;
    if (receipt && receipt.outputs?.wasmSha256 && receipt.outputs.wasmSha256 !== validation.wasmSha256) {
      throw new Error(`bootstrap-receipt.json wasmSha256 mismatch (${receipt.outputs.wasmSha256} != ${validation.wasmSha256})`);
    }
    return { checked: true, validation, receiptPath: receipt ? receiptPath : null };
  }

  const cliBin = opts.cliBin ?? process.env.LAKEPORT_CLI_BIN ?? join(repoDir, 'packages/lakeport-cli/bin/lakeport');
  if (!existsSync(cliBin)) {
    throw new Error(`Real lakeport CLI binary not found at ${cliBin}; pass --cli-bin or set LAKEPORT_CLI_BIN`);
  }
  const closureDir = opts.closureDir ?? process.env.LAKEPORT_CLOSURE_DIR;
  if (!closureDir || !existsSync(closureDir)) {
    throw new Error(`Real 177-module closure directory not found (${closureDir ?? 'unset'}); pass --closure-dir or set LAKEPORT_CLOSURE_DIR`);
  }
  const closureArchive = join(closureDir, 'archives/libComponentEntry2Closure.a');
  const closureOleans = join(closureDir, 'lib');
  if (!existsSync(closureArchive) || !existsSync(closureOleans)) {
    throw new Error(`Incomplete closure directory at ${closureDir}: missing archives/libComponentEntry2Closure.a or lib/`);
  }
  const baseToolchainPath = opts.baseToolchain ?? discoverBaseToolchain(repoDir);
  if (!baseToolchainPath || !existsSync(baseToolchainPath)) {
    throw new Error('Could not locate base toolchain.json; pass --base-toolchain or set LAKEPORT_BASE_TOOLCHAIN_CONFIG');
  }

  if (!opts.skipMemCheck) {
    const availGiB = readMemAvailableGiB();
    if (availGiB !== null && availGiB < 16) {
      throw new Error(`Refusing compile/link: MemAvailable=${availGiB.toFixed(2)} GiB is below 16 GiB safety floor`);
    }
  }

  const tmpDir = join(taskDir, 'tmp');
  const cliTaskDir = join(taskDir, 'cli-task');
  const stageDir = join(taskDir, 'src-stage');
  const emCacheDir = join(taskDir, 'em-cache');
  const toolchainPath = join(taskDir, 'toolchain.json');
  mkdirSync(tmpDir, { recursive: true });
  mkdirSync(cliTaskDir, { recursive: true });

  // Stage clean copies of workspace-board + sibling ui-kit (never touch repo examples/).
  rmSync(stageDir, { recursive: true, force: true });
  mkdirSync(stageDir, { recursive: true });
  cpSync(join(repoDir, 'examples/workspace-board'), join(stageDir, 'workspace-board'), {
    recursive: true,
    filter: (src) => !src.endsWith('/dist') && !src.endsWith('/.lakeport'),
  });
  cpSync(join(repoDir, 'examples/ui-kit'), join(stageDir, 'ui-kit'), {
    recursive: true,
    filter: (src) => !src.endsWith('/dist') && !src.endsWith('/.lakeport'),
  });

  // Copy em-cache once into own scratch (never mutate upstream closure em-cache).
  const baseCfg = JSON.parse(readFileSync(baseToolchainPath, 'utf8'));
  const upstreamEmCache = existsSync(join(closureDir, 'em-cache'))
    ? join(closureDir, 'em-cache')
    : baseCfg.emCacheSource;
  if (!existsSync(emCacheDir)) {
    if (upstreamEmCache && existsSync(upstreamEmCache)) {
      cpSync(upstreamEmCache, emCacheDir, { recursive: true });
    } else {
      mkdirSync(emCacheDir, { recursive: true });
    }
  }

  // Write private coherent toolchain.json pinning our verified closure archive digest.
  const closureArchiveSha = sha256File(closureArchive);
  const linuxArchive = join(closureDir, 'archives/libComponentEntry2Closure_linux.a');
  const shaMap = { ...(baseCfg.sha256 ?? {}), [closureArchive]: closureArchiveSha };
  if (existsSync(linuxArchive)) {
    shaMap[linuxArchive] = sha256File(linuxArchive);
  }
  const stagedCfg = {
    ...baseCfg,
    s3TaskCache: resolve(closureDir),
    closureReleaseDir: resolve(closureDir),
    oleanBaseSource: resolve(closureOleans),
    closureArchive: resolve(closureArchive),
    emCacheSource: resolve(emCacheDir),
    sha256: shaMap,
  };
  writeFileSync(toolchainPath, JSON.stringify(stagedCfg, null, 2) + '\n');

  const projectDir = join(stageDir, 'workspace-board');
  const args = ['build', 'web', projectDir, mode === 'spa' ? '--spa' : '--ssg'];
  const env = {
    ...process.env,
    LAKEPORT_REPO: repoDir,
    LAKEPORT_CLI_DIR: join(repoDir, 'packages/lakeport-cli'),
    LAKEPORT_TOOLCHAIN_CONFIG: toolchainPath,
    LAKEPORT_TASK_DIR: cliTaskDir,
    TMPDIR: tmpDir,
    EM_CACHE: emCacheDir,
    LAKEPORT_BUILD_JOBS: '1',
    LEAN_NUM_THREADS: '1',
    EMCC_CORES: '1',
  };

  const t0 = Date.now();
  const build = spawnSync(cliBin, args, { cwd: repoDir, env, encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 });
  const elapsedMs = Date.now() - t0;
  if (build.status !== 0) {
    throw new Error(
      `lakeport build web failed (exit ${build.status}) after ${elapsedMs}ms\nSTDOUT:\n${build.stdout}\nSTDERR:\n${build.stderr}`,
    );
  }

  const builtWebDir = join(projectDir, 'dist/web');
  rmSync(outDir, { recursive: true, force: true });
  mkdirSync(dirname(outDir), { recursive: true });
  cpSync(builtWebDir, outDir, { recursive: true });

  const validation = validateRealDist(outDir, { expectSpa: mode === 'spa', repoDir });
  if (!validation.domRendererMatchesRepo || !validation.bootMatchesRepo) {
    throw new Error(
      `Bundled web-runtime mismatch: domRendererMatchesRepo=${validation.domRendererMatchesRepo}, bootMatchesRepo=${validation.bootMatchesRepo}`,
    );
  }

  const gitHead = spawnSync('git', ['-C', repoDir, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).stdout.trim();
  const closureReceiptPath = join(closureDir, 'receipt.json');
  const receipt = {
    schema: 'lakeport.workspace-board-bootstrap-receipt/1',
    builtAt: new Date().toISOString(),
    elapsedMs,
    mode,
    repoDir,
    repoHead: gitHead,
    components: {
      cliBinary: {
        path: resolve(cliBin),
        sha256: sha256File(cliBin),
      },
      closure: {
        dir: resolve(closureDir),
        archiveSha256: closureArchiveSha,
        receiptSha256: existsSync(closureReceiptPath) ? sha256File(closureReceiptPath) : null,
      },
      runtimeC: {
        lakeport_runtime_c: sha256File(join(repoDir, 'packages/lakeport-web/host/lakeport_runtime.c')),
        web_host_c: sha256File(join(repoDir, 'packages/lakeport-host/native/web_host.c')),
        web_projection_c: sha256File(join(repoDir, 'packages/lakeport-host/native/web_projection.c')),
        lp2_wire_native_c: sha256File(join(repoDir, 'packages/lakeport-desktop/linux/lp2_wire_native.c')),
      },
      webRuntimeJs: {
        dom_renderer_mjs: sha256File(join(repoDir, 'packages/lakeport-cli/web-runtime/dom-renderer.mjs')),
        boot_mjs: sha256File(join(repoDir, 'packages/lakeport-cli/web-runtime/boot.mjs')),
        ssg_prerender_mjs: sha256File(join(repoDir, 'packages/lakeport-cli/web-runtime/ssg-prerender.mjs')),
      },
    },
    outputs: validation,
  };
  const receiptPath = join(dirname(outDir), 'bootstrap-receipt.json');
  writeFileSync(receiptPath, JSON.stringify(receipt, null, 2) + '\n');
  return { checked: false, validation, receiptPath, receipt };
}

function parseCliArgs(argv) {
  const opts = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--out-dir') opts.outDir = argv[++i];
    else if (a === '--task-dir') opts.taskDir = argv[++i];
    else if (a === '--cli-bin') opts.cliBin = argv[++i];
    else if (a === '--closure-dir') opts.closureDir = argv[++i];
    else if (a === '--base-toolchain') opts.baseToolchain = argv[++i];
    else if (a === '--repo-dir') opts.repoDir = argv[++i];
    else if (a === '--mode') opts.mode = argv[++i];
    else if (a === '--check-only') opts.checkOnly = true;
    else if (a === '--skip-mem-check') opts.skipMemCheck = true;
    else throw new Error(`Unknown argument: ${a}`);
  }
  return opts;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    const result = bootstrapWorkspaceBoardDist(parseCliArgs(process.argv.slice(2)));
    process.stdout.write(JSON.stringify(result, null, 2) + '\n');
  } catch (err) {
    process.stderr.write(`bootstrap_workspace_board_dist failed: ${err?.message ?? err}\n`);
    process.exit(1);
  }
}
