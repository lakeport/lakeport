package dev.lakeport.plugins.storage;

import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.List;

/**
 * Lakeport Storage Plugin — Durable JVM Codec & Validation Test Harness for Android StoragePlugin.
 *
 * Compiled together with {@code StoragePlugin.java} against the real Android plugin interfaces
 * ({@code packages/lakeport-android/java/dev/lakeport/runtime/plugin/*.java}) and
 * {@code android-36/android.jar}, exercising the exact pure-Java RFC 8259 parser, canonical
 * signed 64-bit integer codec, strict RFC 4648 Base64 decoder, dbName/namespace validator,
 * typed parameter decoder (V1 native int64 + V2 canonical int64), exec result formatter, and
 * readOnly SQL guard. (Android device {@code SQLiteDatabase} execution requires an Android runtime
 * and is reported honestly as compile+JVM-codec verified only.)
 */
public final class TestAndroidStorageCodec {
    private static int passed = 0;

    private static void check(boolean cond, String msg) {
        if (!cond) {
            throw new AssertionError("FAIL: " + msg);
        }
        passed++;
    }

    private static void expectPluginError(Runnable r, String msg) {
        try {
            r.run();
        } catch (RuntimeException e) {
            if (e.getCause() instanceof StoragePlugin.PluginError) {
                passed++;
                return;
            }
            throw e;
        }
        throw new AssertionError("FAIL (expected PluginError): " + msg);
    }

    private static List<StoragePlugin.BoundParam> decodeFromJson(String json, int wireVersion) {
        try {
            StoragePlugin.JVal root = new StoragePlugin.StrictJsonParser(json).parseDocument();
            if (root == null) {
                throw new RuntimeException(new StoragePlugin.PluginError(3, "parse failed"));
            }
            return StoragePlugin.decodeParamsChecked(root.get("params"), wireVersion);
        } catch (StoragePlugin.PluginError e) {
            throw new RuntimeException(e);
        }
    }

    public static void main(String[] args) throws Exception {
        // 1. Canonical Int64 bounds & malformed rejections
        check(Long.valueOf(0L).equals(StoragePlugin.parseCanonicalInt64("0")), "0");
        check(Long.valueOf(9007199254740991L).equals(StoragePlugin.parseCanonicalInt64("9007199254740991")), "2^53-1");
        check(Long.valueOf(9007199254740992L).equals(StoragePlugin.parseCanonicalInt64("9007199254740992")), "2^53");
        check(Long.valueOf(9007199254740993L).equals(StoragePlugin.parseCanonicalInt64("9007199254740993")), "2^53+1");
        check(Long.valueOf(Long.MAX_VALUE).equals(StoragePlugin.parseCanonicalInt64("9223372036854775807")), "Int64.max");
        check(Long.valueOf(Long.MIN_VALUE).equals(StoragePlugin.parseCanonicalInt64("-9223372036854775808")), "Int64.min");
        check(StoragePlugin.parseCanonicalInt64("9223372036854775808") == null, "reject Int64.max+1");
        check(StoragePlugin.parseCanonicalInt64("-9223372036854775809") == null, "reject Int64.min-1");
        check(StoragePlugin.parseCanonicalInt64("-0") == null, "reject -0");
        check(StoragePlugin.parseCanonicalInt64("01") == null, "reject leading zero");
        check(StoragePlugin.parseCanonicalInt64("+1") == null, "reject +1");
        check(StoragePlugin.parseCanonicalInt64("1e5") == null, "reject exponent");
        check(StoragePlugin.parseCanonicalInt64("") == null, "reject empty");

        // 2. Strict JSON parser: duplicate keys, lone surrogates, valid surrogate pairs, nesting
        check(new StoragePlugin.StrictJsonParser("{\"a\":1,\"a\":2}").parseDocument() == null, "reject duplicate key");
        check(new StoragePlugin.StrictJsonParser("{\"s\":\"\\uD800\"}").parseDocument() == null, "reject lone high surrogate escape");
        check(new StoragePlugin.StrictJsonParser("{\"s\":\"\\uDC00\"}").parseDocument() == null, "reject lone low surrogate escape");
        check(new StoragePlugin.StrictJsonParser("{\"s\":\"\uD800\"}").parseDocument() == null, "reject raw lone high surrogate");
        check(new StoragePlugin.StrictJsonParser("{\"s\":\"\uDC00\"}").parseDocument() == null, "reject raw lone low surrogate");
        StoragePlugin.JVal emojiDoc = new StoragePlugin.StrictJsonParser("{\"s\":\"\\uD83D\\uDE00\"}").parseDocument();
        check(emojiDoc != null && "\uD83D\uDE00".equals(emojiDoc.getString("s")), "accept valid surrogate pair");
        StringBuilder deep = new StringBuilder();
        for (int i = 0; i < 40; i++) deep.append("{\"a\":");
        deep.append("1");
        for (int i = 0; i < 40; i++) deep.append("}");
        check(new StoragePlugin.StrictJsonParser(deep.toString()).parseDocument() == null, "reject deep nesting >32");

        // 3. Strict RFC 4648 Base64 canonical padding bits
        check(Arrays.equals(new byte[0], StoragePlugin.decodeStrictBase64("")), "empty base64");
        check(Arrays.equals(new byte[]{1, 2, 3}, StoragePlugin.decodeStrictBase64("AQID")), "AQID base64");
        check(Arrays.equals("f".getBytes(StandardCharsets.US_ASCII), StoragePlugin.decodeStrictBase64("Zg==")), "Zg== base64");
        check(StoragePlugin.decodeStrictBase64("AB==") == null, "reject non-zero padding bits ==");
        check(StoragePlugin.decodeStrictBase64("ABC=") == null, "reject non-zero padding bits =");
        check(StoragePlugin.decodeStrictBase64("AQID\n") == null, "reject newline in base64");

        // 4. dbName / namespace validation
        check(StoragePlugin.validDbName(":memory:"), "accept :memory:");
        check(StoragePlugin.validDbName("app_v1.db"), "accept app_v1.db");
        check(!StoragePlugin.validDbName("."), "reject single dot");
        check(!StoragePlugin.validDbName(".."), "reject double dot");
        check(!StoragePlugin.validDbName("../etc/passwd"), "reject traversal");
        check(!StoragePlugin.validDbName(""), "reject empty dbName");

        // 5. Typed parameter decoding: V1 native int64 domain + V2 canonical int64
        List<StoragePlugin.BoundParam> v1Params = decodeFromJson(
            "{\"params\":[{\"t\":\"int\",\"v\":9223372036854775807},{\"t\":\"int\",\"v\":-9223372036854775808},{\"t\":\"real\",\"v\":1.0},{\"t\":\"blob\",\"v\":\"\"},{\"t\":\"null\"}]}",
            1
        );
        check(v1Params.size() == 5, "v1 param count");
        check(v1Params.get(0).kind == StoragePlugin.BoundParam.Kind.INT64 && v1Params.get(0).i64 == Long.MAX_VALUE, "v1 native Int64.max");
        check(v1Params.get(1).kind == StoragePlugin.BoundParam.Kind.INT64 && v1Params.get(1).i64 == Long.MIN_VALUE, "v1 native Int64.min");
        check(v1Params.get(2).kind == StoragePlugin.BoundParam.Kind.REAL && v1Params.get(2).real == 1.0, "v1 real 1.0");
        check(v1Params.get(3).kind == StoragePlugin.BoundParam.Kind.BLOB && v1Params.get(3).blob.length == 0, "v1 empty blob");
        check(v1Params.get(4).kind == StoragePlugin.BoundParam.Kind.NULL, "v1 null");

        List<StoragePlugin.BoundParam> v2Params = decodeFromJson(
            "{\"params\":[{\"t\":\"int64\",\"v\":\"9007199254740993\"},{\"t\":\"int64\",\"v\":\"-9223372036854775808\"}]}",
            2
        );
        check(v2Params.size() == 2 && v2Params.get(0).i64 == 9007199254740993L && v2Params.get(1).i64 == Long.MIN_VALUE, "v2 int64 params");

        // Reject overflow on V1 & V2, tag mismatch, non-null v on null tag
        expectPluginError(() -> decodeFromJson("{\"params\":[{\"t\":\"int\",\"v\":9223372036854775808}]}", 1), "v1 overflow");
        expectPluginError(() -> decodeFromJson("{\"params\":[{\"t\":\"int64\",\"v\":\"9223372036854775808\"}]}", 2), "v2 overflow");
        expectPluginError(() -> decodeFromJson("{\"params\":[{\"t\":\"int\",\"v\":1}]}", 2), "int tag on v2");
        expectPluginError(() -> decodeFromJson("{\"params\":[{\"t\":\"int64\",\"v\":\"1\"}]}", 1), "int64 tag on v1");
        expectPluginError(() -> decodeFromJson("{\"params\":[{\"t\":\"null\",\"v\":1}]}", 2), "non-null v on null");

        // 6. Exec result formatting (V1 native int64 & V2 canonical decimal strings)
        check("{\"changes\":1,\"lastInsertRowId\":9223372036854775807}".equals(
            StoragePlugin.formatExecResultJson(1, 1L, Long.MAX_VALUE)), "v1 native exec format");
        check("{\"changes\":\"1\",\"lastInsertRowId\":\"9223372036854775807\"}".equals(
            StoragePlugin.formatExecResultJson(2, 1L, Long.MAX_VALUE)), "v2 exec format");

        // 7. ReadOnly SQL guard & NUL SQL rejection
        check(StoragePlugin.isReadOnlySafeQuerySql("SELECT 1"), "ro allow SELECT");
        check(StoragePlugin.isReadOnlySafeQuerySql("  -- comment\nSELECT * FROM t"), "ro allow commented SELECT");
        check(StoragePlugin.isReadOnlySafeQuerySql("PRAGMA user_version"), "ro allow read PRAGMA");
        check(!StoragePlugin.isReadOnlySafeQuerySql("PRAGMA query_only = OFF"), "ro reject query_only PRAGMA");
        check(!StoragePlugin.isReadOnlySafeQuerySql("INSERT INTO t VALUES (1) RETURNING *"), "ro reject INSERT");
        check(!StoragePlugin.isReadOnlySafeQuerySql("CREATE TABLE x(a INT)"), "ro reject CREATE");
        expectPluginError(() -> {
            try { StoragePlugin.validateSqlText("SELECT 1\0; DROP TABLE x"); }
            catch (StoragePlugin.PluginError e) { throw new RuntimeException(e); }
        }, "reject NUL in SQL");

        System.out.println("ANDROID_JVM_CODEC_TESTS_ALL_PASSED checks=" + passed);
    }
}
