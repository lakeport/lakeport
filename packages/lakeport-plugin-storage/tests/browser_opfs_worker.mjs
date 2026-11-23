/**
 * Lakeport Storage Plugin — Browser Dedicated Worker OPFS SAHPool Acceptance Script
 *
 * Executed inside an actual browser `DedicatedWorkerGlobalScope` (`new Worker(..., { type: "module" })`).
 * Imports production `storage.mjs`, production `sqlite-wasm-driver.mjs`, and the pinned official
 * `@sqlite.org/sqlite-wasm` browser ESM/Wasm build (`/provider/index.mjs`).
 *
 * Phase 1 (Worker1):
 *   - Verifies real DedicatedWorkerGlobalScope (never main thread).
 *   - Installs task-unique `installOpfsSAHPoolVfs({ name, directory, initialCapacity: 6, clearOnInit: false })`.
 *   - Registers `createOfficialSqliteWasmDriver` with explicit verified `vfsName`, persistent path resolver,
 *     `exactInt64`, worker verification, and conservative `walSupported: false`.
 *   - Executes production `storage.mjs` handlers with Lean-emitted `FIXTURE_QV2` / `FIXTURE_TXV2`,
 *     type-fidelity checks, persistence sentinel write, and `sqlite.migrate.v2`.
 *   - Closes handles and releases SAHPool handles via `poolUtil.pauseVfs()` without deleting OPFS files.
 *
 * Phase 2 (Fresh Worker2 after Worker1 termination):
 *   - Starts fresh Worker + fresh `sqlite3InitModule()` + fresh `installOpfsSAHPoolVfs` on the same
 *     origin and task OPFS directory (`clearOnInit: false`).
 *   - Verifies the named DB already exists in `poolUtil.getFileNames()` before opening SQLite.
 *   - Reopens DB `readOnly: true` to verify persisted Lean rows, sentinel row (int64 extremes, safe53 edge,
 *     INTEGER vs integral REAL, empty BLOB vs NULL), migration version, V1 safe53 rejection, and readOnly guards.
 *   - Reopens DB read-write to run Lean `FIXTURE_QV2`, idempotent `migrate.v2`, and V1 rollback.
 *   - Closes all handles and removes ONLY the task-prefixed OPFS directory via `poolUtil.removeVfs()`.
 */

import storagePluginMod from "/native/web/storage.mjs";
import { createOfficialSqliteWasmDriver } from "/native/web/sqlite-wasm-driver.mjs";
import sqlite3InitModule from "/provider/index.mjs";

function makeRandomId(prefix) {
  if (typeof globalThis.crypto?.randomUUID === "function") {
    return `${prefix}-${globalThis.crypto.randomUUID()}`;
  }
  const bytes = new Uint8Array(12);
  globalThis.crypto.getRandomValues(bytes);
  return `${prefix}-${Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("")}`;
}

function assertEq(actual, expected, label) {
  if (actual !== expected) {
    throw new Error(`Assertion failed (${label}): actual=${JSON.stringify(actual)} expected=${JSON.stringify(expected)}`);
  }
}

function assertDeepEq(actual, expected, label) {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) {
    throw new Error(`Assertion failed (${label}): actual=${a} expected=${b}`);
  }
}

async function assertRejects(fn, pattern, label) {
  let threw = false;
  let errMsg = "";
  try {
    await fn();
  } catch (err) {
    threw = true;
    errMsg = String(err?.message || err);
  }
  if (!threw) {
    throw new Error(`Expected rejection (${label}), but call resolved`);
  }
  if (pattern && !pattern.test(errMsg)) {
    throw new Error(`Rejection message mismatch (${label}): got '${errMsg}', expected ${pattern}`);
  }
}

async function invokeStorage(method, payload) {
  const fn = storagePluginMod.methods[method];
  if (typeof fn !== "function") {
    throw new Error(`Unknown storage.mjs method: ${method}`);
  }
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

function substituteHandle(fixtureJson, handleId, label) {
  const replaced = fixtureJson.replace('"H1"', JSON.stringify(handleId));
  if (replaced === fixtureJson) {
    throw new Error(`Lean fixture ${label} did not contain expected placeholder handle "H1"`);
  }
  return replaced;
}

const workerInstanceId = makeRandomId("worker");
const sqliteModuleInstanceId = makeRandomId("sqlite-mod");

self.addEventListener("message", async (ev) => {
  const { phase, config } = ev.data || {};
  const tests = [];
  const rawOutputs = [];
  const workerWarnings = [];
  const openHandles = new Set();
  let stage = `phase${phase}:init`;
  let poolUtil = null;
  let sqlite3 = null;

  async function recordTest(name, fn) {
    await fn();
    tests.push({ name, pass: true });
  }

  async function openDb(dbName, opts = {}) {
    const raw = await invokeStorage("sqlite.open.v2", JSON.stringify({ dbName, ...opts }));
    const parsed = JSON.parse(raw);
    openHandles.add(parsed.handleId);
    return parsed.handleId;
  }

  async function closeDb(handleId) {
    if (!handleId) return;
    openHandles.delete(handleId);
    await invokeStorage("sqlite.close.v2", JSON.stringify({ handleId }));
  }

  async function closeAllHandles() {
    for (const hid of Array.from(openHandles)) {
      openHandles.delete(hid);
      try {
        await invokeStorage("sqlite.close.v2", JSON.stringify({ handleId: hid }));
      } catch {}
    }
  }

  try {
    stage = `phase${phase}:realm_check`;
    const isWorkerGlobalScope =
      typeof globalThis.WorkerGlobalScope === "function" &&
      globalThis instanceof globalThis.WorkerGlobalScope;
    const isDedicatedWorkerGlobalScope =
      typeof globalThis.DedicatedWorkerGlobalScope === "function" &&
      globalThis instanceof globalThis.DedicatedWorkerGlobalScope;
    const hasWindow = typeof globalThis.window !== "undefined";
    const realmCtor = globalThis?.constructor?.name || "";
    if (!isWorkerGlobalScope || !isDedicatedWorkerGlobalScope || hasWindow) {
      throw new Error(
        `Refusing non-dedicated-worker execution: WorkerGlobalScope=${isWorkerGlobalScope} DedicatedWorkerGlobalScope=${isDedicatedWorkerGlobalScope} hasWindow=${hasWindow} ctor=${realmCtor}`
      );
    }

    if (!config || typeof config.vfsName !== "string" || typeof config.opfsDirectory !== "string") {
      throw new Error("Worker config missing required vfsName/opfsDirectory");
    }
    const dirBaseName = config.opfsDirectory.replace(/^\/+/, "");
    if (!dirBaseName.startsWith("lakeport-opfs-test-") || dirBaseName.includes("/")) {
      throw new Error(`Refusing non-task-scoped OPFS directory: ${config.opfsDirectory}`);
    }
    const dbName = config.dbName || "lakeport_opfs_accept";
    const dbFilePath = `/${dbName}.sqlite3`;

    stage = `phase${phase}:init_sqlite_wasm`;
    sqlite3 = await sqlite3InitModule({
      print: () => {},
      printErr: (msg) => workerWarnings.push(String(msg)),
      locateFile: (file) => new URL(`/provider/${file}`, self.location.origin).href,
    });
    const sqliteVersion = String(sqlite3.capi.sqlite3_libversion());

    stage = `phase${phase}:install_opfs_sahpool`;
    if (typeof sqlite3.installOpfsSAHPoolVfs !== "function") {
      throw new Error("Pinned @sqlite.org/sqlite-wasm module does not expose installOpfsSAHPoolVfs");
    }
    poolUtil = await sqlite3.installOpfsSAHPoolVfs({
      name: config.vfsName,
      directory: config.opfsDirectory,
      initialCapacity: 6,
      clearOnInit: false,
    });

    const vfsPtr = sqlite3.capi.sqlite3_vfs_find(config.vfsName);
    if (!vfsPtr) {
      throw new Error(`installOpfsSAHPoolVfs did not register VFS '${config.vfsName}'`);
    }
    const vfsList = typeof sqlite3.capi.sqlite3_js_vfs_list === "function"
      ? sqlite3.capi.sqlite3_js_vfs_list()
      : [];
    const preOpenPoolFiles = poolUtil.getFileNames();

    stage = `phase${phase}:create_official_driver`;
    const driver = createOfficialSqliteWasmDriver(sqlite3, {
      backend: "sqlite-wasm-opfs-sahpool",
      persistent: true,
      persistenceVerified: true,
      persistenceMechanism: "opfs",
      walSupported: false,
      walVerified: false,
      asyncWorker: true,
      workerVerified: true,
      vfsName: config.vfsName,
      resolveDbPath: (name) => `/${name}.sqlite3`,
      note: "Official @sqlite.org/sqlite-wasm C-API driver with registered OPFS SAHPool VFS in dedicated Worker; persistence/VFS configuration caller-declared, WAL conservative false",
    });
    globalThis.__lakeportSqliteWasm = driver;

    stage = `phase${phase}:capabilities`;
    const capRaw = await invokeStorage("sqlite.capabilities.v2", "{}");
    const driverCap = JSON.parse(capRaw);
    assertEq(driverCap.available, true, "cap.available");
    assertEq(driverCap.backend, "sqlite-wasm-opfs-sahpool", "cap.backend");
    assertEq(driverCap.persistent, true, "cap.persistent");
    assertEq(driverCap.asyncWorker, true, "cap.asyncWorker");
    assertEq(driverCap.exactInt64, true, "cap.exactInt64");
    assertEq(driverCap.walSupported, false, "cap.walSupported");
    assertEq(driverCap.v1IntegerDomain, "safe53", "cap.v1IntegerDomain");
    assertEq(driverCap.capabilityProvenance, "driver_declared", "cap.capabilityProvenance");
    assertDeepEq(driverCap.supportedWireVersions, [1, 2], "cap.supportedWireVersions");
    rawOutputs.push(`CAP_V2=${capRaw}`);

    if (phase === 1) {
      stage = "phase1:write_and_fixtures";
      await recordTest("worker1: fresh OPFS SAHPool VFS + Lean QV2/TXV2 + type fidelity + migrations", async () => {
        if (preOpenPoolFiles.includes(dbFilePath)) {
          throw new Error(`Expected fresh task OPFS directory, but ${dbFilePath} already existed`);
        }
        const handleId = await openDb(dbName, { readOnly: false, walMode: false });

        // 1. Lean-emitted FIXTURE_QV2
        const qv2Payload = substituteHandle(config.fixtures.FIXTURE_QV2, handleId, "FIXTURE_QV2");
        const qv2Raw = await invokeStorage("sqlite.query.v2", qv2Payload);
        const qv2Res = JSON.parse(qv2Raw);
        assertDeepEq(qv2Res.rows, [[
          { t: "int64", v: "9007199254740991" },
          { t: "int64", v: "9007199254740992" },
          { t: "int64", v: "9007199254740993" },
          { t: "int64", v: "-9223372036854775808" },
          { t: "int64", v: "9223372036854775807" },
          { t: "text", v: "hello" },
          { t: "blob", v: "AQID" },
          { t: "real", v: 3.5 },
          { t: "null" },
        ]], "worker1.FIXTURE_QV2");
        rawOutputs.push(`REAL_SQLITE_QV2=${qv2Raw}`);

        // 2. Storage-class fidelity: INTEGER 1 vs integral REAL 1.0, empty BLOB vs NULL, -0.0
        const fidelityRaw = await invokeStorage("sqlite.query.v2", JSON.stringify({
          handleId,
          sql: "SELECT typeof(?1), ?1, typeof(?2), ?2, typeof(?3), ?3, typeof(?4), ?4, ?5",
          params: [
            { t: "int64", v: "1" },
            { t: "real", v: 1.0 },
            { t: "blob", v: "" },
            { t: "null" },
            { t: "real", v: -0.0 },
          ],
        }));
        const fidelity = JSON.parse(fidelityRaw);
        assertDeepEq(fidelity.rows[0], [
          { t: "text", v: "integer" },
          { t: "int64", v: "1" },
          { t: "text", v: "real" },
          { t: "real", v: 1 },
          { t: "text", v: "blob" },
          { t: "blob", v: "" },
          { t: "text", v: "null" },
          { t: "null" },
          { t: "real", v: 0 },
        ], "worker1.fidelity");

        // 3. Lean-emitted FIXTURE_TXV2 (creates t_lean and inserts Int64.max / 2^53+1)
        const txPayload = substituteHandle(config.fixtures.FIXTURE_TXV2, handleId, "FIXTURE_TXV2");
        const txRaw = await invokeStorage("sqlite.transaction.v2", txPayload);
        const txRes = JSON.parse(txRaw);
        assertDeepEq(txRes.results, [
          { changes: "0", lastInsertRowId: "0" },
          { changes: "1", lastInsertRowId: "9223372036854775807" },
        ], "worker1.FIXTURE_TXV2");
        rawOutputs.push(`REAL_SQLITE_TXV2=${txRaw}`);

        // 4. Persisted sentinel row covering int64 extremes, safe53 edge, int vs integral real, empty blob vs null
        await invokeStorage("sqlite.transaction.v2", JSON.stringify({
          handleId,
          statements: [
            {
              sql: "CREATE TABLE t_opfs_persist(id INTEGER PRIMARY KEY, run_token TEXT, int_min INTEGER, int_max INTEGER, safe53_edge INTEGER, int_one INTEGER, real_one REAL, empty_blob BLOB, null_col BLOB, nonempty_blob BLOB)",
              params: [],
            },
            {
              sql: "INSERT INTO t_opfs_persist(id, run_token, int_min, int_max, safe53_edge, int_one, real_one, empty_blob, null_col, nonempty_blob) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
              params: [
                { t: "int64", v: "1" },
                { t: "text", v: config.runToken },
                { t: "int64", v: "-9223372036854775808" },
                { t: "int64", v: "9223372036854775807" },
                { t: "int64", v: "9007199254740993" },
                { t: "int64", v: "1" },
                { t: "real", v: 1.0 },
                { t: "blob", v: "" },
                { t: "null" },
                { t: "blob", v: "AQID" },
              ],
            },
          ],
        }));

        // 5. Migrations v1 + v2
        const migRaw = await invokeStorage("sqlite.migrate.v2", JSON.stringify({
          handleId,
          migrations: [
            { version: 1, name: "m1", statements: ["CREATE TABLE m_items(id INTEGER PRIMARY KEY, label TEXT)"] },
            { version: 2, name: "m2", statements: ["INSERT INTO m_items(id, label) VALUES (42, 'ok')"] },
          ],
        }));
        const migRes = JSON.parse(migRaw);
        assertDeepEq(migRes, { previousVersion: 0, currentVersion: 2, appliedVersions: [1, 2] }, "worker1.migrate");
        rawOutputs.push(`REAL_SQLITE_MIGV2=${migRaw}`);

        await closeDb(handleId);
      });

      stage = "phase1:pause_vfs";
      const postClosePoolFiles = poolUtil.getFileNames();
      if (!postClosePoolFiles.includes(dbFilePath)) {
        throw new Error(`Expected ${dbFilePath} in OPFS SAHPool after close, got ${JSON.stringify(postClosePoolFiles)}`);
      }
      // Official SAHPool release API: unregisters VFS and closes all SyncAccessHandles without deleting files.
      poolUtil.pauseVfs();
      const poolPausedState = poolUtil.isPaused();
      const vfsUnregisteredAfterPause = !sqlite3.capi.sqlite3_vfs_find(config.vfsName);
      assertEq(poolPausedState, true, "worker1.poolUtil.isPaused");
      assertEq(vfsUnregisteredAfterPause, true, "worker1.vfsUnregisteredAfterPause");

      self.postMessage({
        ok: true,
        phase: 1,
        workerInstanceId,
        sqliteModuleInstanceId,
        isWorkerGlobalScope,
        isDedicatedWorkerGlobalScope,
        hasWindow,
        realmCtor,
        sqliteVersion,
        vfsName: config.vfsName,
        opfsDirectory: config.opfsDirectory,
        vfsRegistered: true,
        vfsList,
        preOpenPoolFiles,
        postClosePoolFiles,
        poolCapacity: poolUtil.getCapacity(),
        poolPausedBeforeTerminate: true,
        poolPausedState,
        vfsUnregisteredAfterPause,
        driverCap,
        rawOutputs,
        tests,
        workerWarnings,
      });
      return;
    }

    if (phase === 2) {
      let persistedSentinelMatched = false;
      let persistedLeanRowsMatched = false;
      let persistedMigrationVersion = -1;
      let readOnlyEnforcementVerified = false;
      let v1Safe53RejectionVerified = false;
      let v1RollbackVerified = false;

      stage = "phase2:reopen_and_verify";
      await recordTest("worker2: fresh Worker reopen persisted OPFS DB (readOnly + RW + Lean QV2 + rollback)", async () => {
        if (!preOpenPoolFiles.includes(dbFilePath)) {
          throw new Error(`Expected persisted ${dbFilePath} in fresh Worker2 SAHPool before SQLite open, got ${JSON.stringify(preOpenPoolFiles)}`);
        }

        // 1. Open persisted DB in readOnly mode first
        const roHandleId = await openDb(dbName, { readOnly: true, walMode: false });

        const leanRowRes = JSON.parse(await invokeStorage("sqlite.query.v2", JSON.stringify({
          handleId: roHandleId,
          sql: "SELECT id, val FROM t_lean ORDER BY id",
          params: [],
        })));
        assertDeepEq(leanRowRes.rows, [[
          { t: "int64", v: "9223372036854775807" },
          { t: "int64", v: "9007199254740993" },
        ]], "worker2.persisted.t_lean");
        persistedLeanRowsMatched = true;

        const sentinelRes = JSON.parse(await invokeStorage("sqlite.query.v2", JSON.stringify({
          handleId: roHandleId,
          sql: "SELECT run_token, int_min, int_max, safe53_edge, typeof(int_one), int_one, typeof(real_one), real_one, typeof(empty_blob), empty_blob, typeof(null_col), null_col, nonempty_blob FROM t_opfs_persist WHERE id = 1",
          params: [],
        })));
        assertDeepEq(sentinelRes.rows, [[
          { t: "text", v: config.runToken },
          { t: "int64", v: "-9223372036854775808" },
          { t: "int64", v: "9223372036854775807" },
          { t: "int64", v: "9007199254740993" },
          { t: "text", v: "integer" },
          { t: "int64", v: "1" },
          { t: "text", v: "real" },
          { t: "real", v: 1 },
          { t: "text", v: "blob" },
          { t: "blob", v: "" },
          { t: "text", v: "null" },
          { t: "null" },
          { t: "blob", v: "AQID" },
        ]], "worker2.persisted.sentinel");
        persistedSentinelMatched = true;

        const migItemRes = JSON.parse(await invokeStorage("sqlite.query.v2", JSON.stringify({
          handleId: roHandleId,
          sql: "SELECT id, label FROM m_items",
          params: [],
        })));
        assertDeepEq(migItemRes.rows, [[
          { t: "int64", v: "42" },
          { t: "text", v: "ok" },
        ]], "worker2.persisted.m_items");

        const userVerRes = JSON.parse(await invokeStorage("sqlite.query.v2", JSON.stringify({
          handleId: roHandleId,
          sql: "PRAGMA user_version",
          params: [],
        })));
        assertDeepEq(userVerRes.rows, [[{ t: "int64", v: "2" }]], "worker2.persisted.user_version");
        persistedMigrationVersion = 2;

        // V1 safe53 rejection on persisted > 2^53-1 value
        await assertRejects(
          () => invokeStorage("sqlite.query.v1", JSON.stringify({
            handleId: roHandleId,
            sql: "SELECT val FROM t_lean WHERE id = 9223372036854775807",
            params: [],
          })),
          /IEEE-754 safe range|sqlite\.query\.v2/i,
          "worker2.v1.safe53"
        );
        v1Safe53RejectionVerified = true;

        // readOnly enforcement across exec, transaction, migrate, and write/PRAGMA query
        await assertRejects(
          () => invokeStorage("sqlite.exec.v2", JSON.stringify({ handleId: roHandleId, sql: "DELETE FROM t_lean", params: [] })),
          /readOnly/i,
          "worker2.ro.exec"
        );
        await assertRejects(
          () => invokeStorage("sqlite.transaction.v2", JSON.stringify({ handleId: roHandleId, statements: [{ sql: "DELETE FROM t_lean", params: [] }] })),
          /readOnly/i,
          "worker2.ro.tx"
        );
        await assertRejects(
          () => invokeStorage("sqlite.migrate.v2", JSON.stringify({ handleId: roHandleId, migrations: [{ version: 3, name: "m3", statements: ["CREATE TABLE bad(x INT)"] }] })),
          /readOnly/i,
          "worker2.ro.migrate"
        );
        await assertRejects(
          () => invokeStorage("sqlite.query.v2", JSON.stringify({ handleId: roHandleId, sql: "INSERT INTO m_items(id, label) VALUES (99, 'x') RETURNING *", params: [] })),
          /readOnly|readonly/i,
          "worker2.ro.query.insert"
        );
        await assertRejects(
          () => invokeStorage("sqlite.query.v2", JSON.stringify({ handleId: roHandleId, sql: "PRAGMA query_only = OFF", params: [] })),
          /readOnly|readonly/i,
          "worker2.ro.query.pragma"
        );
        readOnlyEnforcementVerified = true;

        await closeDb(roHandleId);

        // 2. Reopen read-write in Worker2: run Lean FIXTURE_QV2, idempotent migration, and V1 rollback
        const rwHandleId = await openDb(dbName, { readOnly: false, walMode: false });

        const qv2Payload = substituteHandle(config.fixtures.FIXTURE_QV2, rwHandleId, "FIXTURE_QV2");
        const qv2Raw = await invokeStorage("sqlite.query.v2", qv2Payload);
        const qv2Res = JSON.parse(qv2Raw);
        assertDeepEq(qv2Res.rows, [[
          { t: "int64", v: "9007199254740991" },
          { t: "int64", v: "9007199254740992" },
          { t: "int64", v: "9007199254740993" },
          { t: "int64", v: "-9223372036854775808" },
          { t: "int64", v: "9223372036854775807" },
          { t: "text", v: "hello" },
          { t: "blob", v: "AQID" },
          { t: "real", v: 3.5 },
          { t: "null" },
        ]], "worker2.FIXTURE_QV2");
        rawOutputs.push(`REAL_SQLITE_QV2=${qv2Raw}`);

        const migRerun = JSON.parse(await invokeStorage("sqlite.migrate.v2", JSON.stringify({
          handleId: rwHandleId,
          migrations: [
            { version: 1, name: "m1", statements: ["CREATE TABLE m_items(id INTEGER PRIMARY KEY, label TEXT)"] },
            { version: 2, name: "m2", statements: ["INSERT INTO m_items(id, label) VALUES (42, 'ok')"] },
          ],
        })));
        assertDeepEq(migRerun, { previousVersion: 2, currentVersion: 2, appliedVersions: [] }, "worker2.migrate.idempotent");

        await invokeStorage("sqlite.exec.v2", JSON.stringify({
          handleId: rwHandleId,
          sql: "CREATE TABLE t_rb(id INTEGER PRIMARY KEY, note TEXT)",
          params: [],
        }));
        await assertRejects(
          () => invokeStorage("sqlite.transaction.v1", JSON.stringify({
            handleId: rwHandleId,
            statements: [
              { sql: "INSERT INTO t_rb(id, note) VALUES (1, 'first')", params: [] },
              { sql: "INSERT INTO t_rb(id, note) VALUES (9007199254740993, 'too-big')", params: [] },
            ],
          })),
          /IEEE-754 safe range|wire v1|sqlite\.exec\.v2|sqlite\.transaction\.v2/i,
          "worker2.v1.rollback"
        );
        const afterRb = JSON.parse(await invokeStorage("sqlite.query.v2", JSON.stringify({
          handleId: rwHandleId,
          sql: "SELECT COUNT(*) FROM t_rb",
          params: [],
        })));
        assertDeepEq(afterRb.rows[0], [{ t: "int64", v: "0" }], "worker2.v1.rollback.count");
        v1RollbackVerified = true;

        await closeDb(rwHandleId);
      });

      stage = "phase2:scoped_opfs_cleanup";
      await closeAllHandles();
      const opfsCleanupRemoved = await poolUtil.removeVfs();
      const vfsUnregisteredAfterCleanup = !sqlite3.capi.sqlite3_vfs_find(config.vfsName);
      let opfsTaskDirAbsentAfterCleanup = false;
      try {
        const rootDir = await navigator.storage.getDirectory();
        await rootDir.getDirectoryHandle(dirBaseName, { create: false });
        opfsTaskDirAbsentAfterCleanup = false;
      } catch (err) {
        if (err && err.name === "NotFoundError") {
          opfsTaskDirAbsentAfterCleanup = true;
        } else {
          throw err;
        }
      }
      assertEq(opfsCleanupRemoved, true, "worker2.opfsCleanupRemoved");
      assertEq(vfsUnregisteredAfterCleanup, true, "worker2.vfsUnregisteredAfterCleanup");
      assertEq(opfsTaskDirAbsentAfterCleanup, true, "worker2.opfsTaskDirAbsentAfterCleanup");

      self.postMessage({
        ok: true,
        phase: 2,
        workerInstanceId,
        sqliteModuleInstanceId,
        isWorkerGlobalScope,
        isDedicatedWorkerGlobalScope,
        hasWindow,
        realmCtor,
        sqliteVersion,
        vfsName: config.vfsName,
        opfsDirectory: config.opfsDirectory,
        vfsRegistered: true,
        vfsList,
        preOpenPoolFiles,
        persistedSentinelMatched,
        persistedLeanRowsMatched,
        persistedMigrationVersion,
        readOnlyEnforcementVerified,
        v1Safe53RejectionVerified,
        v1RollbackVerified,
        opfsCleanupRemoved,
        vfsUnregisteredAfterCleanup,
        opfsTaskDirAbsentAfterCleanup,
        driverCap,
        rawOutputs,
        tests,
        workerWarnings,
      });
      return;
    }

    throw new Error(`Unsupported worker phase: ${phase}`);
  } catch (err) {
    await closeAllHandles();
    // On failure, delete ONLY the task-scoped OPFS directory if this worker owns the pool.
    let failureCleanup = null;
    if (poolUtil) {
      try {
        failureCleanup = await poolUtil.removeVfs();
      } catch (cleanErr) {
        failureCleanup = `removeVfs_failed:${String(cleanErr?.message || cleanErr)}`;
      }
    }
    self.postMessage({
      ok: false,
      phase,
      stage,
      workerInstanceId,
      failureCleanup,
      workerWarnings,
      error: {
        name: err?.name || "Error",
        message: String(err?.message || err),
        stack: String(err?.stack || ""),
      },
    });
  }
});
