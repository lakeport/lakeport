# Android HMR Lifecycle Independent Review & Live Acceptance

- **Review date**: 2026-11-22
- **Branch**: `t3/review-android-hmr` (parent `648c377e`, containing Android HMR cherry-pick `7639fbb7` from `f667106d`, C runtime 29 `a89c14eb`, proved renderer `77b6516b`)
- **Separate shared-layout dependency commit**: `ccb3f9e5` (`git cherry-pick -x a5a12da1b2dd36ff56d62d998e17e6d18dae19d3`; integrated root `e6cdf6c7`) — reported separately from owned Android fixes below.
- **Owned scope**: `packages/lakeport-android/**` + this unnumbered review note only. No edits were made to CLI, compiler, shared canonical Linux/layout C, Apple, Windows, other plugins (including storage plugin Android Java), benchmarks, or proof-audit.

---

## 1. Component Bindings & Provenance

| Component | Source / Binding | SHA-256 / Receipt | Fresh vs Reused |
|---|---|---|---|
| Shared canonical layout C | `packages/lakeport-desktop/linux/layout_native.c` (via dependency cherry-pick `ccb3f9e5` = `a5a12da1b2dd36ff56d62d998e17e6d18dae19d3`) | `95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37` | Dependency cherry-pick (unmodified by reviewer) |
| C runtime 29 | `packages/lakeport-web/host/lakeport.h` + `packages/lakeport-host/native/dev/runtime_module.h` (`a89c14eb`) | Present in parent `648c377e` | Parent tree |
| 220-module current Lean closure (Entry2 + Style) | `/home/ubuntu/.cache/lakeport/tasks/android-review-20261122/android-closure/receipt.json` (`verified 220 current modules` via `tools/verify-runtime-closure.py`) | Receipt `217e4e0c20c671b8b538f631d8a925baf7870c4d6babf4293b39324f5c0586f6` | 195 `.c` modules verified byte-identical (`source_sha256` + `.olean` + `.c` match) from `web-acceptance-20261122` (2) and `unify-history.drzeyr/root-promotion` (193); 25 proved-renderer/downstream `.c` modules compiled fresh sequentially (`lean -j1`, `LEAN_NUM_THREADS=1`, bounded compile locks) |
| Borrowed `3e7aca69` CLI | `/home/ubuntu/.t3/worktrees/lakeport/t3-678fff31/packages/lakeport-cli/bin/lakeport` (**borrowed prebuilt CLI, NOT rebuilt from HEAD**) | `3378f0680f14114bf0e757611afaaa568b68a79ac87e81bb6002bb2cdf39cc71` | Reused read-only with `LAKEPORT_REPO` bound to this worktree and toolchain overlay |
| Android NDK | NDK `28.2.13676358`, minSdk API 24 (`aarch64-linux-android24-clang`, `x86_64-linux-android24-clang`) | Bound in `.lakeport/toolchain.json` | Installed toolchain |
| Live APK (`dev.lakeport.reviewhmr`) | Built by `lakeport dev --platform android` from real compiled Lean Counter root + 220-module closure + owned Android fixes + `layout_native.c` (`95d6ffed...`) | `133e0b5037ec7f0d051d6a771eb99230c293a453abde132903309b0c0af4cfdd` (dev pubkey `43d1c7109ee7cbff717691ac8b54aace396c698e0ac05611f384537e10286e5c`) | Fresh build |

---

## 2. Independent Code Review Findings & Owned Fixes

All 15 files modified by `f667106d` / `7639fbb7` (`lp2_jni.c`, `native_wire_jni.c`, `jni-exports.map`, `LakeportSession.java`, `HostEffects.java`, `LakeportActivity.java`, `LakeportAndroidRenderer.java`, tests, and scripts) were audited line-by-line against C runtime 29 (`a89c14eb`), `runtime_module.h`, `module_loader.c`, and `ApkPackager.lean`.

### 2.1 Defects Found & Fixed (Owned Android Commit)

1. **C runtime 29 NULL buffer dereference on unlinking instances (`packages/lakeport-android/c/lp2_jni.c`)**
   - **Finding**: Under C runtime 29 (`a89c14eb`), `lp_in_buf()` / `lp_public_buf()` / `lp_held_buf()` return `0` (`NULL`) when an instance is `unlinking` (e.g. during teardown or sticky-handle refusal). `lp2_jni.c` passed `(void*)(uintptr_t)in_buf(inst)` directly to `GetByteArrayRegion` / `NewByteArray` without checking for `0`, risking UB/SIGSEGV on concurrent or unlinking calls. A stale comment on L33 also referenced `api->lifecycle(h)` instead of `api->output_status(h, 0)`.
   - **Fix**: Added explicit `if (!p)` fail-closed guards in `checkpoint()`, `restore()`, `dispatch0()`, `read_public()`, and `read_held()` (returning `LP_E_INVALID_HANDLE` / `NULL`), updated stale comment to `api->output_status(h, 0)`, and added synthetic C runtime 29 unlinking-NULL regression coverage in `hmr_lifecycle_stub.c` (`msg_id == 96u`) and `HmrLifecyclePolicyTest.java`.

2. **Pending-write HMR race between worker I/O completion and scheduler delivery (`packages/lakeport-android/java/dev/lakeport/runtime/session/HostEffects.java`)**
   - **Finding**: In `executeSimpleHttp`, `executeHttpRequest`, `executeHttpStream`, and `executePluginInvoke`, `activeHttpRequests.remove(id)` / `activePluginInvokes.remove(id)` ran inside the worker thread's `finally` block *immediately after* `scheduler.schedule(...)` enqueued the completion callback. Between worker completion and main-thread callback execution, `hasPendingNonReconcilableEffects()` returned `false`, allowing HMR cutover to admit while a mutating HTTP POST/PUT/PATCH/DELETE or plugin invoke completion was queued for delivery.
   - **Fix**: Kept the active tracking entry populated until the scheduled delivery runnable finishes on the session thread (falling back to immediate removal in `finally` only if no delivery runnable was scheduled or `schedule()` threw). Added regression tests in `HmrLifecyclePolicyTest.java` for both completed-POST and completed-plugin-invoke queued-delivery windows.

3. **Lost IME text & permanent HMR deferral deadlock on `InputConnection.finishComposingText()` (`packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java`)**
   - **Finding**: `afterTextChanged` intentionally suppressed `input()` while a composing span was active (`getComposingSpanStart >= 0`), and `hasPendingInputDraft()` deferred HMR whenever widget text diverged from committed mirror value. When an IME finished composition via `InputConnection.finishComposingText()` (without modifying text characters, so `afterTextChanged` does not re-fire), the composed text was never dispatched to `session.input()`, leaving the draft permanently uncommitted and permanently deferring HMR.
   - **Fix**: Overrode `FrameEditText.onCreateInputConnection()` with an API-3-safe `InputConnectionWrapper` that checks `finishComposingText()` and dispatches `input(v, cur)` when the finished text diverges from committed mirror state (avoiding double-dispatch during `commitText()`, which removes composing spans before `content.replace()`). Added live started-session widget regression coverage in `HmrAndA11yWidgetTest.java`.

4. **Incomplete native-view rollback on mid-relayout `updateView` failure (`packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java`)**
   - **Finding**: If `relayout()` updated Android `View` properties on native view A (`factory.updateView(viewA, newPropsA)`) and subsequently threw while updating native view B (`factory.updateView(viewB, badPropsB)`), `NativeViewBackup.restore()` restored Java `NodeView` references but did NOT revert the already-mutated Android `View` properties on view A.
   - **Fix**: Tracked `propsMutated` on `NativeViewBackup` so `restore()` invokes `factory.updateView(nativeView, props)` with the prior snapshot when a native view was mutated before rollback. Added a 2-native-view rollback regression test in `HmrAndA11yWidgetTest.java`.

5. **Android validation-error consumer alignment (`packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java`)**
   - **Finding**: Following dependency commit `ccb3f9e5` (`a5a12da1`, `layout_native.c` SHA `95d6ffed...`), `measure_input_error` uses `base_fs * 0.8125f` (with `16.0f` fallback), weight `400`, wrapped `line_height = 1.3f`, and `+ 4.0f` vertical margin (Linux/Windows/Apple render at `y = box_h + 3.0f`). Android previously used `px(2)` top padding and omitted explicit weight `400`, `1.3f` wrapped line-height, and `16f` fallback.
   - **Fix**: Aligned `v.error` styling in `LakeportAndroidRenderer.java` to `px(3)` top padding, `resolveFont(s.font_family, 400, false, 0x20)`, `1.3f` wrapped line-height via API-1-safe `setLineSpacing`, `BREAK_STRATEGY_SIMPLE`, and `16f` base font-size fallback. Added comprehensive styled validation-error widget test `styledInputValidationErrorFlowHitTestFocusAndScrollClip` in `HmrAndA11yWidgetTest.java` covering show, clear, preserved `44px` CSS control height (`total = field + error`), zero overlap with next sibling, native C hit-test exclusion of error band, non-clickable/non-focusable error band + next-input focus, and `FrameScrollView` vertical overflow/pixel clipping.

### 2.2 Audited & Confirmed Clean (No Bypass / No Race)

- **`jni-exports.map` & `native_wire_jni.c`**: Removing `JNI_OnLoad` / `JNI_OnUnload` matches `ApkPackager.lean:732` (`expectedJni` derived from `javac -h`) and is NOT a workaround of the APK export guard. Every native entrypoint in `native_wire_jni.c` either invokes `jni_cache_ensure(e)` (mutex-guarded double-checked initialization with acquire/release atomics) or checks `atomic_load_explicit(&jni_cache_ready, memory_order_acquire)` with full `FindClass` fallback. Process-lifetime global refs for app `ClassLoader` classes are safe for Android app lifecycle.
- **`lp2_jni.c` call-duration pinning & `dlclose` safety**: Route acquire/release tracks `active_calls` and `closing` under mutex; `lp_dev_module_unload()` is called only after `dispose()`, `release() == LP_OK`, and `output_status(h, 0) == LP_E_INVALID_HANDLE`, pinning the shared object on sticky handles (`output_status != LP_E_INVALID_HANDLE`). Verified in 120-swap synthetic soak (`mapped_so@20=1`, `mapped_so@120=1`, `mapped_so_after_dispose=0`) and across multiple real compiled Lean `.so` generations in live Android 15 emulator PID `28179`.

---

## 3. Pre-Existing Failure Classification & Component Handoff: `RasterUploadTest`

**Explicitly NOT claiming "all Android tests PASSED"**: `packages/lakeport-android/widget-test/src/dev/lakeport/runtime/ui/RasterUploadTest.java` fails (`1 error` out of `10` widget tests).

- **Baseline `549b9516` reproduction**: Exported pre-HMR, pre-C-runtime-29 baseline `549b9516` into an isolated build directory, compiled its `liblakeport_lp2_host_jni.so` + Java sources, and executed `RasterUploadTest`. Observed the **exact identical `NullPointerException`** on `549b9516`, classifying it as **pre-existing** (not an Android HMR, C runtime 29, or `a5a12da1` regression).
- **Exact failing stack**:
  ```
  java.lang.NullPointerException: Cannot invoke "dev.lakeport.runtime.NativeFrameSnapshot$GradientRef.raster(double, double, double, double, double)" because "doc.root.paint.precise_gradient" is null
      at dev.lakeport.runtime.ui.RasterUploadTest.currentFrameGradientUploadsAndDrawable(RasterUploadTest.java:25)
  ```
- **Exact source & component handoff**:
  - **Component**: Shared canonical layout C (`packages/lakeport-desktop/linux/layout_native.c`, lines `12644–12659`).
  - **Root cause**: `layout_native.c` constructs a synthetic host viewport box `doc->root` (id `-1`, `LP_TAG_KIND_DOCUMENT`) and explicitly calls `build_cascade(bc, NULL, &queries->document, NULL, vp, &root->style)` with `sheet = NULL`. Consequently, author stylesheet `* { background-image:linear-gradient(red,blue); }` cascades onto `html` (id `-2`, L12659), `body` (id `-3`, L12680), and `mount` (id `-4`) — surfaced on `doc.canvas.source` — leaving `doc.root.paint.precise_gradient` null.
  - **Handoff**: Owned by shared canonical layout / CSS canvas-root propagation owners (not modified by this Android review).

---

## 4. Verification Matrix

> **Note on timings**: Host root executed a bounded 8 GiB `memory.reclaim` at `22:54:20Z` (restoring `app-t3code-agents.slice` headroom `12.98 -> 21 GiB`, `oom_kill=11` unchanged). All timings recorded below are from this cache-managed window and are **non-final**.

### 4.1 Tier A — Host, JNI, Sanitizer, NDK API 24 & Widget Suites

| Suite | Scope / Fixtures | Result | Key Receipt |
|---|---|---|---|
| `run-hmr-lifecycle-tests.sh` | Synthetic C `LpDevRuntimeApi` stubs (not compiled Lean roots), `-Xcheck:jni` | **PASS** | 120 swaps (`mapped_so@20=1`, `@120=1`, `after_dispose=0`, `rss@20=80772KB`, `@120=82320KB`), queued-delivery POST & plugin invoke HMR blocks, C runtime 29 NULL `in_buf()` fail-closed |
| `run-host-tests.sh unit` | Actual C layout (`layout_native.c` `95d6ffed...`) + 14 standalone `-Xcheck:jni` suites + API 24 `api-check` | **PASS** | `TOTAL PASS: 2024 checks, 0 failures`; all 14 standalone JNI suites PASS; `api-check` PASS against API 24 |
| `test-owning-frames.sh` | Actual C frame JNI + ASan/UBSan + NDK API 24 `arm64`/`x86_64` shared links | **PASS** | Zero sanitizer findings; NDK API 24 `aarch64` & `x86_64` links clean |
| NDK API 24 `lp2_jni.c` direct compile | `-std=c11 -O2 -fPIC -Wall -Wextra -Werror` (`prod` & `-DLP_NATIVE_DEV=1`, `aarch64` & `x86_64`) | **PASS** | Zero warnings across all 4 variants (`post-ndk-lp2.sha256`) |
| `widget-test/run.sh` | Robolectric API 28 (`mdpi`, `@GraphicsMode(NATIVE)`), actual C layout (`95d6ffed...`) | **9/10 PASS, 1 PRE-EXISTING ERROR** | `WidgetRegressionTest` (1/1), `ScrollWrapperTest` (1/1), `TextPointerTest` (1/1), `HmrAndA11yWidgetTest` (6/6, including `styledInputValidationErrorFlowHitTestFocusAndScrollClip`, live `finishComposingText()` auto-flush, and 2-native-view rollback) PASS; `RasterUploadTest` (0/1) pre-existing NPE (§3) |

### 4.2 Tier B — Live Android 15 Emulator Acceptance (`lakeport-hmr-20261118`, `emulator-5554`)

All UI actions (launch, deep-link, taps, accessibility snapshots) were driven exclusively via `device_open`'s bound `agent-device` command, with visual inspection via `device_screenshot`. `adb` was used only for APK install, `logcat`, `pidof`, and a single dedicated port `adb reverse tcp:40995 tcp:40995` (cleaned up via `adb reverse --remove tcp:40995`). Session closed with `device_close(shutdown=false)`.

All transitions occurred inside the **same Android process PID `28179`** with **actual compiled Lean roots** (220-module verified closure, no synthetic C substitution, no JS/remote fallback):

| Gate | Action / Edit | Observed Result (PID `28179`) | Visual / Logcat Receipt |
|---|---|---|---|
| Initial boot & interaction | Launch `dev.lakeport.reviewhmr`, tap `Increment` (`@e23`) | Count `0 -> 1`; Doc 256 a11y clean (`scroll-area`, `Counter`, `0`/`1`, `Increment`) | Cream `#fff3cd` screenshot verified |
| Signed HMR attach | `lakeport://hmr?url=http://127.0.0.1:40995` | `Native HMR admitted reload=2 sha=2455242c...`; count `1` preserved | Same PID `28179` |
| **Gate A**: Failed Lean proof | Edit `Counter.lean` (`+1 -> +2`) without updating `CounterLaws.lean` | `[hmr] rebuild failed in lean (CounterLaws)`; old gen kept live; tap `1 -> 2` (`+1`) | Same PID `28179`, zero candidate published |
| **Gate B** (closed deferred gate 1): Live Counter `+1 -> +2` | Update `CounterLaws.lean` proofs for `count + 2` | `Native HMR admitted reload=3 sha=e67a5c6e...`; count `2` preserved across reload; tap `2 -> 4` (`+2`) | Same PID `28179`, real Lean behavior swap |
| **Gate C**: Live CSS hot-swap | Edit `src/app.css` (`#fff3cd` cream -> `#d8f3dc` green) | `[hmr] css hot-swap (66ms)` -> `Native HMR styles admitted seq=3 baseSha=e67a5c6e...`; count `4` preserved; tap `4 -> 6` (`+2`) | Green `#d8f3dc` + `6` screenshot verified |
| **Gate D** (closed deferred gate 2): Incompatible `Hmr.load` refusal/rollback | Edit `src/Hmr.lean` to self-consistent v2 tag byte `1` (passes Lean build & `Hmr.law`, fails restore of v1 `0`-byte checkpoint) | Candidate `fca71684...` loaded & **refused before publication**: `Native HMR candidate refused; keeping installed app` (`IllegalStateException: candidate cannot restore canonical state` at `LakeportSession.java:285`); count `6` preserved; tap `6 -> 8` (`+2`) | Same PID `28179`, old generation intact |
| **Gate E** (bonus): Unadmitted-base-sha stylesheet refusal | Edit `src/app.css` to `#dbeafe` blue while dev server targets refused `fca71684...` | **Refused before publication**: `Native stylesheet candidate error; behavior session unchanged` (`IllegalStateException: stylesheet belongs to an unadmitted behavior generation` at `LakeportActivity.java:373`); green `#d8f3dc` preserved; tap `8 -> 10` (`+2`) | Green `#d8f3dc` + `10` screenshot verified |

---

## 5. Trust Boundaries, Lean Proof Status & Explicit Unknowns

- **Lean proof / axiom status**: Zero repository Lean proofs were modified (`packages/lakeport-android/**` + this note only). App-level `CounterLaws.lean` and `Hmr.lean` proofs in the temporary starter project were compiled by `lean 4.35` with zero `sorry`.
- **Trusted components**: Borrowed `3e7aca69` CLI (`3378f068...`), upstream Lean `Init`/`Std` Android archives, Android NDK `28.2.13676358`, Android 15 x86_64 emulator ART/Bionic runtime, and Ed25519 signature verification in `NativeDevClient`.
- **Explicitly unverified / unknown / unsupported**:
  1. **Physical TalkBack screen-reader traversal**: Verified via Android accessibility node tree (`agent-device snapshot` and Robolectric `AccessibilityNodeInfo`), NOT physical TalkBack gestures/audio on a handset.
  2. **Hardware / real CJK IME keyboard**: Verified via synthetic `InputConnection` (`setComposingText` / `finishComposingText`) in Robolectric widget tests, NOT a live Japanese/Chinese/Korean IME on a physical device.
  3. **Physical `arm64-v8a` Android hardware**: `arm64-v8a` NDK API 24 compilation and shared linking verified; live execution ran on `x86_64` Android 15 emulator.
  4. **Native-view (`<native-view>`) HMR adoption**: Explicitly unsupported/refused during HMR cutover as a deliberate safety boundary (`HmrLifecyclePolicyTest` verifies refusal; rollback on non-HMR `relayout()` is fixed and tested).
  5. **`RasterUploadTest.currentFrameGradientUploadsAndDrawable`**: Pre-existing failure on `doc.root.paint.precise_gradient` (handed off in §3).
