# Neutral producer interface and concrete App adapter

2026-11-10. Pure compiled interface milestone for report59, pending parent review. No Session2, wire schema or runtime acceptance. Only new producer package, producer examples and this report are owned here.

## Parent correction and preserved v1

The first iteration was an App-specific adapter, not the producer-agnostic boundary required by reports58/59. Its `Outcome` embedded App.Proposal, and its report/publication helpers collapsed busy, route and activation refusals into App.deferred. That lossy result is unsuitable for Session2. The original source, checker, witnesses, expected outputs, receipt, dependency inventory, report and original generated producer artifact parts are preserved byte-for-byte under `packages/lakeport-producer/history/v1/`, with `snapshot.json` digests. The original receipt was `f92c79ec0b8ac923437c33545e3f40eabc0a38488f1c1535dd7fc22a1a37da32`. Historical v1 is not accepted as the neutral interface. The current App-only report/publish helpers remain explicitly labeled historical lossy projections; new consumers must use the lossless API below.

## Compiled neutral signatures

`Lakeport/Producer/Neutral.lean` imports only `Lakeport.Core.View`, whose source imports Init. Its definitions depend on neither App nor a host/backend.

`Interface D E F C Message Metadata Refusal` supplies static `view : D → CheckedView E F`, `readiness : D → Readiness`, `prepare : D → Input E F Message → Nat → Decision D C Metadata Refusal` and `drain : D → Nat → Decision D C Metadata Refusal`. Input distinguishes press, edit and external message. Readiness distinguishes acceptExternal, drainObserver and halted. No correctness laws are supplied as structure fields.

Decision is accepted next state/commands/metadata/inputConsumed, consumedNoCommit metadata, or notConsumed reason. `publish old deliver` returns installed result, refused exact old/reason, or outer notDelivered exact old. Refusal is preserved under either delivery flag and never installs a NoCommit. Only accepted and consumedNoCommit decisions can install; capacity/copy failure instead yields notDelivered. Generic proofs establish exact refusal image and old-state/zero-command/no-consumption conservation. Arbitrary generic parameter types carry no retained-data/closure-exclusion claim.

## Actual App implementation and proofs

`Lakeport/Producer/AppAdapter.lean` supplies the concrete instance, wrapping the actual App adapter without caller-supplied correctness fields. State is actual Aggregate, event/field/command payloads are Term, and named messages contain Nat/DataCode/Term. The static Companion supplies the typed decoded-field program and CheckedTxnRegistry; typed routes/programs/callbacks remain static/transient. Metadata preserves actual disposition and sanitized diagnostic. Readiness derives from actual Aggregate.

The underlying concrete prepare checks readiness before decode/activation, then calls actual decodeEvent, decodeField, prepareExternal, prepareNamedTermExternal or prepareQueued. `adapt` erases the actual Proposal to neutral accepted data, sanitized rejection to consumedNoCommit, and every refusal to its unchanged finite reason. No internal TxnFault is exported. Deferred stays notConsumed. Concrete preparation/drain/view/readiness image proofs compile, as do live event/field decoding from the actual retained checked tree and Aggregate.routes, plus stale/noncanonical decode-failure refusal proofs.

For any installed result produced from an actual App decision, `installedReport` equals the entire `applyHost old true decision` Report, with an explicit readiness equality. Deferred/halted actual decisions produce neutral refusals, so are never installed by this API. Accepted proposals preserve actual commit increment; admin/skipped preserve their disposition, zero commands, false inputConsumed, and queue rank progress. They are real commits, not consumedNoCommit. Actual rejected domain input installs consumedNoCommit with rejected metadata and sanitized diagnostic. Unpublished rejection instead yields notDelivered exact old, no commands and no consumption. This preserves the source-derived distinction from `applyHost old false (.rejected diagnostic)`, which still consumes.

`checkCommand` implements declared-code equality, commandRepr decoding and exact re-encoding. Soundness proves WT and canonical-image membership; encoded commands roundtrip. It does **not** check refsKnown. Known-code validation, grants, count/byte bounds and actual command bytes remain future gates. It authorizes no physical execution.

## Reproducible evidence

Run `python3 packages/lakeport-producer/scripts/check.py`. Pinned Lean 4.35 uses -j1 under `/dev/shm/lakeport-pure-compile.lock`, with current task-local `/dev/shm/lakeport-producer-interface-v2`. The historical v1 build is not overwritten. `evidence/dependencies.json` verifies the pinned App final-v5 receipt and all bound source/artifact digests plus accepted Signals manifests. It records 62 explicitly selected/copied canonical artifact parts, module destinations and toolchain digest. Only canonical App final-v5, Core v0 and Signals library roots are selected; campaign control/mutant paths are not selected. Existing .olean.server/.private and .ir companions are inventoried with copied digests. Accepted caches are unchanged. Stock library/toolchain code remains trusted; frozen broad Std imports remain unchanged.

`evidence/receipt.json` binds current semantic source, checker/preparation scripts, witness/expectation sources, generated artifacts, logs and dependency inventory. Exact named axiom sets appear in `axioms.log` and the receipt, restricted to propext (P), Classical.choice (C), Quot.sound (Q), or empty. No new axiom, sorry, unsafe, partial, implemented_by or native_decide occurs in current semantic source. Current compilation logs use module names; original v1 compile.log is retained historical evidence. The original setup/proof-maintenance failures and additional v2 setup corrections are recorded in development-failures.md.

Both expectation files were frozen before their corresponding oracle evaluation. Nine historical witnesses still pass, and twelve lossless witnesses exercise the new neutral API: actual ReactiveApp increment, retained live event/field routes, Ada field update, static named activation, canonical request commands, exact malformed/stale/missing-code refusals, reachable busy state, actual reachable admin/skipped drains, consumed domain rejection versus outer non-delivery, and halted refusal. Refusal witnesses inspect the exact reason under both delivery flags. Queue aggregates come from actual initialization and an actual accepted external transition, not law-field mocks.

The real all-reject eventProgram source mutation compiles with the named interface proofs, but both independently frozen productive corpora change to failures. This is semantic detection, not proof maintenance. A false actual command-checker claim is rejected by elaboration. These are pure model checks, not runtime conformance evidence.

## Remaining gates

Command bytes/schema2, known-code/grant/count/byte validation, snapshot/held/Presented correspondence, C dual-buffer publication/copy/trap behavior, runtime widths, exact App/presentation genesis/reload commit offset, host recovery/resync and input-loss checks, halted Supervisor extension, memo full-Report erasure and compiled target evidence remain open. No Session2/Wire2, coordinator, upstream import narrowing, C/Wasm/browser build, device, host access or physical command work occurred. The all-platform/HMR/full-framework objective is unchanged.
