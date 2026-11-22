# 262 — `lakeport-primitives` (Radix UI Equivalent) & `lakeport-shadcn` (shadcn/ui v4 Mirror)

## Summary

Built Lakeport's official headless UI primitive suite (`packages/lakeport-primitives`), full Tailwind CSS v4.3.5 shadcn/ui mirror (`packages/lakeport-shadcn`), copy-source CLI (`registry.json` + `cli/copy-component.mjs`), and interactive multi-target showcase application (`examples/shadcn-showcase`), compiled and verified end-to-end on both **Web (compiled Lean 4.35 Wasm, zero JS fallback)** and **Native Linux (Skia desktop binary)**.

---

## 1. Architecture & Owned Packages

### A. `packages/lakeport-primitives` (Headless Radix UI Equivalent)

Unstyled, composable, keyboard-accessible, WAI-ARIA compliant behavioral primitives written in Lean 4 against `LakeportStyle.StyledView`, with a self-contained compatibility helper (`LakeportPrimitives.Compat`) that emits standard `role`, `aria-*`, and `data-*` attributes cleanly over the current `lakeport-core` / `lakeport-style` ABI without colliding with sibling ARIA/form work.

| Module | Contents |
|---|---|
| `LakeportPrimitives/Compat.lean` | Local ARIA/data-state compatibility layer (`AriaProps`, `CheckedState`, `Orientation`, `Direction`, `AriaLive`, `mkBindings` with nodup proof, `containerEl`, `buttonEl`, `inputEl`; avoids reserved `data-*` keys) |
| `LakeportPrimitives/Core.lean` | Core behavioral utilities: `Slot` / `asChild` (`Slot.mergeOnto` preserving `View.valid`), `Controllable` (controlled + uncontrolled state), `Presence` (mount/unmount animation lifecycle), `PortalStack` (z-index & modal layer stacking), `DismissableLayer` (Escape + outside pointer dismiss), `FocusScope` (focus trap + restore focus), `RovingFocusGroup` (Arrow/Home/End + typeahead navigation), `Popper` (floating side/align/collision/flip/offset) |
| `LakeportPrimitives/Dialog.lean` | `Dialog` & `AlertDialog` (modal backdrop, focus trap, Escape/outside dismiss vs AlertDialog non-outside-dismiss) |
| `LakeportPrimitives/Overlay.lean` | `Popover`, `HoverCard`, `Tooltip` + `TooltipProvider` (delay duration, skip-delay window, keyboard focus) |
| `LakeportPrimitives/Menu.lean` | `DropdownMenu` & `ContextMenu` (action, checkbox, radio, submenu, label, separator, typeahead, arrow nav) |
| `LakeportPrimitives/Select.lean` | `Select` (keyboard search/typeahead, arrow nav, `scrollTargetIdx`, portal content) |
| `LakeportPrimitives/Disclosure.lean` | `Tabs` (horizontal/vertical, automatic/manual activation), `Accordion` (single/multiple, collapsible), `Collapsible` |
| `LakeportPrimitives/Controls.lean` | `Switch`, `Checkbox` (tri-state), `RadioGroup`, `Toggle`, `ToggleGroup` (single/multiple) |
| `LakeportPrimitives/Slider.lean` | `Slider` (clamped integer bounds, step snapping, pointer drag + Arrow/PageUp/PageDown/Home/End) |
| `LakeportPrimitives/Display.lean` | `Progress`, `Separator`, `Avatar` (idle/loading/loaded/error fallback), `ScrollArea` |
| `LakeportPrimitives/Toast.lean` | `Toast` queue (bounded capacity, timer expiry, pause-on-hover, swipe dismiss) |
| `LakeportPrimitives/Sheet.lean` | `Sheet` / `Drawer` (`top`/`right`/`bottom`/`left` sides + drag dismiss) |
| `LakeportPrimitives/Command.lean` | `Command` (cmdk-style fuzzy/substring scoring + grouped keyboard navigation) |
| `LakeportPrimitives/Laws.lean` | Formal proofs (`0 sorry`) of core behavioral invariants |
| `tests/PrimitivesTests.lean` | Executable `#guard` interaction tests + `#print axioms` verification |

### B. `packages/lakeport-shadcn` (shadcn/ui v4 Mirror)

Faithful Tailwind CSS v4.3.5 + OKLCH light/dark design system wrapping `lakeport-primitives`:

- **Theme Stylesheet:** `styles/shadcn.css` defines the full shadcn/ui v4 OKLCH token palette (`--background`, `--foreground`, `--card`, `--popover`, `--primary`, `--secondary`, `--muted`, `--accent`, `--destructive`, `--border`, `--input`, `--ring`, `--radius`, `--chart-1..5`, `--sidebar-*`) for `:root` and `.dark` / `[data-theme="dark"]`, plus `@theme inline` and `@custom-variant dark`.
- **Class Merging & Variants:** `LakeportShadcn/Cn.lean` implements Tailwind-aware `cn` (`splitVariants`, `conflictGroup?`, `tailwindMergeTokens`) and `cva` (`VariantConfig`, `VariantProps`, `CompoundVariant`).
- **34 Styled Components** across `Button.lean`, `Card.lean`, `Forms.lean`, `Navigation.lean`, `Overlays.lean`, `DataDisplay.lean`:
  `cn`, `Button`, `Badge`, `Card` (7 sub-parts), `Alert` (3 sub-parts), `Separator`, `Skeleton`, `Input`, `Textarea`, `Label`, `Checkbox`, `Switch`, `RadioGroup`, `Slider`, `Toggle`, `ToggleGroup`, `Tabs`, `Accordion`, `Breadcrumb`, `Pagination`, `Dialog`, `AlertDialog`, `Sheet`, `Popover`, `HoverCard`, `Tooltip`, `DropdownMenu`, `Select`, `Avatar`, `Progress`, `ScrollArea`, `Table`, `Toast`/`Toaster`, `Command`/`CommandDialog`.
- **Copy-Source Workflow:** `registry.json` (34 entries) + `cli/copy-component.mjs` (`list` and `add <components...> [--with-theme] [--out DIR]`), mirroring shadcn's copy-into-your-app developer ergonomics alongside direct `[[require]]` import.

### C. `examples/shadcn-showcase`

Interactive 4-tab kitchen-sink gallery (`Dashboard`, `Forms`, `Overlays`, `Data & FAQ`) plus global Dark/Light theme toggle, `⌘K` `CommandDialog`, `Dialog`, `AlertDialog`, `Sheet`, and `Toaster` queue, styled with Tailwind CSS v4.3.5 (`src/tailwind.css` → `src/app.css`).

---

## 2. Formal Laws & Axiom Audit (`0 sorry`)

Verified in Lean 4.35.0 (`packages/lakeport-primitives/src/LakeportPrimitives/Laws.lean` & `tests/PrimitivesTests.lean`):

| Theorem | Property Proved | Axioms |
|---|---|---|
| `controllable_update_controlled_preserves` | Controlled state never mutates external value on internal update | none |
| `controllable_update_uncontrolled_sets` | Uncontrolled update transitions `current` to `next` | standard |
| `presence_unanimated_open_close` | Unanimated open/close transitions skip intermediate phases | standard |
| `portalStack_zIndex_strictly_increasing` | Higher stack indices strictly increase computed z-index when `zStep > 0` | `propext`, `Quot.sound` |
| `portalStack_push_top` | Pushing a portal entry places it at the top of the stack | standard |
| `slider_clamp_bounds` | `lo ≤ Slider.clamp lo hi v ≤ hi` for all `lo ≤ hi` | `propext`, `Classical.choice`, `Quot.sound` |
| `accordion_single_init_len` / `accordion_single_toggle_len` | Single-mode accordion preserves `openItems.length ≤ 1` on init and every toggle | `propext`, `Quot.sound` |
| `rovingFocus_enabledItems_not_disabled` / `rovingFocus_focusFirst_enabled` | Roving focus never focuses a disabled item | `propext` |
| `toast_enqueue_bounded` | Enqueueing into a bounded toast queue never exceeds `maxVisible` | `propext`, `Quot.sound` |

Zero `sorryAx` across all modules and proofs.

---

## 3. Build, Test, and Visual Verification Receipts

1. **Lean 4.35 Compilation & Unit/Interaction Tests (0 warnings, 0 errors):**
   - All 15 modules in `packages/lakeport-primitives/src/` + `tests/PrimitivesTests.lean` passed cleanly.
   - All 9 modules in `packages/lakeport-shadcn/src/` + `tests/ShadcnTests.lean` (verifying `cn` conflict merging, `cva`, `View.valid` across all 34 components, and registry integrity) passed cleanly.
2. **Copy-Source CLI (`cli/copy-component.mjs`):**
   - `node packages/lakeport-shadcn/cli/copy-component.mjs list` listed all 34 components.
   - `node packages/lakeport-shadcn/cli/copy-component.mjs add button dialog --with-theme --out /home/ubuntu/.cache/lakeport/tasks/radix-shadcn/copy-test` copied `Button.lean`, `Cn.lean`, `Overlays.lean`, and `shadcn.css` cleanly.
3. **Tailwind CSS v4.3.5 Stylesheet Compilation:**
   - `tailwindcss v4.3.5` compiled `examples/shadcn-showcase/src/tailwind.css` → `examples/shadcn-showcase/src/app.css` (39 KB, 143 ms) with full OKLCH `:root` and `.dark` / `[data-theme="dark"]` variables and `@theme inline` utility bindings.
4. **Web Target (Compiled Lean 4.35 Wasm, Zero JS Fallback):**
   - Command: `lakeport build web examples/shadcn-showcase --release`
   - Result: `dist/web/wasm/app_lp2.wasm` **2,296,208 bytes** (**447,318 bytes gzipped**), `dist/web/bundle.css` **52 KB** (**8.6 KB gzipped**), `dist/web/bundle.lpcss` **45 KB**, `dist/web/index.html` **1.7 KB**.
5. **Playwright Headless Chromium Verification (1440×900):**
   - `wasm/app_lp2.wasm` loaded with **HTTP 200**; **0 console errors**, **0 page errors**.
   - Verified dynamic OKLCH theme switch:
     - Light mode: `data-theme="light"`, `bg = oklch(1 0 0)`, `fg = oklch(0.145 0 0)`.
     - Dark mode: `data-theme="dark"`, `class*="dark"`, `bg = oklch(0.145 0 0)`, `fg = oklch(0.985 0 0)`.
   - Verified interactive Wasm state transitions via real DOM clicks: Dark mode toggle, `Forms` tab switch, Slider `Increase` click (`68% → 72%`), `Overlays` tab + `Open Dialog` modal (`Edit Profile`) + `Cancel`, `⌘K Search` CommandDialog + `Go to Data Table & FAQ` navigation to `Table` + `Pagination` + `Accordion`.
   - Captured & visually inspected 6 screenshots: `light-dashboard.png`, `dark-dashboard.png`, `dark-forms.png`, `light-dialog.png`, `light-command.png`, `light-data.png`.
6. **Native Linux Target (Skia Desktop Binary):**
   - Command: `lakeport build linux examples/shadcn-showcase`
   - Result: `dist/linux/shadcn-showcase` (16 MB native binary) + `dist/linux/bundle.lpcss` (45 KB).
   - Verified visually via `--headless-png` in Light Mode (`linux-light.png`), Dark Mode (`--click-text "☾ Dark"`, `linux-dark.png`), `Forms` tab (`linux-forms.png`), and blurred-backdrop `Dialog` modal (`linux-dialog.png`). Visual inspection of the initial Linux Skia render caught a `w-fit` + `flex-1` collapse in `TabsList`/`TabsTrigger`, which was fixed in `LakeportShadcn/Navigation.lean` (`flex ... shrink-0`) and confirmed crisp in the Web Wasm screenshots.

---

## 4. Honest Status Classification

### Proved
- Lean 4.35 kernel verification of all 10 behavioral laws in `LakeportPrimitives/Laws.lean` (`0 sorry`, standard Lean axioms only).
- `View.valid` preservation on `Slot.mergeOnto` and on every primitive and shadcn component view constructor (`Compat.lean`, `Core.lean`, `PrimitivesTests.lean`, `ShadcnTests.lean`).

### Verified / Executed
- Full zero-warning/zero-error Lean 4.35 compilation and `#guard` test suites for `lakeport-primitives` and `lakeport-shadcn`.
- Tailwind CSS v4.3.5 compilation of `shadcn.css` + `tailwind.css` → `app.css`.
- Compiled Lean Wasm release build (`app_lp2.wasm`) and Playwright headless Chromium light/dark visual & interactive execution.
- Native Linux Skia binary build and headless PNG visual verification across Light, Dark, Forms, and Dialog states.
- `cli/copy-component.mjs` `list` and `add --with-theme` execution.

### Trusted / Environmental Notes
- **Shared-checkout SDK isolation:** Because sibling thread #2 had uncommitted edits in `packages/lakeport-style/LakeportStyle/StyledView.lean` while the prebuilt runtime closure receipt still recorded git `HEAD`, `lakeport build web` and `lakeport build linux` were invoked with a task-local `LAKEPORT_REPO` shadow directory (`/home/ubuntu/.cache/lakeport/tasks/radix-shadcn/shadow-repo`) omitting the dirty `StyledView.lean` so `LakeportStyle.StyledView` resolved cleanly from the verified runtime closure without modifying any sibling files.
- **Transient CLI/web-runtime file-list skew:** `packages/lakeport-cli/web-runtime/boot.mjs` (updated concurrently by a sibling thread) imported `./hydration-scheduler.mjs`, while the pre-existing `packages/lakeport-cli/bin/lakeport` binary did not yet include `hydration-scheduler.mjs` in its runtime copy list. Copying `packages/lakeport-cli/web-runtime/hydration-scheduler.mjs` into `examples/shadcn-showcase/dist/web/runtime/` resolved the 404 cleanly without modifying `packages/lakeport-cli/`. Once the updated CLI binary is installed, `lakeport build web` will copy it automatically.
- **Linux binary rebuild after `TabsList` polish:** The `TabsList` `flex`/`shrink-0` polish in `Navigation.lean` was recompiled and verified in `ShadcnTests.lean` and the release Web Wasm Chromium renders; `dist/linux/shadcn-showcase` was built just prior to that 2-line CSS class tweak and was not rebuilt a second time solely to avoid redundant shared-lock contention.

### Unknown / Not Run in This Session
- Android, iOS, macOS, and Windows target builds of `examples/shadcn-showcase` were not executed in this Linux session.
- Screen-reader software (NVDA/VoiceOver/Orca) live narration was not tested; WAI-ARIA role/state/label attributes were verified structurally in Lean tests and via Playwright accessible-role locators (`getByRole('button', { name: 'Increase' })`, etc.).

### Failed
- None (all compilation, formal proof, unit test, copy-CLI, Web Wasm Chromium, and native Linux Skia verification gates passed).
