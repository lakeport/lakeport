# Operations insertion candidate verification and detach boundary

Parent verification confirms the preserved insertion candidate's six-kernel,
356-subject receipt and its coherent 221-module SDK. The [full core result](renderer-operations-final-core-acceptance.md)
remains **NOT PASS**: the strict flat-10,000 workload stops in `HostForest.detach`.
The insertion patch remains unapplied; no renderer acceptance or main promotion
follows from this verification.

The parent checked all eight artifact digests listed in `core-receipt.json` and
copied the exact 31 direct/transitive proof sources into a separate candidate
validation view. The maintained proof verifier, using that view, returns
`verified: true`, `export_reverified: true`, six of six kernels and zero errors.
The eight-module receipt covers Operations as well as the seven earlier renderer
modules. Its historical 264-subject predecessor is not relabeled.

The SDK receipt's original absolute source paths point into the author's checkout,
where the candidate was deliberately reverted. They therefore cannot establish
current-checkout coherence. Parent validation preserves the original receipt
unchanged and records a separate source-path/hash map plus a derived validation
view. That view binds preserved candidate sources for the three changed library
modules and byte-identical baseline sources for the other modules. All artifact,
archive, tool and upstream hashes remain the original values. The maintained
closure verifier reports 221 modules for this explicit candidate view. This is
verification of a preserved candidate, not a fresh build, portable SDK promotion
or a claim that the restored checkout contains those sources.

The source map, derived view, verifier output, checked artifact digests and parent
result are retained under
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/operations-core-parent-validation/`.
Historical proof, SDK, stress and build receipts were not edited.

## Next actual failure

The linked symbol map identifies Wasm function 1088 as `HostForest.detach`.
At 10,000 flat nodes, raw stdout contains successful noop, text-edit-1,
text-edit-10pct, text-edit-100pct and head-to-tail rows. The next
`del+prepend-10pct` case raises `RangeError: Maximum call stack size exceeded`;
`root-rem-cre-upd-10pct` is unrun and the completion marker is absent. All 16 native
workloads and the other 15 Wasm workloads passed in that bounded diagnostic run.
The Emscripten linear-memory stack remains 1,048,576 bytes; this error names the
engine's control-call stack.

`detach` is a first-match depth-first traversal: match root, then children, then
siblings. A repair must preserve that order, descendants in the detached singleton,
remaining forest structure, malformed duplicate-ID behavior and absent-ID results
unconditionally. An explicit search/rebuild frame stack can remove recursive
control calls while retaining a structurally recursive reference and exact
`detach_eq_ref` theorem. Its well-founded measure must be erased from runtime C;
proof-use-site transport must preserve every existing theorem statement.

The next source tranche must include direct duplicate/child-versus-sibling,
absent/root/middle/tail and branching cases. It does not itself close the gate:
compiled proofs, six-kernel replay, coherent SDK and unchanged linked-stack stress
must follow. No completion marker, stack limit or expected workload may be weakened
when a further concrete failure appears. App/browser, fresh CLI/initializer,
cross-host and final framework gates remain open.
