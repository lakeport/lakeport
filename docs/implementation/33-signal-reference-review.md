# Independent signal-reference build and evidence review

Status: passed for the bounded activation/recursive-reference increment on 2026-11-10. No blocking correctness or evidence finding was identified. The public reference is usable as the semantic basis for the next transaction integration and M3 refinement work, subject to the explicit obligations below. This is not completion of transactional M2, memoization, or any platform gate.

This review independently inspected the frozen package and report, copied it into `experiments/signal-reference-review/package/` without `.lake` or historical evidence, and ran its complete sequential checker once with the installed `/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin`. No download, original-package mutation, remote/host/device access, or commit was used. Architecture, roadmap, decisions/counsel, and report 27 informed scope; unimplemented framework behavior was not reviewed.

## Exact subject and reproduction

Before building, every original source-manifest and receipt-manifest entry verified successfully, and all three handoff bindings matched:

| Binding | SHA-256 |
|---|---|
| Source manifest | `c240ff6a6697b889324375fc5b5debbd4003d48dd0ce21bd1373a53d75d779db` |
| Receipt manifest | `bc12e62561762e8bd813051e727d530a993b4332af8e60bebc4ecd6c38fad8fa` |
| Report 27 | `4d3c807570201df3d37f5092d523c4ddf9f4a41d5d6805eb292172f63cd051d2` |

The fresh checker exited zero. Its regenerated source manifest equals the frozen digest; compiled artifact and Lean-binary manifests also equal the original manifests byte for byte. Original receipt verification was repeated after the run. Review evidence is retained in `experiments/signal-reference-review/original-binding.json`, `original-source-verification.txt`, `original-receipt-verification.txt`, `fresh-check.log`, `summary.json`, and the scratch package's regenerated evidence. The package copy retains handoff/receipt files as frozen comparison material; the independent run does not regenerate those final handoff bindings.

| Fresh evidence | Observed |
|---|---|
| Exact ordered named theorem audits | 82 |
| Actual axiom closures | 2 empty; 33 `propext`; 25 `propext, Quot.sound`; 22 additionally `Classical.choice` |
| Executable reference cases | 48 |
| Source mutations | 7 runtime kills, 4 named theorem rejections, 3 static typing rejections |
| Foundation false-claim negative controls | 6 |
| Checker controls/canaries | 9 |
| Additional targeted reviewer canaries | 3 passed |

## Semantic adequacy

`Semantics.Ev` independently defines value, node and body judgments. Its constructors consult stack membership, authority resolution, full-handle lookup, source typing, and the propositional `Activates` relation; they do not mention the fuel evaluator or a snapshot. `Activates` independently requires epoch, owner, generation, registry membership and signature agreement. The executable activation correspondence is proved in both directions. Its use in the constructive totality proof does not make the relation an evaluator-defined oracle.

The finite-key measure strictly decreases on each fresh looked-up node, and structural `ReadM` induction handles finite continuations. The actual general proofs establish totality and functionality for arbitrary finite graphs, including malformed inputs producing faults. Structural `Graph.WF` and registry compatibility `ActivatedGraph` remain distinct. Sources still pass authority resolution before lookup/typing. Available source typing and exact full identities are retained; issued-but-missing cells are allowed and explicitly fault. Activation-fault exclusion requires compatibility and is not misrepresented as a property of arbitrary standalone node judgments.

Evaluator soundness targets this independent relation. `FuelComplete` supplies a derivation-specific exact consumed cost and sufficient depth, for every additional budget and larger depth. `valAt_more` independently increases depth and budget while preserving completed outcomes, traces and footprints, with exactly the extra budget added to the remainder. Public completeness/monotonicity follow for the coupled fuel API. These are genuine general statements for semantic faults as well as successes, not fixture-only equations. Fuel exhaustion remains a separate result. Pure work is outside this read/node cost model; there is no wall-clock or minimum-depth claim.

Direct node/body traces and transitive footprints have different purposes. `runNode` exposes immediate body observations; value evaluation intentionally projects direct observations to `[]` while retaining the full repeated demand footprint. Failed reads retain the successful direct prefix and the demanded failed handle with the original root fault. The frame theorem requires lookup and resolution agreement for every footprint handle, including failed demands, with declaration universe and registry fixed. It proves a sufficient frame condition, not minimal dependencies or code replacement.

The coherent snapshot is a logical `Classical.choice` construction from totality, with successful cells characterized using independent functionality. Its successful Run/replay bridge follows from successful stack weakening to the empty stack. It is not an assumed arbitrary snapshot or executable oracle. No arbitrary-stack fault replay or general fault stack invariance is asserted. Existing inductive witnesses expose real cycle identities that change with the entry stack, including a seeded healthy source fault.

Retained `Cell`/`NodeInstance` data has no function field: parameters are checked Terms. `CodeSpec.body` does contain a pure function in the static registry, and transient `ReadM` contains continuations. The no-functions retained-data guarantee must not be broadened into a claim about the whole registry or runtime sealing.

## Falsification and targeted checks

The runtime mutation derivative removes Fuel declarations starting at the first soundness theorem, leaving all executable evaluator definitions intact. Full and derivative baselines both execute the same 48-case ReferenceMain corpus and extra zero-node-budget oracle. Each runtime mutant compiles before execution and records a named failing check; these were actual runtime kills, not import failures. The four theorem failures are checked at the intended lookup/activation proof region. The three signature/uniqueness deletions are rejected because typed construction loses required evidence; they are correctly counted as static rejection, never runtime execution. The eager-read specimen mutation tests that specimen's demand policy, not a generic branch evaluator law.

The six older controls test false statements with same-expression positive controls and expected diagnostics. Checker canaries cover malformed/missing/duplicate/unexpected/unapproved-axiom audit output, broken imports, and stale success-marker clearing. These controls support this harness's fail-closed behavior without claiming exhaustive checker correctness.

`Targeted.lean` and `targeted.log` add the missing direct executable use of `runNode`: the diamond has two immediate successful observations and five repeated transitive handles, consumes nine units, and returns eleven from budget twenty. A separate root evaluation returns empty direct observations and its six-handle footprint. A taken-stale node directly records the demanded stale handle with the unchanged resolution fault. All three pass. An initial handwritten expected diamond cost was corrected from eight to nine before the retained passing run; this was a reviewer expectation error, not a source defect. No duplicate exhaustive rerun was needed.

## Findings and integration conditions

No high, medium or low implementation defect requiring a patch was found within this frozen increment. No source remedy is required before using the reference as a proof target.

The next integration must prove transaction staging/publication and canonical-store mapping; the present graph reference does not supply them. M3 must collect per-node direct traces, replace edges under commit semantics, and prove optimization refinement to this unchanged reference. In particular, stack-dependent cycle/abort outcomes cannot be cached from arbitrary nested evaluations without a new valid stack/cacheability theorem. Activation compatibility must be re-established at the integration boundary; `Graph.WF` alone is insufficient. Registry-changing frame/reload and actual deployment admission need additional obligations. These are retained gates, not defects hidden by this review.

The observed execution is installed Lean runner behavior on this machine. Kernel checking, compiler/runtime, standard library, OS and hardware remain trust dependencies; the binary receipt does not inventory every upstream library. This review establishes no Wasm, browser, FFI, native-platform, loader, checkpoint, or full-framework conformance claim.
