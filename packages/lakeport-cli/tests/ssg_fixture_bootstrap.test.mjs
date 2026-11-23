/**
 * Fail-closed bootstrap & real-Wasm fixture validation tests for
 * `bootstrap_workspace_board_dist.mjs`.
 *
 * Evidence class:
 *   [unit]      fail-closed refusal checks (missing dist, stub Wasm, /dev/shm,
 *               missing CLI/closure, tampered receipt).
 *   [real wasm] receipt + repo-asset parity verification when
 *               `LAKEPORT_SSG_REAL_DIST` points to a freshly built dist (fails
 *               loudly when `LAKEPORT_REQUIRE_REAL_WASM=1` and unset).
 */
import { describe, test, after } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { join, dirname, resolve } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';

import {
  assertDiskBackedPath,
  validateRealDist,
  bootstrapWorkspaceBoardDist,
  sha256File,
  readMemAvailableGiB,
  readCgroupHeadroomGiB,
} from './bootstrap_workspace_board_dist.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = resolve(HERE, '../../..');
const SCRIPT = join(HERE, 'bootstrap_workspace_board_dist.mjs');
const TMP_BASE = process.env.LAKEPORT_TEST_TMP ?? process.env.TMPDIR ?? tmpdir();
mkdirSync(TMP_BASE, { recursive: true });
const TMP = mkdtempSync(join(TMP_BASE, 'lakeport-bootstrap-test-'));
after(() => { rmSync(TMP, { recursive: true, force: true }); });

function makeValidSyntheticDist(baseDir) {
  const webDir = join(baseDir, 'web');
  mkdirSync(join(webDir, 'wasm'), { recursive: true });
  mkdirSync(join(webDir, 'runtime'), { recursive: true });
  mkdirSync(join(webDir, 'fonts'), { recursive: true });
  writeFileSync(join(webDir, 'index.html'), '<div id="lakeport-root"></div><script id="lakeport-config">{}</script>');
  writeFileSync(join(webDir, 'bundle.css'), '.a{color:red}');
  writeFileSync(join(webDir, 'wasm/app_lp2.js'), 'export default () => {};');
  const wasmBuf = Buffer.alloc(70000);
  Buffer.from([0x00, 0x61, 0x73, 0x6d, 1, 0, 0, 0]).copy(wasmBuf, 0);
  writeFileSync(join(webDir, 'wasm/app_lp2.wasm'), wasmBuf);
  writeFileSync(join(webDir, 'runtime/boot.mjs'), '// boot\n');
  writeFileSync(join(webDir, 'runtime/dom-renderer.mjs'), '// dom-renderer\n');
  writeFileSync(join(webDir, 'fonts/Test.ttf'), Buffer.from('fake-font-bytes'));

  const wasmSha = sha256File(join(webDir, 'wasm/app_lp2.wasm'));
  const glueSha = sha256File(join(webDir, 'wasm/app_lp2.js'));
  const cssSha = sha256File(join(webDir, 'bundle.css'));
  const indexSha = sha256File(join(webDir, 'index.html'));
  const domSha = sha256File(join(webDir, 'runtime/dom-renderer.mjs'));
  const bootSha = sha256File(join(webDir, 'runtime/boot.mjs'));
  const fontSha = sha256File(join(webDir, 'fonts/Test.ttf'));

  writeFileSync(join(webDir, 'hydration-manifest.json'), JSON.stringify({
    schema: 'lakeport-hydration-manifest/1',
    web_mode: 'spa',
    core_chunk: {
      id: 'core',
      wasm: '/wasm/app_lp2.wasm',
      wasm_sha256: wasmSha,
      wasm_raw_bytes: wasmBuf.length,
      js: '/wasm/app_lp2.js',
      js_sha256: glueSha,
      js_raw_bytes: Buffer.byteLength('export default () => {};'),
    },
  }));
  writeFileSync(join(webDir, 'asset-manifest.json'), JSON.stringify({
    schema: 'lakeport.asset-manifest/1',
    fonts: [{ file: 'fonts/Test.ttf', bytes: Buffer.byteLength('fake-font-bytes'), sha256: fontSha }],
  }));
  const receipt = {
    schema: 'lakeport.workspace-board-bootstrap-receipt/1',
    components: {
      webRuntimeJs: { dom_renderer_mjs: domSha, boot_mjs: bootSha },
    },
    outputs: {
      wasmBytes: wasmBuf.length,
      wasmSha256: wasmSha,
      glueSha256: glueSha,
      cssSha256: cssSha,
      indexSha256: indexSha,
      domRendererSha256: domSha,
      bootSha256: bootSha,
    },
  };
  const receiptPath = join(baseDir, 'bootstrap-receipt.json');
  writeFileSync(receiptPath, JSON.stringify(receipt, null, 2));
  return { webDir, receiptPath, receipt };
}

function makeSplitSyntheticDist(baseDir) {
  const d = makeValidSyntheticDist(baseDir);
  const manifestPath = join(d.webDir, 'hydration-manifest.json');
  const hm = JSON.parse(readFileSync(manifestPath, 'utf8'));
  const core = Buffer.alloc(70001);
  Buffer.from([0, 97, 115, 109, 1, 0, 0, 0]).copy(core);
  writeFileSync(join(d.webDir, 'wasm/core.wasm'), core);
  writeFileSync(join(d.webDir, 'wasm/chunk-deferred.wasm'), Buffer.from([0, 97, 115, 109, 1, 0, 0, 0]));
  writeFileSync(join(d.webDir, 'wasm/core.wasm.placeholders'), '{}');
  hm.web_mode = 'ssg';
  hm.splitting_mode = 'wasm-split-deferred';
  hm.core_chunk = { ...hm.core_chunk, wasm: '/wasm/core.wasm', wasm_raw_bytes: core.length,
    wasm_sha256: sha256File(join(d.webDir, 'wasm/core.wasm')),
    monolithic_fallback_wasm: '/wasm/app_lp2.wasm', monolithic_fallback_sha256: d.receipt.outputs.wasmSha256 };
  hm.deferred_chunks = [{ id: 'deferred', wasm: '/wasm/chunk-deferred.wasm', wasm_raw_bytes: 8,
    wasm_sha256: sha256File(join(d.webDir, 'wasm/chunk-deferred.wasm')),
    placeholder_map: '/wasm/core.wasm.placeholders', placeholder_map_sha256: sha256File(join(d.webDir, 'wasm/core.wasm.placeholders')) }];
  hm.routes = [{ route: '/', chunks: ['core', 'deferred'] }];
  writeFileSync(manifestPath, JSON.stringify(hm));
  d.receipt.outputs.hydrationChunks = validateRealDist(d.webDir, { expectSpa: false }).hydrationChunks;
  writeFileSync(d.receiptPath, JSON.stringify(d.receipt));
  return { ...d, hm, manifestPath };
}

describe('[unit] workspace-board SSG fixture bootstrap fail-closed guards', () => {
  test('refuses /dev/shm paths for scratch or output directories', () => {
    assert.throws(() => assertDiskBackedPath('taskDir', '/dev/shm'), /never \/dev\/shm/);
    assert.throws(() => assertDiskBackedPath('outDir', '/dev/shm/lakeport-dist'), /never \/dev\/shm/);
  });

  test('memory and cgroup headroom probes return finite numbers or null', () => {
    const mem = readMemAvailableGiB();
    const cg = readCgroupHeadroomGiB();
    assert.ok(mem === null || (typeof mem === 'number' && Number.isFinite(mem) && mem >= 0));
    assert.ok(cg === null || (typeof cg === 'number' && Number.isFinite(cg) && cg >= 0));
  });

  test('fails closed on missing dist, missing real Wasm, and stub 8-byte Wasm placeholder', () => {
    const missing = join(TMP, 'does-not-exist');
    assert.throws(() => validateRealDist(missing), /Incomplete real workspace-board dist/);

    const stubDir = join(TMP, 'stub-dist/web');
    mkdirSync(join(stubDir, 'wasm'), { recursive: true });
    mkdirSync(join(stubDir, 'runtime'), { recursive: true });
    writeFileSync(join(stubDir, 'index.html'), '<script id="lakeport-config">{}</script>');
    writeFileSync(join(stubDir, 'bundle.css'), '.a{}');
    writeFileSync(join(stubDir, 'wasm/app_lp2.js'), 'export default () => {};');
    writeFileSync(join(stubDir, 'wasm/app_lp2.wasm'), Buffer.from([0x00, 0x61, 0x73, 0x6d, 1, 0, 0, 0]));
    writeFileSync(join(stubDir, 'runtime/boot.mjs'), '');
    writeFileSync(join(stubDir, 'runtime/dom-renderer.mjs'), '');
    assert.throws(() => validateRealDist(stubDir), /Invalid or stub app_lp2\.wasm/);
  });

  test('fails closed on pre-rendered SSG index.html when pristine SPA shell is expected', () => {
    const ssgDir = join(TMP, 'ssg-dist/web');
    mkdirSync(join(ssgDir, 'wasm'), { recursive: true });
    mkdirSync(join(ssgDir, 'runtime'), { recursive: true });
    writeFileSync(join(ssgDir, 'index.html'), '<div id="lakeport-root" data-lp-ssg-route="/"></div><script id="lakeport-config">{}</script>');
    writeFileSync(join(ssgDir, 'bundle.css'), '.a{}');
    writeFileSync(join(ssgDir, 'wasm/app_lp2.js'), 'export default () => {};');
    const fakeLargeWasm = Buffer.alloc(70000);
    Buffer.from([0x00, 0x61, 0x73, 0x6d]).copy(fakeLargeWasm, 0);
    writeFileSync(join(ssgDir, 'wasm/app_lp2.wasm'), fakeLargeWasm);
    writeFileSync(join(ssgDir, 'runtime/boot.mjs'), '');
    writeFileSync(join(ssgDir, 'runtime/dom-renderer.mjs'), '');
    assert.throws(() => validateRealDist(ssgDir, { expectSpa: true }), /not a pristine SPA shell|pre-rendered SSG/);
  });

  test('fails closed on tampered hydration-manifest.json, asset-manifest.json, missing/tampered receipt, and stale runtime JS under requireRepoParity', () => {
    // 1. Valid synthetic dist passes checkOnly + requireReceipt, but fails requireRepoParity because stub JS != repo JS.
    const d1 = makeValidSyntheticDist(join(TMP, 'valid-synth'));
    const ok = bootstrapWorkspaceBoardDist({ checkOnly: true, requireReceipt: true, outDir: d1.webDir, mode: 'spa' });
    assert.equal(ok.checked, true);
    assert.equal(ok.validation.hydrationManifestChecked, true);
    assert.equal(ok.validation.assetManifestChecked, true);
    assert.equal(ok.validation.allRuntimeJsMatchesRepo, false);
    assert.deepEqual(ok.validation.driftedRuntimeFiles, ['boot.mjs', 'dom-renderer.mjs']);
    assert.throws(
      () => bootstrapWorkspaceBoardDist({ checkOnly: true, requireReceipt: true, requireRepoParity: true, outDir: d1.webDir, mode: 'spa' }),
      /Bundled runtime JS differs from repo checkout/,
    );

    // 2. Missing receipt fails when requireReceipt=true.
    const dNoReceipt = makeValidSyntheticDist(join(TMP, 'no-receipt'));
    rmSync(dNoReceipt.receiptPath);
    assert.throws(
      () => bootstrapWorkspaceBoardDist({ checkOnly: true, requireReceipt: true, outDir: dNoReceipt.webDir, mode: 'spa' }),
      /Missing bootstrap-receipt\.json/,
    );

    // 3. Tampered receipt fields fail closed (not just wasmSha256).
    for (const [field, badVal] of [
      ['wasmSha256', '0'.repeat(64)],
      ['glueSha256', '1'.repeat(64)],
      ['cssSha256', '2'.repeat(64)],
      ['indexSha256', '3'.repeat(64)],
      ['domRendererSha256', '4'.repeat(64)],
      ['bootSha256', '5'.repeat(64)],
      ['wasmBytes', 999999],
    ]) {
      const dTamper = makeValidSyntheticDist(join(TMP, `tamper-${field}`));
      const bad = structuredClone(dTamper.receipt);
      bad.outputs[field] = badVal;
      writeFileSync(dTamper.receiptPath, JSON.stringify(bad));
      assert.throws(
        () => bootstrapWorkspaceBoardDist({ checkOnly: true, requireReceipt: true, outDir: dTamper.webDir, mode: 'spa' }),
        new RegExp(`outputs\\.${field} mismatch`),
      );
    }

    // 4. Tampered hydration-manifest.json fails closed.
    const dBadHm = makeValidSyntheticDist(join(TMP, 'bad-hm'));
    writeFileSync(join(dBadHm.webDir, 'hydration-manifest.json'), JSON.stringify({
      web_mode: 'spa',
      core_chunk: { wasm_sha256: 'f'.repeat(64) },
    }));
    assert.throws(() => validateRealDist(dBadHm.webDir), /hydration-manifest\.json wasm_sha256 mismatch/);

    // 5. Tampered asset-manifest.json fails closed.
    const dBadAm = makeValidSyntheticDist(join(TMP, 'bad-am'));
    writeFileSync(join(dBadAm.webDir, 'asset-manifest.json'), JSON.stringify({
      fonts: [{ file: 'fonts/Test.ttf', bytes: 1, sha256: 'a'.repeat(64) }],
    }));
    assert.throws(() => validateRealDist(dBadAm.webDir), /asset-manifest\.json font bytes mismatch/);
  });

  test('CLI --check-only exits non-zero on missing real Wasm dist and missing CLI/closure inputs', () => {
    const r1 = spawnSync(process.execPath, [SCRIPT, '--check-only', '--out-dir', join(TMP, 'absent/web')], { encoding: 'utf8' });
    assert.notEqual(r1.status, 0);
    assert.match(r1.stderr, /Incomplete real workspace-board dist/);

    const r2 = spawnSync(process.execPath, [
      SCRIPT,
      '--task-dir', join(TMP, 'task'),
      '--out-dir', join(TMP, 'out/web'),
      '--cli-bin', join(TMP, 'no-such-cli'),
      '--cli-source-sha', 'd287d7eefecd970be230d5735b23f3906e401cbe',
      '--cli-build-receipt', join(TMP, 'cli-build-receipt.json'),
      '--proof-policy', 'lakeport-proof-admission/1',
      '--closure-dir', join(TMP, 'no-such-closure'),
    ], { encoding: 'utf8' });
    assert.notEqual(r2.status, 0);
    assert.match(r2.stderr, /Real lakeport CLI binary not found/);
  });

  test('split core, deferred chunk, placeholder map and monolithic fallback bind distinct files', () => {
    const d = makeSplitSyntheticDist(join(TMP, 'split-valid'));
    const res = bootstrapWorkspaceBoardDist({ checkOnly: true, requireReceipt: true, mode: 'ssg', outDir: d.webDir });
    assert.equal(res.validation.hydrationChunks.length, 2);
    assert.notEqual(res.validation.hydrationChunks[0].sha256, res.validation.wasmSha256);
    assert.equal(res.validation.hydrationChunks[1].bytes, 8);
    assert.equal(res.validation.hydrationChunks[1].placeholderMap.sha256, d.hm.deferred_chunks[0].placeholder_map_sha256);
  });

  test('split validation rejects missing/tampered chunks, maps, fallback and unknown IDs', () => {
    const mutations = [
      (d) => rmSync(join(d.webDir, 'wasm/chunk-deferred.wasm')),
      (d) => writeFileSync(join(d.webDir, 'wasm/core.wasm'), Buffer.from('not Wasm')),
      (d) => writeFileSync(join(d.webDir, 'wasm/core.wasm.placeholders'), 'changed'),
      (d) => { d.hm.core_chunk.monolithic_fallback_sha256 = '0'.repeat(64); },
      (d) => { d.hm.deferred_chunks[0].wasm_raw_bytes = 9; },
      (d) => { d.hm.deferred_chunks[0].id = 'core'; },
      (d) => { d.hm.routes[0].chunks.push('unknown'); },
    ];
    for (const [i, mutate] of mutations.entries()) {
      const d = makeSplitSyntheticDist(join(TMP, `split-negative-${i}`));
      mutate(d);
      writeFileSync(d.manifestPath, JSON.stringify(d.hm));
      assert.throws(() => validateRealDist(d.webDir, { expectSpa: false }));
    }
  });

  test('split validation refuses escaped, external and symlinked manifest paths', () => {
    for (const [i, reference] of ['../outside.wasm', '//host/file.wasm', 'https://host/file.wasm', '/wasm/%2e%2e/file.wasm'].entries()) {
      const d = makeSplitSyntheticDist(join(TMP, `split-path-${i}`));
      d.hm.core_chunk.wasm = reference;
      writeFileSync(d.manifestPath, JSON.stringify(d.hm));
      assert.throws(() => validateRealDist(d.webDir, { expectSpa: false }), /Invalid hydration asset path/);
    }
    const d = makeSplitSyntheticDist(join(TMP, 'split-symlink'));
    const outside = join(TMP, 'outside.wasm');
    writeFileSync(outside, Buffer.from([0, 97, 115, 109, 1, 0, 0, 0]));
    symlinkSync(outside, join(d.webDir, 'wasm/escape.wasm'));
    d.hm.core_chunk.wasm = '/wasm/escape.wasm';
    writeFileSync(d.manifestPath, JSON.stringify(d.hm));
    assert.throws(() => validateRealDist(d.webDir, { expectSpa: false }), /Missing or escaped hydration asset/);
  });

  test('digest-consistent split artifact/manifest drift still fails the prior receipt', () => {
    const d = makeSplitSyntheticDist(join(TMP, 'split-receipt-tamper'));
    const file = join(d.webDir, 'wasm/chunk-deferred.wasm');
    writeFileSync(file, Buffer.from([0, 97, 115, 109, 1, 0, 0, 0, 0, 1, 0]));
    d.hm.deferred_chunks[0].wasm_raw_bytes = 11;
    d.hm.deferred_chunks[0].wasm_sha256 = sha256File(file);
    writeFileSync(d.manifestPath, JSON.stringify(d.hm));
    assert.throws(() => bootstrapWorkspaceBoardDist({ checkOnly: true, requireReceipt: true, mode: 'ssg', outDir: d.webDir }), /outputs.hydrationChunks mismatch/);
  });

  test('[real wasm] validates LAKEPORT_SSG_REAL_DIST bytes, manifests, receipt binding, and reports any post-build repo drift honestly', (t) => {
    const realDist = process.env.LAKEPORT_SSG_REAL_DIST;
    const requireReal = process.env.LAKEPORT_REQUIRE_REAL_WASM === '1';
    if (!realDist) {
      if (requireReal) assert.fail('LAKEPORT_REQUIRE_REAL_WASM=1 but LAKEPORT_SSG_REAL_DIST is unset');
      t.skip('LAKEPORT_SSG_REAL_DIST not set');
      return;
    }
    const res = bootstrapWorkspaceBoardDist({ checkOnly: true, requireReceipt: true, outDir: realDist, mode: 'spa' });
    assert.equal(res.checked, true);
    assert.ok(res.receiptPath, 'real dist must include bootstrap-receipt.json');
    assert.ok(res.validation.wasmBytes >= 65536);
    assert.equal(res.validation.hydrationManifestChecked, true);
    assert.equal(res.validation.assetManifestChecked, true);
    assert.equal(res.repoDrift.runtimeCDrift.length, 0, 'retained dist C runtime digests must match current repo');

    const headRes = spawnSync('git', ['-C', REPO, 'rev-parse', 'HEAD'], { encoding: 'utf8' });
    const currentHead = headRes.status === 0 ? headRes.stdout.trim() : '';
    const requireParity = process.env.LAKEPORT_REQUIRE_DIST_REPO_PARITY === '1'
      || (currentHead && res.receipt?.repoHead === currentHead);
    if (requireParity) {
      assert.equal(res.validation.allRuntimeJsMatchesRepo, true, `fresh dist runtime JS must match checkout; drifted: ${res.validation.driftedRuntimeFiles.join(', ')}`);
      assert.equal(res.validation.domRendererMatchesRepo, true);
      assert.equal(res.validation.bootMatchesRepo, true);
      if (res.receipt?.components?.toolchain) {
        assert.match(res.receipt.components.toolchain.overlaySha256, /^[0-9a-f]{64}$/);
      }
      if (res.receipt?.components?.proofAdmission) {
        assert.ok(typeof res.receipt.components.proofAdmission.policy === 'string');
      }
    } else {
      // Retained fixture from an earlier commit: every drifted runtime file must be explicitly
      // accounted for in repoDrift.webRuntimeJsDrift, and all untouched runtime files must match.
      const trackedDriftNames = new Set(
        res.repoDrift.webRuntimeJsDrift.map((d) => d.rel.split('/').pop()),
      );
      for (const file of res.validation.driftedRuntimeFiles) {
        assert.ok(trackedDriftNames.has(file), `untracked runtime JS drift in retained dist: ${file}`);
      }
    }
  });
});
