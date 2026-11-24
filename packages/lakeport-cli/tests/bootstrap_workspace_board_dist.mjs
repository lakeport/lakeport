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
 *   `EMCC_CORES=1`) and verifies host `MemAvailable >= 16 GiB` and cgroup v2
 *   headroom `>= 16 GiB` before building.
 * - Fails closed if the real CLI, closure archive, manifests, receipt, or
 *   resulting compiled Lean Wasm outputs (`index.html`, `bundle.css`,
 *   `wasm/app_lp2.js`, `wasm/app_lp2.wasm`, `runtime/*.mjs`) are missing or
 *   fail digest/magic checks.
 * - Emits `bootstrap-receipt.json` recording separate component input digests
 *   (CLI binary vs checkout C runtime vs web-runtime JS vs closure archive).
 */
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import {
  cpSync,
  existsSync,
  lstatSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const DEFAULT_REPO = resolve(HERE, '../../..');
const WASM_MAGIC = Buffer.from([0x00, 0x61, 0x73, 0x6d]);

export function sha256File(filePath) {
  return createHash('sha256').update(readFileSync(filePath)).digest('hex');
}

function sourceTree(dir, prefix = '') {
  if (!lstatSync(dir).isDirectory() || lstatSync(dir).isSymbolicLink()) {
    throw new Error(`Expected a regular source directory: ${dir}`);
  }
  const rows = [];
  const entries = readdirSync(dir, { withFileTypes: true })
    .sort((a, b) => a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
  for (const entry of entries) {
    if (entry.name === 'dist' || entry.name === '.lakeport') continue;
    const path = join(dir, entry.name);
    const rel = `${prefix}${entry.name}`;
    if (entry.isDirectory()) {
      rows.push([rel, 'directory'], ...sourceTree(path, `${rel}/`));
    } else if (entry.isFile()) {
      rows.push([rel, sha256File(path)]);
    } else {
      throw new Error(`Unsupported source entry: ${path}`);
    }
  }
  return rows;
}

/** Reuse generated caches only after exact source parity; the CLI still builds. */
export function stageWorkspaceSources(repoDir, stageDir, reuseStage = false) {
  const names = ['workspace-board', 'ui-kit'];
  const expected = Object.fromEntries(names.map((name) => [
    name, sourceTree(join(repoDir, 'examples', name)),
  ]));
  if (!reuseStage) {
    rmSync(stageDir, { recursive: true, force: true });
    mkdirSync(stageDir, { recursive: true });
    for (const name of names) {
      cpSync(join(repoDir, 'examples', name), join(stageDir, name), {
        recursive: true,
        filter: (src) => !src.endsWith('/dist') && !src.endsWith('/.lakeport'),
      });
    }
  }
  for (const name of names) {
    if (JSON.stringify(sourceTree(join(stageDir, name))) !== JSON.stringify(expected[name]) ||
        JSON.stringify(sourceTree(join(repoDir, 'examples', name))) !== JSON.stringify(expected[name])) {
      throw new Error(`Stage source drift: ${name}; refusing cache reuse`);
    }
  }
  return { reused: reuseStage, sourceTrees: expected };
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

export function readCgroupHeadroomGiB() {
  const dirs = [];
  if (existsSync('/proc/self/cgroup')) {
    try {
      const lines = readFileSync('/proc/self/cgroup', 'utf8').trim().split('\n');
      const v2 = lines.find((l) => l.startsWith('0::'));
      if (v2) {
        let rel = v2.slice(3).replace(/^\/+/, '');
        while (true) {
          dirs.push(rel ? join('/sys/fs/cgroup', rel) : '/sys/fs/cgroup');
          if (!rel) break;
          const idx = rel.lastIndexOf('/');
          rel = idx === -1 ? '' : rel.slice(0, idx);
        }
      }
    } catch {
      // fall through to root cgroup check
    }
  }
  if (dirs.length === 0) dirs.push('/sys/fs/cgroup');

  let minHeadroomBytes = null;
  for (const dir of dirs) {
    const maxPath = join(dir, 'memory.max');
    const curPath = join(dir, 'memory.current');
    if (!existsSync(maxPath) || !existsSync(curPath)) continue;
    const rawMax = readFileSync(maxPath, 'utf8').trim();
    if (rawMax === 'max') continue;
    const maxBytes = Number(rawMax);
    const curBytes = Number(readFileSync(curPath, 'utf8').trim());
    if (!Number.isFinite(maxBytes) || !Number.isFinite(curBytes)) continue;
    const headroom = Math.max(0, maxBytes - curBytes);
    if (minHeadroomBytes === null || headroom < minHeadroomBytes) {
      minHeadroomBytes = headroom;
    }
  }
  return minHeadroomBytes === null ? null : minHeadroomBytes / (1024 * 1024 * 1024);
}

function manifestAssetPath(distDir, reference) {
  if (typeof reference !== 'string' || !reference || reference.startsWith('//') ||
      /[\\\0?#:%]/.test(reference)) {
    throw new Error(`Invalid hydration asset path: ${reference}`);
  }
  const relative = reference.startsWith('/') ? reference.slice(1) : reference;
  if (relative.split('/').some((part) => !part || part === '.' || part === '..')) {
    throw new Error(`Invalid hydration asset path: ${reference}`);
  }
  const path = join(distDir, relative);
  const root = realpathSync(distDir);
  if (!existsSync(path) || !lstatSync(path).isFile() ||
      !realpathSync(path).startsWith(root + sep)) {
    throw new Error(`Missing or escaped hydration asset: ${reference}`);
  }
  return path;
}

function validateWasmChunk(distDir, chunk) {
  const path = manifestAssetPath(distDir, chunk.wasm);
  const bytes = readFileSync(path);
  if (bytes.length < 8 || !bytes.subarray(0, 8).equals(Buffer.from([0, 97, 115, 109, 1, 0, 0, 0]))) {
    throw new Error(`Invalid hydration Wasm chunk: ${chunk.wasm}`);
  }
  const digest = sha256File(path);
  if (typeof chunk.wasm_sha256 !== 'string' || !/^[0-9a-f]{64}$/.test(chunk.wasm_sha256) ||
      chunk.wasm_sha256 !== digest) {
    throw new Error(`hydration-manifest.json wasm_sha256 mismatch for ${chunk.wasm}`);
  }
  if (!Number.isSafeInteger(chunk.wasm_raw_bytes) || chunk.wasm_raw_bytes !== bytes.length) {
    throw new Error(`hydration-manifest.json wasm_raw_bytes mismatch for ${chunk.wasm}`);
  }
  const result = { id: chunk.id, wasm: chunk.wasm, sha256: digest, bytes: bytes.length };
  if (chunk.placeholder_map !== undefined || chunk.placeholder_map_sha256 !== undefined) {
    const map = manifestAssetPath(distDir, chunk.placeholder_map);
    const mapSha256 = sha256File(map);
    if (chunk.placeholder_map_sha256 !== mapSha256) {
      throw new Error(`hydration-manifest.json placeholder map digest mismatch for ${chunk.placeholder_map}`);
    }
    result.placeholderMap = { path: chunk.placeholder_map, sha256: mapSha256 };
  }
  return result;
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
  const gluePath = join(distDir, 'wasm/app_lp2.js');
  const glueBuf = readFileSync(gluePath);
  const html = readFileSync(join(distDir, 'index.html'), 'utf8');
  if (!html.includes('id="lakeport-config"')) {
    throw new Error(`index.html at ${distDir} is missing #lakeport-config`);
  }
  if (expectSpa && html.includes('data-lp-ssg-route')) {
    throw new Error(`index.html at ${distDir} is pre-rendered SSG rather than a pristine SPA shell`);
  }

  const wasmSha256 = sha256File(wasmPath);
  const glueSha256 = sha256File(gluePath);
  const cssSha256 = sha256File(join(distDir, 'bundle.css'));
  const indexSha256 = sha256File(join(distDir, 'index.html'));

  // Verify hydration-manifest.json digests against actual bytes on disk when present.
  const hydrationManifestPath = join(distDir, 'hydration-manifest.json');
  let hydrationManifestChecked = false;
  const hydrationChunks = [];
  if (existsSync(hydrationManifestPath)) {
    const hm = JSON.parse(readFileSync(hydrationManifestPath, 'utf8'));
    if (expectSpa && hm.web_mode && hm.web_mode !== 'spa') {
      throw new Error(`hydration-manifest.json web_mode mismatch (${hm.web_mode} != spa)`);
    }
    const core = hm.core_chunk;
    if (!core || typeof core !== 'object') {
      throw new Error(`hydration-manifest.json at ${hydrationManifestPath} is missing core_chunk`);
    }
    hydrationChunks.push(validateWasmChunk(distDir, { ...core, id: 'core', wasm: core.wasm ?? '/wasm/app_lp2.wasm' }));
    if (core.monolithic_fallback_wasm !== undefined || core.monolithic_fallback_sha256 !== undefined) {
      if (manifestAssetPath(distDir, core.monolithic_fallback_wasm) !== wasmPath ||
          core.monolithic_fallback_sha256 !== wasmSha256) {
        throw new Error('hydration-manifest.json monolithic fallback mismatch');
      }
    }
    if (hm.splitting_mode === 'wasm-split-deferred' &&
        (!core.wasm || !core.monolithic_fallback_wasm || !Array.isArray(hm.deferred_chunks) || !hm.deferred_chunks.length)) {
      throw new Error('Incomplete split hydration manifest');
    }
    if (hm.deferred_chunks !== undefined && !Array.isArray(hm.deferred_chunks)) {
      throw new Error('Invalid deferred hydration chunks');
    }
    const chunkIds = new Set(['core']);
    for (const chunk of hm.deferred_chunks ?? []) {
      if (!chunk || typeof chunk.id !== 'string' || !chunk.id || chunkIds.has(chunk.id)) {
        throw new Error('Invalid or duplicate hydration chunk ID');
      }
      chunkIds.add(chunk.id);
      hydrationChunks.push(validateWasmChunk(distDir, chunk));
    }
    for (const route of hm.routes ?? []) {
      for (const id of route.chunks ?? []) {
        if (!chunkIds.has(id)) throw new Error(`Unknown hydration chunk: ${id}`);
      }
    }
    const coreGlue = readFileSync(manifestAssetPath(distDir, core.js ?? '/wasm/app_lp2.js'));
    const coreGlueSha256 = createHash('sha256').update(coreGlue).digest('hex');
    if (core.js_sha256 && core.js_sha256 !== coreGlueSha256) {
      throw new Error(`hydration-manifest.json js_sha256 mismatch (${core.js_sha256} != ${coreGlueSha256})`);
    }
    if (typeof core.js_raw_bytes === 'number' && core.js_raw_bytes !== coreGlue.length) {
      throw new Error(`hydration-manifest.json js_raw_bytes mismatch (${core.js_raw_bytes} != ${coreGlue.length})`);
    }
    hydrationChunks[0].js = { path: core.js ?? '/wasm/app_lp2.js', sha256: coreGlueSha256, bytes: coreGlue.length };
    hydrationManifestChecked = true;
  }

  // Verify asset-manifest.json declared font/asset files against actual disk bytes when present.
  const assetManifestPath = join(distDir, 'asset-manifest.json');
  let assetManifestChecked = false;
  if (existsSync(assetManifestPath)) {
    const am = JSON.parse(readFileSync(assetManifestPath, 'utf8'));
    for (const font of am.fonts ?? []) {
      if (!font?.file) continue;
      const fp = join(distDir, font.file);
      if (!existsSync(fp)) {
        throw new Error(`asset-manifest.json font file missing: ${font.file}`);
      }
      const fBuf = readFileSync(fp);
      if (typeof font.bytes === 'number' && fBuf.length !== font.bytes) {
        throw new Error(`asset-manifest.json font bytes mismatch for ${font.file} (${font.bytes} != ${fBuf.length})`);
      }
      if (font.sha256) {
        const fSha = sha256File(fp);
        if (fSha !== font.sha256) {
          throw new Error(`asset-manifest.json font sha256 mismatch for ${font.file} (${font.sha256} != ${fSha})`);
        }
      }
    }
    assetManifestChecked = true;
  }

  const runtimeDir = join(distDir, 'runtime');
  const repoWebRuntimeDir = join(repoDir, 'packages/lakeport-cli/web-runtime');
  const runtimeFiles = {};
  const driftedRuntimeFiles = [];
  for (const name of readdirSync(runtimeDir).filter((f) => f.endsWith('.mjs')).sort()) {
    const distSha = sha256File(join(runtimeDir, name));
    const repoFile = join(repoWebRuntimeDir, name);
    const repoSha = existsSync(repoFile) ? sha256File(repoFile) : null;
    const matchesRepo = repoSha !== null && distSha === repoSha;
    runtimeFiles[name] = { sha256: distSha, matchesRepo };
    if (!matchesRepo) driftedRuntimeFiles.push(name);
  }

  const bundledRenderer = runtimeFiles['dom-renderer.mjs'].sha256;
  const bundledBoot = runtimeFiles['boot.mjs'].sha256;

  return {
    distDir: resolve(distDir),
    wasmBytes: wasmBuf.length,
    glueBytes: glueBuf.length,
    wasmSha256,
    glueSha256,
    cssSha256,
    indexSha256,
    domRendererSha256: bundledRenderer,
    domRendererMatchesRepo: runtimeFiles['dom-renderer.mjs'].matchesRepo,
    bootSha256: bundledBoot,
    bootMatchesRepo: runtimeFiles['boot.mjs'].matchesRepo,
    runtimeFiles,
    driftedRuntimeFiles,
    allRuntimeJsMatchesRepo: driftedRuntimeFiles.length === 0,
    hydrationManifestChecked,
    hydrationChunks,
    assetManifestChecked,
  };
}

function verifyReceiptAgainstDist(receipt, validation, repoDir) {
  const outputs = receipt?.outputs;
  if (!outputs || typeof outputs !== 'object') {
    throw new Error('bootstrap-receipt.json is missing outputs object');
  }
  if (outputs.hydrationChunks !== undefined &&
      JSON.stringify(outputs.hydrationChunks) !== JSON.stringify(validation.hydrationChunks)) {
    throw new Error('bootstrap-receipt.json outputs.hydrationChunks mismatch');
  }
  const outputChecks = [
    ['wasmSha256', outputs.wasmSha256, validation.wasmSha256],
    ['wasmBytes', outputs.wasmBytes, validation.wasmBytes],
    ['glueSha256', outputs.glueSha256, validation.glueSha256],
    ['cssSha256', outputs.cssSha256, validation.cssSha256],
    ['indexSha256', outputs.indexSha256, validation.indexSha256],
    ['domRendererSha256', outputs.domRendererSha256, validation.domRendererSha256],
    ['bootSha256', outputs.bootSha256, validation.bootSha256],
  ];
  for (const [field, expected, actual] of outputChecks) {
    if (expected !== undefined && expected !== null && expected !== actual) {
      throw new Error(`bootstrap-receipt.json outputs.${field} mismatch (${expected} != ${actual})`);
    }
  }
  const compJs = receipt?.components?.webRuntimeJs;
  if (compJs) {
    if (compJs.dom_renderer_mjs && compJs.dom_renderer_mjs !== validation.domRendererSha256) {
      throw new Error(`bootstrap-receipt.json components.webRuntimeJs.dom_renderer_mjs mismatch (${compJs.dom_renderer_mjs} != ${validation.domRendererSha256})`);
    }
    if (compJs.boot_mjs && compJs.boot_mjs !== validation.bootSha256) {
      throw new Error(`bootstrap-receipt.json components.webRuntimeJs.boot_mjs mismatch (${compJs.boot_mjs} != ${validation.bootSha256})`);
    }
  }

  // Report (non-silently) any drift between receipt component digests and current checkout files.
  const runtimeCMap = {
    lakeport_runtime_c: 'packages/lakeport-web/host/lakeport_runtime.c',
    web_host_c: 'packages/lakeport-host/native/web_host.c',
    web_projection_c: 'packages/lakeport-host/native/web_projection.c',
    lp2_wire_native_c: 'packages/lakeport-desktop/linux/lp2_wire_native.c',
  };
  const runtimeCDrift = [];
  for (const [key, rel] of Object.entries(runtimeCMap)) {
    const expected = receipt?.components?.runtimeC?.[key];
    const abs = join(repoDir, rel);
    if (expected && existsSync(abs)) {
      const actual = sha256File(abs);
      if (actual !== expected) runtimeCDrift.push({ key, rel, receiptSha256: expected, repoSha256: actual });
    }
  }
  const webRuntimeJsMap = {
    dom_renderer_mjs: 'packages/lakeport-cli/web-runtime/dom-renderer.mjs',
    boot_mjs: 'packages/lakeport-cli/web-runtime/boot.mjs',
    ssg_prerender_mjs: 'packages/lakeport-cli/web-runtime/ssg-prerender.mjs',
  };
  const webRuntimeJsDrift = [];
  for (const [key, rel] of Object.entries(webRuntimeJsMap)) {
    const expected = receipt?.components?.webRuntimeJs?.[key];
    const abs = join(repoDir, rel);
    if (expected && existsSync(abs)) {
      const actual = sha256File(abs);
      if (actual !== expected) webRuntimeJsDrift.push({ key, rel, receiptSha256: expected, repoSha256: actual });
    }
  }
  return { runtimeCDrift, webRuntimeJsDrift };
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
    const hasReceipt = existsSync(receiptPath);
    if (opts.requireReceipt && !hasReceipt) {
      throw new Error(`Missing bootstrap-receipt.json at ${receiptPath}`);
    }
    const receipt = hasReceipt ? JSON.parse(readFileSync(receiptPath, 'utf8')) : null;
    const repoDrift = receipt ? verifyReceiptAgainstDist(receipt, validation, repoDir) : { runtimeCDrift: [], webRuntimeJsDrift: [] };
    if (opts.requireRepoParity) {
      if (!validation.allRuntimeJsMatchesRepo) {
        throw new Error(`Bundled runtime JS differs from repo checkout: ${validation.driftedRuntimeFiles.join(', ')}`);
      }
      if (repoDrift.runtimeCDrift.length > 0) {
        throw new Error(`Receipt runtime C differs from repo checkout: ${repoDrift.runtimeCDrift.map((d) => d.rel).join(', ')}`);
      }
    }
    return { checked: true, validation, receiptPath: receipt ? receiptPath : null, receipt, repoDrift };
  }

  const cliBin = opts.cliBin ?? process.env.LAKEPORT_CLI_BIN ?? join(repoDir, 'packages/lakeport-cli/bin/lakeport');
  if (!existsSync(cliBin)) {
    throw new Error(`Real lakeport CLI binary not found at ${cliBin}; pass --cli-bin or set LAKEPORT_CLI_BIN`);
  }
  const closureDir = opts.closureDir ?? process.env.LAKEPORT_CLOSURE_DIR;
  if (!closureDir || !existsSync(closureDir)) {
    throw new Error(`Real closure directory not found (${closureDir ?? 'unset'}); pass --closure-dir or set LAKEPORT_CLOSURE_DIR`);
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
    const cgroupGiB = readCgroupHeadroomGiB();
    if (cgroupGiB !== null && cgroupGiB < 16) {
      throw new Error(`Refusing compile/link: cgroup headroom=${cgroupGiB.toFixed(2)} GiB is below 16 GiB safety floor`);
    }
  }

  const tmpDir = join(taskDir, 'tmp');
  const cliTaskDir = join(taskDir, 'cli-task');
  const stageDir = join(taskDir, 'src-stage');
  const emCacheDir = join(taskDir, 'em-cache');
  const toolchainPath = join(taskDir, 'toolchain.json');
  mkdirSync(tmpDir, { recursive: true });
  mkdirSync(cliTaskDir, { recursive: true });

  // An explicit reuse keeps compiler caches, never skips the actual CLI build.
  const stagedSources = stageWorkspaceSources(repoDir, stageDir, opts.reuseStage === true);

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
    LAKEPORT_JOBS: '1',
    LAKEPORT_BUILD_JOBS: '1',
    LEAN_NUM_THREADS: '1',
    EMCC_CORES: '1',
  };

  const t0 = Date.now();
  const build = spawnSync(cliBin, args, { cwd: repoDir, env, encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 });
  const elapsedMs = Date.now() - t0;
  const logsDir = join(taskDir, 'logs');
  mkdirSync(logsDir, { recursive: true });
  const buildLogPath = join(logsDir, opts.reuseStage
    ? `workspace-board-build-reused-${Date.now()}-${process.pid}.log`
    : 'workspace-board-build.log');
  writeFileSync(
    buildLogPath,
    `# cmd: ${cliBin} ${args.join(' ')}\n# exit: ${build.status}\n# elapsedMs: ${elapsedMs}\n\n## STDOUT\n${build.stdout ?? ''}\n\n## STDERR\n${build.stderr ?? ''}\n`,
  );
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
  if (!validation.allRuntimeJsMatchesRepo) {
    throw new Error(
      `Bundled web-runtime mismatch: driftedRuntimeFiles=${validation.driftedRuntimeFiles.join(', ')}`,
    );
  }

  const gitHead = spawnSync('git', ['-C', repoDir, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).stdout.trim();
  const closureReceiptPath = join(closureDir, 'receipt.json');
  const repoWebRuntimeDir = join(repoDir, 'packages/lakeport-cli/web-runtime');
  const allWebRuntimeJs = Object.fromEntries(
    readdirSync(repoWebRuntimeDir)
      .filter((f) => f.endsWith('.mjs'))
      .sort()
      .map((f) => [f, sha256File(join(repoWebRuntimeDir, f))]),
  );
  const cliBuildReceiptPath = opts.cliBuildReceipt ? resolve(opts.cliBuildReceipt) : null;
  const cliBuildReceiptSha256 = cliBuildReceiptPath && existsSync(cliBuildReceiptPath)
    ? sha256File(cliBuildReceiptPath)
    : null;
  const cliBuildManifestPath = join(projectDir, '.lakeport/build/web/build-manifest.json');
  let proofAdmissionSummary = null;
  if (existsSync(cliBuildManifestPath)) {
    try {
      const bm = JSON.parse(readFileSync(cliBuildManifestPath, 'utf8'));
      const leanMods = bm?.phases?.lean?.modules ?? {};
      const policies = [...new Set(
        Object.values(leanMods)
          .map((m) => m?.proof_admission?.policy ?? m?.proof_policy ?? null)
          .filter(Boolean),
      )].sort();
      proofAdmissionSummary = {
        policy: opts.proofPolicy ?? (policies[0] || null),
        observedModulePolicies: policies,
        buildManifestSha256: sha256File(cliBuildManifestPath),
      };
    } catch {
      proofAdmissionSummary = { policy: opts.proofPolicy ?? null, observedModulePolicies: [], buildManifestSha256: null };
    }
  } else if (opts.proofPolicy) {
    proofAdmissionSummary = { policy: opts.proofPolicy, observedModulePolicies: [], buildManifestSha256: null };
  }
  const receipt = {
    schema: 'lakeport.workspace-board-bootstrap-receipt/1',
    stagedSources,
    builtAt: new Date().toISOString(),
    elapsedMs,
    mode,
    repoDir,
    repoHead: gitHead,
    buildLog: {
      path: resolve(buildLogPath),
      sha256: sha256File(buildLogPath),
    },
    components: {
      cliBinary: {
        path: resolve(cliBin),
        sha256: sha256File(cliBin),
        sourceSha: opts.cliSourceSha ?? null,
        buildReceiptPath: cliBuildReceiptPath,
        buildReceiptSha256: cliBuildReceiptSha256,
      },
      proofAdmission: proofAdmissionSummary,
      toolchain: {
        basePath: resolve(baseToolchainPath),
        baseSha256: sha256File(baseToolchainPath),
        overlayPath: resolve(toolchainPath),
        overlaySha256: sha256File(toolchainPath),
      },
      closure: {
        dir: resolve(closureDir),
        archiveSha256: closureArchiveSha,
        linuxArchiveSha256: existsSync(linuxArchive) ? sha256File(linuxArchive) : null,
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
        allFiles: allWebRuntimeJs,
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
    else if (a === '--cli-source-sha') opts.cliSourceSha = argv[++i];
    else if (a === '--cli-build-receipt') opts.cliBuildReceipt = argv[++i];
    else if (a === '--proof-policy') opts.proofPolicy = argv[++i];
    else if (a === '--closure-dir') opts.closureDir = argv[++i];
    else if (a === '--base-toolchain') opts.baseToolchain = argv[++i];
    else if (a === '--repo-dir') opts.repoDir = argv[++i];
    else if (a === '--mode') opts.mode = argv[++i];
    else if (a === '--check-only') opts.checkOnly = true;
    else if (a === '--reuse-stage') opts.reuseStage = true;
    else if (a === '--require-receipt') opts.requireReceipt = true;
    else if (a === '--require-repo-parity') opts.requireRepoParity = true;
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
