/**
 * Lakeport Official `@sqlite.org/sqlite-wasm` Driver Adapter (`lakeport.sqlite.wasm-driver/2`)
 *
 * Bridges the official SQLite Wasm C-API (`sqlite3.capi`) into `globalThis.__lakeportSqliteWasm`
 * with lossless 64-bit `BigInt` integer binding/extraction, exact SQLite storage-class fidelity
 * (`INTEGER` vs integral `REAL` vs `TEXT` vs `BLOB` vs `NULL`), `sqlite3_stmt_readonly` enforcement,
 * and conservative capability reporting (never fakes persistence, WAL, or worker isolation).
 */

import { SQLITE_WASM_DRIVER_CONTRACT } from "./storage.mjs";

const SQLITE_INTEGER = 1;
const SQLITE_FLOAT = 2;
const SQLITE_TEXT = 3;
const SQLITE_BLOB = 4;
const SQLITE_NULL = 5;

const SQLITE_OPEN_READONLY = 0x00000001;
const SQLITE_OPEN_READWRITE = 0x00000002;
const SQLITE_OPEN_CREATE = 0x00000004;

const SQLITE_OK = 0;
const SQLITE_ROW = 100;
const SQLITE_DONE = 101;

const utf8Encoder = new TextEncoder();

const VALID_VFS_NAME_RE = /^[A-Za-z0-9_][A-Za-z0-9._-]{0,127}$/;

function isVolatileFilename(filename) {
  if (filename === ":memory:" || filename === "") return true;
  if (!filename.startsWith("file:")) return false;
  const withoutFragment = filename.slice(5).split("#", 1)[0];
  const separator = withoutFragment.indexOf("?");
  const name = separator < 0 ? withoutFragment : withoutFragment.slice(0, separator);
  const query = separator < 0 ? "" : withoutFragment.slice(separator + 1);
  return decodeURIComponent(name) === ":memory:" || name === "" ||
    new URLSearchParams(query).getAll("mode").includes("memory");
}

function validateRequestedVfsName(vfsName) {
  if (typeof vfsName !== "string" || !VALID_VFS_NAME_RE.test(vfsName) || vfsName.includes("..")) {
    throw new Error(
      "options.vfsName must be a non-empty valid SQLite VFS identifier (1-128 chars, [A-Za-z0-9_][A-Za-z0-9._-]*, no '..')"
    );
  }
  return vfsName;
}

function isValidWasmPointer(ptr) {
  return (typeof ptr === "number" && Number.isSafeInteger(ptr) && ptr > 0) ||
    (typeof ptr === "bigint" && ptr > 0n);
}

/**
 * Create a `lakeport.sqlite.wasm-driver/2` driver wrapping an initialized `@sqlite.org/sqlite-wasm`
 * module instance (`const sqlite3 = await sqlite3InitModule()`).
 */
export function createOfficialSqliteWasmDriver(sqlite3, options = {}) {
  if (!sqlite3 || !sqlite3.capi || !sqlite3.wasm) {
    throw new Error("createOfficialSqliteWasmDriver requires an initialized @sqlite.org/sqlite-wasm instance");
  }
  const capi = sqlite3.capi;
  const wasm = sqlite3.wasm;
  const sqliteVersion =
    typeof capi.sqlite3_libversion === "function" ? String(capi.sqlite3_libversion()) : "";

  function verifyRegisteredVfs(vfsName) {
    if (typeof capi.sqlite3_vfs_find !== "function") {
      throw new Error(`requested SQLite VFS '${vfsName}' cannot be verified: capi.sqlite3_vfs_find unavailable`);
    }
    const vfsPtr = capi.sqlite3_vfs_find(vfsName);
    if (!isValidWasmPointer(vfsPtr)) {
      throw new Error(`requested SQLite VFS '${vfsName}' is not registered`);
    }
    return vfsPtr;
  }

  const requestedVfsName = options.vfsName === undefined
    ? null
    : validateRequestedVfsName(options.vfsName);
  if (requestedVfsName !== null) {
    verifyRegisteredVfs(requestedVfsName);
  }

  const supportsBigInt =
    typeof capi.sqlite3_bind_int64 === "function" &&
    typeof capi.sqlite3_column_int64 === "function" &&
    typeof capi.sqlite3_last_insert_rowid === "function" &&
    wasm.bigIntEnabled !== false;

  let inWorker = false;
  try {
    inWorker = typeof globalThis.WorkerGlobalScope === "function" &&
      globalThis instanceof globalThis.WorkerGlobalScope;
  } catch { /* An unavailable worker-context check cannot admit a worker claim. */ }
  const isWorker = options.asyncWorker === true && options.workerVerified === true && inWorker;
  const hasPathResolver = typeof options.resolveDbPath === "function";
  const isPersistent = options.persistent === true && options.persistenceVerified === true && hasPathResolver;
  const isWal = isPersistent && options.walSupported === true && options.walVerified === true;
  const capabilityNotes = [];
  if (requestedVfsName !== null) {
    capabilityNotes.push(`explicit VFS '${requestedVfsName}' selected (VFS selection alone does not prove persistence)`);
  }
  if (options.persistent === true && !hasPathResolver) {
    capabilityNotes.push("persistence refused: no database path resolver; named databases use memory");
  }
  if (options.asyncWorker === true && !inWorker) {
    capabilityNotes.push("worker claim refused: adapter is not executing in a browser WorkerGlobalScope");
  }

  function checkRc(dbPtr, rc, context) {
    if (rc !== SQLITE_OK) {
      const msg = typeof capi.sqlite3_errmsg === "function" ? capi.sqlite3_errmsg(dbPtr) : `sqlite rc=${rc}`;
      throw new Error(`${context}: ${msg} (rc=${rc})`);
    }
  }

  function prepareSingleStmt(dbPtr, sql) {
    const sqlBytes = utf8Encoder.encode(sql);
    const sqlBufLen = sqlBytes.byteLength + 1;
    const sqlPtr = wasm.alloc(sqlBufLen);
    const pStmtPtr = wasm.allocPtr();
    const pTailPtr = wasm.allocPtr();
    try {
      wasm.heap8u().set(sqlBytes, sqlPtr);
      wasm.heap8u()[sqlPtr + sqlBytes.byteLength] = 0;
      const rc = capi.sqlite3_prepare_v2(dbPtr, sqlPtr, sqlBytes.byteLength, pStmtPtr, pTailPtr);
      checkRc(dbPtr, rc, "sqlite3_prepare_v2");
      const stmtPtr = wasm.peekPtr(pStmtPtr);
      const tailPtr = wasm.peekPtr(pTailPtr);
      if (!stmtPtr) {
        throw new Error("empty SQL statement");
      }
      if (tailPtr && tailPtr > sqlPtr && tailPtr < sqlPtr + sqlBytes.byteLength) {
        const tailBytes = wasm.heap8u().slice(tailPtr, sqlPtr + sqlBytes.byteLength);
        const tailStr = new TextDecoder().decode(tailBytes).trim();
        if (tailStr.length > 0 && !/^[;\s]+$/.test(tailStr)) {
          capi.sqlite3_finalize(stmtPtr);
          throw new Error("multi-statement SQL is not permitted in single-statement query/exec");
        }
      }
      return stmtPtr;
    } finally {
      wasm.dealloc(pTailPtr);
      wasm.dealloc(pStmtPtr);
      wasm.dealloc(sqlPtr);
    }
  }

  function bindTypedParams(dbPtr, stmtPtr, params) {
    const expected = capi.sqlite3_bind_parameter_count(stmtPtr);
    if (expected !== params.length) {
      throw new Error(`SQLite parameter count mismatch: statement expects ${expected}, got ${params.length}`);
    }
    const allocs = [];
    try {
      for (let i = 0; i < params.length; i++) {
        const idx = i + 1;
        const p = params[i];
        let rc;
        if (p === null || p === undefined || (typeof p === "object" && p.kind === "null")) {
          if (typeof wasm.exports?.sqlite3_bind_null === "function") {
            rc = wasm.exports.sqlite3_bind_null(stmtPtr, idx);
          } else {
            const rawRc = capi.sqlite3_bind_null(stmtPtr, idx);
            rc = typeof rawRc === "number" ? rawRc : capi.sqlite3_errcode(dbPtr);
          }
        } else if (typeof p === "object" && p.kind === "int64") {
          rc = capi.sqlite3_bind_int64(stmtPtr, idx, BigInt(p.value));
        } else if (typeof p === "bigint") {
          rc = capi.sqlite3_bind_int64(stmtPtr, idx, p);
        } else if (typeof p === "object" && p.kind === "real") {
          rc = capi.sqlite3_bind_double(stmtPtr, idx, Number(p.value));
        } else if (typeof p === "number") {
          rc = Number.isInteger(p) && Number.isSafeInteger(p)
            ? capi.sqlite3_bind_int64(stmtPtr, idx, BigInt(p))
            : capi.sqlite3_bind_double(stmtPtr, idx, p);
        } else if (typeof p === "object" && p.kind === "text") {
          const bytes = utf8Encoder.encode(p.value);
          const ptr = wasm.alloc(Math.max(1, bytes.byteLength));
          allocs.push(ptr);
          if (bytes.byteLength > 0) wasm.heap8u().set(bytes, ptr);
          rc = capi.sqlite3_bind_text(stmtPtr, idx, ptr, bytes.byteLength, capi.SQLITE_TRANSIENT);
        } else if (typeof p === "string") {
          const bytes = utf8Encoder.encode(p);
          const ptr = wasm.alloc(Math.max(1, bytes.byteLength));
          allocs.push(ptr);
          if (bytes.byteLength > 0) wasm.heap8u().set(bytes, ptr);
          rc = capi.sqlite3_bind_text(stmtPtr, idx, ptr, bytes.byteLength, capi.SQLITE_TRANSIENT);
        } else if ((typeof p === "object" && p.kind === "blob") || p instanceof Uint8Array) {
          const bytes = p instanceof Uint8Array ? p : p.value;
          // Allocate at least 1 byte so 0-byte BLOB binds non-NULL pointer (not SQL NULL).
          const ptr = wasm.alloc(Math.max(1, bytes.byteLength));
          allocs.push(ptr);
          if (bytes.byteLength > 0) wasm.heap8u().set(bytes, ptr);
          rc = capi.sqlite3_bind_blob(stmtPtr, idx, ptr, bytes.byteLength, capi.SQLITE_TRANSIENT);
        } else {
          throw new Error(`unsupported SQLite parameter at index ${idx}`);
        }
        checkRc(dbPtr, rc, `sqlite3_bind(${idx})`);
      }
    } finally {
      for (const ptr of allocs) wasm.dealloc(ptr);
    }
  }

  function readCell(stmtPtr, colIdx) {
    const colType = capi.sqlite3_column_type(stmtPtr, colIdx);
    switch (colType) {
      case SQLITE_NULL:
        return { kind: "null", value: null };
      case SQLITE_INTEGER: {
        const val = capi.sqlite3_column_int64(stmtPtr, colIdx);
        return { kind: "int64", value: typeof val === "bigint" ? val : BigInt(val) };
      }
      case SQLITE_FLOAT:
        return { kind: "real", value: capi.sqlite3_column_double(stmtPtr, colIdx) };
      case SQLITE_TEXT:
        return { kind: "text", value: capi.sqlite3_column_text(stmtPtr, colIdx) };
      case SQLITE_BLOB: {
        const nBytes = capi.sqlite3_column_bytes(stmtPtr, colIdx);
        if (nBytes <= 0) {
          return { kind: "blob", value: new Uint8Array(0) };
        }
        const ptr = capi.sqlite3_column_blob(stmtPtr, colIdx);
        const copy = new Uint8Array(nBytes);
        copy.set(wasm.heap8u().subarray(ptr, ptr + nBytes));
        return { kind: "blob", value: copy };
      }
      default:
        throw new Error(`unknown SQLite column type ${colType}`);
    }
  }

  return {
    contractVersion: SQLITE_WASM_DRIVER_CONTRACT,
    async probe() {
      if (requestedVfsName !== null) {
        try {
          verifyRegisteredVfs(requestedVfsName);
        } catch (err) {
          return {
            ready: false,
            reason: String(err?.message || err),
            backend: options.backend || "sqlite-wasm-memory",
            sqliteVersion,
            vfsName: requestedVfsName,
          };
        }
      }
      return {
        ready: Boolean(sqliteVersion) && supportsBigInt,
        backend: options.backend || "sqlite-wasm-memory",
        sqliteVersion,
        ...(requestedVfsName !== null ? { vfsName: requestedVfsName } : {}),
        persistent: isPersistent,
        persistenceVerified: isPersistent,
        persistenceMechanism: isPersistent ? (options.persistenceMechanism || "opfs") : "memory",
        walSupported: isWal,
        walVerified: isWal,
        asyncWorker: isWorker,
        workerVerified: isWorker,
        exactInt64: supportsBigInt,
        bigintSupport: supportsBigInt,
        typedParams: true,
        note: [options.note || "Official @sqlite.org/sqlite-wasm C-API driver; configured persistence/VFS and WAL remain caller-declared", ...capabilityNotes].join("; "),
      };
    },
    async open(dbName, openOpts = {}) {
      const readOnly = openOpts.readOnly === true;
      const busyTimeoutMs = typeof openOpts.busyTimeoutMs === "number" ? openOpts.busyTimeoutMs : 5000;
      const filename = dbName === ":memory:" ? ":memory:" : (options.resolveDbPath ? options.resolveDbPath(dbName) : ":memory:");
      if (typeof filename !== "string" || filename.includes("\0")) {
        throw new Error("SQLite database path resolver must return a string without NUL bytes");
      }
      if (isPersistent && dbName !== ":memory:" && isVolatileFilename(filename)) {
        throw new Error("persistent SQLite driver refused a volatile path for a named database");
      }
      const useRequestedVfs = requestedVfsName !== null && filename !== ":memory:";
      const expectedVfsPtr = useRequestedVfs ? verifyRegisteredVfs(requestedVfsName) : null;
      const vfsArg = useRequestedVfs ? requestedVfsName : 0;
      const flags = readOnly && filename !== ":memory:"
        ? SQLITE_OPEN_READONLY
        : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE);

      const pDbPtr = wasm.allocPtr();
      let dbPtr = 0;
      try {
        const rc = capi.sqlite3_open_v2(filename, pDbPtr, flags, vfsArg);
        dbPtr = wasm.peekPtr(pDbPtr);
        if (rc !== SQLITE_OK || !dbPtr) {
          const msg = dbPtr ? capi.sqlite3_errmsg(dbPtr) : `sqlite3_open_v2 failed (rc=${rc})`;
          if (dbPtr) capi.sqlite3_close_v2(dbPtr);
          throw new Error(msg);
        }
      } finally {
        wasm.dealloc(pDbPtr);
      }

      try {
        if (useRequestedVfs && typeof capi.sqlite3_js_db_vfs === "function") {
          const actualVfsPtr = capi.sqlite3_js_db_vfs(dbPtr, 0);
          if (actualVfsPtr !== expectedVfsPtr) {
            throw new Error(`opened SQLite database did not bind requested VFS '${requestedVfsName}'`);
          }
        }
        if (typeof capi.sqlite3_busy_timeout === "function") {
          capi.sqlite3_busy_timeout(dbPtr, busyTimeoutMs);
        }
        if (readOnly) {
          const rc = capi.sqlite3_exec(dbPtr, "PRAGMA query_only = ON;", 0, 0, 0);
          checkRc(dbPtr, rc, "PRAGMA query_only = ON");
        }
      } catch (err) {
        capi.sqlite3_close_v2(dbPtr);
        throw err;
      }

      let closed = false;
      return {
        async query(sql, params = []) {
          if (closed) throw new Error("SQLite database handle is closed");
          const stmtPtr = prepareSingleStmt(dbPtr, sql);
          try {
            if (readOnly && typeof capi.sqlite3_stmt_readonly === "function") {
              if (capi.sqlite3_stmt_readonly(stmtPtr) === 0) {
                throw new Error("readOnly handle rejected non-readonly SQL statement (sqlite3_stmt_readonly == 0)");
              }
            }
            bindTypedParams(dbPtr, stmtPtr, params);
            const colCount = capi.sqlite3_column_count(stmtPtr);
            const columns = [];
            for (let i = 0; i < colCount; i++) {
              columns.push(String(capi.sqlite3_column_name(stmtPtr, i) ?? ""));
            }
            const rows = [];
            while (true) {
              const rc = capi.sqlite3_step(stmtPtr);
              if (rc === SQLITE_ROW) {
                const row = [];
                for (let i = 0; i < colCount; i++) {
                  row.push(readCell(stmtPtr, i));
                }
                rows.push(row);
              } else if (rc === SQLITE_DONE) {
                break;
              } else {
                checkRc(dbPtr, rc, "sqlite3_step");
              }
            }
            return { columns, rows };
          } finally {
            capi.sqlite3_finalize(stmtPtr);
          }
        },
        async exec(sql, params = []) {
          if (closed) throw new Error("SQLite database handle is closed");
          if (readOnly) {
            throw new Error("attempt to execute write on readOnly sqlite handle");
          }
          const stmtPtr = prepareSingleStmt(dbPtr, sql);
          try {
            bindTypedParams(dbPtr, stmtPtr, params);
            while (true) {
              const rc = capi.sqlite3_step(stmtPtr);
              if (rc === SQLITE_ROW) continue;
              if (rc === SQLITE_DONE) break;
              checkRc(dbPtr, rc, "sqlite3_step");
            }
            const changesRaw =
              typeof capi.sqlite3_changes64 === "function"
                ? capi.sqlite3_changes64(dbPtr)
                : capi.sqlite3_changes(dbPtr);
            const rowidRaw = capi.sqlite3_last_insert_rowid(dbPtr);
            return {
              changes: typeof changesRaw === "bigint" ? changesRaw : BigInt(changesRaw),
              lastInsertRowId: typeof rowidRaw === "bigint" ? rowidRaw : BigInt(rowidRaw),
            };
          } finally {
            capi.sqlite3_finalize(stmtPtr);
          }
        },
        async close() {
          if (!closed) {
            closed = true;
            capi.sqlite3_close_v2(dbPtr);
          }
        },
      };
    },
  };
}
