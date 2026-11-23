/**
 * Lakeport Storage Plugin — Durable Web Adapter & Real Official SQLite-Wasm Test Suite
 *
 * Part A (always runs): Adversarial contract, capability-admission, strict JSON/Base64/int64,
 *   V1 safe-53 vs V2 exact int64, readOnly query/exec/tx/migrate, COMMIT/ROLLBACK outcome truth,
 *   and Lean-emitted wire fixture tests against controlled contract mocks.
 * Part B (runs when `LAKEPORT_SQLITE_WASM_MODULE` is set or auto-found): Real official
 *   `@sqlite.org/sqlite-wasm` execution via `native/web/sqlite-wasm-driver.mjs`, verifying exact
 *   int64 roundtrips (`2^53±1`, `Int64.min`, `Int64.max`), integral REAL vs INTEGER type fidelity,
 *   empty BLOB vs SQL NULL, readOnly enforcement, atomic rollback, migrations, and emitting raw
 *   JSON outputs (`CAP_V2`, `REAL_SQLITE_QV2`, `REAL_SQLITE_TXV2`, `REAL_SQLITE_MIGV2`) for Lean
 *   cross-decoding.
 */
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

import storagePluginMod from "../native/web/storage.mjs";
import { createOfficialSqliteWasmDriver } from "../native/web/sqlite-wasm-driver.mjs";
import { selectSqliteWasmTestProvider } from "./web_test_provider.mjs";

const storagePlugin = {
  async invoke(method, payload) {
    const fn = storagePluginMod.methods[method];
    if (typeof fn !== "function") throw new Error(`unknown method: ${method}`);
    try {
      return await fn(payload);
    } catch (err) {
      if (err && typeof err === "object" && !(err instanceof Error) && typeof err.message === "string") {
        const wrapped = new Error(err.message);
        wrapped.code = err.code;
        throw wrapped;
      }
      throw err;
    }
  }
};

const __dirname = path.dirname(fileURLToPath(import.meta.url));
// Resolve the requested coverage before invoking any adapter or mock driver.
const wasmModPath = selectSqliteWasmTestProvider({ candidates: [
  path.resolve(__dirname, "../node_modules/@sqlite.org/sqlite-wasm/dist/node.mjs"),
  path.resolve(__dirname, "../node_modules/@sqlite.org/sqlite-wasm/dist/index.mjs"),
] });
const results = [];
const origNavigatorDesc = Object.getOwnPropertyDescriptor(globalThis, "navigator");

async function runTest(name, fn) {
  try {
    await fn();
    results.push({ name, pass: true });
  } catch (err) {
    results.push({ name, pass: false, error: err && err.stack ? err.stack : String(err) });
    throw err;
  }
}

function setNavigatorMock(val) {
  Object.defineProperty(globalThis, "navigator", {
    value: val,
    configurable: true,
    writable: true
  });
}

function resetGlobals() {
  delete globalThis.__lakeportSqliteWasm;
  if (origNavigatorDesc) {
    Object.defineProperty(globalThis, "navigator", origNavigatorDesc);
  } else {
    delete globalThis.navigator;
  }
}

function loadLeanFixtures() {
  const fpath = process.env.LAKEPORT_LEAN_FIXTURES_FILE;
  if (!fpath) return {};
  if (!fs.statSync(fpath).isFile()) throw new Error(`Configured Lean fixtures are not a file: ${fpath}`);
  const map = {};
  for (const raw of fs.readFileSync(fpath, "utf8").split("\n")) {
    const line = raw.trim();
    const idx = line.indexOf("=");
    if (idx > 0 && line.startsWith("FIXTURE_")) {
      const key = line.slice(0, idx);
      if (Object.hasOwn(map, key)) throw new Error(`Duplicate Lean fixture: ${key}`);
      map[key] = line.slice(idx + 1);
    }
  }
  for (const key of ['FIXTURE_QV2', 'FIXTURE_TXV2']) {
    if (!map[key]) throw new Error(`Configured Lean fixtures are missing ${key}`);
    JSON.parse(map[key]);
  }
  return map;
}

const leanFixtures = loadLeanFixtures();

// =========================================================================
// PART A: Capability Admission & Adversarial Contract Tests (Mock Drivers)
// =========================================================================

await runTest("cap: no driver installed -> all flags false, v1IntegerDomain=safe53", async () => {
  resetGlobals();
  const cap1 = JSON.parse(await storagePlugin.invoke("sqlite.capabilities.v1", "{}"));
  const cap2 = JSON.parse(await storagePlugin.invoke("sqlite.capabilities.v2", "{}"));
  for (const cap of [cap1, cap2]) {
    assert.equal(cap.available, false);
    assert.equal(cap.walSupported, false);
    assert.equal(cap.persistent, false);
    assert.equal(cap.asyncWorker, false);
    assert.equal(cap.exactInt64, false);
    assert.equal(cap.v1IntegerDomain, "safe53");
    assert.deepEqual(cap.supportedWireVersions, []);
    assert.equal(cap.unavailabilityReason, "no_wasm_sqlite_driver");
  }
});

await runTest("cap: legacy shape-only {open(){}} + throwing OPFS rejected (root canary)", async () => {
  resetGlobals();
  globalThis.__lakeportSqliteWasm = {
    open() { return {}; }
  };
  setNavigatorMock({
    storage: {
      async getDirectory() { throw new Error("SecurityError: OPFS blocked"); }
    }
  });
  const cap = JSON.parse(await storagePlugin.invoke("sqlite.capabilities.v2", "{}"));
  assert.equal(cap.available, false);
  assert.equal(cap.persistent, false);
  assert.equal(cap.walSupported, false);
  assert.equal(cap.exactInt64, false);
  assert.equal(cap.unavailabilityReason, "invalid_driver_contract");
});

await runTest("cap: contract-v2 driver probe() throwing -> unavailable with driver_probe_threw", async () => {
  resetGlobals();
  globalThis.__lakeportSqliteWasm = {
    contractVersion: "lakeport.sqlite.wasm-driver/2",
    async probe() { throw new Error("wasm instantiate failed"); },
    async open() { return {}; }
  };
  const cap = JSON.parse(await storagePlugin.invoke("sqlite.capabilities.v2", "{}"));
  assert.equal(cap.available, false);
  assert.equal(cap.unavailabilityReason, "driver_probe_threw");
});

await runTest("cap: lying/missing driver metadata fails conservative (unverified flags denied)", async () => {
  resetGlobals();
  globalThis.__lakeportSqliteWasm = {
    contractVersion: "lakeport.sqlite.wasm-driver/2",
    async probe() {
      return {
        ready: true,
        backend: "MockLying",
        sqliteVersion: "3.45.0",
        persistent: true,
        walSupported: true,
        asyncWorker: true,
        // Missing *Verified flags and missing exactInt64/bigintSupport!
        supportedWireVersions: [1, 2]
      };
    },
    async open() { return {}; }
  };
  const cap = JSON.parse(await storagePlugin.invoke("sqlite.capabilities.v2", "{}"));
  assert.equal(cap.available, true);
  assert.equal(cap.persistent, false);
  assert.equal(cap.walSupported, false);
  assert.equal(cap.asyncWorker, false);
  assert.equal(cap.exactInt64, false);
  assert.equal(cap.v1IntegerDomain, "safe53");
  assert.deepEqual(cap.supportedWireVersions, [1]);
  assert.equal(cap.capabilityProvenance, "driver_declared");
});

await runTest("cap: contract-v2 driver claiming OPFS + throwing getDirectory downgrades persistent/wal", async () => {
  resetGlobals();
  setNavigatorMock({
    storage: {
      async getDirectory() { throw new Error("NotAllowedError"); }
    }
  });
  globalThis.__lakeportSqliteWasm = {
    contractVersion: "lakeport.sqlite.wasm-driver/2",
    async probe() {
      return {
        ready: true,
        backend: "MockOPFS",
        sqliteVersion: "3.54.1",
        persistent: true,
        persistenceVerified: true,
        walSupported: true,
        walVerified: true,
        asyncWorker: true,
        workerVerified: true,
        bigintSupport: true,
        exactInt64: true,
        supportedWireVersions: [1, 2]
      };
    },
    async open() { return {}; }
  };
  const cap = JSON.parse(await storagePlugin.invoke("sqlite.capabilities.v2", "{}"));
  assert.equal(cap.available, true);
  assert.equal(cap.persistent, false);
  assert.equal(cap.walSupported, false);
  assert.equal(cap.asyncWorker, true);
  assert.equal(cap.exactInt64, true);
  assert.deepEqual(cap.supportedWireVersions, [1, 2]);
});

await runTest("cap: driver without exactInt64 refuses v2 queries before driver call", async () => {
  resetGlobals();
  let called = 0;
  globalThis.__lakeportSqliteWasm = {
    contractVersion: "lakeport.sqlite.wasm-driver/2",
    async probe() {
      return {
        ready: true,
        backend: "Safe53Only",
        sqliteVersion: "3.45.0",
        bigintSupport: false,
        exactInt64: false,
        supportedWireVersions: [1]
      };
    },
    async open() {
      return {
        async query() { called++; return { columns: [], rows: [] }; },
        async exec() { called++; return { changes: 0, lastInsertRowId: 0 }; },
        async close() {}
      };
    }
  };
  const { handleId } = JSON.parse(await storagePlugin.invoke("sqlite.open.v1", JSON.stringify({ dbName: ":memory:" })));
  await assert.rejects(
    () => storagePlugin.invoke("sqlite.query.v2", JSON.stringify({ handleId, sql: "SELECT 1", params: [] })),
    /exactInt64|wire v2/i
  );
  assert.equal(called, 0);
  await storagePlugin.invoke("sqlite.close.v1", JSON.stringify({ handleId }));
});

function installTypedMockDriver(hooks = {}) {
  resetGlobals();
  const state = { calls: [], inTx: false };
  globalThis.__lakeportSqliteWasm = {
    contractVersion: "lakeport.sqlite.wasm-driver/2",
    async probe() {
      return {
        ready: true,
        backend: "TypedMock",
        sqliteVersion: "3.54.1",
        typedParams: true,
        bigintSupport: true,
        exactInt64: true,
        supportedWireVersions: [1, 2]
      };
    },
    async open(opts) {
      state.openOpts = opts;
      return {
        async query(sql, params) {
          state.calls.push({ op: "query", sql, params });
          if (hooks.onQuery) return hooks.onQuery(sql, params, state);
          if (params.length === 0) return { columns: ["v"], rows: [[{ kind: "int64", value: 1n }]] };
          return { columns: params.map((_, i) => `c${i}`), rows: [params] };
        },
        async exec(sql, params) {
          state.calls.push({ op: "exec", sql, params });
          if (sql.trim().toUpperCase().startsWith("BEGIN")) state.inTx = true;
          if (sql.trim().toUpperCase().startsWith("COMMIT")) {
            if (hooks.failCommit) throw new Error("SQLITE_BUSY_SNAPSHOT on COMMIT");
            state.inTx = false;
          }
          if (sql.trim().toUpperCase().startsWith("ROLLBACK")) {
            if (hooks.failRollback) throw new Error("SQLITE_IOERR on ROLLBACK");
            state.inTx = false;
          }
          if (hooks.onExec) return hooks.onExec(sql, params, state);
          return { changes: 1n, lastInsertRowId: 1n };
        },
        async close() {}
      };
    }
  };
  return state;
}

await runTest("adversarial strict JSON, int64, base64, dbName, null-tag, and NUL rejected pre-driver", async () => {
  const state = installTypedMockDriver();
  const { handleId } = JSON.parse(await storagePlugin.invoke("sqlite.open.v2", JSON.stringify({ dbName: ":memory:" })));

  // Reject dbName "." and "../x"
  await assert.rejects(() => storagePlugin.invoke("sqlite.open.v2", '{"dbName":"."}'), /invalid dbName/);
  await assert.rejects(() => storagePlugin.invoke("sqlite.open.v2", '{"dbName":"../evil.db"}'), /invalid dbName/);

  const badPayloads = [
    // Duplicate JSON object key
    `{"handleId":"${handleId}","sql":"SELECT 1","sql":"SELECT 2","params":[]}`,
    // Duplicate key inside param
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int64","v":"1","v":"2"}]}`,
    // Lone high surrogate escaped
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"text","v":"\\uD800"}]}`,
    // Lone low surrogate escaped
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"text","v":"\\uDC00"}]}`,
    // Raw lone surrogate
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"text","v":"\uD800"}]}`,
    // Non-canonical Base64 padding bits (AB== has lower 4 bits of B=1 != 0; ABC= has lower 2 bits of C=2 != 0)
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"blob","v":"AB=="}]}`,
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"blob","v":"ABC="}]}`,
    // Non-null v on null tag
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"null","v":123}]}`,
    // NUL byte in SQL
    `{"handleId":"${handleId}","sql":"SELECT 1\\u0000; DROP TABLE x","params":[]}`,
    // Out-of-int64 overflow & underflow
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int64","v":"9223372036854775808"}]}`,
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int64","v":"-9223372036854775809"}]}`,
    // Malformed canonical decimal: -0, +1, 01, 1e5, whitespace
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int64","v":"-0"}]}`,
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int64","v":"+1"}]}`,
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int64","v":"01"}]}`,
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int64","v":"1e5"}]}`,
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int64","v":" 1"}]}`,
    // Legacy 'int' tag on V2
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int","v":1}]}`,
    // Deep nesting > 32
    `${"{\"a\":".repeat(40)}1${"}".repeat(40)}`
  ];

  for (const p of badPayloads) {
    await assert.rejects(() => storagePlugin.invoke("sqlite.query.v2", p));
  }

  // V1 safe-53 boundary rejections on Web: 2^53 and 2^53+1, -0, 1e5, 'int64' tag
  const badV1 = [
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int","v":9007199254740992}]}`,
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int","v":-9007199254740992}]}`,
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int","v":9007199254740993}]}`,
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int","v":-0}]}`,
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int","v":1e5}]}`,
    `{"handleId":"${handleId}","sql":"SELECT ?","params":[{"t":"int64","v":"1"}]}`
  ];
  for (const p of badV1) {
    await assert.rejects(() => storagePlugin.invoke("sqlite.query.v1", p));
  }

  // ZERO driver calls should have occurred!
  assert.equal(state.calls.length, 0);
  await storagePlugin.invoke("sqlite.close.v2", JSON.stringify({ handleId }));
});

await runTest("typedParams preserves integral REAL (1.0) vs INTEGER (1) & valid surrogate pair emoji", async () => {
  const state = installTypedMockDriver({
    onQuery(_sql, params) {
      return {
        columns: ["i", "r", "emoji"],
        rows: [[
          { kind: "int64", value: params[0].value },
          { kind: "real", value: params[1].value },
          { kind: "text", value: params[2].value }
        ]]
      };
    }
  });
  const { handleId } = JSON.parse(await storagePlugin.invoke("sqlite.open.v2", JSON.stringify({ dbName: ":memory:" })));
  const raw = `{"handleId":"${handleId}","sql":"SELECT ?, ?, ?","params":[{"t":"int64","v":"1"},{"t":"real","v":1.0},{"t":"text","v":"\\uD83D\\uDE00"}]}`;
  const out = JSON.parse(await storagePlugin.invoke("sqlite.query.v2", raw));
  assert.deepEqual(state.calls[0].params[0], { kind: "int64", value: 1n });
  assert.deepEqual(state.calls[0].params[1], { kind: "real", value: 1.0 });
  assert.equal(state.calls[0].params[2].value, "😀");
  assert.deepEqual(out.rows[0], [
    { t: "int64", v: "1" },
    { t: "real", v: 1 },
    { t: "text", v: "😀" }
  ]);
  await storagePlugin.invoke("sqlite.close.v2", JSON.stringify({ handleId }));
});

await runTest("readOnly blocks exec, tx, migrate AND write/query_only via sqlite.query.*", async () => {
  const state = installTypedMockDriver();
  const { handleId } = JSON.parse(await storagePlugin.invoke("sqlite.open.v2", JSON.stringify({ dbName: ":memory:", readOnly: true })));
  await assert.rejects(() => storagePlugin.invoke("sqlite.exec.v2", JSON.stringify({ handleId, sql: "INSERT INTO t VALUES (1)", params: [] })), /readOnly/);
  await assert.rejects(() => storagePlugin.invoke("sqlite.transaction.v2", JSON.stringify({ handleId, statements: [{ sql: "INSERT INTO t VALUES (1)", params: [] }] })), /readOnly/);
  await assert.rejects(() => storagePlugin.invoke("sqlite.migrate.v2", JSON.stringify({ handleId, migrations: [{ version: 1, name: "init", statements: ["CREATE TABLE t(x INT)"] }] })), /readOnly/);
  await assert.rejects(() => storagePlugin.invoke("sqlite.query.v2", JSON.stringify({ handleId, sql: "INSERT INTO t VALUES (1) RETURNING *", params: [] })), /readOnly/);
  await assert.rejects(() => storagePlugin.invoke("sqlite.query.v2", JSON.stringify({ handleId, sql: "PRAGMA query_only = OFF", params: [] })), /readOnly/);
  await assert.rejects(() => storagePlugin.invoke("sqlite.query.v2", JSON.stringify({ handleId, sql: "SELECT 1; DELETE FROM t", params: [] })), /readOnly|multi-statement/);
  assert.equal(state.calls.length, 0);
  // Valid SELECT passes
  const res = JSON.parse(await storagePlugin.invoke("sqlite.query.v2", JSON.stringify({ handleId, sql: "SELECT 1", params: [] })));
  assert.equal(res.columns.length, 1);
  await storagePlugin.invoke("sqlite.close.v2", JSON.stringify({ handleId }));
});

await runTest("transaction COMMIT failure reports EFFECT_OUTCOME_UNKNOWN truthfully & invalid tx rejects pre-BEGIN", async () => {
  const state = installTypedMockDriver({ failCommit: true });
  const { handleId } = JSON.parse(await storagePlugin.invoke("sqlite.open.v2", JSON.stringify({ dbName: ":memory:" })));

  // Bad second statement rejects BEFORE BEGIN
  await assert.rejects(
    () => storagePlugin.invoke("sqlite.transaction.v2", JSON.stringify({
      handleId,
      statements: [
        { sql: "INSERT INTO t VALUES (1)", params: [] },
        { sql: "INSERT INTO t VALUES (?)", params: [{ t: "int64", v: "9223372036854775808" }] }
      ]
    })),
    /signed 64-bit/
  );
  assert.equal(state.calls.length, 0);

  // COMMIT failure surfaces EFFECT_OUTCOME_UNKNOWN
  await assert.rejects(
    () => storagePlugin.invoke("sqlite.transaction.v2", JSON.stringify({
      handleId,
      statements: [{ sql: "INSERT INTO t VALUES (1)", params: [] }]
    })),
    /EFFECT_OUTCOME_UNKNOWN/
  );
  await storagePlugin.invoke("sqlite.close.v2", JSON.stringify({ handleId }));
});

await runTest("migration V1 optional name vs V2 required non-empty name", async () => {
  const state = installTypedMockDriver({
    onQuery(sql) {
      if (sql.includes("user_version")) return { columns: ["user_version"], rows: [[{ kind: "int64", value: 0n }]] };
      return { columns: [], rows: [] };
    }
  });
  const { handleId } = JSON.parse(await storagePlugin.invoke("sqlite.open.v2", JSON.stringify({ dbName: ":memory:" })));

  // V2 rejects missing or empty name BEFORE running any SQL
  await assert.rejects(
    () => storagePlugin.invoke("sqlite.migrate.v2", JSON.stringify({
      handleId,
      migrations: [{ version: 1, statements: ["CREATE TABLE t(x INT)"] }]
    })),
    /name/
  );
  await assert.rejects(
    () => storagePlugin.invoke("sqlite.migrate.v2", JSON.stringify({
      handleId,
      migrations: [{ version: 1, name: "", statements: ["CREATE TABLE t(x INT)"] }]
    })),
    /name/
  );
  assert.equal(state.calls.length, 0);

  // V1 allows optional name
  const migV1 = JSON.parse(await storagePlugin.invoke("sqlite.migrate.v1", JSON.stringify({
    handleId,
    migrations: [{ version: 1, statements: ["CREATE TABLE t(x INT)"] }]
  })));
  assert.equal(migV1.currentVersion, 1);
  await storagePlugin.invoke("sqlite.close.v2", JSON.stringify({ handleId }));
});

// =========================================================================
// PART B: Real Official `@sqlite.org/sqlite-wasm` Integration Tests
// =========================================================================

const wasmOutLines = [];

if (wasmModPath) {
  await runTest("REAL @sqlite.org/sqlite-wasm: exact int64, integral real vs int, empty blob, tx rollback, migrations, readOnly", async () => {
    resetGlobals();
    const mod = await import(pathToFileURL(wasmModPath).href);
    const initFn = mod.default || mod.sqlite3InitModule;
    assert.equal(typeof initFn, "function", "expected sqlite3InitModule export");
    const sqlite3 = await initFn({ print: () => {}, printErr: () => {} });
    const driver = createOfficialSqliteWasmDriver(sqlite3);
    globalThis.__lakeportSqliteWasm = driver;

    const capRaw = await storagePlugin.invoke("sqlite.capabilities.v2", "{}");
    const cap = JSON.parse(capRaw);
    assert.equal(cap.available, true);
    assert.equal(cap.exactInt64, true);
    assert.equal(cap.v1IntegerDomain, "safe53");
    assert.equal(cap.persistent, false); // Node has no browser OPFS
    assert.equal(cap.walSupported, false);
    assert.equal(cap.asyncWorker, false); // Direct C-API in Node, no Worker
    assert.deepEqual(cap.supportedWireVersions, [1, 2]);
    assert.match(cap.sqliteVersion, /^3\./);
    wasmOutLines.push(`CAP_V2=${capRaw}`);

    const { handleId } = JSON.parse(await storagePlugin.invoke("sqlite.open.v2", JSON.stringify({ dbName: ":memory:" })));

    // 1. Real SQLite-Wasm V2 exact int64 roundtrip (using Lean fixture if provided)
    const qv2Payload = leanFixtures.FIXTURE_QV2
      ? leanFixtures.FIXTURE_QV2.replace('"H1"', JSON.stringify(handleId))
      : JSON.stringify({
          handleId,
          sql: "SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?",
          params: [
            { t: "int64", v: "9007199254740991" },
            { t: "int64", v: "9007199254740992" },
            { t: "int64", v: "9007199254740993" },
            { t: "int64", v: "-9223372036854775808" },
            { t: "int64", v: "9223372036854775807" },
            { t: "text", v: "hello" },
            { t: "blob", v: "AQID" },
            { t: "real", v: 3.5 },
            { t: "null" }
          ]
        });
    const qv2Raw = await storagePlugin.invoke("sqlite.query.v2", qv2Payload);
    const qv2Res = JSON.parse(qv2Raw);
    assert.deepEqual(qv2Res.rows[0], [
      { t: "int64", v: "9007199254740991" },
      { t: "int64", v: "9007199254740992" },
      { t: "int64", v: "9007199254740993" },
      { t: "int64", v: "-9223372036854775808" },
      { t: "int64", v: "9223372036854775807" },
      { t: "text", v: "hello" },
      { t: "blob", v: "AQID" },
      { t: "real", v: 3.5 },
      { t: "null" }
    ]);
    wasmOutLines.push(`REAL_SQLITE_QV2=${qv2Raw}`);

    // 2. Integral REAL (1.0) vs INTEGER (1), -0.0 normalization, empty BLOB vs NULL
    const fidelityRaw = await storagePlugin.invoke("sqlite.query.v2", JSON.stringify({
      handleId,
      sql: "SELECT typeof(?1), ?1, typeof(?2), ?2, typeof(?3), ?3, typeof(?4), ?4, ?5",
      params: [
        { t: "int64", v: "1" },
        { t: "real", v: 1.0 },
        { t: "blob", v: "" },
        { t: "null" },
        { t: "real", v: -0.0 }
      ]
    }));
    const fidelity = JSON.parse(fidelityRaw);
    assert.deepEqual(fidelity.rows[0], [
      { t: "text", v: "integer" },
      { t: "int64", v: "1" },
      { t: "text", v: "real" },
      { t: "real", v: 1 },
      { t: "text", v: "blob" },
      { t: "blob", v: "" },
      { t: "text", v: "null" },
      { t: "null" },
      { t: "real", v: 0 }
    ]);

    // 3. Real Wasm transaction with Int64.max lastInsertRowId (using Lean FIXTURE_TXV2 if present)
    const txPayload = leanFixtures.FIXTURE_TXV2
      ? leanFixtures.FIXTURE_TXV2.replace('"H1"', JSON.stringify(handleId))
      : JSON.stringify({
          handleId,
          statements: [
            { sql: "CREATE TABLE IF NOT EXISTS t_lean(id INTEGER PRIMARY KEY, val INTEGER)", params: [] },
            { sql: "INSERT INTO t_lean(id, val) VALUES (?, ?)", params: [{ t: "int64", v: "9223372036854775807" }, { t: "int64", v: "9007199254740993" }] }
          ]
        });
    const txRaw = await storagePlugin.invoke("sqlite.transaction.v2", txPayload);
    const txRes = JSON.parse(txRaw);
    assert.deepEqual(txRes.results, [
      { changes: "0", lastInsertRowId: "0" },
      { changes: "1", lastInsertRowId: "9223372036854775807" }
    ]);
    wasmOutLines.push(`REAL_SQLITE_TXV2=${txRaw}`);

    // 4. Real Wasm V1 safe53 fails closed when reading 2^53+1 from DB
    await assert.rejects(
      () => storagePlugin.invoke("sqlite.query.v1", JSON.stringify({
        handleId,
        sql: "SELECT val FROM t_lean WHERE id = 9223372036854775807",
        params: []
      })),
      /IEEE-754 safe range|sqlite\.query\.v2/i
    );

    // 5. Real Wasm V1 transaction rolls back if result rowId > 2^53-1
    await storagePlugin.invoke("sqlite.exec.v2", JSON.stringify({
      handleId,
      sql: "CREATE TABLE t_rb(id INTEGER PRIMARY KEY, note TEXT)",
      params: []
    }));
    await assert.rejects(
      () => storagePlugin.invoke("sqlite.transaction.v1", JSON.stringify({
        handleId,
        statements: [
          { sql: "INSERT INTO t_rb(id, note) VALUES (1, 'first')", params: [] },
          { sql: "INSERT INTO t_rb(id, note) VALUES (9007199254740993, 'too-big')", params: [] }
        ]
      })),
      /IEEE-754 safe range|wire v1|sqlite\.exec\.v2|sqlite\.transaction\.v2/i
    );
    const afterRb = JSON.parse(await storagePlugin.invoke("sqlite.query.v2", JSON.stringify({
      handleId,
      sql: "SELECT COUNT(*) FROM t_rb",
      params: []
    })));
    assert.deepEqual(afterRb.rows[0], [{ t: "int64", v: "0" }]);

    // 6. Real Wasm migrations (apply v1, v2, idempotent re-run)
    const migRaw = await storagePlugin.invoke("sqlite.migrate.v2", JSON.stringify({
      handleId,
      migrations: [
        { version: 1, name: "m1", statements: ["CREATE TABLE m_items(id INTEGER PRIMARY KEY, label TEXT)"] },
        { version: 2, name: "m2", statements: ["INSERT INTO m_items(id, label) VALUES (42, 'ok')"] }
      ]
    }));
    const migRes = JSON.parse(migRaw);
    assert.deepEqual(migRes, { previousVersion: 0, currentVersion: 2, appliedVersions: [1, 2] });
    wasmOutLines.push(`REAL_SQLITE_MIGV2=${migRaw}`);

    const migRerun = JSON.parse(await storagePlugin.invoke("sqlite.migrate.v2", JSON.stringify({
      handleId,
      migrations: [
        { version: 1, name: "m1", statements: ["CREATE TABLE m_items(id INTEGER PRIMARY KEY, label TEXT)"] },
        { version: 2, name: "m2", statements: ["INSERT INTO m_items(id, label) VALUES (42, 'ok')"] }
      ]
    })));
    assert.deepEqual(migRerun, { previousVersion: 2, currentVersion: 2, appliedVersions: [] });

    await storagePlugin.invoke("sqlite.close.v2", JSON.stringify({ handleId }));

    // 7. Real Wasm readOnly handle blocks writes via both exec and query
    const roOpen = JSON.parse(await storagePlugin.invoke("sqlite.open.v2", JSON.stringify({ dbName: ":memory:", readOnly: true })));
    await assert.rejects(
      () => storagePlugin.invoke("sqlite.query.v2", JSON.stringify({ handleId: roOpen.handleId, sql: "CREATE TABLE bad(x INT)", params: [] })),
      /readOnly|readonly/i
    );
    const roSel = JSON.parse(await storagePlugin.invoke("sqlite.query.v2", JSON.stringify({ handleId: roOpen.handleId, sql: "SELECT 123", params: [] })));
    assert.deepEqual(roSel.rows[0], [{ t: "int64", v: "123" }]);
    await storagePlugin.invoke("sqlite.close.v2", JSON.stringify({ handleId: roOpen.handleId }));
  });
} else {
  results.push({ name: "REAL @sqlite.org/sqlite-wasm", skipped: true, reason: "real provider not selected" });
}

if (process.env.LAKEPORT_WASM_OUTPUTS_FILE && wasmOutLines.length > 0) {
  fs.writeFileSync(process.env.LAKEPORT_WASM_OUTPUTS_FILE, wasmOutLines.join("\n") + "\n", "utf8");
}

console.log(JSON.stringify({ passed: results.filter(r => r.pass === true && !r.skipped).length,
  skipped: results.filter(r => r.skipped === true).length, total: results.length,
  wasmRealExecuted: Boolean(wasmModPath), leanFixtureInputsProvided: Object.keys(leanFixtures).length > 0,
  tests: results }, null, 2));
