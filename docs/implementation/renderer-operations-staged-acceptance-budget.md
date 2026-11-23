# Operations repair staged acceptance budget

The [compiled Operations candidate](renderer-operations-stack-acceptance.md)
stopped before full acceptance because its conservative estimate included the
entire prior proof/closure/stress/application pipeline. Parent disk inspection
found no large obsolete artifact that could safely be deleted. Accepted exports,
archives, raw receipts, toolchains and leased inputs remain intact.

The prior retained tail-recursion task allocates approximately 124 MB to proof
cache/export, 53 MB to initial Lean checks, 338 MB to the coherent runtime
closure, 50 MB to stress artifacts and 582 MB to application build staging.
These are filesystem allocated-byte observations, not predicted measurements of
the new candidate. They support separating the core proof/closure/stress stage
from the still-required application/browser stage.

The bounded core recipe reserves 200 MiB for proof audit and regressions,
400 MiB for a complete coherent 221-module closure, 96 MiB for linked native/Wasm
stress, and 160 MiB for checkout/transient overhead. Total projected additional
use is 856 MiB. The parent snapshot has sufficient margin above the unchanged
10 GiB floor for this stage. The child must recompute after checkout creation
and before launches, monitor actual output/disk use, and halt if any required
stage exceeds its allowance or the floor. This is a budget, not admission based
on a stale snapshot or permission to relax guards.

Only the first three acceptance gates are in this stage: exact proofs and
six-kernel replay (including indexed-renderer transitive sources), coherent SDK
closure, and actual linked-Wasm/native stress. Full flat-10,000 requires all
seven completion cases with the same verified 1 MiB Emscripten stack setting.
A further concrete Operations failure must remain visible. The compiled patch
has not yet proved those gates, and this staged plan does not change that fact.

Real Wasm application/Node/browser re-acceptance remains a separate required
stage after the coherent closure exists. The current DOM adapter candidate also
needs fresh runtime-asset binding and browser checks; historical `6bb71feb...`
receipts remain scoped to their original bytes. All builds use the explicit
unpruned compiled-Lean reference until initializer semantics is independently
admitted. No full renderer, CLI or framework acceptance follows from a budget.

The disk observation and exact arithmetic are retained in
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/operations-staged-disk-budget.json`.
