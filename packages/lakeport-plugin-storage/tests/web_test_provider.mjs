import { statSync } from 'node:fs';
import { resolve } from 'node:path';

/** Select test coverage explicitly; never borrow an unrelated task's provider. */
export function selectSqliteWasmTestProvider({
  env = process.env,
  candidates = [],
  isFile = (p) => { try { return statSync(p).isFile(); } catch { return false; } },
} = {}) {
  for (const name of ['LAKEPORT_STORAGE_TEST_ONLY_CONTRACT', 'LAKEPORT_STORAGE_TEST_REQUIRE_REAL']) {
    if (env[name] !== undefined && env[name] !== '' && !['0', '1'].includes(env[name])) {
      throw new Error(`${name} must be 0 or 1`);
    }
  }
  const contractsOnly = env.LAKEPORT_STORAGE_TEST_ONLY_CONTRACT === '1';
  const requireReal = env.LAKEPORT_STORAGE_TEST_REQUIRE_REAL === '1';
  const explicit = env.LAKEPORT_SQLITE_WASM_MODULE;
  if (contractsOnly && (requireReal || explicit)) {
    throw new Error('contracts-only testing cannot be combined with a real-provider request');
  }
  if (contractsOnly) return null;
  if (explicit) {
    const selected = resolve(explicit);
    if (!isFile(selected)) throw new Error(`Configured SQLite-Wasm module is not a file: ${selected}`);
    return selected;
  }
  const selected = candidates.map((p) => resolve(p)).find(isFile) ?? null;
  if (requireReal && !selected) throw new Error('Required real SQLite-Wasm test provider is unavailable');
  return selected;
}
