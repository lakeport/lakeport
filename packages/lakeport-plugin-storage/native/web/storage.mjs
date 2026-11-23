/**
 * Lakeport Storage Plugin — Web Adapter (`dev.lakeport.storage`)
 *
 * 1. Secure KV: Web Crypto API (SubtleCrypto AES-GCM-256 non-extractable CryptoKey)
 *    persisted alongside ciphertext envelopes in IndexedDB.
 *    Explicitly advertises `securityLevel: "webSubtleCryptoIndexedDB"`, `hardwareBacked: false`
 *    so callers have honest security-tier metadata.
 * 2. Embedded SQLite: Conservative bridge over an explicitly injected Wasm SQLite driver at
 *    `globalThis.__lakeportSqliteWasm` satisfying `contractVersion: "lakeport.sqlite.wasm-driver/2"`.
 *    - Never infers availability, persistence, WAL, or worker execution from object shape or
 *      ambient `navigator.storage.getDirectory` presence alone.
 *    - Never silently falls back to `localStorage` or `IndexedDB` for SQLite.
 *    - Wire v1 (`sqlite.*.v1`) preserves legacy JSON number integers ONLY within IEEE-754 safe
 *      bounds ±(2^53 - 1) and fails closed on any unsafe/non-canonical/out-of-range integer.
 *    - Wire v2 (`sqlite.*.v2`) uses canonical base-10 decimal strings (`{"t":"int64","v":"..."}`,
 *      decimal `changes`/`lastInsertRowId`) and `BigInt` driver bindings for lossless signed 64-bit
 *      SQLite integer support `[-2^63, 2^63 - 1]`.
 */

const DB_NAME = "lakeport_secure_kv_v1";
const KEY_STORE = "keys";
const DATA_STORE = "entries";

export const SQLITE_WASM_DRIVER_CONTRACT = "lakeport.sqlite.wasm-driver/2";
const JS_SAFE_INT_MIN = -9007199254740991n;
const JS_SAFE_INT_MAX = 9007199254740991n;
const SQLITE_INT64_MIN = -9223372036854775808n;
const SQLITE_INT64_MAX = 9223372036854775807n;
const MAX_SQL_BYTES = 262144;
const MAX_PARAMS = 256;
const MAX_STATEMENTS = 256;
const MAX_BUSY_TIMEOUT_MS = 60000;
const MAX_MIGRATION_VERSION = 2147483647;
const CANONICAL_INT64_RE = /^(?:0|-?[1-9][0-9]{0,18})$/;
const BASE64_RE = /^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/;

const utf8Encoder = new TextEncoder();

class JsonNum {
  constructor(raw, value) {
    this.raw = raw;
    this.value = value;
  }
}

const BASE64_ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

function isHighSurrogate(code) {
  return code >= 0xd800 && code <= 0xdbff;
}

function isLowSurrogate(code) {
  return code >= 0xdc00 && code <= 0xdfff;
}

/**
 * Strict RFC 8259 JSON parser preserving exact raw numeric token strings via `JsonNum`,
 * rejecting duplicate object keys and lone UTF-16 surrogates.
 * Prevents IEEE-754 precision loss during JSON parsing before integer bounds checks run.
 */
function parseStrictJson(text) {
  if (typeof text !== "string") {
    throw { code: 3, message: "JSON payload must be a string" };
  }
  const len = text.length;
  let pos = 0;

  function skipWs() {
    while (pos < len) {
      const ch = text.charCodeAt(pos);
      if (ch === 0x20 || ch === 0x09 || ch === 0x0a || ch === 0x0d) pos++;
      else break;
    }
  }

  function parseString() {
    if (text.charCodeAt(pos) !== 0x22) throw { code: 3, message: "expected JSON string" };
    pos++;
    let out = "";
    while (pos < len) {
      const ch = text.charCodeAt(pos);
      if (ch === 0x22) {
        pos++;
        return out;
      }
      if (ch < 0x20) throw { code: 3, message: "unescaped control character in JSON string" };
      if (ch === 0x5c) {
        pos++;
        if (pos >= len) throw { code: 3, message: "unterminated escape in JSON string" };
        const esc = text[pos++];
        switch (esc) {
          case '"': out += '"'; break;
          case "\\": out += "\\"; break;
          case "/": out += "/"; break;
          case "b": out += "\b"; break;
          case "f": out += "\f"; break;
          case "n": out += "\n"; break;
          case "r": out += "\r"; break;
          case "t": out += "\t"; break;
          case "u": {
            const hex = text.slice(pos, pos + 4);
            if (!/^[0-9a-fA-F]{4}$/.test(hex)) {
              throw { code: 3, message: "invalid \\uXXXX escape in JSON string" };
            }
            pos += 4;
            const cu = parseInt(hex, 16);
            if (isHighSurrogate(cu)) {
              if (pos + 6 > len || text[pos] !== "\\" || text[pos + 1] !== "u") {
                throw { code: 3, message: "lone high surrogate in JSON string" };
              }
              const hex2 = text.slice(pos + 2, pos + 6);
              if (!/^[0-9a-fA-F]{4}$/.test(hex2)) {
                throw { code: 3, message: "invalid trailing surrogate \\uXXXX escape in JSON string" };
              }
              const cu2 = parseInt(hex2, 16);
              if (!isLowSurrogate(cu2)) {
                throw { code: 3, message: "high surrogate not followed by low surrogate in JSON string" };
              }
              pos += 6;
              out += String.fromCharCode(cu, cu2);
            } else if (isLowSurrogate(cu)) {
              throw { code: 3, message: "lone low surrogate in JSON string" };
            } else {
              out += String.fromCharCode(cu);
            }
            break;
          }
          default:
            throw { code: 3, message: `invalid JSON escape \\${esc}` };
        }
      } else if (isHighSurrogate(ch)) {
        if (pos + 1 >= len || !isLowSurrogate(text.charCodeAt(pos + 1))) {
          throw { code: 3, message: "lone high surrogate in JSON string" };
        }
        out += text[pos] + text[pos + 1];
        pos += 2;
      } else if (isLowSurrogate(ch)) {
        throw { code: 3, message: "lone low surrogate in JSON string" };
      } else {
        out += text[pos++];
      }
    }
    throw { code: 3, message: "unterminated JSON string" };
  }

  function parseNumber() {
    const start = pos;
    if (text[pos] === "-") pos++;
    if (pos >= len) throw { code: 3, message: "invalid JSON number" };
    if (text[pos] === "0") {
      pos++;
      if (pos < len && text[pos] >= "0" && text[pos] <= "9") {
        throw { code: 3, message: "leading zero not permitted in JSON number" };
      }
    } else if (text[pos] >= "1" && text[pos] <= "9") {
      pos++;
      while (pos < len && text[pos] >= "0" && text[pos] <= "9") pos++;
    } else {
      throw { code: 3, message: "invalid JSON number" };
    }
    if (pos < len && text[pos] === ".") {
      pos++;
      if (pos >= len || text[pos] < "0" || text[pos] > "9") {
        throw { code: 3, message: "invalid fractional JSON number" };
      }
      while (pos < len && text[pos] >= "0" && text[pos] <= "9") pos++;
    }
    if (pos < len && (text[pos] === "e" || text[pos] === "E")) {
      pos++;
      if (pos < len && (text[pos] === "+" || text[pos] === "-")) pos++;
      if (pos >= len || text[pos] < "0" || text[pos] > "9") {
        throw { code: 3, message: "invalid exponent in JSON number" };
      }
      while (pos < len && text[pos] >= "0" && text[pos] <= "9") pos++;
    }
    const raw = text.slice(start, pos);
    return new JsonNum(raw, Number(raw));
  }

  function parseValue(depth) {
    if (depth > 32) throw { code: 3, message: "JSON nesting depth exceeded" };
    skipWs();
    if (pos >= len) throw { code: 3, message: "unexpected end of JSON input" };
    const ch = text[pos];
    if (ch === '"') return parseString();
    if (ch === "{") {
      pos++;
      skipWs();
      const obj = Object.create(null);
      if (pos < len && text[pos] === "}") {
        pos++;
        return obj;
      }
      while (pos < len) {
        skipWs();
        const k = parseString();
        if (Object.prototype.hasOwnProperty.call(obj, k)) {
          throw { code: 3, message: `duplicate JSON object key '${k}'` };
        }
        skipWs();
        if (text[pos] !== ":") throw { code: 3, message: "expected ':' in JSON object" };
        pos++;
        const v = parseValue(depth + 1);
        obj[k] = v;
        skipWs();
        if (text[pos] === ",") {
          pos++;
          continue;
        }
        if (text[pos] === "}") {
          pos++;
          return obj;
        }
        throw { code: 3, message: "expected ',' or '}' in JSON object" };
      }
      throw { code: 3, message: "unterminated JSON object" };
    }
    if (ch === "[") {
      pos++;
      skipWs();
      const arr = [];
      if (pos < len && text[pos] === "]") {
        pos++;
        return arr;
      }
      while (pos < len) {
        arr.push(parseValue(depth + 1));
        skipWs();
        if (text[pos] === ",") {
          pos++;
          continue;
        }
        if (text[pos] === "]") {
          pos++;
          return arr;
        }
        throw { code: 3, message: "expected ',' or ']' in JSON array" };
      }
      throw { code: 3, message: "unterminated JSON array" };
    }
    if (text.startsWith("true", pos)) {
      pos += 4;
      return true;
    }
    if (text.startsWith("false", pos)) {
      pos += 5;
      return false;
    }
    if (text.startsWith("null", pos)) {
      pos += 4;
      return null;
    }
    if (ch === "-" || (ch >= "0" && ch <= "9")) {
      return parseNumber();
    }
    throw { code: 3, message: `unexpected JSON token at offset ${pos}` };
  }

  const val = parseValue(0);
  skipWs();
  if (pos !== len) throw { code: 3, message: "trailing characters after JSON value" };
  return val;
}

function isPlainObject(v) {
  return v !== null && typeof v === "object" && !Array.isArray(v) && !(v instanceof JsonNum);
}

function hasWebCryptoAndIdb() {
  return (
    typeof globalThis.crypto?.subtle?.generateKey === "function" &&
    typeof globalThis.indexedDB?.open === "function"
  );
}

function validNamespace(ns) {
  return typeof ns === "string" && /^[A-Za-z0-9._-]{1,64}$/.test(ns) && !ns.includes("..");
}

function validKey(k) {
  return typeof k === "string" && k.length >= 1 && k.length <= 256 && !k.includes("\0");
}

function validDbName(name) {
  if (name === ":memory:") return true;
  if (name === ".") return false;
  return typeof name === "string" && /^[A-Za-z0-9._-]{1,64}$/.test(name) && !name.includes("..");
}

function isValidBase64(s) {
  if (typeof s !== "string" || s.length % 4 !== 0 || !BASE64_RE.test(s)) return false;
  if (s.length === 0) return true;
  if (s.endsWith("==")) {
    const v2 = BASE64_ALPHA.indexOf(s[s.length - 3]);
    if (v2 < 0 || (v2 & 0x0f) !== 0) return false;
  } else if (s.endsWith("=")) {
    const v3 = BASE64_ALPHA.indexOf(s[s.length - 2]);
    if (v3 < 0 || (v3 & 0x03) !== 0) return false;
  }
  return true;
}

function base64ToBytes(s) {
  if (!isValidBase64(s)) {
    throw { code: 3, message: "invalid RFC 4648 base64 blob payload" };
  }
  if (s.length === 0) return new Uint8Array(0);
  const bin = atob(s);
  const arr = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
  return arr;
}

function bytesToBase64(bytes) {
  let bin = "";
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin);
}

function parseCanonicalInt64String(s, label) {
  if (typeof s !== "string" || !CANONICAL_INT64_RE.test(s)) {
    throw { code: 3, message: `invalid canonical int64 decimal string for ${label}` };
  }
  const bi = BigInt(s);
  if (bi < SQLITE_INT64_MIN || bi > SQLITE_INT64_MAX) {
    throw { code: 3, message: `${label} outside signed 64-bit SQLite integer bounds [-2^63, 2^63 - 1]` };
  }
  return bi;
}

function parseSafeIntV1Num(v, label) {
  if (!(v instanceof JsonNum)) {
    throw { code: 3, message: `wire v1 ${label} must be a JSON integer number` };
  }
  if (!CANONICAL_INT64_RE.test(v.raw)) {
    throw { code: 3, message: `wire v1 ${label} must be a canonical integer (no -0, fraction, or exponent)` };
  }
  const bi = BigInt(v.raw);
  if (bi < JS_SAFE_INT_MIN || bi > JS_SAFE_INT_MAX) {
    throw {
      code: 3,
      message: `wire v1 ${label} outside IEEE-754 safe integer range ±(2^53 - 1); use wire v2`,
    };
  }
  return Number(bi);
}

function parseBoundedNonNegInt(v, maxVal, label) {
  if (!(v instanceof JsonNum) || !CANONICAL_INT64_RE.test(v.raw)) {
    throw { code: 3, message: `invalid non-negative integer for ${label}` };
  }
  const bi = BigInt(v.raw);
  if (bi < 0n || bi > BigInt(maxVal)) {
    throw { code: 3, message: `${label} out of allowed bounds [0, ${maxVal}]` };
  }
  return Number(bi);
}

// --- Secure KV (SubtleCrypto AES-GCM + IndexedDB) ---

function openKvDb() {
  return new Promise((resolve, reject) => {
    const req = globalThis.indexedDB.open(DB_NAME, 1);
    req.onupgradeneeded = () => {
      const db = req.result;
      if (!db.objectStoreNames.contains(KEY_STORE)) db.createObjectStore(KEY_STORE);
      if (!db.objectStoreNames.contains(DATA_STORE)) db.createObjectStore(DATA_STORE);
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error || new Error("IndexedDB open failed"));
  });
}

function idbReq(req) {
  return new Promise((resolve, reject) => {
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error || new Error("IndexedDB request failed"));
  });
}

async function getOrCreateAesKey(db, namespace) {
  const tx = db.transaction(KEY_STORE, "readwrite");
  const store = tx.objectStore(KEY_STORE);
  const existing = await idbReq(store.get(namespace));
  if (existing) return existing;
  const key = await globalThis.crypto.subtle.generateKey(
    { name: "AES-GCM", length: 256 },
    false, // non-extractable
    ["encrypt", "decrypt"]
  );
  const tx2 = db.transaction(KEY_STORE, "readwrite");
  await idbReq(tx2.objectStore(KEY_STORE).put(key, namespace));
  return key;
}

function entryId(ns, key) {
  return `${ns}\u001f${key}`;
}

async function kvSet(payload) {
  if (!hasWebCryptoAndIdb()) {
    throw { code: 4, message: "WebCrypto SubtleCrypto or IndexedDB unavailable" };
  }
  const p = parseStrictJson(payload);
  if (!isPlainObject(p) || !validNamespace(p.namespace) || !validKey(p.key) || typeof p.value !== "string") {
    throw { code: 3, message: "invalid secure.set.v1 args" };
  }
  const db = await openKvDb();
  try {
    const aesKey = await getOrCreateAesKey(db, p.namespace);
    const iv = globalThis.crypto.getRandomValues(new Uint8Array(12));
    const plaintext = utf8Encoder.encode(p.value);
    const ciphertext = new Uint8Array(
      await globalThis.crypto.subtle.encrypt({ name: "AES-GCM", iv }, aesKey, plaintext)
    );
    const tx = db.transaction(DATA_STORE, "readwrite");
    await idbReq(
      tx.objectStore(DATA_STORE).put(
        { ns: p.namespace, key: p.key, iv: Array.from(iv), ct: Array.from(ciphertext) },
        entryId(p.namespace, p.key)
      )
    );
    return "1";
  } finally {
    db.close();
  }
}

async function kvGet(payload) {
  if (!hasWebCryptoAndIdb()) {
    throw { code: 4, message: "WebCrypto SubtleCrypto or IndexedDB unavailable" };
  }
  const p = parseStrictJson(payload);
  if (!isPlainObject(p) || !validNamespace(p.namespace) || !validKey(p.key)) {
    throw { code: 3, message: "invalid secure.get.v1 args" };
  }
  const db = await openKvDb();
  try {
    const tx = db.transaction([KEY_STORE, DATA_STORE], "readonly");
    const aesKey = await idbReq(tx.objectStore(KEY_STORE).get(p.namespace));
    const rec = await idbReq(tx.objectStore(DATA_STORE).get(entryId(p.namespace, p.key)));
    if (!aesKey || !rec) {
      return JSON.stringify({
        found: false,
        value: null,
        securityLevel: "webSubtleCryptoIndexedDB",
      });
    }
    const plainBuf = await globalThis.crypto.subtle.decrypt(
      { name: "AES-GCM", iv: new Uint8Array(rec.iv) },
      aesKey,
      new Uint8Array(rec.ct)
    );
    return JSON.stringify({
      found: true,
      value: new TextDecoder().decode(plainBuf),
      securityLevel: "webSubtleCryptoIndexedDB",
    });
  } finally {
    db.close();
  }
}

async function kvDelete(payload) {
  if (!hasWebCryptoAndIdb()) {
    throw { code: 4, message: "WebCrypto SubtleCrypto or IndexedDB unavailable" };
  }
  const p = parseStrictJson(payload);
  if (!isPlainObject(p) || !validNamespace(p.namespace) || !validKey(p.key)) {
    throw { code: 3, message: "invalid secure.delete.v1 args" };
  }
  const db = await openKvDb();
  try {
    const tx = db.transaction(DATA_STORE, "readwrite");
    const store = tx.objectStore(DATA_STORE);
    const id = entryId(p.namespace, p.key);
    const existed = (await idbReq(store.get(id))) !== undefined;
    if (existed) await idbReq(store.delete(id));
    return existed ? "1" : "0";
  } finally {
    db.close();
  }
}

async function kvKeys(payload) {
  if (!hasWebCryptoAndIdb()) {
    throw { code: 4, message: "WebCrypto SubtleCrypto or IndexedDB unavailable" };
  }
  const p = parseStrictJson(payload);
  if (!isPlainObject(p) || !validNamespace(p.namespace)) throw { code: 3, message: "invalid namespace" };
  const db = await openKvDb();
  try {
    const tx = db.transaction(DATA_STORE, "readonly");
    const all = await idbReq(tx.objectStore(DATA_STORE).getAll());
    const keys = all.filter((r) => r && r.ns === p.namespace).map((r) => r.key);
    return JSON.stringify({ keys });
  } finally {
    db.close();
  }
}

async function kvClear(payload) {
  if (!hasWebCryptoAndIdb()) {
    throw { code: 4, message: "WebCrypto SubtleCrypto or IndexedDB unavailable" };
  }
  const p = parseStrictJson(payload);
  if (!isPlainObject(p) || !validNamespace(p.namespace)) throw { code: 3, message: "invalid namespace" };
  const db = await openKvDb();
  try {
    const tx = db.transaction(DATA_STORE, "readwrite");
    const store = tx.objectStore(DATA_STORE);
    const all = await idbReq(store.getAll());
    for (const r of all) {
      if (r && r.ns === p.namespace) {
        await idbReq(store.delete(entryId(r.ns, r.key)));
      }
    }
    return "1";
  } finally {
    db.close();
  }
}

// --- Web SQLite (Conservative Injected Driver Contract + Lossless V1/V2 Codecs) ---

const openDbs = new Map();
let dbSeq = 0;

function unavailableCap(reason, note, provenance = "unavailable") {
  return {
    available: false,
    backend: "unavailable",
    sqliteVersion: "",
    walSupported: false,
    persistent: false,
    asyncWorker: false,
    exactInt64: false,
    v1IntegerDomain: "safe53",
    supportedWireVersions: [],
    capabilityProvenance: provenance,
    unavailabilityReason: reason,
    note,
  };
}

/**
 * Inspect `globalThis.__lakeportSqliteWasm` against the versioned driver contract
 * `lakeport.sqlite.wasm-driver/2`.
 *
 * Trust boundary: a driver returning `probe().ready === true` is recorded as
 * `capabilityProvenance: "driver_declared"` — driver metadata admission is NOT empirical proof
 * of SQLite engine semantics. Ambient `navigator.storage.getDirectory` presence never grants
 * `persistent` or `walSupported`, and OPFS persistence claims are actively checked against
 * `navigator.storage.getDirectory()` when declared.
 */
async function probeSqliteCapabilities() {
  const driver = globalThis.__lakeportSqliteWasm;
  if (!driver || typeof driver !== "object") {
    return {
      driver: null,
      typedParams: false,
      cap: unavailableCap(
        "no_wasm_sqlite_driver",
        "Wasm SQLite driver (__lakeportSqliteWasm) not registered; honest unavailable (no localStorage/IndexedDB SQLite fallback)"
      ),
    };
  }
  if (
    driver.contractVersion !== SQLITE_WASM_DRIVER_CONTRACT ||
    typeof driver.open !== "function" ||
    typeof driver.probe !== "function"
  ) {
    return {
      driver: null,
      typedParams: false,
      cap: unavailableCap(
        "invalid_driver_contract",
        `Injected __lakeportSqliteWasm rejected: requires contractVersion '${SQLITE_WASM_DRIVER_CONTRACT}', open(), and probe()`,
        "rejected"
      ),
    };
  }

  let probe;
  try {
    probe = await driver.probe();
  } catch (err) {
    return {
      driver: null,
      typedParams: false,
      cap: unavailableCap(
        "driver_probe_threw",
        `Wasm SQLite driver probe() threw: ${String(err?.message || err)}`,
        "rejected"
      ),
    };
  }

  if (!probe || typeof probe !== "object" || probe.ready !== true) {
    const detail = typeof probe?.reason === "string" && probe.reason ? probe.reason : "driver probe reported ready !== true";
    return {
      driver: null,
      typedParams: false,
      cap: unavailableCap("driver_not_ready", detail, "unavailable"),
    };
  }

  const backend = typeof probe.backend === "string" && probe.backend.trim() ? probe.backend.trim() : "";
  const sqliteVersion =
    typeof probe.sqliteVersion === "string" && probe.sqliteVersion.trim() ? probe.sqliteVersion.trim() : "";
  if (!backend || !sqliteVersion) {
    return {
      driver: null,
      typedParams: false,
      cap: unavailableCap(
        "incomplete_driver_metadata",
        "Wasm SQLite driver probe() must report non-empty backend and sqliteVersion",
        "rejected"
      ),
    };
  }

  const notes = [];
  let persistent = probe.persistent === true && probe.persistenceVerified === true;
  const claimsOpfs =
    probe.persistenceMechanism === "opfs" || backend.toLowerCase().includes("opfs");

  if (persistent && claimsOpfs) {
    if (typeof globalThis.navigator?.storage?.getDirectory !== "function") {
      persistent = false;
      notes.push("OPFS persistence claim refused: navigator.storage.getDirectory unavailable");
    } else {
      try {
        const dir = await globalThis.navigator.storage.getDirectory();
        if (!dir || typeof dir !== "object") {
          persistent = false;
          notes.push("OPFS persistence claim refused: getDirectory() did not return a directory handle");
        }
      } catch (err) {
        persistent = false;
        notes.push(`OPFS persistence claim refused: getDirectory() threw (${String(err?.message || err)})`);
      }
    }
  }

  const walSupported = persistent && probe.walSupported === true && probe.walVerified === true;
  const asyncWorker = probe.asyncWorker === true && probe.workerVerified === true;
  const exactInt64 = probe.exactInt64 === true && probe.bigintSupport === true;
  const typedParams = probe.typedParams === true;
  const supportedWireVersions = exactInt64 ? [1, 2] : [1];

  const baseNote =
    typeof probe.note === "string" && probe.note.trim()
      ? probe.note.trim()
      : "Wasm SQLite driver admitted via driver_declared probe (not empirical engine proof)";
  notes.unshift(baseNote);

  return {
    driver,
    typedParams,
    cap: {
      available: true,
      backend: persistent ? backend : claimsOpfs ? "wasm-sqlite-memory" : backend,
      sqliteVersion,
      walSupported,
      persistent,
      asyncWorker,
      exactInt64,
      v1IntegerDomain: "safe53",
      supportedWireVersions,
      capabilityProvenance: "driver_declared",
      unavailabilityReason: "",
      note: notes.join("; "),
    },
  };
}

function validateSqlString(sql) {
  if (typeof sql !== "string" || sql.length === 0) {
    throw { code: 3, message: "SQLite statement sql must be a non-empty string" };
  }
  if (sql.includes("\0")) {
    throw { code: 3, message: "SQLite statement sql cannot contain NUL bytes" };
  }
  if (utf8Encoder.encode(sql).byteLength > MAX_SQL_BYTES) {
    throw { code: 3, message: `SQLite statement sql exceeds ${MAX_SQL_BYTES} UTF-8 bytes` };
  }
  return sql;
}

/**
 * Conservative SQL read-only guard for Web readOnly handles (defense in depth alongside driver
 * `sqlite3_stmt_readonly` / `PRAGMA query_only = ON`). Strips leading whitespace/comments, rejects
 * multi-statement SQL and write/DDL/transaction/mutating-PRAGMA commands.
 */
function assertReadOnlyQuerySql(sql) {
  let i = 0;
  const n = sql.length;
  while (i < n) {
    const ch = sql[i];
    if (ch === " " || ch === "\t" || ch === "\r" || ch === "\n") {
      i++;
      continue;
    }
    if (ch === "-" && sql[i + 1] === "-") {
      i += 2;
      while (i < n && sql[i] !== "\n") i++;
      continue;
    }
    if (ch === "/" && sql[i + 1] === "*") {
      i += 2;
      let closed = false;
      while (i + 1 < n) {
        if (sql[i] === "*" && sql[i + 1] === "/") {
          i += 2;
          closed = true;
          break;
        }
        i++;
      }
      if (!closed) throw { code: 3, message: "unterminated SQL block comment" };
      continue;
    }
    break;
  }
  const rest = sql.slice(i);
  const m = /^([A-Za-z]+)/.exec(rest);
  if (!m) {
    throw { code: 6, message: "readOnly query rejected: unrecognized leading SQL token" };
  }
  const kw = m[1].toUpperCase();
  if (kw === "PRAGMA") {
    if (/[=(]/.test(rest)) {
      throw { code: 6, message: "readOnly query rejected: mutating or parameterized PRAGMA not allowed" };
    }
    if (/query_only/i.test(rest)) {
      throw { code: 6, message: "readOnly query rejected: PRAGMA query_only modification not allowed" };
    }
  } else if (kw !== "SELECT" && kw !== "EXPLAIN" && kw !== "VALUES" && kw !== "WITH") {
    throw { code: 6, message: `readOnly query rejected: statement '${kw}' is not read-only` };
  }
  if (kw === "WITH" && /\b(INSERT|UPDATE|DELETE|REPLACE|CREATE|DROP|ALTER|ATTACH|DETACH|VACUUM|PRAGMA)\b/i.test(rest)) {
    throw { code: 6, message: "readOnly query rejected: CTE contains non-read-only keyword" };
  }
  // Reject multiple statements separated by unquoted semicolons.
  let inSingle = false;
  let inDouble = false;
  let inLineComment = false;
  let inBlockComment = false;
  for (let j = i; j < n; j++) {
    const c = sql[j];
    const next = sql[j + 1];
    if (inLineComment) {
      if (c === "\n") inLineComment = false;
      continue;
    }
    if (inBlockComment) {
      if (c === "*" && next === "/") {
        inBlockComment = false;
        j++;
      }
      continue;
    }
    if (inSingle) {
      if (c === "'" && next === "'") { j++; continue; }
      if (c === "'") inSingle = false;
      continue;
    }
    if (inDouble) {
      if (c === '"' && next === '"') { j++; continue; }
      if (c === '"') inDouble = false;
      continue;
    }
    if (c === "-" && next === "-") { inLineComment = true; j++; continue; }
    if (c === "/" && next === "*") { inBlockComment = true; j++; continue; }
    if (c === "'") { inSingle = true; continue; }
    if (c === '"') { inDouble = true; continue; }
    if (c === ";") {
      const tail = sql.slice(j + 1).trim();
      if (tail.length > 0) {
        throw { code: 6, message: "readOnly query rejected: multi-statement SQL not allowed" };
      }
    }
  }
}

function decodeSqlParam(p, wireVersion, typedParams = false) {
  if (!isPlainObject(p) || typeof p.t !== "string") {
    throw { code: 3, message: "SQLite parameter must be an object with string tag 't'" };
  }
  switch (p.t) {
    case "null":
      if (p.v !== undefined && p.v !== null) {
        throw { code: 3, message: "SQLite 'null' parameter cannot carry a non-null value" };
      }
      return typedParams ? { kind: "null", value: null } : null;
    case "int": {
      if (wireVersion !== 1) {
        throw { code: 3, message: "wire v2 rejects legacy 'int' tag; use 'int64' with canonical decimal string" };
      }
      const num = parseSafeIntV1Num(p.v, "int param");
      return typedParams ? { kind: "int64", value: BigInt(num) } : num;
    }
    case "int64": {
      if (wireVersion !== 2) {
        throw { code: 3, message: "wire v1 does not accept 'int64' tag; use sqlite.*.v2" };
      }
      const bi = parseCanonicalInt64String(p.v, "int64 param");
      return typedParams ? { kind: "int64", value: bi } : bi;
    }
    case "real":
      if (!(p.v instanceof JsonNum) || !Number.isFinite(p.v.value)) {
        throw { code: 3, message: "SQLite 'real' parameter requires a finite JSON number" };
      }
      return typedParams ? { kind: "real", value: p.v.value } : p.v.value;
    case "text":
      if (typeof p.v !== "string") {
        throw { code: 3, message: "SQLite 'text' parameter requires a string" };
      }
      return typedParams ? { kind: "text", value: p.v } : p.v;
    case "blob": {
      if (typeof p.v !== "string") {
        throw { code: 3, message: "SQLite 'blob' parameter requires a base64 string" };
      }
      const bytes = base64ToBytes(p.v);
      return typedParams ? { kind: "blob", value: bytes } : bytes;
    }
    default:
      throw { code: 3, message: `unsupported SQLite parameter tag '${p.t}'` };
  }
}

function decodeParamsList(rawParams, wireVersion, typedParams = false) {
  if (rawParams === undefined) return [];
  if (!Array.isArray(rawParams)) {
    throw { code: 3, message: "SQLite params must be an array" };
  }
  if (rawParams.length > MAX_PARAMS) {
    throw { code: 3, message: `SQLite params count exceeds ${MAX_PARAMS}` };
  }
  return rawParams.map((p) => decodeSqlParam(p, wireVersion, typedParams));
}

function coerceDriverBigInt(v, label) {
  if (v && typeof v === "object" && v.kind === "int64") {
    return coerceDriverBigInt(v.value, label);
  }
  if (typeof v === "bigint") {
    if (v < SQLITE_INT64_MIN || v > SQLITE_INT64_MAX) {
      throw { code: 6, message: `SQLite driver returned ${label} outside signed 64-bit bounds` };
    }
    return v;
  }
  if (typeof v === "number") {
    if (!Number.isFinite(v) || !Number.isInteger(v) || Object.is(v, -0)) {
      throw { code: 6, message: `SQLite driver returned non-integer number for ${label}` };
    }
    if (!Number.isSafeInteger(v)) {
      throw {
        code: 6,
        message: `SQLite driver returned unsafe JS number for ${label}; driver must return BigInt beyond ±(2^53 - 1)`,
      };
    }
    return BigInt(v);
  }
  throw { code: 6, message: `SQLite driver returned invalid type for ${label}` };
}

function encodeIntCell(bi, wireVersion) {
  if (bi < SQLITE_INT64_MIN || bi > SQLITE_INT64_MAX) {
    throw { code: 6, message: "SQLite result integer outside signed 64-bit bounds [-2^63, 2^63 - 1]" };
  }
  if (wireVersion === 1) {
    if (bi < JS_SAFE_INT_MIN || bi > JS_SAFE_INT_MAX) {
      throw {
        code: 6,
        message: "SQLite query result integer exceeds wire v1 IEEE-754 safe range ±(2^53 - 1); use sqlite.query.v2",
      };
    }
    return { t: "int", v: Number(bi) };
  }
  return { t: "int64", v: bi.toString(10) };
}

function encodeSqlCell(v, wireVersion) {
  if (v === null || v === undefined) return { t: "null" };
  if (typeof v === "bigint") {
    return encodeIntCell(v, wireVersion);
  }
  if (typeof v === "number") {
    if (!Number.isFinite(v)) {
      throw { code: 6, message: "SQLite driver returned non-finite number (NaN/Infinity)" };
    }
    if (Object.is(v, -0)) {
      return { t: "real", v: 0 };
    }
    if (Number.isInteger(v)) {
      if (!Number.isSafeInteger(v)) {
        throw {
          code: 6,
          message:
            "SQLite driver returned unsafe whole JS number (> 2^53 - 1); return BigInt for int64 or {kind:'real', value} for large floats",
        };
      }
      return encodeIntCell(BigInt(v), wireVersion);
    }
    return { t: "real", v };
  }
  if (typeof v === "string") return { t: "text", v };
  if (v instanceof Uint8Array) return { t: "blob", v: bytesToBase64(v) };
  if (typeof v === "object" && typeof v.kind === "string") {
    switch (v.kind) {
      case "null":
        return { t: "null" };
      case "int64":
        return encodeIntCell(coerceDriverBigInt(v.value, "cell int64"), wireVersion);
      case "real":
        if (typeof v.value !== "number" || !Number.isFinite(v.value)) {
          throw { code: 6, message: "SQLite driver returned invalid typed 'real' cell" };
        }
        return { t: "real", v: Object.is(v.value, -0) ? 0 : v.value };
      case "text":
        if (typeof v.value !== "string") {
          throw { code: 6, message: "SQLite driver returned invalid typed 'text' cell" };
        }
        return { t: "text", v: v.value };
      case "blob":
        if (!(v.value instanceof Uint8Array)) {
          throw { code: 6, message: "SQLite driver returned invalid typed 'blob' cell" };
        }
        return { t: "blob", v: bytesToBase64(v.value) };
      default:
        throw { code: 6, message: `SQLite driver returned unknown typed cell kind '${v.kind}'` };
    }
  }
  throw { code: 6, message: `SQLite driver returned unsupported cell type '${typeof v}'` };
}

function encodeExecResult(res, wireVersion) {
  if (!res || typeof res !== "object") {
    throw { code: 6, message: "SQLite driver exec() returned invalid result object" };
  }
  const chBi = coerceDriverBigInt(res.changes ?? 0, "changes");
  if (chBi < 0n) {
    throw { code: 6, message: "SQLite driver returned negative changes count" };
  }
  const ridBi = coerceDriverBigInt(res.lastInsertRowId ?? 0, "lastInsertRowId");
  if (wireVersion === 1) {
    if (chBi > JS_SAFE_INT_MAX) {
      throw { code: 6, message: "changes exceeds wire v1 IEEE-754 safe range ±(2^53 - 1); use wire v2" };
    }
    if (ridBi < JS_SAFE_INT_MIN || ridBi > JS_SAFE_INT_MAX) {
      throw {
        code: 6,
        message: "lastInsertRowId exceeds wire v1 IEEE-754 safe range ±(2^53 - 1); use wire v2",
      };
    }
    return { changes: Number(chBi), lastInsertRowId: Number(ridBi) };
  }
  return { changes: chBi.toString(10), lastInsertRowId: ridBi.toString(10) };
}

async function handleSqliteOpen(payload, wireVersion) {
  const { driver, typedParams, cap } = await probeSqliteCapabilities();
  if (!driver || !cap.available) {
    throw { code: 4, message: `Wasm SQLite runtime unavailable (${cap.unavailabilityReason})` };
  }
  if (wireVersion === 2 && !cap.exactInt64) {
    throw { code: 4, message: "Wasm SQLite driver does not advertise exactInt64 support for wire v2" };
  }
  const p = parseStrictJson(payload);
  if (!isPlainObject(p) || !validDbName(p.dbName)) {
    throw { code: 3, message: "invalid dbName" };
  }
  if (p.readOnly !== undefined && typeof p.readOnly !== "boolean") {
    throw { code: 3, message: "readOnly must be a boolean" };
  }
  if (p.walMode !== undefined && typeof p.walMode !== "boolean") {
    throw { code: 3, message: "walMode must be a boolean" };
  }
  const readOnly = p.readOnly === true;
  const walMode = p.walMode !== undefined ? p.walMode : true;
  const busyTimeoutMs =
    p.busyTimeoutMs !== undefined
      ? parseBoundedNonNegInt(p.busyTimeoutMs, MAX_BUSY_TIMEOUT_MS, "busyTimeoutMs")
      : 5000;

  let db;
  try {
    db = await driver.open(p.dbName, { readOnly, walMode, busyTimeoutMs });
  } catch (err) {
    throw { code: 6, message: String(err?.message || err) };
  }
  if (
    !db ||
    typeof db !== "object" ||
    typeof db.query !== "function" ||
    typeof db.exec !== "function" ||
    typeof db.close !== "function"
  ) {
    try {
      if (db && typeof db.close === "function") await db.close();
    } catch {}
    throw { code: 4, message: "Wasm SQLite driver open() returned invalid handle (missing query/exec/close)" };
  }
  const handleId = `web-db-${++dbSeq}`;
  openDbs.set(handleId, { db, readOnly, exactInt64: cap.exactInt64, typedParams, dbName: p.dbName });
  return JSON.stringify({ handleId });
}

function requireOpenEntry(handleId, wireVersion) {
  if (typeof handleId !== "string" || !handleId) {
    throw { code: 3, message: "missing sqlite handleId" };
  }
  const entry = openDbs.get(handleId);
  if (!entry) {
    throw { code: 4, message: "unknown sqlite handleId" };
  }
  if (wireVersion === 2 && !entry.exactInt64) {
    throw { code: 4, message: "sqlite handle does not support wire v2 exactInt64" };
  }
  return entry;
}

async function handleSqliteQuery(payload, wireVersion) {
  const p = parseStrictJson(payload);
  if (!isPlainObject(p)) throw { code: 3, message: "invalid sqlite query payload" };
  const entry = requireOpenEntry(p.handleId, wireVersion);
  const sql = validateSqlString(p.sql);
  const params = decodeParamsList(p.params, wireVersion, entry.typedParams);
  if (entry.readOnly) {
    assertReadOnlyQuerySql(sql);
  }

  let res;
  try {
    res = await entry.db.query(sql, params);
  } catch (err) {
    throw { code: 6, message: String(err?.message || err) };
  }
  if (!res || typeof res !== "object" || !Array.isArray(res.columns) || !Array.isArray(res.rows)) {
    throw { code: 6, message: "SQLite driver query() returned malformed result shape" };
  }
  for (const col of res.columns) {
    if (typeof col !== "string") {
      throw { code: 6, message: "SQLite driver query() returned non-string column name" };
    }
  }
  const ncols = res.columns.length;
  const rows = res.rows.map((row) => {
    if (!Array.isArray(row) || row.length !== ncols) {
      throw { code: 6, message: "SQLite driver query() returned row width mismatch" };
    }
    return row.map((cell) => encodeSqlCell(cell, wireVersion));
  });
  return JSON.stringify({ columns: res.columns, rows });
}

async function handleSqliteExec(payload, wireVersion) {
  const p = parseStrictJson(payload);
  if (!isPlainObject(p)) throw { code: 3, message: "invalid sqlite exec payload" };
  const entry = requireOpenEntry(p.handleId, wireVersion);
  const sql = validateSqlString(p.sql);
  const params = decodeParamsList(p.params, wireVersion, entry.typedParams);
  if (entry.readOnly) {
    throw { code: 6, message: "attempt to execute write on readOnly sqlite handle" };
  }

  let res;
  try {
    res = await entry.db.exec(sql, params);
  } catch (err) {
    throw { code: 6, message: String(err?.message || err) };
  }
  try {
    return JSON.stringify(encodeExecResult(res, wireVersion));
  } catch (encErr) {
    throw {
      code: 6,
      message: `EFFECT_OUTCOME_UNKNOWN_OR_COMMITTED: SQL statement executed but result encoding failed (${String(
        encErr?.message || encErr
      )})`,
    };
  }
}

async function handleSqliteTransaction(payload, wireVersion) {
  const p = parseStrictJson(payload);
  if (!isPlainObject(p)) throw { code: 3, message: "invalid sqlite transaction payload" };
  const entry = requireOpenEntry(p.handleId, wireVersion);
  if (!Array.isArray(p.statements) || p.statements.length > MAX_STATEMENTS) {
    throw { code: 3, message: "invalid statements array" };
  }
  if (entry.readOnly) {
    throw { code: 6, message: "attempt to execute transaction on readOnly sqlite handle" };
  }

  // Pre-validate EVERY statement and EVERY parameter BEFORE BEGIN IMMEDIATE (zero partial effects).
  const prepared = p.statements.map((st) => {
    if (!isPlainObject(st)) throw { code: 3, message: "transaction statement must be an object" };
    return {
      sql: validateSqlString(st.sql),
      params: decodeParamsList(st.params, wireVersion, entry.typedParams),
    };
  });

  try {
    await entry.db.exec("BEGIN IMMEDIATE", []);
  } catch (err) {
    throw { code: 6, message: String(err?.message || err) };
  }

  const results = [];
  let responseJson;
  try {
    for (const st of prepared) {
      const r = await entry.db.exec(st.sql, st.params);
      // Validate/encode result BEFORE COMMIT so unrepresentable V1 rowids roll back cleanly.
      results.push(encodeExecResult(r, wireVersion));
    }
    responseJson = JSON.stringify({ results });
  } catch (err) {
    let rollbackFailed = false;
    try {
      await entry.db.exec("ROLLBACK", []);
    } catch {
      rollbackFailed = true;
    }
    const baseMsg = String(err?.message || err);
    throw {
      code: 6,
      message: rollbackFailed
        ? `EFFECT_OUTCOME_UNKNOWN: transaction failed and ROLLBACK also failed (${baseMsg})`
        : baseMsg,
    };
  }

  try {
    await entry.db.exec("COMMIT", []);
    return responseJson;
  } catch (commitErr) {
    const baseMsg = String(commitErr?.message || commitErr);
    try {
      await entry.db.exec("ROLLBACK", []);
    } catch {}
    throw {
      code: 6,
      message: `EFFECT_OUTCOME_UNKNOWN: COMMIT failed; transaction commit state is unknown (${baseMsg})`,
    };
  }
}

async function handleSqliteMigrate(payload, wireVersion) {
  const p = parseStrictJson(payload);
  if (!isPlainObject(p)) throw { code: 3, message: "invalid sqlite migrate payload" };
  const entry = requireOpenEntry(p.handleId, wireVersion);
  if (!Array.isArray(p.migrations)) {
    throw { code: 3, message: "migrations must be an array" };
  }
  if (entry.readOnly) {
    throw { code: 6, message: "attempt to migrate readOnly sqlite handle" };
  }

  // Pre-validate entire migration list BEFORE touching the database.
  const validated = [];
  let prevVer = 0;
  for (const m of p.migrations) {
    if (!isPlainObject(m)) throw { code: 3, message: "migration entry must be an object" };
    const version = parseBoundedNonNegInt(m.version, MAX_MIGRATION_VERSION, "migration.version");
    if (version <= prevVer) {
      throw { code: 3, message: "migration versions must be strictly positive and strictly increasing" };
    }
    if (wireVersion === 2) {
      if (typeof m.name !== "string" || m.name.length === 0) {
        throw { code: 3, message: "migration name must be a non-empty string on wire v2" };
      }
    } else if (m.name !== undefined && (typeof m.name !== "string" || m.name.length === 0)) {
      throw { code: 3, message: "migration name, when provided on wire v1, must be a non-empty string" };
    }
    if (!Array.isArray(m.statements) || m.statements.length === 0) {
      throw { code: 3, message: "migration statements must be a non-empty array" };
    }
    const stmts = m.statements.map((sql) => validateSqlString(sql));
    validated.push({ version, name: typeof m.name === "string" ? m.name : `v${version}`, statements: stmts });
    prevVer = version;
  }

  const verRes = await entry.db.query("PRAGMA user_version", []);
  const rawPrev = verRes?.rows?.[0]?.[0] ?? 0;
  const prevBi = coerceDriverBigInt(rawPrev, "user_version");
  if (prevBi < 0n || prevBi > BigInt(MAX_MIGRATION_VERSION)) {
    throw { code: 6, message: "database PRAGMA user_version outside valid bounds" };
  }
  const prev = Number(prevBi);
  let current = prev;
  const applied = [];

  for (const m of validated) {
    if (m.version > current) {
      await entry.db.exec("BEGIN IMMEDIATE", []);
      try {
        for (const sql of m.statements) await entry.db.exec(sql, []);
        await entry.db.exec(`PRAGMA user_version = ${m.version}`, []);
      } catch (err) {
        let rollbackFailed = false;
        try {
          await entry.db.exec("ROLLBACK", []);
        } catch {
          rollbackFailed = true;
        }
        const suffix =
          applied.length > 0 ? ` (earlier migrations already committed: [${applied.join(",")}])` : "";
        const prefix = rollbackFailed ? "EFFECT_OUTCOME_UNKNOWN: " : "";
        throw {
          code: 6,
          message: `${prefix}migration v${m.version} failed: ${String(err?.message || err)}${suffix}`,
        };
      }
      try {
        await entry.db.exec("COMMIT", []);
        current = m.version;
        applied.push(m.version);
      } catch (commitErr) {
        const baseMsg = String(commitErr?.message || commitErr);
        try {
          await entry.db.exec("ROLLBACK", []);
        } catch {}
        const suffix =
          applied.length > 0 ? ` (earlier migrations already committed: [${applied.join(",")}])` : "";
        throw {
          code: 6,
          message: `EFFECT_OUTCOME_UNKNOWN: migration v${m.version} COMMIT failed (${baseMsg})${suffix}`,
        };
      }
    }
  }
  return JSON.stringify({ previousVersion: prev, currentVersion: current, appliedVersions: applied });
}

async function handleSqliteClose(payload) {
  const p = parseStrictJson(payload);
  if (!isPlainObject(p) || typeof p.handleId !== "string" || !p.handleId) {
    throw { code: 3, message: "invalid sqlite close payload" };
  }
  const entry = openDbs.get(p.handleId);
  if (entry) {
    openDbs.delete(p.handleId);
    await entry.db.close();
  }
  return "1";
}

export default {
  id: "dev.lakeport.storage",
  methods: {
    async "secure.capabilities.v1"() {
      const ok = hasWebCryptoAndIdb();
      return JSON.stringify({
        available: ok,
        securityLevel: ok ? "webSubtleCryptoIndexedDB" : "unavailable",
        hardwareBacked: false,
        persistent: ok,
        backend: ok ? "SubtleCrypto(AES-256-GCM)+IndexedDB" : "none",
        note: ok
          ? "Browser SubtleCrypto non-extractable key + IndexedDB; origin-isolated, not OS hardware keychain"
          : "SubtleCrypto or IndexedDB unavailable in this JS runtime",
      });
    },
    "secure.set.v1": kvSet,
    "secure.get.v1": kvGet,
    "secure.delete.v1": kvDelete,
    "secure.keys.v1": kvKeys,
    "secure.clear.v1": kvClear,

    async "sqlite.capabilities.v1"() {
      const { cap } = await probeSqliteCapabilities();
      return JSON.stringify(cap);
    },
    async "sqlite.capabilities.v2"() {
      const { cap } = await probeSqliteCapabilities();
      return JSON.stringify(cap);
    },

    async "sqlite.open.v1"(payload) {
      return handleSqliteOpen(payload, 1);
    },
    async "sqlite.open.v2"(payload) {
      return handleSqliteOpen(payload, 2);
    },

    async "sqlite.query.v1"(payload) {
      return handleSqliteQuery(payload, 1);
    },
    async "sqlite.query.v2"(payload) {
      return handleSqliteQuery(payload, 2);
    },

    async "sqlite.exec.v1"(payload) {
      return handleSqliteExec(payload, 1);
    },
    async "sqlite.exec.v2"(payload) {
      return handleSqliteExec(payload, 2);
    },

    async "sqlite.transaction.v1"(payload) {
      return handleSqliteTransaction(payload, 1);
    },
    async "sqlite.transaction.v2"(payload) {
      return handleSqliteTransaction(payload, 2);
    },

    async "sqlite.migrate.v1"(payload) {
      return handleSqliteMigrate(payload, 1);
    },
    async "sqlite.migrate.v2"(payload) {
      return handleSqliteMigrate(payload, 2);
    },

    async "sqlite.close.v1"(payload) {
      return handleSqliteClose(payload);
    },
    async "sqlite.close.v2"(payload) {
      return handleSqliteClose(payload);
    },
  },
};
