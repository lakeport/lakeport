import test from "node:test";
import assert from "node:assert/strict";
import { createOfficialSqliteWasmDriver } from "../native/web/sqlite-wasm-driver.mjs";

// Controlled C-API boundary only: no SQLite engine, OPFS or worker is executed.
function fixture(options = {}) {
  const calls = [];
  const sqlite3 = {
    capi: {
      sqlite3_libversion: () => "fixture-version",
      sqlite3_bind_int64() {}, sqlite3_column_int64() {}, sqlite3_last_insert_rowid() {},
      sqlite3_open_v2(...args) { calls.push(args); return 0; },
      sqlite3_close_v2() {},
    },
    wasm: { allocPtr: () => 8, peekPtr: () => 16, dealloc() {} },
  };
  return { driver: createOfficialSqliteWasmDriver(sqlite3, options), calls };
}

const declared = { persistent: true, persistenceVerified: true, walSupported: true, walVerified: true,
                   asyncWorker: true, workerVerified: true };

test("boolean claims cannot advertise persistence/WAL for unconditional memory fallback", async () => {
  const { driver, calls } = fixture(declared);
  const cap = await driver.probe();
  assert.equal(cap.persistent, false); assert.equal(cap.persistenceVerified, false);
  assert.equal(cap.walSupported, false); assert.equal(cap.walVerified, false);
  assert.equal(cap.persistenceMechanism, "memory");
  assert.match(cap.note, /no database path resolver/);
  await driver.open("named-db");
  assert.equal(calls[0][0], ":memory:"); assert.equal(calls[0][3], 0);
});

test("worker flags cannot advertise worker execution on Node's main thread", async () => {
  const { driver } = fixture(declared);
  const cap = await driver.probe();
  assert.equal(cap.asyncWorker, false); assert.equal(cap.workerVerified, false);
  assert.match(cap.note, /not executing in a browser WorkerGlobalScope/);
});

test("configured persistent named databases reject volatile SQLite paths before opening", async () => {
  for (const filename of [":memory:", "", "file::memory:?cache=shared", "file:memdb?mode=memory",
                          "file:%3Amemory%3A", "file:x?mode=rwc&mode=memory", "file:x?%6dode=memory"]) {
    const { driver, calls } = fixture({ ...declared, resolveDbPath: () => filename });
    await assert.rejects(driver.open("named-db"), /refused a volatile path/);
    assert.equal(calls.length, 0, filename);
  }
});

test("invalid resolver results fail before the C API and declared file configuration is preserved", async () => {
  for (const filename of [undefined, null, {}, 1, "bad\0name"]) {
    const { driver, calls } = fixture({ ...declared, resolveDbPath: () => filename });
    await assert.rejects(driver.open("named-db"), /path resolver must return a string/);
    assert.equal(calls.length, 0);
  }
  const { driver, calls } = fixture({ ...declared, resolveDbPath: name => `/declared-vfs/${name}.db` });
  // This preserves the existing caller-declared contract, not an OPFS verification.
  assert.equal((await driver.probe()).persistent, true);
  await driver.open("named-db"); assert.equal(calls[0][0], "/declared-vfs/named-db.db");
  await driver.open(":memory:"); assert.equal(calls[1][0], ":memory:");
});

test("worker context is checked and unreadable worker metadata downgrades", async () => {
  const previous = Object.getOwnPropertyDescriptor(globalThis, "WorkerGlobalScope");
  try {
    // A controlled context double only. Actual browser-worker acceptance is unrun.
    class WorkerContextDouble { static [Symbol.hasInstance](value) { return value === globalThis; } }
    Object.defineProperty(globalThis, "WorkerGlobalScope", { configurable: true, value: WorkerContextDouble });
    assert.equal((await fixture(declared).driver.probe()).asyncWorker, true);
    Object.defineProperty(globalThis, "WorkerGlobalScope", { configurable: true, get() { throw new Error("unavailable"); } });
    assert.equal((await fixture(declared).driver.probe()).asyncWorker, false);
  } finally {
    if (previous) Object.defineProperty(globalThis, "WorkerGlobalScope", previous);
    else delete globalThis.WorkerGlobalScope;
  }
});
