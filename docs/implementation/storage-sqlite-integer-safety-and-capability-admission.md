# Storage Plugin SQLite Integer Safety, Signed 64-Bit Wire V2, and Conservative Capability Admission

- **Parent Audit Source**: `648c377e565352b2ab3bd9e7cfe30f55d0761e4a`
- **Scope**: `packages/lakeport-plugin-storage/**` plus this unnumbered implementation note (no CLI, framework runtime, host shell, workflow, other plugin, or proof-audit tool edits).
- **Root Receipts Addressed**:
  - `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/sqlite-integer-loss-reproducer.json`
  - `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/sqlite-capability-canaries.json`

## 1. Root Findings Fixed

1. **Silent 64-Bit Integer Precision Loss & Unbounded Lean `Int`**:
   - Previously, `packages/lakeport-plugin-storage/native/web/storage.mjs` parsed incoming request JSON with `JSON.parse` and converted driver `BigInt` results via `Number(v)`, silently rounding `9007199254740993` / `9007199254740993n` to `9007199254740992` in both directions.
   - `packages/lakeport-plugin-storage/src/LakeportStorage/Sqlite.lean` encoded unbounded Lean `Int` directly as JSON numbers with no domain checks.
   - Native adapters also silently corrupted or coerced malformed/overflowing values:
     - Linux (`native/linux/storage_linux.c`) and Windows (`native/windows/storage_win.cpp`) called `strtoll` without `errno` checking (silent saturation to `INT64_MAX`/`INT64_MIN`), allowed non-JSON hex floats via `strtod`, allowed unknown/malformed tags to bind `0`/`0.0`/`""`/`NULL`, and lacked locale-invariant double serialization on Windows.
     - Apple (`native/apple/StoragePlugin.swift`) used `JSONSerialization` + `(p["v"] as? NSNumber)?.int64Value`, silently coercing `Bool` to `0`/`1`, truncating floats, saturating/wrapping large integers, and silently accepting invalid base64 as empty `Data()`.
     - Android (`native/android/StoragePlugin.java`) used `org.json.JSONObject` (silent `Double` coercion), bound all `sqlite.query` params as strings via `queryArgsToStrings`, and relied on a `trimmed.startsWith("INSERT")` heuristic in `execOne` that broke negative `rowid` (`-1`) and `INSERT OR IGNORE`.
2. **Optimistic / Shape-Only Web Capability Reporting**:
   - Previously, `native/web/storage.mjs` treated any `globalThis.__lakeportSqliteWasm` object with an `open` function as available, inferred `persistent` and `walSupported` solely from `typeof navigator.storage.getDirectory === "function"` without invoking it, and hardcoded `asyncWorker: true` unconditionally (even when unavailable).
   - Linux and Windows adapters also hardcoded `asyncWorker: true` even when `libsqlite3`/`winsqlite3` was unavailable.

## 2. Versioned Wire Contract & Compatibility Cost

### Wire V1 (`sqlite.*.v1`, `lakeport.storage.sqlite.*/1`) — Retained Safe-53 Fail-Closed
- Preserves existing wire shape: `{"t":"int","v":<json-number>}` and numeric `changes` / `lastInsertRowId`.
- **Behavioral Compatibility Cost**: Integers outside IEEE-754 portable safe bounds `[-9007199254740991, 9007199254740991]` (`±(2^53 - 1)`), non-canonical tokens (`-0`, `01`, `1.0`, `1e5`, hex `0x10`), and legacy/v2 tag mismatches are now **rejected fail-closed** before SQLite execution or before response publication rather than silently rounded.
- In `sqlite.transaction.v1`, `changes` and `lastInsertRowId` are checked **before `COMMIT`**; an unrepresentable V1 rowid triggers `ROLLBACK` so no partial or unrepresentable mutation commits.
- In single-statement `sqlite.exec.v1`, Linux/Windows/Apple/Web adapters explicitly report `V1_RESULT_UNREPRESENTABLE_EFFECT_COMMITTED` / `EFFECT_OUTCOME_UNKNOWN_OR_COMMITTED` if a committed statement returns an out-of-safe-53 rowid/count (honest effect reporting rather than publishing rounded data); Android wraps single-statement DML in a transaction so it rolls back cleanly before commit.
- Callers needing values outside `±(2^53 - 1)` must negotiate and migrate to Wire V2 (`sqlite.*.v2`).

### Wire V2 (`sqlite.*.v2`, `lakeport.storage.sqlite.*/2`) — Lossless Signed 64-Bit
- Uses distinct tag `{"t":"int64","v":"<canonical decimal>"}` and canonical decimal strings for `"changes"` (`[0, 2^63 - 1]`) and `"lastInsertRowId"` (`[-2^63, 2^63 - 1]`).
- **Canonical Decimal Grammar**: `"0"` or `"-?[1-9][0-9]{0,18}"` within `[-9223372036854775808, 9223372036854775807]`. Rejects `""`, `"-"`, `"-0"`, `"00"`, `"01"`, `"-01"`, `"+1"`, whitespace, `"1.0"`, `"1e5"`, and any value outside signed 64-bit (including `9223372036854775808` and `-9223372036854775809`).
- V2 rejects legacy `"int"` tags; V1 rejects `"int64"` tags.
- All adapters validate every parameter, every transaction statement (before `BEGIN IMMEDIATE`), and every migration plan (strictly ascending positive versions, non-empty SQL statements) prior to side effects, validate finite IEEE-754 doubles (rejecting `NaN`/`Infinity` on both input and output), and enforce strict RFC 4648 base64 (canonical padding bits) on `"blob"`.

### Conservative Capability Admission
- Capabilities (`sqlite.capabilities.v1` and `sqlite.capabilities.v2`) report:
  `available`, `backend`, `sqliteVersion`, `walSupported`, `persistent`, `asyncWorker`, `exactInt64`, `supportedWireVersions`, `capabilityProvenance`, `unavailabilityReason`, `note`.
- When `available == false`, all operational flags (`walSupported`, `persistent`, `asyncWorker`, `exactInt64`) are forced to `false` and `supportedWireVersions` is `[]`. `walSupported` always requires `persistent == true`.
- **Web Injected Driver Contract (`lakeport.sqlite.wasm-driver/2`)**:
  - Rejects missing drivers (`no_wasm_sqlite_driver`) and shape-only `{ open() {} }` objects (`invalid_driver_contract`).
  - Requires `contractVersion: "lakeport.sqlite.wasm-driver/2"`, `open()`, and `probe()` returning `ready: true`, non-empty `backend` and `sqliteVersion`, and explicit `*Verified` booleans (`persistenceVerified`, `walVerified`, `workerVerified`, `bigintSupport`).
  - Actively probes `await navigator.storage.getDirectory()` when OPFS persistence is claimed; if it throws or returns a non-object, `persistent` and `walSupported` are downgraded to `false` and `backend` to `"wasm-sqlite-memory"`.
  - Never falls back silently to `localStorage` or `IndexedDB` for SQLite.
  - Admitted web drivers report `capabilityProvenance: "driver_declared"`.

## 3. Trust Boundaries & Proof Coverage

- **Proved in Lean 4.35.0 Kernel** (`packages/lakeport-plugin-storage/src/LakeportStorage/Sqlite.lean`):
  - **Bounds & Codec Roundtrip**: `jsSafeInt_implies_sqliteInt64`, `parseCanonicalInt64_in_bounds`, `formatCanonicalInt64_in_bounds`, `parseCanonicalInt64_formatCanonicalInt64`, `SqlValue.encodeJsonChecked_requires_valid`, `SqlValue.decodeJsonChecked_in_bounds`, `SqlValue.decodeJsonChecked_encodeJsonChecked`.
  - **Executed Request Admission**: `unnegotiated_open_rejects`, `invalid_db_name_rejects`, `encodeSqlValueListChecked_requires_all_valid`, `queryChecked_requires_admitted_cap_and_statement`, `execChecked_requires_admitted_cap_and_statement`, `encodeStatementListChecked_requires_all_valid`, `transactionChecked_requires_admitted_statements`, `unnegotiated_v2_query_rejects`.
  - **Conservative Capability Sanitization**: `decodeCapabilityObj_unavailable_sanitizes`, `decodeCapabilityObj_wal_requires_persistent`.
  - **Productive Boundary & Negative Witnesses**: `witness_v1_accepts_safe_max_and_min`, `witness_v2_accepts_2p53_plus_1_and_int64_bounds`, `witness_v2_query_and_exec_admitted`, `witness_v2_decode_exact_int64_query_and_exec`, `witness_v1_decode_safe_query_and_exec`, `negative_v1_rejects_2p53_and_2p53_plus_1`, `negative_v2_rejects_int64_overflow`, `negative_malformed_canonical_decimals_rejected`, `negative_tag_and_wire_mismatch_rejected`, `negative_unavailable_capability_forces_false_flags`, `negative_transaction_rejects_any_bad_statement`.
  - **Axiom Audit**: Every theorem depends exclusively on standard Lean axioms (`[propext, Classical.choice, Quot.sound]` or `[propext, Quot.sound]`). Zero `sorryAx`, zero `Lean.ofReduceBool`, zero `Lean.trustCompiler`, zero `native_decide`, zero custom axioms. Independently checked with `leanchecker LakeportStorage.Sqlite LakeportStorage`.
- **Explicitly Outside Lean Kernel (Trusted Runtime Boundaries)**:
  - IEEE-754 JS `Number` precision, `BigInt` engine semantics, C/C++/Swift/Java native JSON tokenizers, `libsqlite3` / `winsqlite3` / Apple `SQLite3` / Android `SQLiteDatabase` C/JNI execution, and injected Wasm SQLite drivers are **not** Lean theorems.
  - A web driver declaring `capabilityProvenance: "driver_declared"` is a trust declaration, not empirical proof of a real Wasm SQLite binary or durable OPFS persistence.

## 4. Verification Results & Unrun Gates

### Executed Gates (All Passed, Exit 0)

| Gate | Command / Harness | Result | Peak RSS / Notes | Log SHA-256 |
| --- | --- | --- | --- | --- |
| Lean 4.35.0 Compile `Sqlite.lean` | Locked `lean -R packages/lakeport-plugin-storage/src -o .../Sqlite.olean .../Sqlite.lean` | Exit 0 (10.43s, 0 warnings) | 738,160 KiB | `c5d4bae322aa0a223fafdf45008b774fbab83cb0ad4f1183d26f7b9d0a11c102` |
| Lean 4.35.0 Compile `LakeportStorage.lean` | Locked `lean -R packages/lakeport-plugin-storage/src -o .../LakeportStorage.olean .../LakeportStorage.lean` | Exit 0 (0.35s, 0 warnings) | 497,716 KiB | `1f80ba7ccb7b725194bcaa46af33bd6b64bb98eea9333018e09c216f4cad5b7d` |
| Lean Axiom Audit + Fixture Emission | Locked `lean audit_axioms.lean` (28 theorems) | Exit 0 (0 forbidden axioms) | — | `c254fe8068ba345e3bf06b259477e44f8746e2a4e7efb6efa98efaccd6907f54` |
| Independent Kernel Checker | Locked `leanchecker LakeportStorage.Sqlite LakeportStorage` | Exit 0 | — | `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855` |
| Web Adapter Node Suite | `node test_web_storage.mjs` (12 test groups: V1/V2 boundaries, malformed decimals, BigInt/NaN/Inf, capability canaries, rollback, readOnly, migrations, Lean fixtures) | Exit 0 (12/12 passed) | Mock driver (not real Wasm SQLite) | `ca61a83eb2c8a482db23007591e9d2c2dcc18961d0617072d2ac786defb81c03` |
| Linux C + Real `libsqlite3.so.0` (3.45.1) | `gcc -std=c11 -O2 -Wall -Wextra -Werror -DLAKEPORT_PLUGIN_NO_GTK ... storage_linux.c test_linux_storage.c` + run | Exit 0 (0 warnings; real SQLite 3.45.1 `:memory:` + file WAL + `readOnly` + rollback + migrations) | Real `libsqlite3.so.0` | `c85b9ea29d6855657c017d617ff719232470c17ff33dbfa4bb70a1264bac25c3` |
| Lean End-to-End Decode of Real SQLite 3 Output | Locked `lean --run verify_lean_decodes_real_sqlite.lean` | Exit 0 (`LEAN_DECODED_CAP_OK`, `QV2_EXACT_MATCH`, `TXV2_EXACT_MATCH`) | Real Linux SQLite 3.45.1 JSON decoded by Lean | `e198289f910d5dbe9a374196e531bb26277c1f11df94e2d72366a8846b839797` |

### Unrun Gates (Honest Status)

| Platform / Gate | Status | Reason |
| --- | --- | --- |
| Real Official Wasm SQLite Provider (e.g., `@sqlite.org/sqlite-wasm`) + Browser / Real OPFS | **UNRUN** | No Wasm SQLite npm package installed locally; browser/device execution out of scope for this tranche. Web suite verified adapter contract + mock `lakeport.sqlite.wasm-driver/2` only. |
| Apple (`native/apple/StoragePlugin.swift`) Compile & Runtime | **UNRUN** | `swiftc` / Xcode SDK absent on Linux host. |
| Android (`native/android/StoragePlugin.java`) Compile & Runtime | **UNRUN** | Android SDK (`android.jar`) / Gradle / emulator absent on host (no SDK downloads permitted). |
| Windows (`native/windows/storage_win.cpp`) Compile & Runtime | **UNRUN** | MSVC / MinGW (`x86_64-w64-mingw32-g++`) absent on Linux host. |
| Parent Full Proof-Audit Suite Replay | **UNRUN (Handoff)** | Bounded package-local Lean 4.35.0 build, axiom audit, and `leanchecker` passed; full repo proof-audit replay remains for parent orchestrator. |

## 5. Artifact SHA-256 Inventory & Resource Record

- `packages/lakeport-plugin-storage/src/LakeportStorage/Sqlite.lean`: `90fd744fca21134d822da820497c6f8b13cdc41a485c6101e45d4231e27f2d19`
- `packages/lakeport-plugin-storage/native/web/storage.mjs`: `ce4d68dacdd426f3ea3934cf6c09c98f4ceb39ccd91f1256aa2fb5ba6088022`
- `packages/lakeport-plugin-storage/native/linux/storage_linux.c`: `e819d563fe48d70f6705186c20c36b7ed34c2c7a2a9d7e3dc2f12e1683397009`
- `packages/lakeport-plugin-storage/native/windows/storage_win.cpp`: `df981d3d5dd8af28e9e6276b2d3df9e4e82cad56a163cf996da6320b7630320e`
- `packages/lakeport-plugin-storage/native/apple/StoragePlugin.swift`: `814f537b314b6114436fe30e1318f98a692c580e7b02a572f74552cd0fa58ae7`
- `packages/lakeport-plugin-storage/native/android/StoragePlugin.java`: `ca62383f990adf40e264be5a8a1aac959ee176ec1265e24eaa627b1b7d0dc452`
- `.olean` outputs (under `/home/ubuntu/.cache/lakeport/tasks/storage-p0-t3-830ef53b/olean/`):
  - `LakeportStorage/Sqlite.olean`: `bef468aedead5c4e72d3b5fb157165367aa877f1b0e322a5b1d8d222d6b70f09`
  - `LakeportStorage.olean`: `7f45e778929fc2380647113a07d4fdba0c93d4300962148db5f726e4eb22f010`
- **Resource & Cleanup Record**: All builds/tests ran sequentially (max 1 process at a time), acquiring `pure-compile.lock` then `lean-build.lock`, strictly gated on host `MemAvailable >= 16 GiB` (observed 43.5–44.5 GiB) and ancestor cgroup headroom `>= 16 GiB` (observed 19.7–21.2 GiB; deferred when transiently 13.48 GiB), disk free ~47–49 GiB, `oom_kill = 11` unchanged, zero `/dev/shm` usage. Temporary test binaries/DBs removed while retaining logs/receipts under `/home/ubuntu/.cache/lakeport/tasks/storage-p0-t3-830ef53b/`.
