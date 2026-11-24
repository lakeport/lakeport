# Lakeport research map — draft

Research date: 2026-11-10. Reports 00–12 have been read for this synthesis. Their external sources, revision pins, access dates and limitations remain authoritative evidence pointers; this index does not claim independent reproduction. 05 establishes a bounded contract prototype and named proof audit; no framework runtime benchmark or supported platform is established.

User authority: Exact = **https://github.com/expo/exact**. Web priority = **compiled Lean in Wasm**, generated JS only backup if it is the only viable way to run Lean on web. No automatic server-run fallback. Minimal platform glue/source scope remains an explicit interpretation; platform glue generation and a Lean-to-JS compiler are separate obligations.

## Documents and integration status

| Document | Evidence and status |
|---|---|
| [00 requirements/gates](00-requirements-and-gates.md) | LP-001–017, separate G-R/G-F/G-P |
| [01 landscape](01-framework-landscape.md) | Completed; State of JS 2025 and cancellation wording corrected |
| [02 platform feasibility](02-lean-platform-feasibility.md) / [03 proof/agent design](03-proof-agent-architecture.md) | Completed source research; native axiom transition corrected |
| [04 adequacy](04-specification-adequacy.md) | Completed; CHARME venue and stale authority entries corrected; agent study unrun |
| [05 contract spike](05-contract-spike.md) | Completed stock Lean 4.35 build, ten named axiom audits, five diagnostic-checked negative fixtures; toy scope only |
| [06 Exact/NSH audit](06-exact-nsh-source-audit.md) | Completed static audit; all 10,148/2,766 blobs verified against pinned recursive GitHub trees, no missing/mismatch/truncation; tests read, not run |
| [07 Wasm route](07-wasm-route-audit.md) | Completed bounded source audit; 12 pinned source byte matches, no build/browser execution; W0–W6 unpassed |
| [08 decisions/counsel](08-decisions-and-counsel.md) | Revised synthesis and objection dispositions |
| [09 evidence audit](09-evidence-audit.md) | Completed 29-claim audit; named factual corrections resolved by parent |
| [10 HMR study](10-hot-reload-design.md) | Completed source/design study; edit matrix and protocol proposed, no Lakeport HMR executed |
| [11 state composition](11-state-composition.md) | Completed bounded canonical-store/projection/cache/admission/migration model; 29 named audits, two negative fixtures |
| [12 independent experiment review](12-experiment-review.md) | Reproduced 05/11: exact 10/29 named audits and five/two negative failures; sole low comment finding corrected, historical report preserved |
| [13 completion audit](13-completion-audit.md) | Requirement-by-requirement research completion audit; feasibility/release gates explicitly open |
| [14 agent-app benchmark](14-agent-app-benchmark.md) | 2026-11-15 preliminary investigation; desired delivery metrics and proposed Lakeport/React Native/NSH study; unrun |
| [15 compiler/runtime/Wasm performance](15-compiler-runtime-wasm-performance.md) | 2026-11-22 primary-source synthesis & codebase audit (`1c475467`/`main 81f92169`, narrow factual corrections against `31a8062e`); unvalidated Track A (app execution) and Track B (compile/HMR) hypotheses, Lean `4.35.0` vs. `4.36.0` isolated evaluation, Dan Romik `leanopt.pdf` audit, `lake check`/`comparator --paranoid` replay gate, delimited NSH `v0.6.1` routes, RN `0.88` vs. `0.84` milestone, and unpromoted `77b6516b` native-only placement status |
| [Current framework comparison](current-framework-comparison.md) | 2026-11-22 primary-source comparison of Lakeport (`31a8062e` vs. `main 81f92169`) against current `nsh.dev` (`v0.6.1`, `2f51d8611677`) and React Native (`v0.88.1`, `c30b7f86850d` + out-of-tree ports/Reanimated `4.8.0`) across threading/scheduling, rendering/animation, accessibility, interop/plugins, and tooling/release policy; separates framework gaps, ecosystem breadth, and app-authored choices (`lakeport.dev/docs`); no cross-framework speed rankings |
| [Architecture](../architecture.md) / [Roadmap](../implementation-roadmap.md) | Staged hypotheses and future gated work, not production readiness |

## Draft requirement traceability

Audit 13 reviews every row and records research completion. Evidence is scoped; residual executable gates remain future implementation work.

| Requirement | Concrete completed evidence | Residual gate |
|---|---|---|
| LP-001 AI-first | 03 context design; 04 independent authoring protocol; 05 recorded contract breakage/repair | M7 export, cold-agent tasks and repair costs; no measured advantage |
| LP-002 entirely Lean | 02 source/runtime inventory; 05 Lean/Std-only toy modules; 10 Lean plan/evaluator proposal | 07 source/glue inventory covered; actual coherent artifacts unbuilt; generated JS only if sole viable web route |
| LP-003 all-platform/web | 02 runtime/native source evidence; architecture six-platform matrix | 07 offline client Wasm gate; early desktop/mobile link and later per-target UI gates |
| LP-004 TSX-like | 05 checked Panel macro and WrongProps rejection; 06 typed-plan/source provenance mechanisms | Lean-embedded counter/list/form syntax, diagnostics and source maps; no TS compatibility required |
| LP-005 signals | 05 fixed diamond coherence and bad-publication counterexample, assuming atomic observations; 06 NSH graph read | 11 checks canonical projection/cache coherence; general dynamic graph, disposal, scheduler refinement and performance |
| LP-006 true HMR | 06 retention mechanisms statically read; 10 persistent-session plan/instance/worker edit matrix | 07 isolation plus runtime activation/migration/interaction tests; restart only unsupported fallback |
| LP-007 usual benefits | 01 comparisons; architecture inventory, M5a/M5b ports and M12 SSR/hydration | Routing, forms, accessibility, services, shipping and target conformance |
| LP-008 provable I/O/errors | 05 wallet conservation/cap, typed replies, ten audits; 04 adequacy limits | General contracts, validators, productive witnesses, composition and executable correspondence beyond 11’s bounded model |
| LP-009 explicit effects | 05 pure fetch/reply and stale/settled rejection; 03/10 authority/journal protocol | Real interpreter traces, owner revocation, synchronous host deadlines and unknown-write recovery |
| LP-010 high performance | 05 single build/check timings only; 00 measurement plan; 10 provisional targets | Runtime latency/memory/bridge/RC measurements and declared budgets; optional cost theorems are proposals |
| LP-011 invalid states | 05 five negative fixtures and cap proof propagation | Real external decoders, composed invariants, runtime migration/refinement rejection beyond 11’s pure relation |
| LP-012 QuickJS fallback | 02 isolated optional port; 06 NSH QuickJS is not prerequisite for graph semantics | Concrete primary-path gap and bounded isolation evidence before use |
| LP-013 landscape | 01 corrected State of JS 2025 plus framework comparisons; 09 audit | No universal winner or unsupported performance inference; comparative measurements remain future work |
| LP-014 Exact/NSH | Confirmed expo/exact; 06 pinned static enforcement map and complete blob verification | Lakeport conformance experiments; upstream tests not executed |
| LP-015 isolation | 03 dependency/context model; 05 local constructor breakage; 06 host-independent graph | Checked API sample set before fan-out, context export and controlled repair comparison |
| LP-016 overlooked concerns | 04 adequacy; 09 resolved factual audit; 10 failure/retirement/IME protocol; roadmap F01–F10 | Audit 13 integrates 07 and final counsel; later feasibility gates |
| LP-017 counsel/orchestration | 08 accepted/adapted/rejected counsel; roadmap handoffs and authority rules | Parent chooses routine order; user owns scope/guarantee reductions; no implementation/delegation started here |

## Finalization checklist

Completed 07/11/12 and final Fable counsel are integrated. Audit 13 records G-R research completion with future blockers; parent delivery verification is complete. Strict activation, on-device native plan HMR candidates, coherent Wasm routes and full sample gates are explicit in architecture/roadmap/08. 09’s factual corrections and 12’s sole comment finding are resolved. G-F/G-P remain unpassed.
