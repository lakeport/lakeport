# 134 — Cross-Platform CSS Cascade, Scoped Component Stylesheets, and Lynx-Style Native Layout Design

**Date:** 2026-11-12  
**Authority:** User architectural direction (`D13 U`)  
**Status:** Adopted architectural design for Lakeport M5/M11 styling & layout

Current implementation authority is [214](214-pre-release-unfreeze-plan.md) and
[230](230-native-engine-extraction-handoff.md). No pre1.0 interface is frozen.
The current native direction shares C codecs, style/layout/motion and owning
frames across hosts; the earlier per-host engine descriptions below are design
history, not a requirement to retain duplicated implementations. Browser CSS
remains native to the browser. Platform fidelity is established separately by
source-bound receipts; Apple integration is deferred in the current tranche.

---

## 1. Core Architectural Decision (`D13 U`)

1. **Standard `.css` as the Single Styling Language Across All Platforms:**
   - Lakeport adopts **standard Web CSS** (with real cascade, `@layer`, `var(--*)` custom properties, typography inheritance, `@media` queries, `:hover` / `:focus` / `:disabled` / `[data-*]` states, and Flexbox / CSS Grid) across Web, Android, iOS, macOS, Windows, and Linux.
   - PostCSS / **Tailwind CSS v4** pipelines work out of the box: Tailwind scans `.lean` source files and emits standard `@layer theme, base, components, utilities` CSS consumed identically by Web and Native builds.
2. **Web Target = Zero CSS Runtime Overhead:**
   - On Web, compiled `.css` bundles are served directly to the browser and `DomRenderer` applies `class` (and optional inline `--*` variables) to DOM nodes.
3. **Native Targets (Android `View`, iOS `UIView`, Desktop) = Lynx-Style Native CSS Engine:**
   - At build time, `.css` files compile into a compact, deterministic binary stylesheet IR (`.lpcss`) containing pre-parsed selector specificity, `@layer` order, `@media` conditions, `var(--*)` dependency graphs, and property tables.
   - At runtime on native hosts, a generic Lakeport Native Style & Layout Engine resolves the **real CSS cascade + inheritance** against the `ViewMirror` tree and computes Flexbox/Grid layout (e.g. via Taffy / native text measurement) onto real platform widgets (`android.widget.*`, `UIView`, AppKit/Win32/GTK), preserving native OS control behavior & accessibility when paint properties are left unspecified.
4. **Compile-Time Class Name Verification in Lean:**
   - Unknown, misspelled, or unresolvable CSS class names referenced in Lean `View` code are **compile-time errors** during Lean elaboration.

---

## 2. Two-Tier Scoping Model: Component-Local `.css` + Global `@layer` / Utilities

Supporting **both** component-local `.css` imports (with deterministic hash suffixes) and a global/utility stylesheet (`app.css` / Tailwind) avoids name collisions without breaking Tailwind or intentional theming:

1. **Component-Local `.css` (`Card.module.css` / `import_css!`):**
   - Imported locally by a Lean component module, generating a typed Lean namespace (`CardCss.card`, `CardCss.header`).
   - Class names rewrite deterministically to **`<Module>_<localName>_<hash6>`** (e.g. `TaskCard_card_3f91a0`), where `<hash6>` is a **deterministic SHA-256 prefix of the canonical module path** (never a random runtime `nanoid`, preserving reproducible `.olean` / `.wasm` / `.lpcss` / SSR builds and hot-reload stability).
   - Keeps human-readable class prefixes in DOM/native inspectors while guaranteeing zero cross-component selector clashes.
   - Supports `:global(...)` escape hatches (like CSS Modules / Svelte) when a local stylesheet intentionally reacts to an ancestor global state such as `:global(.dark) .card`.
   - CSS custom properties (`--*`) and inheritable text properties (`color`, `font-size`) still cascade naturally across component boundaries.
2. **Global / Utility Stylesheet (`app.css` / Tailwind):**
   - Unhashed global classes (`@layer theme, base, components, utilities`) checked at compile time via a typed macro (e.g. `cx` / `tw!"flex gap-3 p-4"`) against the compiled global class table.
   - Combines cleanly with local classes: `cx [CardCss.card, tw!"flex items-center gap-2"]` elaborates at compile time to a single validated `class` string (`"TaskCard_card_3f91a0 flex items-center gap-2"`).
3. **Flat Runtime Execution:**
   - Because local scoping lowers at build time to ordinary flat class names (`.TaskCard_card_3f91a0`), neither the browser nor the Lynx-style native `.lpcss` cascade engine needs shadow-DOM runtime machinery.

## Implementation evidence update (2026-11-16)

D13 remains the target guarantee. The [real Tailwind v4 coverage audit](213-tailwind-v4-native-coverage.md)
records parser, binary metadata and native colour work plus explicit remaining
gates. Both real compiler output modes compile, but warnings and unverified
rendering features mean full utility coverage and cross-target visual parity
have not yet been established. Do not interpret the architectural commitment as
an executed conformance receipt.
