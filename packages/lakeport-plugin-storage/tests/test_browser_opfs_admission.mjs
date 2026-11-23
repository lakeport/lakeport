/**
 * Lakeport Storage Plugin — Lightweight Browser OPFS Harness Admission & Negative Control Tests
 *
 * Pure Node.js `--test` doubles only: NO Chrome/Chromium launch, NO real Wasm engine run,
 * NO Lean compilation. All scratch directories live under disk-backed `TMPDIR` (never `/dev/shm`).
 */

import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

import {
  assertDiskBackedDir,
  BROWSER_OPFS_REPORT_SCHEMA,
  buildAcceptancePageHtml,
  createAllowedRouteTable,
  createBoundedLoopbackServer,
  findChromiumBinary,
  loadRequiredLeanFixtures,
  resolvePinnedProviderDist,
  validateBrowserAcceptanceReport,
} from "./browser_opfs_harness.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const STORAGE_WEB_DIR = resolve(HERE, "../native/web");
const WORKER_SCRIPT_PATH = resolve(HERE, "browser_opfs_worker.mjs");
const RUNNER_SCRIPT_PATH = resolve(HERE, "test_browser_opfs_worker.mjs");

function makeScratchDir(prefix) {
  const base = assertDiskBackedDir(process.env.TMPDIR || tmpdir());
  mkdirSync(base, { recursive: true });
  return mkdtempSync(join(base, prefix));
}

function validSyntheticReport() {
  const vfsName = "lakeport_opfs_syn_1";
  const opfsDirectory = "/lakeport-opfs-test-syn_1";
  const dbName = "lakeport_opfs_accept";
  const dbFilePath = `/${dbName}.sqlite3`;
  const capObj = {
    available: true,
    backend: "sqlite-wasm-opfs-sahpool",
    sqliteVersion: "3.54.1",
    walSupported: false,
    persistent: true,
    asyncWorker: true,
    exactInt64: true,
    v1IntegerDomain: "safe53",
    supportedWireVersions: [1, 2],
    capabilityProvenance: "driver_declared",
    unavailabilityReason: "",
    note: "Synthetic double report (not a real browser run)",
  };
  const capRaw = JSON.stringify(capObj);
  const qv2Raw = JSON.stringify({
    columns: ["c0", "c1", "c2", "c3", "c4", "c5", "c6", "c7", "c8"],
    rows: [[
      { t: "int64", v: "9007199254740991" },
      { t: "int64", v: "9007199254740992" },
      { t: "int64", v: "9007199254740993" },
      { t: "int64", v: "-9223372036854775808" },
      { t: "int64", v: "9223372036854775807" },
      { t: "text", v: "hello" },
      { t: "blob", v: "AQID" },
      { t: "real", v: 3.5 },
      { t: "null" },
    ]],
  });
  const txv2Raw = JSON.stringify({
    results: [
      { changes: "0", lastInsertRowId: "0" },
      { changes: "1", lastInsertRowId: "9223372036854775807" },
    ],
  });
  const migv2Raw = JSON.stringify({
    previousVersion: 0,
    currentVersion: 2,
    appliedVersions: [1, 2],
  });

  const rawOutputs = [
    `CAP_V2=${capRaw}`,
    `REAL_SQLITE_QV2=${qv2Raw}`,
    `REAL_SQLITE_TXV2=${txv2Raw}`,
    `REAL_SQLITE_MIGV2=${migv2Raw}`,
    `CAP_V2=${capRaw}`,
    `REAL_SQLITE_QV2=${qv2Raw}`,
  ];

  return {
    schema: BROWSER_OPFS_REPORT_SCHEMA,
    browserExecuted: true,
    leanFixtureInputsProvided: true,
    passed: 2,
    skipped: 0,
    total: 2,
    browser: {
      binaryPath: "/usr/bin/google-chrome",
      binarySource: "standard-path",
      cliVersion: "Google Chrome 130.0.0.0",
      product: "HeadlessChrome/130.0.0.0",
    },
    runConfig: { runId: "syn_1", vfsName, opfsDirectory, dbName, runToken: "tok-1" },
    origin: "http://127.0.0.1:41234",
    crossOriginIsolated: true,
    worker1: {
      workerInstanceId: "worker-11111111",
      sqliteModuleInstanceId: "sqlite-mod-11111111",
      isWorkerGlobalScope: true,
      isDedicatedWorkerGlobalScope: true,
      hasWindow: false,
      realmCtor: "DedicatedWorkerGlobalScope",
      sqliteVersion: "3.54.1",
      vfsName,
      opfsDirectory,
      vfsRegistered: true,
      vfsList: ["unix", vfsName],
      preOpenPoolFiles: [],
      postClosePoolFiles: [dbFilePath],
      poolPausedBeforeTerminate: true,
      poolPausedState: true,
      vfsUnregisteredAfterPause: true,
      terminatedByHost: true,
      driverCap: { ...capObj },
    },
    worker2: {
      workerInstanceId: "worker-22222222",
      sqliteModuleInstanceId: "sqlite-mod-22222222",
      isWorkerGlobalScope: true,
      isDedicatedWorkerGlobalScope: true,
      hasWindow: false,
      realmCtor: "DedicatedWorkerGlobalScope",
      sqliteVersion: "3.54.1",
      vfsName,
      opfsDirectory,
      vfsRegistered: true,
      vfsList: ["unix", vfsName],
      preOpenPoolFiles: [dbFilePath],
      persistedSentinelMatched: true,
      persistedLeanRowsMatched: true,
      persistedMigrationVersion: 2,
      readOnlyEnforcementVerified: true,
      v1Safe53RejectionVerified: true,
      v1RollbackVerified: true,
      opfsCleanupRemoved: true,
      vfsUnregisteredAfterCleanup: true,
      opfsTaskDirAbsentAfterCleanup: true,
      terminatedByHost: true,
      driverCap: { ...capObj },
    },
    rawOutputs,
    tests: [
      { name: "worker1: synthetic", pass: true },
      { name: "worker2: synthetic", pass: true },
    ],
    pageErrors: [],
    consoleErrors: [],
    workerErrors: [],
  };
}

test("assertDiskBackedDir refuses /dev/shm and symlinks targeting /dev/shm", () => {
  assert.throws(() => assertDiskBackedDir(""), /non-empty string/);
  assert.throws(() => assertDiskBackedDir("/dev/shm"), /Refusing \/dev\/shm/);
  assert.throws(() => assertDiskBackedDir("/dev/shm/lakeport-profile"), /Refusing \/dev\/shm/);

  const scratch = makeScratchDir("disk-check-");
  try {
    const linkPath = join(scratch, "shm-link");
    symlinkSync("/dev/shm", linkPath);
    assert.throws(() => assertDiskBackedDir(join(linkPath, "nested-profile")), /resolving into \/dev\/shm/);
    assert.equal(assertDiskBackedDir(join(scratch, "ok-subdir")), join(scratch, "ok-subdir"));
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
});

test("findChromiumBinary fails closed on nonexistent explicit env and resolves deterministically", () => {
  assert.throws(
    () => findChromiumBinary({
      env: { LAKEPORT_CHROMIUM: "/nonexistent/chrome" },
      existsSyncFn: (p) => p === "/usr/bin/google-chrome",
    }),
    /Configured LAKEPORT_CHROMIUM does not exist/
  );
  assert.deepEqual(
    findChromiumBinary({
      env: { CHROME_BIN: "/opt/chrome" },
      existsSyncFn: (p) => p === "/opt/chrome",
    }),
    { binPath: "/opt/chrome", source: "env:CHROME_BIN" }
  );
  assert.deepEqual(
    findChromiumBinary({
      env: {},
      existsSyncFn: (p) => p === "/usr/bin/google-chrome",
    }),
    { binPath: "/usr/bin/google-chrome", source: "standard-path" }
  );
  assert.deepEqual(
    findChromiumBinary({
      env: { PATH: "/custom/bin" },
      existsSyncFn: (p) => p === "/custom/bin/chromium",
    }),
    { binPath: "/custom/bin/chromium", source: "PATH" }
  );
  assert.equal(findChromiumBinary({ env: {}, existsSyncFn: () => false }), null);
});

test("loadRequiredLeanFixtures and resolvePinnedProviderDist enforce required inputs", () => {
  const scratch = makeScratchDir("fixtures-provider-");
  try {
    assert.throws(() => loadRequiredLeanFixtures(""), /required/);
    assert.throws(() => loadRequiredLeanFixtures(join(scratch, "missing.txt")), /not a file/);

    const badFixtures = join(scratch, "bad.txt");
    writeFileSync(badFixtures, 'FIXTURE_QV2={"handleId":"H1"}\n', "utf8");
    assert.throws(() => loadRequiredLeanFixtures(badFixtures), /missing FIXTURE_TXV2/);

    const dupFixtures = join(scratch, "dup.txt");
    writeFileSync(dupFixtures, 'FIXTURE_QV2={}\nFIXTURE_QV2={}\nFIXTURE_TXV2={}\n', "utf8");
    assert.throws(() => loadRequiredLeanFixtures(dupFixtures), /Duplicate Lean fixture/);

    const okFixtures = join(scratch, "ok.txt");
    writeFileSync(okFixtures, 'FIXTURE_QV2={"handleId":"H1"}\nFIXTURE_TXV2={"handleId":"H1"}\n', "utf8");
    const parsed = loadRequiredLeanFixtures(okFixtures);
    assert.equal(parsed.FIXTURE_QV2, '{"handleId":"H1"}');

    const distDir = join(scratch, "dist");
    mkdirSync(distDir);
    writeFileSync(join(distDir, "index.mjs"), "export default () => {};\n");
    writeFileSync(join(distDir, "sqlite3.wasm"), Buffer.from([0x00, 0x61, 0x73, 0x6d]));
    assert.throws(() => resolvePinnedProviderDist(distDir), /sqlite3-opfs-async-proxy\.js/);
    writeFileSync(join(distDir, "sqlite3-opfs-async-proxy.js"), "// proxy\n");
    const resolved = resolvePinnedProviderDist(distDir);
    assert.match(resolved.sha256["sqlite3.wasm"], /^[0-9a-f]{64}$/);
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
});

test("loopback server enforces allowlist, COOP/COEP/CORP, Wasm MIME, and method limits", async () => {
  const scratch = makeScratchDir("loopback-");
  let loopback = null;
  try {
    const distDir = join(scratch, "dist");
    mkdirSync(distDir);
    writeFileSync(join(distDir, "index.mjs"), "export default function init() {}\n");
    writeFileSync(join(distDir, "sqlite3.wasm"), Buffer.from([0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]));
    writeFileSync(join(distDir, "sqlite3-opfs-async-proxy.js"), "// proxy\n");
    const providerDist = resolvePinnedProviderDist(distDir);
    const pageHtml = buildAcceptancePageHtml({ runId: "r1", vfsName: "v1", opfsDirectory: "/lakeport-opfs-test-r1", dbName: "db" });
    const routes = createAllowedRouteTable({
      providerDist,
      storageWebDir: STORAGE_WEB_DIR,
      workerScriptPath: WORKER_SCRIPT_PATH,
      pageHtml,
      fixturesJson: JSON.stringify({ FIXTURE_QV2: "{}", FIXTURE_TXV2: "{}" }),
    });
    loopback = await createBoundedLoopbackServer(routes);

    const wasmResp = await fetch(`${loopback.baseUrl}/provider/sqlite3.wasm`);
    assert.equal(wasmResp.status, 200);
    assert.equal(wasmResp.headers.get("content-type"), "application/wasm");
    assert.equal(wasmResp.headers.get("cross-origin-opener-policy"), "same-origin");
    assert.equal(wasmResp.headers.get("cross-origin-embedder-policy"), "require-corp");
    assert.equal(wasmResp.headers.get("cross-origin-resource-policy"), "same-origin");
    assert.equal(wasmResp.headers.get("cache-control"), "no-store");

    const workerResp = await fetch(`${loopback.baseUrl}/test/opfs_worker.mjs?phase=1&run=r1`);
    assert.equal(workerResp.status, 200);
    assert.equal(workerResp.headers.get("content-type"), "text/javascript; charset=utf-8");

    const proxyResp = await fetch(`${loopback.baseUrl}/provider/sqlite3-opfs-async-proxy.js?vfs=opfs`);
    assert.equal(proxyResp.status, 200);
    assert.equal(proxyResp.headers.get("content-type"), "text/javascript; charset=utf-8");

    // Traversal and unlisted paths are refused with 404.
    for (const denied of ["/provider/node.mjs", "/../package.json", "/etc/passwd", "/native/web/unknown.mjs"]) {
      const resp = await fetch(`${loopback.baseUrl}${denied}`);
      assert.equal(resp.status, 404, denied);
    }
    const postResp = await fetch(`${loopback.baseUrl}/`, { method: "POST" });
    assert.equal(postResp.status, 405);
  } finally {
    if (loopback) await loopback.close();
    rmSync(scratch, { recursive: true, force: true });
  }
});

test("validateBrowserAcceptanceReport admits complete double and rejects missing fresh-worker/OPFS/cleanup/raw consistency", () => {
  const base = validSyntheticReport();
  const baseText = `${base.rawOutputs.join("\n")}\n`;
  const admitted = validateBrowserAcceptanceReport(base, { rawOutputsText: baseText });
  assert.equal(admitted.ok, true);
  assert.equal(admitted.counts.totalRawLines, 6);

  const mutations = [
    ["not executed", (r) => { r.browserExecuted = false; }, /browserExecuted/],
    ["missing Lean fixtures", (r) => { r.leanFixtureInputsProvided = false; }, /leanFixtureInputsProvided/],
    ["zero tests", (r) => { r.total = 0; r.passed = 0; r.tests = []; }, /nonzero test count/],
    ["skipped test", (r) => { r.skipped = 1; }, /skipped tests are refused/],
    ["failing test", (r) => { r.tests[0].pass = false; }, /invalid or failed test entry/],
    ["main-thread spoofing (hasWindow)", (r) => { r.worker1.hasWindow = true; }, /main-thread spoofing/],
    ["main-thread spoofing (not WorkerGlobalScope)", (r) => { r.worker2.isWorkerGlobalScope = false; }, /WorkerGlobalScope/],
    ["same workerInstanceId (no fresh worker)", (r) => { r.worker2.workerInstanceId = r.worker1.workerInstanceId; }, /distinct workerInstanceId/],
    ["same sqliteModuleInstanceId", (r) => { r.worker2.sqliteModuleInstanceId = r.worker1.sqliteModuleInstanceId; }, /distinct sqliteModuleInstanceId/],
    ["worker1 not paused before terminate", (r) => { r.worker1.poolPausedBeforeTerminate = false; }, /pauseVfs/],
    ["worker1 not terminated by host", (r) => { r.worker1.terminatedByHost = false; }, /terminated by host/],
    ["missing OPFS DB before worker2 open", (r) => { r.worker2.preOpenPoolFiles = []; }, /preOpenPoolFiles missing persisted DB/],
    ["memory backend spoofed", (r) => { r.worker1.driverCap.backend = "sqlite-wasm-memory"; }, /sqlite-wasm-opfs-sahpool/],
    ["persistent false", (r) => { r.worker1.driverCap.persistent = false; }, /persistent !== true/],
    ["untested WAL claimed", (r) => { r.worker1.driverCap.walSupported = true; }, /walSupported must remain conservative false/],
    ["non-task OPFS directory", (r) => { r.runConfig.opfsDirectory = "/"; r.worker1.opfsDirectory = "/"; r.worker2.opfsDirectory = "/"; }, /task-scoped/],
    ["sentinel mismatch", (r) => { r.worker2.persistedSentinelMatched = false; }, /persisted sentinel/],
    ["readOnly not verified", (r) => { r.worker2.readOnlyEnforcementVerified = false; }, /readOnly enforcement/],
    ["OPFS cleanup not removed", (r) => { r.worker2.opfsCleanupRemoved = false; }, /removeVfs/],
    ["OPFS task dir left behind", (r) => { r.worker2.opfsTaskDirAbsentAfterCleanup = false; }, /still present after cleanup/],
    ["page error present", (r) => { r.pageErrors = ["Uncaught Error"]; }, /pageErrors non-empty/],
    ["console error present", (r) => { r.consoleErrors = ["Failed to load wasm"]; }, /consoleErrors non-empty/],
    ["worker error present", (r) => { r.workerErrors = [{ phase: 1, message: "boom" }]; }, /workerErrors non-empty/],
    ["missing raw TXV2", (r) => { r.rawOutputs = r.rawOutputs.filter((l) => !l.startsWith("REAL_SQLITE_TXV2=")); }, /at least 6|REAL_SQLITE_TXV2/],
    ["tampered raw QV2 row", (r) => { r.rawOutputs[1] = r.rawOutputs[1].replace("9007199254740993", "9007199254740992"); }, /inconsistent REAL_SQLITE_QV2/],
  ];

  for (const [label, mutate, pattern] of mutations) {
    const copy = structuredClone(base);
    mutate(copy);
    assert.throws(() => validateBrowserAcceptanceReport(copy), pattern, `expected rejection for: ${label}`);
  }

  // Raw file mismatch rejected.
  assert.throws(
    () => validateBrowserAcceptanceReport(base, { rawOutputsText: `${baseText}CAP_V2={}\n` }),
    /do not match report\.rawOutputs/
  );
});

test("runner CLI fails closed pre-flight without launching a browser on missing inputs or /dev/shm", () => {
  const scratch = makeScratchDir("cli-preflight-");
  try {
    const distDir = join(scratch, "dist");
    mkdirSync(distDir);
    writeFileSync(join(distDir, "index.mjs"), "");
    writeFileSync(join(distDir, "sqlite3.wasm"), "");
    writeFileSync(join(distDir, "sqlite3-opfs-async-proxy.js"), "");
    const fixturesFile = join(scratch, "fixtures.txt");
    writeFileSync(fixturesFile, 'FIXTURE_QV2={"handleId":"H1"}\nFIXTURE_TXV2={"handleId":"H1"}\n');

    // 1. Missing provider dir
    const r1 = spawnSync(process.execPath, [RUNNER_SCRIPT_PATH], {
      env: { ...process.env, LAKEPORT_SQLITE_WASM_BROWSER_DIR: "", LAKEPORT_LEAN_FIXTURES_FILE: fixturesFile },
      encoding: "utf8",
      timeout: 5000,
    });
    assert.equal(r1.status, 1);
    assert.match(r1.stderr, /LAKEPORT_SQLITE_WASM_BROWSER_DIR is required/);

    // 2. /dev/shm profile root refused before browser detection
    const r2 = spawnSync(process.execPath, [RUNNER_SCRIPT_PATH], {
      env: {
        ...process.env,
        LAKEPORT_SQLITE_WASM_BROWSER_DIR: distDir,
        LAKEPORT_LEAN_FIXTURES_FILE: fixturesFile,
        LAKEPORT_BROWSER_PROFILE_ROOT: "/dev/shm/forbidden-chrome",
      },
      encoding: "utf8",
      timeout: 5000,
    });
    assert.equal(r2.status, 1);
    assert.match(r2.stderr, /Refusing \/dev\/shm/);

    // 3. Explicit nonexistent Chrome binary fails closed
    const r3 = spawnSync(process.execPath, [RUNNER_SCRIPT_PATH], {
      env: {
        ...process.env,
        LAKEPORT_SQLITE_WASM_BROWSER_DIR: distDir,
        LAKEPORT_LEAN_FIXTURES_FILE: fixturesFile,
        LAKEPORT_BROWSER_PROFILE_ROOT: scratch,
        LAKEPORT_CHROMIUM: "/nonexistent/chrome-binary",
      },
      encoding: "utf8",
      timeout: 5000,
    });
    assert.equal(r3.status, 1);
    assert.match(r3.stderr, /Configured LAKEPORT_CHROMIUM does not exist/);
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
});
