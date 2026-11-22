# 144 — Comparative Benchmark Suite (`F08`) & Near-Native Optimization Plan

- **Date:** 2026-11-12
- **Authority:** [architecture.md](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md) (`M3`, `M5a/b`, `M9`, `M12`), [implementation-roadmap.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation-roadmap.md#L39) (`F08`, `S6`, `S7`), [08-decisions-and-counsel.md](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md#L20) (`D02`, `D07`, `D12`)
- **Status:** Prospective Benchmark & Optimization Specification — **Unrun** (`F08`, `G-F`, and `G-P` remain unpassed; zero cross-framework superiority claims are asserted prior to execution)
- **Existing Bounded Inputs:** [36-wasm-cost-baseline.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/36-wasm-cost-baseline.md) (Node/V8 `step1` counter baseline), [examples/workspace-board/REPORT.md](file:///home/ubuntu/.t3/projects/lakeport/examples/workspace-board/REPORT.md), [packages/lakeport-cli](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/README.md), [packages/lakeport-desktop](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-desktop/README.md), [packages/lakeport-android](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/README.md), [packages/lakeport-ios](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/README.md)

---

## 1. Purpose & Fair-Comparison Principle

Once Lakeport's six-target runtime, `M3` reactive memoization, and `M12` static/SSR pre-rendering gates stabilize, this suite produces reproducible, apples-to-apples measurements answering **"Here is our standard `lakeport` workflow (`lakeport check` / `lakeport dev` / `lakeport build <target>`), and here is how the resulting build and app stack up"** across three comparator cohorts:

1. **Web (Static Sites, Hybrid Islands/SSR, and SPAs):** Astro, React + Vite, Next.js (Static Export & App Router), Angular (esbuild + Zoneless Signals), plus a zero-framework vanilla HTML/CSS/JS control.
2. **Desktop (`linux`, `macos`, `windows`):** Tauri v2 (Rust + OS WebView), Electron (Chromium + Node), plus a thin native C/GTK4 or Swift/AppKit control.
3. **Mobile (`android`, `ios`):** Capacitor (OS WebView), React Native (New Architecture: Hermes AOT bytecode + JSI + Fabric), plus a thin native Kotlin/View or Swift/UIKit control.

Per `D12` ([08-decisions-and-counsel.md](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md#L20)), numerical pass/fail budgets are derived from measured distributions on pinned hardware rather than assumed ahead of time, and every benchmark run binds exact source hashes, compiler/SDK versions, optimization flags, and raw sample distributions (`p50`, `p95`, `p99`).

---

## 2. Matched Application Workloads

Comparing a static marketing page in Astro to a client-only Wasm SPA—or comparing syntax-only JS bundling to kernel proof checking without recording what was checked—conflates distinct architectures. Every comparator implements **three matched workloads** with identical CSS layouts, assets, accessibility semantics, and end-to-end Playwright / native UI test scripts:

| Workload | Description | Primary Comparators | Lakeport Compilation Mode |
| :--- | :--- | :--- | :--- |
| **`W1` — Static / Content Site** | Multi-page docs + marketing site (10 routes, typography, CSS Grid/Flex gallery, responsive dark/light theme, 0–1 interactive islands). | **Astro**, **Next.js (`output: 'export'`)**, **Vite MPA** | **`M12` Build-Time Native Pre-render (SSG):** Native compiled Lean executes `initModel → ViewPlan → HTML` at build time; ships static HTML + `bundle.css` with **0 B Wasm** on pure-static routes and streaming Wasm hydration only on interactive islands. |
| **`W2` — Flagship Interactive App (`workspace-board`)** | Kanban board with multi-column drag-and-drop, filtered search, detail drawer, validated forms, local KV persistence, routed deep links, and optimistic/reconciled HTTP effects. | **React + Vite**, **Next.js**, **Angular**, **Tauri**, **Electron**, **Capacitor**, **React Native** | **Standard Unified `.lp` + `.lean` + `.css` Workflow:** Compiled Lean `wasm32` (`dist/web`), NDK JNI + `android.widget.*` (`dist/android`), Swift/UIKit + `.a` (`dist/ios`), C11/GTK4 (`dist/linux`), Swift/AppKit (`dist/macos`), Win32/native (`dist/windows`). |
| **`W3` — Reactive & Layout Stress (`1k-grid`)** | 1,000-row keyed data table: create 1,000 rows, replace all, partial update every 10th row, swap 2 rows, select row, filter/sort, 60/120 Hz scroll & resize. | **React + Vite**, **Angular Signals**, **Tauri**, **Electron**, **React Native** | Exercises `lakeport-signals` + `lakeport-app-memo`, `Wire2` + `LPST` patch encoding, `ViewMirror` keyed diffing, and native `FlexGridLayoutEngine` / PangoCairo / CoreText measurement. |

---

## 3. Metric Matrix Across Workflow Stages

### 3.1 Developer & CI Build Workflow Metrics

Because `lakeport build` performs TSX lowering, CSS/utility compilation, static typechecking, **Lean 4 kernel proof verification**, and AOT C/native/Wasm compilation, build timings must report **two side-by-side columns** for JS/TS frameworks:
- **Bundle-only build:** e.g., `vite build` (type-stripping + minification only).
- **Verified CI build:** e.g., `tsc --noEmit && eslint && vitest run && vite build` (closest functional analogue to `lakeport check` + `lakeport build`, while noting that unit tests still do not equal total kernel proofs).

| Metric | Definition & Measurement Protocol |
| :--- | :--- |
| **Cold Full Build (`s`)** | Clean worktree (warm toolchain/package download cache, empty project build cache) to production artifact (`dist/<target>`). |
| **Incremental Logic Edit (`ms`)** | Single-line domain transition edit in `Board.lean` / `Board.ts` → verified rebuild completion. |
| **Incremental View/Style Edit (`ms`)** | Single-line `.lp` / `.tsx` view edit and single-line `.css` edit → `lakeport dev` SSE `hotSwapCss` / `hotSwapWasm` vs. Vite/Next/Angular/Metro HMR update visible on screen, recording whether session state and focus survived. |
| **Proof Overhead Split (`ms`)** | Inside Lakeport: breakdown of `.lp` + `.css` frontend (`lakeport-cli`), Lean elaboration/kernel checking (`lean`), C-to-target compilation (`clang`/`emcc`), and Stage 3b/ABI verification. |

### 3.2 Web Delivery & Load Metrics (`W1` Static vs. `W2`/`W3` SPA)

Measured via headless Chromium/Firefox/WebKit under three network/CPU profiles (**Unthrottled Localhost**, **Cable / Desktop**, and **Slow 4G + 4× CPU slowdown**):

- **Artifact Bytes:** Raw, `gzip -9`, and `brotli -q 11` sizes broken down by HTML, CSS, JS runtime glue, and `.wasm` (comparing against existing baselines: `step1` counter at `156 KB` Brotli total in [Doc 36](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/36-wasm-cost-baseline.md#L44-L51); unstripped `workspace-board` `app_lp2.wasm` at `2.57 MB` raw in [REPORT.md](file:///home/ubuntu/.t3/projects/lakeport/examples/workspace-board/REPORT.md#L40)).
- **Cold & Cached Load Latencies (`ms`):** First Byte (TTFB), First Contentful Paint (FCP), Largest Contentful Paint (LCP), Wasm `instantiateStreaming` + `_lp_init` duration, Time to Interactive (TTI), and Total Blocking Time (TBT).
- **Interaction-to-Next-Paint (INP / Frame Tail `µs`–`ms`):** `p50`, `p95`, `p99` input-to-DOM-commit latency across `W2` drag/input/filter traces and `W3` 1,000-row mutations.

### 3.3 Desktop & Mobile Native Metrics (vs. Electron, Tauri, Capacitor, React Native)

| Metric | Desktop (`Linux`, `macOS`, `Windows`) | Mobile (`Android`, `iOS`) |
| :--- | :--- | :--- |
| **Package / Install Size (`MB`)** | Stripped standalone bundle / installer size (no bundled Chromium/Node; no WebView runtime dependency). | Universal & ABI-split APK / AAB / `.ipa` download & on-disk size (current unoptimized dual-ABI `workspace-board.apk` baseline: `7.7 MB`). |
| **Cold Time-to-First-Frame (`ms`)** | `execve` / `open` → first painted GTK4 / AppKit / Win32 window frame (measured via monotonic clock + headless/compositor frame receipt). | Cold process spawn → Android `reportFullyDrawn()` / `FrameMetrics` first drawn frame & iOS `MetricKit` / `os_signpost` first render. |
| **Memory Footprint (`MB`)** | Idle RSS, Private Dirty / PhysFootprint (excluding shared OS WebView/Chromium helper processes that Tauri/Electron spawn!), and peak RSS after `W3` 10k-op loop. | `dumpsys meminfo` (`TOTAL PSS` + Native Heap + Dalvik/WebView) on Android; `vmmap` `phys_footprint` on iOS. Note: WebView wrappers must sum renderer subprocesses. |
| **Input-to-Frame Latency & Jank** | `p50`/`p95`/`p99` frame render time (`ms`), dropped frames (`>16.67 ms` at 60 Hz / `>8.33 ms` at 120 Hz), and GC/allocator pause tails. | Android `FrameMetrics` (`TOTAL_DURATION` p50/p95/p99, janky frame %) & iOS `CADisplayLink` / CoreAnimation hitch ratio during scroll + drag-and-drop. |

---

## 4. Architectural Reality Check: Why Lakeport Should Be Near-Native—and Which Bottlenecks Must Be Engineered Out First

Lean 4 compiles pure functional/imperative code through LCNF to C (`-O3`), using **Perceus reference counting** with compile-time reset/reuse optimization (mutating uniquely owned constructors in place without tracing GC pauses) and unboxed scalar specialization. Combined with Lakeport's design choices, several layers **already** avoid whole classes of overhead present in competing stacks:

1. **Zero WebView & Zero JS VM on Desktop and Mobile:** Unlike Electron (Chromium + V8), Tauri (OS WebView + IPC JSON serialization), Capacitor (WebView), or React Native (Hermes VM + JSI C++ marshaling), Lakeport compiles domain, signals, diffing, and codecs to native machine code (`arm64`/`x86_64`) linked directly via the 18-symbol `lp2.h` C ABI to GTK4/Cairo, AppKit/CoreAnimation, UIKit, and `android.widget.*`.
2. **Zero Runtime CSS Parsing on Native:** `lakeport-cli` compiles CSS Cascade Level 5 + `@layer` + Tailwind utilities ahead of time into binary `.lpcss` v1 tables. Native hosts map selector/property IDs directly without shipping a browser CSS parser.
3. **Native Compiled CLI (`lakeport-cli`):** Built in Lean 4.35 + C11 FFI ([Doc 140](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/140-python-to-lean-tooling-migration.md)), avoiding Python/Node CLI startup overhead.

However, **Lean compilation alone will not automatically win every benchmark row** unless five specific bottlenecks are addressed before running `F08`:

| Bottleneck Risk | Where It Hurts | Concrete Engineering Lever Before `F08` |
| :--- | :--- | :--- |
| **1. Client-Only Wasm Boot vs. Static HTML (`Astro`, `Next SSG`)** | `W1` Web FCP/LCP on throttled mobile networks (`app_lp2.wasm` download + `_lp_init` before any DOM exists). | **Implement `M12` Build-Time Native SSG / SSR + Hydration:** Because `view : Model → ViewPlan` is pure, run the native-compiled app binary during `lakeport build web` (`<1 ms` per route) to emit static semantic HTML + `bundle.css`. Pure-content routes ship **0 B Wasm**; interactive routes paint HTML immediately on first packet while Wasm streams in parallel. |
| **2. Wasm Binary Size & `Init` Module Initializers** | `W2` Web download size (`2.57 MB` raw `app_lp2.wasm`) and ~`64 ms` `_lp_init` across ~496 `Init`/`Std` initializers. | **`wasm-opt -Oz --dce` + `-ffunction-sections -fdata-sections -Wl,--gc-sections` + Lean `Init` initializer pruning:** Strip unreachable Lean runtime symbols/initializers, ship Brotli-compressed `.wasm`, and cache compiled modules via `WebAssembly.compileStreaming`. |
| **3. Cold Build Serialization (`lean -j1` & full C relink)** | Build time vs. `Vite` / `esbuild` / `Turbopack`. | **Prebuilt per-target SDK `.a`/`.o` caches + parallel C/emcc object compilation + split Dev (`-O0` fast link) vs. Release (`-O3 -flto`) profiles:** Keep `lakeport dev` CSS/plan edits on the sub-10ms `hotSwapCss` / plan-patch fast path without invoking `emcc`/linker. |
| **4. Linear Wire Traffic on Large Lists (`W3`)** | `1k-grid` partial updates & row swaps if whole subtrees re-project or re-encode styles. | **End-to-end `M3` (`lakeport-app-memo`) + incremental `LPST` shadow diffing:** Ensure unchanged keyed rows emit `0` `Reply2`/`LPST` ops (`O(Δ)` affected nodes, matching SolidJS/Svelte 5). |
| **5. Native Layout Reflow on 1,000+ Nodes** | `W3` scroll/resize tails in `FlexGridLayoutEngine` (Java/Swift/C) + `PangoLayout`/`StaticLayout`/`CoreText` text measurement. | **Intrinsic text-size LRU caching + dirty-bit subtree layout invalidation + viewport virtualization** for scrollable lists (`overflow-y: auto`). |

---

## 5. Execution Prerequisites & Reproducibility Protocol

Do **not** execute or publish `F08` comparative numbers until:
1. Production `M3` memoized reactivity and `Entry2`/`Wire2` runtime integration are promoted for `W2`/`W3`.
2. `M12` static HTML pre-rendering is wired into `lakeport build web` so `W1` (static site vs. Astro/Next SSG) tests Lakeport's actual static output rather than forcing an SPA boot onto static pages.
3. Release build flags (`-O3`, dead-symbol GC, `wasm-opt`, stripped native binaries) are standardized in `lakeport build <target> --release`.

When executed, all temporary build workspaces and raw JSON traces must reside under `/home/ubuntu/.cache/lakeport/tasks/f08-benchmarks/` (never `/dev/shm` per [AGENTS.md](file:///home/ubuntu/.t3/projects/lakeport/AGENTS.md)), producing a hash-bound receipt bundle with automated Playwright/native harnesses so every number can be re-verified from clean source.
