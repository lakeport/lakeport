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
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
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
