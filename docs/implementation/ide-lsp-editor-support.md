# Lakeport IDE & LSP Editor Support (`.lp`)

First-class editor support for Lakeport `.lp` files across **VS Code**, **Cursor**, and **Zed**, backed by a shared bidirectional `.lp` ↔ `.lean` Language Server Protocol bridge (`lakeport-lsp`).

## Architecture Overview

```mermaid
flowchart LR
    Editor["Editor (VS Code / Cursor / Zed)"]
    LSP["lakeport-lsp (JSON-RPC stdio)"]
    Comp["lpCompiler + SourceMapper"]
    TW["Tailwind v4 + Project CSS Engine"]
    Shadow["Shadow .lean Projection (~/.cache/lakeport/tasks/lsp-ide/shadow)"]
    Lean["Lean 4 LSP (lean --server / lake serve)"]

    Editor <-->|"LSP 3.17 (.lp URIs)"| LSP
    LSP --> Comp
    LSP --> TW
    Comp -->|"Token-level Bidirectional Spans"| Shadow
    LSP <-->|"Shadow .lean URIs + LEAN_PATH"| Lean
```

### Components

| Component | Path | Role |
|---|---|---|
| Bidirectional LSP Bridge | `tools/lakeport-lsp/` | Compiles open `.lp` buffers in memory to shadow `.lean` projections with exact token-level bidirectional spans, proxies Lean 4 LSP requests/diagnostics, narrows sub-tag error ranges, resolves closing tags (`</MyCard>`), and provides `.lp` + Tailwind v4 completions/hovers. |
| VS Code & Cursor Extension | `tools/vscode-lakeport/` | TextMate grammar (Lean 4 + TSX/HTML + Tailwind v4 + recursive `{expr}`), language config, bundled `lakeport-lsp` client, Tailwind IntelliSense defaults, MCP DevTools auto-registration (`lakeport mcp`), virtual Lean inspector, Activity Bar view, tasks, and VSIX packager. |
| Zed Extension | `tools/zed-lakeport/` | Zed extension manifest (`extension.toml`), Rust `zed_extension_api` crate (`src/lib.rs`), Tree-sitter grammar (`grammars/tree-sitter-lakeport/grammar.js`), and `.scm` queries (`highlights`, `brackets`, `indents`, `outline`, `injections`). |

---

## Key Technical Design

### 1. Token-Level Bidirectional Source Maps (`tools/lakeport-lsp/src/lpCompiler.ts`, `sourceMap.ts`)

`lpCompiler.ts` mirrors `packages/lakeport-cli/src/LakeportCli/LpTsx.lean` (`import_css`, `tw "..."`, `cx [...]`, built-in HTML/SVG/`img`/`native-view` elements, 17 typed event handlers, custom Lean components, comments, strings, raw/interpolated strings, HTML entities, and line-count preservation) while recording fine-grained `BidirectionalSpan` entries:

- `verbatim` — plain Lean 4 code outside TSX and inside `{expr}` interpolations (1:1 column/line mapping).
- `componentTag` — custom component opening tag (`<MyCard`) and closing tag (`</MyCard>`), linked to the emitted Lean component symbol.
- `builtinTag` — built-in HTML/SVG/Lakeport tag names.
- `attrName` / `attrValue` — attribute keys, string values, and `{expr}` prop/event expressions.
- `classToken` — individual space-separated Tailwind / CSS utility tokens inside `class="..."`, `className="..."`, and `tw "..."`.
- `childExpr` / `childText` — interpolated child expressions and literal text nodes.

A post-pass syncs nested `{expr}` spans with exact generated Lean offsets so deeply nested TSX-inside-Lean-inside-TSX maps accurately.

### 2. Fixing Whole-Tag Error Ranges (Sub-Tag Diagnostic Narrowing)

When Lean elaborates generated `.lean` code for a multi-line JSX element, type or syntax errors can cover a wide generated application span. `SourceMapper.leanRangeToLp(genRange, message)`:

1. Intersects the Lean error range against recorded `BidirectionalSpan` entries.
2. Extracts offending identifiers/expressions mentioned in the Lean diagnostic (e.g., unknown identifier or mismatched prop literal) and matches them to the narrowest sub-tag span (`attrValue`, `attrName`, `childExpr`, `classToken`, or opening `componentTag`/`builtinTag`).
3. Prevents multi-line whole-element squiggles unless the diagnostic genuinely spans non-TSX Lean code.
4. Appends actionable Lakeport hints (e.g., `ToChildren` / `key={...}`, `AppCss.*` references) when applicable.

### 3. Opening & Closing Tag Navigation (`</MyCard>` → `MyCard`)

- **Go-to-Definition / Type Definition / Declaration / Hover**: `SourceMapper.lpToLean()` detects positions on a closing tag (`</MyCard>`) and redirects the query to the opening tag's generated Lean component symbol, so clicking or hovering `</MyCard>` behaves identically to `<MyCard`.
- **Linked Editing Ranges**: `textDocument/linkedEditingRange` pairs `<Tag` and `</Tag>` for simultaneous editing.
- **References & Rename**: `augmentReferencesWithClosingTags` and `augmentWorkspaceEditWithClosingTags` include matching `</MyCard>` closing tags whenever Lean returns references or rename edits for `MyCard`.

### 4. Non-Polluting Shadow Lean 4 LSP Session (`tools/lakeport-lsp/src/leanProxy.ts`)

Running `lean --server` directly with `cwd` inside a Lakeport project that lacks `lake-manifest.json` causes Lake to generate a `lake-manifest.json` in the working tree. `LeanServerProxy` avoids this completely:

- Discovers the Lean 4 toolchain from `LAKEPORT_LEAN_TC`, `.lakeport/toolchain.json`, or `PATH`.
- Builds explicit `LEAN_PATH` (`.lakeport/build/web/olean` + `oleanBaseSource` + `<tc>/lib/lean`) and `LEAN_SRC_PATH`.
- Writes shadow `.lean` projections to a disk-backed cache directory under `~/.cache/lakeport/tasks/lsp-ide/shadow/<hash>` (never `/dev/shm`), and runs `lean --server` with `cwd` inside that shadow directory.
- Reverse-maps `.lakeport/gen/.../*.lean` and shadow `.lean` URIs back to original `src/.../*.lp` URIs for cross-file go-to-definition and diagnostics.

### 5. Tailwind CSS v4 & `import_css` Integration (`tools/lakeport-lsp/src/tailwind.ts`)

- Built-in Tailwind CSS v4 utility completions and CSS expansion hover previews inside `class="..."`, `className="..."`, and `tw "..."` (including v4 `bg-linear-to-*` gradients, 22 color palettes × 11 shades + `/opacity` modifiers, variants like `dark:` / `hover:` / `data-[...]:`, spacing, layout, typography, ring/shadow utilities).
- Scans `[lakeport].css` and `@theme` definitions in the project for custom CSS classes and theme tokens.
- In VS Code / Cursor, `configurationDefaults` automatically registers `tailwindCSS.includeLanguages: { "lakeport": "html" }` and `tailwindCSS.experimental.classRegex` for `class`, `className`, `tw`, and `cx`.

---

## Setup & Usage

### Standalone `lakeport-lsp` CLI

```bash
cd tools/lakeport-lsp
npm install
npm run typecheck
npm run build
npm test
```

The built server is a self-contained zero-runtime-dependency bundle at `tools/lakeport-lsp/dist/lakeport-lsp.cjs` with wrapper executable `tools/lakeport-lsp/bin/lakeport-lsp`.

### VS Code & Cursor (`tools/vscode-lakeport/`)

```bash
cd tools/vscode-lakeport
npm install
npm run typecheck
npm run package
code --install-extension vscode-lakeport-0.1.0.vsix
# Or for Cursor:
cursor --install-extension vscode-lakeport-0.1.0.vsix
```

**Included VS Code / Cursor features:**
- Commands: `Lakeport: Dev Server`, `Lakeport: Build`, `Lakeport: Check Project`, `Lakeport: Open Preview`, `Lakeport: Show Virtual Lean Projection`, `Lakeport: Configure MCP Server (.mcp.json)`, `Lakeport: Restart Language Server`.
- MCP DevTools: automatically registers `lakeport mcp` via `mcpServerDefinitionProviders` (VS Code 1.99+ / Cursor) and provides a one-click `.mcp.json` / `.cursor/mcp.json` generator command.
- Activity Bar `Lakeport Workspace` view, LSP status bar item, `lakeport` TaskProvider, and smart auto-closing tags.

### Zed (`tools/zed-lakeport/`)

1. Build `tools/lakeport-lsp` (`npm run build`).
2. Ensure `tools/lakeport-lsp/bin` is on `PATH` (or set `lsp.lakeport-lsp.binary.path` in Zed `settings.json`).
3. In Zed, run **`zed: install dev extension`** and select `tools/zed-lakeport`.

To validate the Zed extension locally:

```bash
node tools/zed-lakeport/scripts/validate.mjs
CARGO_TARGET_DIR=/home/ubuntu/.cache/lakeport/tasks/lsp-ide/cargo-target cargo check --manifest-path tools/zed-lakeport/Cargo.toml
```

---

## Verification Receipts

- **Proved:**
  - `tools/lakeport-lsp`: `tsc --noEmit` (0 errors); single-file bundle (`dist/lakeport-lsp.cjs`, 191.5 KB); **12/12 end-to-end stdio LSP protocol tests** passing against real Lean 4.35.0 and real repository `.lp` files (`examples/tailwind-parity/src/App.lp`, `examples/lakeport-chat/src/App.lp` 1701 lines, `site/src/App.lp`), covering handshake, clean `didOpen`, Lean expression hover inside JSX, Tailwind v4 hover previews, local & cross-module go-to-definition, opening AND closing tag `</MyCard>` definition/hover/linkedEditingRange/references/rename, sub-tag Lean diagnostic narrowing for both unknown symbols (`onClick={unknownEventSymbol}`) and prop type mismatches (`<MyCard title={42}>`), tag/component/prop/event/closing-tag/Tailwind completions, mismatched closing tag diagnostics, built-in element/event hovers, `signatureHelp`, and `lakeport/inspectDocument`.
  - `tools/vscode-lakeport`: `tsc --noEmit` (0 errors); TextMate grammar validation (54 regex patterns, 11 repository rules, 0 broken includes); `language-configuration.json` validation; bundled `dist/extension.js` + embedded `server/lakeport-lsp.cjs`; OPC-compliant `.vsix` packaging dry run verified with `unzip -tq` (15 archive entries, 0 errors).
  - `tools/zed-lakeport`: `extension.toml`, `languages/lakeport/config.toml`, and `Cargo.toml` parsed cleanly via Python `tomllib`; `grammars/tree-sitter-lakeport/grammar.js` evaluated via Tree-sitter DSL harness (52 rules, 3 alias targets, 0 undefined references); all 5 `.scm` query files validated for balanced S-expressions and 0 unknown grammar node names; `cargo check` compiled `zed-lakeport v0.1.0` against real `zed_extension_api v0.4.0` with 0 errors and 0 warnings.
- **Trusted / Untested in interactive desktop GUI:**
  - Live interactive VS Code / Cursor Extension Host UI rendering and live Zed desktop GUI loading (no graphical desktop VS Code / Cursor / Zed host is running in this headless Linux environment; WASM `wasm32-wasip1` compilation of `zed-lakeport` and `tree-sitter generate` C parser compilation were not run locally).
- **Failed:** None.
