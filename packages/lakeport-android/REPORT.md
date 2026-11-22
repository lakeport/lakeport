# packages/lakeport-android: report

**Status: PASS for the build, the host suites and static inspection.**

- The gates are listed in [`lynx-android-receipt-v1.json`](lynx-android-receipt-v1.json).
- **Android runtime behaviour has not been observed.** This task did not allow a device, an emulator or adb, so no APK was run.
- **The styled producer used end to end is a C stub, not compiled Lean.**

## What exists now

**`.lpcss` v1 and the cascade** (`java/dev/lakeport/runtime/css/`)

- The parser follows doc 136 §2 byte for byte and is strict: magic, version, flags, reserved, counts, indices, enum codes, sort order and trailing bytes are all checked, and anything wrong is rejected. It never repairs input.
- The cascade follows CSS Cascade 5:
  - Normal declarations rank by `(layerOrder, specificity, sourceOrder)`, where unlayered is `0xFFFF` and wins.
  - `!important` declarations rank by `(0xFFFF − layerOrder, …)`.
  - LPST `varCount` variables are element-attached: they beat author normal declarations and lose to `!important`.
  - Underneath sits a native UA sheet.
- Shorthands are expanded before comparison. A shorthand that contains `var()` is expanded after substitution.
- Custom properties inherit and resolve nested `var(--x, fallback)`. Every member of a reference cycle becomes guaranteed-invalid.
- `color`, `font-*`, `line-height` (a number inherits as a number; a percentage inherits as px), `letter-spacing`, `text-align`, `text-transform` and `white-space` inherit, and `inherit`, `initial` and `unset` are honoured.
- Values supported:
  - Lengths: px = dp, `rem` = 16dp, `em`, `%`, `vw`/`vh`, and `calc`/`min`/`max`/`clamp`.
  - Colours: hex, `rgb`, `hsl`, `oklch`, `color-mix`, and the named colours.
  - Shorthands, `linear-gradient`, `box-shadow` (mapped to elevation), and grid tracks.

**The layout engine** (`java/dev/lakeport/runtime/layout/`)

- It is pure and deterministic, so it runs on the host JVM. It covers:
  - block flow and inline runs;
  - Flexbox (CSS Flexbox 1 §9, including the §9.7 freeze loop and the automatic minimum size);
  - Grid (`fr`, `minmax`, `repeat` including `auto-fill`, auto-placement with spans, `1 / -1`);
  - relative, absolute and fixed positioning (fixed boxes go on an overlay layer);
  - z-order and scroll extents.
- `CssBoxViewGroup` maps the engine's geometry to pixel-snapped Android views.

**Wire and UI** (`java/dev/lakeport/runtime/ui/`, `LakeportSession`)

- The LPST v1 codec is described below under Notes.
- `LakeportSession` is the generic LP2 ABI-4 host, generalised from the taskboard `HostBoard`:
  - the Reply2 ops and the LPST patch of a frame are applied in one atomic commit;
  - Ack plumbing runs after each commit;
  - capacity refusals trigger a grow-and-retry;
  - save commands go through a `StorageHook`, then `named 1` is sent;
  - drag-and-drop sends `named 2`.
- `LakeportAndroidRenderer` and `LakeportActivity` contain **no app-specific words.** The receipt's scan of both files counts 0 hits for task, column, board, workspace, card or priority.
- The node → widget mapping, the rule for keeping a live `EditText` intact, the pseudo-classes, the scroll wrappers and the Android 15 ordering (`setContentView` before insets) are listed in the [README](README.md).

**The packager** (`tools/package_apk.py`)

- It is reusable and takes Lean-emitted C plus a root initializer, then:
  - builds the native libraries with NDK r28c for `arm64-v8a` and `x86_64`;
  - links the receipt-verified Android Lean runtime, with c++_static and a 16 KB page size;
  - exports only the JNI symbols and strips the result;
  - runs javac with `--release 11`, then d8 with `--min-api 24`;
  - packages `assets/bundle.lpcss` with aapt2;
  - runs zipalign with `-P 16`;
  - signs with apksigner (v2 + v3);
  - checks the API levels and writes a receipt for the APK.

## Evidence

All paths are under `/home/ubuntu/.cache/lakeport/tasks/android-lynx-css-v1/`.

### Host suites (`run-host-tests.sh`): 263 checks, 0 failures

| Suite | Checks | What it shows |
|---|---|---|
| `lpcss-cascade-inheritance` | 119 | The binary decodes rule for rule exactly as the independent fixture compiler's sidecar describes it, and the loader rejects 8 kinds of malformed input. Plus: `@layer` against unlayered, `!important` inversion, specificity ties broken by source order; `:root` and element variables, fallbacks, chains, cycles, inline LPST variables against `!important`; inheritance; `[data-priority="high"]`; `:hover`, `:focus`, `:active`, `:disabled`; `@media` 900/899 with boundary values, plus dark and light schemes; the shorthands, units and colours. |
| `lpst-wire` | 27 | The UPSERT and REMOVE bytes match a hand-assembled copy of the doc 136 layout. Also covered: the 16-byte footer, the split rule (including a plain frame whose text happens to end in "LPST"), 9 strict negatives, and the exact bytes of the `named 2` and `named 1` payloads. |
| `flexbox-grid-layout` | 57 | Unit cases for the flex modes, grow and shrink (including the freeze loop), wrapping, alignment, auto margins, grid tracks and placement, margin collapse, inline runs, insets, z-order and scrolling. Then the Workspace Board, described below. |
| `jni-lpst-session-roundtrip` | 44 | The real JNI bridge, the frozen `lp2_shim.c` and the C-stub producer. Details below. |
| `jni-real-compiled-lean-taskboard` | 16 | The unmodified compiled Lean 4.35 `TaskBoardRoot.c` (sha256 `467397c3…`) runs through the same generic session and document model. It sends plain frames (no LPST) and maps to UA defaults. The suite covers the validation error and `data-invalid`, 21 keystrokes, Add, and the held save going through the storage hook to the `named 1` ack. |

The Workspace Board layout:

- **At 1280dp:** 3 columns of 402.67dp with 16dp gaps, all sharing one row. The board box is at (0, 128), 1280 × 297.6.
- **At 390dp:** a single column of 350dp, with the columns stacked 16dp apart.
- **Overlay:** the `inset: 0` backdrop covers the viewport, and the 380dp drawer sits at x = 900 (x = 10 at 390dp). The backdrop has z-index 40 and the drawer 50.
- **Dark scheme:** the colour tokens flip and the geometry stays the same.

The JNI roundtrip suite covers:

- a boot that hits the capacity limit (`needPublic` 4226, including the trailer), then grows and retries;
- an LPST record for every node;
- the field error and `data-invalid`;
- typing that never rewrites the field;
- Add, then the held save, a storage commit and the `named 1` ack;
- drag-and-drop:
  - starting from a card's text;
  - `data-drop-active` and `data-dragging` styling;
  - `named 2` moving the card into the third column, with its layout checked;
  - dropping on the same column gives `noCommit`;
  - a drop outside any target is cancelled;
  - malformed and unknown `named` messages are refused;
- the fixed drawer, then 5 REMOVE_NODE_STYLE records when it closes;
- `:active` restyling;
- 40 rounds of add, move and save: 320 dispatches at about 0.18 ms each (including decoding and the model rebuild), with 0 refusals;
- dispose, after which a second init is refused because the shim is single-shot.

### Static and build checks

- **Compile:** `javac -Werror` over all of `java/**` against android-35.
- **API levels** (`evidence/api-check.json`): 514 framework references. 20 of them are above minSdk 24, and every one is inside an `SDK_INT`-guarded method. 0 problems. In `onCreate`, `setContentView` comes before `applyInsets`, before `getInsetsController` and before the renderer is created.
- **APK** `dist/android/lakeport-styled-demo.apk`:
  - 1,479,222 bytes; sha256 in `<apk>.receipt.json`;
  - root: the C stub;
  - ABIs `arm64-v8a` and `x86_64`;
  - exactly 16 `Java_dev_lakeport_runtime_Lp2Native_*` exports;
  - NEEDED only `libc`, `libdl`, `libm` and `liblog`;
  - LOAD segments aligned to 16 KB, and the `.so` data offsets in the APK also 16 KB aligned;
  - v2 + v3 signatures verify;
  - `bundle.lpcss` is stored byte-identical.
- **APK** `dist/android/lakeport-taskboard-generic.apk`:
  - 7,516,726 bytes;
  - root: the compiled Lean `TaskBoardRoot.c` plus the pinned prebuilt Android Std and closure archives;
  - it passes the same checks as the demo, and links 0 `initialize_Lean*` and 0 `initialize_Lake*` symbols.
- **Frozen tree:** `python3 -I -B packages/lakeport-web/wire2-pure/lp2-stage3b-wasm-v2/verify-stage3b-4.py --no-node --no-stage3` printed **`VERIFIED: 0 verification failure(s)`**, both before and after this work. Its one recorded FAILED gate, `S3b-heap-live-160-equals-40`, predates this work.
- **Writes:** only under `packages/lakeport-android/` and the task directory. A sweep for files changed since the task started covers the reference trees and caches I read: taskboard-android-v1, taskboard-demo-v1, android-runtime, android-lp2-demo-v1 and lakeport-web. The receipt records the result. Nothing was written to `/dev/shm`.
- **Not touched:** emulator-5554, adb, the Lean compiler and its locks, ports 8768/8770/8771, and the bare-metal host.

## Notes

- **Spec readings.**
  - Doc 136 writes the drag-and-drop code as `.pair .nat .nat`. `DataCode` has no `pair` constructor, so it is encoded as `prod nat nat` (code tag 6) with term `pair` (tag 8).
  - The comment on `.lpcss` `layerOrder` is ambiguous ("0 = unlayered … set 0xFFFF for unlayered normal"). This runtime follows the brief: `0xFFFF` means unlayered.
- **Trailer split.** Besides the §1 rule, the split checks that `styleOffset` equals the end of the self-delimiting LPRT frame.
- **Conventions this runtime introduces** (also documented in the README): the synthetic `data-invalid`, `data-dragging` and `data-drop-active` attributes, and the inline error line coloured `var(--lp-input-error-color)`. The web runtime should adopt the same conventions for parity.

## Limits and unknowns

- **Android widget layer not run.** Nothing has observed views, `StaticLayout` metrics against the engine, drawing, insets, IME, focus or selection preservation, platform drag-and-drop, or configuration changes. To close this gate, install either APK on an arm64 phone or an x86_64 emulator other than emulator-5554 and check: reflow on resize and rotation, dark mode, the drawer, drag-and-drop, and typing with IME composition.
- **Real Lean StyledRoot and `lakeport-cli` `.lpcss`: untested.** Interoperability with both is unknown until they exist and are run against this host. The `.lpcss` fixtures come from a test-only compiler.
- **Layout approximations.** Baseline is treated as start, inline items are centred vertically, there are no floats and no parent/child margin collapse, and on Android text leading sits below each line. There are no animations or transitions. Unsupported properties are reported, never applied.
- **Host deviation.** The host JNI libraries use `libleanshared.so`. The host Std and closure archives for TaskBoardRoot were built by taskboard-android-v1; they are read in place and their hashes are recorded.
- **Debug signing.** The APKs carry a generated debug signature and are not for distribution.
- **Model vs runtime.** A model proof is not a runtime conformance proof. These gates are observations of the compiled code.
