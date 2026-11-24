# Renderer insertion and detach core acceptance

**Specified renderer core gates A–D PASS.** This closes the reproduced 1 MiB
Wasm stack failures in 10,000-sibling `head-to-tail` and
`del+prepend-10pct`. It does not establish whole-framework, browser, native-host,
CLI or release acceptance, or an unbounded stack guarantee for every forest.

## Change and proof scope

`HostForest.insertSibling` now scans/rebuilds sibling prefixes with explicit tail
loops. `HostForest.detach` uses an explicit DFS frame stack and tail-loop rebuild,
retaining root-before-children-before-siblings first-match semantics, including
malformed duplicate identifiers. Structural `insertSiblingRef` and `detachRef`
remain independent reference definitions with exact equality theorems. Existing
Operations, Forest and RemoveCreate statements are preserved; downstream proof
bodies and concrete witnesses use those equations where kernel reduction changed.
No unchecked proof shortcut or new axiom was introduced. CompleteDiff and the
already accepted BaseIndex implementation are unchanged.

The input is the preserved nine-file corrected patch, SHA-256
`947dd9a07ff0a1ae58981f5801a89017b1f3061f382c5c669f79f1bd754ee0dd`.
The [parent proof wave](renderer-detach-parent-proof-acceptance.md) completes
strict Lean 4.35.0 compilation, sibling/detach regressions, FP48/FI74 execution and
printed-axiom policy, and C codegen inspection. All four repaired C entry bodies
have tail loops without direct self-calls; termination measures are erased.

**462 non-helper theorem subjects across ten modules pass all six kernels:**
`leanchecker`, `leanchecker-paranoid`, `lean4lean`, `nanoda_bin`, `con-leche` and
`con-ron`. FP48/FI74 coverage is checked with unique private-name resolution.
Transitive source and retained export verification pass again after runtime tests.
Only the standard three axioms occur. Sandbox-required verification remains
honestly fail-closed on this host; no sandbox success is claimed.

## Coherent SDK and actual runtime

The separate, freshly admitted SDK/stress phase rebuilt 94 modules and reused
127 only after matching source, dependency, tool and complete artifact hashes.
All 221 C, lowered-C, Lean companions, Wasm objects, native objects and both
archives are retained. Official Lean headers replace the historical recipe's
manual import scanner. The source verifier reports 221 current modules. Actual
archive member inspection establishes exactly 221 unique declared objects in each
archive, matching their receipt/file digests: Wasm v1 objects and ELF64 little-endian
AMD64 ET_REL v1 objects, with no mixed-target members.

All six harness compilation/link steps pass. The direct native executable and
linked Wasm each pass **20 scheduled workloads**, without skipped failures:

- All seven full flat cases at 1,000, 5,000, 7,500 and 10,000 siblings: noop,
  one property edit, 10%/100% property edits, head-to-tail, deletion/prepend, and
  combined root removal/creation/update.
- Direct tail detach at 10,000 with complete remaining/singleton forest equality.
- BaseIndex cases at 10,000, 25,000 and 50,000; depths 50 through 5,000;
  branching groups 5 through 100; adversarial cases; and the 22-case comparison
  mode with ten raw samples per evaluator.

The actual linked Wasm stack spans `210736..1259312`, exactly **1,048,576 bytes**,
verified from the runtime getters and stack-pointer global. Native/Node runtime
launches preserve ambient stacks. Post-GC disassembly verifies the BaseIndex loop
families and the surviving insertion/detach loop bodies. Rebuild helpers are
inlined into those bodies. No direct self-call or reference/measure callee remains
in the inspected bodies. Compiler correctness and other recursive code remain
explicit trusted/untested boundaries.

The first supplementary Operations inspector mistakenly required a thin public
wrapper to contain a loop alongside its actual parent loop. Its failure remains
recorded. The corrected fallback selects the surviving parent in priority order;
it checks the retained disassembly. No compiled source or output changed and no
passing runtime workload was rerun to repair that inspection.

The 10,000-sibling deletion/prepend case now completes with 3,000 operations;
its individual Wasm observation was 1.315 s. That is not an application latency
budget or a final statistical benchmark. Placement validation still scans for
moves; no whole-emitter O(N log N), FPS or general performance claim follows.
The remaining recursive Operations helpers and larger full-forest cases retain
separate stack/resource limits; BaseIndex's 50,000-node pass does not cover them.

## Artifact and resource custody

| Artifact | SHA-256 |
| --- | --- |
| Ten-module proof receipt | `f03a69fbd45d615e903fe9a5547cbce3fad43cc39b7e35f23adf76399b41266f` |
| Current 221-module closure receipt | `eff0e3353bb5fa18018159650ce9cc077df11b6d43150ea2e3459430baf7377d` |
| Wasm closure archive | `79bc73fcb47c99e591eed3c29f4b29ca58847b314ca94a77557aefb231904a0c` |
| Linux closure archive | `96e0241dad3c79c024bf9a83b4131e99481cb3eaf184b1a86a5ae3755d2945f0` |
| Linked stress Wasm | `2476ea1c9acc5b6ff78891540625c5139883a44f4dd336009e7d47c6b06faf69` |
| Stress result | `01ae5c8270b2d3538f1b0987c1f5ccad22421835189763e7d5833a4f90be7865` |

SDK/runtime evidence is under
`/home/ubuntu/.cache/lakeport/tasks/renderer-detach-sdk-stress-20261123/`;
`core-acceptance.json` joins exact source pins, prior proof receipt, SDK/runtime
results, resource telemetry and open gates. Its custody check verifies 429
prelaunch records and 2,243 distinct source snapshot blobs. Every child reports
the enforced 3072 MiB cap and post-exit resource check. Compiler peak RSS is
917.9 MiB in this phase; the earlier proof/regression phase peaked at 1546.9 MiB.
The closure's 658.2 s measurement covers module/archive work, excluding initial
header/source capture. It is not an entire-wave or final build benchmark.

The prior disk-guard halt is preserved, not retried or relabelled. A separate
phase was admitted after verified terminal-checkout retirement and
[manifest storage controls](renderer-input-manifest-storage.md). All memory/disk
floors held; OOM remained 11 and canonical locks were checked free. The unused
private cache from the halted preparation was removed only after every file's
bytes/mode matched its retained source provider; a separate manifest records that
cleanup. Current caches, compiler products, exports and historical receipts were
not modified by it.

Evidence was generated over the exact candidate source bytes on its recorded
bases, then committed afterward. Original receipt revisions are not rewritten.
Unsigned local receipts and object headers alone are not publisher attestations
or proof of C compiler correctness. Linking uses compiled Lean reference
initialization, with no rejected initializer-pruning binary or fabricated stubs.

## Remaining integration gates

Rebuild real apps and run Node/SSG/browser/HMR against this SDK and current assets;
reaccept Linux/Windows/Apple consumers against their new target archives. Complete
production initializer C-to-object admission, a fresh observed CLI and selective
managed Setup, final statistical/end-to-end performance, physical IME/screen-reader
and delivery/authoring gates separately. Those scopes remain open.
