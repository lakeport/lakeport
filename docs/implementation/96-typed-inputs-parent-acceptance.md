# 96 — Typed Inputs shadow: bounded parent acceptance

Parent accepts the focused checkpoint required by [handoff95](95-typed-inputs-shadow-handoff.md). This accepts the additive typed Inputs implementation and its stated model correspondence, not production adoption or new native/Wasm execution.

## Exact checkpoint

- Owner report: `experiments/view-module-chain/inputs-shadow/REPORT.md`, SHA256 `f90e81ab54629b517a58fb24678a2c48de4e05b2ba062f40f40ab2b9c40dc96c`.
- Receipt: `attempt-if0s73py/receipt.json` under that directory, SHA256 `756259968da2670e5249306e2a13854ff12e887b4887debd78901d54e473cd65`.
- Compiled archive: `attempt-if0s73py/compiled-artifacts.tar`, 34,078,720 bytes, 163 files, SHA256 `9869c71107ea05da08ad45640c1017302d296d05c00d20f8b8df779219e2261b`.
- Parent closeout verification: `experiments/view-authoring-parent/inputs95-final-binding-verification.json`.

The parent ran the bound byte verifier successfully: 6,238 bindings, all archive members, 30 exact named audit subjects, the positive typing control and three intended negatives, and 19 retained compiler invocations including failures. Separate parent hashing checked the report, receipt and full archive contents. The verifier now hashes the actual pinned Lean executable, resolving the earlier recorded-only compiler-hash gap. Its audit and negative conclusions are parsed from retained compiler output. The seal driver is bound through its retained final-driver snapshot, independently checked equal to the working driver; an initial parent assertion requiring the working path was a harness mistake, not a subject failure.

## Accepted meaning

Concrete `Inputs.cell`, `pair` and `plan` preserve the explicit read/decode/pure-render boundary. Typed product elimination derives component WT evidence. Pair reads left then right before decoding; the actual graph two-read witnesses pin fuel exhaustion, exact observations and footprint, including left decode failure. No law-field substitute or implicit read is introduced.

The real consumer has exact read-program equality for arbitrary canonical states in the order 0,1,2,3,4,7,8,9,10,5,6,11. Decoder and renderer equality cover every typed input, including invalid domain and text disagreement. Full ViewPlan equality and explicit dependent result transport cover prepareView at every state/depth/budget/step. Productivity is an existential semantic witness using the unchanged reference derivation, not a kernel reduction claim at the numeric test parameters.

The final audit observes nine closures containing only propext and twenty-one containing propext and Quot.sound. Wrong handle code, decoder result and ReadM-in-pure-render fail at the intended typed boundary with a passing matched setup. They are typing controls, not executable semantic mutant kills. Earlier failed proof methods and tooling attempts remain preserved.

The parent previously inspected actual definitions and theorem statements, independently compiled selected audits and ran the authored plan through the stock Lean evaluator at depth4/budget2000. Its 13,310 bytes equal the independently frozen handwritten output (SHA256 `52f2e57a77b7fa97a0f11308ee488b8850c822d8a9d49972fe6819acf442331b`). These records remain separately bound under `experiments/view-authoring-parent/inputs*`. This closeout did not independently rebuild the entire closure.

## Limits and next work

New generated C was emitted but not compiled, linked or run. Native92/Wasm94 acceptance does not transfer. The generic pure function interface does not prove absence of captured Lean values; the concrete closed Term retention boundary remains essential. Std, filesystem ABI and runtime resource limits are unchanged. Production module conversion, deployed-root reacceptance and all-platform runtime evidence remain open.

The existing owner may now prepare the next additive counter/form/keyed/routed authoring checkpoint under the already counselled three key tiers and ordinary typed component functions. Preserve this exact checkpoint before edits. First inventory the current frontend and propose concrete expansions, signatures, independent handwritten expectations and diagnostics for parent inspection. Do not mutate the accepted frontend, production packages, examples or this checkpoint. New implementation belongs in a new shadow directory with isolated outputs. Literal checked keys, dynamic proof-bearing keys and explicitly unchecked keys must remain visibly distinct; no dedupe or source-position identity. Ordinary component nesting does not establish owned slots or checked lifecycle contracts.

This preparation uses the existing serial owner, no additional reviewer or fanout. All Lean work remains under the global compile lock with -j1. A genuinely new architectural choice returns for Fable counsel. Subsequent authoring, runtime phase exclusion, IDE/cold-authoring, component contracts, owned slots, layout/accessibility, practical reload, services and delivery remain requirements of the full framework.
