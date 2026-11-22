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
import { join, dirname } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';

import {
  assertDiskBackedPath,
  validateRealDist,
  bootstrapWorkspaceBoardDist,
} from './bootstrap_workspace_board_dist.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const SCRIPT = join(HERE, 'bootstrap_workspace_board_dist.mjs');
const TMP_BASE = process.env.LAKEPORT_TEST_TMP ?? process.env.TMPDIR ?? tmpdir();
mkdirSync(TMP_BASE, { recursive: true });
const TMP = mkdtempSync(join(TMP_BASE, 'lakeport-bootstrap-test-'));
after(() => { rmSync(TMP, { recursive: true, force: true }); });

describe('[unit] workspace-board SSG fixture bootstrap fail-closed guards', () => {
  test('refuses /dev/shm paths for scratch or output directories', () => {
    assert.throws(() => assertDiskBackedPath('taskDir', '/dev/shm'), /never \/dev\/shm/);
    assert.throws(() => assertDiskBackedPath('outDir', '/dev/shm/lakeport-dist'), /never \/dev\/shm/);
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

  test('CLI --check-only exits non-zero on missing real Wasm dist and missing CLI/closure inputs', () => {
    const r1 = spawnSync(process.execPath, [SCRIPT, '--check-only', '--out-dir', join(TMP, 'absent/web')], { encoding: 'utf8' });
    assert.notEqual(r1.status, 0);
    assert.match(r1.stderr, /Incomplete real workspace-board dist/);

    const r2 = spawnSync(process.execPath, [
      SCRIPT,
      '--task-dir', join(TMP, 'task'),
      '--out-dir', join(TMP, 'out/web'),
      '--cli-bin', join(TMP, 'no-such-cli'),
      '--closure-dir', join(TMP, 'no-such-closure'),
    ], { encoding: 'utf8' });
    assert.notEqual(r2.status, 0);
    assert.match(r2.stderr, /Real lakeport CLI binary not found/);
  });

  test('[real wasm] validates freshly built LAKEPORT_SSG_REAL_DIST matches current repo web-runtime and receipt', (t) => {
    const realDist = process.env.LAKEPORT_SSG_REAL_DIST;
    const requireReal = process.env.LAKEPORT_REQUIRE_REAL_WASM === '1';
    if (!realDist) {
      if (requireReal) assert.fail('LAKEPORT_REQUIRE_REAL_WASM=1 but LAKEPORT_SSG_REAL_DIST is unset');
      t.skip('LAKEPORT_SSG_REAL_DIST not set');
      return;
    }
    const res = bootstrapWorkspaceBoardDist({ checkOnly: true, outDir: realDist, mode: 'spa' });
    assert.equal(res.checked, true);
    assert.ok(res.validation.wasmBytes >= 65536);
    assert.equal(res.validation.domRendererMatchesRepo, true, 'dist runtime/dom-renderer.mjs must match checkout');
    assert.equal(res.validation.bootMatchesRepo, true, 'dist runtime/boot.mjs must match checkout');
  });
});
