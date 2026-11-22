# Extended media implementation and verification

Status: 2026-11-17. Sealed source-bound CSS checkpoint, with target-adoption and
rendering gates open. This is not an all-target rendering
or full CSS conformance pass.
[236](236-extended-media-ir-contract.md) specifies the flag64 wire contract.

The Lean parser now represents height, orientation and finite aspect queries,
including equality and chained ranges. Strict bounds retain comparison bits
instead of shifting thresholds by0.02px. Equal-bound conjunction retains strict
comparison if either input requires it. Width/height media values accept attached
px/em/rem units or unitless zero; unsupported units and expressions remain
diagnosed. Single-bound and orientation negation are represented; unrepresentable
Boolean combinations remain explicit gates. The initial16px em/rem policy and
f32 precision limits remain documented in236.

The shared C reader accepts a bounded20-byte-per-rule extension table after the
existing supports table, validates its masks and floats, and rejects malformed,
truncated or trailing data. The supplemental C parser uses the same bound
representation. It is not an automatic production fallback for uncompiled CSS.
Existing flag0–63 assets retain their layout; new flag64 assets require this
reader. Builds/tests target an isolated CLI; the parent confirmed ownership of
the concurrent shared-binary rebuild recorded below.

## Actual subjects and checks

Evidence is under `/home/ubuntu/.cache/lakeport/tasks/css-extended-media/`.
The C owner seal is `native/final-v2/receipt.json`, SHA-256
`bacdf33d56854744d3e017dbcda650432b067d00a184d0af42baf588017c5900`.
The aggregate `root/handoff-receipt-v2.json` binds the CLI, C, NDK, frame and
diagnostic evidence and preserves their separate gates.

- Root independently compiled `native/reader-v1/source` with strict GCC and
  ASan/UBSan:113 wire/evaluator assertions passed, including malformed tables,
  negative heights, square/zero viewports and adjacent-f32 strict boundaries.
  Strict Clang object compilation passed. `root/reader-check/receipt.json`
  binds this reader-first gate; it preceded isolated producer execution.
- The isolated Lean producer passed21 extracted CSS suites. Its actual gallery
  sheet has10 rules, flag64 and zero compiler warnings. The original sheet had
  three warnings that withheld orientation/aspect/height rules.
- Seven current failing gallery subjects contain byte-identical CSS at seven
  different viewports. `root/gallery/source-bindings.json` binds every subject.
  Root's checked computed-value test passes35 assertions on the new asset; the
  preserved old asset fails8 of35. These check panel width/height and both gaps,
  not layout rectangles or painted pixels.
- Root additionally constructs the actual four-node media trees through the
  canonical complete-props decoder and checked owning-frame API:155 assertions
  pass against rectangles extracted from the pinned Chromium results. The trees
  contain empty divs, so no text-shaping or platform paint claim follows.
  `root/media-frame-durable/` binds the actual runner, source, asset and goldens.
- Real Tailwind4.3.5 broad nested output retains110 rules/439 declarations and
  optimized output110 rules/451 declarations. Both retain87 unique class
  references and69 compiler warnings, with no missing references or decreased
  multiplicities. Both LPCS outputs are byte-identical to their prior subjects.
  `frontend/retention-report.json` binds inputs, outputs and remaining warnings.
- Root's final-source synthetic declaration audit has no compute refusals:
  nested36 diagnostic events, optimized42, and gallery0. Exact sidecars join every
  event. `root/final-diagnostics/remaining-diagnostics.json` inventories the78
  Tailwind events. Original selectors/guards are deliberately not evaluated in
  these probes. Declarations without diagnostics remain unclassified.
- Final-source Android NDK28.2.13676358/API24 compilation passes for arm64 and
  x86-64 with `-Wall -Wextra -Werror`, without warning suppression.
  `root/android-ndk/receipt.json` binds source and commands. This is an object
  compilation check, not JNI, linkage, frame or device execution.

## Preserved failures and target gates

The parent found a misleading-indentation warning in the in-flight supplemental
parser cleanup loop. The owner added braces and reran strict GCC and Clang with
fail-fast shell behavior. The earlier command had allowed Clang success to mask
GCC failure; that failure is retained. A separate Clang sanitizer-linked attempt
failed because the installed compiler lacks its sanitizer runtime libraries;
strict Clang compilation and GCC sanitizer execution are separate evidence.

The frozen final source is `native/final-v2/source`:

| File | SHA-256 |
|---|---|
| `lpcss_native.c` | `16ebb1462f6f8478bfea92343841c3b65a0543e071b0d9139fc875ab60e42d6d` |
| `lpcss_native.h` | `7b4a90281383d98905da1a5c8f49b6452345292794cbbbf36e888d84bf7d20cc` |

The58-file snapshot manifest was independently rehashed without drift. The final
snapshot passes the durable113 wire and35 gallery assertions,19 existing native
CSS suites, and all seven existing checked-resource suites under GCC ASan/UBSan:
1240 compute,219 animation,8 resource provenance,14 compute budgets,9 animation
budgets,1642 CSS-wide ownership and2661 transition allocation assertions.
`native/final-v2/resources/receipt.json` records actual commands and zero exits;
these use production code without audit-bypass switches.

The full isolated CLI builds, emits a gallery asset byte-identical to the
extracted producer, and passes38/38 whole CLI suites. The first36/38 attempt failed
on test-repository symlink/security and pristine-SPA fixture setup. Materialized
copies and a fresh, unmodified WorkspaceBoard/ui-kit `--spa` build corrected
those inputs without changing source, assertions or expected output. Both
attempts are retained in `frontend/full-cli/receipt.json` and its first-attempt
receipt. The38-suite result includes fresh compiled Lean Wasm SSG and actual
new-binary MCP child processes.

The shared CLI changed from hash `96b65caf…` to `b5ecfe66…` during the isolated
build window, before test subprocesses began. Both output directories are regular
directories. The parent subsequently confirmed that the web codec/Pango owners
rebuilt it. No rollback was made. Earlier receipts retain their historical unknown
attribution, timestamps and bytes; `root/handoff-receipt-v3.json` records the
coordination resolution separately. Parent's unified-source final CLI tests remain
separate from this snapshot's38-suite result.

Root's current production frame/lifetime/motion tests also pass plain and
ASan/UBSan with the final CSS files pinned, including the current typography and
paint-fact fields. The first attempt used the older final-visual motion fixture,
which lacks `.moved` required by the newer FLIP test, and aborted. The same plain
executable passed with the matching flip-clock-final fixture; its sanitizer build
also passed. `root/frame-boundary/run-*/correction-receipt.json` retains the failed
attempt, exact fixture correction, unchanged source and both successful runs.

Linux/Windows/Android shared-frame consumers must recompile against this header
and reader. Their earlier transition/paint receipts remain bound to their older
subjects. The parent has now migrated Android Activity/HMR to raw stylesheet
bytes and Renderer to NativeStyleFrame/NativeDocument, removing the Java reader
from the live path. Current source inspection confirms that change. Parent reports
production javac/D8/API24,2024 host assertions and canonical C-frame click/SVG
checks passing, with fresh APKs building. Those parent runs still need exact
receipt/source binding; physical UI is explicitly stopped/unknown after a device
helper failure. This document does not transfer them into a device-rendering pass.
The legacy Swift reader still rejects64. Apple adoption remains deferred in the
current coordinator scope. Do not serve new assets to old readers or count NDK
object compilation as target adoption.

The last actual Windows oracle remains950/1040 assertion cases and35/40
reftests passing, with90 assertion cases and5 reftests failing. This checkpoint
does not subtract the seven media cases from those failures without rerunning
the target oracle. Inline baseline/text-fragment and typed SVG geometry failures,
remaining selectors, property consumers and broader CSS fidelity stay open.
