/**
 * Lakeport Storage Plugin — Web Adapter (`dev.lakeport.storage`)
 *
 * 1. Secure KV: Web Crypto API (SubtleCrypto AES-GCM-256 non-extractable CryptoKey)
 *    persisted alongside ciphertext envelopes in IndexedDB.
 *    Explicitly advertises `securityLevel: "webSubtleCryptoIndexedDB"`, `hardwareBacked: false`
 *    so callers have honest security-tier metadata.
 * 2. Embedded SQLite: OPFS / Wasm SQLite adapter when `globalThis.__lakeportSqliteWasm`
 *    (or `globalThis.sqlite3InitModule`) is loaded; otherwise honestly reports
 *    `available: false` (never silently falls back to localStorage).
 */

const DB_NAME = "lakeport_secure_kv_v1";
const KEY_STORE = "keys";
const DATA_STORE = "entries";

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
  return typeof name === "string" && /^[A-Za-z0-9._-]{1,64}$/.test(name) && !name.includes("..");
}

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
  const p = JSON.parse(payload);
  if (!validNamespace(p.namespace) || !validKey(p.key) || typeof p.value !== "string") {
    throw { code: 3, message: "invalid secure.set.v1 args" };
  }
  const db = await openKvDb();
  try {
    const aesKey = await getOrCreateAesKey(db, p.namespace);
    const iv = globalThis.crypto.getRandomValues(new Uint8Array(12));
    const plaintext = new TextEncoder().encode(p.value);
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
  const p = JSON.parse(payload);
  if (!validNamespace(p.namespace) || !validKey(p.key)) {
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
  const p = JSON.parse(payload);
  if (!validNamespace(p.namespace) || !validKey(p.key)) {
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
  const p = JSON.parse(payload);
  if (!validNamespace(p.namespace)) throw { code: 3, message: "invalid namespace" };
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
  const p = JSON.parse(payload);
  if (!validNamespace(p.namespace)) throw { code: 3, message: "invalid namespace" };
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

// --- Web SQLite (OPFS / Wasm SQLite bridge, honest unavailable when runtime absent) ---

const openDbs = new Map();
let dbSeq = 0;

function getWasmSqliteDriver() {
  if (globalThis.__lakeportSqliteWasm && typeof globalThis.__lakeportSqliteWasm.open === "function") {
    return globalThis.__lakeportSqliteWasm;
  }
  return null;
}

function hasOpfs() {
  return typeof globalThis.navigator?.storage?.getDirectory === "function";
}

function decodeSqlParam(p) {
  if (!p || typeof p !== "object") return null;
  switch (p.t) {
    case "int":
    case "real":
    case "text":
      return p.v;
    case "blob": {
      const bin = atob(p.v || "");
      const arr = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
      return arr;
    }
    default:
      return null;
  }
}

function encodeSqlCell(v) {
  if (v === null || v === undefined) return { t: "null" };
  if (typeof v === "bigint") return { t: "int", v: Number(v) };
  if (typeof v === "number") return Number.isInteger(v) ? { t: "int", v } : { t: "real", v };
  if (typeof v === "string") return { t: "text", v };
  if (v instanceof Uint8Array) {
    let bin = "";
    for (let i = 0; i < v.length; i++) bin += String.fromCharCode(v[i]);
    return { t: "blob", v: btoa(bin) };
  }
  return { t: "text", v: String(v) };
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
      const driver = getWasmSqliteDriver();
      const opfs = hasOpfs();
      return JSON.stringify({
        available: driver !== null,
        backend: driver ? (opfs ? "wasm-sqlite-opfs" : "wasm-sqlite-memory") : "unavailable",
        sqliteVersion: driver?.version || "",
        walSupported: Boolean(driver && opfs),
        persistent: Boolean(driver && opfs),
        asyncWorker: true,
        note: driver
          ? "Wasm SQLite runtime active"
          : "Wasm SQLite module (__lakeportSqliteWasm) not loaded; honest unavailable (no localStorage fallback)",
      });
    },

    async "sqlite.open.v1"(payload) {
      const driver = getWasmSqliteDriver();
      if (!driver) throw { code: 4, message: "Wasm SQLite runtime unavailable" };
      const p = JSON.parse(payload);
      if (!validDbName(p.dbName)) throw { code: 3, message: "invalid dbName" };
      const db = await driver.open(p.dbName, { readOnly: !!p.readOnly, walMode: !!p.walMode });
      const handleId = `web-db-${++dbSeq}`;
      openDbs.set(handleId, db);
      return JSON.stringify({ handleId });
    },

    async "sqlite.query.v1"(payload) {
      const p = JSON.parse(payload);
      const db = openDbs.get(p.handleId);
      if (!db) throw { code: 4, message: "unknown sqlite handleId" };
      const params = (p.params || []).map(decodeSqlParam);
      const res = await db.query(p.sql, params);
      return JSON.stringify({
        columns: res.columns || [],
        rows: (res.rows || []).map((row) => row.map(encodeSqlCell)),
      });
    },

    async "sqlite.exec.v1"(payload) {
      const p = JSON.parse(payload);
      const db = openDbs.get(p.handleId);
      if (!db) throw { code: 4, message: "unknown sqlite handleId" };
      const params = (p.params || []).map(decodeSqlParam);
      const res = await db.exec(p.sql, params);
      return JSON.stringify({
        changes: res.changes || 0,
        lastInsertRowId: res.lastInsertRowId || 0,
      });
    },

    async "sqlite.transaction.v1"(payload) {
      const p = JSON.parse(payload);
      const db = openDbs.get(p.handleId);
      if (!db) throw { code: 4, message: "unknown sqlite handleId" };
      await db.exec("BEGIN IMMEDIATE", []);
      const results = [];
      try {
        for (const st of p.statements || []) {
          const r = await db.exec(st.sql, (st.params || []).map(decodeSqlParam));
          results.push({ changes: r.changes || 0, lastInsertRowId: r.lastInsertRowId || 0 });
        }
        await db.exec("COMMIT", []);
        return JSON.stringify({ results });
      } catch (err) {
        try { await db.exec("ROLLBACK", []); } catch {}
        throw { code: 6, message: String(err?.message || err) };
      }
    },

    async "sqlite.migrate.v1"(payload) {
      const p = JSON.parse(payload);
      const db = openDbs.get(p.handleId);
      if (!db) throw { code: 4, message: "unknown sqlite handleId" };
      const verRes = await db.query("PRAGMA user_version", []);
      const prev = Number(verRes?.rows?.[0]?.[0] ?? 0);
      let current = prev;
      const applied = [];
      for (const m of p.migrations || []) {
        if (m.version > current) {
          await db.exec("BEGIN IMMEDIATE", []);
          try {
            for (const sql of m.statements || []) await db.exec(sql, []);
            await db.exec(`PRAGMA user_version = ${Number(m.version)}`, []);
            await db.exec("COMMIT", []);
            current = m.version;
            applied.push(m.version);
          } catch (err) {
            try { await db.exec("ROLLBACK", []); } catch {}
            throw { code: 6, message: `migration v${m.version} failed: ${err?.message || err}` };
          }
        }
      }
      return JSON.stringify({ previousVersion: prev, currentVersion: current, appliedVersions: applied });
    },

    async "sqlite.close.v1"(payload) {
      const p = JSON.parse(payload);
      const db = openDbs.get(p.handleId);
      if (db) {
        openDbs.delete(p.handleId);
        await db.close();
      }
      return "1";
    },
  },
};
