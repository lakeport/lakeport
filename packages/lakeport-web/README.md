# lakeport-web

Lakeport's current web route compiles Lean application decisions to Wasm. Before
1.0, interfaces are mutable under the [unfreeze plan](../../docs/implementation/214-pre-release-unfreeze-plan.md).
Kernel theorem statements, memory/bounds safety and honest receipts remain required.

The production source roots are `LakeportWeb.Entry2.Root` and
`LakeportStyle.App`. Session2 owns admission, assigned command IDs, held command
release and failure rollback. The renderer retains full committed element props
separately from physical text observations and composition policy. Request2 and
Reply2 expose checked public messages; their Structural namespaces retain raw
representations and universal codec laws without narrowing their domains.

The public C ABI is [`host/lakeport.h`](host/lakeport.h), implemented by
[`host/lakeport_runtime.c`](host/lakeport_runtime.c). `lp_open` creates an isolated
instance; buffer reservation, dispatch, output tokens, disposal and release are
per instance. Explicit ABI/schema checks replace development-prefix compatibility.
The compiler-generated application root supplies configuration; packagers do not
mutate application constructor slots.

The current browser runtime is in
[`lakeport-cli/web-runtime`](../lakeport-cli/web-runtime). A shared C11 codec and
transactional host mirror are compiled into Wasm; JavaScript projects owned typed
values into DOM nodes and supplies browser APIs. It does not duplicate the wire
parser or use a JavaScript domain fallback. The same C state machines serve Linux,
Android and Windows. Native layout/style resolution uses the shared C engine;
browser CSS remains browser-owned. C, compiler, platform and plugin execution are
trusted/tested components, not kernel-checked implementations.

Build current source with `tools/build-runtime-closure.py` (see `--help`), verify
its receipt with `tools/verify-runtime-closure.py`, and configure the CLI with the
actual built artifacts. Use unique disk-backed task directories under the user
cache, including TMPDIR. Historical oleans, source pins and accepted receipts are
not substitutes for rebuilding changed source.

`lakeport test` runs the CLI suite. Its real-Wasm SSG cases require a fresh
pristine Workspace build, selectable with `LAKEPORT_SSG_REAL_DIST`.
`packages/lakeport-cli/tests/run_web_fixture_units.sh` runs current browser unit
checks against a freshly compiled C fixture. Actual Chat Wasm and the Linux PNG
loop provide separate application execution evidence. A model or synthetic pass
does not establish browser/OS physical input fidelity.

The executable ABI3/ABI4 `browser/` and `browser2/` campaigns and their old
receipt-writing runners are retired. Exact original sources and test assertions
are preserved with original-path hashes in the unfreeze task relocation manifest.
Accepted receipts and historical compiled artifacts remain historical subjects.
Reconstruct that tree for historical replay; it is not shipped by the current CLI.
Mac/Apple migration is deferred. Android physical fidelity remains unknown after
the device snapshot helper failed repeatedly. Strict Fontconfig initialization
LSan remains a recorded failed gate; no blanket platform completion is claimed.
