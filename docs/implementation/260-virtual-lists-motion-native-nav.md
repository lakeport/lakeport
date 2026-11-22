# Doc 260 — Virtualized Lists, 120Hz UI-Thread Motion & Native Navigation/Chrome

## 1. Summary & Modular Ownership

This implementation closes the three largest mobile and desktop interaction-feel gaps in Lakeport without modifying any sibling-owned core files (`lpcss_native.c`, `layout_native.c`, `CssParser.lean`, `LpCss.lean`, `Element.lean`, `LpTsx.lean`, `Router.lean`, `NativeBitmapSurface.swift`):

| Pillar | New Packages / Modules |
| --- | --- |
| **1. Virtualized Lists & Grids** | `packages/lakeport-virtual/src/LakeportVirtual/Fenwick.lean`, `packages/lakeport-virtual/src/LakeportVirtual/VirtualList.lean`, `packages/lakeport-web/src/virtual.js` |
| **2. 120Hz UI-Thread Gesture & Spring Engine** | `packages/lakeport-native-motion/include/lp_gesture_spring.h`, `packages/lakeport-native-motion/src/lp_gesture_spring.c`, `packages/lakeport-native-motion/adapters/{linux,apple,android,windows}/`, `packages/lakeport-virtual/src/LakeportVirtual/Motion.lean`, `packages/lakeport-web/src/motion.js` |
| **3. Native Navigation & System Chrome** | `packages/lakeport-virtual/src/LakeportVirtual/Navigation.lean`, `packages/lakeport-virtual/src/LakeportVirtual/Chrome.lean` |
| **Auto-Linked Plugin Bundle** | `packages/lakeport-virtual/lakefile.toml` (`[lakeport.plugin] id = "dev.lakeport.motion"`), `packages/lakeport-virtual/native/{web,linux}/` |
| **Showcase & Verification** | `examples/motion-virt-showcase/`, `packages/lakeport-virtual/tests/Tests.lean`, `packages/lakeport-native-motion/tests/test_lp_gesture_spring.c`, `packages/lakeport-web/tests/motion_virtual_test.mjs` |

---

## 2. Pillar 1 — Virtualized Lists & Grids (`LakeportVirtual`)

### Data Structures & Complexity
- **`FenwickTree` (`LakeportVirtual/Fenwick.lean`)**: 1-indexed Binary Indexed Tree built with total, kernel-reducible fuel-bounded tail recursion and `Array.setIfInBounds` (no `while` loops or `set!`, enabling direct `decide` and kernel verification).
  - `ofHeights : Array Nat → FenwickTree` — $O(N \log N)$ construction.
  - `update : FenwickTree → Nat → Nat → FenwickTree` — $O(\log N)$ measured-height delta update.
  - `prefixSum` / `offsetOf` — $O(\log N)$ offset query.
  - `indexAtOffset` — $O(\log N)$ Fenwick binary lifting lower-bound search (no binary search × prefixSum $O(\log^2 N)$ overhead).
  - `prepend` / `append` — preserves exact total height and computes exact prepended pixel delta for chat-feed scroll anchoring.
- **`VirtualListState` (`LakeportVirtual/VirtualList.lean`)**:
  - Supports both **fixed-extent** ($O(1)$ math) and **variable/measured-height** ($O(\log N)$ Fenwick tree) modes, plus `.vertical` and `.horizontal` orientations.
  - Configurable `overscan`, **sticky section headers** (`computeStickyHeader`) with smooth next-header push-off (`pushOffPx`), deduplicated **`onEndReached`** infinite-scroll trigger (`checkEndReached`), and **scroll-position anchoring on prepend** (`prependItems` increments `anchorEpoch` and adjusts `scrollOffsetPx` by the exact prepended extent, mirrored on the web host by `VirtualViewportController` via `data-lp-anchor-epoch` / `data-lp-anchor-delta`).
  - **`VirtualGridConfig` / `computeVirtualGridRange` / `renderVirtualGrid`**: Multi-column windowed grid emitting leading + trailing spacers and only mounting items within `[startRow * columns, min(itemCount, endRow * columns))`.
  - Only visible + overscan items are materialized into the Lakeport `StyledView` / ABI5 VDOM tree; offscreen rows never exist in the VDOM or DOM.

---

## 3. Pillar 2 — 120Hz UI-Thread Gesture-Driven Motion (`lp_gesture_spring` + `LakeportVirtual.Motion`)

### Architecture (Zero Per-Frame Lean Round-Trips)
All continuous pointer tracking, RK4 damped harmonic spring integration, cubic-bezier timing curves, decay physics, piecewise-linear interpolation, rubber-band clamping, and visual transform/opacity/clip updates execute directly in the host UI-thread loop at display refresh rate (60/120Hz). Lean is notified **only on discrete transitions** (`gestureStart`, `gestureEnd`, `snapThresholdCrossed`, `sheetDismissed`, `edgeBackCommitted`, `edgeBackCancelled`, `animationSettled`, `longPressTriggered`).

### C11 Core Engine (`packages/lakeport-native-motion/`)
- **Fixed-timestep RK4 Spring Solver** (`LP_SPRING_SUBSTEP_SEC = 0.002` / 500 Hz internal substeps, `dt` clamped to 50 ms) supporting arbitrary `(stiffness, damping, mass, velocity, rest_disp, rest_vel)` with instantaneous snap when `reduced_motion = true`.
- **Timing & Decay**: Built-in `linear`, `easeIn`, `easeOut`, `easeInOut`, and general cubic-bezier solver (Newton-Raphson with bisection fallback), plus exponential velocity decay (`withDecay`) and rubber-band over-scroll resistance.
- **Declarative Visual Bindings**: Up to 32 `LpSharedValue` tracks and 64 `LpVisualBinding` mappings per engine driving `translateX`, `translateY`, `scaleX`, `scaleY`, `rotationDeg`, `opacity`, and `clipInsets` directly on host views/layers.
- **Multi-Gesture Recognizer**: Pan, swipe, pinch, rotation, long-press, drag-to-dismiss, and edge swipe-back, with sliding-window velocity estimation and velocity-projected detent snapping (`lp_motion_nearest_detent`).

### Platform Frame-Clock Adapters
- **Web (`packages/lakeport-web/src/motion.js` + auto-linked `motion-plugin.mjs`)**: `requestAnimationFrame` driver applying GPU-composited `transform: translate3d(...) scale(...) rotate(...)` and `opacity` on `dev.lakeport.motion.surface` native views, plus `matchMedia('(prefers-reduced-motion: reduce)')` and `prefers-color-scheme` listeners.
- **Linux GTK4 (`packages/lakeport-native-motion/adapters/linux/lp_motion_gtk.c` & auto-linked `packages/lakeport-virtual/native/linux/lp_gesture_spring_plugin.c`)**: `gtk_widget_add_tick_callback` (driven by `GdkFrameClock`), `GtkGestureDrag`, `GtkGestureLongPress`, CSS/transform updates, and GTK `GMenu` / `gtk-enable-animations` reduced-motion integration.
- **Apple iOS / macOS (`packages/lakeport-native-motion/adapters/apple/LpMotionApple.swift`)**: `CADisplayLink` with `CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)` for ProMotion, `UIScreenEdgePanGestureRecognizer`, `UIView.safeAreaInsets`, `CALayer` transforms, and macOS `NSMenu` / `NSWindow` titlebar chrome.
- **Android (`packages/lakeport-native-motion/adapters/android/LpMotionAndroid.java`)**: `Choreographer.FrameCallback`, `OnBackPressedCallback` predictive-back permille (`0..1000`), `WindowInsetsCompat` safe-area insets, and JNI entry points.
- **Windows (`packages/lakeport-native-motion/adapters/windows/lp_motion_win32.cpp`)**: DirectComposition / `DwmSetWindowAttribute` dark titlebar, `HMENU` native menu bar, and `SPI_GETCLIENTAREAANIMATION` reduced-motion query.

---

## 4. Pillar 3 — Native Navigation Patterns & System Chrome

Built cleanly on top of `LakeportRouter.State` (`packages/lakeport-router`) without editing `Router.lean`:
- **`InteractiveStackState` (`LakeportVirtual/Navigation.lean`)**: Supports both `.iosEdgeSwipe` (left-edge interactive drag with parallax) and `.androidPredictiveBack` (scale + corner radius + horizontal shift driven by back-gesture permille `0..1000`), with deterministic commit/cancel semantics.
- **`BottomSheetState`**: Multi-detent modal/bottom sheet (`Full`, `Half`, `Peek`), velocity-projected detent snapping, dismiss threshold, backdrop opacity interpolation, and non-dismissible sheet lock.
- **`TabSpec` / `renderNativeTabBar` & `SplitViewState` / `renderSplitView`**: Native-feeling tab bar with badges and adaptive master-detail split view that automatically collapses to single-column below `breakpointPx` (default `840px`).
- **`ChromeState` (`LakeportVirtual/Chrome.lean`)**:
  - `StatusBarConfig` (`lightContent` / `darkContent` / `auto`, hidden, translucent).
  - `SafeAreaInsets` propagating `env(safe-area-inset-top/bottom/left/right)` CSS custom properties (`--lp-safe-top`, etc.) alongside Lean `useSafeAreaInsets`.
  - `WindowTitlebarConfig` (transparent/inset/hidden macOS/Windows/Linux titlebars).
  - `NativeMenuBar` declarative menu tree (`encodeCompact` wire format for macOS `NSMenu`, Linux `GMenu`, Windows `HMENU`).
  - `SystemPreferences` hooks (`useSystemTheme`, `useReducedMotion`, `withSystemChrome`).

---

## 5. Integration Hooks for Sibling Threads

- **CSS M8f (`lpcss_native.c` / `LpCss.lean`)**: `withSystemChrome` sets `--lp-safe-top`, `--lp-safe-bottom`, `--lp-safe-left`, `--lp-safe-right` inline custom properties and `data-lp-theme` / `data-lp-reduced-motion` attributes so stylesheets can reference `var(--lp-safe-top, env(safe-area-inset-top, 0px))` seamlessly.
- **Elements & A11y (`Element.lean` / `LpTsx.lean`)**: `renderVirtualList`, `renderVirtualGrid`, `motionSurface`, `renderNativeTabBar`, `renderSplitView`, and `withSystemChrome` compose standard `LakeportStyle.StyledView` trees (`element`, `keyed`, `nativeView`) without requiring custom element tags or AST modifications.
- **Native Controls (`NativeBitmapSurface.swift`)**: Motion surfaces register under plugin ID `dev.lakeport.motion` and native view type `dev.lakeport.motion.surface` via the existing `LakeportPlugin` / `LakeportNativeViewRegistry` hook; host bitmap or native control surfaces can be mounted inside a motion surface container with zero coupling.

---

## 6. Verification Receipts (Honest Status Matrix)

### Proved (Lean 4.35.0 Kernel-Verified, 0 `sorryAx`, standard axioms only)
Executed against `packages/lakeport-virtual/tests/Tests.lean` (`LEAN_ALL_VERIFIED_OK`, all 21 `#print axioms` clean — only `propext`, `Classical.choice`, `Quot.sound`):
- `FenwickTree`: `specPrefixSum_le_total`, `specPrefixSum_mono`, `specPrefixSum_prepend`, `lowbit_pos_of_pos`, `prepend_delta_eq_spec`, `spacer_conservation_of_mono`.
- `VirtualList` & `VirtualGrid`: `computeFixedRange_bounds`, `computeFixedRange_conservation`, `computeFixedRange_mounted_bounded`, `computeVariableRange_bounds`, `computeVariableRange_conservation`, `prependItems_fixed_preserves_anchor`, `computeVirtualGridRange_bounds`, `computeVirtualGridRange_conservation`.
- `Motion`: `resolveForReducedMotion_immediate`, `evalLinearInterp_clamp_lo`, `evalLinearInterp_clamp_hi`.
- `Navigation`: `commitSwipeBack_decreases`, `cancelSwipeBack_preserves_router`, `updateBackProgress_le_1000`, `snapTo_detent_in_bounds`, `dismiss_closes_sheet`, `nonDismissible_finishDrag_stays_open`, `compact_never_split`.
- Kernel `decide` regression checks for 10,000-row fixed/variable Fenwick windowing, sticky header push-off, prepend anchoring, `onEndReached` deduplication, interpolation, stack/sheet/split-view transitions, and compact menu encoding.

### Empirically Executed & Passed
1. **C11 120Hz Motion Engine (`gcc -std=c11 -O2 -Wall -Wextra -Werror -fsanitize=address,undefined`)**:
   - `packages/lakeport-native-motion/tests/test_lp_gesture_spring.c`: **6/6 suites passed** (RK4 spring convergence & reduced-motion instant settle, cubic-bezier timing, interpolation clamp/extend, multi-gesture pan/swipe/detent/edge-back discrete event emission, safe-area/status-bar chrome).
   - **120Hz Benchmark**: 32 active RK4 springs × 10,000 frames = `39.80 ms` total, **`3.980 µs/frame`** (0.048% of the `8333 µs` 120Hz frame budget).
2. **GTK4 Linux Adapter Standalone Compile Check**:
   - `packages/lakeport-native-motion/adapters/linux/lp_motion_gtk.c` compiled cleanly under `-std=c11 -Wall -Wextra -Werror` against GTK 4.14.5 headers and `packages/lakeport-desktop/linux/lakeport_plugin.h`.
3. **Web Runtime Adapter Unit Tests (Node v22)**:
   - `packages/lakeport-web/tests/motion_virtual_test.mjs`: **7/7 suites passed** (RK4 spring convergence, reduced-motion snap, interpolation clamp/extend, gesture drag + detent snap discrete callbacks, `VirtualViewportController` prepend scroll-anchor preservation & measurement batching, `readWebSystemChrome`).
4. **Showcase App (`examples/motion-virt-showcase/`) Full Multi-Target Build & Runtime Verification**:
   - `lakeport check examples/motion-virt-showcase`: **OK** (17 modules, 0 errors; run with an isolated shadow `LAKEPORT_REPO` directory so the sibling thread's uncommitted edits to `LakeportStyle/StyledView.lean` and `LakeportRouter/UI.lp` did not trigger prebuilt-closure shadowing).
   - `lakeport build web examples/motion-virt-showcase --spa`: **OK** → `examples/motion-virt-showcase/dist/web` (`app_lp2.wasm` 2,785,929 bytes / 461,337 bytes gzip; auto-linked plugin `/plugins/0_dev_lakeport_motion/motion-plugin.mjs` wired in `index.html`).
   - **Compiled-Wasm Node E2E Verification** (`app_lp2.wasm` via `runtime-abi.mjs` + `wire2.mjs` + `CanonicalMirror`): **7/7 E2E suites passed**:
     - Initial 10,000-row fixed `VirtualList`: **12 mounted rows** (149 total ABI5 nodes, `initMs = 35.46 ms`), offscreen `#5000` unmounted.
     - `Jump #5,000`: **16 mounted rows**, `Section #5000` mounted, `Item #0` unmounted (`dispatchMs = 18.97 ms`).
     - `Prepend 50 Chat Items (Anchor)`: count `10050`, anchor epoch `#1 (+2800px)`.
     - `Fenwick Variable Heights`: **10 mounted rows** (139 total ABI5 nodes).
     - `10,000-Item 3-Col Grid`: **18 mounted grid cells** (177 total ABI5 nodes).
     - `120Hz Motion & Gestures`: `dev.lakeport.motion.surface` ABI5 `nativeView` mounted with full spring/gesture/detent properties; reduced-motion toggle switched transitions to `Immediate (Reduced Motion)`.
     - `Native Nav & Chrome`: stack push (`depth=2`), edge swipe-back commit (`depth=1`), bottom sheet `Half (240px)` detent, and iOS Dynamic Island safe-area insets (`T:59 B:34`) verified.
   - `lakeport build linux examples/motion-virt-showcase`: **OK** → `examples/motion-virt-showcase/dist/linux/motion-virt-showcase` (15 MB native x86_64 ELF binary linked against `libgtk-4.so.1`, `libcairo.so.2`, `libpango-1.0.so.0`, `libm.so.6`, containing auto-linked `lakeport_autolink_register_plugins`, `lp_motion_linux_plugin_init`, `lp_motion_tick`, `lp_motion_eval_visual`, and compiled `LakeportVirtual.*` symbols).

### Trusted (Not Formally Proved)
- Browser DOM layout/painting of CSS `transform: translate3d(...)`, `ResizeObserver`, and `MutationObserver` ordering.
- GTK4 `GdkFrameClock` tick scheduling and `GtkGestureDrag` pointer event delivery on a live Wayland/X11 compositor.
- ABI5 Wire2 serialization/deserialization layer (`runtime-abi.mjs`, `wire2.mjs`, `canonical_web_host.c`).

### Unverified / Unknown on This Host
- **Apple iOS / macOS (`LpMotionApple.swift`)**: Source-authored against UIKit/AppKit/QuartzCore (`CADisplayLink`, `UIScreenEdgePanGestureRecognizer`, `NSMenu`), **not compiled or executed** in Xcode / macOS during this run.
- **Android (`LpMotionAndroid.java`)**: Source-authored against `Choreographer`, `WindowInsetsCompat`, and predictive-back APIs, **not compiled** with `javac`/Android SDK or executed on an Android emulator during this run.
- **Windows (`lp_motion_win32.cpp`)**: Source-authored against Win32 `HMENU`, `DwmSetWindowAttribute`, and `SPI_GETCLIENTAREAANIMATION`, **not compiled** with MSVC/MinGW or executed on Windows during this run.
- **Interactive GUI visual inspection**: Neither the built Linux GTK4 binary (no interactive desktop display attached) nor a live browser paint frame of `dist/web/index.html` was visually rendered/captured in this run; verification covered compiled Wasm ABI5 DOM-projection state and native binary linking/symbols.

### Failed
- None among all executed Lean, C11, GTK4, Node/JS, and compiled-Wasm test suites.
- Note on shared root checkout: running `lakeport check` / `lakeport build` directly against the live `LAKEPORT_REPO` currently fails in `discover` because sibling thread edits to `packages/lakeport-style/LakeportStyle/StyledView.lean` and `packages/lakeport-router/src/LakeportRouter/UI.lp` diverge from the Nov 17 prebuilt closure receipt (`receipt.json`); once the closure is rebuilt after sibling threads land, `lakeport check/build` works directly without `LAKEPORT_REPO` isolation.
