# Neutral producer interface: first implementation milestone

2026-11-10. Parent implementation brief following source-inspecting Fable counsel and report58. This is a small serial interface milestone, not an accepted module or Session2 schema freeze.

## Purpose and ownership

Create `packages/lakeport-producer/` and `examples/producer-app/` as an additive, backend-independent boundary between the accepted App driver and future presenters/coordinator. Implementation report60 is reserved. Import frozen Core/App/Signals through exact canonical artifact bindings; no web, renderer, coordinator, memo, or tooling runtime imports. Do not edit any accepted upstream source/checker/receipt. No C, Wasm, browser, device, download or broad stock compilation in this milestone.

Use pinned Lean4.35, one job, under `/dev/shm/lakeport-pure-compile.lock`. All dependency copies must have explicit canonical source artifact paths and module destinations. Never copy every library entry in a campaign receipt: mutation/control libraries are also bound there. Reject duplicate module destinations or explicitly verify and document a necessary identical alias. Record copied digests and toolchain before compiling. Build in a new task-local directory.

## Concrete semantics to implement

Define a producer-neutral static interface and first-order result envelope. It must distinguish accepted candidate, consumed domain rejection with sanitized metadata, and not-consumed readiness/admission rejection. An accepted admin or skipped candidate remains accepted, with App commit advancement, zero commands and `inputConsumed = false`; do not collapse it into NoCommit. Readiness includes acceptExternal, drainObserver and halted. Exact type names are provisional until this milestone compiles.

Publication is an outer operation with a distinct not-delivered result. Installed reports correspond to actual `App.applyHost old true decision` including state, commands, disposition, diagnostic, inputConsumed and readiness. Not-delivered results preserve the old aggregate and consume no protocol input. Do not claim universal equality to `App.applyHost old false`: that function still consumes domain-rejected inputs. Add a concrete discriminator for this distinction.

The static App companion supplies a typed field handler; ViewPlan alone does not define one. Press routes decode via actual `decodeEvent` against current canonical state, then dispatch the actual event through `prepareExternal`. Field routes decode via actual `decodeField` before constructing the typed field event/program. Named external messages activate through actual `prepareNamedTermExternal` with a checked static registry. Drain calls actual `prepareQueued`, never a caller-selected job. Check readiness before processing a domain-bearing request; map blocked or halted requests to not-consumed outcomes. A defensive deferred result must not become consumed denial. Any decode/activation error is finite, without an exposed internal TxnFault.

Use the retained `CheckedView Term Term` and actual Aggregate.routes to prove productive current-route decoding. A generic event wrapper may distinguish press Term and edit Term String; all retained payloads in the concrete App producer remain closed data. Functions/programs are static or transient, never retained in producer state.

Commands stay `Term`. Add a concrete command canonical-image/WT checker using Schema.commandRepr and declared commandCode, with soundness and roundtrip on actual encoded commands. Do not claim a byte codec yet, do not expose commands for physical execution, and do not introduce a generic law-field codec as if it were implemented. Actual command byte codec, grant/count/byte bounds and snapshot/held/Presented correspondence are the next interface increment.

## Required checked results and witnesses

- Actual App decision-image equalities for event, field, named external and drain paths.
- Installed full-report correspondence and outer not-delivered exact-old/no-command/no-consumption.
- Readiness gating, explicit halted behavior, and consumed rejection distinguished from not-delivered rejection.
- Accepted admin/skipped preservation as real commits; actual commit advancement and queue progress transferred where applicable.
- Current live event and field route decode from Aggregate.routes; rejected stale/noncanonical route does not become a domain command.
- Concrete command checker soundness, canonicality and roundtrip; no claim of arbitrary retained function exclusion from an open generic type.
- Productive witnesses using the accepted real App example, plus a queue/admin witness from an actual reachable aggregate or an explicitly constructed aggregate satisfying all required proofs. Freeze literal expected dispositions, consumption and command behavior before running the witness corpus.

Audit exact named theorem axiom sets (P/C/Q only), source/artifact/dependency bindings and rejection controls. No sorry, new axiom, unsafe, partial, implemented_by or native_decide in semantic modules. Source mutation must distinguish semantic failure from proof maintenance/setup failure. No publication of a generic theorem with caller-supplied producer-correctness fields as evidence for the concrete adapter.

Stop after compiled signatures, theorem inventory, witnesses and a source-bound receipt for parent review. Do not fan out, write Session2/Wire2, change Supervisor, narrow Signals imports, or build runtime artifacts. Record unresolved command-byte, C dual-buffer publication, grant, runtime width, App/presentation commit offset and host input recovery gates. The all-platform/HMR/full framework objective remains unchanged.

## Initial parent review finding

The first report60 implementation was an App-specific adapter: Outcome embedded App.Proposal, and its report/publication projection collapsed distinct not-consumed refusal reasons into App.deferred. Its9 witnesses and22 proofs remain historical evidence, not producer-agnostic interface acceptance. A lossless Core-only neutral interface plus actual App instance is being checked before freeze. Generic refusal publication must preserve the exact reason without installing a NoCommit; installed App decisions retain full Report correspondence. Historical lossy helpers must not become the Session2 contract.
