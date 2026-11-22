# Lakeport for VS Code & Cursor

First-class editor & IDE support for Lakeport (`.lp`) applications.

## Features

- **Rich `.lp` Syntax Highlighting**: Combined Lean 4 + TSX/HTML tag grammar with Tailwind CSS v4 class tokens, recursive `{expr}` Lean interpolation, `import_css`, `tw "..."`, and `cx [...]`.
- **Bidirectional Lean 4 LSP (`lakeport-lsp`)**:
  - **Sub-tag diagnostic precision**: Maps Lean type/syntax errors directly to offending attributes, expressions, or tags instead of highlighting whole multi-line elements.
  - **Opening & closing tag navigation**: Go-to-definition, hover, references, linked editing, and rename work seamlessly on both `<MyCard>` and `</MyCard>`.
  - **Built-in `.lp` intelligence**: Tag, custom component, typed prop, event handler, enum attribute, and `import_css` completions & hovers.
- **Tailwind CSS v4 IntelliSense**: Built-in v4 utility completions & CSS hover previews (including `bg-linear-to-*`, opacity modifiers, variants, and `@theme` / project CSS tokens), plus automatic `tailwindCSS.includeLanguages` and `classRegex` defaults for the official Tailwind CSS IntelliSense extension.
- **MCP DevTools Integration**: Auto-registers `lakeport mcp` via `mcpServerDefinitionProviders` and provides `Lakeport: Configure MCP Server (.mcp.json)` for VS Code, Claude Code, and Cursor.
- **Workspace Tools**: Activity Bar view, status bar LSP indicator, virtual Lean projection viewer (`Lakeport: Show Virtual Lean Projection`), auto-closing tags, and `dev` / `build` / `check` / `test` tasks.

## Building & Installing Locally

```bash
cd tools/vscode-lakeport
npm install
npm run typecheck
npm run package
code --install-extension vscode-lakeport-0.1.0.vsix
# Or in Cursor:
cursor --install-extension vscode-lakeport-0.1.0.vsix
```
