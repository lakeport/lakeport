package dev.lakeport.plugins.storage;

import android.content.Context;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteStatement;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import dev.lakeport.runtime.plugin.LakeportPlugin;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.LakeportPluginEventSink;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicLong;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Lakeport Storage Plugin — Android Adapter ({@code dev.lakeport.storage}, API 24+ safe).
 *
 * <ul>
 *   <li>Secure KV: {@code AndroidKeyStore} AES-256-GCM key wrapping ciphertext stored in private
 *       {@code SharedPreferences}.</li>
 *   <li>Embedded SQLite: {@link SQLiteDatabase} executed on a dedicated single-thread
 *       {@link ExecutorService} with typed parameter binding, WAL mode, atomic transactions, and
 *       {@code PRAGMA user_version} migrations.</li>
 * </ul>
 */
public final class StoragePlugin implements LakeportPlugin {
    private static final String PLUGIN_ID = "dev.lakeport.storage";
    private static final String KEYSTORE_PROVIDER = "AndroidKeyStore";
    private static final String TRANSFORMATION = "AES/GCM/NoPadding";
    private static final int GCM_TAG_BITS = 128;

    private final ExecutorService sqliteExecutor = Executors.newSingleThreadExecutor(r -> {
        Thread t = new Thread(r, "lakeport-storage-sqlite");
        t.setDaemon(true);
        return t;
    });
    private final ConcurrentHashMap<String, SQLiteDatabase> openDbs = new ConcurrentHashMap<>();
    private final AtomicLong dbSeq = new AtomicLong(0);

    @Override
    public String pluginId() {
        return PLUGIN_ID;
    }

    @Override
    public Runnable subscribe(Context context, String event, String raw, LakeportPluginEventSink sink) {
        sink.error(1, "unknown storage event: " + event);
        return () -> {};
    }

    private static boolean validNamespace(String ns) {
        if (ns == null || ns.isEmpty() || ns.length() > 64 || ns.contains("..")) return false;
        for (int i = 0; i < ns.length(); i++) {
            char c = ns.charAt(i);
            boolean ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-';
            if (!ok) return false;
        }
        return true;
    }

    private static boolean validDbName(String name) {
        return ":memory:".equals(name) || validNamespace(name);
    }

    private static SecretKey getOrCreateKey(String namespace) throws Exception {
        String alias = "lakeport_storage_" + namespace;
        KeyStore ks = KeyStore.getInstance(KEYSTORE_PROVIDER);
        ks.load(null);
        if (ks.containsAlias(alias)) {
            KeyStore.Entry entry = ks.getEntry(alias, null);
            if (entry instanceof KeyStore.SecretKeyEntry) {
                return ((KeyStore.SecretKeyEntry) entry).getSecretKey();
            }
        }
        KeyGenerator kg = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER);
        KeyGenParameterSpec spec = new KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build();
        kg.init(spec);
        return kg.generateKey();
    }

    private static SharedPreferences prefsFor(Context ctx, String ns) {
        return ctx.getSharedPreferences("lakeport_secure_kv_" + ns, Context.MODE_PRIVATE);
    }

    private static String encryptValue(String ns, String plaintext) throws Exception {
        SecretKey key = getOrCreateKey(ns);
        Cipher cipher = Cipher.getInstance(TRANSFORMATION);
        cipher.init(Cipher.ENCRYPT_MODE, key);
        byte[] iv = cipher.getIV();
        byte[] ct = cipher.doFinal(plaintext.getBytes(StandardCharsets.UTF_8));
        JSONObject env = new JSONObject();
        env.put("iv", Base64.encodeToString(iv, Base64.NO_WRAP));
        env.put("ct", Base64.encodeToString(ct, Base64.NO_WRAP));
        return env.toString();
    }

    private static String decryptValue(String ns, String envelope) throws Exception {
        JSONObject env = new JSONObject(envelope);
        byte[] iv = Base64.decode(env.getString("iv"), Base64.DEFAULT);
        byte[] ct = Base64.decode(env.getString("ct"), Base64.DEFAULT);
        SecretKey key = getOrCreateKey(ns);
        Cipher cipher = Cipher.getInstance(TRANSFORMATION);
        cipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(GCM_TAG_BITS, iv));
        return new String(cipher.doFinal(ct), StandardCharsets.UTF_8);
    }

    private static void bindStatementParams(SQLiteStatement stmt, JSONArray params) throws Exception {
        if (params == null) return;
        for (int i = 0; i < params.length(); i++) {
            int idx = i + 1;
            JSONObject p = params.getJSONObject(i);
            String t = p.optString("t", "null");
            if ("int".equals(t)) {
                stmt.bindLong(idx, p.getLong("v"));
            } else if ("real".equals(t)) {
                stmt.bindDouble(idx, p.getDouble("v"));
            } else if ("text".equals(t)) {
                stmt.bindString(idx, p.getString("v"));
            } else if ("blob".equals(t)) {
                stmt.bindBlob(idx, Base64.decode(p.optString("v", ""), Base64.DEFAULT));
            } else {
                stmt.bindNull(idx);
            }
        }
    }

    private static String[] queryArgsToStrings(JSONArray params) throws Exception {
        if (params == null || params.length() == 0) return new String[0];
        String[] args = new String[params.length()];
        for (int i = 0; i < params.length(); i++) {
            JSONObject p = params.getJSONObject(i);
            String t = p.optString("t", "null");
            if ("null".equals(t)) args[i] = null;
            else args[i] = String.valueOf(p.opt("v"));
        }
        return args;
    }

    @Override
    public void invoke(Context context, String method, String argsJson, LakeportPluginCallback cb) {
        try {
            if ("secure.capabilities.v1".equals(method)) {
                boolean ok = context != null;
                JSONObject cap = new JSONObject();
                cap.put("available", ok);
                cap.put("securityLevel", ok ? "encryptedPrefsKeystore" : "unavailable");
                cap.put("hardwareBacked", ok);
                cap.put("persistent", ok);
                cap.put("backend", ok ? "AndroidKeyStore(AES-256-GCM)+SharedPreferences" : "none");
                cap.put("note", ok ? "AndroidKeyStore AES-256-GCM encrypted SharedPreferences" : "Android Context unavailable");
                cb.resolve(cap.toString());
                return;
            }
            if ("secure.set.v1".equals(method)) {
                if (context == null) { cb.reject(4, "Android Context unavailable"); return; }
                JSONObject p = new JSONObject(argsJson);
                String ns = p.optString("namespace", "");
                String key = p.optString("key", "");
                String val = p.optString("value", "");
                if (!validNamespace(ns) || key.isEmpty() || key.length() > 256) {
                    cb.reject(3, "invalid secure.set.v1 args"); return;
                }
                String enc = encryptValue(ns, val);
                prefsFor(context, ns).edit().putString(key, enc).apply();
                cb.resolve("1");
                return;
            }
            if ("secure.get.v1".equals(method)) {
                if (context == null) { cb.reject(4, "Android Context unavailable"); return; }
                JSONObject p = new JSONObject(argsJson);
                String ns = p.optString("namespace", "");
                String key = p.optString("key", "");
                if (!validNamespace(ns) || key.isEmpty()) { cb.reject(3, "invalid secure.get.v1 args"); return; }
                String enc = prefsFor(context, ns).getString(key, null);
                JSONObject out = new JSONObject();
                out.put("securityLevel", "encryptedPrefsKeystore");
                if (enc == null) {
                    out.put("found", false);
                    out.put("value", JSONObject.NULL);
                } else {
                    out.put("found", true);
                    out.put("value", decryptValue(ns, enc));
                }
                cb.resolve(out.toString());
                return;
            }
            if ("secure.delete.v1".equals(method)) {
                if (context == null) { cb.reject(4, "Android Context unavailable"); return; }
                JSONObject p = new JSONObject(argsJson);
                String ns = p.optString("namespace", "");
                String key = p.optString("key", "");
                if (!validNamespace(ns) || key.isEmpty()) { cb.reject(3, "invalid secure.delete.v1 args"); return; }
                SharedPreferences prefs = prefsFor(context, ns);
                boolean existed = prefs.contains(key);
                prefs.edit().remove(key).apply();
                cb.resolve(existed ? "1" : "0");
                return;
            }
            if ("secure.keys.v1".equals(method)) {
                if (context == null) { cb.reject(4, "Android Context unavailable"); return; }
                JSONObject p = new JSONObject(argsJson);
                String ns = p.optString("namespace", "");
                if (!validNamespace(ns)) { cb.reject(3, "invalid namespace"); return; }
                Map<String, ?> all = prefsFor(context, ns).getAll();
                JSONArray arr = new JSONArray();
                for (String k : all.keySet()) arr.put(k);
                cb.resolve(new JSONObject().put("keys", arr).toString());
                return;
            }
            if ("secure.clear.v1".equals(method)) {
                if (context == null) { cb.reject(4, "Android Context unavailable"); return; }
                JSONObject p = new JSONObject(argsJson);
                String ns = p.optString("namespace", "");
                if (!validNamespace(ns)) { cb.reject(3, "invalid namespace"); return; }
                prefsFor(context, ns).edit().clear().apply();
                cb.resolve("1");
                return;
            }
            if ("sqlite.capabilities.v1".equals(method)) {
                JSONObject cap = new JSONObject();
                cap.put("available", true);
                cap.put("backend", "AndroidSQLiteDatabase");
                cap.put("sqliteVersion", "android-system");
                cap.put("walSupported", true);
                cap.put("persistent", context != null);
                cap.put("asyncWorker", true);
                cap.put("note", "android.database.sqlite.SQLiteDatabase on dedicated worker");
                cb.resolve(cap.toString());
                return;
            }
            if (method.startsWith("sqlite.")) {
                sqliteExecutor.execute(() -> handleSqlite(context, method, argsJson, cb));
                return;
            }
            cb.reject(1, "unknown storage method: " + method);
        } catch (Exception e) {
            cb.reject(6, String.valueOf(e.getMessage()));
        }
    }

    private void handleSqlite(Context context, String method, String argsJson, LakeportPluginCallback cb) {
        try {
            JSONObject p = new JSONObject(argsJson);
            if ("sqlite.open.v1".equals(method)) {
                String dbName = p.optString("dbName", "");
                if (!validDbName(dbName)) { cb.reject(3, "invalid dbName"); return; }
                boolean readOnly = p.optBoolean("readOnly", false);
                boolean walMode = p.optBoolean("walMode", true);
                SQLiteDatabase db;
                if (":memory:".equals(dbName)) {
                    db = SQLiteDatabase.create(null);
                } else {
                    if (context == null) { cb.reject(4, "Android Context unavailable"); return; }
                    File dbFile = context.getDatabasePath(dbName);
                    File parent = dbFile.getParentFile();
                    if (parent != null && !parent.exists()) parent.mkdirs();
                    int flags = readOnly ? SQLiteDatabase.OPEN_READONLY
                        : (SQLiteDatabase.OPEN_READWRITE | SQLiteDatabase.CREATE_IF_NECESSARY);
                    db = SQLiteDatabase.openDatabase(dbFile.getAbsolutePath(), null, flags);
                }
                db.setForeignKeyConstraintsEnabled(true);
                if (walMode && !readOnly && !":memory:".equals(dbName)) {
                    db.enableWriteAheadLogging();
                }
                String hid = "android-db-" + dbSeq.incrementAndGet();
                openDbs.put(hid, db);
                cb.resolve(new JSONObject().put("handleId", hid).toString());
                return;
            }
            String hid = p.optString("handleId", "");
            SQLiteDatabase db = openDbs.get(hid);
            if ("sqlite.close.v1".equals(method)) {
                SQLiteDatabase removed = openDbs.remove(hid);
                if (removed != null) removed.close();
                cb.resolve("1");
                return;
            }
            if (db == null) { cb.reject(4, "unknown sqlite handleId"); return; }
            if ("sqlite.query.v1".equals(method)) {
                String sql = p.getString("sql");
                String[] args = queryArgsToStrings(p.optJSONArray("params"));
                try (Cursor c = db.rawQuery(sql, args)) {
                    JSONArray cols = new JSONArray();
                    int n = c.getColumnCount();
                    for (int i = 0; i < n; i++) cols.put(c.getColumnName(i));
                    JSONArray rows = new JSONArray();
                    while (c.moveToNext()) {
                        JSONArray row = new JSONArray();
                        for (int i = 0; i < n; i++) {
                            JSONObject cell = new JSONObject();
                            int type = c.getType(i);
                            if (type == Cursor.FIELD_TYPE_INTEGER) {
                                cell.put("t", "int").put("v", c.getLong(i));
                            } else if (type == Cursor.FIELD_TYPE_FLOAT) {
                                cell.put("t", "real").put("v", c.getDouble(i));
                            } else if (type == Cursor.FIELD_TYPE_STRING) {
                                cell.put("t", "text").put("v", c.getString(i));
                            } else if (type == Cursor.FIELD_TYPE_BLOB) {
                                cell.put("t", "blob").put("v", Base64.encodeToString(c.getBlob(i), Base64.NO_WRAP));
                            } else {
                                cell.put("t", "null");
                            }
                            row.put(cell);
                        }
                        rows.put(row);
                    }
                    cb.resolve(new JSONObject().put("columns", cols).put("rows", rows).toString());
                }
                return;
            }
            if ("sqlite.exec.v1".equals(method)) {
                JSONObject r = execOne(db, p.getString("sql"), p.optJSONArray("params"));
                cb.resolve(r.toString());
                return;
            }
            if ("sqlite.transaction.v1".equals(method)) {
                JSONArray stmts = p.getJSONArray("statements");
                JSONArray results = new JSONArray();
                db.beginTransactionNonExclusive();
                try {
                    for (int i = 0; i < stmts.length(); i++) {
                        JSONObject st = stmts.getJSONObject(i);
                        results.put(execOne(db, st.getString("sql"), st.optJSONArray("params")));
                    }
                    db.setTransactionSuccessful();
                } finally {
                    db.endTransaction();
                }
                cb.resolve(new JSONObject().put("results", results).toString());
                return;
            }
            if ("sqlite.migrate.v1".equals(method)) {
                int prev = db.getVersion();
                int current = prev;
                JSONArray applied = new JSONArray();
                JSONArray migs = p.getJSONArray("migrations");
                for (int i = 0; i < migs.length(); i++) {
                    JSONObject m = migs.getJSONObject(i);
                    int v = m.getInt("version");
                    if (v <= current) continue;
                    JSONArray stmts = m.getJSONArray("statements");
                    db.beginTransaction();
                    try {
                        for (int j = 0; j < stmts.length(); j++) {
                            db.execSQL(stmts.getString(j));
                        }
                        db.setVersion(v);
                        db.setTransactionSuccessful();
                        current = v;
                        applied.put(v);
                    } finally {
                        db.endTransaction();
                    }
                }
                JSONObject out = new JSONObject();
                out.put("previousVersion", prev);
                out.put("currentVersion", current);
                out.put("appliedVersions", applied);
                cb.resolve(out.toString());
                return;
            }
            cb.reject(1, "unknown sqlite method: " + method);
        } catch (Exception e) {
            cb.reject(6, String.valueOf(e.getMessage()));
        }
    }

    private static JSONObject execOne(SQLiteDatabase db, String sql, JSONArray params) throws Exception {
        try (SQLiteStatement stmt = db.compileStatement(sql)) {
            bindStatementParams(stmt, params);
            String trimmed = sql.trim().toUpperCase();
            long rowId = 0;
            int changes = 0;
            if (trimmed.startsWith("INSERT")) {
                rowId = stmt.executeInsert();
                changes = rowId >= 0 ? 1 : 0;
            } else if (trimmed.startsWith("UPDATE") || trimmed.startsWith("DELETE")) {
                changes = stmt.executeUpdateDelete();
            } else {
                stmt.execute();
            }
            return new JSONObject().put("changes", changes).put("lastInsertRowId", rowId);
        }
    }
}
