# Lakeport API Docs Generator & Docstring Linter

Generates checked-in Markdown API reference pages (`docs/api/<Package>.md`) and the machine-readable declaration index (`docs/api/index.json`) directly from compiled Lean 4.35 `.olean` environments (`Lean.Environment`, `Lean.findDocString?`, `Lean.findDeclarationRanges?`, and `Lean.PrettyPrinter.ppExpr`).

## Usage

Regenerate all API reference pages and `docs/api/index.json`:

```bash
bash tools/api-docs/generate.sh
```

Run the public docstring linter (fails on any new undocumented public non-theorem declaration not in `docstring-allowlist.txt`, and also fails on stale allowlist entries that now have docstrings so the allowlist strictly shrinks):

```bash
bash tools/api-docs/generate.sh --lint
```

## Covered Packages & Modules

- `docs/api/LakeportEffects.md`: `LakeportEffects.{Types, Codec, Outbox, Plugin, Laws}`
- `docs/api/LakeportJson.md`: `LakeportJson.{Types, Codec, Parser, Serializer, Tape, Stream, Monoid, Swar, Laws}`
- `docs/api/LakeportStyle.md`: `LakeportStyle.{App, Reactive, Memo, StyledView.Attrs, StyledView.Elements, StyledView.VirtualWindow, StyledView.KeyDedup, KeyIndex, AppLaws, StyleLaws}` and `Lakeport.Core.{Element, A11y, Presentation}` (`ViewApi.*`)
- `docs/api/LakeportRouter.md`: `LakeportRouter.{Protocol, Url, State, UI, RouterLaws}`
- `docs/api/LakeportWeb.md`: `LakeportWeb.Session2.Spec`, `Lakeport.Producer.CommandBytes.Batch`

## How It Works

1. `generate.sh` resolves the pinned Lean 4.35 toolchain and prebuilt `oleanBaseSource` via `.lakeport/toolchain.json` (worktree-aware).
2. It creates a disk-backed symlink overlay under `$HOME/.cache/lakeport/tasks/...` (never `/dev/shm`) and compiles the covered SDK modules incrementally so any docstring edits in the working tree are reflected immediately.
3. It runs `lean --run tools/api-docs/GenApiDocs.lean` to inspect every module's `Environment` declarations, group them by namespace, separate theorems/proofs into collapsed `<details>` blocks, emit `docs/api/<Package>.md` and `docs/api/index.json`, or run `--lint` against `tools/api-docs/docstring-allowlist.txt`.
