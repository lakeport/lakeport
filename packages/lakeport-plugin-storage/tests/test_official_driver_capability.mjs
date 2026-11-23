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

function vfsFixture(options = {}, { registered = new Map([["opfs-sahpool", 4096]]), dbVfsPtr = null } = {}) {
  const calls = [];
  const closes = [];
  const execCalls = [];
  const sqlite3 = {
    capi: {
      sqlite3_libversion: () => "fixture-version",
      sqlite3_bind_int64() {}, sqlite3_column_int64() {}, sqlite3_last_insert_rowid() {},
      sqlite3_vfs_find(name) { return registered.get(name) ?? 0; },
      sqlite3_js_db_vfs() { return dbVfsPtr ?? registered.get(options.vfsName) ?? 0; },
      sqlite3_open_v2(...args) { calls.push(args); return 0; },
      sqlite3_exec(dbPtr, sql) { execCalls.push([dbPtr, sql]); return 0; },
      sqlite3_close_v2(dbPtr) { closes.push(dbPtr); },
    },
    wasm: { allocPtr: () => 8, peekPtr: () => 16, dealloc() {} },
  };
  return { driver: createOfficialSqliteWasmDriver(sqlite3, options), calls, closes, execCalls, registered };
}

test("malformed or unregistered options.vfsName fails closed before opening", () => {
  for (const bad of ["", "   ", null, 123, {}, "bad\0vfs", "bad/vfs", "opfs?x=1", "../vfs", "a..b", "-dash", "x".repeat(129)]) {
    assert.throws(
      () => vfsFixture({ vfsName: bad }),
      /options\.vfsName must be a non-empty valid SQLite VFS identifier/
    );
  }
  assert.throws(
    () => vfsFixture({ vfsName: "missing-vfs" }),
    /requested SQLite VFS 'missing-vfs' is not registered/
  );
  // Missing sqlite3_vfs_find fails closed when vfsName is requested.
  assert.throws(
    () => fixture({ vfsName: "opfs-sahpool" }),
    /capi\.sqlite3_vfs_find unavailable/
  );
  // Invalid pointer values (0, negative, non-numeric) from sqlite3_vfs_find fail closed.
  for (const badPtr of [0, -1, 0n, "4096", NaN]) {
    assert.throws(
      () => vfsFixture({ vfsName: "weird-vfs" }, { registered: new Map([["weird-vfs", badPtr]]) }),
      /is not registered/
    );
  }
});

test("registered options.vfsName alone never proves persistence or WAL", async () => {
  const { driver, calls } = vfsFixture({ vfsName: "opfs-sahpool" });
  const cap = await driver.probe();
  assert.equal(cap.ready, true);
  assert.equal(cap.vfsName, "opfs-sahpool");
  assert.equal(cap.persistent, false);
  assert.equal(cap.persistenceVerified, false);
  assert.equal(cap.walSupported, false);
  assert.equal(cap.walVerified, false);
  assert.equal(cap.persistenceMechanism, "memory");
  assert.match(cap.note, /VFS selection alone does not prove persistence/);
  // Without resolveDbPath, named DB falls back to :memory: on default VFS 0.
  await driver.open("named-db");
  assert.equal(calls[0][0], ":memory:");
  assert.equal(calls[0][3], 0);
});

test("verified options.vfsName is passed to sqlite3_open_v2 for resolved DBs while :memory: preserves VFS 0", async () => {
  const { driver, calls, execCalls } = vfsFixture({
    ...declared,
    walSupported: false,
    walVerified: false,
    vfsName: "opfs-sahpool",
    resolveDbPath: (name) => `/${name}.sqlite3`,
  });
  const cap = await driver.probe();
  assert.equal(cap.ready, true);
  assert.equal(cap.vfsName, "opfs-sahpool");
  assert.equal(cap.persistent, true);
  assert.equal(cap.walSupported, false);
  await driver.open("app");
  assert.equal(calls[0][0], "/app.sqlite3");
  assert.equal(calls[0][3], "opfs-sahpool");
  await driver.open("app", { readOnly: true });
  assert.equal(calls[1][0], "/app.sqlite3");
  assert.equal(calls[1][2], 0x00000001);
  assert.equal(calls[1][3], "opfs-sahpool");
  assert.equal(execCalls[0][1], "PRAGMA query_only = ON;");
  await driver.open(":memory:");
  assert.equal(calls[2][0], ":memory:");
  assert.equal(calls[2][3], 0);
});

test("runtime VFS unregistration and post-open VFS mismatch both fail closed", async () => {
  const { driver, calls, registered } = vfsFixture({
    ...declared,
    vfsName: "opfs-sahpool",
    resolveDbPath: (name) => `/${name}.sqlite3`,
  });
  registered.delete("opfs-sahpool");
  const probeAfterPause = await driver.probe();
  assert.equal(probeAfterPause.ready, false);
  assert.match(probeAfterPause.reason, /is not registered/);
  await assert.rejects(driver.open("app"), /is not registered/);
  assert.equal(calls.length, 0);

  // Post-open sqlite3_js_db_vfs mismatch closes dbPtr and rejects.
  const mismatch = vfsFixture(
    { ...declared, vfsName: "opfs-sahpool", resolveDbPath: (name) => `/${name}.sqlite3` },
    { registered: new Map([["opfs-sahpool", 4096]]), dbVfsPtr: 9999 }
  );
  await assert.rejects(mismatch.driver.open("app"), /did not bind requested VFS 'opfs-sahpool'/);
  assert.deepEqual(mismatch.closes, [16]);
});

