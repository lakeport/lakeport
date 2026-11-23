# Storage Plugin SQLite Integer Safety, Signed 64-Bit Wire V2, and Conservative Capability Admission

- **Parent Audit Source**: `648c377e565352b2ab3bd9e7cfe30f55d0761e4a` (updated by independent P0 review on base `eef40976`)
- **Scope**: `packages/lakeport-plugin-storage/**` plus storage implementation/review notes (no CLI, framework runtime, host shell, workflow, other plugin, or proof-audit tool edits).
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

> **Independent Review Update**: See [storage-sqlite-independent-review-and-repair.md](./storage-sqlite-independent-review-and-repair.md) for the full independent P0 audit, bug fixes across Lean + all 5 host adapters, real cross-host compile/runtime receipts, and replay delta notice.

### Wire V1 (`sqlite.*.v1`, `lakeport.storage.sqlite.*/1`) — Capability-Scoped `v1IntegerDomain`
- Preserves existing wire shape: `{"t":"int","v":<json-number>}` and numeric `changes` / `lastInsertRowId`.
- **Native vs. Web V1 Integer Domain (`v1IntegerDomain`)**:
  - Rather than imposing an avoidable breaking V1 narrowing on native hosts that already handled signed 64-bit integers cleanly, `sqlite.capabilities.{v1,v2}` now advertises `"v1IntegerDomain"`:
    - **Native hosts (`LinuxLibSQLite3`, `Windows:winsqlite3.dll`, `AppleSQLite3`, `AndroidSQLiteDatabase`)**: `"v1IntegerDomain": "int64"`. Native V1 accepts and returns exact signed 64-bit SQLite integers `[-2^63, 2^63 - 1]` using strict canonical decimal tokenizers without IEEE-754 double coercion.
    - **Web host (`native/web/storage.mjs`) and conservative/unverified fallback**: `"v1IntegerDomain": "safe53"`. Web V1 rejects integers outside `±(2^53 - 1)` (`[-9007199254740991, 9007199254740991]`) fail-closed before execution or before publishing results (rolling back transactions if a statement returns an unrepresentable rowid/count).
  - **Compatibility Cost**: Existing native V1 callers keep full exact signed 64-bit integer compatibility automatically without wire breakage, while malformed/overflowing tokens (`-0`, `01`, `1.0`, `1e5`, hex `0x10`, values outside signed 64-bit, duplicate JSON keys, invalid Base64 padding bits, lone UTF-16 surrogates) are now rejected fail-closed. Existing Web V1 callers passing integers outside `±(2^53 - 1)` must negotiate and migrate to Wire V2 (`sqlite.*.v2`) so values are never silently rounded by JS `Number`.
- **Migration `name` Compatibility**: Wire V1 accepts optional `name` on migration objects for backward compatibility with older V1 callers; Wire V2 requires a non-empty `name` string matching Lean `validMigrations`.

### Wire V2 (`sqlite.*.v2`, `lakeport.storage.sqlite.*/2`) — Portable Lossless Signed 64-Bit
- Uses distinct tag `{"t":"int64","v":"<canonical decimal>"}` and canonical decimal strings for `"changes"` (`[0, 2^63 - 1]`) and `"lastInsertRowId"` (`[-2^63, 2^63 - 1]`).
- **Canonical Decimal Grammar**: `"0"` or `"-?[1-9][0-9]{0,18}"` within `[-9223372036854775808, 9223372036854775807]`. Rejects `""`, `"-"`, `"-0"`, `"00"`, `"01"`, `"-01"`, `"+1"`, whitespace, `"1.0"`, `"1e5"`, and any value outside signed 64-bit.
- V2 rejects legacy `"int"` tags; V1 rejects `"int64"` tags.
- All adapters validate duplicate JSON keys, lone UTF-16 surrogates, embedded NUL bytes, single-statement SQL, parameter count match, `readOnly` enforcement across BOTH `query` and `exec`/`transaction`/`migrate`, integral `REAL` (`1.0`) vs `INTEGER` (`1`) storage-class fidelity, `-0.0` normalization to `0.0`, empty `BLOB` vs SQL `NULL`, strict RFC 4648 Base64 canonical padding bits, pre-`BEGIN` whole-transaction validation, and truthful `EFFECT_OUTCOME_UNKNOWN` reporting when `COMMIT` or `ROLLBACK` fails.

### Conservative Capability Admission
- Capabilities (`sqlite.capabilities.v1` and `sqlite.capabilities.v2`) report:
  `available`, `backend`, `sqliteVersion`, `walSupported`, `persistent`, `asyncWorker`, `exactInt64`, `v1IntegerDomain`, `supportedWireVersions`, `capabilityProvenance`, `unavailabilityReason`, `note`.
- When `available == false`, all operational flags (`walSupported`, `persistent`, `asyncWorker`, `exactInt64`) are forced to `false`, `v1IntegerDomain` is `"safe53"`, and `supportedWireVersions` is `[]`. `walSupported` always requires `persistent == true`; `v1IntegerDomain == "int64"` and wire version `2` require `exactInt64 == true`.
- **Web Injected Driver Contract (`lakeport.sqlite.wasm-driver/2`)**:
  - Rejects missing drivers (`no_wasm_sqlite_driver`) and shape-only `{ open() {} }` objects (`invalid_driver_contract`).
  - Requires `contractVersion: "lakeport.sqlite.wasm-driver/2"`, `open()`, and `probe()` returning `ready: true`, non-empty `backend` and `sqliteVersion`, and explicit `*Verified` booleans (`persistenceVerified`, `walVerified`, `workerVerified`, `bigintSupport`).
  - Actively probes `await navigator.storage.getDirectory()` when OPFS persistence is claimed; if it throws or returns a non-object, `persistent` and `walSupported` are downgraded to `false`.
  - Ships an official `@sqlite.org/sqlite-wasm` adapter in `packages/lakeport-plugin-storage/native/web/sqlite-wasm-driver.mjs` (`createOfficialSqliteWasmDriver`).
  - Admitted web drivers report `capabilityProvenance: "driver_declared"` — this is a **trusted driver declaration**, not proof that browser OPFS/Worker flags were empirically verified at runtime.

## 3. Trust Boundaries & Proof Coverage

- **Proved in Lean 4.35.0 Kernel** (`packages/lakeport-plugin-storage/src/LakeportStorage/Sqlite.lean`):
  - **55 audited public theorems** (all 28 original theorems preserved + 27 new theorems covering `V1IntDomain`, canonical RFC 4648 Base64 padding bits, duplicate JSON key rejection, non-null `"v"` on `"null"` tag, no modulo-`10^19` truncation in `encodeJsonV2`, `validDbName` rejecting `"."`, `Capability.v1IntDomain` sanitization, and `invoke*Checked` / `migrateChecked` admission).
  - **Axiom Audit**: Every theorem depends exclusively on standard Lean axioms (`[propext, Classical.choice, Quot.sound]`, `[propext, Quot.sound]`, or empty `[]`). Zero `sorryAx`, zero `Lean.ofReduceBool`, zero `Lean.trustCompiler`, zero `native_decide`, zero custom axioms. Independently verified via `leanchecker LakeportStorage.Sqlite LakeportStorage`.
  - **Public API Boundary**: Legacy total `SqlValue.encodeJson` / `versionedPluginMethod` descriptors remain for backward compatibility; compiler-enforced Lean preflight applies to the checked entrypoints (`openCheckedFor`, `queryChecked`, `queryCheckedV1ForCap`, `execChecked`, `execCheckedV1ForCap`, `transactionChecked`, `transactionCheckedV1ForCap`, `migrateChecked`, `invoke*Checked`), while legacy descriptor callers rely on host-side fail-closed rejection before any DB side effects.
- **Explicitly Outside Lean Kernel (Trusted Runtime Boundaries)**:
  - IEEE-754 JS `Number` / `BigInt` semantics, native C/C++/Swift/Java JSON tokenizers, `libsqlite3` / `winsqlite3.dll` / Apple `SQLite3` / Android `SQLiteDatabase` C/JNI execution, and injected Wasm SQLite drivers (`driver_declared`) are outside the Lean kernel and verified by durable differential/real-SQLite tests.

## 4. Verification Results & Honest Unrun Boundaries

### Durable Committed Test Suite (`packages/lakeport-plugin-storage/tests/`)
Reproducible tests and bounded runner are committed under `packages/lakeport-plugin-storage/tests/`:
- `run_all.sh` (resource-guarded, `flock`-serialized runner)
- `lean_audit_and_fixtures.lean` (55-theorem `#print axioms` audit, wire fixture emitter, cross-host real-SQLite output decoder)
- `test_linux_storage.c` (ASan/UBSan + real `libsqlite3.so.0`)
- `test_web_storage.mjs` (adversarial contract mocks + real official `@sqlite.org/sqlite-wasm@3.54.1-build1`)
- `TestAndroidStorageCodec.java` (`javac` vs real `dev.lakeport.runtime.plugin.*` + `android-36/android.jar` + 53 JVM codec checks)
- `test_apple_storage.swift` (real Apple Swift 6.3.3 + `LakeportPluginRegistry.swift` + system `SQLite3` on `macos-vm`)
- `test_windows_storage.cpp` (real MSVC + `lakeport_plugin_win.h` + `winsqlite3.dll` on `windows-dev`)

### Executed Gates (All Passed, Exit 0)

| Gate | Toolchain / Runtime | Result | Notes |
| --- | --- | --- | --- |
| Lean 4.35.0 + `leanchecker` + Axiom Audit | `lean -DwarningAsError=true` + `leanchecker` + `lean_audit_and_fixtures.lean` | **PASS** (Exit 0, 55/55 theorems, standard 3 axioms only) | 0 warnings; emits Lean wire fixtures |
| Linux Native (`storage_linux.c`) | `gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined` + real `libsqlite3.so.0` (3.45.1) | **PASS** (Exit 0, 0 ASan/UBSan errors) | Real `:memory:` + file WAL + V1 native int64 + V2 + readOnly + rollback + migrations |
| Web (`storage.mjs` + `sqlite-wasm-driver.mjs`) | Node.js v22.23.4 + real official `@sqlite.org/sqlite-wasm@3.54.1-build1` (SQLite 3.54.1) + `web_ecosystem_parity_test.mjs` | **PASS** (Exit 0, 12/12 + parity PASS, `wasmRealExecuted: true`) | Caught and fixed upstream `capi.sqlite3_bind_null` `undefined` return bug |
| Android (`StoragePlugin.java`) | `javac -Xlint:deprecation` vs `packages/lakeport-android/java/dev/lakeport/runtime/plugin/*` + `android-36/android.jar` + JVM | **PASS** (Exit 0, 53/53 JVM codec checks) | Compiled cleanly; device `SQLiteDatabase` runtime unrun on Linux |
| Apple (`StoragePlugin.swift`) | `swiftc -O -parse-as-library -lsqlite3` (Apple Swift 6.3.3) on `macos-vm` + `LakeportPluginRegistry.swift` + system `SQLite3` (3.51.0) | **PASS** (Exit 0, `APPLE_REAL_SQLITE_TESTS_ALL_PASSED`) | Caught and fixed Swift 6 `sqlite3_bind_text` empty-buffer pointer error |
| Windows (`storage_win.cpp`) | MSVC `cl /EHsc /std:c++17 /W3` on `windows-dev` (5.24 GiB free RAM) + `lakeport_plugin_win.h` + real `winsqlite3.dll` (3.53.4) | **PASS** (Exit 0, `WINDOWS_REAL_SQLITE_TESTS_ALL_PASSED`) | Full V1 native int64 + V2 + adversarial + readOnly + rollback + migrations |
| Lean Cross-Host Real-SQLite Decode | `lean_audit_and_fixtures.lean --verify-outputs` on Linux, Web-Wasm, Apple, and Windows outputs | **PASS** (Exit 0, 19/19 exact matches across all 4 engines) | Real JSON outputs from SQLite 3.45.1, 3.54.1, 3.51.0, and 3.53.4 decoded by Lean |

### Honest Unrun Boundaries (Not Claimed as Executed)

| Gate | Status | Reason |
| --- | --- | --- |
| Real Browser OPFS + Dedicated Web Worker Runtime | **UNRUN** | Node.js verified real official `@sqlite.org/sqlite-wasm` in-memory C-API + OPFS failure downgrades, but real browser OPFS `FileSystemSyncAccessHandle` / Worker execution requires a browser harness outside this bounded task. |
| Android On-Device / Emulator `SQLiteDatabase` JNI Execution | **UNRUN** | `StoragePlugin.java` compiled against real Android plugin interfaces + `android-36/android.jar` and ran 53 JVM codec tests on Linux; actual `android.database.sqlite.SQLiteDatabase` runtime requires an Android device/emulator. |
| Full Repository Proof-Audit Replay | **HANDOFF** | Package-local Lean 4.35.0 compile, `leanchecker`, and 55-theorem axiom audit passed; full repo proof-audit replay handed off to proof-owner 249. |

## 5. Artifact Inventory & Resource Record
See [storage-sqlite-independent-review-and-repair.md](./storage-sqlite-independent-review-and-repair.md) for the complete SHA-256 inventory of all modified/created files, `.olean` outputs, verification logs, resource headroom checks (`MemAvailable` 45.3–46.5 GiB, `disk` 45–46 GiB, `windows-dev` free RAM 5.24 GiB, zero `/dev/shm` usage, `oom_kill` unchanged), and cleanup record. Note: the earlier statement in commit `7660a342` that Apple/Android/Windows toolchains were "absent" was inaccurate for the project environment (`android-36/android.jar` is present locally on Linux; `macos-vm` and `windows-dev` are configured and reachable) and is superseded by the real compile/runtime receipts above.
