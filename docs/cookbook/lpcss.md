# Stylesheets and `.lpcss` compilation (`lpcss`)

Lakeport compiles standard CSS (and optional Tailwind CSS v4 output) into `.lpcss` v1 binary stylesheets for native targets and validates classes referenced in `.lp` files. Use `lakeport compile-lpcss` and `lakeport inspect-lpcss` to test and inspect how rules, custom properties, media queries, and skipped constructs compile.

## API and CLI commands

- `lakeport compile-lpcss <in.css> <out.lpcss> [--json <rules.json>]` — parses `<in.css>`, flattens rules, prints warnings for skipped constructs, writes `.lpcss` v1 binary, and optionally writes a decoded JSON sidecar (`schema: "lakeport.lpcss-fixture/1"`).
- `lakeport inspect-lpcss <file.lpcss>` — decodes a compiled `.lpcss` binary and prints its JSON summary (`version`, `flags`, rule count, keyframes, strings).
- `lakefile.toml` configuration: `[lakeport] css = "src/app.css"`.
- `.lp` scoped CSS imports: `import_css MyCss from "./My.css"` generates `LakeportStyle.ClassName` bindings (e.g. `MyCss.cardTitle` for `.card-title`).
- Inline CSS custom properties in `.lp`: any `--foo={expr}` attribute lowers to `LakeportStyle.Attrs.styleVars`.

## Minimal example

Checked by: `docs/cookbook/fixtures/src/app.css`

```css
:root {
  --surface: #ffffff;
  --ink: #0f172a;
  --accent: #0f766e;
  --border: #cbd5e1;
}
```

```css
.cb-card {
  padding: 16px;
  border: 1px solid var(--border);
  border-radius: 10px;
  background-color: var(--surface);
}
```

```css
.cb-spacer {
  height: var(--lp-spacer-px, 0px);
}
```

```css
[data-active="true"] {
  outline: 2px solid var(--accent);
}
```

Compile and inspect from the command line:

```sh
lakeport compile-lpcss docs/cookbook/fixtures/src/app.css /tmp/app.lpcss --json /tmp/app.rules.json
lakeport inspect-lpcss /tmp/app.lpcss
```

## Units, limits, and edge cases

Verified in `packages/lakeport-cli/src/LakeportCli/LpCss.lean` and `packages/lakeport-cli/src/LakeportCli/Cli.lean`:

- Binary format: `.lpcss` v1 little-endian header (`magic = 0x5343504C` / `"LPCS"`, `version = 1`, `headerBytes = 24`).
- Unsupported or skipped CSS rules emit `lpcss-compile: warning: <pos>: skipped <what> (<reason>)` on stderr and are listed in the `--json` sidecar's `warnings` array; inspect warnings whenever a native style looks different from web.
- When using Tailwind CSS v4 (`src/tailwind.css`), regenerate `src/app.css` (e.g. `tailwindcss -i src/tailwind.css -o src/app.css`) before `lakeport check` or `lakeport build` so new utility classes exist in `src/app.css`.
- Non-finite media bounds or negative aspect ratios fail compilation with `.lpcssError`.
- Native packagers verify header extension flags against `LpCss.nativeReaderFlags` (`0xFFFF`) before bundling.

## See also

- `lakeport docs elements` (`class`, `--*` styleVars, `data-*` selectors)
- `lakeport docs virtual-lists` (`--lp-spacer-px` custom property)
