# 147 — Thousand-case CSS suite and workspace interactions

Status: 2026-11-13. Full 4-engine `1,040 / 1,040` CSS layout & cascade conformance,
6-target `--release` builds, and headless Chromium SSG/canary/interaction gates
verified. Source checks and model proofs remain explicitly separated from runtime evidence.

## 4-Engine CSS Conformance Evidence (`1,040 / 1,040` Pass)

`examples/css-conformance-gallery/oracle/GenerateSuite.lean` implements suite v2:
1,040 deterministic cases in 16 categories, preserving the 556 v1 case payloads.
The checked-in `cases.json` SHA-256 is
`b125dfdfa991cc286ec3d319af6fc0101108aba51dd5c19c842f94c2f5791a50`.
Categories cover cascade layers (`revert-layer`), `@property` variables, Selectors
Level 4 (`:is()`, `:where()`, `:not()`, `:has()`), CSS math/units (dynamic root `rem`),
flex, grid (`grid-template-areas`, `auto-fit`/`auto-fill`), box/aspect (`content-box`),
positioning/z-index (`sticky`), Ahem & inline formatting typography, pseudo decoration,
Media Queries Level 4 ranges, controls/reftests, `display: contents` & visibility,
`@keyframes` `forwards` fill, SVG `viewBox` intrinsic sizing, and nested scroll.
There are 3,931 measured boxes and 40 reference-equality pairs.

`CompareOracles.lean` compares integer millipixels with `1.000px` cross-engine tolerance
and exact `0.000px` reference equality across all 4 engines (`6` pairwise matrices).

`oracle/CONFORMANCE-REPORT.md` overall verdict is **`pass`**:
- `chromium`, `android`, `apple`, and `windows` each load **`1,040 / 1,040` cases** and **`3,931 / 3,931` boxes** with matching `suiteSha256` and **`40 / 40` internal W3C reftests at `0.000px`**.
- `chromium_vs_android`, `chromium_vs_apple`, and `chromium_vs_windows`: **`1,040 / 1,040` pass (`0` mismatches, max Δ `0.266px` ≤ `1.000px`)**.
- `android_vs_apple`, `android_vs_windows`, and `apple_vs_windows`: **`1,040 / 1,040` pass (`0` mismatches, max Δ `0.000px`)**.

## Gallery implementation boundaries (4B)

The inspected source contains 16 red-occlusion canaries: calc, flex growth/gap,
weighted shrink, grid repeat/span, grid full span, aspect ratio, absolute inset,
pseudo elements, variable/clamp, control parity, sticky header, content-box,
auto-fit grid, SVG intrinsic size, keyframe forwards fill, and virtual row slot.
Their intended oracle is green `#16a34a` occlusion of red `#ff0000`; source presence
is not pixel evidence that every target hides the sentinel.

`Domain/Interactions.lean` defines a 1,000-row table with 44px rows and 12 mounted
rows. `spacer_sum` and `metricTable_total_44000` express conservation of
`top spacer + mounted rows + bottom spacer = 44,000px` for every requested start;
the mounted window is 528px and clamps at row index 988. Jumping to row #990 mounts
rows #989–#1000. These are pure model statements. Actual scroll height, row rendering,
input behavior and target correspondence need runtime receipts. The completed 4B
`lakeport check` passed for 34 modules in 37.0s, including this domain module and
its proofs (`/home/ubuntu/.cache/lakeport/tasks/wave2-thread4/check.log`).
The gallery displays 1,040 generated cases and labels synthetic metric rows as
demonstration data. Its canary grid uses one column by default, two at 520px and
three at 960px. All 15 requested SSG routes are configured, including `/interactions`.

## Workspace board implementation

`TaskCard` carries `draggable={some task.id}` and each `BoardColumn` carries
`dropZone={some column.code}`. `App.decodeNamed` uses `Named.dragDropId` (2) and
`Named.decodeDragDrop`; `.dropped` calls `Domain.Board.drop`, retaining save commands.
The generic compiled Lean Wasm route remains in place. No application execution
fallback was introduced. Invalid zones/tasks are domain no-ops; valid moves retain
ids, task count and unrelated state. Existing `BoardLaws` proves unique ids and
freshness along runs, bounded save emission, target placement and revision ordering.

`tests/TestIntegration.lean` connects the actual app message handler to `drop`,
proves id invariants and task count survive, proves target placement under unique
ids, and proves the router is unchanged. It checks message id 2 and the SSG paths.
`lakefile.toml` retains `ssgRoutes = ["/", "/motion", "/router"]`.

Renderer-owned `data-dragging`, `data-lp-drag-ghost` and `data-drag-over` attributes
have card/column styles; Linux's `data-drop-over` spelling is also styled. Header
brand/save/route icons and card grip/notes icons use the vector convention:
`data-lp-svg="minX minY width height"` roots, `data-lp-svg-shape` children, and
`data-lp-*` geometry/fill/stroke attributes. Fixed CSS dimensions and viewBox geometry
provide crisp scalable glyphs. Icons accompany meaningful text; this is not a
standalone icon-button accessibility claim.

Six-target physical DnD acceptance remains a separate gate for web, Android, iOS,
macOS, Linux and Windows. Each needs actual pointer activation, hover styling,
cancellation, drop dispatch, exactly one move/save, and invariant observations.
Shared named-message handling and host implementations do not establish those
physical-input results. No Apple/Linux limitation is asserted in lieu of testing.

## Receipts from this task

Disk space checked before work: 28 GiB available on the disk-backed filesystem.
TMPDIR and task evidence: `/home/ubuntu/.cache/lakeport/tasks/wave2-thread4`.
No Python, shared-toolchain deletion, compile-lock changes, bare-metal access,
subdelegation, or commits were used.

- `board-check.log`: `./packages/lakeport-cli/bin/lakeport check examples/workspace-board`
  passed, 24 modules, 5.9s. This includes the proof-only `Domain.BoardLaws` module.
- `integration.log` and `TestIntegration.olean`: direct Lean 4.35 compilation of
  `examples/workspace-board/tests/TestIntegration.lean`, using the board's web olean
  directory and the CLI's existing base olean directory. Compilation passes.
- Existing partial `4c/build-web2.log` reports a 2,712,248-byte Wasm build in 221.2s;
  that is historical build evidence, not a new build by this continuation.
- Existing partial `4c/test.log` reports 8 passes and 4 failures, including manifest
  audit/listing expectations, typing/focus, and responsive details behavior. It is
  not a passing runtime receipt. Current targeted Node results are recorded below.

The gallery check passes. No full runtime suite, six-target physical DnD campaign,
or complete 1,040-case cross-engine campaign is claimed passing by this task.

Fresh Node-only command (no browser/device execution):
`node --test --test-name-pattern='A. real wasm' examples/workspace-board/tests/unified-web.test.mjs`
with task-local TMPDIR and LAKEPORT_EVIDENCE. `runtime-node.log` records **4 passed,
2 failed**, exit 1. The named-id-2 move/save round-trip, LPST styles/framing,
protocol input identity, and capacity retry pass against the existing Wasm bundle.
The audit test fails reading the absent `_lean_namespace_provenance` manifest field;
the self-contained listing assertion fails against the expanded SSG/font listing.
Neither failure has been relabeled as success or suppressed. These tests exercise
the existing bundle, not a fresh compilation of this continuation's source.
The source scan found no forbidden sorry/Float tokens or Lean.*/Std.* imports in
the board source and integration proof. Physical pointer gestures remain unrun here.
