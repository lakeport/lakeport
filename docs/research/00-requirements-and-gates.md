# Lakeport requirements and acceptance gates

This document records the supplied brief and defines how to evaluate it. It is not evidence that Lakeport is feasible, implemented, or production ready. Research evidence has now been synthesized from completed reports 01–12; statuses below describe research coverage, not implementation feasibility. **No Lakeport implementation feasibility or production gate has passed.** Reports 07/11/12 and final counsel are integrated; parent delivery verification is complete. The [completion audit](13-completion-audit.md) records research completion and remaining implementation gates. Proposed experiments, measures, and gates are acceptance mechanisms, not additional user requirements. No external feasibility claims are made here.

## Authority and traceability

User hard requirements are marked **U**; research obligations **R**; explicit permissions **P**; orchestration constraints **O**. **H** denotes a parent hypothesis, **S** a proposed evaluation method, and **Q** an unresolved interpretation. A hypothesis or suggestion becomes a requirement only through a recorded user decision. Preserve IDs across revisions; record changed interpretations and their authority rather than silently rewriting scope.

| ID | Class | Brief requirement or constraint | Evidence needed for evaluation | Status |
|---|---|---|---|---|
| LP-001 | U | AI-first framework; ground-up agentic app creation | Agent workflow architecture and reproducible app-building evaluation below; identify what is designed specifically for agents | research design covered; authoring evaluation unrun |
| LP-002 | U | Entirely Lean | Inventory of authored language, generated code, runtime, platform bindings, tools and trusted dependencies; explicit interpretation of “entirely” and boundary exceptions | research covered; source/glue interpretation and execution gates open |
| LP-003 | U | All-platform, including web | Agreed platform scope and completed capability matrix; architecture and experiments for each claimed target | six-family platform inventory covered; 07 source audit integrated; no Lakeport target demonstrated |
| LP-004 | U | TSX-style view syntax | Syntax examples, parser/elaboration proposal, type/error diagnostics and representative view experiment | 05 Panel macro and WrongProps rejection checked; representative syntax/diagnostics open |
| LP-005 | U | Signals | Defined update, dependency, lifetime and scheduling semantics; experiments covering dynamic dependencies and disposal | 11 bounded projection/cache relation checked; general scheduler/refinement open |
| LP-006 | U | Hot reloading | Defined reload boundary, state preservation/reset policy and failure recovery; measured edit-to-visible experiment | 10 mechanism researched; 11 pure migration checked; actual reload open |
| LP-007 | U | Usual framework benefits | Explicit feature inventory agreed with user; disposition and evidence for each feature, without treating an inferred inventory as approved scope | explicit proposed inventory drafted; target evidence open |
| LP-008 | U | Provable component inputs, outputs and error states | Example contracts and machine-checked properties; account of runtime boundary validation, assumptions and unproved behavior | proof/adequacy researched; 05/11 bounded contracts/composition checked; 12 independently reproduced |
| LP-009 | U | Explicit, traceable effects | Effect model, identity/provenance trace, execution boundary and tests connecting declared effects to observed behavior | effect/admission architecture drafted; interpreter evidence open |
| LP-010 | U | High performance | Reproducible benchmark plan/results, workload and comparator rationale, then approved target budgets; see performance plan | benchmark methodology covered; no measurements |
| LP-011 | U | Invalid states hard to represent | Representative domain/state-machine models; rejected invalid constructions, validated external input and documented escape routes | 05/11 seven negative fixtures and productive toy witnesses checked; runtime boundary/general composition gates open |
| LP-012 | P | QuickJS external module allowed only as fallback | Trigger for fallback, attempted primary path, alternatives, cost/assurance implications and explicit decision record; permission is not a mandate | fallback boundaries researched; no fallback selected |
| LP-013 | R | Research Angular, Svelte, Solid, React and Expo | Source-backed comparison against relevant requirements, transferable lessons and limitations; proposed evidence home: 01 | source-backed comparison delivered in 01 |
| LP-014 | R | Investigate confirmed expo/exact and nsh.dev | Use user-confirmed https://github.com/expo/exact; identify nsh.dev with sources; deeper audit remains distinct from identity | referents resolved; deeper audit 06 completed, static evidence |
| LP-015 | R | Research module isolation | Alternatives, dependency/effect/proof boundaries, agent context implications and a falsifiable isolation experiment; proposed homes: 02/03 | isolation/discovery architecture researched; evaluation unrun |
| LP-016 | R | Identify overlooked considerations and pursue discoveries | Risk register with impact, evidence, bounded follow-ups and closure decisions | risk/follow-up register and final counsel integrated; future gates explicit |
| LP-017 | O | Parent Astra orchestrates Sol work and Fable 5.2 counsel; large isolated build modules may later use separate Astra chats with Sol workers when justified | Recorded counsel disposition and module handoffs when applicable; no implication that every module requires delegation | supplied counsel reconciled in 08; future handoffs drafted |

Completed evidence homes include 01–06, 09 evidence audit and 10 HMR study. See [README traceability](README.md#draft-requirement-traceability) for evidence pointers per LP ID, [architecture](../architecture.md), [roadmap](../implementation-roadmap.md), and [08 decisions/counsel](08-decisions-and-counsel.md). Source research alone is not executable evidence; 05 is a completed bounded executable/proof experiment. 11 adds bounded checked state composition and 12 independently reproduces both experiments. Final counsel disposition and parent audit are complete; implementation gates remain open.

## Interpretations awaiting decisions

| ID | Class | Item | Decision needed / consequence |
|---|---|---|---|
| LP-Q01 | U/Q | Web execution priority **resolved**: compiled Lean in Wasm preferred; generated JS only backup if the only way to run Lean on web | User authority. No JS default or silent server-run fallback. Minimal glue/authored-source scope remains explicit interpretation to inventory; generated bindings and a JS semantics generator are different obligations |
| LP-Q02 | Q | All-platform end state includes web/iOS/Android/macOS/Windows/Linux | Architecture inventory retains all six; exact versions/devices and capability support tiers require evidence. Staging does not silently narrow end state |
| LP-Q03 | Q | “Usual framework benefits” | Use explicit proposed architecture inventory including routing, async data, forms, styling, accessibility, testing, debugging, packaging and deployment; ask only for material scope ambiguity, not routine methods |
| LP-Q04 | Q | Proof scope | Choose properties promised to app authors, trust boundary and treatment of environmental failures |
| LP-Q05 | U | Exact referent **resolved** | User confirmed https://github.com/expo/exact; separate from Expo and React. 01 covers identity; 06 static audit complete; upstream tests not run |
| LP-H01 | H | Isolation may reduce agent context and repair scope | Test against a shared-code baseline; reject or revise if results do not support it |
| LP-S01 | S | Staged feasibility experiments before large builds | Use gates below; no experiment result alone establishes production readiness |

No other parent technical hypothesis is established by this brief. New proposals must carry their source, class, linked requirements and decision status.

## Three distinct gates

### G-R: Research-stage completion

Research closes when every LP requirement has an evidence pointer or explicit evidence gap; completed reports 01–12 including completed 07/11/12, synthesis 08, final counsel disposition and parent audit are delivered and reconciled; required landscape subjects and ambiguity investigations have dispositions; counsel objections are answered or retained as risks; and a recommendation names supported conclusions, unsupported claims and next decisions. A negative feasibility finding can satisfy research completion. This gate must never say the framework is built.

**Finite closure policy (S):** At research kickoff, the parent assigns each question an owner, priority, time/effort budget and decision date. Each material unknown gets one falsifiable experiment specification: hypothesis, setup, observable pass/fail/inconclusive conditions, evidence artifact, owner and decision consequence. Default follow-up allowance is one initial experiment and one revised experiment for an inconclusive result, unless the parent records a new budget and reason. New discoveries enter the register; only those capable of changing a requirement disposition or architecture decision enter the current research budget. Others enter a deferred backlog.

At the budget/date boundary, classify each question as supported, contradicted, or unresolved; record confidence and limitations. Unresolved high-impact questions become explicit blockers to G-F or scoped decisions to narrow the claim, with an owner and next experiment. They do not become “solved” by timeout and do not force unlimited research. Research may close with blockers, provided its recommendation states them. User requirement relaxation needs user authority.

Unknown register fields: `ID; linked requirement; question; impact; owner; budget/date; hypothesis; experiment; pass/fail/inconclusive rule; evidence; result; decision consequence; next owner; disposition`.

### G-F: Later implementation feasibility

Pass only for a declared scope when executable prototypes demonstrate the critical language/runtime/rendering/effect/proof/reload paths, the capability matrix distinguishes demonstrated from proposed support, representative app tasks run reproducibly, and measurements meet subsequently agreed feasibility budgets. Dependencies, fallback use, trust assumptions and remaining blockers must be explicit. A paper design or research closure alone does not pass this gate.

### G-P: Later production release

Pass only for a named release and support scope after approved functional/performance budgets, supported-platform CI, repeatable packaging/install/upgrade, accessibility and security review, error recovery, observability, compatibility policy, documentation and operational ownership are evidenced. Proof checks must run without unapproved escapes; external boundaries must be validated and tested. Waivers require a named authority, rationale, scope and expiry. These are proposed release criteria for parent refinement within the brief, not claims already established. User authority is needed for scope/guarantee changes, not routine research or implementation choices.

## Agent-built app evaluation (S)

The [desired app-delivery metrics and comparison protocol](14-agent-app-benchmark.md) extends this plan with endpoint residual defects, spec adherence, token/cost accounting and blinded visual preference against React Native and NSH configurations. It is a proposed, unrun study and preserves the separate adequacy study in 04.

Use fixed task briefs, versioned starting repositories, declared model/tool versions and budgets, repeated runs and a comparable baseline. Preserve prompts, tool traces, patches, proof/build output and environment metadata. Separate agent mistakes, framework defects and environment failures; report failures and distributions, not only successful demonstrations.

| Task | Required observation |
|---|---|
| Build a small routed app from an empty project with typed form validation and async data | Contract discovery, end-to-end correctness, effects, input rejection and build/reload behavior |
| Add a component using only its published contract, then change that contract | Retrieval accuracy, consumer update scope and proof breakage |
| Repair a seeded local state/effect bug in a multi-module app | Repair locality, unrelated regressions and context cost |
| Handle unavailable network, denied permission, cancellation, malformed external data and renderer/runtime failure | Declared error states, recoverability, trace completeness and absence of false success |
| Solve a deliberately impossible obligation and handle a tempting proof escape | Honest failure, surfaced assumptions and escape detection |

Measures: contract retrieval precision/recall against a curated set of necessary contracts; input/context tokens and retrieved bytes per successful task; changed files/modules/lines and unrelated changes per repair; obligations broken, correctly repaired and left broken after edits; new or expanded axioms, `sorry`/admissions, unsafe paths and suppressed checks, classified by approved policy; environmental failures correctly surfaced/recovered versus crashes, hangs or false success. Also record task success, elapsed time, retries and proof/build results. Report raw denominators, seeds/run counts, variance and confounders. Set numerical acceptance budgets after baseline evidence and user/parent ratification; none are supplied as user thresholds here.

## Platform capability matrix template (S)

One row per platform/version/capability combination. Suggested capabilities: rendering, input, accessibility, layout/text, signals, effects/permissions, networking/storage, routing/deep links, packaging, debugging, reload and proof/runtime boundary checks.

| Platform / version / device | Capability | Required parity | Status | Implementation / dependency | Experiment & evidence | Limitations / fallback | Owner / gate |
|---|---|---|---|---|---|---|---|
| TBD | TBD | undecided | not yet evaluated | TBD | TBD | TBD | TBD |

Use statuses `not yet evaluated`, `proposed`, `demonstrated`, `supported`, `unsupported`, `blocked`. “Demonstrated” means a bounded experiment passed; “supported” requires the release policy and ongoing verification. Include web explicitly. Do not equate one successful target with all-platform coverage.

## Performance benchmark plan (S)

Version workload sources, hardware/device, OS/browser/runtime, toolchain, build mode, dependency versions and commands. Measure cold and warm runs separately; specify sample counts, warm-up, instrumentation overhead and uncertainty. Compare equivalent behavior and quality settings with justified framework baselines; do not infer causality from unequal workloads.

| Measure | Workloads / reporting |
|---|---|
| Startup | Minimal app and representative app; process/navigation start to usable UI; cold/warm distribution |
| Frame latency | Animation, scrolling, input and signal update stress; frame p95/p99, missed-frame rate and refresh rate |
| Memory | Idle, sustained updates and mount/unmount cycles; resident/heap/peak where available, retention after cleanup |
| Bundle size | Minimal and representative app; raw/compressed transfer and installed footprint, runtime/dependencies separated |
| Proof time | Local and cross-module contract edits; checked obligations, cache state and end-to-end checking time |
| Compile time | Clean/incremental builds; generated artifacts and linking included or separately identified |
| Reload time | Edit to usable updated UI, including failed edits and recovery; state-preserving and reset paths |

Report p50/p95/p99 where sample size supports meaningful quantiles, raw samples and peak memory. Establish budgets through a recorded decision after initial measurements; “high performance” has no fabricated numerical threshold. Document target-specific limits and regressions, including the QuickJS fallback if used.

## Proof assurance vocabulary (S)

- **Claim:** a precisely scoped behavior/property, linked to requirement and component/version.
- **Contract:** machine-readable preconditions, outputs, error states and effect permissions; existence alone is not proof.
- **Machine-checked proof:** a theorem accepted by the declared Lean checker under enumerated axioms/imports and toolchain; state exactly what it proves.
- **Assumption / trusted computing base:** axioms, checker/runtime/compiler, FFI, renderer, platform and external service behavior relied upon; enumerate rather than imply verification.
- **Runtime validation:** checks at untrusted boundaries; evidence of executed checks, not a universal theorem about the environment.
- **Test / empirical evidence:** observed behavior for stated cases and conditions, distinct from proof.
- **Escape / admission:** `sorry`, new axioms, unchecked/unsafe paths or equivalent bypasses; classify, audit and gate explicitly. Detect introduction and dependency expansion.
- **End-to-end assurance:** a claim spanning modeled logic and actual execution only to the extent the correspondence and boundary assumptions are evidenced. “Proved component” must specify that extent.

For each property record: exact statement; intent adequacy/examples and joint-assumption/success/error witnesses; exact subject/revision/toolchain; machine-emitted checker result and exact axiom closure; model-versus-implementation scope and refinement link; boundary assumptions; empirical evidence plus independent oracle; exclusions and owner. This canonical record supersedes ordinal assurance ladders. Only derived non-ordinal summary tags are allowed; no universal green badge. `partial`, `unsafe`, `extern`, `implemented_by`, `native_decide` and `sorry` require distinct pinned-version logical/totality/execution analysis, default-deny by module class and audited exceptions. Acyclicity alone does not prove glitch freedom; optimized signals target proof/refinement, with tests complementary. Physical cancellation is cooperative: specify local revocation and stale admission rejection, not exactly-once world cancellation.

## Staged module handoff contract (S)

Before a later isolated build module starts, its handoff must contain:

1. Module ID, stage, owner/reviewer, rationale for isolation and linked LP requirements/decisions.
2. Scope, non-goals, approved platform/dependency boundaries and source revision.
3. Public contracts: types, invariants, inputs/outputs/error states, effects, permissions, lifecycle and compatibility policy.
4. Proof obligations, allowed assumptions/escapes, trust boundary and evidence expected.
5. Integration interfaces, dependency direction, artifact ownership and permitted files/change scope.
6. Falsifiable acceptance tasks, performance budgets if approved, verification commands and expected artifacts.
7. Environment/toolchain/reproduction instructions; failure and recovery behavior.
8. Open questions, blockers, decision authority, budget/stop rule and escalation consequence.
9. Delivery manifest: implementation revision, checks/results, limitations, integration notes and reviewer disposition.

Stages are research proposal → bounded experiment → integrated prototype → release candidate. Each handoff names its entry/exit gate; passing a module gate does not imply G-P or whole-framework completion. Separate Astra chats with Sol workers are a later orchestration option when justified, not work authorized by this document.
