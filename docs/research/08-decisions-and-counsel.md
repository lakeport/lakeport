# Decisions and counsel — draft synthesis

Pre-1.0 authority: [214 unfreeze plan](../implementation/214-pre-release-unfreeze-plan.md).
Historical interface freezes and no-host-edit dispositions below are superseded.
Kernel statements, boundary safety and evidence/trust distinctions remain required.

2026-11-10. Sources are completed reports 00–12 and the supplied consultation record. This is substantive design counsel, not completed implementation research. Completed 07/11/12 are integrated. Audit 13 records research completion with explicit future gates. Decisions below distinguish user authority (U), recommended design (D), and unresolved experiment (X). Routine research/implementation choices stay within parent authority; scope/guarantee changes require user authority.

## Decision ledger

| ID / authority | Disposition and rationale | Alternatives / consequence / evidence |
|---|---|---|
| D01 U | Exact is **expo/exact**, not a React typo; preserve separate Expo research | [01 identity section](01-framework-landscape.md#exact-identification-of-the-users-references); deeper source audit 06 completed, static evidence |
| D02 U | Compiled Lean in Wasm preferred for web; generated JS only backup if it is the only viable way to run Lean on web | 02 browser evidence motivates audit, not automatic adoption. No JS default, no silent remote/server execution. 07 identifies route limits and unrun W0–W6 gates |
| D03 D/X | Lean-authored app/core semantics; explicit generated artifacts and minimal host glue inventory | Literal every-layer Lean not established by current dependencies. Source/glue boundary remains explicit interpretation; do not silently weaken LP-002. [02 §1](02-lean-platform-feasibility.md#1-define-all-lean-before-selecting-a-backend) |
| D04 D | Pure contracts/transitions and typed command descriptions; audited interpreters hold authority | Direct IO remains interpreter implementation detail. [03 A1–A4 and effect section](03-proof-agent-architecture.md#deterministic-core-and-capability-effects) support separation, not verified foreign effects |
| D05 D | Dynamic transactional signal reference plus optimized Lean refinement | Acyclicity alone insufficient; atomic observations/scheduler correctness distinct. Static-only or tests-only alternatives change guarantees. [01 reactivity](01-framework-landscape.md#reactivity-semantics-that-lakeport-must-make-explicit), [03 signals](03-proof-agent-architecture.md#signals-formal-semantics-before-implementation) |
| D06 D/X | Semantic view API with Lean TSX-style elaboration, source mapping and agent index | Not TypeScript compatibility. 06 motivates versioned validated plans; 05 checks one Panel macro, not a renderer or full TSX surface. [02 §5](02-lean-platform-feasibility.md#5-tsx-style-lean-and-developer-tooling) |
| D07 D/X | Versioned native/Wasm ports; native controls first experiment for text; all platforms retained | Custom rendering remains alternative with substantial text/a11y duties. Runtime portability alone is not UI support. [02 §4](02-lean-platform-feasibility.md#4-native-platforms-separate-runtime-portability-from-ui-completeness) |
| D08 D | Typed migration/rejection/reset, per-code-version graph and owner generations; persistent-session plan patch plus gated compiled-instance/worker replacement | No arbitrary closure casts, no universal state preservation. New proof/migration required per relevant edit. [10 HMR protocol](10-hot-reload-design.md#4-proposed-replacement-protocol-and-proof-boundary) |
| D09 D | Canonical per-property evidence record; exact assumptions/revision and bounded context closure | Replaces ordinal assurance ladder, not factual theorem categories. [03 discovery](03-proof-agent-architecture.md#machine-readable-contract-discovery-proposal), [04 governance](04-specification-adequacy.md#primarily-agentic-governance) |
| D10 U/D | QuickJS optional isolated compatibility port only | Not default web route, renderer or proof mechanism; instantiate only for concrete primary-path gap. [02 §7](02-lean-platform-feasibility.md#7-optional-quickjs-escape-hatch) |
| D11 D | Execution feasibility and agent-authorability first, small semantic kernel next, fan-out after stable interfaces/tests | No separate large build chats started during synthesis. Future handoffs follow user-requested Astra/Sol pattern where justified |
| D12 D | Benchmark before proposing budgets; no universal framework winner | 01 consensus sources are scoped; no market/benchmark superiority inference. Numeric gates in source reports remain suggestions, not adopted requirements |

## Fable consultation disposition

The following is the supplied reasoned counsel and parent challenge record, **not externally sourced fact or an independent experiment**.

- Initial **L0–L4 ordinal assurance ladder: WITHDRAWN** after parent objections. Do not revive it in diagrams, badges, schema or release marketing. The final canonical record is: statement; intent adequacy/witnesses; exact subject/revision/toolchain; machine-emitted checker result and axiom closure; model-versus-implementation and refinement link; boundary assumptions; empirical evidence plus oracle; exclusions. Derived non-ordinal tags are allowed only as summaries with accessible underlying evidence.
- **Reactive objection accepted:** graph acyclicity does not establish glitch freedom. Transaction observations and scheduler correctness are separate, dynamic graph changes need semantics, and reload produces a graph for each code version. Optimized Lean signals target proof/refinement. If optimization proof fails, evaluate proved reference performance before proposing a tested-only guarantee change to the user.
- **Trust objection accepted:** `partial`, `unsafe`, `extern`, `implemented_by`, `native_decide`, `sorry` are not equivalent. Separate totality/logical use, axiom trust and execution correspondence; verify exact pinned-version behavior and transitive dependencies. Default-deny by module class plus audited exceptions; no all-platform ban on FFI. Upstream compiler/runtime/C chain and project-owned JS-generator obligations remain named.
- **Reload objection accepted:** guarantees are per code version; migration theorem or explicit rejection/reset replaces arbitrary closure compatibility. Old request admission must fail after revocation/generation switch. Physical cancellation remains cooperative.
- **Adequacy objection accepted:** kernel cannot validate natural-language intent. Freeze intent/examples, use independent challenge, require joint assumption and productive success/error witnesses, and reject all-error implementations that exploit weak contracts. Independent agreement still has common-mode risk.
- **Illustrative thresholds rejected as authority:** 1 MB, 2× vanilla and 1 s latency were examples, not approved budgets. Source report 02's numerical spike gates likewise remain proposals, not selected product thresholds. Measure baselines and record proposed budgets.
- **Sequence accepted as design counsel:** execution feasibility plus agent authorability, small semantic kernel, then fan-out only with stable Lean interfaces and conformance tests. Future large isolated builds may use separate Astra top-level chats with Sol workers as the user requested; this task starts none.

## Reconciliation of completed reports

| Source inconsistency / risk | Canonical disposition in this synthesis | Follow-up |
|---|---|---|
| 00 says all requirements not evaluated and Exact ambiguous | Research evidence now mapped; implementation feasibility remains unestablished. User resolves Exact; web priority resolved under LP-Q01 | Updated 00 and README traceability |
| 01 HMR row says old effects “cancelled exactly once” | Interpret only one local revocation/disposal transition; cooperative physical cancellation, stale admission rejection, unknown remote-write outcome | Architecture M1/M6; Parent corrected 01 wording; resolved |
| 02 lists Lean-only “levels” and reload levels | These describe distinct source scopes/mechanisms, not an assurance ranking or adopted user scope. Wasm priority overrides any apparent JS/server default | 07 source audit integrated; retain glue interpretation and W0–W6 explicitly |
| 03 proof tiers/discovery `tier` field | Replace ordinal presentation in final exported schema with property records and non-ordinal summaries; theorem kinds may remain descriptive | Parent corrected category versus ordinal-tier wording; resolved |
| 03 suggests tests/refinement choices; possible tests-only reading | Proof/refinement is optimized-runtime target; tests complement it. Unproved optimization triggers reference measurement then explicit guarantee decision | F03 |
| 04 says Q01/Q05 unresolved and proposes parent/user ratification broadly | User has settled web priority and Exact; source/glue interpretation remains. Routine methods need no extra user approval; only scope/guarantee changes do | Parent corrected stale authority entries; resolved |
| Sources have live docs and mixed evidence; 05 ran, runtime/agent studies did not | Inherit source limits, pin toolchain/snapshots at experiment entry, never promote documentation into Lakeport capability | F01–F10 |

## Research closure and open evidence

Completed 07/11/12 and final counsel are reconciled. Audit 13 records G-R research completion, with parent delivery verification complete, while retaining named implementation feasibility/release gates. G-F and G-P are unpassed for every platform. See [finite register](../implementation-roadmap.md#finite-high-priority-follow-up-register) for decision-changing questions, owners, experiments, outcomes, consequences and stopping rules; [architecture](../architecture.md) for module obligations and platform inventory.

## Additional Fable review dispositions

- **Accepted:** one canonical first-order M1 domain store, roots as projections and derived caches non-authoritative; 11 checks this bounded model; 12 independently reproduces it, without proving runtime enforcement. M0 owns IDs, epochs, generations and lifetime types. Define portable data and named handlers before 1.0 acceptance; no closure serialization.
- **Accepted:** split M5 into protocol/Lean reference host and thin patch/event backends, keeping core diff/decisions Lean. Add M12 SSR/hydration. Native-control ports need substantial continuing maintenance.
- **Adapted:** minimal machine-generated M7 evidence/context export starts alongside M0, then grows after measured failures. Checked counter, async stale-reply, keyed-list, form, migration and export samples plus cold-agent repair measurements precede fan-out; 05 does not complete this set.
- **Accepted:** 10’s persistent-session HMR target and edit matrix replace restart-first framing. Conditional compiled-instance/worker replacement needs isolation evidence, while full restart remains labeled unsupported fallback. Receipts cover dev/prod semantics; specialization adds refinement. Auto-migration requires checked conditions and may fail changed refinements.
- **Accepted:** single-thread core by default, explicit background commands, causal ordering where needed rather than universal total order, per-signal observer congruence, observational snapshots rather than mandatory copies, precommit rejection and postcommit irreversible effects. Pointer identity requires pinned immutable-runtime justification. Intern/share metadata; synchronous gesture/text/IME/default-action/animation paths retain explicit traceable contracts. 07 selects a threadless main-thread experiment baseline; worker placement still requires deadline/isolation evidence.
- **Adapted:** early web/desktop/mobile link gates preserve all-platform scope; parent chooses routine order. Wasm viability is assessed before JS fallback across offline execution, browsers, ABI/resources/input/CSP/conformance and declared provisional budgets. One failed specimen/fork does not rule out compiled Lean routes; retain stock 4.35 versus specimen 4.34 distinction as researched in 07; actual runtime evidence remains pending.
- **Rejected as user requirement:** Fable’s “provable performance” reading. The brief asks high performance and correctness, not wall-clock proofs. Optional cost-model theorem targets are useful design proposals alongside measured latency/memory, not a guarantee downgrade or added requirement.
- **Rejected as necessary approval issue:** TSX-style Lean-embedded syntax is a reasonable interpretation, not TypeScript compatibility. Routine sequencing and design revisions are parent-owned; scope/guarantee reductions remain user-owned. This is research architecture/strategy, not authorization or evidence of a production framework.

09’s 29-claim review is integrated: 01 now includes State of JS 2025; 02/03 distinguish dedicated native axioms since 4.29 from removal of Lean.trustCompiler in 4.35; 04 corrects CHARME venue. The cancellation, category/tier and stale authority wording were also corrected by the parent. These factual items are resolved, not implementation blockers. 05’s ten audits cover only named declarations; 06’s complete blob verification establishes pinned byte correspondence, while the source audit remains static and tests unrun.

## Final Fable counsel and activation decisions

The final supplied counsel accepts the earlier semantic blockers and reports no high finding; this is reasoned counsel, not new executable evidence.

- **Accepted with strict policy:** candidate activation requires successful elaboration and current checked receipts for all applicable promised properties in its affected/transitive deployed closure, plus migration, admission, epoch and capability checks. Unaffected modules may reuse still-valid exact-subject receipts. Missing/stale evidence or `sorry` cannot activate claims carried by the candidate. Failed or slow proof retains the previous checked epoch and diagnostics. Plan edits use an already proved interpreter/validator or recheck affected obligations. This preserves the user's correctness goal; proof latency is to be measured, without a numeric promise.
- **Rejected as default:** optional unproved/`sorry` development activation. It would silently weaken the chosen correctness policy.
- **Adapted native HMR:** supported plan edits run through the same Lean-authored typed-plan interpreter in an on-device compiled Lean runtime. Compiled behavior replacement needs actual platform/loader/signing evidence; otherwise use a labeled rebuild/restart with validated state retention where possible. A native Wasm runtime is only an optional experiment, not a selected dependency. No categorical claim that iOS forbids every form of native code loading is adopted.
- **Accepted boundary:** any development-substrate divergence must be labeled, carry separate executable trust/conformance evidence and transfer no proof receipt implicitly. Tethered execution is not selected and cannot satisfy local client execution. Source/state protocol design is not native-loader evidence.
- **Retained future gates:** stable named slot keys before 1.0 acceptance; explicit cycle, equality and observer-congruence semantics; full authoring/sample corpus, IME/native and cold-agent evidence. These are designed but unevidenced beyond the bounded experiments.

07 supports this disposition with source identity only: 12 cached files match the pinned LeanUI source; no build/browser result follows. Investigate coherent fork 4.34, coherent upstream 4.35, conditional `MEMORY64=2` lowering and true wasm32 rebuild under W0–W6 before any last-viable-route application-JS investigation. Substantial adapters, synchronous fixed Lean-authored declarative host policies, isolation and per-edit limitations remain explicit.

## M7 import execution boundary — implementation evidence

The proposed counsel rule that importing finished Lean artifacts runs no user
code is withdrawn. It was not an adopted architecture guarantee. The compiled
[probe 30](../implementation/30-discovery-api-probe.md) executes a harmless
registered initializer with extension loading enabled; disabling extensions
changes the available recorded axiom metadata. Neither mode is a sandbox for
untrusted `.olean` data. Export is trusted-artifact ingestion; offline bundle
query and verification must not import Lean artifacts or execute their code.

Before M7 schema acceptance, test private visibility with extension loading disabled
and an independent body-based axiom traversal. Hidden-body stubs must never be
reported as genuine axioms; unavailable bodies remain explicit frontiers.
Extension-provided axiom metadata is recorded artifact evidence, not independent
kernel replay. Bind actual import visibility, initializer flags, trust level and
resolved artifact/library identities. The probe does not characterize every
initializer class or establish full transitive artifact coverage. A verifier
checks bundle integrity and declared closure rules, not exporter fidelity by
itself. This decision retains the existing build/metaprogram trust boundary and
the separate runtime-correspondence obligations.

## Reactive transaction launch disposition

[Implementation handoff 32](../implementation/32-reactive-transaction-handoff.md#parent-launch-disposition-after-fable-review)
records the adopted Fable counsel and parent corrections for the next pure
transaction layer. Retain the independently reviewed signal guarantees (27/33),
while allowing interface redesign with re-proved correspondence;
canonical state determines the graph, transient reads see staged writes, and
one outer Prepared owns publication. A failed queued reaction is explicitly
consumed as an administrative commit only if that candidate is accepted.
Sanitized diagnostics expose no tentative handles. Observer coalescing,
per-chain job budgets and Lean-computed readiness are explicit semantics;
host buffering, target conformance and runtime identifier bounds remain gates.
This is implementation authorization and design disposition, not evidence that
the new transaction layer exists or that the full framework is complete.
