# 142 — Persistent-Session Hot Module Replacement (`lakeport dev`), Zero-State-Loss `.lpcss` Hot-Swap, and Fail-Closed `HostEpoch.reload` Activation

**Date:** 2026-11-12  
**Authority:** User architectural direction (`D08 D`, `D09 D` in [08-decisions-and-counsel.md](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md))  
**Status:** Adopted architectural, wire-protocol, and verification specification for `lakeport dev` & `M6` reload coordination (`.lpcss` v1 / `LPST` v1 substrate live-verified; `Supervisor` `Driver` + `DriverAdvance` pure model accepted with qualifications in [Doc 131](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/131-supervisor-driver-model-acceptance-with-qualifications.md); end-to-end runtime `F07` multi-instance HMR bridge remains an explicit implementation gate)  
**Predecessors:** [10-hot-reload-design.md](file:///home/ubuntu/.t3/projects/lakeport/docs/research/10-hot-reload-design.md), [128-lp2-abi-v4-and-production-root-disposition.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/128-lp2-abi-v4-and-production-root-disposition.md), [131-supervisor-driver-model-acceptance-with-qualifications.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/131-supervisor-driver-model-acceptance-with-qualifications.md), [133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md), [136-lpcss-v1-and-styled-wire-contract.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md), [138-ai-native-platform-agnostic-router-design.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/138-ai-native-platform-agnostic-router-design.md), [139-css-motion-and-pseudo-elements.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md)

---

## 1. Why Unverified / Closure-Patching HMR Fails Formal UI Guarantees (`architecture.md` §M6 & §"Persistent-session HMR target", `D08`)

Conventional Hot Module Replacement (HMR) engines—such as Vite HMR, Webpack `module.hot.accept`, and React Fast Refresh—treat developer live reload as an untyped, best-effort mutation of a running JavaScript heap. When imported into a theorem-proving UI framework where state invariants, URL bijections, capability grants, and reactive observation consistency are kernel-checked in Lean 4, closure-patching HMR silently destroys every formal guarantee the framework establishes.

### 1.1 Four Structural Failure Modes of Closure-Patching & Ambient-Mutation HMR

1. **Ambient Module-Graph Mutation & Split-Version Execution:** Webpack HMR and Vite rewrite ES module bindings in place while asynchronous `Promise` continuations, `setTimeout` callbacks, and DOM event listeners minted by the *previous* module version remain live on the event loop. Old closures execute alongside new component render functions over the same mutable heap, violating version atomicity and producing states unreachable from any single program version's `init` + `step` trace.
2. **Stale Closures Over Incompatible State Schemas:** In-place function-pointer or jump-table patching (including experimental native hotpatching such as Dioxus `subsecond`, audited in [10-hot-reload-design.md §1](file:///home/ubuntu/.t3/projects/lakeport/docs/research/10-hot-reload-design.md#L16)) assumes memory layout and invariant compatibility across versions. If an author strengthens a state invariant—for example narrowing `priority : Nat` to `Fin 3` or adding a cross-field invariant `selectedTask ∈ tasks.map Task.id`—re-interpreting old heap cells under new code either corrupts memory (when representation changes) or violates the new invariant without running a checked migration.
3. **Positional Hook-Order Corruption:** React Fast Refresh identifies local component state by hook call-site sequence (`[useState, useMemo, useState]`) or heuristic signature hashes. Reordering two `useState` hooks of the same primitive type (e.g., `draftTitle : String` and `searchFilter : String`) or conditionally introducing a derived computation silently swaps user data between unrelated semantic slots without raising a type error.
4. **Unverified / `sorry`-Permissive Development Modes:** Frameworks that strip type checks, skip proof obligations, or run an unverified JavaScript/QuickJS interpreter during `dev` while shipping compiled code in `build` create a **semantic split** between development observations and production guarantees. An AI coding agent or human developer observes green interactive behavior on an unproved intermediate edit whose production build either fails to elaborate or exhibits divergent numerical, UTF-8, or transaction semantics.

### 1.2 Lakeport's Strict Per-Code-Version Graph & Activation Invariant (`D08` & Final Fable Counsel)

Per [docs/architecture.md §§M6, "Reload, evidence invalidation and trust", and "Strict activation and native reload boundary"](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L37-L154) and [08-decisions-and-counsel.md (`D08` & "Final Fable counsel")](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md#L16-L71), Lakeport establishes four non-negotiable reload laws:

1. **Per-Code-Version Graph Ownership:** Every formal guarantee attaches strictly to a named artifact tuple:
   $$\mathcal{A}_k = \bigl(\text{codeGen}_k,\; \text{schemaDigest}_k,\; \text{abiDigest}_k,\; \text{receiptClosureDigest}_k\bigr)$$
   and its freshly constructed reactive dependency graph (`M2`/`M3`). Derived signal cells, dynamic dependency edges, memo caches, and `StyleShadow` tables are non-authoritative projections of the canonical first-order `M1` domain store `D` and are **reconstructed from scratch** in the candidate compartment—never copied or pointer-patched across versions.
2. **First-Order Portable State Only (Zero Closure or Heap Casts):** Only validated first-order `Lakeport.DataCodec` (`LPDT`) payloads (`Term` / `Bytes` in [`packages/lakeport-data-codec/`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-data-codec/LakeportDataCodec/Payload.lean)) and explicit `LakeportSession.Broker` journal records ([`Broker.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Broker.lean)) cross a reload cut. Raw Lean heap objects (`lean_object*`), closures, proof-erased dependent witnesses, native pointers, and Wasm linear-memory slices never cross between `activeLp2` and `candidateLp2`.
3. **Strict Receipt Gate in Development (No `sorry` Activation Default):** Optional unproved or `sorry`-tolerant development activation is explicitly **rejected** ([08-decisions-and-counsel.md §"Final Fable counsel"](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md#L66-L68)). Activating $\mathcal{A}_{k+1}$ requires successful `.lp`/`.lean` elaboration, valid exact-subject proof receipts (`0` `sorryAx`, `0` `Lean.ofReduceBool`, transitive axioms $\subseteq \{\texttt{propext}, \texttt{Classical.choice}, \texttt{Quot.sound}\}$) across the affected transitive closure, and passed Wasm32 `Nat`-literal / ABI checks. When compilation or proof checking fails, the previous checked epoch $\mathcal{A}_k$ remains **100% live and interactive** while a non-destructive diagnostic overlay reports source-mapped `.lp:line:col` / `.lean:line:col` errors.
4. **Epoch-Monotonic Fail-Closed Admission:** Switching from $\mathcal{A}_k$ to $\mathcal{A}_{k+1}$ atomically advances the reload/routing epoch (`reload' = reload + 1` in `Lakeport.Epoch` / `route' = ⟨route.value + 1⟩` in [`LakeportSession.Supervisor.Binding`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/Types.lean#L3-L8)). Late completions or callbacks carrying stale pre-cut epochs are deterministically denied before state construction, while pre-cut handed-out non-idempotent writes survive explicitly as `UnknownOutcome` (`Broker.unknown`).

| HMR Dimension | Vite / React Fast Refresh | Leptos / Dioxus (`subsecond`) | Erlang / OTP BEAM Code Server | Lakeport (`lakeport dev` + `M6`) |
| :--- | :--- | :--- | :--- | :--- |
| **Execution Unit Replaced** | Mutable JS ES-module bindings in shared V8 heap | Template diff or tip-crate jump-table indirection | Concurrent two-version BEAM module table | Stylesheet IR (`.lpcss` / `.css`) **or** fresh isolated LP2 Wasm/native compartment |
| **Closure & Heap Safety** | Stale closures & positional hook-slot swaps possible | Warns on struct layout, TLS, and static changes | Process mailbox carries untyped dynamic terms | **Zero closure casts;** first-order `DataCodec` `Payload` + fresh heap only |
| **State Invariant Enforcement** | None (untyped runtime heap retention) | Rust struct layout match; no dependent refinement | Dynamic `code_change/3` callback; unverified | Kernel-checked `InvNew` + `LawfulMigration` (or deterministic pure journal replay) |
| **Proof / Type Gate in `dev`** | TypeScript erased; `tsc` errors do not block HMR | Rust borrow/type check required; no theorem gate | Dynamic typing | **Strict fail-closed:** full Lean elaboration + `#print axioms` closure check before cut |
| **In-Flight Async Effects at Cut** | Old `Promise.then` mutates new component state | Old async tasks resolve into patched closures | Lingering old-version processes may be killed | Stale read tickets denied (`admitTicket = false`); handed-out writes marked `UnknownOutcome` |
| **CSS / Motion Continuity** | Injects `<style>` tag; may flash on full CSS reload | Rebuilds asset sheet | N/A | Atomic `<link onload>` swap (Web) & validated `LpCssStylesheet` UI-Looper swap with $C^0$ motion continuity (Native) |

> [!IMPORTANT]
> **Development and Production Share Checked Semantics:** Per [docs/architecture.md §"Persistent-session HMR target"](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L122), `lakeport dev` executes the exact same compiled Lean 4.35 `StyledRoot` / `Entry2` / `Session2` semantics and frozen `lp2_shim.c` Glue ABI 4 as `lakeport build`. Local SSE artifact transport and state checkpointing are outer host-coordinator mechanisms (`M6`); application code never branches on a "dev mode" flag or falls back to JavaScript/server execution.

### 1.3 Complete 5-Class Edit Classification & Acceptance Matrix

When a developer or AI coding agent saves one or more files, `lakeport dev` computes the affected transitive closure across `lakefile.toml` packages (`*.css`, `*.lp`, `*.lean`) and classifies the build into the **strongest required edit class** across the dependency DAG (never merely inspecting the edited filename extension):

| Edit Class (`editClass`) | Triggering Source Changes | Reload Mechanism | Domain & Router State (`D`) | Host Focus / Caret / IME / Scroll / Motion | Failure / Incompatibility Disposition |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **1. `css-only`** | Edits to `app.css` or `*.css` that do **not** remove any exported scoped class referenced by `.lp` modules | Zero-Wasm-touch `bundle.css` `<link onload>` swap (Web) & fail-closed `LpCssStylesheet` swap + `StyledDocument.restyle` + `relayout` (Native) | **100% untouched in place** (`0` `lp2_dispatch` calls, `0` epoch increments) | **100% preserved** (`EditText`/`<input>` selection, active IME composition, scroll `(x, y)`, $C^0$ mid-flight `ValueAnimator` & FLIP) | Malformed CSS or `.lpcss` verify error emits `build-rejected` (`phase: "css"`); active stylesheet untouched |
| **2. `view-plan-compatible`** | Edits to `.lp` markup, static text, `LPST` `data-*` / `--*` attributes, or CSS class additions where `D`, `Msg`, `E`, `F`, and domain transitions are unchanged | Compile affected `.lp` → `.lean` → fresh `candidateLp2` (or validated typed `ViewPlan` patch where enabled); hydrate identical `D` via `DataCodec` at `reload + 1`; reconcile `ViewMirror` in place | **100% preserved** (`D_new = D_old`, `schemaDigest` identical, `migrationId = "identity"`) | **Preserved** on every node with matching `(nodeKind, tagKind, key)` (active IME defers cut up to `2000ms`) | Type/key error in `.lp` emits `build-rejected` (`phase: "tsx"` or `"lean-elab"`); active epoch continues serving |
| **3. `behavior-same-schema`** | Edits to `.lean` / `.lp` event handlers (`press`, `edit`, `message`), `UrlCodec`, derived memo functions, or `*Laws.lean` with byte-identical `DataCode` **and** unchanged state invariant `Inv` | Compile + `#print axioms` audit + `Wasm32NatLit` gate → fresh `candidateLp2`; hydrate `D` via `DataCodec` checkpoint (or replay bounded action journal); reconstruct reactive graph & `StyleShadow`; atomic cut to `reload + 1` | **Preserved** (`Inv` re-verified in `candidateLp2`; derived caches & `RouterState` URL reflection recomputed) | **Preserved** across compatible `(nodeKind, tagKind, key)` subtrees; modified subtrees remount locally | Failed `#print axioms` or `Inv` check aborts candidate and emits `build-rejected`; active epoch untouched |
| **4. `schema-with-migration`** | Changes to `D`'s fields/constructors (`schemaDigest` changed) **or** strengthening of `D`'s dependent/proposition invariant `InvNew` (even if `DataCode` bytes match!) | Compile + verify `LawfulMigration` in `*Laws.lean` → fresh `candidateLp2`; export `D_old` at cut, execute fuel-bounded `migrate : D_old → Except MigrationError D_new`, check `InvNew`, reconcile `ViewMirror`, cut to `reload + 1` | **Migrated** via checked `migrate` (`Preserved` observations retained); if no migrator is registered and `Inv` is incompatible, requires explicit user/agent reset choice | **Preserved** where post-migration `(nodeKind, tagKind, key)` matches; removed routes/fields unmount cleanly | Runtime `MigrationError` (e.g., old data violates strengthened `Fin` bound) aborts cut (`K`), keeps old epoch live, and surfaces actionable reset/export prompt |
| **5. `abi-or-capability-change`** | Changes to `lp2.h` Glue ABI, `Wire2` schema, `Grant` capability vocabulary exceeding host-installed broker policy, native `AndroidManifest.xml` / iOS entitlements, or C FFI shims | Cannot hot-activate inside an un-upgraded host broker (`CapabilityAllowed = false` or `HostCompat = false`); stages artifact and surfaces explicit **labeled host restart / native rebuild** banner (`R`) | Exported to durable `DataCodec` checkpoint where compatible; **never** silently disguised as live HMR | Full host reload / native package reinstall required (disclosed explicitly in overlay & CLI) | Denied at `Supervisor` `offer` (`c.artifact.abi != s.artifact.abi` or ungranted `Capability`) |
| **0. `compile-or-proof-failure` (`K`)** | Syntax error in `.lp`/`.css`, Lean type error, failed theorem proof, `sorryAx` / disallowed axiom in closure, or `P2-1` `libInit.a` `Nat`-literal gate failure | Candidate rejected on dev server; emits `event: build-rejected` with source-mapped diagnostics; **zero bytes** loaded into host runtime | **100% untouched** on prior checked epoch $\mathcal{A}_k$ | **100% untouched** (dismissible corner/drawer overlay never steals `<input>` focus) | Previous checked epoch serves indefinitely until fixed save arrives |

> [!WARNING]
> **Strengthened Propositions Are Class 4 (`schema-with-migration`), Never Class 3:** Per [10-hot-reload-design.md §3](file:///home/ubuntu/.t3/projects/lakeport/docs/research/10-hot-reload-design.md#L64) and [docs/architecture.md §"Canonical state and execution placement"](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L106), equality of `DataCodec` wire `DataCode` hashes does **not** establish semantic state compatibility when a dependent refinement or `Inv : D → Prop` is strengthened (for example restricting `count : Nat` from `count ≤ 100` to `count ≤ 10`, where a live state `count = 11` has identical `DataCode.nat` bytes yet violates `InvNew`). `lakeport dev` binds migration obligations to `(schemaDigest, invariantSubjectDigest)`, never to wire-type shape alone.

---

## 2. `lakeport dev` Architecture & `/__lakeport_hmr` Server-Sent Events (SSE) Wire Protocol

### 2.1 Incremental Watcher, Transitive Dependency DAG, and Dual-`flock` Compiler Pipeline

`lakeport dev <project-dir> [--port 4173] [--host 127.0.0.1] [--target web|android|ios|desktop]` extends [`packages/lakeport-cli/`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/lakeport_cli/cli.py) with an asynchronous file-watcher and SSE coordinator backed by disk-only build directories under `/home/ubuntu/.cache/lakeport/tasks/dev-<projectHash>/` (strictly honoring [AGENTS.md](file:///home/ubuntu/.t3/projects/lakeport/AGENTS.md#L5-L15): **zero** build, temporary compiler, or staging files in `/dev/shm`, and strict acquisition of the existing coordination locks `/dev/shm/lakeport-pure-compile.lock` followed by `/tmp/lakeport-lean-build.lock` via [`toolchain.locked`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/lakeport_cli/toolchain.py#L46-L98)).

```mermaid
flowchart TD
  Watch["File Watcher (inotify / FSEvents, 25ms debounce)"] --> Classify{"Changed Files & Exported CSS Class Set?"}
  Classify -- "*.css only & class exports unchanged" --> CssFast["Fast CSS Pipeline (< 20ms target): lp_css + lpcss.write + lpcss.verify"]
  CssFast -- "CssError / LpcssError" --> Reject["Emit SSE event: build-rejected (Active Epoch Untouched)"]
  CssFast -- "Verified bundle.css + bundle.lpcss" --> StageCss["Stage .lakeport/dev/builds/<seq>/ + Emit SSE event: css-update"]

  Classify -- "*.lp, *.lean, lakefile.toml, or CSS export diff" --> Lower["Phase 1: .lp TSX Lowering + .lean.map.json Source Maps"]
  Lower -- "LpError / Unknown CSS Class" --> Reject
  Lower -- "Clean .lean Emission" --> Elab["Phase 2: Incremental Lean 4.35 (-j1, Dual flock, Pin Check) on Affected DAG"]
  Elab -- "Elaboration Error (Mapped to .lp:line:col)" --> Reject
  Elab -- "Clean .olean + .c" --> Audit["Phase 3: Affected *Laws.lean + Strict #print axioms Closure Gate"]
  Audit -- "sorryAx / ofReduceBool / Missing Subject" --> Reject
  Audit -- "Verified Axiom Closure" --> Codegen["Phase 4: wasm32_natlit_persist.py + P2-1 Symbol Gate + emcc/clang Link"]
  Codegen -- "Link / NatLit Gate Failure" --> Reject
  Codegen -- "Verified Artifact + SHA-256" --> StageCode["Stage .lakeport/dev/builds/<seq>/ + Emit SSE event: code-update"]
```

The incremental invalidation engine maintains a directed acyclic dependency graph $G = (V, E)$ over stylesheets, `.lp` TSX modules, runtime `.lean` modules, generated `LakeportAppRoot`, and proof-only `*Laws.lean` modules:

1. **CSS-Only Fast Path (`< 20ms` typical on local disk):**
   - Triggered when all modified paths since `buildSeq - 1` are `*.css` files **and**, for any local CSS module `Foo.css`, its exported class-identifier map `sheet.exports : Map String String` (`<Module>_<local>_<sha256_6>`, [`build.py` L195–L196](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/lakeport_cli/build.py#L195-L196)) and `@property` / `--color-*` theme set referenced by `utilities.resolve` match `buildSeq - 1`.
   - Re-parses only changed CSS sheets, re-runs [`lp_css.flatten_all`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/lakeport_cli/build.py#L186), emits `bundle.css` + `bundle.lpcss`, and executes the fail-closed round-trip decoder [`lpcss.verify(blob, rules, keyframes)`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/lakeport_cli/lpcss.py#L248-L264) **without acquiring the Lean compile locks or invoking `lean` / `emcc`**.
   - If a local `Foo.css` adds, renames, or deletes a class name (`sheet.exports` changed), invalidation escalates automatically to every `.lp` module that imports `Foo.css` via `import_css`.
2. **Incremental `.lp` / `.lean` + Strict Axiom Audit Pipeline:**
   - Computes the exact forward transitive closure $\operatorname{Reach}_G(\Delta)$ of modified modules. Unaffected `.olean`, `.c`, `.o`, and exact-subject proof receipts whose input `(sourceSha256, depOleanSha256s, toolchainPinDigest)` match the cached build stamp are reused ([architecture.md §"Strict activation and native reload boundary"](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L152)).
   - Under `flock /dev/shm/lakeport-pure-compile.lock` and `flock /tmp/lakeport-lean-build.lock` with `s3bcommon.check_pins` verified before and after every invocation ([`toolchain.run_lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/lakeport_cli/toolchain.py#L117-L133)):
     1. Compiles affected runtime modules in topological order (`lean -j1 -o <mod>.olean -c <mod>.c`), translating any Lean diagnostic span in `.lakeport/gen/<Mod>.lean` back to the exact authoring `src/<Mod>.lp:line:col` via `<Mod>.lean.map.json` ([`build.py` L166](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/lakeport_cli/build.py#L166)).
     2. Elaborates every `*Laws.lean` module whose transitive imports intersect $\operatorname{Reach}_G(\Delta)$ (kept strictly **outside** the `LakeportAppRoot` runtime link closure per [Doc 128 §1](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/128-lp2-abi-v4-and-production-root-disposition.md#L24)) and runs the strict ordered `#print axioms` transcript parser ([Doc 82](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/82-command-bytes.md#L21)), rejecting `sorryAx`, `Lean.ofReduceBool`, `Lean.trustCompiler`, or any unlisted custom axiom.
     3. Rewrites newly emitted Wasm32 C files with [`wasm32_natlit_persist.py`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/wire2-pure/lp2-stage3b-wasm-v2/build/wasm32_natlit_persist.py) (`-DLEAN_EMSCRIPTEN` per [Doc 137 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/137-unified-lp-tsx-css-and-android-lynx-verification.md#L28-L30)), compiles only changed `.c → .o` translation units, links the candidate `.wasm` (or debug native shared object where supported), and runs the mandatory [Doc 133 `P2-1`](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md#L33) symbol/literal gate (`P2_1_SYMBOLS = ['l_Float_ofScientific', 'l_UInt32_instUpwardEnumerable___lam__1', 'l_UInt32_instHasSize__2___lam__0']` in [`toolchain.py` L54](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/lakeport_cli/toolchain.py#L54)).

### 2.2 HTTP Endpoints & Artifact Provenance / CSP Security Contract

`lakeport dev` binds by default to `127.0.0.1:4173` (reachable from attached Android emulators/devices via `adb reverse tcp:4173 tcp:4173` and iOS Simulator on `127.0.0.1:4173`). Every dev server boot mints a fresh 128-bit random `sessionId` (`hex32`) and enforces strict origin/digest discipline—closing the `demo2` `?wasm=` dynamic-import hazard documented in [Doc 133 `P2-4`](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md#L36) by binding every loaded candidate module to a server-signed SSE `buildSeq` + SHA-256 digest under `Content-Security-Policy: default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self'; connect-src 'self'; object-src 'none'`.

| Endpoint | Method | Request / Query Parameters | Response Content-Type & Headers | Purpose & Fail-Closed Contract |
| :--- | :---: | :--- | :--- | :--- |
| **`/__lakeport_hmr`** | `GET` | `?client=web\|android\|ios\|desktop&lastSeq=<u64>` (+ `Last-Event-ID` SSE header on reconnect) | `text/event-stream; charset=utf-8`, `Cache-Control: no-cache, no-transform`, `Connection: keep-alive`, `X-Accel-Buffering: no` | Persistent unidirectional SSE stream pushing `hello`, `css-update`, `code-update`, `build-rejected`, and `heartbeat` frames |
| **`/__lakeport_artifact/<buildSeq>/<file>`** | `GET` | `<buildSeq> : Nat`, `<file> ∈ {bundle.css, bundle.lpcss, app.js, app.wasm, liblakeport_lp2_cand.so, manifest.json}` | Exact MIME (`text/css`, `application/octet-stream`, `application/wasm`, `text/javascript`), `Cache-Control: public, max-age=31536000, immutable`, `X-Lakeport-Sha256: <hex64>` | Serves immutable content-addressed build artifacts staged in `.lakeport/dev/builds/<buildSeq>/`; `404` if `<buildSeq>` was rejected or pruned |
| **`/__lakeport_client_diag`** | `POST` | JSON body: `{ sessionId, buildSeq, clientKind, reloadEpoch, status, phase, durationMs, detail }` (`<= 16 KiB`) | `application/json; charset=utf-8` (`202 Accepted`: `{ "recorded": true }`) | Structured client telemetry reporting hydration/migration outcomes, `UnknownOutcome` counts, or `MigrationError` rejections back to `lakeport dev` terminal & agent logs |

### 2.3 Deterministic SSE Event Frame Schemas (`/__lakeport_hmr`)

Every SSE frame carries a monotonically non-decreasing `id: <buildSeq>` (or `id: <buildSeq>:hb` for heartbeats), `event: <eventType>`, and a single-line canonical UTF-8 JSON `data: {...}` object followed by `\n\n`.

#### 1. `event: hello` (Sent Immediately Upon Stream Connection / Reconnection)

Establishes `sessionId` continuity. If a reconnecting client's `sessionId` differs from the server's `sessionId` (because `lakeport dev` was restarted on a different project) or `capabilitiesDigest` / `abiVersion` mismatches, the client surfaces a labeled session-mismatch notice rather than attempting cross-project migration.

```text
id: 12
event: hello
data: {"sessionId":"9f4c2e81b03a47d18c6250e91a3f7b04","buildSeq":12,"glueAbi":4,"wireSchema":2,"lpstVersion":1,"lpcssVersion":1,"cssSha256":"3a8e19...","lpcssSha256":"7c04d2...","wasmSha256":"e51b90...","schemaDigest":"sha256:4d12aa...","invariantDigest":"sha256:88f01c...","capabilitiesDigest":"sha256:01c9e4..."}
```

#### 2. `event: css-update` (Edit Class 1 — Zero-State-Loss Stylesheet Hot-Swap)

```json
{
  "buildSeq": 13,
  "editClass": "css-only",
  "bundleCssUrl": "/__lakeport_artifact/13/bundle.css",
  "bundleCssSha256": "b9410f82c4e170a9d35b8e1102f6c9a47e2813d509a1c2b3e4f5061728394a5b",
  "bundleLpcssUrl": "/__lakeport_artifact/13/bundle.lpcss",
  "bundleLpcssSha256": "61d8e3f09a2b4c5d7e8f90123456789abcdef0123456789abcdef0123456789a",
  "ruleCount": 148,
  "keyframesCount": 4,
  "compileMs": 11.4
}
```

#### 3. `event: code-update` (Edit Classes 2, 3, 4, and Staged 5)

Emitted **if and only if** `.lp` lowering, Lean elaboration, transitive `#print axioms` verification, and target codegen/Nat-literal gates all exit `0`.

```json
{
  "buildSeq": 14,
  "editClass": "schema-with-migration",
  "jsLoaderUrl": "/__lakeport_artifact/14/app.js",
  "jsLoaderSha256": "18f4a2c09d3e5b718293a4b5c6d7e8f90123456789abcdef0123456789abcdef",
  "wasmUrl": "/__lakeport_artifact/14/app.wasm",
  "wasmSha256": "c290e471a83b5d6f708192a3b4c5d6e7f8091a2b3c4d5e6f708192a3b4c5d6e7",
  "bundleCssUrl": "/__lakeport_artifact/14/bundle.css",
  "bundleCssSha256": "b9410f82c4e170a9d35b8e1102f6c9a47e2813d509a1c2b3e4f5061728394a5b",
  "bundleLpcssUrl": "/__lakeport_artifact/14/bundle.lpcss",
  "bundleLpcssSha256": "61d8e3f09a2b4c5d7e8f90123456789abcdef0123456789abcdef0123456789a",
  "schemaDigest": "sha256:92b77e410c8d2a1564f93e0182736455aabbccddeeff00112233445566778899",
  "prevSchemaDigest": "sha256:4d12aa890f1e3c4472a81b092837465511223344556677889900aabbccddeeff",
  "invariantDigest": "sha256:f031c9a87b6e5d4c3b2a1908f7e6d5c4b3a291807f6e5d4c3b2a1908f7e6d5c4",
  "capabilitiesDigest": "sha256:01c9e4332a1b8f7e6d5c4b3a291807f6e5d4c3b2a1908f7e6d5c4b3a291807f6",
  "migrationId": "MyApp.Migrations.v1_to_v2",
  "axiomAuditStatus": "verified",
  "auditedTheorems": [
    "MyApp.Domain.RouteLaws.instLawfulUrlCodec",
    "MyApp.Domain.ModelLaws.step_preserves_inv",
    "MyApp.Migrations.v1_to_v2_lawful"
  ],
  "compileMs": 642.8
}
```

#### 4. `event: build-rejected` (Fail-Closed Retention of Active Epoch)

Emitted whenever any compiler, proof-audit, or codegen gate fails (`phase ∈ {"css", "tsx", "lean-elab", "axiom-audit", "natlit-gate"}`). Every span inside `.lakeport/gen/<Module>.lean` is already reverse-mapped through `<Module>.lean.map.json` to the user's `.lp` file:

```json
{
  "buildSeq": 15,
  "phase": "axiom-audit",
  "retainedBuildSeq": 14,
  "diagnostics": [
    {
      "severity": "error",
      "code": "disallowed-axiom",
      "file": "src/Domain/ModelLaws.lean",
      "line": 48,
      "col": 9,
      "theorem": "MyApp.Domain.ModelLaws.step_preserves_inv",
      "foundAxioms": ["propext", "sorryAx"],
      "allowedAxioms": ["propext", "Classical.choice", "Quot.sound"],
      "message": "strict activation rejected: theorem `MyApp.Domain.ModelLaws.step_preserves_inv` depends on `sorryAx`; retaining checked buildSeq 14"
    }
  ]
}
```

When a client receives `event: build-rejected`:
- The host mounts/updates a shadow-isolated `<aside id="lakeport-hmr-diag" role="status" aria-live="polite">` (Web) or non-focusable top banner `TextView` overlay (Android/iOS/Desktop) outside `#lakeport-root`.
- **Zero state or focus disruption:** `#lakeport-root`, `activeLp2`, `ViewMirror`, `StyleTable`, `<input>` selection, IME composition, scroll positions, and in-flight effects continue running on `retainedBuildSeq = 14` without interruption. As soon as a subsequent `buildSeq = 16` emits `css-update` or `code-update`, the diagnostic overlay clears automatically.

#### 5. `event: heartbeat` (Keep-Alive Every `15,000ms`)

```text
id: 15:hb
event: heartbeat
data: {"buildSeq":14,"activeBuildSeq":14,"tsUnixMs":1794514801000}
```

---

## 3. Zero-State-Loss `.lpcss` v1 & `bundle.css` Hot-Swap Across All Targets

Because Lakeport strictly decouples semantic node structure (`Reply2` ops) and per-node class/variable/attribute bindings (`LPST` v1 trailer, [Doc 136 §1](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md#L12-L68)) from stylesheet rule evaluation (`bundle.css` on Web; `bundle.lpcss` v1 on Native, [Doc 136 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md#L79-L126) & [Doc 139 §3](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L65-L106)), `css-only` updates execute **entirely inside the persistent host presentation layer** with **zero Lean FFI calls**.

### 3.1 Web (`dom-renderer.mjs` + `boot.mjs`) — Atomic `<link onload>` Swap with Zero FOUC

Removing an old `<link rel="stylesheet">` before the replacement stylesheet has finished fetching and parsing causes a **Flash of Unstyled Content (FOUC)** that collapses element bounding boxes to `0`/auto, resets scroll positions (`scrollTop` clamped to shrunk content height), and triggers spurious layout shifts.

`lakeport-cli/web-runtime` performs a four-step atomic stylesheet swap:

1. **Fetch & SHA-256 Verification:** On `event: css-update`, the HMR client fetches `bundleCssUrl` (`/__lakeport_artifact/<seq>/bundle.css`), computes `crypto.subtle.digest('SHA-256', bytes)`, and verifies exact hex equality with `bundleCssSha256` before touching `document.head`.
2. **Pre-Swap FLIP Snapshot:** Calls [`DomRenderer.snapshotFlip()`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/dom-renderer.mjs#L71-L83) across `#lakeport-root` to record `getBoundingClientRect()` for every visible `[data-flip-id]` element prior to the cascade update.
3. **Parallel `<link>` Insertion & `onload` Commit:** Inserts `<link rel="stylesheet" data-lp-css-seq="<seq>" href="<blobOrArtifactUrl>">` *immediately after* the active `<link data-lp-css-seq="<prevSeq>">`. While loading, the previous stylesheet remains active; in the `onload` callback (within a single synchronous macrotask):
   - All prior `<link data-lp-css-seq>` elements with `seq < currentSeq` are removed (`prevLink.remove()`).
   - [`DomRenderer.playFlip(flipBefore)`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/dom-renderer.mjs#L85-L102) animates any `[data-flip-id]` geometry shifts exceeding the `1px` deadzone (`280ms`, `cubic-bezier(0.22, 1, 0.36, 1)`).
4. **Total State Isolation:** Neither `lp2_dispatch`, `WebAssembly.Memory`, `ViewMirror`, nor `StyleTable` is invoked or mutated. `100%` of Lean domain state `D`, `RouterState Route`, `<input>`/`<textarea>` `selectionStart`/`selectionEnd`, active `compositionstart` IME state (`n.composing`), scroll offsets, and queued command effects remain completely untouched.

### 3.2 Android (`LpCssStylesheet` + `StyledDocument` + `LakeportAndroidRenderer`)

On Android (`packages/lakeport-android/`, connected to `lakeport dev` over `adb reverse tcp:4173 tcp:4173`), stylesheet hot-swap leverages the clean-room `android.*`-free CSS/layout core ([Doc 139 §1](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L16)) to validate candidate bytes off the UI thread and commit atomically on the main `Looper`:

1. **Background Fetch, SHA-256 Check & Fail-Closed Parse (`HmrIoExecutor`):**
   - Downloads `/__lakeport_artifact/<seq>/bundle.lpcss` into a `byte[]` buffer.
   - Verifies `MessageDigest.getInstance("SHA-256")` equals `bundleLpcssSha256`.
   - Calls [`LpCssStylesheet.parse(bytes)`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/LpCssStylesheet.java#L180-L337) and constructs a fresh [`CssCascadeResolver(candidateSheet)`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/CssCascadeResolver.java) **on the background worker thread**. If `LpCssStylesheet.FormatException` is thrown (truncated bytes, invalid UTF-8 string entry, illegal `pseudoFlags`, NaN/non-monotonic `@keyframes` stop, or trailing bytes), the candidate is discarded off-thread and reported to `/__lakeport_client_diag` without touching the live UI.
2. **Single-Frame Main-Looper Swap (`Handler(Looper.getMainLooper()).post(...)`):**
   - Snapshots FLIP coordinates $X_{\text{prev}} = \operatorname{px}(\text{ln.absX}) + v.\text{flipDxPx}$ and $Y_{\text{prev}} = \operatorname{px}(\text{ln.absY}) + v.\text{flipDyPx}$ ([`LakeportAndroidRenderer.snapshotFlip`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java#L286-L297)).
   - Atomically swaps the active `CssCascadeResolver` reference inside [`StyledDocument`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/StyledDocument.java).
   - Executes `doc.restyle(viewport)` (recomputing `ComputedStyle` cascade, `--*` custom properties, typography inheritance, and `::before`/`::after` synthetic elements $\operatorname{id}_{\text{before}}(h) = -(2h + 2)$, $\operatorname{id}_{\text{after}}(h) = -(2h + 3)$), drains deactivated pseudo-elements via `doc.drainRemovedPseudos()`, runs `doc.layout(layoutEngine, viewport)`, and commits widget bounds/paint via [`LakeportAndroidRenderer.relayout()`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java#L571-L640).
3. **Guaranteed Native Interaction & Motion Continuity:**
   - **No `EditText` Recreation or `setText` Echo:** Because `ViewHolder` instances in `LakeportAndroidRenderer` are keyed by stable `Reply2` `nodeId` and no `Reply2` ops are applied, focused `EditText` widgets keep their exact Java object identity, window focus, `Selection.getSelectionStart(editable)` / `Selection.getSelectionEnd(editable)` caret range, and active `InputConnection` composing spans (`BaseInputConnection.getComposingSpanStart/End`)!
   - **Scroll Preservation:** Existing `ScrollView` and `HorizontalScrollView` wrappers (`ensureScroll` in [`LakeportAndroidRenderer.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java#L963-L1002)) retain `(scrollX, scrollY)`, clamped naturally by Android only if new content dimensions shrink below the prior scroll offset.
   - **$C^0$-Continuous `ValueAnimator` Interruption:** If a CSS property (`opacity`, `transform`, `background-color`) has a `transition` in the new stylesheet—or was already mid-transition when `css-update` arrived—[`applyMotion`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java#L729-L814) cancels `v.transAnim` and interpolates smoothly from the instantaneous mid-flight tuple `(v.curOpacity, v.curTf.clone(), v.curBgColor)` to the new stylesheet's target style without visual snapping ([Doc 139 §4.3](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L157-L160)). Unchanged `@keyframes` specs (`spec.equals(v.activeKeySpec)`) keep running uninterrupted.

### 3.3 iOS (`LakeportIOS`) & Desktop (`lakeport-desktop`)

The identical off-thread parse + main-thread atomic stylesheet swap applies to Apple and Desktop native targets:

- **iOS (`packages/lakeport-ios/Sources/LakeportIOS/`):** Background `Task.detached` fetches `bundle.lpcss`, checks `CryptoKit.SHA256`, and parses `LpCssStylesheet` + `CssCascadeResolver`; `MainActor.run` swaps the stylesheet on `StyledDocument`, runs `FlexGridLayoutEngine` with `CoreText` `TextMeasurer` ([`SharedContracts.swift`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/SharedContracts.swift#L124-L128)), and updates `UIView` frames and `UIViewPropertyAnimator` targets in place—preserving `UITextField` / `UITextView` first-responder status, `selectedTextRange`, active CJK/dead-key `markedTextRange` (IME), and `UIScrollView.contentOffset`.
- **macOS (`AppKit`) & Linux (`GTK4` / `Pango`):** Background validation followed by `DispatchQueue.main.async` (macOS) or `g_main_context_invoke(NULL, ...)` (Linux GTK4) swaps the `.lpcss` v1 resolver and re-allocates child widget `(x, y, w, h)` boxes—preserving `NSTextView` `selectedRange()` / `markedRange()`, `GtkEntry` / `GtkTextView` `GtkIMContext` preedit composition, and `NSScrollView` / `GtkScrolledWindow` adjustments.

---

## 4. Live Code Reload: Fresh LP2 Instance Isolation, `DataCodec` State Hydration, Action-Journal Replay, and Migration

### 4.1 Why Fresh LP2 Instance Isolation Is Mandatory (Doc 133 `P2-5` & Doc 128 §2)

Unlike JavaScript bundlers that patch functions inside a shared heap, compiled Lean LP2 modules **cannot** be re-initialized in place or share linear memory across code generations:

1. **Single-Shot `lp2_init` Lifecycle Law:** By frozen [`lp2.h`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2.h) / [`lp2_shim.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2_shim.c) ABI v4 ([Doc 128 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/128-lp2-abi-v4-and-production-root-disposition.md#L36) & [Doc 133 `P2-5`](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md#L38)), calling `lp2_init()` on an already `READY` instance returns `LP2_E_ALREADY_READY` (`-5`), and calling `lp2_init()` after `lp2_dispose()` returns `LP2_E_DISPOSED` (`-6`, `reinit_after_dispose: forbidden`).
2. **Private Linear Memory & Persistent Once-Cells:** Each compiled `.wasm` module initializes Lean's runtime (`lean_initialize_runtime_module`), module-level `_init_*` globals, and persistent `lean_obj_once_cold` cells (`m_rc = 0`) inside its own private `WebAssembly.Memory` (`HEAPU8`). Reusing an old `WebAssembly.Memory` buffer across two compiled `.wasm` binaries would alias incompatible static data segments, constructor tags, and allocator freelists.

Consequently, when `event: code-update` arrives on Web:
1. The host instantiates a **completely fresh** `WebAssembly.Instance` (`candidateClient = await loadLp2(candidateFactory)`) with its own private `WebAssembly.Memory` **in parallel** while `activeClient` continues serving user input without pause (`Supervisor.Phase.offered → .loaded`).
2. During candidate preparation (`Purpose.load` / `Purpose.rebuild` in [`Supervisor/Types.lean` L10](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/Types.lean#L9-L11)), the coordinator enforces `CallAuthority.effectsDenied` ([`DriverTypes.lean` L79–L87](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/DriverTypes.lean#L79-L87), theorem `control_reply_no_effects`): if `candidateClient.init()` fails (`-4`, `-12`, `-13`) or emits any command during load/rebuild (`!effects.isEmpty` at [`Kernel.lean` L182, L222](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/Kernel.lean#L182-L223)), `candidateFault` quarantines `candidate.instanceId` and drops `candidateClient` immediately while `activeClient` remains untouched!
3. Only **after** the quiesced cut, state hydration/migration, and initial `PresentationAck` succeed on `candidateClient` does the coordinator switch `activeClient ← candidateClient` and call `oldClient.dispose('hmr-retired')` (`Directive.retire r.oldBinding.instanceId` at [`Kernel.lean` L249](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/Kernel.lean#L249)).

### 4.2 Strategy 1 — Canonical `DataCodec` Checkpoint, Checked Migration, and In-Place `ViewMirror` Reconciliation

#### Pure Lean Checkpoint & Migration Algebra (`LakeportStyle.Reload`)

Applications opt into persistent-session code reload by equipping their first-order domain store `D` (including `RouterState Route` from [Doc 138 §3.1](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/138-ai-native-platform-agnostic-router-design.md#L315-L326)) with a `StateCodec D` over `Lakeport.DataCodec` (`moduleEpoch = 2` reserved for `M6` state checkpoints, keeping `0` for UI/router messages and `1` for `LakeportEffects` in Doc 143) and, for Class 4 edits, a kernel-proved `MigrationSpec`:

```lean
namespace LakeportStyle.Reload
open Lakeport.Signals Lakeport.DataCodec

/-- Reserved DataCodec moduleEpoch for M6 first-order state checkpoints. -/
def stateCheckpointEpoch : Nat := 2

/-- Default checkpoint payload bounds: 1 MiB maxBytes, depth 64, 16-byte Nat magnitudes. -/
def checkpointLimits : Limits := ⟨1048576, 64, 16, by decide⟩

/-- First-order codec for domain state `D` (zero closures, zero foreign handles). -/
structure StateCodec (D : Type) where
  schemaDigest : String
  code         : DataCode
  toTerm       : D → Term
  ofTerm       : Term → Option D

/-- Lawful round-trip obligation for `StateCodec D` (erased `Prop`, 0 runtime bytes). -/
class LawfulStateCodec {D : Type} (Inv : D → Prop) (sc : StateCodec D) : Prop where
  ofTerm_toTerm : ∀ d : D, Inv d → sc.ofTerm (sc.toTerm d) = some d

def encodeCheckpoint {D : Type} (sc : StateCodec D) (d : D) : Except DataCodec.Error Bytes :=
  encodePayload checkpointLimits ⟨stateCheckpointEpoch, sc.code, sc.toTerm d⟩

inductive HydrateError where
  | codec (err : DataCodec.Error)
  | wrongModuleEpoch (found : Nat)
  | wrongCode
  | invalidTerm
  | invariantRejected (reason : String)
  | migrationFailed (reason : String)
  deriving Repr, DecidableEq

def decodeCheckpoint {D : Type} (sc : StateCodec D) (checkInv : D → Except String Unit)
    (bytes : Bytes) : Except HydrateError D := do
  let p ← (decodePayload checkpointLimits bytes).mapError .codec
  if p.moduleEpoch != stateCheckpointEpoch then throw (.wrongModuleEpoch p.moduleEpoch)
  if p.code != sc.code then throw .wrongCode
  match sc.ofTerm p.term with
  | none => throw .invalidTerm
  | some d =>
    match checkInv d with
    | .error msg => throw (.invariantRejected msg)
    | .ok () => pure d

theorem decodeCheckpoint_encodeCheckpoint {D : Type} {Inv : D → Prop}
    (sc : StateCodec D) [LawfulStateCodec Inv sc]
    (checkInv : D → Except String Unit)
    (hInvOk : ∀ d, Inv d → checkInv d = .ok ())
    (d : D) (hInv : Inv d) (bytes : Bytes)
    (hEnc : encodeCheckpoint sc d = .ok bytes) :
    decodeCheckpoint sc checkInv bytes = .ok d := by
  have hrt := DataCodec.encoded_payload_roundtrip checkpointLimits
    ⟨stateCheckpointEpoch, sc.code, sc.toTerm d⟩ bytes hEnc
  have hterm := LawfulStateCodec.ofTerm_toTerm (sc := sc) d hInv
  simp [decodeCheckpoint, stateCheckpointEpoch, hrt, hterm, hInvOk d hInv, Except.mapError]

/-- Checked Class-4 state migration from `D_old` to `D_new`. -/
structure MigrationSpec (D_old D_new : Type) where
  migrationId : String
  oldCodec    : StateCodec D_old
  newCodec    : StateCodec D_new
  migrate     : D_old → Except String D_new

/-- Kernel-checked soundness obligation in `*Laws.lean`: every accepted migration
    established `InvNew d'` and preserves declared semantic observations `Preserved d d'`. -/
class LawfulMigration {D_old D_new : Type}
    (InvOld : D_old → Prop) (InvNew : D_new → Prop)
    (Preserved : D_old → D_new → Prop)
    (m : MigrationSpec D_old D_new) : Prop where
  migrate_sound : ∀ (d : D_old) (d' : D_new),
    InvOld d → m.migrate d = .ok d' → InvNew d' ∧ Preserved d d'

end LakeportStyle.Reload
```

#### Worked Class-4 Schema Migration & Kernel Proof (`TaskV1 → TaskV2`)

To see how `LawfulMigration` discharges both positive preservation and fail-closed rejection without closures or runtime reflection, consider a concrete Class-4 edit on `WorkspaceBoard`: an author adds an optional `dueDate : Option Nat` field to each task and tightens the priority domain from unbounded `Nat` to `priority < 3` (`0 = Low`, `1 = Medium`, `2 = High`):

```lean
namespace WorkspaceBoard.MigrationV1ToV2

open LakeportStyle.Reload

structure TaskV1 where
  id       : Nat
  title    : String
  priority : Nat
  deriving Repr, DecidableEq

structure TaskV2 where
  id       : Nat
  title    : String
  priority : Nat
  dueDate  : Option Nat
  deriving Repr, DecidableEq

def InvV1 (t : TaskV1) : Prop := t.title.length ≤ 120
def InvV2 (t : TaskV2) : Prop := t.title.length ≤ 120 ∧ t.priority < 3

/-- Semantic observation preserved across reload: task identity, title, and priority value. -/
def PreservedTask (old : TaskV1) (next : TaskV2) : Prop :=
  next.id = old.id ∧ next.title = old.title ∧ next.priority = old.priority ∧ next.dueDate = none

def migrateTask (old : TaskV1) : Except String TaskV2 :=
  if old.title.length ≤ 120 then
    if old.priority < 3 then
      .ok { id := old.id, title := old.title, priority := old.priority, dueDate := none }
    else
      .error s!"Task #{old.id} has legacy priority {old.priority} (expected < 3)"
  else
    .error s!"Task #{old.id} exceeds 120-character title cap"

/-- Kernel-proved soundness (`0` `sorryAx`): every `.ok` migration satisfies `InvV2`
    and `PreservedTask`, while any legacy task with `priority ≥ 3` fails closed! -/
theorem migrateTask_sound (old : TaskV1) (next : TaskV2)
    (hOld : InvV1 old) (hOk : migrateTask old = .ok next) :
    InvV2 next ∧ PreservedTask old next := by
  unfold migrateTask at hOk
  split at hOk
  · rename_i hLen
    split at hOk
    · rename_i hPrio
      injection hOk with hEq
      subst hEq
      exact ⟨⟨hLen, hPrio⟩, rfl, rfl, rfl, rfl⟩
    · cases hOk
  · cases hOk

/-- Explicit negative witness: a live session holding `priority = 5` deterministically
    returns `.error`, aborting candidate activation and keeping `activeLp2` live! -/
theorem migrateTask_rejects_out_of_range :
    (migrateTask { id := 7, title := "Audit ABI", priority := 5 }).isOk = false := rfl

end WorkspaceBoard.MigrationV1ToV2
```

#### Checkpoint & Hydrate `Request2.named` Control-Frame Wire Layout (`moduleEpoch = 2`)

To avoid adding a single symbol to the frozen 18-export `lp2.h` ABI v4 table ([`lp2.h`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2.h)), checkpoint export and candidate hydration ride over standard `Request2.named` (`tag = 2`) frames gated by reserved system message IDs under `CallAuthority.effectsDenied`:

| Direction & Step | Outer `Request2` / `CommandBytes` Envelope | Reserved ID | Inner `Lakeport.DataCodec.Payload` (`LPDT` v1, `moduleEpoch = 2`) |
| :--- | :--- | :--- | :--- |
| **Export Checkpoint** (`Host → activeLp2`) | `LPRT` v1 (`4c 50 52 54`, `ver = 1`), `kind = 2` (`named`), `epoch = (owner, lifetime, reload)` | `messageId = 0x1F00` (`exportCheckpointId`) | `4c 50 44 54` (`LPDT`) \| `01 00 00 00` (`v1`) \| `01 00 00 00 02` (`natBytes 2`) \| `00` (`DataCode.unit`) \| `00` (`Term.unit`) (`15` B) |
| **Checkpoint Snapshot** (`activeLp2 → Host` held slot `0`) | Outbound held `Snapshot` (`kind = 0x2702`, `LP_SNAPSHOT_CHECKPOINT`) | `slot = 0` | `LPDT` v1 \| `01 00 00 00 02` (`moduleEpoch = 2`) \| `codeBytes sc.code` \| `termBytes (sc.toTerm d_old)` |
| **Hydrate Candidate** (`Host → candidateLp2`) | `LPRT` v1, `kind = 2` (`named`), `epoch = (owner, lifetime, reload + 1)` | `messageId = 0x1F01` (`hydrateCheckpointId`) | Raw `LPDT` v1 checkpoint bytes from `activeLp2` (decoded via `decodeCheckpoint` or `oldCodec` + `m.migrate`) |

#### In-Place `ViewMirror` Tree Reconciliation (Zero Root Container Wipe)

When `candidateLp2` initializes from hydrated/migrated state `d' : D_new`, its first `Session2` render produces a fresh `Reply2` tree + `LPST` `StyleShadow` (`nodeId`s `1..M`). If the host naively executed `this.renderer.reset()` (`container.replaceChildren()`), every DOM `<input>` or Android `EditText` would be destroyed and recreated—dropping keyboard focus, selection ranges, and scroll positions.

Instead, the host coordinator runs **In-Place Structural Reconciliation** (`reconcileCut(oldMirror, oldStyles, candMirror, candStyles)`) at activation:

1. Starting from the root child of `#lakeport-root` (or `RootLayout`), two nodes $(u_{\text{old}}, u_{\text{new}})$ at matched parent positions—or matched explicit `data-lp-key` / `data-flip-id` identities among siblings—are **widget-compatible** iff:
   $$\operatorname{kind}(u_{\text{old}}) = \operatorname{kind}(u_{\text{new}}) \;\land\; \operatorname{effectiveTag}(u_{\text{old}}) = \operatorname{effectiveTag}(u_{\text{new}})$$
2. For every widget-compatible pair $(u_{\text{old}}, u_{\text{new}})$:
   - The host **retains the live DOM element / native `View`** of $u_{\text{old}}$, rebinds its `DomRenderer.nodes` / `LakeportAndroidRenderer.views` map entry from `u_old.id` to `u_new.id` (`el.setAttribute('data-node', String(u_new.id))`), updates only changed text/button/style properties (`if (el.value !== u_new.value) el.value = u_new.value` so identical `<input>` text never disturbs `selectionStart`/`selectionEnd`), and recurses into children:

```javascript
// packages/lakeport-cli/web-runtime/dom-renderer.mjs — In-Place Cut Reconciler
reconcileCut(oldRootId, candMirror, candStyles, nextEpoch) {
  const nextNodes = new Map();
  const nextFieldValues = new Map();

  const syncPair = (oldEl, candNode) => {
    const candStyle = candStyles.get(candNode.id) ?? null;
    const expectedTag = this.effectiveDomTag(candNode.kind, candStyle);
    if (!oldEl || oldEl.tagName.toLowerCase() !== expectedTag) {
      const fresh = this.materializeSubtree(candNode, candStyles, nextEpoch, nextNodes, nextFieldValues);
      if (oldEl?.parentNode) oldEl.parentNode.replaceChild(fresh, oldEl);
      return fresh;
    }
    // Preserve live DOM widget identity (focus, caret, scrollTop, IME state, CSS animations)
    oldEl.dataset.node = String(candNode.id);
    nextNodes.set(candNode.id, oldEl);
    this.applyNodePropsAndStyleInPlace(oldEl, candNode, candStyle, nextEpoch, nextFieldValues);

    if (candNode.kind === 'group') {
      this.reconcileChildList(oldEl, candNode.children, candMirror, candStyles, syncPair);
    }
    return oldEl;
  };

  const liveRootEl = this.nodes.get(oldRootId) ?? this.container.firstElementChild;
  const candRoot = candMirror.nodes.get(candMirror.root);
  if (candRoot) {
    const mounted = syncPair(liveRootEl, candRoot);
    if (!liveRootEl && mounted) this.container.replaceChildren(mounted);
  } else {
    this.container.replaceChildren();
  }
  this.nodes = nextNodes;
  this.fieldValues = nextFieldValues;
}
```

3. Only unmatched old subtrees are removed, and only genuinely new or incompatible subtrees allocate fresh widgets. Equivalent `reconcileCut` logic in [`LakeportAndroidRenderer.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java) rekeys `SparseArray<View> views` without detaching compatible `EditText` or `ScrollView` instances from their parent `ViewGroup`. Thus across Class 2, Class 3, and compatible Class 4 code reloads, **focused inputs, text carets, scroll containers, and `[data-flip-id]` FLIP animations survive seamlessly**.

### 4.3 Strategy 2 — Deterministic Bounded Action-Journal Replay Fallback

During rapid prototyping—before an author has written an explicit `StateCodec D`—or when `D`'s internal representation changes while the inbound user action algebra `(E, F, Msg)` and `encodeEvent`/`encodeField`/`decodeNamed` remain compatible, `lakeport dev` supports **Deterministic Action-Journal Replay**:

- Because pure `M1` transitions (`StyledApp.press`, `StyledApp.edit`, `StyledApp.message` in [`App.lean` L40–L44](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/App.lean#L40-L44)) are mathematical functions in Lean with **zero ambient `IO`, clock reads, or `Math.random()`**, any sequence of admitted inbound frames $[r_0, r_1, \dots, r_{k-1}]$ (including recorded effect-completion `Request2.named` frames, with outbound held commands suppressed under `CallAuthority.effectsDenied`) deterministically computes a unique candidate state:
  $$D_{\text{cand}} = \operatorname{foldl}\;\operatorname{stepPure}\;(D_{\text{new}}^{\text{init}}())\;[r_0, r_1, \dots, r_{k-1}]$$
- **Bounds & Honesty:** The host retains a ring/bounded session journal of at most `J_max = 512` admitted post-checkpoint actions (`<= 256 KiB`). If a journal step returns `.refused` or exceeds a `150ms` replay budget, Strategy 2 aborts cleanly without side effects (`effectsDenied`), retaining `activeLp2` and prompting either a `StateCodec` checkpoint or an explicit user-confirmed session reset. Strategy 2 **never** re-executes external network/storage commands during replay; previously completed effect replies are replayed from `Broker.completions`.

### 4.4 Native Code Reload Honesty (`architecture.md` §"Strict activation and native reload boundary", `D08`)

Per [docs/architecture.md L153–154](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L153-L154) and [08-decisions-and-counsel.md (`D08` & "Adapted native HMR")](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md#L69-L70), Lakeport draws a strict, transparent boundary between stylesheet/plan updates, debug dynamic-library compartments, and store-signed mobile binaries:

| Target Platform | Class 1 (`.lpcss` v1 Hot-Swap) & Supported Typed-Plan Patch | Classes 2–4 Compiled Lean Behavior Reload (`lakeport dev`) | Production Update Policy (`lakeport build`) |
| :--- | :--- | :--- | :--- |
| **Web (`dist/web/`)** | Instantaneous `<link onload>` swap (`< 20ms`, `0` Wasm calls) | Parallel fresh `WebAssembly.Instance` (`candidateLp2`) + `DataCodec` checkpoint/migration + in-place DOM reconciliation | Immutable content-hashed `.wasm` + `.css` assets under CSP |
| **Linux & macOS Desktop (`dist/linux/`, `dist/macos/`)** | Instantaneous `LpCssStylesheet` main-thread swap | Isolated worker process **or** `dlopen` of staged `liblakeport_lp2_cand_<seq>.so`/`.dylib` (`RTLD_LOCAL`) with `DataCodec` state transfer; old `.so` kept mapped until all C/UI callbacks drain | Signed AppBundle / Flatpak / system package |
| **Android Debug (`dist/android/`)** | Instantaneous `LpCssStylesheet` UI-Looper swap over `adb reverse` | Debug APK compartment reload via app-writable `codeCacheDir` (`setReadOnly()` per Android 14+ `dlopen` policy) in a dedicated isolated worker/JNI handle + `DataCodec` state transfer; falls back to labeled `adb install` + automatic `DataCodec` state restore on ABI edits | Play Store signed AAB/APK (**zero** dynamic native code download in release builds) |
| **iOS Simulator & Device (`dist/ios/`)** | Instantaneous `LpCssStylesheet` `MainActor` swap (+ Lean-interpreted `ViewPlan` patch) | **Simulator:** rebuild + fast `simctl` relaunch with automatic `DataCodec` checkpoint + scroll/route restoration (`< 2s` after compile). **Physical iOS Device:** labeled Xcode rebuild/reinstall + `DataCodec` state restoration (unless/until platform-evidenced JIT/interpreter entitlement is explicitly configured) | App Store signed `.ipa` (**never** conflates dev HMR with App Store Guidelines §2.5.2) |

> [!NOTE]
> **Explicit Labeling Rule:** Whenever an edit on iOS or a Class-5 ABI change on Android/Desktop requires a process restart + `DataCodec` state restoration rather than in-memory compartment replacement, `lakeport dev` labels the event `"state-restored-restart"` (never `"live-hmr"`), preserving honest metrics for gate `F07` ([implementation-roadmap.md L38](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation-roadmap.md#L38)).

---

## 5. `HostEpoch.reload`, `Session2`, and `Supervisor` Fail-Closed Admission Rules

### 5.1 Four-Tuple Ticket Admission, `UnknownOutcome` Preservation, and Host IME / Drag Deferral

Across the Lakeport stack, authority to mutate state or commit an asynchronous completion is governed by two tightly coupled monotonic epoch structures:

1. **Core / Wire2 `HostEpoch` & `Ticket`** ([`Lakeport/Core/Transition.lean` L5–L35](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-core/Lakeport/Core/Transition.lean#L5-L35), [`App.lean` L49](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/App.lean#L49)):
   ```lean
   structure Epoch where
     owner    : Nat   -- e.g. 42 (component / root owner identity)
     lifetime : Nat   -- incarnation counter upon unmount/remount
     reload   : Nat   -- strictly increments on every live code reload cut: reload' = reload + 1
     deriving Repr, DecidableEq

   structure Ticket where
     epoch   : Epoch
     request : Nat    -- per-epoch monotonic request serial
     deriving Repr, DecidableEq
   ```
   By kernel-checked `stale_ticket_denied` ([`Transition.lean` L32–L34](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-core/Lakeport/Core/Transition.lean#L32-L34)), after a reload cut increments `current.epoch.reload` from $r$ to $r + 1$, every late pre-cut ticket carrying `incoming.epoch.reload = r ≠ r + 1` evaluates `admitTicket current incoming pending = false`, guaranteeing **zero state mutation and zero emitted commands** (`commit_rejected_atomic`).

2. **`LakeportSession` `OriginId`, `Broker`, and `Supervisor` Cut Machine** ([`Ids.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Ids.lean), [`Broker.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Broker.lean), [`Supervisor/Kernel.lean` L166–L266](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/Kernel.lean#L166-L266)):
   - Every enrolled outbound command carries a unique 4-tuple `OriginId := ⟨session, route : RoutingEpoch, presentation : PresentationCommitId, index⟩`.
   - At `reloadStep` `.activate` ([`Kernel.lean` L235](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/Kernel.lean#L235)), the coordinator atomically switches binding to:
     $$b' = \{\, s.\text{binding} \;\text{with}\; \text{instanceId} := r.\text{candidate}.\text{instanceId},\; \text{route} := \langle s.\text{binding}.\text{route}.\text{value} + 1 \rangle \,\}$$
     recording `(s.binding.session, cut.nonce, id)` in `s.activations` so the same cut can **never activate twice**.
   - Every open pre-cut `OriginId` (`openOrigins s` at [`Kernel.lean` L16–L18](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/Kernel.lean#L16-L18)) is assigned an exhaustive, verified `Disposition` (`dispositionsOK` at [`Kernel.lean` L155–L161](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/Kernel.lean#L155-L161)):
     - **Undispatched pre-cut commands** (`!s.broker.handedOut.contains origin`) marked `.orphan origin` are withdrawn via `Action.withdraw origin` (`Broker.withdraw`) upon `activationAck`—never dispatched to the world.
     - **Handed-out read / idempotent commands** (`s.broker.handedOut.contains origin`) either `.rebind origin grant` (when `c.grants.contains grant` and the completion schema is preserved) or `.orphan origin` (discarding late physical responses at the broker gate with `0` state mutation).
     - **Handed-out non-idempotent mutating writes** (`IdempotencyClass.nonIdempotentWrite`, formalized in Doc 143 §2.2) whose completion has not arrived before an abort/timeout or incompatible schema cut transition via **`Broker.markUnknown`** ([`Broker.lean` L97–L102](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Broker.lean#L97-L102)) into `s.broker.unknown` (`Directive.unknownOutcome origin`). They are **never** silently forgotten and **never** falsely reported as cancelled; `reloadEpoch + 1` receives the explicit `UnknownOutcome` ledger entry for user/service reconciliation!

3. **Cut Invalidation & Host IME / Pointer-Drag Deferral:**
   - **Ordinary-Call Cut Invalidation:** By kernel-checked `ActivationSafety.ordinary_call_invalidates_cut` ([`CutInvalidation.lean` L74–L77](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/CutInvalidation.lean#L74-L77)), if any ordinary input, observer drain, or delivery call is admitted after `offered`/`loaded`, any stale partial `reload` cut is immediately cleared—preventing split-brain state checkpoints.
   - **Active IME Composition & Drag Guard:** Both `reloadStep .turnEnd` ([`Kernel.lean` L188–L189](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/Kernel.lean#L188-L189)) and `.activate` ([L233](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/Kernel.lean#L233)) explicitly require `!s.composing && !s.transient && s.hostIdle && s.observerQueueEmpty`. When a user is mid-IME composition (`compositionstart` on Web `DomRenderer` [L159](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/dom-renderer.mjs#L159), active `InputConnection` composing span on Android, or `markedTextRange != nil` on iOS) or mid-drag (`DragDropController` active pointer drag, `s.transient == true`), the host coordinator holds the prepared `loaded` candidate in staging and waits up to a bounded deadline (`quiesceDeadlineMs = 2000`, `maxBufferedEvents = 256`) for `compositionend` or `drop`/`dragend` before taking the cut—never tearing down an active CJK/dead-key composition mid-word. If the user is still composing after `2000ms`, activation remains peacefully deferred in `.loaded` until composition finishes (or until superseded by a newer `buildSeq`).

### 5.2 Atomic Cut Activation & Fail-Closed Rollback Sequence

```mermaid
sequenceDiagram
  participant Dev as "lakeport dev (SSE + Dual flock)"
  participant Host as "Persistent Host Coordinator + ViewMirror"
  participant Old as "activeLp2 (reload = r, READY)"
  participant Cand as "candidateLp2 (reload = r + 1, Isolated)"

  Dev->>Host: SSE event: code-update (buildSeq, wasmUrl, wasmSha256, migrationId)
  Note over Host,Old: Old epoch continues serving clicks/edits/animations without pause
  Host->>Host: Fetch wasmUrl + Verify SHA-256 + Check IME (!composing) & Drag (!transient)
  Host->>Cand: Instantiate fresh WebAssembly.Instance + lp2_init() (CallAuthority.effectsDenied)
  Cand-->>Host: LP2_OK (lifecycle = READY, 0 emitted effects)

  Note over Host,Cand: Quiesce at Transaction Cut n (<= 2000ms IME/drag guard)
  Host->>Old: Export canonical first-order state D_old via DataCodec (moduleEpoch = 2)
  Old-->>Host: Checkpoint bytes (LPDT v1) + Broker openOrigins snapshot

  Host->>Cand: Hydrate / Migrate D_old -> D_new + Check InvNew + Render initial Reply2 + LPST
  alt MigrationError, InvNew failure, LP2 trap, or non-empty rebuild effects
    Cand-->>Host: HydrateError / Trap / Policy Failure
    Host->>Cand: Quarantine & dispose(candidateLp2)
    Host->>Dev: POST /__lakeport_client_diag (status: "rejected-at-cut")
    Note over Host,Old: Fail-Closed Rollback: activeLp2 (reload = r) resumes buffered events with 0 data loss!
  else Candidate Validated (Reply2 + LPST + Dispositions OK)
    Cand-->>Host: Staged Reply2 + LPST (epoch.reload = r + 1)
    Host->>Host: Reconcile ViewMirror & DOM/Native Widgets in place + Swap bundle.css/.lpcss
    Host->>Host: Advance activeBinding.route = r + 1; withdraw unhanded orphans; keep UnknownOutcome writes
    Host->>Old: activeLp2.dispose("hmr-retired") -> LP2_DISPOSED
    Host->>Dev: POST /__lakeport_client_diag (status: "activated", reloadEpoch: r + 1)
  end
```

---

## 6. Canonical Per-Property Evidence & Qualification Ledger

In strict accordance with [docs/architecture.md §"Canonical evidence and agent context"](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L54-L66) and [08-decisions-and-counsel.md (`D09`, withdrawn L0–L4 ladder)](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md#L26), each core reload property carries its non-ordinal 7-field evidence record and explicit trust/implementation boundaries:

| Property ID & Summary Tag | 1. Exact Statement & Intent / Witnesses | 2. Subject, Revision & Target Artifact | 3. Checker Result & Transitive Axiom Closure | 4. Model vs Implementation Scope & Bridge | 5. Boundary, Scheduler & Environment Assumptions | 6. Empirical Evidence & Independent Oracle | 7. Exclusions, Unresolved Gaps & Owner |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **`HMR-01`** (`model-checked`, `host-tested` on single-epoch ticket gate) | Stale pre-cut tickets (`incoming.epoch.reload ≠ current.reload`) are deterministically denied (`admitTicket = false`), preserving exact prior state and emitting `[]` commands (`stale_ticket_denied`, `publish_rejected_atomic`). Productive witness: matching `reload + 1` ticket commits cleanly. | `Lakeport.stale_ticket_denied`, `Lakeport.publish_rejected_atomic` in [`Transition.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-core/Lakeport/Core/Transition.lean#L32-L92); Lean 4.35.0 pinned toolchain. | Checked (`lean -j1` exit `0`); axioms: `{}` / `{propext}` (`0` `sorryAx`, `0` `Lean.ofReduceBool`). | Pure `M0`/`M1` kernel theorem; runtime `boot.mjs` (`sameEpoch` [L23, L194](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/boot.mjs#L23)) and `LakeportSession.java` enforce matching epoch on `Reply2` frames. | Assumes host coordinator increments `reload` monotonically without `UInt32` wrap (`incrementWord 32` in [`Ids.lean` L23](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Ids.lean#L23-L36)). | Verified across 50 stale-press probes in `Report 133` (`P06`) and `11-state-composition` 29-audit corpus. | Multi-instance `Host2` live reload cut driver (`F07`) not yet wired end-to-end; owner: Lifecycle (`M6`). |
| **`HMR-02`** (`model-checked`, `qualifications-retained`) | Ordinary serving inputs/drains/deliveries invalidate partial reload cuts (`ordinary_call_invalidates_cut`); candidate `load`/`rebuild` steps under `CallAuthority.effectsDenied` emit zero external commands (`control_reply_no_effects`); handed-out uncompleted writes record `Broker.markUnknown` (`unknown`). | `LakeportSession.Supervisor` (`334` `Driver*` modules, [`CutInvalidation.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/CutInvalidation.lean), [`DriverTypes.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/DriverTypes.lean), [`Broker.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Broker.lean)). | Checked in [Doc 131](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/131-supervisor-driver-model-acceptance-with-qualifications.md#L20-L21) (`driver-public-audit-v3.json`, `449` subjects); axioms $\subseteq \{\texttt{propext}, \texttt{Classical.choice}, \texttt{Quot.sound}\}$. | Bounded pure `Supervisor` state-machine model; mechanical C/JS/Java bridge between `Supervisor.Driver` and `Entry2`/`lp2_shim.c` is **refinement-pending**. | Single-threaded serialized coordinator; bounded retry budgets (`Profile.valid`); cooperative physical cancellation of already-dispatched OS I/O. | `61/61` campaign v3 rows + `7/7` reviewer scenarios (`SC1..SC7`) + `16,400`-state property fuzzer (`0` law violations, [Doc 131 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/131-supervisor-driver-model-acceptance-with-qualifications.md#L23-L26)). | Retains `Report 131` `P2-1` (`SC3`/`SC6`/`SC7`/`X8`), `D4` `CutFrame` seam non-claim, and absorbing `Park.restartNeeded` recovery; owner: Session/Lifecycle (`M5a`/`M6`). |
| **`HMR-03`** (`model-checked`, `design-specified`) | `DataCodec` checkpoint payloads (`moduleEpoch = 2`) satisfy exact byte round-trip (`decodeCheckpoint_encodeCheckpoint`), and any `LawfulMigration` preserves `InvOld d → migrate d = .ok d' → InvNew d' ∧ Preserved d d'`. Negative witness: out-of-range old state returns `.error` and retains `activeLp2`. | `Lakeport.DataCodec.encoded_payload_roundtrip` ([`Payload.lean` L162](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-data-codec/LakeportDataCodec/Payload.lean#L162-L165)) + `LakeportStyle.Reload` specification (§4.2). | `DataCodec` checked in `DataCodec81` (`0` `sorryAx`, axioms `{propext, Quot.sound}`); per-app `LawfulMigration` checked by `lakeport dev` Phase 3 before `code-update`. | `DataCodec` byte-level round-trip proved in Lean; generated/handwritten `StateCodec` instances must appear in `*Laws.lean` audit list. | `payloadSize p ≤ 1,048,576`, `payloadDepth p ≤ 64`, `payloadWidth p ≤ 16`; fuel-bounded total `migrate`. | `DataCodec` independent Python/JS/Java cross-decoders verified; Experiment `11` count-preserving `≤ 10` migration (`8` ok, `11` rejected). | Runtime `lakeport dev` SSE server, `StateCodec` derive macro, and automated `F07` 20-edit browser/Android soak remain to be implemented; owner: Tooling/Lifecycle (`M6`/`M7`). |
| **`HMR-04`** (`host-tested` on `.lpcss` v1 & `LPST` v1 substrate; `design-specified` for SSE swap) | `.lpcss` v1 fail-closed parser rejects all malformed/truncated/trailing-byte stylesheets off-thread before UI commit; atomic swap preserves `EditText`/`<input>` identity, selection, IME composition, scroll, and $C^0$ `ValueAnimator` / FLIP continuity. | [`lpcss.py`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/lakeport_cli/lpcss.py), [`LpCssStylesheet.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/LpCssStylesheet.java), [`LakeportAndroidRenderer.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java), [`dom-renderer.mjs`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/dom-renderer.mjs). | Host Java/JS/Python code (outside Lean kernel; covered by deterministic round-trip `lpcss.verify` and host JVM/Node test suites). | Direct executable host presentation layer (`M5b`); zero application domain logic in CSS/renderer. | Browser CSS engine (`onload` semantics) and Android UI `Looper` single-thread serial execution; SHA-256 verified before swap. | `lpcss.verify` round-trip on every build + Android/iOS/Web cascade, `@keyframes`, `::before`/`::after`, and FLIP suites ([Doc 139](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md)). | Live SSE `/__lakeport_hmr` daemon loop and physical-device IME latency distribution under rapid CSS/code saves (`F07`/`F08`) pending measurement; owner: CLI/Platform (`M5b`/`M6`). |
