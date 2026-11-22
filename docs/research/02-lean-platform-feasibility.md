# Lean platform feasibility for Lakeport

Research date / source access date: **2026-11-10 (UTC)**. Owner: Sol research worker. Research only; no framework implementation, toolchain installation, native build, or benchmark was performed. Only this assigned artifact was written. No host access was used.

## Assessment

**A Lean-authored application and framework core is credible; a universal production UI stack with no non-Lean runtime or platform glue is not established.** Browser feasibility has stronger evidence than a generic “Lean compiles to C” argument: a recent independent project, LeanUI, implements JSX-style Lean templates, compiled Wasm applications, a DOM bridge, and native SSR. It is a valuable feasibility specimen, not proof of production readiness or an automatic foundation for Lakeport. Mobile deployment, complete accessibility/input support, and live code replacement remain gates.

Evidence labels below:

- **E:** directly documented or visible in inspected primary source; project claims remain attributed.
- **I:** engineering inference or proposed design, not a demonstrated Lakeport capability.
- **U:** unresolved, unmeasured, or conflicting evidence.

Current documentation `/latest/` identifies itself as **4.36.0-rc2**; Reservoir reports **4.35.0 stable**. Never treat “latest” as a reproducible toolchain pin. GitHub API observation captured these source heads: upstream Lean `392f865691c407ff3500c90d4a52f4156edc9dbc` (2026-11-09), LeanUI `36c77d8659c4d706097df8eb1566c2f7493abdeb` (2026-11-04), browser compiler experiment `931ef48162ffb5fdacedda5f027c71d3e9adf8fc` (2026-11-01). [Lean reference](https://lean-lang.org/doc/reference/latest/), [Reservoir](https://reservoir.lean-lang.org/), [Lean commit](https://github.com/leanprover/lean4/commit/392f865691c407ff3500c90d4a52f4156edc9dbc).

## 1. Define “all Lean” before selecting a backend

These are proposed acceptance levels, not equivalent claims:

| Level | Meaning | Feasibility / honesty requirement |
|---|---|---|
| A: application authoring | All user application logic, views, contracts, effects and migrations are Lean | Credible target. Generated C/JS, host libraries and packaging still exist. Users should not need handwritten platform code for supported features. |
| B: framework semantics | Signals, scheduler semantics, reconciliation, effect descriptions, codecs, schema evolution and proofs are maintained in Lean | Credible research target; prove relations to an explicit host protocol. Keep platform implementations in the trust manifest. |
| C: Lean-maintained adapters | Platform bindings/glue are generated from Lean descriptions, or host adapters are minimal and audited | Possible investigation. Generated JS/Objective-C/JNI is still implementation code and generated output must be inspected/tested. Generating a binding does not verify its semantics. |
| D: every executable layer | Compiler, runtime, allocator, GPU/browser/OS interface and all dependencies implemented in Lean | Not true of today's Lean stack. C/C++ runtime, C compilation and OS/browser implementation remain. Replacing these is a separate language/runtime project. |
| E: verified end to end | All shipped machine behavior refines the specification, including compiler and host adapters | Not established by ordinary Lean proofs. Requires a substantially larger verification program or explicit trusted assumptions. |

**I:** Promise A+B, investigate C, publish the non-Lean dependency inventory. If the requirement literally forbids handwritten glue anywhere in the framework, browser DOM and mobile interop are first blockers to resolve, not details to conceal. QuickJS cannot turn D or E into an honest claim.

## 2. Compiler, runtime, performance and trust

### Compilation and execution

**E:** Lean parses extensible syntax, expands macros, elaborates to core terms, kernel-checks those terms, and compiles executable declarations. Its reference describes module-level C generation followed by native compilation. Info trees connect source syntax to semantic metadata. Unsafe declarations can be compiled without the same kernel guarantees. [Pipeline](https://lean-lang.org/doc/reference/latest/Elaboration-and-Compilation/).

**E:** The inspected upstream compiler entry imports LCNF; lower IR has explicit erased arguments, object/scalar distinctions and RC operations. This is a real optimizing compiler, not a proof interpreter requirement. [Compiler entry](https://github.com/leanprover/lean4/blob/392f865691c407ff3500c90d4a52f4156edc9dbc/src/Lean/Compiler/Main.lean), [IR definitions](https://github.com/leanprover/lean4/blob/392f865691c407ff3500c90d4a52f4156edc9dbc/src/Lean/Compiler/IR/Basic.lean).

**U/conflict:** The FAQ calls LLVM the default code generation backend; the detailed reference describes emitting C. These may refer to different layers (Lean C output then bundled Clang/LLVM), but this research did not establish a direct LLVM path or prove those descriptions equivalent. Pin the exact release and inspect Lake build commands/generated artifacts before designing around a backend. An old comment in IR/Basic says Lean-to-IR is C++; that alone should not override the current LCNF entry when describing the entire compiler. [FAQ](https://lean-lang.org/faq/).

### Reference counting and uniqueness

**E:** Lean uses RC, borrowing analysis and reuse; uniquely referenced arrays/strings can update in place while shared values copy. Multithread-shared objects require more costly synchronized RC. Objects do not move as in a compacting collector. The verifiable fragment cannot construct cycles; Lean does not generally collect cycles introduced outside it. `dbgTraceIfShared` and compiler IR traces help diagnose missed reuse. [RC manual](https://lean-lang.org/doc/reference/latest/Run-Time-Code/Reference-Counting/).

**I:** Persistent UI snapshots, undo histories, closures and signal observers can unintentionally keep render buffers shared. Design transient update ownership, use packed data for hot paths, and measure allocation plus RC time. Prompt RC reclamation is useful, but releasing a large tree can still produce latency spikes. “No tracing GC” does not mean constant-time frame work. FFI callback cycles involving JS/native references need explicit detach/dispose rules.

**E:** The original RC research reports competitive results for a benchmark set. That is evidence for the optimization approach, not current mobile/UI performance. [Ullrich and de Moura, Counting Immutable Beans, IFL 2019](https://arxiv.org/abs/1908.05647), [author publication page](https://www.microsoft.com/en-us/research/publication/counting-immutable-beans-reference-counting-optimized-for-purely-functional-programming/).

**U:** No Lakeport CPU, allocation, tail latency, battery, binary-size or cold-start data exists. C generation does not imply C-equivalent performance. Polymorphism, boxing, missed inlining, sharing and boundary calls matter; DOM/layout or GPU synchronization may dominate the whole frame.

### FFI, ownership and external threads

**E:** The official FFI is described as unstable. It uses C ABI conventions and Lean representations, with borrowed versus owned parameters and module initialization requirements; arbitrary C structs cannot simply pass by value through a Lean declaration. [FFI reference](https://lean-lang.org/doc/reference/latest/Run-Time-Code/Foreign-Function-Interface/), [runtime header](https://github.com/leanprover/lean4/blob/392f865691c407ff3500c90d4a52f4156edc9dbc/src/include/lean/lean.h).

**I:** Wrap Objective-C, JNI, COM and graphics APIs in a versioned C-shaped boundary. Specify thread affinity, callback reentrancy, retained handles, error translation, initialization, shutdown, cancellation and exactly who releases every value. Avoid exposing Lean object layout as a permanent plugin ABI. External UI callbacks require runtime/thread initialization rules to be checked against the pinned runtime. A type-correct Lean `extern` declaration does not validate its C implementation.

### IO, tasks and explicit effects

**E:** `IO` models ordered effects with failure; `EIO ε` permits a typed error channel. Native tasks support spawning, dependencies, promises, cancellation and synchronization. Cancellation is cooperative; it is not a general ability to safely kill arbitrary foreign work. `Std.Async` supplies asynchronous abstractions and event-loop facilities. [IO model](https://lean-lang.org/doc/reference/latest/IO/Logical-Model/), [tasks](https://lean-lang.org/doc/reference/latest/IO/Tasks-and-Threads/), [async](https://lean-lang.org/doc/reference/latest/IO/Async/).

**I:** `IO` alone does not provide an inspectable capability inventory or replay trace. Use Lean effect descriptions with typed request/response/error/cancel variants and separate interpreters. Log request identity, component identity, code generation, causal parent, declared capability, redacted payload/schema and completion. Specify ordering and disposal laws. Browser Promise completion and native task scheduling need adapters with the same observable semantics; do not block the UI thread waiting for a task.

### Proof erasure and executable safety

**E:** Types and proofs erase from executable code; a refinement proof does not impose runtime proof-object overhead. [Functional Programming in Lean: special types](https://leanprover.github.io/functional_programming_in_lean/programs-proofs/special-types.html). The IR explicitly represents erased types/propositions/proofs [IR source above].

**I:** A component can expose typed inputs, outputs, reachable error states and transition invariants. But a theorem about a pure state transition only protects data satisfying its hypotheses. Network/DOM/QuickJS/persisted data must be decoded and validated before constructing refined inputs. Validate lengths, discriminants, Unicode and handle generations at boundaries. A proof about a model is not a runtime guard against malformed bytes or unsafe foreign memory.

**E:** `implemented_by` may substitute an efficient unsafe implementation; `csimp` requires equality evidence for a safer rewrite route. [Attribute source](https://github.com/leanprover/lean4/blob/392f865691c407ff3500c90d4a52f4156edc9dbc/src/Lean/Compiler/ImplementedByAttr.lean), [official API documentation](https://lean-lang.org/doc/api/Lean/Compiler/ImplementedByAttr.html).

**E:** `sorry` and extra axioms must be audited. Native evaluation can extend the logical trusted base through dedicated computation axioms, introduced in 4.29.0; the historical `Lean.trustCompiler` machinery was removed in 4.35.0. On the selected 4.35 line, inspect actual transitive native-computation declarations and their types, not only the historical name. Independent checking addresses a separate checker-trust boundary. [Pinned official validation source](https://github.com/leanprover/downstream-lean4/blob/96ef153759f0a591d31ff0bfff3206b70621c312/reference-manual/Manual/ValidatingProofs.lean), [independent audit C19](09-evidence-audit.md#decision-driving-claim-ledger).

**I:** Maintain separate manifests for theorem assumptions and executable trust. The latter includes compiler optimizations, native compiler/linker, runtime, `extern`/`implemented_by`, adapter code and platform services. Proof checking does not establish absence of OOM, stack exhaustion, OS termination, driver faults, races in foreign code, or deadline misses. Untrusted AI-authored Lean must be built in an OS sandbox: elaboration, macros and build scripts execute code. The kernel is not a build sandbox.

## 3. Browser/Wasm: follow the concrete discovery

### Upstream maturity

**E:** Current official tiers: Linux x86-64/aarch64, Apple Silicon macOS and x86-64 Windows are Tier 1; Intel macOS and Emscripten WebAssembly are Tier 2. Tier 2 is cross-compiled but untested by upstream CI and may silently break. iOS and Android are not listed. [Supported platforms](https://lean-lang.org/doc/reference/latest/platforms/).

**E:** `lean4web` explicitly runs Lean server-side. A separate browser compiler experiment uses a custom fork, worker execution and resident imported environments. Neither should be confused with a small compiled application runtime. [lean4web](https://github.com/leanprover-community/lean4web), [browser compiler experiment](https://github.com/cauli/lean4-wasm-in-browser/tree/931ef48162ffb5fdacedda5f027c71d3e9adf8fc).

**I:** Ship compiled application code, not the elaborator/proof checker, unless on-device proof checking is a deliberate feature. Keep compile-time macro dependencies out of deployed runtime dependencies.

### LeanUI evidence and limits

**E/project claims:** LeanUI supplies pure model/update/view programs, Lean JSX-style templates, a Wasm64 client and a JS DOM bridge. Its current README reports browser benchmarks against handwritten JS and native update/diff timing, but these results were not independently reproduced here. [Pinned repository](https://github.com/FawadHa1der/leanui/tree/36c77d8659c4d706097df8eb1566c2f7493abdeb).

**E/source inspection:** Its C shim initializes the app, retains a global instance, converts event payloads, exposes callbacks and flushes byte buffers into JS using Emscripten `EM_JS`. Some byte allocation manually constructs a Lean scalar-array header and assumes a compatible allocator. This proves glue exists and reveals an ABI-sensitive boundary to audit. [C shim](https://github.com/FawadHa1der/leanui/blob/36c77d8659c4d706097df8eb1566c2f7493abdeb/runtime/leanui_wasm.c).

**E:** The documented toolchain uses a pinned Lean 4.34 Wasm64 fork, Emscripten, runtime/Init/Std/libuv archives and a thread-disabling patch. Initial linear memory is 16 MiB, configured maximum 4 GiB; those are configuration values, not actual mobile memory guarantees. Runtime commit/headers must match the archives. [Toolchain description](https://github.com/FawadHa1der/leanui/blob/36c77d8659c4d706097df8eb1566c2f7493abdeb/docs/TOOLCHAIN.md), [fork lock](https://github.com/FawadHa1der/leanui/blob/36c77d8659c4d706097df8eb1566c2f7493abdeb/toolchain/fork.lock).

**E/project measurements:** Its benchmark document reports a roughly 168 KB Brotli application payload, 16 MiB starting Wasm memory, and timings on an M4 Max, with different browser measurement techniques. It records a 30 ms busy-wait before measured clicks to influence scheduling. That methodology, desktop hardware and a selected app prevent generalization to mobile responsiveness/battery. Sizes exclude a browser engine and are not “Lean framework size” universally. [Benchmark methods/results](https://github.com/FawadHa1der/leanui/blob/36c77d8659c4d706097df8eb1566c2f7493abdeb/docs/BENCHMARKS.md).

**E:** Its proof document confines reconciliation results to a model and unique-key assumptions and distinguishes trusted/tested parts. A minimal-move theorem is not an end-to-end DOM or timing theorem. [Proof scope](https://github.com/FawadHa1der/leanui/blob/36c77d8659c4d706097df8eb1566c2f7493abdeb/docs/PROOFS.md).

**I:** Highest-value next research is a bounded source audit and reproduction of this route before inventing a second Wasm port. Its Elm architecture does not establish a signal dependency graph, glitch freedom, disposal safety or Lakeport's AI context-discovery model.

### DOM, GC, threads, CSP and compatibility

**I:** Standard browser application architecture should keep DOM operations on the browser main thread, use opaque host handles, and batch commands across a fixed import/export ABI. Wasm linear-memory objects and JavaScript DOM objects have different lifetimes. Dispose listener closures, pending requests, observers and handle-table entries; test detach/re-attach cycles. Refresh typed-array views after memory growth, and never retain temporary borrowed pointers beyond a synchronous flush. WasmGC is not an automatic replacement for Lean's RC runtime.

**E:** Emscripten pthreads require shared memory and cross-origin isolation headers; threaded and nonthreaded builds are separate artifacts. DOM access from workers requires proxying. Blocking the browser main thread can deadlock. The official page also contains an obsolete-looking “Firefox Nightly only” paragraph that conflicts with its stable-support discussion; treat that paragraph as stale and test real target browsers. [Pthreads documentation](https://emscripten.org/docs/porting/pthreads.html).

**I:** Start with a single-threaded main-thread UI or worker-plus-command protocol. Separate compute workers from effect completion and use explicit cancellation/generation IDs. A single-threaded task API is not evidence of parallelism or nonblocking execution.

**E:** Emscripten documents `DYNAMIC_EXECUTION=0` as removing JS eval/new Function, with restrictions on dynamic linking and runtime helpers. [Compiler settings](https://emscripten.org/docs/tools_reference/settings_reference.html#dynamic-execution).

**U:** LeanUI's inspected build description does not establish strict-CSP compliance. Test script policy, Wasm compilation permission, worker policy, inline boot scripts, styles, Trusted Types and dynamic import/loading separately. A compiled Wasm app can require `wasm-unsafe-eval` without needing broad JS `unsafe-eval`; the exact deployment policy must be demonstrated.

**E/conflict:** LeanUI says Memory64 works on recent Chromium/Firefox and uses server-driven sessions for Safari. WebKit's Memory64 issue and changing implementation work show this area is moving; upstream feature tables and source commits do not establish release/device support. [WebKit issue](https://bugs.webkit.org/show_bug.cgi?id=300538), [Wasm feature status](https://webassembly.org/features/).

**U:** Do not label Safari universally unsupported or supported from these sources alone. Feature-detect the precise module (Memory64 plus exceptions) on released Safari/iOS devices. A server fallback needs a network and changes privacy, latency, offline support and operating cost. Investigate wasm32 separately; generated C alone does not establish a supported 32-bit runtime ABI.

### Accessibility, SSR and hydration

**I:** Prefer semantic HTML controls for web forms. Lean types can require labels, valid roles and structured states, but accessibility still depends on the actual DOM, focus, contrast, zoom and assistive-technology behavior. Canvas/GPU pixels need a separate semantic tree and text-input integration. IME handling must preserve composition, selection, surrounding text and browser edits; do not derive text from keydown events. [W3C Input Events Level 2](https://www.w3.org/TR/input-events-2/).

**E:** LeanUI documents native SSR, client adoption of existing nodes, server-driven sessions and SSR-only mode. It recomputes a pure initial state from the same flags. [SSR/hydration contract](https://github.com/FawadHa1der/leanui/blob/36c77d8659c4d706097df8eb1566c2f7493abdeb/docs/SERVER.md).

**I:** Lakeport needs its own hydration relation: server HTML after HTML-parser normalization must correspond to client state and host handles. Test implicit table containers, invalid nesting repair, escaping/script injection, namespaces, locale/time/randomness, browser autofill, pre-hydration input and delayed effect completion. Serialize only public state; deterministic init does not justify embedding secrets. Stable component IDs and recoverable mismatch errors should be explicit. SSR availability is not evidence of correct streaming, selective hydration or event replay.

## 4. Native platforms: separate runtime portability from UI completeness

The following are candidate adapter routes, not working Lakeport backends.

| Target | Native-control route | Own-rendering route | Principal unproven gate |
|---|---|---|---|
| iOS | C/Objective-C adapter to UIKit controls; Lean owns state | Metal surface plus text/input/accessibility adapters | Cross-compiled Lean runtime/dependencies, arm64 device/simulator builds, lifecycle and signing |
| Android | JNI adapter to Android Views; Lean owns state | NDK surface with Vulkan/OpenGL and platform text bridge | Bionic/NDK runtime build, lifecycle/JNI ownership, IME and accessibility |
| macOS | AppKit Objective-C adapter | Metal-backed renderer plus native text/accessibility | App bundle integration; UI-main-thread discipline; Intel tier risk |
| Windows | Win32 controls or WinUI through C++/COM wrapper | Direct3D/Skia-style renderer plus UI Automation/text services | Runtime/CRT packaging and stable C bridge; ARM64 not established by Tier 1 list |
| Linux | GTK C ABI with native controls | Wayland/X11 surface plus renderer, IME and AT-SPI integration | Display-server/input diversity and dependency/distribution matrix |

**E:** Android NDK exposes selected C/C++ native APIs, not the complete managed UI toolkit. [NDK native APIs](https://developer.android.com/ndk/guides/stable_apis). UIKit standard controls provide accessibility infrastructure; custom elements require explicit accessibility work. [UIKit accessibility](https://developer.apple.com/documentation/uikit/accessibility-for-uikit). Android custom views likewise need actions, events and potentially virtual accessibility hierarchies. [Android custom-view accessibility](https://developer.android.com/guide/topics/ui/accessibility/views/custom-views).

**I:** Native controls inherit much of text shaping, IME, selection, keyboard navigation and platform semantics, but each platform has different layout/measurement and behavior. Define portable semantics plus declared platform differences; identical source does not imply identical pixels. Native-control tests must still cover asynchronous callbacks, focus and disposal.

**E:** GTK's IMContext includes preedit, committed text, surrounding-text and cursor-location protocols. Windows text accessibility includes Text/TextRange patterns; custom text input needs composition-aware APIs. [GTK IMContext](https://docs.gtk.org/gtk4/class.IMContext.html), [Windows UI Automation text](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-ui-automation-textpattern-overview), [Microsoft custom text input source](https://github.com/MicrosoftDocs/windows-dev-docs/blob/docs/hub/apps/develop/input/custom-text-input.md).

**I:** Own rendering buys visual consistency and control, but entails layout, font fallback, shaping, bidi, grapheme navigation, line breaking, glyph caching, rasterization, scrolling, hit testing, selection, clipboard, IME candidate geometry, touch/stylus, high DPI, color, focus, screen-reader actions and reduced motion. A GPU rectangle demo validates almost none of this. Lean need not reimplement every dependency, but using HarfBuzz/Skia/OS text services must be declared as non-Lean infrastructure. Shaders also need an honest authoring/code-generation policy.

**E:** Skia documents graphics backends and CanvasKit; it is a graphics dependency, not a complete application UI contract. AccessKit provides accessibility adapters and C bindings through a Rust implementation; its advertised desktop adapters do not establish a complete mobile solution. [Skia docs](https://skia.org/docs/), [AccessKit](https://accesskit.dev/).

**I/recommendation:** Evaluate native controls for text/form surfaces first; reserve own rendering for graphics-heavy surfaces. Compare a single accessible editable field and a virtualized list, not just a window. A webview route can reuse the web backend but adds engine/bridge overhead and remains subject to browser limitations; it is not evidence of a native-control backend.

### Build, size and distribution

**I:** Cross compilation must separately build Lean-generated application C and the matching runtime/dependencies with target compiler, sysroot, ABI and flags. Host elaboration produces target code; the compiler need not run on the phone. Verify libuv, allocator, integer support, TLS/atomics, exceptions, loader symbols, runtime initialization and foreign callback threads. iOS device and simulator architectures are distinct build products; Android API-level/ABI choices need explicit coverage.

**U:** No mobile runtime artifact, approved store submission or complete packaging recipe was verified here. Do not infer support from an aarch64 desktop build. Measure stripped executable plus runtime/assets/frameworks, installed size, download compression, cold launch, peak RSS and idle memory separately. Static linking/dead stripping and avoiding runtime `import Lean` can materially change size, but no universal minimum is established.

**E:** Apple's review guidelines restrict downloaded code that changes features and require self-contained bundles, subject to stated exceptions. [App Review Guidelines, 2.5.2](https://developer.apple.com/app-store/review/guidelines/).

**I:** Developer hot reload and production remote executable updates require different designs. Do not make App Store distribution depend on live code download/JIT. Signing, entitlements, sandbox permissions, Android manifests/AAB, Windows runtime dependencies and Linux packaging remain first-class deliverables, not Lean compiler properties. Actual policy acceptance remains uncertain until evaluated for the concrete app.

## 5. TSX-style Lean and developer tooling

**E:** Lean's syntax extension and elaboration APIs support new term forms. LeanUI's actual `Syntax.lean` implements a JSX term parser, custom text/name tokens, closing-tag checks and type-directed expansion to ordinary constructors. [Pinned syntax implementation](https://github.com/FawadHa1der/leanui/blob/36c77d8659c4d706097df8eb1566c2f7493abdeb/LeanUI/Syntax.lean). Its syntax docs discuss ambiguity with comparison `<`, whitespace handling and compile-time-only imports. [Syntax contract](https://github.com/FawadHa1der/leanui/blob/36c77d8659c4d706097df8eb1566c2f7493abdeb/docs/SYNTAX.md).

**I:** Lakeport can elaborate `<Card title={...}>...</Card>` into Lean functions with dependent input records, typed child slots and output/event types. Resolve names/types during elaboration, preserve references on every generated node, and keep an ordinary constructor API as an inspectable semantic target. This does not imply TypeScript compatibility or arbitrary TSX syntax support.

**U:** Hover, completion, rename, semantic tokens, formatting, malformed-input recovery, go-to-definition and precise proof diagnostics across custom syntax need direct tests. Info trees are a useful mechanism, not automatic full tooling. Native C debug information, browser Wasm source maps and Lean macro source locations are three distinct mapping problems. No end-to-end source debugger for Lakeport was established.

**I/AI-first requirement:** Emit a compact component manifest containing stable ID, input/output schemas, error constructors, effect capabilities, proof names/assumptions, semantic dependencies, source spans and target support. Provide local context queries rather than expecting an agent to import/read an entire UI/compiler dependency closure. Keep proof obligations near component definitions but place expensive proofs/macros behind compile-time boundaries. Treat compiler-version changes as manifest compatibility changes.

## 6. Incremental compilation and hot reload

**E:** Lean's language server reuses parsing/elaboration state; source comments describe invalidation from changed commands and syntax dependencies. [Incremental language source](https://github.com/leanprover/lean4/blob/392f865691c407ff3500c90d4a52f4156edc9dbc/src/Lean/Language/Lean.lean). This does not document hot-swapping closures in a native application.

Proposed capability levels:

1. **Rebuild and restart:** compile, relaunch, recreate initial state. Useful, but not state-preserving reload.
2. **Checkpoint and restart:** serialize validated state, build a new executable/module, restart, decode/migrate and reconnect. Old code is gone; state can survive.
3. **Runtime module replacement:** a stable host routes events to new module instances, transfers state and retires old callbacks. This is live code replacement only if the process/host remains running and code actually changes.
4. **Arbitrary closure replacement:** change dependent types, stack frames and captured environments in place. No evidence of general Lean support; do not promise it.

**I/recommendation:** Investigate level 2 first. A supervisor can keep the development window/session while replacing a worker process, but label the restart explicitly. For browser level 3, replace an isolated module instance and transfer versioned state, not raw pointers. Native shared-library unloading is hazardous when callbacks, globals, initializers or closures still point to old code.

**I:** Migration should have an explicit `OldState → Except MigrationError NewState` boundary and a theorem that successful migration preserves a stated invariant. Compatible schema hashes are insufficient evidence of semantic compatibility. Quiesce event delivery; cancel or generation-tag outstanding effects; migrate; validate; atomically publish new generation; reject late old completions. Preserve focus/selection/scroll separately from model data. Proofs for the new version must finish before activation. Failed compilation/proof/migration should retain the last working generation.

**U:** Compile latency includes elaboration, proof checking, C generation, native compilation/linking and startup. Incremental editor diagnostics do not establish end-to-end reload latency. Signal graph changes, deleted component state, changes to callback message types and capability changes are especially important migration cases.

## 7. Optional QuickJS escape hatch

**E:** QuickJS is an embeddable JS engine with C API, RC plus cycle handling, separate runtimes and contexts, explicit JS value ownership, memory/stack limits and interrupt callbacks. One runtime does not support concurrent multithreaded execution. Bytecode depends on engine version and is not security-validated before execution; do not accept untrusted bytecode. [Official QuickJS documentation](https://bellard.org/quickjs/quickjs.html).

**I/solves:** An optional module can run a legacy JS algorithm or a small library behind a typed Lean request/response boundary without adopting JavaScript as the application authoring language. Capability imports can expose only approved operations, and separate runtime lifetimes can simplify teardown. Package no QuickJS runtime when no component requires it.

**I/does not solve:** QuickJS has no browser DOM, UIKit, Android Views, accessibility tree, layout engine or GPU renderer. Browser-dependent packages need those APIs implemented, not just parsing support. TSX/TypeScript require transformation unless precompiled. Running QuickJS inside Wasm adds another interpreter/runtime; it does not grant direct DOM access or make code Lean-proved.

**I/costs:** Lean-to-C-to-QuickJS conversions, UTF-8 strings, copied buffers, explicit exceptions, retained handles and duplicate RC systems. Bridge cycles require breaking; mutable JS objects must not masquerade as immutable refined Lean values. Use versioned codecs and asynchronous message boundaries; budget both interpreter time and marshaling. Test actual library compatibility, since Node APIs/native addons are not provided automatically.

**U/security:** Memory/interrupt limits constrain some resource use; they are not process isolation or proof of hostile-code safety. Native host callbacks can block outside interpreter polling. An upstream issue reports interrupt-bypass/DoS scenarios; its claims and fix status were not validated here. [Upstream report](https://github.com/bellard/quickjs/issues/545). Avoid filesystem/process/module-loading capabilities by default and inspect the embedded configuration; the sample libc integration is not a safe capability policy. For hostile modules use a worker/process sandbox with hard termination, narrow messages and OS limits where available. On iOS, isolation options and code-update rules need separate validation.

## 8. Small, falsifiable next investigations

The thresholds below are **proposed research gates**, not measured claims or universal product requirements. Pin hardware, compiler/runtime commit, release flags, browser/OS and workload; record raw results and counterexamples. Do not start the full platform matrix before the first two gates.

| Priority / spike | Minimal experiment | Proposed success / stop condition |
|---|---|---|
| P0: audit existing browser route | Inspect pinned LeanUI build, runtime imports and transitive trust; reproduce counter + field on released Chromium, Firefox and Safari | Reproducible artifacts/checksums; classify local vs server execution; strict CSP without broad JS unsafe-eval; zero unexplained runtime patches. Failure yields a documented blocker, not a silent server substitution. |
| P0: proof boundary | Tiny state machine with validated external input and effect result; inject malformed bytes and stale callbacks | No unchecked construction of refined input; axiom allowlist excludes sorry/compiler trust for selected core theorem; adapter assumptions enumerated; 10,000 invalid cases fail safely. |
| P1: mobile runtime link | After authorization for setup, cross-link a trivial Lean export in a signed iOS development app and Android app | Launch on target hardware, 100 launch/exit cycles without crash; reproducible target-runtime recipe and size/RSS breakdown; no compiler shipped. Stop if runtime fork maintenance is unbounded. |
| P1: syntax/tooling | One dependent-input component, malformed closing tag, event type error, interpolation and nested children | Diagnostics point to original offending span; hover/definition works for all 12 curated cases; generated runtime dependency graph excludes elaborator. |
| P1: ownership/signals | 1,000 signal nodes with diamond updates, disposal, undo snapshots and rapid subscription changes | Exactly-once specified notifications; no glitches under model; no retained host handles after 10,000 mount/dispose cycles; stable live-allocation count after warm-up. |
| P1: accessible text | One native/DOM field: CJK composition, RTL, emoji, selection, clipboard, zoom and screen reader | All curated cases preserve text/selection and announce name/role/value; any failure blocks claiming the backend supports text input. Test OS IME, not synthetic key events alone. |
| P1: checkpoint reload | Change view, then state schema, then output type while a request is outstanding | 20 consecutive migrations preserve stated invariant; stale completion rejected; compile/proof failure keeps old app; local small-edit p95 under 2 s on declared machine. Label restart honestly. |
| P2: performance envelope | 1,000-row list and signal updates, matched native/JS baseline and low-end target | Provisional 60 Hz interaction budget: p95 update+bridge under 4 ms, end-to-frame under 16.7 ms for ordinary updates; report cold start and long-task outliers separately. Bulk create gets its own budget. |
| P2: renderer comparison | Same editable form + scrolling list via native controls and custom graphics | Choose only after measured text/accessibility conformance, memory, startup and frame costs; rectangle throughput alone cannot pass. |
| P2: QuickJS module | One real fallback library with narrow capabilities, timeout, malformed results and disposal | No ambient IO; all results validated; worker/process can be terminated under malicious CPU case; ownership clean across 10,000 calls; per-call overhead budget agreed before measurement. |
| P2: SSR/hydration | Table markup, escaping, autofill/pre-hydration typing and delayed effect completion | Structural relation holds after real HTML parsing; zero lost edits; controlled mismatch fallback; no duplicate effects, secret serialization or stale listeners. |

No experiments above were executed in this pass. No measurements should be copied from the threshold column into a product claim.

## 9. Decision questions and recommended sequence

1. Is “exclusively Lean” A+B with declared adapters, or does it prohibit non-Lean adapter source? Resolve this before a backend commitment.
2. Does “all platforms” require local/offline Safari/iOS execution? A server-driven fallback does not satisfy that stronger requirement.
3. Is the first native target a form-heavy application or a graphics surface? This determines whether native controls or custom rendering are worth investigating first.
4. Which component properties must be proved: invariant preservation, effect authorization, render-model correspondence, accessibility structure, or temporal/liveness properties? Their assumptions differ.
5. Which reload level is required? Checkpoint restart is far more attainable than arbitrary live closure replacement.
6. What minimum devices, payload budget, launch time and battery constraints define “high performance”? Without them the claim is unfalsifiable.

**Recommended investigation order:** audit/reproduce LeanUI and the upstream Wasm release path; define the executable trust/effect boundary; validate one mobile runtime linkage; validate real accessible input; then test versioned state-preserving restart. Pursue signal laws and context manifests alongside those bounded spikes. Delay a renderer, custom runtime or general hot-swap subsystem until evidence forces that investment.

**Main discovery to carry forward:** browser Lean applications and JSX-style Lean syntax now have concrete primary-source precedents. The research problem has shifted from whether syntax/C-to-Wasm is conceivable to whether Lakeport can offer a reproducible supported toolchain, honest platform coverage, verifiable host boundaries, accessible input, and useful reload semantics without hiding adapter costs.
