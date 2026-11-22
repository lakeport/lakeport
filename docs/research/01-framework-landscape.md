# Lakeport: framework landscape and module lessons

Research date and access date for **every source below: 2026-11-10 (UTC)**. Research only; no framework implementation or native builds performed. Scope: Lean-authored, AI-first applications and framework, all platforms including web, TSX-like Lean views, signals, explicit effects, proof contracts, fast development. QuickJS is an optional compatibility module, not the default execution model.

## Findings and decision posture

**Inference:** Lakeport should investigate a small, host-independent semantic core before choosing a renderer. The strongest transferable ideas are Solid's owned reactive scopes, React's distinction between speculative computation and committed effects, Angular's explicit framework conventions and graph tooling, Svelte's syntax-aware lowering, Expo's platform lifecycle tooling, Exact's agent-facing observability, and NSH's separation of native graph from language frontend. These ideas can coexist; adopting an entire existing framework would import assumptions contrary to exclusive Lean authoring.

**Evidence:** Signals are converging as a primitive, not as a universal scheduling or UI architecture. The [TC39 proposal](https://github.com/tc39/proposal-signals) deliberately leaves effect scheduling to frameworks. [React's compiler](https://react.dev/learn/react-compiler/introduction) adds automatic memoization to React rather than replacing its model with Solid's. [Svelte runes](https://svelte.dev/docs/svelte/what-are-runes) are compiler syntax but drive runtime dependencies. Avoid the dated classifications “React has no compiler,” “Svelte has no runtime,” and “all signals behave identically.”

**Unresolved:** “Exclusively authored in Lean” must distinguish authored framework/application source, generated artifacts, foreign system libraries, and platform glue. A Lean source program still depends on a runtime and platform APIs. No reviewed source demonstrates an existing production Lean-only universal UI pipeline. This report does not establish browser code generation, native ABI feasibility, or mobile dynamic code policy compliance.

## Exact identification of the user's references

### `expo/exact`: a real project, separate from Expo's React Native stack

The exact path resolves to [expo/exact](https://github.com/expo/exact), not an inferred typo for Expo or an exact-alarm plugin. Its README describes Contract UI compiled to a plan, TypeScript or Rust data logic, a web DOM runtime and native runners; it explicitly disclaims API stability. Its agent interface includes tree, state, layout, clock and performance observations with source-linked diagnostics. These are author descriptions, not independently verified guarantees.

The [workspace manifest](https://raw.githubusercontent.com/expo/exact/94b8671f70fe2e25b307a40e7fce66dc27c9f802/Cargo.toml) confirms separate syntax/types/analyze/lower/CLI, plan, runner, kernel, route, host, JS and update crates. Presence of an Android or Windows crate is **not** evidence of complete platform parity. The [rules](https://raw.githubusercontent.com/expo/exact/94b8671f70fe2e25b307a40e7fce66dc27c9f802/rules/RULES.md) budget the active documentation set and distinguish CI-enforced from review-enforced constraints. This is unusually relevant to bounded AI context discovery.

Pinned snapshot: `94b8671f70fe2e25b307a40e7fce66dc27c9f802`, commit timestamp 2026-11-09T12:28:20Z, retrieved from the public GitHub commits API. Performance/startup statements in the README are project claims and targets, not Lakeport benchmarks. “Contract” here is a language name; it does not imply Lean-style machine-checked proofs. Remaining ambiguity: the user may intend a particular announcement or revision; the repository identity itself is clear.

### `nsh.dev`: Native Shell by Longbridge

The site identifies [Native Shell](https://nsh.dev/docs/), currently presenting v0.4.0; its linked [source](https://github.com/longbridge/nsh) is `longbridge/nsh`, Apache-2.0. It supports Rust, TSX, or mixtures, and advertises native platform views across mobile, desktop and web. Do not silently substitute the historically similarly named NativeShell project or assume this is a React Native wrapper.

[Architecture](https://nsh.dev/docs/architecture/): TSX uses Oxc, a JSX lowering pass, Rolldown and QuickJS bytecode; Rust applications link directly. A native reactive graph feeds a shadow tree/layout stage and batched host operations. Taffy performs layout. Engine work and main-thread native views are separated. This is an architectural description, not proof of absence of races or jank.

[Source inspected](https://github.com/longbridge/nsh/blob/ec8430f4910bb27670a39fc2e0355f26aa1d261a/crates/nsh-core/src/reactive.rs): a generic `Host` abstracts values/functions/equality/cleanup/context; graph nodes use arena generations, and comments describe Solid 1.9 scheduling. [Tests](https://github.com/longbridge/nsh/blob/ec8430f4910bb27670a39fc2e0355f26aa1d261a/crates/nsh-core/src/reactive/tests.rs) instantiate a plain Rust host. This source corroborates language-independent graph separation, but is not a correctness audit. Snapshot `ec8430f4910bb27670a39fc2e0355f26aa1d261a`, 2026-11-10T00:03:12Z.

[Reactivity documentation](https://nsh.dev/docs/reactivity/) explicitly credits Solid's model. [Development documentation](https://nsh.dev/docs/dev-server-and-debugging/) distinguishes Rust recompilation/restart from TSX HMR: unchanged components retain instances; edited component scopes reset; selected top-level state survives compatible initializers. **Inference:** this is a close architectural reference for optional foreign-language modules, but copying its TSX loop would not solve Lean hot reload.

[Signed packages](https://nsh.dev/docs/signed-packages/) contain TSX; Rust code remains in the host binary. Its runtime-update mechanism therefore does not demonstrate native Rust replacement or a Lean-only update solution. Its [performance report](https://nsh.dev/docs/performance-report/) includes hardware/workload/measurement boundaries; headless first-frame work, engine startup and application launch are distinct metrics. No measurements were reproduced here.

## Module comparison: semantics and execution

Cells describe common official paths, not every third-party integration. A dash means outside the layer's responsibility, not impossible.

| Module | Angular | Svelte / SvelteKit | Solid / SolidStart | React / React DOM | React Native + Expo |
|---|---|---|---|---|---|
| Syntax / compiler | TypeScript component metadata plus Angular templates; template compiler and type checking | `.svelte` markup/script/style; runes lower at compile time; Kit adds application conventions | JSX compiled into DOM operations and reactive bindings; components normally initialize once | JSX is element construction; reconciliation runtime; optional React Compiler memoization | React component model with native primitives; JS/TS transforms, native codegen for typed native interfaces |
| State | Writable/read-only signals, lazy memoized computed, RxJS interop | `$state`, deep proxies for suitable objects, `$derived`, stores | Getter/setter signals, memos, stores, resources | State snapshots, reducers, context, hooks; external stores via subscription snapshots | React state model; native state and SDK events add cross-runtime boundaries |
| Scheduling | Signal invalidation feeds framework view synchronization; zoneless notifications avoid broad async inference | Push invalidation / pull derivation; batched effect work after DOM updates | Synchronous graph propagation with update/effect queues, batching, owned scopes | Priority-sensitive, interruptible render; commit publishes changes; transitions distinguish urgency | React scheduling plus native render/commit/mount constraints and platform UI threads |
| Renderer / host | Primarily DOM; framework renderer abstraction is not a supplied universal native SDK | Compiler-generated DOM and server output; Kit adapters target deployment, not native widgets | DOM-oriented fine-grained bindings; server rendering; custom host work is separate | React DOM is one renderer; React core is not the DOM | Fabric shares C++ rendering infrastructure; native views and layout; web uses a separate host implementation |
| Navigation | First-party Angular Router, guards, resolvers, lazy loading | Kit filesystem pages/layouts/endpoints and load boundaries | Separate Solid Router; SolidStart integrates application concerns | Router/framework choice external to React core | Expo Router maps files to routes across Android/iOS/web; native stack behavior depends on navigation/host libraries |
| Platform SDK / FFI | Browser/Web APIs; native requires additional integration | Browser/server APIs; native requires additional integration | Browser/server APIs; native requires additional integration | Renderer and platform-specific libraries | RN native modules/components; Expo SDK and Swift/Kotlin Modules API; JSI is an interop mechanism, not free calls |

Sources for syntax/state/scheduling: [Angular templates](https://angular.dev/guide/templates), [signals](https://angular.dev/guide/signals), [zoneless](https://angular.dev/guide/zoneless), [effects](https://angular.dev/guide/signals/effect); [Svelte runes](https://svelte.dev/docs/svelte/what-are-runes), [derived](https://svelte.dev/docs/svelte/$derived), [effect](https://svelte.dev/docs/svelte/$effect); [Solid JSX](https://docs.solidjs.com/concepts/understanding-jsx), [fine-grained reactivity](https://docs.solidjs.com/advanced-concepts/fine-grained-reactivity), [batch](https://docs.solidjs.com/reference/reactive-utilities/batch); [React concurrency](https://react.dev/blog/2022/03/29/react-v18), [compiler](https://react.dev/learn/react-compiler/introduction), [external stores](https://react.dev/reference/react/useSyncExternalStore); [Fabric](https://reactnative.dev/architecture/fabric-renderer), [RN architecture](https://reactnative.dev/architecture/landing-page), [Expo Modules](https://docs.expo.dev/modules/overview/).

Navigation boundaries: [Angular Router](https://angular.dev/guide/routing), [Kit routing](https://svelte.dev/docs/kit/routing), [Solid Router](https://docs.solidjs.com/solid-router), [React application choices](https://react.dev/learn/creating-a-react-app), [Expo Router](https://docs.expo.dev/router/introduction/).

## Module comparison: the development and shipping system

| Module | Angular | Svelte / Kit | Solid / Start | React web | RN / Expo |
|---|---|---|---|---|---|
| Bundler / build graph | CLI application builder uses esbuild; Vite dev-serving integration; ESM/SSR/prerender paths | Svelte Vite plugin plus Kit build/adapters | JSX transform plus tooling such as Vite; Start is additional app infrastructure | Core prescribes no single bundler; framework or Vite setup supplies it | Metro with Expo configuration; native compilation is another build graph |
| Dev server / HMR | CLI coordinates serving, compiler and template/style replacement; scope is version-sensitive | Vite transport and Svelte-aware replacement; do not assume arbitrary closure migration | Solid Refresh compiler/runtime integration | Framework-specific Fast Refresh integration; core alone is insufficient | Metro/Fast Refresh; development client contains installed native capabilities |
| State preservation | Validate actual edit classes; template/style HMR is not arbitrary TS state migration | Validate rune schema, module and component edits separately | Refresh explicitly documents partial state preservation | Compatible component/hook edits may retain state; invalid boundaries reset | RN documents function component state retention subject to hook compatibility; mixed exports can force wider refresh/full reload |
| Build / distribution | Web assets, SSR/prerender deployment; external host operations | Kit adapters generate target-specific deployment output | Start/deployment adapter choices; core renderer is not a distribution service | Chosen framework generates static/server artifacts | Xcode/Gradle native binaries; Expo native generation/configuration; local or optional cloud build/submission services |
| Updates | Web deploy/cache invalidation; no universal native OTA module | Web deploy; service worker strategy separate | Deployment/cache strategy separate | Deployment and compatibility chosen by app framework | Update bundles must match native runtime versions; native capability changes require compatible binary |
| Testing | TestBed/component/service/harness support; current guide uses Vitest | Vitest/component testing and browser/E2E examples | Vitest and Solid Testing Library guide | App's unit/component/browser stack; proof is not supplied by JSX typing | JS component tests plus native/device E2E; mocks cannot validate native host behavior |

Evidence: [Angular builder](https://angular.dev/tools/cli/build-system-migration), [Angular testing](https://angular.dev/guide/testing), [Svelte Vite plugin](https://github.com/sveltejs/vite-plugin-svelte/blob/main/docs/config.md), [Kit adapters](https://svelte.dev/docs/kit/adapters), [Svelte testing](https://svelte.dev/docs/svelte/testing), [Solid Refresh](https://github.com/solidjs/solid-refresh), [Solid testing](https://docs.solidjs.com/guides/testing), [Vite HMR API](https://vite.dev/guide/api-hmr), [RN Fast Refresh](https://reactnative.dev/docs/fast-refresh), [RN testing](https://reactnative.dev/docs/testing-overview), [Expo workflow](https://docs.expo.dev/workflow/overview/), [Metro](https://docs.expo.dev/guides/customizing-metro/), [update compatibility](https://docs.expo.dev/eas-update/runtime-versions/).

**Evidence/inference distinction:** The selected guides establish mechanisms and documented limitations. The caution to test edit classes and schema changes is our research recommendation; it is not a claim that every framework fails them. HMR transport, component replacement, state migration, native code reload and production updates are five different modules.

## Reactivity semantics that Lakeport must make explicit

### Signals, diamonds and transactions

A signal is more than a mutable cell with subscribers. Specify dynamic dependency discovery, equality, derived-value caching, invalidation, evaluation order, transactions, async boundaries, cleanup, reentrancy, cycles, errors and observer visibility.

**Evidence:** [TC39](https://github.com/tc39/proposal-signals) targets lazy cached computed values and glitch-free computation while separating notification from effect scheduling. It warns that immediate rendering in synchronous reactions can expose incomplete application state. That is a proposal, not a shipped cross-framework standard.

**Illustrative experiment, not executed:** let `a = source + 1`, `b = source * 2`, `c = (a,b)`. Updating `source` must not publish `c` with new `a` and old `b`. Separately, setting independent `firstName` and `lastName` requires a transaction if observers must never see their intermediate combination. Correct diamond scheduling alone does not establish atomic multi-write state. Async suspension raises another issue: a resource completing after disposal or after a newer request must not publish stale results.

**Inference:** define committed versions and an observation relation before proving “glitch freedom.” A useful theorem is that every published derived result equals evaluation over one committed input version. State whether reads *inside* a transaction observe staged writes; whether failed transactions roll back; and whether cycles are rejected statically or diagnosed dynamically. A proof over a DAG cannot quietly be advertised as a proof over arbitrary dynamic graphs.

### Solid ownership is a resource model

**Evidence:** [createRoot](https://docs.solidjs.com/reference/reactive-utilities/create-root) introduces an owned context requiring disposal. Its documentation warns about unowned roots. [batch](https://docs.solidjs.com/reference/reactive-utilities/batch) defers downstream work, recomputes stale reads on demand and ends its batching guarantee at the first async suspension. The [fine-grained guide](https://docs.solidjs.com/advanced-concepts/fine-grained-reactivity) explains that ordinary dependency tracking is synchronous; reads in delayed callbacks are not automatically captured.

**Inference:** Lean should model lifetime explicitly: an owner token bounds signals, effects, native subscriptions and pending requests. Reference counting or garbage collection does not prove timely cleanup of an OS listener. Cancellation, disposal and idempotent cleanup belong in the contract, including disposal during a callback. NSH's generic graph is a promising source study for precisely these reentrant cases.

### Angular signals are integrated with views and dependency injection

**Evidence:** computed signals are lazy/memoized and dependencies follow actual reads; equality defaults to `Object.is`. Read-only exposure does not prevent deep object mutation. Template reads mark views for synchronization. [Effect guidance](https://angular.dev/guide/signals/effect) prioritizes derivation over state copying and distinguishes view/root execution and lifetime. [Zoneless](https://angular.dev/guide/zoneless) uses explicit notifications rather than treating all async completion as evidence of state change.

**Inference:** export immutable Lean values and distinct read/write capabilities. Do not infer that a signal graph eliminates all view work. Angular's useful AI lesson is discoverable conventions and context-aware framework tooling, not decorators as a requirement.

### Svelte shifts work; it does not eliminate runtime semantics

**Evidence:** runes are compiler-recognized syntax. Derived dependencies are tracked at runtime; invalidation is pushed and recomputation pulled. Current docs even distinguish compiler-transformed `await` in an expression from an `await` hidden in a called function. Effects run in the browser after DOM updates in batched microtasks, with teardown; they are not SSR effects. These details matter more than the slogan “compiled framework.” [Runes](https://svelte.dev/docs/svelte/what-are-runes), [derived](https://svelte.dev/docs/svelte/$derived), [effects](https://svelte.dev/docs/svelte/$effect).

**Inference:** Lean syntax can lower static view structure and explicit bindings while retaining a small graph runtime. Avoid semantics that depend on whether equivalent computation was inlined versus extracted unless elaboration makes that distinction visible. Typed TSX-like sugar should elaborate to ordinary inspectable Lean terms, with source ranges preserved through optimization.

### React concurrency is a consistency and responsiveness design

**Evidence:** [React 18's dated design explanation](https://react.dev/blog/2022/03/29/react-v18) describes interruptible rendering that may pause or abandon work before commit. This is not a promise of parallel execution on CPU cores. Render purity is essential because work may repeat. [useSyncExternalStore](https://react.dev/reference/react/useSyncExternalStore) provides snapshot/subscription integration and documents consistency handling when an external store changes during transition work. The [compiler](https://react.dev/learn/react-compiler/introduction) reduces unnecessary recomputation through automatic memoization; comparing solely with unoptimized React can mislead.

**Inference:** Lakeport need not reproduce Fiber to borrow the invariant: computation can be discarded; effects become observable only at an explicit commit boundary. Fine-grained updates still need an urgency policy when a huge dependency subgraph competes with typing. Proofs of pure view functions do not prove scheduling responsiveness or native frame time.

## Expo is platform tooling as well as framework composition

Expo is not a replacement signal implementation or renderer. It composes React Native with SDKs, configuration/native generation, Metro development workflow, routing and optional hosted services. Its [workflow guide](https://docs.expo.dev/workflow/overview/) explicitly allows using only selected Expo tools. [Modules API](https://docs.expo.dev/modules/overview/) supplies native views/capabilities in Swift/Kotlin; [Router](https://docs.expo.dev/router/introduction/) supplies route conventions. [Runtime versions](https://docs.expo.dev/eas-update/runtime-versions/) express binary/update compatibility.

**Inference:** Lakeport's equivalent platform layer needs a target matrix, manifests/permissions, asset handling, generated bindings, signing, reproducible builds, symbolication, crash collection, install/launch/test automation and update rollback. Proving UI functions leaves this operational surface unresolved. Treat optional QuickJS packages as foreign effects with codecs, capabilities and compatibility metadata; do not make their interpreter the normal way Lean views run.

## What the ecosystem actually agrees on

| Evidence and date | Supported conclusion | Scope / bias / what it cannot establish |
|---|---|---|
| React Native team, [2024-06-25 framework guidance](https://reactnative.dev/blog/2024/06/25/use-a-framework-to-build-react-native-apps) | Recommends a framework for new RN apps, and names Expo as its recommended community option at publication | Maintainer recommendation for RN, not an independent comparison of all universal frameworks; explicitly continues non-framework support |
| [State of JS 2024 results](https://2024.stateofjs.com/en-US/libraries/front-end-frameworks/) and [methodology](https://2024.stateofjs.com/en-US/about/), published 2024-12-16 | React has broad professional usage in respondents; Svelte receives strong positive opinions; Solid's respondent footprint differs | Open participation, optional questions, social/mailing-list recruitment and framework promotion; organizers explicitly reject representativeness of the whole ecosystem. Historical evidence, not a November 2026 census |
| [State of JS 2025 results](https://2025.stateofjs.com/en-US/libraries/front-end-frameworks/) and [methodology](https://2025.stateofjs.com/en-US/about/), published 2026-02-03; 13,002 responses collected 2025-09-24 through 2025-11-10 | Newer primary survey evidence reports stable usage rankings and highlights Solid's high satisfaction among a smaller respondent group | Usage means respondents having used a framework, not installed market share. Optional questions, previous-survey mail/social recruitment and community promotion create selection bias; satisfaction, awareness and usage have different denominators. No universal winner or population margin of error follows. Added after [independent audit C01–C02](09-evidence-audit.md#decision-driving-claim-ledger). |
| TC39 signals proposal, live source accessed 2026-11-10 | Multiple framework perspectives are converging on common reactive primitives | Proposal/champion perspective; neither universal effect semantics nor proof that signals beat every alternative |
| React's current [app guidance](https://react.dev/learn/creating-a-react-app) | Application frameworks supply routing/build/server integration absent from a bare renderer | React team's own architectural preferences; not evidence everyone wants full-stack React |
| [js-framework-benchmark source](https://github.com/krausest/js-framework-benchmark), live access | Reproducible focused DOM operation benchmarks are available | Table/list microbenchmarks, implementation and keyed/non-keyed choices; cannot settle native UX, accessibility, startup, AI edit success or maintenance |

**Synthesis/inference:** there is evidence for separating primitives from application infrastructure, demand for shorter development loops, and substantial adoption of multiple architectures. There is no credible source-backed universal winner here. Professional use reflects ecosystem availability and migration costs as well as technical fit. Satisfaction is not a runtime measurement. Exact and NSH are too recent/fast-moving in this investigation to infer ecosystem consensus from launch attention.

## Proposed Lakeport module boundaries — research hypothesis

This is a decomposition to test, not an implementation commitment.

```text
Lean source + TSX-like syntax
  -> parser/elaborator -> typed component declarations + proof obligations
  -> canonical view/binding IR + source/symbol map
  -> target lowering -> browser host / Apple host / Android host / desktop hosts

Pure model + transition functions
  -> owned signal graph -> transactional scheduler -> committed view operations
  -> explicit effect requests -> capability interpreter -> typed result events

Development coordinator
  -> dependency graph + incremental compile + diagnostics
  -> versioned patch + state migration check -> commit or explained restart

Agent interface
  -> context index + contracts + symbols + source-linked semantic tree
  -> controlled clock + action protocol + traces + performance observations

Distribution coordinator
  -> manifest + assets + ABI/runtime fingerprint + signatures + target packages

Optional QuickJS module
  -> versioned foreign-value codec + capability/effect boundary
  -> no ambient mutation of Lean state; no proof claims about foreign internals
```

| Boundary | Candidate contract to investigate | Explicit limitation |
|---|---|---|
| Component | Input refinement, output events, allowed errors, required capabilities | Typed props alone do not prove intended behavior |
| Model transition | Precondition implies state invariant after success; explicit failure preserves stated invariant | Must account for cancellation and partially completed foreign operations |
| Reactive scheduler | Consistent committed reads, valid dependency edges, disposal prevents future publication | Fairness/termination needs assumptions; runtime-sized graph cost remains |
| Effect interpreter | Every request has stable cause ID, typed result, capability and lifecycle owner | An FFI declaration cannot verify the OS or network peer |
| Host adapter | Valid operation sequence, identity/parent constraints, ordered acknowledgments | Native layout/text/accessibility remain trusted or separately tested |
| HMR | Patch compatibility, migration preserves invariant, one local epoch revocation rejects stale callbacks | Physical cancellation is cooperative; remote effects can already have occurred. Type checking new code does not establish compatibility with live state |
| Agent discovery | Bounded module summaries with canonical symbols, imports, contracts and examples | Compact context can omit essential assumptions unless dependency closure is explicit |

**AI-first implication:** generated context should be a queryable artifact of elaboration, not a manually curated mega-document. Start from the requested symbol, return its public contract, relevant capabilities, direct dependency boundaries, representative error traces and executable examples. Preserve source-to-runtime identities for nodes and effects. Measure agent repair success and tokens consumed, not just human syntax brevity. Exact's small operation vocabulary is a useful hypothesis; ten operations is not an empirically established optimum for Lean.

## Priority experiments and follow-on investigations

All experiments below are **proposed, not run**. Do not turn this research note into a production framework.

| Priority | Experiment / investigation | Evidence or acceptance criterion | Why it can change the architecture |
|---|---|---|---|
| P0 | Define Lean-only authoring boundary and browser execution route | Inventory generated/foreign artifacts; show a minimal independently inspectable path to DOM and native API calls | If the normal path requires JS authoring or runtime evaluation, it violates the premise |
| P0 | Specify a pure reactive reference machine | Diamond, dynamic branch, nested batch, equality, cycles, disposal, callback reentrancy and stale async completion cases | Establishes what proof statements actually mean before optimizing |
| P0 | Trace NSH graph implementation and tests at pinned revision | Map queues, owner disposal, arena generations and reentrant host calls to written invariants | Shared host-independent semantics are directly relevant, but unsafe host access deserves scrutiny |
| P0 | Investigate Exact's compiler/plan and agent protocol | Read syntax/analyze/lower/plan/runner boundaries, error IDs, deterministic clock, test fixtures; separate assertions from enforced tests | Could reveal a better AI-oriented IR/inspection protocol than copying JSX evaluation |
| P1 | Design hot reload state compatibility on paper | Edit matrix: text/style, function body, added signal, changed type/refinement, changed capability, deleted owner, outstanding request | Tests whether full native code swapping is necessary or typed view-plan replacement suffices |
| P1 | Lean syntax/elaboration feasibility study | Diagnostic source ranges survive desugaring; contract discovery works on elaborated declarations | A pleasant syntax without tool-readable semantics undermines the primary AI consumer |
| P1 | Host semantic conformance corpus | Inputs/IME, focus, accessibility tree, scrolling, lists, navigation restoration, async errors | Native fidelity and browser accessibility need more than layout parity |
| P1 | Benchmark methodology design | Cold process launch to usable frame; input-to-present p50/p95/p99; allocation/RSS; edit-to-verified latency; same content/targets | Prevents confusing engine microbenchmarks with user experience |
| P2 | Distribution/update contract | Runtime fingerprint, signature, rollback and state-schema compatibility; distinguish dev patch from shipped update | Expo and NSH show this is separate infrastructure, not an HMR feature |
| P2 | QuickJS fallback isolation | Resource limits, codec failure, cancellation, capability denial, trace provenance | Compatibility must not silently expand the proof boundary |

Open questions: should signals be graph identities in `IO`, a declarative pure graph, or an indexed effect DSL? Can dependencies be statically declared while preserving useful dynamic branches? What is the minimal trusted runtime? Which error states must be exhaustively handled by a component? Can proof-carrying component metadata remain cheap to load? What constitutes observable equivalence between DOM and native controls? Which platform differences are intentional capabilities rather than portability failures? What guarantees survive optimization, foreign callbacks and release-mode proof erasure?

## Evidence ledger and limitations

All links in the report are primary project documentation/source or primary survey data. Access date is 2026-11-10 throughout; live documentation may change. Historical publication dates are specified where available; no publication date is inferred from a crawler timestamp.

| Group | Evidence inspected | Confidence / follow-up |
|---|---|---|
| Exact | Public repo README, pinned workspace and rules; GitHub public commit metadata | High identity confidence; partial source architecture study; no builds or performance reproduction |
| NSH | Site, architecture, reactivity, Rust authoring, dev loop, signed packages, performance report; pinned graph source/tests and workspace | High identity/module confidence; documentation claims partly corroborated by source; no full source audit or platform verification |
| React | Official concurrency article (2022), current compiler/app/external-store docs | Strong documented model; historical concurrency explanation is not a complete current scheduler specification |
| Angular | Official templates, signals/effects, zoneless, CLI builder, router/testing | Strong documented behavior; older “effects always run asynchronously” summaries can conflict with current context-specific timing; pin release before experiments |
| Svelte | Official runes/derived/effect, Kit routing/adapters/testing, official Vite plugin config | Strong hybrid compiler/runtime evidence; legacy Svelte 4 descriptions must not be generalized to Svelte 5 |
| Solid | Official JSX/reactivity/batch/root/router/testing and Refresh source repository | Strong ownership/batching evidence; refresh explicitly has partial preservation, not a general migration theorem |
| RN/Expo | Official Fabric/architecture/refresh/testing, Expo workflow/modules/router/Metro/runtime docs; 2024 maintainer recommendation | Strong division of responsibilities; architecture landing page retains historical rollout language, so do not use it alone to date defaults |
| Consensus | State of JS 2025 results/methodology (published February 2026), 2024 historical context, TC39 proposal, benchmark source | Scoped self-selected survey evidence only; no synthesized 2026 market-share numbers or performance leaderboard. Newer published evidence checked in independent audit 09. |
| Lean | [Official FFI entry](https://docs.lean-lang.org/lean4/doc/dev/ffi.html) now redirects to reference links | Evidence of documented FFI, not a universal UI solution; deeper current reference/ABI and browser research still required |

Retrieval notes: a guessed NSH `/docs/dev-server/` URL failed; the site's actual navigation resolved `/docs/dev-server-and-debugging/`. A guessed testing URL and a guessed Lean reference URL were inaccessible via the web tool; no conclusions rely on their missing contents. Source inspection used public read-only HTTP requests, no project execution. No bare-metal access, native device interaction, unrelated edits, commits, PRs or external writes were performed.
