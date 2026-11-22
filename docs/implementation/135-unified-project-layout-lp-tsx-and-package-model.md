# 135 — Unified Project Layout, `.lp` TSX Authoring, Stock Lean `.map`, and Reservoir Package Model

**Date:** 2026-11-12  
**Authority:** User architectural direction (`D14 U`)  
**Predecessors:** [134-cross-platform-css-cascade-and-native-styling-design.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/134-cross-platform-css-cascade-and-native-styling-design.md), [77-view-authoring-probe.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/77-view-authoring-probe.md)

---

## 1. Core Decisions (`D14 U` — "Don't Rock the Boat" on Lean & Lake)

1. **Unified Working Directory + `lakefile.toml` + `dist/<target>/`:**
   - Every Lakeport application or UI library is a **single unified Lake project** rooted at standard `lakefile.toml` + `lake-manifest.json` (compatible with Lean 4's official **Reservoir** package registry and `lake update`), with a `[lakeport]` configuration section for app bundle ID, entry `.lp` module, global CSS/Tailwind entry, and output directory (`dist/`).
   - Build outputs emit cleanly into **`dist/web/`**, **`dist/android/`**, **`dist/ios/`**, **`dist/linux/`**, **`dist/macos/`**, and **`dist/windows/`**, while intermediate generated `.lean`/`.olean`/`.c`/`.o` artifacts stay isolated in `.lakeport/`.
   - Host glue (`lp2_shim.c`, `DomRenderer`, Android `NativeRenderer`/`Activity` shell, `CMakeLists`, manifests) lives inside the Lakeport SDK/CLI rather than cluttering user application repositories.

2. **File Extensions — `.lp` for TSX Components, `.lean` for Pure Logic & Proofs:**
   - **`.lp`**: Lakeport TSX component modules (`App.lp`, `Components/TaskCard.lp`), lowered deterministically with 1:1 line/column span mapping to `.lakeport/gen/<Module>.lean` -> `.olean` so:
     - Humans and AI agents write natural TSX (`<div class="flex gap-2">`, `aria-label="Close"`, `<button onClick={...}>Start →</button>`, `<TaskCard .../>`) without hitting raw Lean lexer edge cases on `kebab-case` attributes or apostrophes/punctuation in text nodes.
     - **External package interoperability works natively:** Because `.lp` lowers to standard `.lean`/`.olean` (+ bundled scoped CSS metadata), any `.lp` or `.lean` file can `import` `.lp` components from external Reservoir / Git Lake packages, and pure `.lean` modules (including proof modules `*Laws.lean`) can `import` and prove theorems directly over `.lp` component functions!
   - **`.lean`**: Standard Lean 4 files for domain models, state machines, codecs, utilities, and `*Laws.lean` theorems.
   - **Platform variant suffixes (`.web.lp`, `.android.lp`, `.ios.lp`, `.desktop.lp`):** Resolved per target at build time; Lean checks that every platform variant exports the exact same `Props` and `Event`/`Field` types as the base/interface module.

3. **React-Style `{arr.map ...}` with Stock Lean `Array.map` / `List.map` and Compile-Time `key=`:**
   - **No custom collection methods or `<For>` tags:** `Array.map` and `List.map` (with Lean 4's native dot notation `arr.map fun x => ...`, `arr.filter ...`) are already built into stock Lean 4 `Init`.
   - Inside TSX children, `{...}` splices resolve through a small `ToChildren` typeclass supporting single `View`, `Option View`, `String`, and **`Array (KeyedView E F)` / `List (KeyedView E F)`**.
   - Setting `key={item.id}` on any element (`<TaskCard key={t.id} task={t} />` or `<div key={t.id}>...</div>`) produces a `KeyedView E F`. Unkeyed `Array (View E F)` / `List (View E F)` intentionally lacks a `ToChildren` instance so forgetting `key=` on a dynamic `.map` expression is a **compile-time type error** rather than a runtime React console warning.

---

## 2. Canonical Project Structure

```text
my-app/
├── lakefile.toml                  # Standard Lake/Reservoir manifest + [lakeport] section
├── lake-manifest.json             # Standard Lake lockfile
├── app.css                        # Global theme tokens (:root --*), @layer, Tailwind CSS
├── src/
│   ├── App.lp                     # Root TSX component & Entry2 session spec
│   ├── Domain/
│   │   ├── Model.lean             # Pure Lean types, validation & state transitions
│   │   └── ModelLaws.lean         # Optional formal proofs (0 runtime bytes)
│   └── Components/
│       ├── TaskCard.lp            # Shared TSX component using stock `arr.map`
│       ├── TaskCard.css           # Scoped local CSS (`import_css CardCss from "./TaskCard.css"`)
│       ├── ShareSheet.lp          # Default cross-platform component
│       └── ShareSheet.android.lp  # Optional target-specific override
├── assets/                        # Static icons, fonts, images
├── .lakeport/                     # Hidden build cache (generated .lean, .olean, C, .lpcss, obj)
└── dist/                          # Target build artifacts (`lakeport build <target>`)
    ├── web/
    ├── android/
    ├── ios/
    └── linux/
```
