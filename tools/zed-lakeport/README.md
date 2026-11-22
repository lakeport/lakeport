# Lakeport for Zed

Zed extension providing Tree-sitter syntax support and bidirectional Lean 4 + Tailwind CSS v4 LSP (`lakeport-lsp`) for `.lp` files.

## Features

- **Tree-sitter grammar** (`grammars/tree-sitter-lakeport/grammar.js`) and Zed queries (`highlights.scm`, `brackets.scm`, `indents.scm`, `outline.scm`, `injections.scm`) covering Lean 4 declarations, TSX/HTML tags, component tags, Tailwind class tokens, `import_css`, `tw "..."`, `cx [...]`, and recursive `{expr}` Lean interpolations.
- **LSP Adapter** (`src/lib.rs`): launches `lakeport-lsp` from Zed settings, `PATH`, or local monorepo `tools/lakeport-lsp/dist/lakeport-lsp.cjs`.

## Installing as a Dev Extension in Zed

1. Build `lakeport-lsp`:
   ```bash
   cd tools/lakeport-lsp && npm run build
   ```
2. Add `tools/lakeport-lsp/bin` to your `PATH` (or configure `settings.json` below).
3. In Zed, open the Command Palette and run **`zed: install dev extension`**, then select `tools/zed-lakeport`.

### Optional Zed `settings.json`

```json
{
  "lsp": {
    "lakeport-lsp": {
      "binary": {
        "path": "node",
        "arguments": ["/path/to/lakeport/tools/lakeport-lsp/dist/lakeport-lsp.cjs"]
      },
      "initialization_options": {
        "leanServerMode": "auto",
        "enableTailwind": true
      }
    }
  }
}
```
