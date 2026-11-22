# Web HMR candidate admission and native ownership

2026-11-18. This closes a concrete DOM admission gap; the cross-platform HMR
goal remains active. No JavaScript application execution fallback was added.

`LakeportSession.hotSwapWasm` now constructs the candidate DOM/native-view tree
privately after checkpoint restore and ordinary initialization/ack. A failing
native mount disposes only the candidate's captured resources. It leaves the
accepted client, epoch, mirror, renderer and DOM intact. A trusted mount callback
can reenter the live session; the host therefore checks the checkpoint cut again
(client, call token, sequence, epoch and attempt) before publication. It refuses
a candidate that would overwrite newer state.

Native mounts and DOM construction finish before adoption. The final container
keeps its identity. A DOM adoption error restores its prior children before
candidate cleanup. Dispatch/disposal callbacks are rejected at the synchronous
publication cut. Complete client/mirror/renderer adoption precedes retirement of
old native resources. Renderer callbacks require the currently adopted renderer;
root/document listeners have explicit retirement and rebind ownership. A retired
cleanup callback cannot dispatch into or dispose the adopted generation.

Pending host effects still refuse replacement. Candidate initialization commands
also refuse replacement: fresh initialization is not authority to reissue an
external operation. No captured event or released command is replayed. Supporting
pending effects needs an explicit reconciliation contract; it is an open gate.

Two transport/plugin tests still expected the removed clean-reset fallback. They
now test in-flight plugin refusal/current-generation completion and accepted
checkpoint-model native ownership replacement. The synthetic checkpoint model
is opt-in and explicitly labelled. The parser/mirror/codec fixture is actual
C/Wasm; those models are not compiled Lean execution evidence.

Evidence under `/home/ubuntu/.cache/lakeport/tasks/cross-hmr`:

- `web-private-renderer-effects-final.log`: 51/51 checks across the transport,
  HMR/effect and typed-element suites. Includes throwing private native mount,
  reentrant checkpoint change, DOM adoption failure/rollback, one-time cleanup,
  retired cleanup dispatch/disposal refusal and initialization-effect refusal
  without execution.
- `web-atomic-actual-checkpoint.log`: actual compiled Lean starter, +1 to +2,
  retained domain state, broken proof with continued old interaction, corrected
  proof recovery, stale DOM/epoch rejection and incompatible-decoder refusal.
- `web-current-source-adoption.log`: those real compiled artifacts loaded through
  the final repository host sources. Retains2, new behavior reaches4, old DOM
  ignored, incompatible candidate retains4 and live app reaches6.
- `web-private-renderer-source-sha256.txt`: final host/test source inventory.

The actual artifact hashes are v1
`7a4aa7ec258982e8e48cd2a6411830e88760af0a3290424090f9baefc3d17850`,
v2 `c12b568a54031776698217cf26f30cd5d27d6f41b254617414eb60fb924a83e4`,
and refused incompatible
`e01f38a63375f7126ccd3ae0d34e001eb3c1ecb19097401e0d9995fdad5bf540`.

DOM primitives, native plugin code and cleanup remain trusted host glue. This
does not establish a sandbox for arbitrary plugin code, browser layout/input
parity, focus/selection retention, a cross-version migration relation, or Apple
execution. Same-version codec roundtrip proofs alone do not prove a relation
between two versions' domains.

The separate SSG suite prerequisite now builds a fresh current Workspace Board
SPA into task storage unless `LAKEPORT_SSG_REAL_DIST` explicitly selects one.
It no longer depends on whether the shared example output happens to be an SSG
page. Missing or failed real builds still fail the gate. `lakeport test -k web_runtime.ssg_hydration_svg_pointer_drag` now passes1/1
against that fresh real fixture; see ssg-fresh-fixture-regression.log. This does
not turn the earlier shared full-suite run into a pass.


The first default fixture builder still used the shared example as its source,
which wrote generated files under its .lakeport directory. That defect was
exposed by the CSS lane's guarded39/40 run and is repaired: TestCompiler now
copies Workspace Board **and ui-kit source**, excluding .lakeport/dist, before
building the private SPA. `guarded-ssg/receipt.json` records the corrected default
registered gate passing1/1 under Landlock, with no explicit fixture override and
zero changes across1686 shared example/dependency source and artifact files.
The independent CSS lane's explicit-fixture40/40 receipt remains separate.
