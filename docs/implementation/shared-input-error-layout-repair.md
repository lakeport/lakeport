# Shared-Native Input Validation-Error Layout Repair & Regression Evidence

- **Status**: Canonical shared-C layout, paint facts, scroll extents, and hit-testing repaired in `packages/lakeport-desktop/linux/layout_native.c`; Linux GTK and Apple Swift error-row consumers aligned; deterministic C regression suite (`71/71 PASS` plain + ASan/UBSan on both Linux `gcc` and macOS `clang`), existing Linux layout + GTK4 host build (`207/207 PASS`), macOS `LakeportIOS` Swift 6 `-Werror` build + unit regression (`74/74 PASS`), and iOS 26.5 Simulator C + Swift 6 `-Werror` compilation/typecheck all pass.
- **Unrun / Blocked Gates (Explicit)**:
  1. **Compiled-Lean `AppleAppKitHybridConformance` live run (58 checks) and fresh `iPhone 17` iOS 26.5 Simulator visual screenshot re-capture**: **BLOCKED on absent `App.c` (`1247bc3d...`)** — prior wave/review cleanup deleted `App.c` before this task began, and this bounded task prohibits running local Lean/CLI (`no local Lean/emcc/CLI/browser`) or synthesizing a fake `App.c`. See Section 5 for the exact 2-step parent closeout command once `App.c` is re-emitted.
  2. **Interactive Linux GTK4, Windows Direct2D, and Android UI hosts**: **UNKNOWN / UNRUN** (Linux GTK4 compiled `-Wall -Wextra -Werror`; Windows C++ and Android Java audited read-only without editing other owners' files).
- **Base Commit**: `15a22d6ff61d0bce0fc71d81af17f0489c7a074d` (prepared checkout including Apple `6dde046a` + independent review `15a22d6f`).
- **Canonical Path Correction**: The canonical shared-native layout engine is `packages/lakeport-desktop/linux/layout_native.c`. `packages/lakeport-ios/Sources/CLakeportLP2/shared/layout_native.c` is a 1-line `#include "../../../../lakeport-desktop/linux/layout_native.c"` wrapper (not `packages/lakeport-host/native/shared/layout_native.c`, which does not exist; corrected in `docs/implementation/apple-hybrid-input-conformance.md`).

---

## 1. Root Cause Analysis

Prior Apple conformance runs (`02-validation-error.png`, SHA-256 `69ae23cbcbaa892fa13e402c6bae7ffff458edf12ef920c799c37ff931f2c0d3`, preserved intact under `/home/ubuntu/.cache/lakeport/tasks/apple-conformance-20261122/evidence/`) and the independent `iPhone 17` re-verification showed the red `"Name cannot be bad"` validation message crossing the top border of the subsequent `"Enter passcode"` input.

Tracing `packages/lakeport-desktop/linux/layout_native.c` revealed **four coupled defects**, proving that removing the `n->record != NULL` guard alone would have been wrong:

1. **Styled-input skip in `measure_input_error` (formerly line 8813)**:
   - `if (n->record != NULL) return 0.0f;` unconditionally returned `0.0f` for every CSS-styled `<input>` / `<textarea>`, so `n->error_height` stayed `0.0f` and zero vertical flow space was reserved below styled fields.
2. **Control-box shrinkage in `layout_at` (formerly line 8886)**:
   - When an explicit CSS `height` (e.g. `height: 36px; box-sizing: border-box`) was specified, `layout_at` resolved `h = 36` and then computed `box_h = h - err_h`. Simply removing the `n->record != NULL` guard would have shrunk a `36px` explicit-height input box down to `~15px` (`36 - 21`), crushing the input control instead of preserving its CSS-intended control geometry and expanding flow height below it!
3. **Container & sizing shortcuts omitting `err_h`**:
   - Multiple block/inline/flex/grid/ruby sizing paths (`layout_inline_run_vertical`, `layout_block_vertical`, `flex_base_size`, `flex_min_main`, `layout_flex_ex`, `collect_subgrid_row_contribs`, `layout_grid_vertical`, `layout_grid_ex`, `ruby_measure_node_v`) short-circuited on explicit CSS `height` / `flex-basis` / `max-height` without adding `measure_input_error(...)`, which would clamp or clip the error row in flex columns, flex rows, CSS Grid auto rows, and inline-block line boxes.
4. **Hit-test target included the error band (`hit_node_rec`)**:
   - `hit_node_rec` tested `ly <= n->height` (the entire control + error band), meaning taps/clicks on the red validation message text hit-tested as the `<input>` itself rather than passing through to the parent container.

---

## 2. Semantic Repair Summary

### A. Canonical Shared-C Layout Engine (`packages/lakeport-desktop/linux/layout_native.c`)

- **`has_input_error` & `measure_input_error`**:
  - Added `has_input_error(const LpLayoutNode *n)` (`n && n->kind == LP_LN_INPUT && n->error_text && *n->error_text && !lp_layout_is_file_input(n)`).
  - Removed the `n->record != NULL` skip so both styled and unstyled `<input>` / `<textarea>` nodes (including `readonly`, `type="password"`, and multiline `<textarea>`, while excluding `<input type="file">`) measure their wrapped error message using `0.8125x` font size, `1.3` unitless line-height, bounded wrap width `w`, and `+ 4.0f` vertical spacing (`3px` top gap + `1px` bottom slack), with finite-metric fallback.
- **Control-box vs. parent-forced-slot separation (`layout_at`)**:
  - When `isnan(forced_h)` (normal flow, explicit CSS `height` / `min-height` / `max-height`, `box-sizing: content-box` or `border-box`, auto-sized single-line/multiline): CSS height constraints target the **input control box `fh`**, preserving exact CSS-intended control geometry (`paint_facts.box_height = fh`, border-radius clamped to `min(w, fh)/2`), and total node flow height becomes `total = fh + err_h` with `n->error_height = err_h`.
  - When `!isnan(forced_h)` (parent-imposed stretched slot, e.g., fixed-height flex-row `align-items: stretch` or fixed-track CSS Grid stretch): total node height respects the parent slot `forced_h`, reserving `err_h` below the control box without collapsing `fh` below `pad_v + b_v + gb`.
- **Flex, Grid, Block, Inline & Ruby sizing parity**:
  - Updated `layout_inline_run_vertical`, `layout_block_vertical`, `flex_base_size`, `flex_min_main`, `layout_flex_ex` (column `max_m`, row `cross[i]`, row `LP_ALIGN_STRETCH`), `collect_subgrid_row_contribs`, `layout_grid_vertical`, `layout_grid_ex` (auto rows and `stretch_h`), and `ruby_measure_node_v` so explicit-height/flex-basis/max-height inputs reserve `err_h` without double-counting or shrinking the control box.
  - Scroll containers automatically expand `scroll_height` by `err_h` when errors appear and snap back when errors clear.
- **Hit-testing (`hit_node_rec`)**:
  - Computed `hit_h = (n->kind == LP_LN_INPUT && n->error_height > 0.0f) ? fmaxf(0.0f, n->height - n->error_height) : n->height` and used `hit_h` for `inside`, `clip_path`, and `clipped_y` so clicks inside `[0, box_h]` target the input while clicks over the error row pass through to the parent container.

### B. Minimal Owned Consumer & Test Adaptations

| File | Change |
|---|---|
| `packages/lakeport-desktop/linux/host/host_svg_img_paint.inc` | Aligned Linux GTK error paint `font_weight` to `400` (matching `measure_input_error`), bounded error text paint height to `fmaxf(0.0f, n->error_height - 3.0f)` at `y = box_h + 3.0f`, and removed erroneous double `- 4.0f` subtraction in `lp_cairo_paint_text_mask_rec`. |
| `packages/lakeport-ios/Sources/LakeportIOS/Session/NativeSceneDescriptors.swift` | Extracted `NativeHybridSceneSnapshot.computeErrorFrame(...)` placing `errorFrame` strictly inside the C-reserved band `[ty + boxH + topGap, ty + totalH]` (`topGap = min(3, max(0, reservedH - 1))`, `labelH = max(1, reservedH - topGap)`), retaining safe fallback if `errorHeight == 0`. |
| `packages/lakeport-ios/Sources/LakeportIOS/Session/NativeBitmapSurface.swift` | Synced UIKit `UILabel` validation-error font dynamically to `0.8125x` input font size and enabled `.byWordWrapping` for wrapped multi-line errors. |
| `packages/lakeport-ios/Sources/LakeportIOS/Session/NativeAppKitSurface.swift` | Enabled multiline word wrapping (`maximumNumberOfLines = 0`, `.byWordWrapping`), dynamic `0.8125x` font sync, and `host.ignoresHitTest = true` on AppKit error-label clip hosts. |
| `packages/lakeport-ios/Sources/LakeportIOS/Session/NativeHybridOverlayHost.swift` | Added `var ignoresHitTest: Bool = false` checked in `LakeportNSClipHostView.hitTest(_:)` so non-interactive error overlays pass pointer hit-testing through to underlying views. |
| `packages/lakeport-ios/Tests/Standalone/AppleAppKitHybridConformanceMain.swift` | Added 7 compiled-Lean AppKit assertions verifying Display name `~36pt` box height before/during/after error, Passcode downward flow shift (`>= 14pt`), strict error-label clearance between Display name and Passcode, hit-test pass-through over the error label, Passcode hit-test at shifted Y, and exact snap-back on clear. |
| `packages/lakeport-ios/Tests/Standalone/AppleHybridUnitRegressionMain.swift` | Added 6 unit checks verifying `computeErrorFrame` (empty, single-line, multi-line wrapped, `errorHeight == 0` fallback) and `LakeportNSClipHostView.ignoresHitTest` pass-through. |
| `packages/lakeport-desktop/linux/tests/input_error_layout_test.c` & `run_input_error_layout_tests.sh` | New deterministic, callback-measurer-backed C regression suite (71 TAP checks across 7 test suites, zero GTK/Pango dependency, portable Linux/macOS, runs plain + ASan/UBSan with `-Wall -Wextra -Werror`). |

---

## 3. Coordination Notes for Unowned Consumers (Audited Read-Only — NOT Edited)

Per workspace ownership rules, **no files under `packages/lakeport-desktop/windows/` or `packages/lakeport-android/` were modified**. Read-only audit of both consumers against the repaired canonical `layout_native.c` contract:

### Windows Direct2D (`packages/lakeport-desktop/windows/`)
- **Already compatible with flow/box geometry**: `render_d2d.cpp:3815-3816, 4206`, `host/host_native_inputs.inc:639, 689`, and `host/host_events.inc:809` already compute `box_h = (n->error_height > 0.0f) ? fmaxf_(0.0f, n->height - n->error_height) : n->height`.
- **Suggested minimal follow-up for Windows owner**:
  1. `packages/lakeport-desktop/windows/render_d2d.cpp:5094`: change `es->font_weight = 500;` to `400` so DirectWrite error glyph metrics match `measure_input_error` (default weight `400`).
  2. `packages/lakeport-desktop/windows/render_d2d.cpp:5099`: pass `fmaxf_(0.0f, n->error_height - 3.0f)` instead of `n->error_height` as the paint height at `y = box_h + 3.0f` so multi-line errors cannot extend 3px past the node's reserved bottom edge.

### Android (`packages/lakeport-android/`)
- **Already compatible with flow/box/a11y**: `LakeportAndroidRenderer.java:1310-1318` (`InputBox` lays out `v.edit` in `[0, h - e]` and `v.error` in `[h - e, h]` via `px(v.el.error_height)`), `1767` (`ACCESSIBILITY_LIVE_REGION_POLITE`), `1910` (text + `VISIBLE`/`GONE` toggle), and `2505` (`0xffdc2626`, `font_css_px * density * 0.8125f`, `includeFontPadding(false)`).
- **Suggested optional alignment for Android owner**: `LakeportAndroidRenderer.java:2505` uses top padding `px(2)` (shared C reserves `4px` slack; Linux/Apple/Windows use `3px` top gap) and relies on default `TextView` line spacing rather than explicitly setting `1.3x` line-height for multi-line wrapped errors.

---

## 4. Proof Subject vs. Empirical Verification Boundary

- **Unchanged Lean Sources & Proofs**: `packages/lakeport-ios/Tests/Standalone/AppleHybridConformanceApp/src/App.lp` (`0b8c9b5d3ccf73c30c42bcccf09ec6eea249c6263042847269b11b0e73f1a653`) and `src/app.css` (`2cab776d0226193d7214cb13e7e24101c7460d602ff367971044cab888cf927e`) were **not modified**. The 7 Lean 4.35.0 state-transition proofs over `App.applyEvent` / `App.applyEdit` audited in `docs/implementation/apple-hybrid-input-conformance.md` remain unchanged.
- **Trusted Boundary**: **Lean does NOT prove C layout (`layout_native.c`), text shaping, Swift/GTK/Windows/Android painting, hit-testing, or OS behavior.** Every verification receipt below is strictly empirical.

---

## 5. Executable Verification Receipts & Artifact SHA-256 Bindings

### A. Fresh Source SHA-256 Bindings

| File | SHA-256 |
|---|---|
| `packages/lakeport-desktop/linux/layout_native.c` | `95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37` |
| `packages/lakeport-desktop/linux/host/host_svg_img_paint.inc` | `ffaa2811e9eb68c7316a6d977a867d256abdac2eb5a266973ecbae43f43ef54b` |
| `packages/lakeport-desktop/linux/tests/input_error_layout_test.c` | `6e2215253aef2e65c1e2579df4b3de880f2de551b9ca2bfecaf07fc2ba4690bc` |
| `packages/lakeport-desktop/linux/tests/run_input_error_layout_tests.sh` | `261a87ce1bdbe884becb445b2f3d22141a06a431e41f633330bb36ba696d83a2` |
| `packages/lakeport-ios/Sources/CLakeportLP2/shared/layout_native.c` (1-line wrapper) | `7e3b95f13110d0e4ea10c59977a9893d02c6aeebcaacfc935d46316548f2f7d0` |
| `packages/lakeport-ios/Sources/LakeportIOS/Session/NativeSceneDescriptors.swift` | `949d82235209d1d0203b042f1065d19e7bab4bfef793848f5cc08d5cb9e2752f` |
| `packages/lakeport-ios/Sources/LakeportIOS/Session/NativeBitmapSurface.swift` | `2779958640168558393c97f0a3414ed2b1273a016a237a6a6b68587832468021` |
| `packages/lakeport-ios/Sources/LakeportIOS/Session/NativeAppKitSurface.swift` | `78cf5ff19314703b3ff7d281301eff8f3b90963429229dc34e704aa3809e2ba3` |
| `packages/lakeport-ios/Sources/LakeportIOS/Session/NativeHybridOverlayHost.swift` | `3413c5be40cdcf3720a8ab4b8fa0e527983275e1a3dac80385495e97979c423f` |
| `packages/lakeport-ios/Tests/Standalone/AppleAppKitHybridConformanceMain.swift` | `269b2792ea31fe8183b654f98dc97b59214eeeb0e61fdb6db5a9ab8d2a2366af` |
| `packages/lakeport-ios/Tests/Standalone/AppleHybridUnitRegressionMain.swift` | `3d8d5dbf8ec47628f4239f926e3c22bbd63ff825d1eaa0fc15f55ce35efbd23c` |

### B. Executed Checks (All Passed)

| Suite / Gate | Environment & Flags | Result |
|---|---|---|
| Deterministic C input-error regression (`run_input_error_layout_tests.sh`) | Linux `gcc` `-std=c11 -O1 -g -Wall -Wextra -Werror` (plain + `-fsanitize=address,undefined -fno-omit-frame-pointer`) | **71/71 PASS plain** + **71/71 PASS ASan/UBSan** (0 leaks, 0 warnings); covers styled flex-col explicit-height `36px` + clear/snap-back + border-radius clamping + hit-test pass-through, `content-box`/`min-height`/`max-height`, 3-line wrapped error & `24px` font scaling, unstyled (`n->record == NULL`), flex-basis/flex-row/flex-stretch/grid-auto/grid-stretch/inline-block, `readonly`/`password`/multiline/`file`, and `overflow-y: auto` scroll-extent expansion + clip hit-testing |
| Existing Linux layout + GTK4 production compile (`run_layout_native_tests.sh`) | Linux `gcc` `-std=c11 -O2 -Wall -Wextra -Werror` (every `packages/lakeport-desktop/linux/*.c` including GTK4 host `host_svg_img_paint.inc`) | **207/207 PASS** (0 regressions, 0 warnings) |
| Deterministic C input-error regression on macOS (`run_input_error_layout_tests.sh`) | `macos-vm` (`macOS 26.7.2`, `x86_64`) `clang` plain + ASan/UBSan | **71/71 PASS plain** + **71/71 PASS ASan/UBSan** |
| Apple SwiftPM build & Unit Regression (`run_apple_hybrid_conformance.sh --unit-only --jobs 2`) | `macos-vm` Swift `6.3.3` (`-swift-version 6 -strict-concurrency=complete -warnings-as-errors`, `CLakeportLP2` `-std=c11 -Wall -Wextra -Werror`), fresh 118-file manifest `523237d41e4f147f47171cb9ad4153d95e11d30b00501097c95185da0b1d78f3`, binary `98d2bddfb473e7a2d7f21943a59c402e0085f18a468c713885c5bc871b45cb8c` | **74/74 PASS** (`ALL_UNIT_REGRESSION_CHECKS_PASSED`, 68 prior + 6 new validation-error `computeErrorFrame` & `LakeportNSClipHostView` hit-test checks) |
| AppKit conformance harness Swift 6 typecheck | `macos-vm` `swiftc -typecheck -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors` against fresh `LakeportIOS.swiftmodule` | **PASS** (`APPKIT_CONFORMANCE_TYPECHECK_OK`) |
| iOS 26.5 Simulator C + Swift 6 build/typecheck | `macos-vm` `x86_64-apple-ios17.0-simulator` (`iPhoneSimulator26.5.sdk`): `clang -std=c11 -D_DARWIN_C_SOURCE=1 -Wall -Wextra -Werror` on `CLakeportLP2/shared/layout_native.c` + `swiftc -typecheck -swift-version 6 -strict-concurrency=complete -warnings-as-errors` on all 21 `LakeportIOS` Swift files | **PASS** (`IOS_SIM_C_COMPILE_OK`, `IOS_SIMULATOR_TYPECHECK_OK`) |

### C. Reused Apple Artifact Audit & Exact Blocker for Live Compiled-Lean Conformance

Checked read-only before attempting compiled-Lean macOS/iOS rebuild:
- **Present & SHA-verified**:
  - `fw-macos.a`: `/Users/russell/lakeport-tasks/apple-conformance-20261122/build-macos/fw-macos.a` (`ab0776d91d2f60112bc3074b068a1d85163eaec8562d5a77e7bc46b73e07a975` — MATCH)
  - `fw-ios.a`: `/Users/russell/lakeport-tasks/apple-conformance-20261122/build-ios/fw-ios.a` (`e13589869d9a0dfb7824982c5d299cd1a4529050893201957174766362e1099d` — MATCH)
  - `bundle.lpcss` + `fonts/` + `Info.plist` + `lakeport-app.json`: `/Users/russell/lakeport-tasks/apple-conformance-20261122/build-ios/app/AppleHybridConformance.app/` (`bundle.lpcss` = `b33303873fb196ae93b8f9ff0eb71db2cedda9b55a624a4344bb2a45706bf415` — MATCH)
  - `LakeportAppRoot.c`: `/home/ubuntu/.cache/lakeport/tasks/css-canvas-integration-v1/app-c/LakeportAppRoot.c` (`6603f074311528781c6720121a174a37f8c97781b7cce2a8332fffff525e2ae3` — MATCH)
  - Pre-repair baseline overlap screenshot: `/home/ubuntu/.cache/lakeport/tasks/apple-conformance-20261122/evidence/02-validation-error.png` (`69ae23cbcbaa892fa13e402c6bae7ffff458edf12ef920c799c37ff931f2c0d3` — preserved intact)
- **Absent (`BLOCKER`)**:
  - Generated `App.c` (`1247bc3d009a182a26c1ebde23d05d597618f91674c486dea496689d3aca167e`, `305,804 B`) was deleted on both Linux (`apple-conformance-20261122/app-src` cleaned `21:06 UTC`) and `macos-vm` (`apple-conformance-20261122/stage` cleaned `21:06 UTC`, `apple-review-20261122` cleaned `22:02 UTC`) prior to this task.
  - Because this bounded task explicitly forbids running local Lean/CLI (`no local Lean/emcc/CLI/browser`) and forbids synthesizing a fake `App.c`, the compiled-Lean `AppleAppKitHybridConformance` (58-check live execution) and fresh `iPhone 17` iOS 26.5 Simulator visual screenshot re-capture remain **UNRUN** until the parent/CLI lane supplies `App.c`.

**Exact 2-step parent closeout once `App.c` is re-emitted** (from `packages/lakeport-ios/Tests/Standalone/AppleHybridConformanceApp` via `lakeport prepare-native --target ios`):
1. On `macos-vm`, run:
   ```bash
   bash packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh \
     --out ~/lakeport-tasks/shared-input-error-verify \
     --jobs 2 --ios-app \
     --app-c <path-to-App.c> --expect-app-c-sha256 1247bc3d009a182a26c1ebde23d05d597618f91674c486dea496689d3aca167e \
     --root-c <path-to-LakeportAppRoot.c> --expect-root-c-sha256 6603f074311528781c6720121a174a37f8c97781b7cce2a8332fffff525e2ae3 \
     --fw-archive ~/lakeport-tasks/apple-conformance-20261122/build-macos/fw-macos.a \
     --lean-runtime ~/lakeport-macos-runtime/x86_64 \
     --lpcss ~/lakeport-tasks/apple-conformance-20261122/build-ios/app/AppleHybridConformance.app/bundle.lpcss \
     --expect-lpcss-sha256 b33303873fb196ae93b8f9ff0eb71db2cedda9b55a624a4344bb2a45706bf415 \
     --ios-fw-archive ~/lakeport-tasks/apple-conformance-20261122/build-ios/fw-ios.a \
     --ios-lean-runtime ~/lakeport-ios-runtime/x86_64 \
     --ios-info-plist ~/lakeport-tasks/apple-conformance-20261122/build-ios/app/AppleHybridConformance.app/Info.plist \
     --ios-app-json ~/lakeport-tasks/apple-conformance-20261122/build-ios/app/AppleHybridConformance.app/lakeport-app.json
   ```
2. Install the freshly built `AppleHybridConformance.app` onto `iPhone 17` (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`), open via T3 `device_open`, type `"bad"` in `"Display name"`, visually verify red `"Name cannot be bad"` clears `"Enter passcode"` with zero border intersection via `device_screenshot`, clear to `"Alice"` and verify snap-back, then `device_close`.

---

## 6. Resource Telemetry & Cleanup

- **Local Linux host**:
  - Pre-launch memory/cgroup floor (`MemAvailable >= 16 GiB` AND ancestor cgroup `app-t3code-agents.slice` headroom `>= 16 GiB`) verified before every local C compile (`MemAvailable = 41.3–42.6 GiB`, `cgroup_headroom = 26.8 GiB` at both local compile launches; no local compiles launched after headroom dipped to `13.62 GiB` at `22:50 UTC`).
  - Max 1 local C compiler/test process at once; zero local Lean/emcc/CLI/browser invocations; zero `/dev/shm` scratch; `oom_kill = 11` unchanged throughout (0 new OOMs); disk free `49–51 GiB`.
- **Remote `macos-vm`**:
  - `memory_pressure` system-wide free percentage `68%` before and after; disk free `63 GiB`; compiler concurrency capped at `--jobs 2`; remote workspace `/Users/russell/lakeport-tasks/shared-input-error-layout-20261122` removed after recording receipts.
- **iOS Simulators**: Neither `iPhone 17e` (`9DB68F25-E924-4093-8BEE-B20493AA16A3`) nor `iPhone 17` (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`) was disturbed.
