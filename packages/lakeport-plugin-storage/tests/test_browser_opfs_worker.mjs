/**
 * Lakeport Storage Plugin — Hosted Headless Chromium SQLite-Wasm OPFS + Dedicated Worker Acceptance Runner
 *
 * Executes actual production `native/web/storage.mjs` + `native/web/sqlite-wasm-driver.mjs` against
 * the pinned official `@sqlite.org/sqlite-wasm` browser ESM/Wasm build inside real Chromium Dedicated
 * Workers using an actual OPFS SAHPool VFS (`installOpfsSAHPoolVfs`), consuming Lean-emitted wire
 * fixtures (`FIXTURE_QV2`, `FIXTURE_TXV2`) and emitting raw Lean-decoder output lines
 * (`CAP_V2`, `REAL_SQLITE_QV2`, `REAL_SQLITE_TXV2`, `REAL_SQLITE_MIGV2`).
 *
 * Scope bounds:
 * - Browser storage-component acceptance in headless Chromium on Linux only.
 * - Not full app/GUI, physical-device, Safari/Firefox, WAL, crash-durability/security, or all-platform proof.
 * - Fails explicitly on missing Chrome/Chromium, missing pinned provider files, missing Lean fixtures,
 *   `/dev/shm` scratch paths, zero/skipped tests, main-thread execution, or failed cross-worker persistence.
 */

import { execFileSync, spawn } from "node:child_process";
import { randomBytes } from "node:crypto";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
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

class CdpConnection {
  constructor(ws) {
    this.ws = ws;
    this.nextId = 1;
    this.pending = new Map();
    this.eventListeners = new Set();
    ws.addEventListener("message", (ev) => {
      const msg = JSON.parse(String(ev.data));
      if (typeof msg.id === "number") {
        const slot = this.pending.get(msg.id);
        if (!slot) return;
        this.pending.delete(msg.id);
        clearTimeout(slot.timer);
        if (msg.error) {
          slot.reject(new Error(`CDP ${slot.method} failed: ${msg.error.message} (${msg.error.code})`));
        } else {
          slot.resolve(msg.result);
        }
      } else if (msg.method) {
        for (const fn of this.eventListeners) fn(msg);
      }
    });
    ws.addEventListener("close", () => {
      for (const slot of this.pending.values()) {
        clearTimeout(slot.timer);
        slot.reject(new Error(`CDP connection closed while awaiting ${slot.method}`));
      }
      this.pending.clear();
    });
  }

  send(method, params = {}, sessionId = undefined, timeoutMs = 15000) {
    const id = this.nextId++;
    const payload = sessionId ? { id, method, params, sessionId } : { id, method, params };
    return new Promise((resolvePromise, rejectPromise) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        rejectPromise(new Error(`CDP ${method} timed out after ${timeoutMs}ms`));
      }, timeoutMs);
      this.pending.set(id, { resolve: resolvePromise, reject: rejectPromise, method, timer });
      this.ws.send(JSON.stringify(payload));
    });
  }

  onEvent(fn) {
    this.eventListeners.add(fn);
    return () => this.eventListeners.delete(fn);
  }

  close() {
    try { this.ws.close(); } catch {}
  }
}

async function launchHeadlessChromium(binPath, userDataDir, startupTimeoutMs = 15000) {
  const args = [
    "--headless=new",
    "--no-sandbox",
    "--disable-gpu",
    "--disable-dev-shm-usage",
    "--disable-background-networking",
    "--disable-default-apps",
    "--disable-extensions",
    "--disable-sync",
    "--metrics-recording-only",
    "--no-first-run",
    "--remote-debugging-port=0",
    `--user-data-dir=${userDataDir}`,
    "about:blank",
  ];

  const proc = spawn(binPath, args, { stdio: ["ignore", "ignore", "pipe"] });
  let stderrBuf = "";

  const killChild = async () => {
    if (proc.exitCode !== null) return;
    await new Promise((done) => {
      const killTimer = setTimeout(() => {
        try { proc.kill("SIGKILL"); } catch {}
        done();
      }, 3000);
      proc.once("exit", () => { clearTimeout(killTimer); done(); });
      try { proc.kill("SIGTERM"); } catch {}
    });
  };

  let wsUrl;
  try {
    wsUrl = await new Promise((resolveUrl, rejectUrl) => {
      const timer = setTimeout(() => {
        rejectUrl(new Error(`Timed out after ${startupTimeoutMs}ms waiting for Chromium DevTools URL.\nstderr:\n${stderrBuf}`));
      }, startupTimeoutMs);

      proc.once("error", (err) => {
        clearTimeout(timer);
        rejectUrl(new Error(`Failed to spawn Chromium (${binPath}): ${err.message}`));
      });
      proc.once("exit", (code, sig) => {
        clearTimeout(timer);
        rejectUrl(new Error(`Chromium exited prematurely (code=${code}, sig=${sig}).\nstderr:\n${stderrBuf}`));
      });
      proc.stderr.on("data", (chunk) => {
        stderrBuf += chunk.toString("utf8");
        const m = stderrBuf.match(/DevTools listening on (ws:\/\/[^\s]+)/);
        if (m) {
          clearTimeout(timer);
          resolveUrl(m[1]);
        }
      });
    });
  } catch (err) {
    await killChild();
    throw err;
  }

  const ws = new WebSocket(wsUrl);
  try {
    await new Promise((resolveOpen, rejectOpen) => {
      const timer = setTimeout(() => rejectOpen(new Error("Timed out opening CDP WebSocket")), 10000);
      ws.addEventListener("open", () => { clearTimeout(timer); resolveOpen(); }, { once: true });
      ws.addEventListener("error", (err) => { clearTimeout(timer); rejectOpen(err); }, { once: true });
    });
  } catch (err) {
    try { ws.close(); } catch {}
    await killChild();
    throw err;
  }

  const cdp = new CdpConnection(ws);
  const version = await cdp.send("Browser.getVersion");

  const close = async () => {
    try { await cdp.send("Browser.close", {}, undefined, 5000); } catch {}
    cdp.close();
    await killChild();
  };

  return { proc, cdp, version, close, getStderr: () => stderrBuf };
}

function getCliVersion(binPath) {
  try {
    return execFileSync(binPath, ["--version"], { encoding: "utf8", timeout: 5000 }).trim();
  } catch {
    return "";
  }
}

async function main() {
  const providerDistDir = process.env.LAKEPORT_SQLITE_WASM_BROWSER_DIR || "";
  const fixturesPath = process.env.LAKEPORT_LEAN_FIXTURES_FILE || "";
  const outputsFile = process.env.LAKEPORT_BROWSER_OUTPUTS_FILE || "";
  const reportFile = process.env.LAKEPORT_BROWSER_REPORT_FILE || "";
  const rawTimeout = Number(process.env.LAKEPORT_BROWSER_TIMEOUT_MS || "45000");
  const totalTimeoutMs = Number.isFinite(rawTimeout) && rawTimeout >= 5000 && rawTimeout <= 55000 ? rawTimeout : 45000;

  // Fail closed on pre-flight requirements before starting any server or browser.
  const providerDist = resolvePinnedProviderDist(providerDistDir);
  const fixtures = loadRequiredLeanFixtures(fixturesPath);
  const profileBaseRaw = process.env.LAKEPORT_BROWSER_PROFILE_ROOT || process.env.TMPDIR || "";
  const profileBase = assertDiskBackedDir(profileBaseRaw);
  const chrome = findChromiumBinary();
  if (!chrome) {
    throw new Error(
      "No Chrome/Chromium binary found (checked LAKEPORT_CHROMIUM/CHROME_BIN/CHROMIUM_BIN, /usr/bin/{google-chrome,chromium*}, PATH, and Playwright cache); browser OPFS acceptance cannot run"
    );
  }
  const cliVersion = getCliVersion(chrome.binPath);

  const runId = `${Date.now().toString(36)}_${randomBytes(4).toString("hex")}`;
  const runConfig = {
    runId,
    vfsName: `lakeport_opfs_${runId}`,
    opfsDirectory: `/lakeport-opfs-test-${runId}`,
    dbName: "lakeport_opfs_accept",
    runToken: `lakeport-opfs-sentinel-${runId}`,
    phaseTimeoutMs: Math.min(20000, Math.floor(totalTimeoutMs / 2) - 1000),
  };

  mkdirSync(profileBase, { recursive: true });
  const userDataDir = mkdtempSync(join(profileBase, "lakeport-chrome-opfs-"));
  const pageHtml = buildAcceptancePageHtml(runConfig);
  const routes = createAllowedRouteTable({
    providerDist,
    storageWebDir: STORAGE_WEB_DIR,
    workerScriptPath: WORKER_SCRIPT_PATH,
    pageHtml,
    fixturesJson: JSON.stringify(fixtures),
  });

  let loopback = null;
  let browser = null;
  let targetId = null;
  let cleanupStarted = false;

  const cleanup = async () => {
    if (cleanupStarted) return;
    cleanupStarted = true;
    if (browser && targetId) {
      try { await browser.cdp.send("Target.closeTarget", { targetId }, undefined, 3000); } catch {}
    }
    if (browser) {
      await browser.close();
      browser = null;
    }
    if (loopback) {
      await loopback.close();
      loopback = null;
    }
    for (let i = 0; i < 5; i++) {
      try {
        rmSync(userDataDir, { recursive: true, force: true });
        break;
      } catch {
        await new Promise((r) => setTimeout(r, 100));
      }
    }
  };

  const onSignal = (sig) => {
    void cleanup().finally(() => process.exit(sig === "SIGINT" ? 130 : 143));
  };
  process.once("SIGINT", onSignal);
  process.once("SIGTERM", onSignal);

  try {
    loopback = await createBoundedLoopbackServer(routes);
    browser = await launchHeadlessChromium(chrome.binPath, userDataDir);
    const { cdp, version } = browser;

    // Default (non-incognito) browser context bound to the fresh disk-backed --user-data-dir.
    const created = await cdp.send("Target.createTarget", { url: "about:blank" });
    targetId = created.targetId;
    const { sessionId } = await cdp.send("Target.attachToTarget", { targetId, flatten: true });

    const pageErrors = [];
    const consoleErrors = [];
    const offEvent = cdp.onEvent((msg) => {
      if (msg.sessionId !== sessionId) return;
      if (msg.method === "Runtime.exceptionThrown") {
        pageErrors.push(
          msg.params?.exceptionDetails?.exception?.description ||
          msg.params?.exceptionDetails?.text ||
          "Runtime.exceptionThrown"
        );
      } else if (msg.method === "Runtime.consoleAPICalled" && msg.params?.type === "error") {
        consoleErrors.push((msg.params.args || []).map((a) => a.value ?? a.description ?? "").join(" "));
      }
    });

    try {
      await cdp.send("Page.enable", {}, sessionId);
      await cdp.send("Runtime.enable", {}, sessionId);
      await cdp.send("Page.navigate", { url: `${loopback.baseUrl}/` }, sessionId);

      const deadline = Date.now() + totalTimeoutMs;
      let pageState = null;
      while (Date.now() < deadline) {
        const evalRes = await cdp.send(
          "Runtime.evaluate",
          { expression: "window.__lakeportBrowserOpfsState || null", returnByValue: true },
          sessionId
        );
        if (evalRes.exceptionDetails) {
          throw new Error(
            `Page evaluation failed: ${evalRes.exceptionDetails.exception?.description || evalRes.exceptionDetails.text}`
          );
        }
        pageState = evalRes.result?.value || null;
        if (pageState && pageState.done === true) break;
        await new Promise((r) => setTimeout(r, 50));
      }

      if (!pageState || pageState.done !== true) {
        throw new Error(
          `Timed out after ${totalTimeoutMs}ms waiting for browser OPFS acceptance (stage=${pageState?.stage || "unknown"}, pageErrors=${JSON.stringify(pageErrors)}, consoleErrors=${JSON.stringify(consoleErrors)})`
        );
      }
      if (pageState.error) {
        throw new Error(
          `Browser OPFS acceptance failed at stage ${pageState.stage}: ${pageState.error.message}\n${pageState.error.stack || ""}`
        );
      }
      if (!pageState.result) {
        throw new Error("Browser OPFS acceptance finished without result payload");
      }

      const rawOutputs = pageState.result.rawOutputs || [];
      const rawOutputsText = `${rawOutputs.join("\n")}\n`;
      if (outputsFile) {
        writeFileSync(outputsFile, rawOutputsText, "utf8");
      }

      const tests = pageState.result.tests || [];
      const report = {
        schema: BROWSER_OPFS_REPORT_SCHEMA,
        browserExecuted: true,
        leanFixtureInputsProvided: true,
        passed: tests.filter((t) => t.pass === true && !t.skipped).length,
        skipped: tests.filter((t) => t.skipped === true).length,
        total: tests.length,
        browser: {
          binaryPath: chrome.binPath,
          binarySource: chrome.source,
          cliVersion,
          product: version?.product || "",
          protocolVersion: version?.protocolVersion || "",
          jsVersion: version?.jsVersion || "",
          userAgent: version?.userAgent || "",
        },
        providerDistSha256: providerDist.sha256,
        runConfig,
        origin: pageState.result.origin,
        crossOriginIsolated: pageState.result.crossOriginIsolated,
        worker1: pageState.result.worker1,
        worker2: pageState.result.worker2,
        rawOutputs,
        tests,
        pageErrors,
        consoleErrors,
        workerErrors: pageState.result.workerErrors || [],
        scope: "Headless Chromium Linux Dedicated Worker + official @sqlite.org/sqlite-wasm OPFS SAHPool VFS storage component acceptance only; not full app/GUI, physical-device, Safari/Firefox, WAL, crash-durability/security, or all-platform readiness",
      };

      const writtenOutputsText = outputsFile ? readFileSync(outputsFile, "utf8") : rawOutputsText;
      validateBrowserAcceptanceReport(report, {
        vfsName: runConfig.vfsName,
        opfsDirectory: runConfig.opfsDirectory,
        dbName: runConfig.dbName,
        rawOutputsText: writtenOutputsText,
      });

      const reportJson = `${JSON.stringify(report, null, 2)}\n`;
      if (reportFile) {
        writeFileSync(reportFile, reportJson, "utf8");
      }
      process.stdout.write(reportJson);
    } finally {
      offEvent();
    }
  } finally {
    process.off("SIGINT", onSignal);
    process.off("SIGTERM", onSignal);
    await cleanup();
  }
}

main().catch((err) => {
  process.stderr.write(`${err && err.stack ? err.stack : String(err)}\n`);
  process.exit(1);
});
