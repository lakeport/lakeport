# Unified `.lp` TSX + CSS → Lakeport web and Android-ready artifacts

**Status: PASS.** The receipt is `unified-web-receipt-v1.json`. It records 16 gates, all PASS, after a
clean rebuild.

Test results:
- 22/22 compiler tests.
- 12/12 web tests, run on the real wasm in both Node and headless Chromium.
- 17 Lean `#guard` byte vectors.
- `verify-stage3b-4.py --no-node --no-stage3` reports `VERIFIED: 0 verification failure(s)`. Its one
  recorded FAILED gate predates this work.

**Android runtime behaviour was not observed.** This work only prepares the inputs: the C sources,
`manifest.json` and `bundle.lpcss`.

## What was built

| Path | Contents |
|---|---|
| `packages/lakeport-style/` | Lean runtime library. No `Lean.*`/`Lake.*` imports and no macros. It contains: `StyledView` with the `ToChildren` key guarantee and `eraseView_valid`; `LpstWire` (the LPST v1 encoder and style-shadow diff); `StyledRoot` (wraps the frozen `Entry2.Root.contextWith` and `Classified.enter`, with the shim-contract laws); `App` (`StyledApp` → Session2 spec, plus the drag-drop `named` 2 codec). |
| `packages/lakeport-cli/` | `bin/lakeport` with `check`, `build web`, `prepare-native --target android` and `inspect-lpcss`. Compilers: `lp_tsx.py` (`.lp` → `.lean` with source maps), `lp_css.py` + `utilities.py` (CSS → `bundle.css` and the lpcss model), and `lpcss.py` (byte-exact writer/reader/verifier). It also ships the generic `web-runtime/`. |
| `examples/ui-kit/` | An external Lake package: `UiKit.Badge` (`.lp` + scoped `.css`) with `data-tone` variants. |
| `examples/workspace-board/` | `lakefile.toml` (requires `../ui-kit`), `app.css`, `src/Domain/Board.lean`, `src/Domain/BoardLaws.lean`, `src/Components/TaskCard.{lp,css}`, `src/Components/Hint.lp` + `Hint.android.lp`, `src/App.lp`, plus tests and the receipt writer. Build outputs go to `dist/web/`, `dist/android/` and `.lakeport/`. |

Run it:
```
packages/lakeport-cli/bin/lakeport build web examples/workspace-board
packages/lakeport-cli/bin/lakeport prepare-native examples/workspace-board --target android
python3 -I -B packages/lakeport-cli/tests/test_compiler.py
node --test examples/workspace-board/tests/unified-web.test.mjs
python3 -I -B examples/workspace-board/tests/write_receipt.py --clean
```

## Results

**Build**
- 12 Lean modules: 5 SDK, `UiKit.Badge`, `Domain.{Board,BoardLaws}`, `Components.{Hint,TaskCard}`,
  `App`, and the generated `LakeportAppRoot`.
- Every Lean invocation ran under both flocks with `-j1`, with the 5 pins checked before and after.
- `app_lp2.wasm` is 2,574,453 bytes and is **byte-identical across a clean rebuild**.
- natlit `lower()`/`audit()` ran on all 12 new C files. None contained an in-range literal.

**Audit**
- Stage 3b production audit: `_zero_forbidden`.
- **P2-1 passes.** None of `l_Float_ofScientific`, `l_UInt32_instUpwardEnumerable___lam__1`,
  `l_UInt32_instHasSize__2___lam__0` or `"9007199254740992"` appears in the `.wasm`, the `.js` or the
  symbol map.
- 0 `initialize_Lean*`/`Lake*` symbols, and exactly the 18 `lp2_*` exports.
- The `Lean.*` names present are the same 496 Init/Std-member names as the Stage 3b baseline bundle.

**Proofs**
- `#print axioms` shows only `propext`, `Classical.choice` and `Quot.sound`, with no `sorryAx`.
- StyledRoot laws: refused frames are 52/0 bytes, terminal frames 0/0, installed frames fit both
  caps, and every non-installed result keeps the prior context.
- `eraseView_valid`: erased views always pass `checkView`.
- Domain theorems: `move_preserves_task_count`, `savedRev_le_commitRev` (over any run of steps),
  `addTask_rejects_blank`, `addTask_appends`, `applyEvent_saves_at_most_once` and
  `clearDone_leaves_no_done`.

**Compile-time negatives**

Each case fails with the same `.lp:line:col` whether the compiler precheck catches it or Lean does
(`--no-precheck`):

| Case | Position | Error |
|---|---|---|
| `class="flex typo-nonexistent-class"` | `src/Components/TaskCard.lp:27:22` | precheck: unknown CSS class; Lean: `Unknown identifier AppCss.«typo-nonexistent-class»` |
| `TaskCardCss.doesNotExist` | `src/Components/TaskCard.lp:31:45` | precheck and Lean (unknown identifier) |
| `{cards.map fun t => <TaskCard task={t} …/>}` | `src/App.lp:88:7` | Lean: `failed to synthesize ToChildren (List Components.V) …`, plus a key hint |

**External package.** `UiKit.Badge` compiles to `.olean` and `.c`. Its class `UiKit_Badge_badge_680665`
(`sha256("ui-kit/UiKit/Badge.css")[:6]`) appears in both `bundle.css` and `bundle.lpcss`. Checking the
library standalone gives the identical class name.

**LPST**
- Every installed frame satisfies `pub = Reply2 + body + 16`.
- An independent JS encoding of the decoded patches is **byte-identical** to the Lean bodies (8 of 8
  frames).
- The first frame has 251 ops and 119 upserts (6,799 style bytes).
- Every class token in a frame exists in `bundle.css`.

**Capacity.** A tiny `publicCap` returns RejectX `capacity(1772, 100)`. Retrying with exactly those
caps installs a frame of exactly 1,772 + 100 bytes.

**Chromium**
- Typing character by character keeps the same element focused, for: the new-title `<input>`, the
  search `<input>`, the drawer title `<input>`, and the notes `<textarea>`.
- Enter adds a task.
- A real HTML5 drag of card #1 onto Done:
  - dispatches `named` 2 with `(1, 2)`;
  - changes the counts from 3/2/2 to 2/2/3;
  - shows "Saving changes…" and then "All changes saved".
- The touch long-press fallback moves a card.
- Escape closes the drawer.
- At 1440×900 the board has 3 grid tracks in one row. At 390×844 it has 1 stacked track, and
  `scrollWidth` 390 = `innerWidth` 390.
- There were 0 console errors.

Screenshots are in `/home/ubuntu/.cache/lakeport/tasks/lp-tsx-css-v1/evidence/`:
`desktop-1440x900`, `mobile-390x844`, `drag-over-1440x900`, and `details-drawer-{1440x900,390x844}`.

## Decisions and deviations (please review)

1. **Wasm32 bug found in the pinned recipe.** `lean.h` lays static scalar constructor literals out as
   two 32-bit slots only under `LEAN_EMSCRIPTEN`, and Stage 3b's `cflags_wasm()` never defines it.
   - On wasm32, `wideCaps = ⟨2147483647, 2147483647⟩` lost its second word, so every frame with held
     bytes was refused for capacity.
   - I compile **Lean-module objects** with `-DLEAN_EMSCRIPTEN`. The frozen shim keeps its exact
     Stage 3 flags.
   - The frozen closure archives contain 383 such literals in 23 C files. They were built without the
     define and are reused unchanged. Today's tests pass, but they have not been audited literal by
     literal. **This needs a parent decision.**
   - The Android manifest records `-DLEAN_EMSCRIPTEN` as required for 32-bit ABIs.
2. **`ToChildren α E F` uses ordinary parameters, not `outParam`.** Lean 4.35 rejects the `String`
   instance with outParams. The view instances are `@[default_instance]` so polymorphic components
   still resolve. The key guarantee is unchanged: there is no unkeyed `List`/`Array` instance.
3. **Capacity uses exact needs.** `Classified.enter` runs with the widest allowed caps. StyledRoot
   then applies the host caps to the whole styled frame and returns `needPublic = reply + style + 16`
   and `needHeld = held`. This replaces the spec's "upper-bound styleNeed" path, because one retry
   always suffices.
4. **Wire details**
   - `REMOVE_NODE_STYLE` is only emitted for nodes that stay mounted. A style dies with its node.
   - Drag-drop uses DataCode `.prod .nat .nat`. That is the pair code; Doc 136 writes `.pair`.
   - `onClick` is allowed only on `<button>`. Elsewhere it is a compile error with a hint.
   - Wire2 inputs have no enabled flag, so `enabled := false` surfaces only as `data-disabled`.
5. **CSS modules.**
   - The canonical path is `<package>/<path under srcDir>`. This avoids collisions between packages.
   - Global and local class constants are emitted as private definitions per module, not as a shared
     `AppCss` module.
6. **Generic runtime conventions.**
   - The command effect is configured as `commandAck`: it echoes each released command image back as
     `named` 1 after 120 ms. This is an acknowledgement only; nothing is persisted.
   - Renderer-owned attributes: `data-node`, `data-dragging`, `data-drag-over`.
   - Opt-in attributes: `data-submit`/`data-action` (Enter) and `data-hotkey` (Escape).

## Limits and unknowns

- No APK was built or run, and no Android renderer was exercised. The sibling task owns
  `packages/lakeport-android`.
- Browser evidence is headless Chromium only.
- Proofs are about the Lean model. Runtime behaviour is observed by tests, not proven.
- Platform variants are resolved per target. Signature equality across variants (Doc 135 §1.2) is
  not checked.
- Native CSS skips 6 web-only constructs, all reported with their positions in `css-report.json`:
  3 × `@keyframes`, `@media (prefers-reduced-motion)`, `.lakeport-status[hidden]` and the card's
  `::before` accent. These stay in `bundle.css` for the browser. `:focus-visible` is not skipped:
  it is mapped to the native focus flag. The layer order is theme 0, base 1, components 2,
  utilities 3, and unlayered rules get `0xFFFF`.
- Nothing was written outside the allowed trees and
  `/home/ubuntu/.cache/lakeport/tasks/lp-tsx-css-v1`. No server was started. `/dev/shm` was used
  only for the lock.
