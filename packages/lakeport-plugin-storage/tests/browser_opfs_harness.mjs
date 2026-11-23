/**
 * Lakeport Storage Plugin — Hosted Browser SQLite-Wasm OPFS + Dedicated Worker Harness Helpers
 *
 * Pure, dependency-free helpers shared by the real Chromium runner (`test_browser_opfs_worker.mjs`)
 * and lightweight Node admission/control tests (`test_browser_opfs_admission.mjs`).
 *
 * Security & scope invariants:
 * - Refuses `/dev/shm` paths and symlink targets resolving into `/dev/shm`.
 * - Serves ONLY an explicit static allowlist of task/test/provider routes on `127.0.0.1:0`.
 * - Enforces COOP/COEP/CORP headers and exact MIME types (`application/wasm`, `text/javascript`).
 * - Fails closed on missing browser binary, missing Lean fixtures, missing provider files,
 *   main-thread spoofing, missing fresh-worker proof, missing OPFS VFS proof, zero/skipped tests,
 *   or inconsistent raw Lean-decoder outputs.
 */

import { createHash } from "node:crypto";
import { createServer } from "node:http";
import { existsSync, readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { dirname, join, resolve } from "node:path";

export const BROWSER_OPFS_REPORT_SCHEMA = "lakeport.storage-browser-opfs-report/1";
export const REQUIRED_PROVIDER_FILES = Object.freeze([
  "index.mjs",
  "sqlite3.wasm",
  "sqlite3-opfs-async-proxy.js",
]);

const EXPECTED_QV2_ROW = Object.freeze([
  { t: "int64", v: "9007199254740991" },
  { t: "int64", v: "9007199254740992" },
  { t: "int64", v: "9007199254740993" },
  { t: "int64", v: "-9223372036854775808" },
  { t: "int64", v: "9223372036854775807" },
  { t: "text", v: "hello" },
  { t: "blob", v: "AQID" },
  { t: "real", v: 3.5 },
  { t: "null" },
]);

const EXPECTED_TXV2_RESULTS = Object.freeze([
  { changes: "0", lastInsertRowId: "0" },
  { changes: "1", lastInsertRowId: "9223372036854775807" },
]);

const STANDARD_CHROME_PATHS = Object.freeze([
  "/usr/bin/google-chrome",
  "/usr/bin/google-chrome-stable",
  "/usr/bin/chromium",
  "/usr/bin/chromium-browser",
]);

const CHROME_PATH_NAMES = Object.freeze([
  "google-chrome",
  "google-chrome-stable",
  "chromium",
  "chromium-browser",
]);

function isUnderDevShm(absPath) {
  return absPath === "/dev/shm" || absPath.startsWith("/dev/shm/");
}

/**
 * Verify a directory path (and its deepest existing symlink-resolved ancestor) does not live in `/dev/shm`.
 */
export function assertDiskBackedDir(rawPath, { realpathSyncFn = realpathSync, existsSyncFn = existsSync } = {}) {
  if (typeof rawPath !== "string" || !rawPath.trim()) {
    throw new Error("Disk-backed scratch directory path must be a non-empty string");
  }
  const lexical = resolve(rawPath);
  if (isUnderDevShm(lexical)) {
    throw new Error(`Refusing /dev/shm scratch path: ${lexical}`);
  }
  let probe = lexical;
  while (true) {
    if (existsSyncFn(probe)) {
      const real = realpathSyncFn(probe);
      if (isUnderDevShm(real)) {
        throw new Error(`Refusing scratch path resolving into /dev/shm: ${lexical} -> ${real}`);
      }
      break;
    }
    const parent = dirname(probe);
    if (parent === probe) break;
    probe = parent;
  }
  return lexical;
}

/**
 * Locate an actual Chrome/Chromium binary deterministically.
 * An explicit env var (`LAKEPORT_CHROMIUM`, `CHROME_BIN`, `CHROMIUM_BIN`) fails closed if nonexistent.
 */
export function findChromiumBinary({
  env = process.env,
  existsSyncFn = existsSync,
  readdirSyncFn = readdirSync,
} = {}) {
  for (const key of ["LAKEPORT_CHROMIUM", "CHROME_BIN", "CHROMIUM_BIN"]) {
    const configured = env[key];
    if (configured !== undefined && configured !== "") {
      if (!existsSyncFn(configured)) {
        throw new Error(`Configured ${key} does not exist: ${configured}`);
      }
      return { binPath: configured, source: `env:${key}` };
    }
  }

  for (const candidate of STANDARD_CHROME_PATHS) {
    if (existsSyncFn(candidate)) {
      return { binPath: candidate, source: "standard-path" };
    }
  }

  const pathVar = env.PATH || "";
  for (const dir of pathVar.split(":").filter(Boolean)) {
    for (const name of CHROME_PATH_NAMES) {
      const candidate = join(dir, name);
      if (existsSyncFn(candidate)) {
        return { binPath: candidate, source: "PATH" };
      }
    }
  }

  const home = env.HOME || "";
  if (home) {
    const pwDir = join(home, ".cache/ms-playwright");
    if (existsSyncFn(pwDir)) {
      const dirs = readdirSyncFn(pwDir)
        .filter((d) => d.startsWith("chromium-"))
        .sort()
        .reverse();
      for (const d of dirs) {
        for (const rel of ["chrome-linux64/chrome", "chrome-linux/chrome"]) {
          const candidate = join(pwDir, d, rel);
          if (existsSyncFn(candidate)) {
            return { binPath: candidate, source: "playwright-cache" };
          }
        }
      }
    }
  }

  return null;
}

/**
 * Load and validate required Lean-emitted wire fixtures (`FIXTURE_QV2`, `FIXTURE_TXV2`).
 */
export function loadRequiredLeanFixtures(filePath) {
  if (typeof filePath !== "string" || !filePath.trim()) {
    throw new Error("LAKEPORT_LEAN_FIXTURES_FILE is required for browser OPFS acceptance");
  }
  const absPath = resolve(filePath);
  if (!existsSync(absPath) || !statSync(absPath).isFile()) {
    throw new Error(`Configured Lean fixtures path is not a file: ${absPath}`);
  }
  const map = Object.create(null);
  for (const raw of readFileSync(absPath, "utf8").split("\n")) {
    const line = raw.trim();
    const idx = line.indexOf("=");
    if (idx > 0 && line.startsWith("FIXTURE_")) {
      const key = line.slice(0, idx);
      if (Object.hasOwn(map, key)) {
        throw new Error(`Duplicate Lean fixture key: ${key}`);
      }
      map[key] = line.slice(idx + 1);
    }
  }
  for (const requiredKey of ["FIXTURE_QV2", "FIXTURE_TXV2"]) {
    if (!map[requiredKey]) {
      throw new Error(`Configured Lean fixtures file is missing ${requiredKey}`);
    }
    JSON.parse(map[requiredKey]);
  }
  return {
    FIXTURE_QV2: map.FIXTURE_QV2,
    FIXTURE_TXV2: map.FIXTURE_TXV2,
    ...(map.FIXTURE_QV1_SAFE53 ? { FIXTURE_QV1_SAFE53: map.FIXTURE_QV1_SAFE53 } : {}),
  };
}

function sha256Buffer(buf) {
  return createHash("sha256").update(buf).digest("hex");
}

/**
 * Verify all pinned browser provider files exist and compute their SHA256 hashes.
 */
export function resolvePinnedProviderDist(providerDistDir) {
  if (typeof providerDistDir !== "string" || !providerDistDir.trim()) {
    throw new Error("LAKEPORT_SQLITE_WASM_BROWSER_DIR is required (directory with index.mjs, sqlite3.wasm, sqlite3-opfs-async-proxy.js)");
  }
  const absDir = resolve(providerDistDir);
  const files = Object.create(null);
  const sha256 = Object.create(null);
  for (const rel of REQUIRED_PROVIDER_FILES) {
    const full = join(absDir, rel);
    if (!existsSync(full) || !statSync(full).isFile()) {
      throw new Error(`Pinned SQLite-Wasm browser provider file missing: ${full}`);
    }
    files[rel] = full;
    sha256[rel] = sha256Buffer(readFileSync(full));
  }
  return { dir: absDir, files, sha256 };
}

/**
 * Build an explicit static route allowlist (no arbitrary path traversal or filesystem browsing).
 */
export function createAllowedRouteTable({
  providerDist,
  storageWebDir,
  workerScriptPath,
  pageHtml,
  fixturesJson,
}) {
  const storagePath = join(resolve(storageWebDir), "storage.mjs");
  const driverPath = join(resolve(storageWebDir), "sqlite-wasm-driver.mjs");
  const workerPath = resolve(workerScriptPath);
  for (const required of [storagePath, driverPath, workerPath]) {
    if (!existsSync(required) || !statSync(required).isFile()) {
      throw new Error(`Required browser harness asset missing: ${required}`);
    }
  }
  const routes = new Map();
  routes.set("/", {
    contentType: "text/html; charset=utf-8",
    body: Buffer.from(pageHtml, "utf8"),
  });
  routes.set("/test/fixtures.json", {
    contentType: "application/json; charset=utf-8",
    body: Buffer.from(fixturesJson, "utf8"),
  });
  routes.set("/test/opfs_worker.mjs", {
    contentType: "text/javascript; charset=utf-8",
    body: readFileSync(workerPath),
  });
  routes.set("/native/web/storage.mjs", {
    contentType: "text/javascript; charset=utf-8",
    body: readFileSync(storagePath),
  });
  routes.set("/native/web/sqlite-wasm-driver.mjs", {
    contentType: "text/javascript; charset=utf-8",
    body: readFileSync(driverPath),
  });
  routes.set("/provider/index.mjs", {
    contentType: "text/javascript; charset=utf-8",
    body: readFileSync(providerDist.files["index.mjs"]),
  });
  routes.set("/provider/sqlite3.wasm", {
    contentType: "application/wasm",
    body: readFileSync(providerDist.files["sqlite3.wasm"]),
  });
  routes.set("/provider/sqlite3-opfs-async-proxy.js", {
    contentType: "text/javascript; charset=utf-8",
    body: readFileSync(providerDist.files["sqlite3-opfs-async-proxy.js"]),
  });
  return routes;
}

const ISOLATION_HEADERS = Object.freeze({
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
  "Cross-Origin-Opener-Policy": "same-origin",
  "Cross-Origin-Embedder-Policy": "require-corp",
  "Cross-Origin-Resource-Policy": "same-origin",
});

/**
 * Start a bounded loopback-only (`127.0.0.1:0`) HTTP server serving ONLY `routes`.
 */
export async function createBoundedLoopbackServer(routes) {
  const server = createServer((req, res) => {
    if (req.method !== "GET" && req.method !== "HEAD") {
      res.writeHead(405, { ...ISOLATION_HEADERS, "Content-Type": "text/plain; charset=utf-8" });
      res.end("Method Not Allowed");
      return;
    }
    let pathname;
    try {
      pathname = new URL(req.url || "/", "http://127.0.0.1").pathname;
    } catch {
      res.writeHead(400, { ...ISOLATION_HEADERS, "Content-Type": "text/plain; charset=utf-8" });
      res.end("Bad Request");
      return;
    }
    const entry = routes.get(pathname);
    if (!entry) {
      res.writeHead(404, { ...ISOLATION_HEADERS, "Content-Type": "text/plain; charset=utf-8" });
      res.end("Not Found");
      return;
    }
    res.writeHead(200, {
      ...ISOLATION_HEADERS,
      "Content-Type": entry.contentType,
      "Content-Length": String(entry.body.byteLength),
    });
    if (req.method === "HEAD") {
      res.end();
    } else {
      res.end(entry.body);
    }
  });

  await new Promise((resolveListen, rejectListen) => {
    server.once("error", rejectListen);
    server.listen(0, "127.0.0.1", () => {
      server.off("error", rejectListen);
      resolveListen();
    });
  });

  const addr = server.address();
  const baseUrl = `http://127.0.0.1:${addr.port}`;
  const close = () => new Promise((resolveClose) => {
    try { server.closeAllConnections?.(); } catch {}
    server.close(() => resolveClose());
  });
  return { server, baseUrl, port: addr.port, close };
}

/**
 * Generate the loopback HTML page that coordinates Worker1 -> terminate -> fresh Worker2.
 */
export function buildAcceptancePageHtml(runConfig) {
  const serializedConfig = JSON.stringify(runConfig).replace(/</g, "\\u003c");
  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>Lakeport Storage Browser OPFS + Dedicated Worker Acceptance</title>
</head>
<body>
  <pre id="status">starting</pre>
  <script type="module">
    const RUN_CONFIG = ${serializedConfig};
    const state = {
      done: false,
      stage: "init",
      error: null,
      workerErrors: [],
      result: null,
    };
    window.__lakeportBrowserOpfsState = state;
    const statusEl = document.getElementById("status");
    const setStage = (s) => {
      state.stage = s;
      statusEl.textContent = s;
    };

    function runWorkerPhase(phase, payload, timeoutMs) {
      return new Promise((resolvePhase, rejectPhase) => {
        const url = "/test/opfs_worker.mjs?phase=" + encodeURIComponent(String(phase)) + "&run=" + encodeURIComponent(RUN_CONFIG.runId);
        const worker = new Worker(url, { type: "module" });
        let settled = false;
        const finish = (err, value) => {
          if (settled) return;
          settled = true;
          clearTimeout(timer);
          try { worker.terminate(); } catch {}
          if (err) rejectPhase(err);
          else resolvePhase(value);
        };
        const timer = setTimeout(() => {
          finish(new Error("Worker phase " + phase + " timed out after " + timeoutMs + "ms"));
        }, timeoutMs);
        worker.addEventListener("error", (ev) => {
          const msg = ev.message || "Worker error event";
          state.workerErrors.push({ phase, message: msg, filename: ev.filename || "", lineno: ev.lineno || 0 });
          finish(new Error("Worker phase " + phase + " error: " + msg));
        });
        worker.addEventListener("messageerror", () => {
          const msg = "Worker phase " + phase + " messageerror";
          state.workerErrors.push({ phase, message: msg });
          finish(new Error(msg));
        });
        worker.addEventListener("message", (ev) => {
          const data = ev.data;
          if (!data || data.ok !== true) {
            const detail = data?.error?.message || JSON.stringify(data);
            finish(new Error("Worker phase " + phase + " failed at stage " + (data?.stage || "unknown") + ": " + detail));
            return;
          }
          finish(null, { ...data, terminatedByHost: true });
        });
        worker.postMessage({ phase, config: payload });
      });
    }

    (async () => {
      try {
        setStage("fetching_fixtures");
        const fixturesResp = await fetch("/test/fixtures.json", { credentials: "same-origin" });
        if (!fixturesResp.ok) throw new Error("Failed to fetch /test/fixtures.json: HTTP " + fixturesResp.status);
        const fixtures = await fixturesResp.json();

        const workerPayload = { ...RUN_CONFIG, fixtures };
        setStage("worker1_running");
        const worker1 = await runWorkerPhase(1, workerPayload, RUN_CONFIG.phaseTimeoutMs || 20000);
        setStage("worker1_terminated");

        setStage("worker2_running");
        const worker2 = await runWorkerPhase(2, workerPayload, RUN_CONFIG.phaseTimeoutMs || 20000);
        setStage("worker2_terminated");

        const rawOutputs = [...(worker1.rawOutputs || []), ...(worker2.rawOutputs || [])];
        const tests = [...(worker1.tests || []), ...(worker2.tests || [])];
        state.result = {
          crossOriginIsolated: Boolean(self.crossOriginIsolated),
          origin: String(self.location.origin),
          worker1,
          worker2,
          rawOutputs,
          tests,
          workerErrors: state.workerErrors,
        };
        setStage("done");
        state.done = true;
      } catch (err) {
        state.error = {
          name: err?.name || "Error",
          message: String(err?.message || err),
          stack: String(err?.stack || ""),
        };
        setStage("error: " + state.error.message);
        state.done = true;
      }
    })();
  </script>
</body>
</html>
`;
}

function deepJsonEqual(a, b) {
  return JSON.stringify(a) === JSON.stringify(b);
}

function assertCondition(cond, message) {
  if (!cond) throw new Error(`Browser OPFS admission rejected: ${message}`);
}

function validateWorkerMetadata(label, worker, expected) {
  assertCondition(worker && typeof worker === "object", `${label} report is missing`);
  assertCondition(worker.isWorkerGlobalScope === true, `${label} is not running in WorkerGlobalScope`);
  assertCondition(worker.isDedicatedWorkerGlobalScope === true, `${label} is not running in DedicatedWorkerGlobalScope`);
  assertCondition(worker.hasWindow === false, `${label} reports window present (main-thread spoofing rejected)`);
  assertCondition(worker.realmCtor === "DedicatedWorkerGlobalScope", `${label} realmCtor must be DedicatedWorkerGlobalScope`);
  assertCondition(typeof worker.workerInstanceId === "string" && worker.workerInstanceId.length >= 8, `${label} missing workerInstanceId`);
  assertCondition(typeof worker.sqliteModuleInstanceId === "string" && worker.sqliteModuleInstanceId.length >= 8, `${label} missing sqliteModuleInstanceId`);
  assertCondition(typeof worker.sqliteVersion === "string" && /^3\./.test(worker.sqliteVersion), `${label} invalid sqliteVersion`);
  assertCondition(worker.vfsName === expected.vfsName, `${label} vfsName mismatch (${worker.vfsName} !== ${expected.vfsName})`);
  assertCondition(worker.opfsDirectory === expected.opfsDirectory, `${label} opfsDirectory mismatch`);
  assertCondition(worker.vfsRegistered === true, `${label} VFS registration not verified`);
  assertCondition(Array.isArray(worker.vfsList) && worker.vfsList.includes(expected.vfsName), `${label} vfsList missing ${expected.vfsName}`);
  assertCondition(worker.terminatedByHost === true, `${label} was not terminated by host`);

  const cap = worker.driverCap;
  assertCondition(cap && typeof cap === "object", `${label} driverCap missing`);
  assertCondition(cap.available === true, `${label} driverCap.available !== true`);
  assertCondition(cap.backend === "sqlite-wasm-opfs-sahpool", `${label} driverCap.backend must be sqlite-wasm-opfs-sahpool`);
  assertCondition(cap.persistent === true, `${label} driverCap.persistent !== true`);
  assertCondition(cap.asyncWorker === true, `${label} driverCap.asyncWorker !== true`);
  assertCondition(cap.exactInt64 === true, `${label} driverCap.exactInt64 !== true`);
  assertCondition(cap.walSupported === false, `${label} driverCap.walSupported must remain conservative false`);
  assertCondition(cap.v1IntegerDomain === "safe53", `${label} driverCap.v1IntegerDomain must be safe53`);
  assertCondition(cap.capabilityProvenance === "driver_declared", `${label} capabilityProvenance must remain driver_declared`);
  assertCondition(deepJsonEqual(cap.supportedWireVersions, [1, 2]), `${label} supportedWireVersions must be [1, 2]`);
}

/**
 * Strictly admit or reject a completed browser OPFS + Dedicated Worker acceptance report.
 */
export function validateBrowserAcceptanceReport(report, expected = {}) {
  assertCondition(report && typeof report === "object", "report must be an object");
  assertCondition(report.schema === BROWSER_OPFS_REPORT_SCHEMA, `unexpected report schema '${report.schema}'`);
  assertCondition(report.browserExecuted === true, "browserExecuted must be true");
  assertCondition(report.leanFixtureInputsProvided === true, "leanFixtureInputsProvided must be true");
  assertCondition(report.skipped === 0, `skipped tests are refused (skipped=${report.skipped})`);
  assertCondition(Number.isInteger(report.total) && report.total >= 2, `nonzero test count required (total=${report.total})`);
  assertCondition(report.passed === report.total, `not all tests passed (${report.passed}/${report.total})`);
  assertCondition(Array.isArray(report.tests) && report.tests.length === report.total, "tests array length mismatch");
  for (const t of report.tests) {
    assertCondition(t && typeof t.name === "string" && t.name.length > 0 && t.pass === true && !t.skipped, `invalid or failed test entry: ${JSON.stringify(t)}`);
  }

  assertCondition(Array.isArray(report.pageErrors) && report.pageErrors.length === 0, `pageErrors non-empty: ${JSON.stringify(report.pageErrors)}`);
  assertCondition(Array.isArray(report.consoleErrors) && report.consoleErrors.length === 0, `consoleErrors non-empty: ${JSON.stringify(report.consoleErrors)}`);
  assertCondition(Array.isArray(report.workerErrors) && report.workerErrors.length === 0, `workerErrors non-empty: ${JSON.stringify(report.workerErrors)}`);

  assertCondition(report.browser && typeof report.browser.product === "string" && report.browser.product.length > 0, "browser.product missing");
  assertCondition(typeof report.browser.binaryPath === "string" && report.browser.binaryPath.length > 0, "browser.binaryPath missing");

  const expectedVfs = expected.vfsName || report.runConfig?.vfsName;
  const expectedOpfsDir = expected.opfsDirectory || report.runConfig?.opfsDirectory;
  const expectedDbFile = expected.dbFilePath || `/${expected.dbName || report.runConfig?.dbName || "lakeport_opfs_accept"}.sqlite3`;
  assertCondition(typeof expectedVfs === "string" && expectedVfs.length > 0, "expected vfsName missing");
  assertCondition(typeof expectedOpfsDir === "string" && expectedOpfsDir.startsWith("/lakeport-opfs-test-"), "opfsDirectory must use task-scoped /lakeport-opfs-test-* prefix");

  validateWorkerMetadata("worker1", report.worker1, { vfsName: expectedVfs, opfsDirectory: expectedOpfsDir });
  validateWorkerMetadata("worker2", report.worker2, { vfsName: expectedVfs, opfsDirectory: expectedOpfsDir });

  // Distinct fresh worker & fresh SQLite module instance proof.
  assertCondition(
    report.worker1.workerInstanceId !== report.worker2.workerInstanceId,
    "worker1 and worker2 must have distinct workerInstanceId values (no fresh-worker proof)"
  );
  assertCondition(
    report.worker1.sqliteModuleInstanceId !== report.worker2.sqliteModuleInstanceId,
    "worker1 and worker2 must have distinct sqliteModuleInstanceId values (no fresh Wasm module proof)"
  );

  // Worker1 pool release before termination.
  assertCondition(report.worker1.poolPausedBeforeTerminate === true, "worker1 did not pauseVfs() before terminate");
  assertCondition(report.worker1.poolPausedState === true, "worker1 poolUtil.isPaused() was not true after pauseVfs()");
  assertCondition(report.worker1.vfsUnregisteredAfterPause === true, "worker1 VFS remained registered after pauseVfs()");
  assertCondition(
    Array.isArray(report.worker1.postClosePoolFiles) && report.worker1.postClosePoolFiles.includes(expectedDbFile),
    `worker1 postClosePoolFiles missing ${expectedDbFile}`
  );

  // Worker2 fresh reopen persistence & behavioral assertions.
  assertCondition(
    Array.isArray(report.worker2.preOpenPoolFiles) && report.worker2.preOpenPoolFiles.includes(expectedDbFile),
    `worker2 preOpenPoolFiles missing persisted DB ${expectedDbFile} before SQLite open`
  );
  assertCondition(report.worker2.persistedSentinelMatched === true, "worker2 persisted sentinel row did not match");
  assertCondition(report.worker2.persistedLeanRowsMatched === true, "worker2 persisted Lean rows did not match");
  assertCondition(report.worker2.persistedMigrationVersion === 2, `worker2 persistedMigrationVersion must be 2 (got ${report.worker2.persistedMigrationVersion})`);
  assertCondition(report.worker2.readOnlyEnforcementVerified === true, "worker2 readOnly enforcement not verified");
  assertCondition(report.worker2.v1Safe53RejectionVerified === true, "worker2 V1 safe53 rejection not verified");
  assertCondition(report.worker2.v1RollbackVerified === true, "worker2 V1 rollback not verified");

  // Scoped OPFS cleanup proof.
  assertCondition(report.worker2.opfsCleanupRemoved === true, "worker2 poolUtil.removeVfs() did not return true");
  assertCondition(report.worker2.vfsUnregisteredAfterCleanup === true, "worker2 VFS remained registered after removeVfs()");
  assertCondition(report.worker2.opfsTaskDirAbsentAfterCleanup === true, "worker2 task OPFS directory still present after cleanup");

  // Raw Lean-decoder outputs consistency check.
  assertCondition(Array.isArray(report.rawOutputs) && report.rawOutputs.length >= 6, "rawOutputs must contain at least 6 verified protocol lines");
  let capCount = 0;
  let qv2Count = 0;
  let txv2Count = 0;
  let migv2Count = 0;
  for (const line of report.rawOutputs) {
    assertCondition(typeof line === "string" && line.length > 0 && !line.includes("\n"), "rawOutputs line must be a non-empty single line");
    if (line.startsWith("CAP_V2=")) {
      const cap = JSON.parse(line.slice("CAP_V2=".length));
      assertCondition(
        cap.available === true &&
        cap.persistent === true &&
        cap.asyncWorker === true &&
        cap.exactInt64 === true &&
        cap.walSupported === false &&
        cap.backend === "sqlite-wasm-opfs-sahpool" &&
        cap.sqliteVersion === report.worker1.sqliteVersion,
        `inconsistent CAP_V2 raw output: ${line}`
      );
      capCount++;
    } else if (line.startsWith("REAL_SQLITE_QV2=")) {
      const res = JSON.parse(line.slice("REAL_SQLITE_QV2=".length));
      assertCondition(
        Array.isArray(res.rows) && res.rows.length === 1 && deepJsonEqual(res.rows[0], EXPECTED_QV2_ROW),
        `inconsistent REAL_SQLITE_QV2 raw output: ${line}`
      );
      qv2Count++;
    } else if (line.startsWith("REAL_SQLITE_TXV2=")) {
      const res = JSON.parse(line.slice("REAL_SQLITE_TXV2=".length));
      assertCondition(
        Array.isArray(res.results) && deepJsonEqual(res.results, EXPECTED_TXV2_RESULTS),
        `inconsistent REAL_SQLITE_TXV2 raw output: ${line}`
      );
      txv2Count++;
    } else if (line.startsWith("REAL_SQLITE_MIGV2=")) {
      const res = JSON.parse(line.slice("REAL_SQLITE_MIGV2=".length));
      assertCondition(
        res.previousVersion === 0 && res.currentVersion === 2 && deepJsonEqual(res.appliedVersions, [1, 2]),
        `inconsistent REAL_SQLITE_MIGV2 raw output: ${line}`
      );
      migv2Count++;
    } else {
      throw new Error(`Browser OPFS admission rejected: unrecognized rawOutputs prefix in '${line.slice(0, 32)}'`);
    }
  }
  assertCondition(capCount >= 2, `expected >= 2 CAP_V2 lines (Worker1+Worker2), got ${capCount}`);
  assertCondition(qv2Count >= 2, `expected >= 2 REAL_SQLITE_QV2 lines (Worker1+Worker2), got ${qv2Count}`);
  assertCondition(txv2Count >= 1, `expected >= 1 REAL_SQLITE_TXV2 line, got ${txv2Count}`);
  assertCondition(migv2Count >= 1, `expected >= 1 REAL_SQLITE_MIGV2 line, got ${migv2Count}`);

  if (expected.rawOutputsText !== undefined) {
    const serialized = `${report.rawOutputs.join("\n")}\n`;
    assertCondition(
      expected.rawOutputsText === serialized,
      "rawOutputsText file contents do not match report.rawOutputs"
    );
  }

  return { ok: true, counts: { capCount, qv2Count, txv2Count, migv2Count, totalRawLines: report.rawOutputs.length } };
}
