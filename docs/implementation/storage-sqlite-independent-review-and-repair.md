# Independent P0 Storage Plugin Review and Repair Note

- **Worktree / Base Commit**: `eef40976` (includes prior storage tranche `7660a342`)
- **Ownership Scope**: `packages/lakeport-plugin-storage/**`, `docs/implementation/storage-sqlite-integer-safety-and-capability-admission.md`, and this unnumbered review note. No edits to CLI, other host packages, workflows, benchmark/proof-audit tools, shared C headers, or `docs/implementation/README.md`.
- **Disposition**: **REPAIRED AND VERIFIED ACROSS ALL 5 HOST ADAPTERS + LEAN 4.35.0** (with honest unrun boundaries documented in Section 5).

---

## 1. Independent Audit Findings and Concrete Repairs

Auditing `7660a342` (Lean `Sqlite.lean` + ~4,900 lines of handwritten RFC 8259 / RFC 4648 tokenizers across 5 host adapters) revealed 14 concrete defects and 3 process/contract gaps, all repaired in this tranche:

### A. Contract & Process Gaps
1. **Ephemeral, Uncommitted Tests**: Commit `7660a342` committed zero test files; its runners lived only under `/home/ubuntu/.cache/lakeport/tasks/storage-p0-t3-830ef53b/tmp/` and had already been deleted (leaving only logs/oleans).
   - **Repair**: Committed durable, reproducible unit/negative/adversarial/real-SQLite/Lean-interop tests and a bounded resource/lock-guarded runner under `packages/lakeport-plugin-storage/tests/`. Retained the prior cache untouched.
2. **Misleading "Toolchains Absent on Linux" Claim**: The prior doc claimed Apple/Android/Windows toolchains were absent on the host. In reality, `/home/ubuntu/Android/Sdk/platforms/android-36/android.jar` is present locally, and linked `macos-vm` (Apple Swift 6.3.3) and `windows-dev` (MSVC 14.44 + `winsqlite3.dll`) are configured and reachable.
   - **Repair**: Compiled and tested ALL 5 host adapters against their real host plugin interfaces and real SQLite engines (Linux `libsqlite3.so.0` 3.45.1 with ASan/UBSan, official `@sqlite.org/sqlite-wasm@3.54.1-build1` 3.54.1, Apple `SQLite3` 3.51.0 via Swift 6.3.3 on `macos-vm`, Windows `winsqlite3.dll` 3.53.4 via MSVC on `windows-dev`, and Android `javac` against `dev.lakeport.runtime.plugin.*` + `android-36/android.jar` + 53 JVM codec checks). Updated `storage-sqlite-integer-safety-and-capability-admission.md` truthfully.
3. **Avoidable Breaking V1 Native Narrowing**: `7660a342` narrowed Wire V1 (`{"t":"int","v":<number>}`) to `±(2^53 - 1)` on **all** hosts, breaking existing native Linux/Windows/Apple/Android V1 callers that already stored/retrieved exact 64-bit SQLite integers.
   - **Repair**: Introduced explicit capability field `"v1IntegerDomain"` (`V1IntDomain` in Lean):
     - Native hosts (`LinuxLibSQLite3`, `Windows:winsqlite3.dll`, `AppleSQLite3`, `AndroidSQLiteDatabase`) advertise `"v1IntegerDomain": "int64"` and accept/emit exact signed 64-bit integers `[-2^63, 2^63 - 1]` on V1 without IEEE-754 double coercion.
     - Web (`storage.mjs`) and conservative/unverified fallback advertise `"v1IntegerDomain": "safe53"` and reject integers outside `±(2^53 - 1)` fail-closed on V1.
     - Wire V2 (`{"t":"int64","v":"<canonical decimal>"}`) remains portable lossless signed 64-bit across all hosts.

### B. Soundness, Parsing, Security, and SQLite Execution Defects Fixed
4. **Lean `encodeJsonV2` Fuel Truncation (`Sqlite.lean`)**: On integers with `|v| >= 10^19`, `formatNatBase10` ran out of 19-digit fuel and could silently emit a modulo-`10^19` truncated decimal string!
   - **Fix**: `SqlValue.encodeJsonV2` now falls back to `(formatCanonicalInt64? v).getD (toString v)` so out-of-int64 values preserve full decimal representation and every host rejects them fail-closed. Added theorem `negative_encodeJsonV2_never_truncates_large_overflow`.
5. **Non-Canonical Base64 Padding Bits & Duplicate JSON Keys (`Sqlite.lean` + all 5 hosts)**: Lean and native decoders accepted non-zero unused trailing padding bits in Base64 (e.g., `"AB=="`, `"ABC="`), allowed duplicate JSON keys in objects (enabling tag-smuggling like `{"t":"int","v":1,"t":"text"}`), and accepted non-null `"v"` on `{"t":"null","v":123}`.
   - **Fix**: Enforced RFC 4648 canonical zero padding bits, rejected duplicate object keys across Lean (`objHasNoDuplicateKeys`) and all 5 host parsers, and rejected non-null `"v"` when `"t":"null"`.
6. **Lone UTF-16 Surrogates & Embedded NUL Bytes (all 5 hosts)**: Handwritten JSON string decoders accepted unpaired `\uD800`–`\uDFFF` escapes or raw embedded NUL bytes in payloads/SQL.
   - **Fix**: Enforced strict RFC 8259 UTF-16 surrogate pair decoding (`\uD800`–`\uDBFF` followed by `\uDC00`–`\uDFFF`, rejecting lone surrogates) and rejected embedded NUL bytes in JSON payloads and SQL text across Web, Linux, Windows, Apple, and Android.
7. **`dbName = "."` Path Edge Case (`Sqlite.lean` + all 5 hosts)**: `validDbName` accepted `"."` (current directory).
   - **Fix**: Rejected `"."` alongside `".."`, empty strings, slashes, and control characters; proved `db_name_rejects_dot`.
8. **Apple Empty BLOB Bound as SQL `NULL` & Swift 6 `sqlite3_bind_text` Error (`StoragePlugin.swift`)**:
   - Passing `Data()` (`ptr.baseAddress == nil`) to `sqlite3_bind_blob` caused SQLite to bind SQL `NULL` instead of a 0-byte BLOB!
   - Real Apple Swift 6.3.3 compilation on `macos-vm` also caught `sqlite3_bind_text(stmt, bindIdx, base ?? "", ...)` failing to typecheck (`cannot perform pointer conversion of value of type 'String' to autoclosure result type 'UnsafePointer<CChar>'`).
   - **Fix**: Bound 0-byte BLOBs and 0-byte TEXT using explicit non-nil pointers (`&emptyByte` / `&emptyCChar`) with length `0`.
9. **Official `@sqlite.org/sqlite-wasm@3.54.1-build1` Upstream `sqlite3_bind_null` Wrapper Bug (`sqlite-wasm-driver.mjs`)**:
   - Executing real official `@sqlite.org/sqlite-wasm@3.54.1-build1` caught that upstream's JS binding table declared `["sqlite3_bind_null", void 0, "sqlite3_stmt*", "int"]` instead of returning `"int"`, so `capi.sqlite3_bind_null` returns `undefined` instead of `0` (`SQLITE_OK`)!
   - **Fix**: `createOfficialSqliteWasmDriver` invokes `wasm.exports.sqlite3_bind_null` directly when present (falling back to `capi.sqlite3_errcode(dbPtr)` if `capi.sqlite3_bind_null` returns `undefined`).
10. **Web Integral `REAL` vs `INTEGER` Storage-Class Fidelity (`storage.mjs` + `sqlite-wasm-driver.mjs`)**:
    - Previously, JS `Number` parameters erased the distinction between `{"t":"real","v":1.0}` and `{"t":"int64","v":"1"}` when passed to Wasm SQLite (`typeof 1.0 === "number"`).
    - **Fix**: Added `typedParams` driver mode passing `{ kind: "int64" | "real" | "text" | "blob" | "null", value }` descriptors so `sqlite3_bind_double` vs `sqlite3_bind_int64` preserves exact SQLite storage classes (`typeof(1.0) == 'real'`, `typeof(1) == 'integer'`).
11. **`readOnly` Enforcement Across Both `query` and `exec`/`transaction`/`migrate` + Multi-Statement & Param-Count Checks (all 5 hosts)**:
    - `sqlite.query.*` could previously execute write statements with `RETURNING *`, `PRAGMA query_only = OFF`, or multi-statement SQL (`SELECT 1; DROP TABLE t`), and native adapters did not check `sqlite3_bind_parameter_count` against `params.length`.
    - **Fix**: Tracked `readOnly` per open handle (`DbEntry { db, readOnly }`), enforced `PRAGMA query_only = ON`, enforced `sqlite3_stmt_readonly` (native C/C++/Swift/Wasm) and SQL read-only/single-statement validation (Web/Android), enforced single-statement preparation (`pzTail` whitespace-only), and checked exact `sqlite3_bind_parameter_count`.
12. **Windows MSVC `strtod` Subnormal Bug, `-0.0` Normalization, & `column_bytes` Text Reads (`storage_win.cpp`, `storage_linux.c`, `StoragePlugin.swift`, `StoragePlugin.java`, `storage.mjs`)**:
    - Replaced locale-sensitive `std::strtod` on Windows with `_strtod_l(..., classic "C" locale)` and normalized `-0.0` to `0.0` across all 5 hosts.
    - Used `sqlite3_column_bytes` + explicit length when reading UTF-8 text columns in C++/Swift and guarded `b64Encode` for empty buffers.
13. **Migration Bounds (`PRAGMA user_version` 32-bit Limit), `PRAGMA user_version` Error Checks, & V1/V2 `name` Compatibility**:
    - Enforced `1 <= version <= 2147483647` (`maxMigrationVersion`) across Lean and all 5 hosts, checked SQLite return codes on `PRAGMA user_version` reads/writes, allowed optional `name` on V1 migrations for legacy compatibility, and required non-empty `name` on V2 migrations.
14. **Pre-`COMMIT` Response Serialization & Truthful `EFFECT_OUTCOME_UNKNOWN` Reporting (all 5 hosts)**:
    - Built and validated transaction responses **before** issuing `COMMIT` (rolling back cleanly on any serialization/range failure), and explicitly surfaced `EFFECT_OUTCOME_UNKNOWN` if `COMMIT` or `ROLLBACK` itself fails (no false "rolled back" or "exactly-once" claims).

---

## 2. Wire Contract & Compatibility Cost (App Changes vs. Automatic Benefit)

| Consumer / Host Scenario | Wire Version | Behavior After Repair | App Changes Required? |
| --- | --- | --- | --- |
| Existing Native App (Linux/Windows/Apple/Android) using V1 `{"t":"int","v":...}` with exact signed 64-bit ints | V1 (`v1IntegerDomain: "int64"`) | **Preserved lossless** across `[-2^63, 2^63 - 1]`; malformed tokens (`-0`, `01`, `1e5`, overflow > 64-bit, duplicate keys) now rejected fail-closed | **None (automatic benefit)** — existing valid native V1 int64 callers continue working without wire changes |
| Existing Web App using V1 with ints in `±(2^53 - 1)` | V1 (`v1IntegerDomain: "safe53"`) | **Preserved lossless**; malformed JSON/Base64/overflow rejected fail-closed | **None (automatic benefit)** |
| Existing Web App using V1 with ints outside `±(2^53 - 1)` | V1 (`v1IntegerDomain: "safe53"`) | **Rejected fail-closed** (previously silently rounded by JS `Number`) | **App migration required**: negotiate `sqlite.capabilities.v2` (`exactInt64: true`, `2 ∈ supportedWireVersions`) and call `sqlite.*.v2` with `{"t":"int64","v":"<canonical decimal>"}` |
| Portable Cross-Host App (Web + Native) needing exact 64-bit ints | V2 (`sqlite.*.v2`) | **Lossless signed 64-bit** on all 5 hosts (`{"t":"int64","v":"<decimal>"}`, string `changes`/`lastInsertRowId`) | **App opt-in**: call `invoke*Checked .v2` / `sqlite.*.v2` after capability check |
| Lean App using legacy `SqlValue.encodeJson` / `versionedPluginMethod` descriptors | V1 or V2 | Legacy total encoders remain for API compatibility; **NOT** compiler-preflighted by Lean | **Opt-in for Lean-side preflight**: migrate to `openCheckedFor`, `queryChecked`, `queryCheckedV1ForCap`, `execChecked`, `transactionChecked`, `migrateChecked`, and `invoke*Checked`; legacy callers still receive host-side fail-closed rejection before any DB side effects |

---

## 3. Lean Proof Inventory, Axioms, and Call Chains

- **Compiler / Checker**: Lean `4.35.0` (`-DwarningAsError=true`, 0 warnings) + independent `leanchecker LakeportStorage.Sqlite LakeportStorage` (Exit 0).
- **Zero Forbidden Constructs**: Zero `sorry`, zero `axiom`, zero `native_decide`, zero `Lean.ofReduceBool`, zero `Lean.trustCompiler`, zero `unsafe`/`extern`.
- **Total Audited Public Theorems**: **55** in `LakeportStorage.Sqlite` (all 28 original theorems preserved + 27 new theorems):
  - **0 axioms (`[]`)** — 4 theorems: `valid_migrations_ordered`, `valid_migrations_rejects_duplicate`, `valid_migrations_rejects_zero`, `valid_migrations_rejects_overflow_version`.
  - **`[propext, Quot.sound]`** — 3 theorems: `jsSafeInt_implies_sqliteInt64`, `WireVersion.supportsInt_implies_int64`, `V1IntDomain.supportsInt_implies_int64`, `pending_skips_applied` (4 total).
  - **`[propext, Classical.choice, Quot.sound]`** — remaining 47 theorems covering canonical int64 bounds & roundtrip, V1 safe53 + `V1IntDomain` checked codecs & roundtrips, Base64 canonical padding bits, duplicate key rejection, `validDbName` (including `"."`), conservative capability sanitization (`available=false`, `wal→persistent`, `v1IntDomain→exactInt64`), request admission (`openCheckedFor`, `queryChecked`, `execChecked`, `transactionChecked`, `migrateChecked`), checked effect invokers (`invokeOpenChecked`, `invokeQueryChecked`, `invokeExecChecked`, `invokeTransactionChecked`, `invokeMigrateChecked`), and productive/negative boundary witnesses.
- **Verified Call Chain (Lean → Wire → Real SQLite → Lean)**:
  1. Lean `queryChecked .v2` / `queryCheckedV1ForCap` / `transactionChecked .v2` emits verified wire payloads (`FIXTURE_QV1_SAFE53`, `FIXTURE_QV1_NATIVE_INT64`, `FIXTURE_QV2`, `FIXTURE_TXV2`).
  2. Real SQLite engines execute those exact payloads via host adapters (`storage_linux.c`, `storage.mjs` + `sqlite-wasm-driver.mjs`, `StoragePlugin.swift`, `storage_win.cpp`).
  3. Lean `decodeCapabilityV2`, `decodeQueryResultFor .v2`, `decodeQueryResultForCap .v1`, `decodeTransactionResultFor .v2`, and `decodeMigrateResult` decode every host's actual raw SQLite JSON output and assert exact value equality (`19/19` exact matches across Linux, Web-Wasm, Apple, and Windows).

---

## 4. Trusted Boundaries (Explicitly Outside Lean Kernel)

1. **Web `capabilityProvenance: "driver_declared"`**: Represents a trusted declaration from the injected `lakeport.sqlite.wasm-driver/2` driver, **not** proof that browser OPFS durability or Web Worker isolation was empirically verified at runtime. `storage.mjs` fails conservative on missing/lying/errored probe metadata and actively downgrades OPFS claims if `navigator.storage.getDirectory()` fails.
2. **Native C/C++/Swift/Java Tokenizers & SQLite C/JNI Libraries**: Verified by durable differential, adversarial, ASan/UBSan, and cross-host real-SQLite tests — not proved in Lean.
3. **Commit / Rollback Uncertainty**: If `COMMIT` or `ROLLBACK` fails after execution begins, the host cannot know whether SQLite persisted the transaction; all adapters report `EFFECT_OUTCOME_UNKNOWN` truthfully and make **no** exactly-once guarantee.

---

## 5. Per-Host Verification Matrix & Honest Unrun Boundaries

### Executed Gates (All Exit 0)

| Host / Gate | Exact Command / Toolchain | Real SQLite Engine | Result |
| --- | --- | --- | --- |
| **Lean 4.35.0** | `LAKEPORT_STORAGE_TEST_CACHE=... bash packages/lakeport-plugin-storage/tests/run_all.sh lean` (`lean -DwarningAsError=true`, `leanchecker`, `lean_audit_and_fixtures.lean --emit-fixtures`) | N/A (Kernel + Fixture Emitter) | **PASS** — 0 warnings, `leanchecker` PASS, 55/55 theorems standard 3 axioms only |
| **Linux Native (ASan+UBSan)** | `bash packages/lakeport-plugin-storage/tests/run_all.sh linux` (`gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -DLAKEPORT_PLUGIN_NO_GTK=1` + `gio-2.0`) | Real system `libsqlite3.so.0` (**3.45.1**) | **PASS** — `LINUX_REAL_SQLITE_TESTS_ALL_PASSED`, 0 ASan/UBSan errors, WAL verified |
| **Web + Official SQLite-Wasm** | `bash packages/lakeport-plugin-storage/tests/run_all.sh web` (Node.js v22.23.4 + bounded cache install `@sqlite.org/sqlite-wasm@3.54.1-build1` + `web_ecosystem_parity_test.mjs`) | Real official `@sqlite.org/sqlite-wasm` (**3.54.1**) | **PASS** — 12/12 tests (`wasmRealExecuted: true`) + ecosystem parity PASS |
| **Android (`javac` + JVM)** | `bash packages/lakeport-plugin-storage/tests/run_all.sh android` (`javac -Xlint:deprecation -cp android-36/android.jar -sourcepath packages/lakeport-android/java` + JVM) | JVM codec/validation only (see Unrun below) | **PASS** — 0 warnings, `ANDROID_JVM_CODEC_TESTS_ALL_PASSED checks=53` |
| **Apple (macOS remote)** | `ssh macos-vm` single job: `swiftc -O -parse-as-library -lsqlite3 -framework Security -framework Foundation -framework AppKit LakeportPluginRegistry.swift StoragePlugin.swift test_apple_storage.swift` (Apple Swift **6.3.3**) | Real Apple system `SQLite3` (**3.51.0**) | **PASS** — `APPLE_REAL_SQLITE_TESTS_ALL_PASSED` |
| **Windows (remote)** | `ssh windows-dev` (verified **5.24 GiB** free RAM >= 3 GiB): `cl /nologo /EHsc /std:c++17 /W3` + `crypt32.lib advapi32.lib shell32.lib ole32.lib` | Real Windows `winsqlite3.dll` (**3.53.4**) | **PASS** — `WINDOWS_REAL_SQLITE_TESTS_ALL_PASSED` |
| **Lean Cross-Host Decode** | `bash packages/lakeport-plugin-storage/tests/run_all.sh decode` over `linux`, `web-wasm`, `apple`, `windows` `.out` files | All 4 real SQLite engines above | **PASS** — 19/19 exact Lean decodes (Linux 5/5, Web-Wasm 4/4, Apple 5/5, Windows 5/5) |

### Honest Unrun Boundaries
- **Real Browser OPFS + Dedicated Web Worker**: Not executed (no browser launched). Node.js executed real official `@sqlite.org/sqlite-wasm` in-memory C-API + OPFS failure downgrades.
- **Android Device / Emulator `SQLiteDatabase` Runtime**: Not executed on Linux. `StoragePlugin.java` compiled cleanly against real `dev.lakeport.runtime.plugin.*` + `android-36/android.jar` and passed 53 JVM codec/validation tests.
- **Full Repository Proof-Audit Replay**: Handed off to proof-owner 249 (see Section 7).

---

## 6. SHA-256 Artifact Inventory & Official Package Provenance

### Official `@sqlite.org/sqlite-wasm` (Bounded Temp Cache Only — Not Added to Repo `package.json`)
- Package: `@sqlite.org/sqlite-wasm@3.54.1-build1` (Apache-2.0)
- Resolved URL: `https://registry.npmjs.org/@sqlite.org/sqlite-wasm/-/sqlite-wasm-3.54.1-build1.tgz`
- npm Integrity: `sha512-foW427VBLJ3G87bsnvQTZCc9zYe0Fq1wH0pz1I6BlKLKXcArIAyTkHtq0iT2llmhcMQt9T/p6l5PpQQh+6O8uQ==`
- Location: `/home/ubuntu/.cache/lakeport/tasks/storage-p0-review-6ee85d46/wasm-sqlite/`

### Committed Source & Test Files (SHA-256)
- `packages/lakeport-plugin-storage/src/LakeportStorage.lean`: `5354fa8ac2b286c965e3c6788b6d4513042caaa33a6b66dcdddd7e6795cd51e7`
- `packages/lakeport-plugin-storage/src/LakeportStorage/SecureKV.lean`: `2a47b6dc3868a7d01d74473cbe5c9640749712c9f540dbf1a219009b744d1d7b`
- `packages/lakeport-plugin-storage/src/LakeportStorage/Sqlite.lean`: `1a5143e4614b393d46c2c1a61d03d304e8cfd1c9234f826520ac78147e771339`
- `packages/lakeport-plugin-storage/native/web/storage.mjs`: `7250b4cb0031a5186e37f2176e1b495e380c82776406d41aeb777596d2b39a99`
- `packages/lakeport-plugin-storage/native/web/sqlite-wasm-driver.mjs`: `c6af8db7426fd17962c75b607437fb2a1d0f26bb189d182c25ede7cb4074cbfc`
- `packages/lakeport-plugin-storage/native/linux/storage_linux.c`: `37da60b658b68b0709c5f210b3a327c1be0746bd4fdb5fc01ad93ba9d23546b5`
- `packages/lakeport-plugin-storage/native/windows/storage_win.cpp`: `a7c39df20436adf0c9d37ee1892d3ebf49881b6f1800e4edaa21c9f05cc594da`
- `packages/lakeport-plugin-storage/native/apple/StoragePlugin.swift`: `2652b9393be6e37ac60bbc6c57593062a73ae74d143b45f83fc0cc5931ca6766`
- `packages/lakeport-plugin-storage/native/android/StoragePlugin.java`: `69fd109d133d270b26344063e857e46612eb1d3cd9a97fd2060ddaaae5c28476`
- `packages/lakeport-plugin-storage/tests/lean_audit_and_fixtures.lean`: `b3ef9d374f3ea5e57b87d454ceb06cfae97d4b4a2d69a7a64650d81cce185aa09`
- `packages/lakeport-plugin-storage/tests/run_all.sh`: `f54f659736b45f28fda89ae8440fd1dec15b5e9385b3bc7bd9f2155759057ba7`
- `packages/lakeport-plugin-storage/tests/TestAndroidStorageCodec.java`: `2ec0a5e7858bc6ec7f766317783b0a7f8a32462f7010ccad4cc76722a2a0a1a3`
- `packages/lakeport-plugin-storage/tests/test_apple_storage.swift`: `2c7f18497b834dc91d0713c6d69fa5209ce2142a4455dc0343c512d3ac090d2d`
- `packages/lakeport-plugin-storage/tests/test_linux_storage.c`: `1e5daeb9be1dd061acdf58914b8e88440a589f8ee0b83e058091e7ac34d77b1f`
- `packages/lakeport-plugin-storage/tests/test_web_storage.mjs`: `9cad9ee494418878d73cbe75ad64f61e9ff47f0eb6c7ce556e2ae730a6652721`
- `packages/lakeport-plugin-storage/tests/test_windows_storage.cpp`: `beae25612d4fbabf6bbf75707b57b94385d045deed45c97f2c223be0f638f766`

### Retained Task Cache Receipts (`/home/ubuntu/.cache/lakeport/tasks/storage-p0-review-6ee85d46/`)
- `oleans/LakeportStorage/SecureKV.olean`: `fba8cb9325b5ecbe1a113798deb842076c46b7abccc07a925baaf08899c6e5ec`
- `oleans/LakeportStorage/Sqlite.olean`: `2f9e9f22fd6b840bac5915bd750d40a0ac8fab188f74793d88875efe23890aec`
- `oleans/LakeportStorage.olean`: `0c1fd243ae7a620b8b0be1b5329481dacdaec14406b027c9d138359ee80ab1bf`
- `fixtures/linux-real-sqlite.out`: `d663d73caf261635aa902a43891e6cbca6fa56c30fb4578ee58453adad96fb34`
- `fixtures/web-wasm-real-sqlite.out`: `fcde3fd1da5d2ee8bf62f0748387fe195210342c244d202e834d242cf8956833`
- `fixtures/apple-real-sqlite.out`: `1153f0e84be62dceaf55051443d454c205e410b69b4d12b1c3740b366431300c`
- `fixtures/windows-real-sqlite.out`: `ce5c8d30ed3c9ee24232bad58ed7eb93449111d3d9b8c44c6bc18245184979ca`
- `logs/lean-audit.log`: `1bcdf3209b93d6e5da020a111ec1a12f41154a359471865df6a4fa70078035ac`
- `logs/lean-cross-decode.log`: `2da7742fc0b6f491be354c36762d2e7432795b9ffe6cdb15f0a6b10febebb654`
- `logs/test-web-storage.log`: `7e44754bb6e89f101c33811a3414320bb1ebd39112c7cc3e26558fe738a02dfe`
- `logs/web-parity.log`: `465037e5769295d4c393dfb6dfb022d8cd7e74b5732a1c97ff74e66a09ffb8b6`
- `logs/test-android-jvm.log`: `ebd338a838bb0ac6e7bbeaa373a5d3dd6aab7f8251232cfc69a4db0583ac0089`

---

## 7. Resource, Cleanup, and Replay Delta Notice (Proof-Owner 249)

- **Resource & Isolation Record**:
  - Historical local gates ran sequentially and used `pure-compile.lock`. Their logged `MemAvailable` and `cgroup_headroom` values were both 45.32–46.55 GiB: parent review found that the old runner substituted host memory for the unlimited root cgroup and missed finite ancestor limits. Those logs do not establish the required raw cgroup headroom or acquisition of the second shared compile lock. The engine and codec results above retain their stated empirical scope. Zero `/dev/shm` usage was reported.
  - Parent runner repair now reads the current unified cgroup and every ancestor, checks exact byte thresholds without rounding, refuses unreadable controller data, and acquires `pure-compile.lock` then `lean-build.lock` without waiting for Lean compile and decode commands. See [runner_safety.py](../../packages/lakeport-plugin-storage/tests/runner_safety.py) and [test_runner_safety.py](../../packages/lakeport-plugin-storage/tests/test_runner_safety.py). Five lightweight negative test groups passed; a live resource-only check correctly refused at approximately 14.35 GiB raw headroom despite approximately 46.76 GiB host memory. No storage compiler or engine suite was rerun for this operational repair.
  - Remote `macos-vm` ran 1 serialized CLI `swiftc` + binary execution in `/tmp/lakeport-storage-apple-6ee85d46` (no UI/simulator) and deleted the temp directory on exit.
  - Remote `windows-dev` was checked for free RAM first (5.24–5.33 GiB free >= 3 GiB threshold; zero external processes touched/killed), ran 1 serialized MSVC compile + execution in `%TEMP%\lp-storage-win-6ee85d46`, and cleaned up both the temp directory and `%LOCALAPPDATA%\Lakeport\sqlite-v1\win_test_*`.
  - Temporary compiled binaries and class directories removed locally; prior cache `/home/ubuntu/.cache/lakeport/tasks/storage-p0-t3-830ef53b/` left intact.
- **Replay Delta Notice for Proof-Owner 249**:
  - **Modified Lean Module**: `LakeportStorage.Sqlite` (`packages/lakeport-plugin-storage/src/LakeportStorage/Sqlite.lean`).
  - **Dependent Root Module**: `LakeportStorage` (`packages/lakeport-plugin-storage/src/LakeportStorage.lean`, unchanged source, re-elaborated against updated `LakeportStorage.Sqlite.olean`).
  - **Unchanged Module**: `LakeportStorage.SecureKV` (`packages/lakeport-plugin-storage/src/LakeportStorage/SecureKV.lean`).
  - **Verification Status**: Compiled cleanly under Lean 4.35.0 with `-DwarningAsError=true`, independently verified by `leanchecker LakeportStorage.Sqlite LakeportStorage`, and all 55 public theorems audited via `#print axioms` (standard 3 axioms only). Ready for full-repo proof-audit replay.

## Parent printed-axiom admission correction

The runner previously accepted a minimum of 40 matching log lines and searched for a short list of forbidden axiom names on the first output line. That did not establish all 55 expected subjects or reject arbitrary custom axioms, especially in multiline Lean output. It now uses [verify_axiom_log.py](../../packages/lakeport-plugin-storage/tests/verify_axiom_log.py) to require exactly one complete record for every named `#print axioms` subject in the committed fixture and allow only `propext`, `Classical.choice`, and `Quot.sound`.

Four lightweight test groups reject missing, duplicate, wrong or truncated records, custom/forbidden axioms on continuation lines, and empty/duplicate expected subject inventories. The historical real Lean log verifies as 55 subjects with the standard three-axiom union. This is a printed-output policy check, not a fresh Lean execution or an independent logical kernel replay. The other engine and device acceptance boundaries above remain unchanged.

## Parent promotion preparation and deterministic Web test coverage

A storage-only candidate was checked against `main` `b9569bc6`: all seven
transitive Lean source hashes in the storage replay receipt and all six native
plugin interface files match that base. The package and two storage notes apply
cleanly without CLI, renderer or other host implementation changes. This is
promotion preparation, not a merged revision or a new whole-host acceptance run.

The parent removed hard-coded historical task-provider lookup from the Web test
harness. `LAKEPORT_SQLITE_WASM_MODULE` now selects an exact existing provider file;
a missing explicit provider fails instead of falling back. Set
`LAKEPORT_STORAGE_TEST_REQUIRE_REAL=1` to require real-engine execution, or
`LAKEPORT_STORAGE_TEST_ONLY_CONTRACT=1` for deterministic contracts-only checks.
These modes cannot be combined. An explicitly supplied Lean-fixture file must
contain nonduplicate `FIXTURE_QV2` and `FIXTURE_TXV2` JSON payloads instead of
silently falling back to handwritten values.

Eight provider/coverage fixture groups pass. The actual contracts-only suite
reports **11 passed, 1 skipped**, `wasmRealExecuted=false` and
`leanFixtureInputsProvided=false`; skipped real-engine coverage is no longer
counted as a pass. No C/Lean/Wasm compiler or real SQLite-Wasm engine was launched
for this preparation. Native adapter and Lean library sources remain byte-exact
with the previously recorded package acceptance. Fresh real-engine execution of
the revised harness and candidate CI remain required before promotion.

### Storage-only hosted candidate gate

The promotion candidate adds a five-minute storage step to the existing
Ubuntu CLI/Lean CI job; it adds no runner or workflow trigger. Its workflow-only
script refuses accidental local execution. It compiles the seven library dependencies, the test harness’s additional
JSON aggregate closure, and three storage modules from the candidate checkout with pinned
Lean 4.35.0, runs leanchecker and the named axiom policy, executes real Linux
SQLite under ASan/UBSan and pinned official SQLite-Wasm in Node, and asks Lean to
decode both engines' actual outputs. The official provider tarball is pinned
to version and SHA-512 before extraction; real-provider and Lean-fixture flags
are mandatory. Source/tool/output hashes and raw outputs are retained in an
unsigned component receipt with seven-day CI artifacts. This hosted step remains
UNRUN until its PR workflow executes. Local source/coverage tests do not replace
that gate or establish browser OPFS/Android-device behavior.

The first hosted run (`45116603878`, PR head `ecc8d126`) compiled the package
and completed leanchecker, then failed before the named audit/engine steps:
`lean_audit_and_fixtures.lean` imports the `LakeportJson` aggregate, whose `.olean`
was missing from the isolated test path. The runner now compiles its five
additional unchanged JSON modules rather than borrowing an ambient cache, and
prints captured Lean diagnostics on failure. The failed log and partial artifact
are retained; this is a runner-dependency correction, not a library/adapter
source change or a passing hosted storage result.
