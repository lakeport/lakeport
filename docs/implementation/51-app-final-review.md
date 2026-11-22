# Independent final App review

Disposition: suitable for acceptance as the frozen **pure Lakeport.App reference module**. No high, medium or low correctness defect was found in the reviewed implementation or final-v5 acceptance claim. This does not complete the framework, host integration, runtime conformance or the memo adapter. Review date: 2026-11-10.

## Identity and boundary

Reviewed actual Identity, Declaration, Schema, Project, TxnM, Reaction, ViewPlan, SettleTypes, Settle, Aggregate, Driver and Gates definitions, their umbrella, concrete app/row consumers and final tooling/evidence. This is a new final review, not promotion based on historical interface review 43. Read AGENTS.md, architecture, roadmap, research decision register, INTERFACE.md and handoffs 32/34/43. Report 34's finalized narrative agrees with the frozen evidence and appropriately excludes future memo handoff 50.

Final-v5 attempt is `600af343-fb86-45b3-9bbc-60dad8658160`; SUCCESS SHA-256 is `0a6e86d97ca8193443c5e5206fe0e53088c6f923a421525effa63657459d371c`. Before testing, independently recomputed all **3,546** bound paths, including source, toolchain, upstream artifacts/traces, snapshots, raw logs, diffs and receipts. Every digest matched. `experiments/app-final-review/initial-bindings.json` records logical and resolved paths, so offloaded files are identified without equating different bytes. Copied the complete 82-input frozen snapshot and plan before builds. Plan SHA is `3e47aa85969271098041442e63f270736c6b2816bd06cd9a41c9700525ebb93f`; input inventory SHA is `20492ecd75e2edb36846d5716b3e56df7d12e0767d52b62b4ea3a864c83a06da`; independent oracle SHA is `f969ce694a7af1714d0a8497a61e0bbad715ba7a74e9f506845a0e66fac75cc9`.

Ownership is limited to `experiments/app-final-review/` and this report. No production, checker, oracle, original receipt, historical archive, upstream source/artifact, global toolchain/default/cache, host, device or external-service change was made. Final recomputation of the original 3,546 bindings found zero drift. Historical f3/additive and final-v1–v4 failures remain preserved. Mutable report 34 is assessed separately from frozen acceptance inputs.

## Reproduction and adversarial evidence

Resource headroom was recorded before building: 29 GiB available in /dev/shm, 36 GiB available on workspace disk and approximately 22 GiB available RAM. Builds use the stock Lean 4.35 executable at `/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lean`, SHA `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`. All compilation streams were serial. The final baseline reproduction explicitly adds `-j1` to every Lean invocation and records exact commands.

From the repository root:

```sh
python3 experiments/app-final-review/rebuild.py
python3 experiments/app-final-review/replay-controls.py
python3 experiments/app-final-review/snapshot/packages/lakeport-app/scripts/checker-canaries.py
```

The first command imports the frozen checker with only review-local ROOT/evidence/build/dependency locations adjusted; it builds fresh artifacts, never invokes the original checker in place, and writes `single-job-baseline/commands.json`. Fresh output is under task-local /dev/shm. The mutation replay copies fresh source candidates and fresh copies of baseline prerequisite artifacts, applies each exact frozen diff, and recompiles sequentially from the changed module until its first substantive failure. This avoids redundant recompilation of unchanged prerequisites; it does not claim a second complete standalone mutant campaign. Exact replay results are in `control-replay.json`, with all raw compiler output under `control-replay2/`.

Results: 46 modules compiled; all 44 independent requirement gates passed; all 320 exact subject closure sets matched; 20 retained roots passed; 13 expression-witness runners passed; ten diagnostic negatives rejected with their intended diagnostics and compiled positive controls; broken import remained invalid setup evidence. Independently reran all 25 checker canaries. All 28 exact source-control diffs and original/changed hashes were verified and independently replayed: **22 named-theorem stops, six static-typing stops**, matching named first failing declarations and diagnostics.

Semantic evidence remains separate: ten justified false universals, 15 exact-expression counterexamples, one maintenance-only case and two structural controls. There are **zero full-mutant runtime oracle kills**, and no derivative execution. Reviewed the actual edited expressions, corresponding required propositions and concrete valid-input witnesses. In particular, resetting remaining to its prior value may leave run_budget true and earns no semantic credit from its failed proof. The separate depth-reset mutation uses depth 8, remaining 0 and TxnM.read containing ReadM.pure; its exact changed branch returns 8 and falsifies run_budget. Shared-demand/read/final-settle cases test threaded consumption separately. Duplicate publicationTrace proves only a diagnostic trace failure; the illtyped inner commit control shows the absence of that API, not observed early physical publication.

`IndependentCases.lean`, executed with `lean -j1 --run` and the fresh review library, adds three checks against actual initialized aggregates and public drivers:

* Two live full owner handles sharing slot zero remain distinct; unsubscribing one owner leaves the other's incarnation, dirty marker and baseline intact.
* Host rejection of an exhausted-budget skip retains its marker, commit and attempted baseline; accepting the retried skip removes only the marker, preserves attempted value and reports starvation.
* Disabling an aggregate with pending work absorbs queued execution without consuming jobs, advancing commits or emitting commands.

All passed. These are interpreted executable checks, not kernel proofs or target-platform execution. Initial attempts to prove these concrete Bool equations with `by decide` encountered the existing upstream WT reduction limit; that incomplete attempt is retained in `independent-cases-kernel-reduction-incomplete.log`, and no compiler-trusting tactic was substituted.

Two review harness setup failures were corrected locally and earn no semantic credit: importing the checker from a copied path initially inherited an incorrect SIGNALS path; the first control replay attempted LEAN_PATH fallback through a partial Lakeport directory, which Lean rejected as a missing object file. The corrected replay copies the complete prerequisite library. The failed baseline receipt and first replay logs are preserved. An earlier serial baseline without explicit -j1 also passed; the final reproduction uses explicit single-job flags.

## Semantic adequacy

Canonical storage is literally Term plus canonical-image evidence and IdentityTable. Typed Domain values, graphs, TxnM/ReadM programs and code registries are transient/static. Graph reconstruction depends only on canonical state and named recipes. Actual successful source lookups have exact canonical projection coherence; structure and activation are separately earned. Retention recursively inspects elaborated constructor fields with concrete parameters, rejects function types and unapproved types, and exercises closure, generic-domain and route-sidecar negatives. It is neither a universe/typeclass argument nor a compiled-heap sealing proof.

TxnM executes staged ReadM, uses fixed depth and threads one remaining budget into subsequent reads, lowering, final view and observers. Bind flattens nested transactions; ExecTrace follows actual read-selected continuations, connects to ActionFold and filters to original domain preparation/command ordering. The outer driver performs one final settlement. Conditional preservation theorems are backed by initialized productive execution witnesses rather than an all-rejecting implementation.

Full-owner+slot subscription keys and ascending fresh SubId incarnations implement idempotent identical registration, fresh changed registration and fresh unsubscribe/resubscribe. Admission validates live/bound targets and owners, reaction signatures and typed parameters. Final settlement seeds fresh declarations without reactions. Existing baselines preserve lastAttempted, update lastSeen and coalesce in first-dirty order; 0→1→2 delivers 0→2, ABA removes the marker and replaced/dead incarnations disappear.

A queued body's failure discards its tentative domain and commands, but an accepted administrative result consumes the pop and attempted-to baseline, advances commit once and decrements budget. Host rejection restores the whole old Aggregate, including observer metadata and queue. Zero-budget skips do not execute a callback or advance attempted values; starvation is explicit. The piecewise rank is queue length at zero jobs and jobs+maxSubscriptions otherwise. Actual queued preparation earns progress, and accepted/input-free drain is bounded by initial jobs plus maximum subscriptions or already halted. Persistent host rejection fairness is not assumed.

Sanitization recognizes only old-live full handles as exported handles. Fresh local ordinals come from actual fault-site issued provenance, exclude every old-issued identity and deduplicate full handles in first-occurrence order. Removed tentative values remain historical ordinals; stale/unrecognized subjects become none. Reload advances graph epoch while retaining the static module epoch. Both app and row rendering use actual RunBody/ValOf derivations, canonical/current route codecs and typed legacy-tree equality across admitted tables; productive witnesses and reachable live-root preservation are separate from conditional equality claims.

## Axioms, publication and trust

Generated and ran a new builtin `#print axioms` audit for all 320 current subjects. Strict normalization of wrapped output matched every exact frozen per-subject set; `builtin-closure-comparison.json` preserves the comparison and closures. Name validation checks actual existence, supported structural Names, duplicate subjects and serialization collisions. Missing and extra allowed foundations and truncated closures fail closed. The one-line wrapper and builtin use the same Lean.collectAxioms API: agreement establishes extraction/format consistency, not independent axiom discovery. No new sorry/project axiom/native_decide/unsafe/partial/implemented_by/extern admission was found in the production trust scan.

The source/artifact bridge independently reran the three original core Lake text/binary hash comparisons against their existing trace records, checked toolchain/source receipt bytes and consumed legacy sources, and validated frozen signals source/artifact manifests. Existing Lake traces and hashing, the Lean kernel/compiler/runtime, Python/checker and imported dependencies remain trusted; checks.json alone is not an artifact binding. No upstream rebuild is claimed.

Reviewed the publishing code and canaries: begin/failure clear success; successful marker binds the exact completed attempt and its binding map; source/artifact drift, stale/missing/extra/malformed data and incorrect diagnostics reject. Final completion binds campaign interpreter/dependencies/raw logs/diffs, not just summary counts. V1/v2 audit wrapping, v3 normalization/supersession and v4 unchanged-baseline root containment failure are retained failures; v4 has zero semantic kills. V5 applies an explicit snapshot root uniformly to campaign baseline and mutants. Overlapping checkpoints are not added to final counts.

## Acceptance limits

Report 34 accurately states this scope and its trust boundary. The historical serial INTERFACE document remains an interface-milestone document, not the current final acceptance entrypoint. Concrete legacy owner 7/lifetime 0 support does not imply generalized lifecycle support. Pure Nat identifiers do not prove finite-width wire capacity. No physical command release, host capture/overflow/ack refinement, runtime unforgeability, persistent-rejection liveness, native/iOS execution, compiled Wasm, HMR, durable migration, optimized M3 refinement or future memo adapter is accepted here. No such missing runtime proof is concealed as module success. Those gates remain open under the architecture and roadmap.
