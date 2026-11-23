import { test } from 'node:test';
import assert from 'node:assert/strict';
import { resolve } from 'node:path';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';
import { selectSqliteWasmTestProvider as select } from './web_test_provider.mjs';

test('explicit missing provider refuses instead of falling back', () => {
  assert.throws(() => select({ env: { LAKEPORT_SQLITE_WASM_MODULE: '/missing/provider.mjs' },
    candidates: ['/other/provider.mjs'], isFile: (p) => p === '/other/provider.mjs' }), /not a file/);
});

test('contracts-only never probes or executes a provider', () => {
  assert.equal(select({ env: { LAKEPORT_STORAGE_TEST_ONLY_CONTRACT: '1' },
    candidates: ['/provider.mjs'], isFile: () => { throw Error('must not probe'); } }), null);
  for (const request of [{ LAKEPORT_STORAGE_TEST_REQUIRE_REAL: '1' }, { LAKEPORT_SQLITE_WASM_MODULE: '/provider.mjs' }]) {
    assert.throws(() => select({ env: { LAKEPORT_STORAGE_TEST_ONLY_CONTRACT: '1', ...request } }), /cannot be combined/);
  }
});

test('required real provider fails closed while optional absence is explicit', () => {
  assert.throws(() => select({ env: { LAKEPORT_STORAGE_TEST_REQUIRE_REAL: '1' }, isFile: () => false }), /unavailable/);
  assert.equal(select({ env: {}, isFile: () => false }), null);
});

test('only declared package candidates are considered in order', () => {
  const calls = [];
  const chosen = select({ env: {}, candidates: ['first.mjs', 'second.mjs'], isFile: (p) => {
    calls.push(p); return p === resolve('second.mjs');
  } });
  assert.equal(chosen, resolve('second.mjs'));
  assert.deepEqual(calls, [resolve('first.mjs'), resolve('second.mjs')]);
});

test('malformed coverage flags are rejected', () => {
  for (const key of ['LAKEPORT_STORAGE_TEST_ONLY_CONTRACT', 'LAKEPORT_STORAGE_TEST_REQUIRE_REAL']) {
    assert.throws(() => select({ env: { [key]: 'false' } }), /must be 0 or 1/);
  }
});

const suite = fileURLToPath(new URL('./test_web_storage.mjs', import.meta.url));
const contractsEnv = { ...process.env, LAKEPORT_STORAGE_TEST_ONLY_CONTRACT: '1',
  LAKEPORT_STORAGE_TEST_REQUIRE_REAL: '0', LAKEPORT_SQLITE_WASM_MODULE: '', LAKEPORT_LEAN_FIXTURES_FILE: '' };

test('actual contracts-only suite reports skipped engine separately from passes', () => {
  const result = JSON.parse(execFileSync(process.execPath, [suite], { env: contractsEnv, encoding: 'utf8', timeout: 10000 }));
  assert.equal(result.wasmRealExecuted, false);
  assert.equal(result.leanFixtureInputsProvided, false);
  assert.equal(result.skipped, 1);
  assert.equal(result.passed, 11);
  assert.equal(result.tests.find((r) => r.skipped).pass, undefined);
});

test('actual suite refuses explicitly missing provider before adapter tests', () => {
  const result = spawnSync(process.execPath, [suite], { env: { ...contractsEnv,
    LAKEPORT_STORAGE_TEST_ONLY_CONTRACT: '0', LAKEPORT_SQLITE_WASM_MODULE: '/nonexistent/storage-provider.mjs' },
    encoding: 'utf8', timeout: 10000 });
  assert.equal(result.status, 1, result.stderr);
  assert.match(result.stderr, /Configured SQLite-Wasm module is not a file/);
  assert.equal(result.stdout, '');
});

test('configured Lean fixtures cannot silently fall back to handwritten inputs', () => {
  const directory = mkdtempSync(resolve(tmpdir(), 'storage-fixtures-'));
  try {
    for (const data of ['', 'FIXTURE_QV2={}\n', 'FIXTURE_QV2={}\nFIXTURE_QV2={}\nFIXTURE_TXV2={}\n']) {
      const path = resolve(directory, 'fixtures.txt');
      writeFileSync(path, data);
      const result = spawnSync(process.execPath, [suite], { env: { ...contractsEnv, LAKEPORT_LEAN_FIXTURES_FILE: path },
        encoding: 'utf8', timeout: 10000 });
      assert.equal(result.status, 1, result.stderr);
      assert.match(result.stderr, /missing FIXTURE_|Duplicate Lean fixture/);
      assert.equal(result.stdout, '');
    }
  } finally { rmSync(directory, { recursive: true }); }
});
