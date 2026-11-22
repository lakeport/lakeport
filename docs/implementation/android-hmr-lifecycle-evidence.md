# Android HMR Lifecycle, Accessibility, and JNI Unload Evidence

- **Branch**: `t3/android-hmr-lifecycle` (branched from `549b951692103e63a450c636dbf82fa7d8f0237e`)
- **Owned scope**: `packages/lakeport-android/**` + this new unnumbered evidence note
- **Preserved invariants**: ABI 5 (`LP_ABI_VERSION = 5`), wire schema 3 (`LP_WIRE_SCHEMA = 3`), compiled Lean runtime preserved without silent JS/remote fallback, zero Lean/shared-C/CLI/Apple/workflow/brand edits.

---

## 1. Proof Status and Explicit Trust Boundaries

- **Executed Lean decisions / proofs**: **None modified.** No `.lean` source, theorem, or axiom was added or changed in this task; all work lives in Java/JNI/C/OS host glue and tests under `packages/lakeport-android/`.
- **Empirical host / JNI / OS trust boundaries**:
  - **Pending-effect HMR policy** (`HostEffects.java`, `LakeportSession.java`):
    - Cancel-and-rebind is permitted only for side-effect-free cancelable effects: timers (`sleepMs` / `after`), local KV reads (`KV_GET`), and read-only HTTP methods (`GET`, `HEAD`, `OPTIONS`).
    - Explicit quiescent refusal blocks HMR admission when any local write (`KV_SET`, `KV_DELETE`, `CLIPBOARD_WRITE`, `HAPTICS`), remote HTTP write (`POST`, `PUT`, `PATCH`, `DELETE`, or unknown method), WebSocket, plugin invoke, or plugin subscription is active.
    - Remote HTTP cancellation is **cooperative only** (disconnecting the socket/setting the cancellation token); the host never invents exactly-once remote delivery or replays writes across candidate admission.
  - **IME composition & pending input drafts** (`LakeportAndroidRenderer.java`, `LakeportActivity.java`):
    - `EditText` `TextWatcher.afterTextChanged` refuses to dispatch provisional composing spans (`BaseInputConnection.getComposingSpanStart(text) >= 0`) into canonical mirror/session input, and flushes uncommitted non-composing drafts on IME editor actions.
    - HMR admission defers whenever `hasActiveInputDeferral()` (`hasActiveComposition() || hasPendingInputDraft()`) is true.
    - Fixed `captureInteractiveState()` to check `target.isFocused()` instead of `target.hasFocus()`, which previously matched ancestor `ViewGroup` containers (e.g., `id = -2`) before reaching the focused `EditText` and broke focus/selection restoration across HMR.
  - **Atomic rollback, superseded candidates, and stale generations** (`LakeportAndroidRenderer.java`, `LakeportSession.java`, `LakeportActivity.java`):
    - `relayout()` / `updateStylesheet()` stage newly created/replaced views and native-view mounts (`ensureStaged`, `installMountsStaged`, `NativeViewBackup`), deferring disposal of replaced views/mounts until commit succeeds; any failure restores the previous widget tree, stylesheet, scroll root, and native views.
    - Superseded HMR candidates are disposed cleanly; retired sessions suppress late callbacks (`s != session || session.isRetired()`, ignoring `"disposed:*"` terminal reports on retired sessions).
  - **JNI module unload & refcount safety** (`lp2_jni.c`):
    - Per-route `active_calls` refcount + `closing` flag under `route_lock` with paired `jni_route_acquire()` / `jni_route_release()`.
    - High-bit dynamic handles fail closed (`LP_E_INVALID_HANDLE`) on stale, released, foreign, or wrong-thread calls and never fall back to `builtin_api`.
    - Before `lp_dev_module_unload()` (`dlclose`), `lp2_jni.c` checks both `release() == LP_OK` and `output_status(h, 0) == LP_E_INVALID_HANDLE` (note: real `lakeport_runtime.c` returns `0` / `LP_UNINIT` from `lp_lifecycle(invalid)` vs `LP_E_INVALID_HANDLE = -14` from `lp_output_status(invalid, 0)`). If live handles/objects remain ("sticky" modules), the route detaches (`handle = 0`) and pins the loaded `.so` until process exit rather than risking unsafe `dlclose`.
  - **Native-view cross-module handoff** (`LakeportSession.java`):
    - Explicit unsupported gate (`"native-view adoption requires reconciliation"`) rejects hot replacement when either the active tree or the candidate tree contains a native view, instead of performing a silent reset or unsafe unproved view handoff.
  - **Scroll-root & text accessibility (doc 256)** (`LakeportAndroidRenderer.java`):
    - `effectiveEnabled(Element)` keeps text nodes enabled/exposed; `nonEmptyOrNull(String)` prevents blank `contentDescription` overrides; `applyScrollbarAndOverscroll()` sets non-overflowing `docScroll` / `docHorizontal` wrappers to `focusable = false` and `IMPORTANT_FOR_ACCESSIBILITY_NO` while keeping overflowing scroll containers focusable and accessible.
  - **Android APK packaging fix (caught by live APK build)** (`c/jni-exports.map`):
    - Removed `JNI_OnLoad;` and `JNI_OnUnload;` from global exports so dynamic exports strictly match `packages/lakeport-cli/src/LakeportCli/ApkPackager.lean:733` (`Java_dev_lakeport_runtime_*`). `native_wire_jni.c` already lazily initializes `jni_cache` via `jni_cache_ensure(e)` on first call.

---

## 2. File and Line Inventory

### Modified Production Files (`packages/lakeport-android/`)
- `packages/lakeport-android/c/lp2_jni.c`:
  - `L58-L60`, `L75-L120`: `active_calls`, `closing`, `jni_route_acquire()`, `jni_route_release()`, fail-closed high-bit validation.
  - `L159-L205`, `L218-L256`: `output_status(h, 0) != LP_E_INVALID_HANDLE` unload guard and sticky-module detach (`handle = 0`) without unsafe `dlclose`.
- `packages/lakeport-android/c/native_wire_jni.c`:
  - `L313-L340`, `L362`, `L409-L420`, `L493`, `L511-L515`: fixed 8 `-Werror=misleading-indentation` warnings under GCC ASan/UBSan.
- `packages/lakeport-android/c/jni-exports.map`:
  - `L1-L8`: restricted global symbols to `Java_dev_lakeport_runtime_{Lp2Native,NativeWire,NativeStyleFrame}_*`.
- `packages/lakeport-android/java/dev/lakeport/runtime/session/HostEffects.java`:
  - `L331-L396`: `isCancelableForHmr()`, `hmrCategory()`, `normalizedHttpMethod()`, `isSafeReadHttpMethod()`.
  - `L744-L760`, `L831-L865`, `L937`, `L998-L1150`, `L1286-L1320`, `L1445`: tracked `ActiveHttp` (read vs write), `activeLocalWrites`, cooperative cancellation tokens, `hasInFlightEffects()`, `hotReplacementBlocker()`.
- `packages/lakeport-android/java/dev/lakeport/runtime/LakeportSession.java`:
  - `L113`, `L147-L166`: `volatile boolean retired`, `isRetired()`, `hasInFlightEffects()`, `hotReplacementEffectBlocker()`, `isNativeViewElement()`.
  - `L209`, `L236-L276`, `L625-L626`: `requireHotQuiescence(boolean reconcileEffects)`, `prepareHotReplacement(Lp2Client, boolean)`, scoped `LakeportPluginRegistry` propagation, and explicit native-view unsupported gate (`"native-view adoption requires reconciliation"`).
- `packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java`:
  - `L147`: `applyScrollbarAndOverscroll()` a11y/focusability gating based on overflow.
  - `L1610-L1646`: `hasPendingInputDraft()`, `hasActiveInputDeferral()`, and `captureInteractiveState()` `target.isFocused()` fix (`L1644`).
  - `L1719-L1769`: retired/stale generation callback guards (`committed`, `changed`, `guarded`, `current`, `pseudo`, `postRestyle`).
  - `L1825-L1862`: `EditText` IME composing guard (`getComposingSpanStart`) and editor-action draft flush.
  - `L1952-L1991`: `effectiveEnabled()`, `nonEmptyOrNull()`, composing-preserving `sync()`.
  - `L2002-L2177`: `NativeViewBackup`, `ensureStaged()`, `installMountsStaged()`, atomic `relayout()`/`updateStylesheet()` rollback and deferred disposal.
- `packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportActivity.java`:
  - `L96-L106`, `L339`, `L370-L454`: split `lastModulePublication` / `lastStylesPublication`, `hasActiveInputDeferral()` deferral, `renderer.pluginRegistry()` propagation to `nextRenderer`, explicit `"Native HMR styles admitted seq=... baseSha=..."` and `"HMR stylesheet admitted bytes=..."` logs.

### Added / Updated Tests & Harnesses (`packages/lakeport-android/`)
- **Added**: `packages/lakeport-android/test/native/hmr_lifecycle_stub.c` (547 lines) — synthetic C `LpDevRuntimeApi` test fixture (clean unload, sticky `.so`, effect emission, native-view markers, soak support).
- **Added**: `packages/lakeport-android/test/dev/lakeport/runtime/HmrLifecyclePolicyTest.java` (563 lines) — JNI lifecycle, cancel-and-rebind, quiescent refusals, superseded disposal, native-view gate, stale callbacks, and 120-swap `.so` soak under `-Xcheck:jni`.
- **Added**: `packages/lakeport-android/run-hmr-lifecycle-tests.sh` (52 lines) — standalone runner for `HmrLifecyclePolicyTest`.
- **Added**: `packages/lakeport-android/widget-test/src/dev/lakeport/runtime/HmrA11yFixture.java` (148 lines) — synthetic schema-3 document fixtures for Robolectric.
- **Added**: `packages/lakeport-android/widget-test/src/dev/lakeport/runtime/ui/HmrAndA11yWidgetTest.java` (459 lines) — 5 Robolectric widget tests covering doc 256 a11y, tall scroll containers, IME composing/draft deferral + focus/selection restore, atomic rollback, and stale generation suppression.
- **Updated**: `packages/lakeport-android/run-host-tests.sh`, `packages/lakeport-android/test-owning-frames.sh`, `packages/lakeport-android/widget-test/run.sh`.

---

## 3. Verification Results

> **Strict provenance separation**: Tier A uses **synthetic C / schema-3 test fixtures** to exercise host JNI, effect policy, and Android widget logic deterministically. Tier B uses an **actual compiled Lean counter application** built into an APK and executed on a live Android 15 emulator.

### Tier A — Synthetic C / Schema-3 Fixtures, Host Unit Suite, ASan/UBSan, and NDK Cross-Compile

| Gate | Command | Result | Key Metrics / Receipts |
| :--- | :--- | :--- | :--- |
| **JNI HMR Lifecycle & 120-Swap Soak** (synthetic C `LpDevRuntimeApi`, `java -Xcheck:jni`) | `OUT=/home/ubuntu/.cache/lakeport/tasks/android-hmr-lifecycle-20261122/dev-hmr bash packages/lakeport-android/run-hmr-lifecycle-tests.sh` | **PASS** (exit 0) | `liblakeport_lp2_host_jni.so` SHA-256 `3ed3e27f5f046645f6fba6cfbbf4232d2698be5b3d5359e6eb441c71e837e0f0`; `PASS android-jni-hmr-soak: swaps=120 mapped_so@20=1 mapped_so@120=1 mapped_so_after_dispose=0 rss@20=80672KB rss@120=82216KB`. Verified fail-closed routes, clean `dlclose`, sticky pinning, cancel-and-rebind (`sleepMs`, `kvGet`, HTTP `GET`), quiescent refusals (HTTP `POST` without replay, `KV_SET`/`KV_DELETE`/`CLIPBOARD`/`HAPTICS`, WS, plugin invoke + late callback suppression, plugin sub + unsubscribe, storage save + stale timer suppression), superseded disposal, native-view gate, stale callbacks. |
| **Robolectric Widget & A11y Tests** (synthetic schema-3 fixtures) | `bash packages/lakeport-android/widget-test/run.sh` (Maven surefire targeting `WidgetRegressionTest,ScrollWrapperTest,TextPointerTest,HmrAndA11yWidgetTest`) | **8/8 PASS** (exit 0) | `WidgetRegressionTest` (1), `ScrollWrapperTest` (1), `TextPointerTest` (1), `HmrAndA11yWidgetTest` (5: `counterAccessibilityExposesAllTextAndHidesNonScrollableDocRoot`, `tallDocumentKeepsDocScrollAccessibleAndFocusable`, `imeCompositionAndPendingDraftDeferralAndFocusSelectionRestore`, `atomicRollbackPreservesWidgetsStylesAndNativeViews`, `staleGenerationCallbacksNeverAdmit`). |
| **Android Host Unit Suite + API 24 DEX + `api-check`** | `OUT=/home/ubuntu/.cache/lakeport/tasks/android-hmr-lifecycle-20261122/host bash packages/lakeport-android/run-host-tests.sh unit` | **PASS** (exit 0) | `TOTAL PASS: 2024 checks, 0 failures`, plus `NativeStyleFrameTest`, `NativeSemanticFrameTest`, `ProductionLoaderRefusalTest`, `CompleteElementTest`, `OrderedNativePropertiesTest`, `TypedUiTest`, `NativeWireTest`, `SemanticJniAdmissionTest`, `NativeMirrorTest`, `NativeDataTest`, `NativeMetadataTest`, `SessionInstallFailureTest`, `NativeWebSocketTest`, effect payload & typed effect outcomes (53 checks), API 24 DEX build, and `api-check: PASS` (`host/evidence/api-check.json`, all >API 24 refs guarded). |
| **Owning Frames ASan/UBSan + NDK API 24 Links** (synthetic C facts) | `OUT=/home/ubuntu/.cache/lakeport/tasks/android-hmr-lifecycle-20261122/owning bash packages/lakeport-android/test-owning-frames.sh` | **PASS** (exit 0) | `PASS: actual C frame JNI (synthetic facts), ASan/UBSan, NDK arm64/x86_64 API24 shared links; no APK/device claim`. |
| **NDK API 24 `-Wall -Wextra -Werror` Cross-Compile** (`aarch64-linux-android24` & `x86_64-linux-android24`) | `clang --target={aarch64,x86_64}-linux-android24 -Wall -Wextra -Werror -c lp2_jni.c` (`-DLP_NATIVE_DEV=1` and prod) + `native_wire_jni.c` (`-DLP_NATIVE_DEV=1`) | **PASS** (exit 0, 0 warnings) | Receipts in `/home/ubuntu/.cache/lakeport/tasks/android-hmr-lifecycle-20261122/ndk-check.sha256`: `lp2_jni_dev_aarch64` `33778d7b…`, `lp2_jni_dev_x86_64` `775cca18…`, `lp2_jni_prod_aarch64` `70306048…`, `lp2_jni_prod_x86_64` `95c0455c…`, `native_wire_jni_dev_aarch64` `42af40ae…`, `native_wire_jni_dev_x86_64` `efdd2570…`. |

### Tier B — Actual Compiled Lean Counter App on Live Android 15 Emulator

- **Target**: `emulator-5554` (`lakeport-hmr-20261118`, `x86_64`, Android 15), package `dev.lakeport.crosshmr`, single Activity PID **`18689`** throughout.
- **UI automation**: Exclusively via bound `agent-device` session (`device_open`) and `device_screenshot` (no `adb` UI automation); `adb` used only for install, `reverse`, and `logcat`.
- **Source inputs** (retained under `/home/ubuntu/.cache/lakeport/tasks/android-hmr-lifecycle-20261122/device-hmr/app`, hashes in `source-inputs.sha256`):
  - `lakefile.toml`: `5fe40b71b3f1f0a135464809b3d78afaf56c48f9603e1a113e46503ff1117862`
  - `src/App.lp`: `534fc2232251c074cb90c57af49e568d49577bd268284b9968496da63eecc763`
  - `src/Counter.lean`: `d97497b5d9d635d73d3e22e436e447938aedeaf25d4204d1ce4f8619bd4274ad`
  - `src/CounterLaws.lean`: `077ecdf5ad968fda87607451f1a5bbd1b28684f146b0c737d9d182067996c95a`
  - `src/Hmr.lean`: `4c725aa5befb9aa49e0dc9434e44198a7d9fa7c6cab2bd0e4988e5a84d9ecb05`
  - `src/app.css`: `be6cc17c8d322202b0b2b7a51e4e913aba2f6e9ba77a6fba2cd61a90815503cc`
- **Built APK & Dev Origin**:
  - `starter.apk` SHA-256: `df79c7b97a02e873c9fa4dd4d8aae4a5912375784e1abfe6c26ff02e45ada17b` (built with `PRELAUNCH_GUARD: cgroup_headroom=23.31GiB host_avail=41.65GiB`; `dev.log` confirmed `5 module(s)` compiled via Lean in `105.1s`)
  - `developerPublicKeySha256`: `0976629f9e72fc61f713fd0d1752f5dfbad314302276276e3f66a032efe8c07f`
- **Observed Live Behavior (Single PID `18689`)**:
  1. **Doc 256 live Android 15 accessibility**: `agent-device snapshot --json` exposed `"Counter"` (`e21`), `"0"` (`e22`), `"Increment"` (`e23`/`e24`), all `enabled: true`, `visibleToUser: true` — count text is no longer omitted.
  2. **Interaction**: Tapped `@e23` → count advanced `"0"` → `"1"`.
  3. **Signed native HMR module admission (same PID `18689`)**: Attached `lakeport://hmr?url=http://127.0.0.1:43907` → logcat recorded:
     `11-22 22:24:09.651 18689 18689 I Lakeport: Native HMR admitted reload=2 sha=44eabe90714fd576077ab642c087b13329e8c63021962e01d4087c9189c32f29`
     State `"1"` preserved; tapping `@e23` advanced `"1"` → `"2"`.
  4. **Live CSS-only HMR edit (`src/app.css` `#ffffff` → `#fff3cd`, `#ddeeff` → `#bbf7d0`, same PID `18689`)**: `dev.log` recorded `[hmr] css hot-swap (85ms, 170fa61af8c5)`, logcat recorded:
     `11-22 22:24:17.264 18689 18689 I Lakeport: Native HMR styles admitted seq=2 baseSha=44eabe90714fd576077ab642c087b13329e8c63021962e01d4087c9189c32f29`
     State `"2"` preserved; `device_screenshot` visually confirmed the transition from white/blue (`"0"`) to cream/green (`"2"`); tapping `@e23` advanced `"2"` → `"3"` in PID `18689`.
- **Retained lightweight receipts** (`/home/ubuntu/.cache/lakeport/tasks/android-hmr-lifecycle-20261122`, reduced from `669 MiB` to `8.1 MiB` after removing bulky scratch/build dirs):
  - `device-hmr/logcat.txt`, `device-hmr/dev.log`, `device-hmr/source-inputs.sha256`, `device-hmr/live-apk.sha256`, `device-hmr/snap-initial.json`, `ndk-check.sha256`, `host/evidence/api-check.json`, `widget/target/surefire-reports/`.

---

## 4. Resource and Safety Measurements

- **Pre-build guard (APK build / `lakeport dev` launch)**: `cgroup_headroom = 23.31 GiB`, `host MemAvailable = 41.65 GiB`, `oom_kill = 11`.
- **Guard activation (22:24 UTC during live emulator session)**: `app-t3code-agents.slice` cgroup headroom fell to **`15.32 GiB < 16 GiB`** (`host MemAvailable = 33.89 GiB`, `oom_kill = 11` unchanged). Per urgent resource safety policy, no further Lean/compiler rebuilds were launched.
- **Post-cleanup snapshot (22:26:07Z–22:26:28Z)**:
  - Owned `lakeport dev` (`task-897`) stopped cleanly (exit 0), `adb reverse --remove-all` executed, emulator detached via `device_close(shutdown=false)`.
  - Host RAM: `MemAvailable = 31 GiB` (`59 GiB` total, `27 GiB` used).
  - Cgroup `app-t3code-agents.slice`: `memory.current = 42.19 GiB / 55.78 GiB` (`headroom = 13.59 GiB`), `oom_kill = 11` (unchanged throughout this task).
  - Disk: `50 GiB` available on `/` (`88%` used); owned task dir `/home/ubuntu/.cache/lakeport/tasks/android-hmr-lifecycle-20261122` cleaned from `669 MiB` → `8.1 MiB`.

---

## 5. Unrun, Deferred, and Out-of-Scope Gates (Honest Accounting)

1. **Live emulator Lean behavior edit (`Counter.lean +1 -> +2`) and incompatible `Hmr.load` rollback rebuild**: **DEFERRED** by the 16 GiB cgroup headroom safety guard (`app-t3code-agents.slice` dropped to `15.32 GiB < 16 GiB` at 22:24 UTC). Rollback, candidate disposal, and stale generation rejection are verified in Tier A (`HmrLifecyclePolicyTest` and `HmrAndA11yWidgetTest`), not re-triggered via live Lean rebuild on the emulator.
2. **Pre-existing out-of-scope failure — `RasterUploadTest.currentFrameGradientUploadsAndDrawable`**: Fails with `NullPointerException: doc.root.paint.precise_gradient is null` on the unmodified base (`549b9516`), owned by the C/Lean renderer (outside `packages/lakeport-android/**`).
3. **Physical `arm64-v8a` Android hardware**: **UNRUN** (only `x86_64` Android 15 emulator was tested live; `aarch64-linux-android24` was cross-compiled and linked with `-Wall -Wextra -Werror`).
4. **TalkBack screen reader, real hardware IME / Gboard CJK keyboard, and hardware native-view plugins**: **UNRUN / UNKNOWN** on physical/live Android (IME composing span deferral and native-view unsupported gate / rollback are verified via synthetic Robolectric and JNI tests only; normal text fill does not prove hardware IME).

---

## 6. Integration Notes

- **Clean cherry-pick / merge**: All changes are self-contained under `packages/lakeport-android/**` plus `docs/implementation/android-hmr-lifecycle-evidence.md` and preserve ABI 5 / wire schema 3.
- **Note for CLI / packager owners**: `packages/lakeport-cli/src/LakeportCli/ApkPackager.lean:733` (`expectedJni`) requires `liblakeport_lp2_host_jni.so` dynamic exports to match `Java_dev_lakeport_runtime_*` strictly. `packages/lakeport-android/c/jni-exports.map` was restored to match that contract (removing `JNI_OnLoad`/`JNI_OnUnload` introduced in `beff7251` while retaining lazy `jni_cache_ensure(e)`). If future JNI work intentionally needs `JNI_OnLoad`/`JNI_OnUnload`, `ApkPackager.lean:733` and `jni-exports.map` must be updated together.
- **Recommended follow-up when cgroup headroom ≥ 16 GiB**: Run the two deferred live-emulator Lean rebuild steps (`Counter.lean` behavior hot-swap and incompatible `Hmr.load` rollback) against a freshly launched `lakeport dev --platform android`, plus real physical `arm64-v8a` / TalkBack / hardware IME verification.
