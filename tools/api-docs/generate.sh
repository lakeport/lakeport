#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

# Discover Lean toolchain and prebuilt runtime oleans via .lakeport/toolchain.json (worktree-aware)
CONFIG="${LAKEPORT_TOOLCHAIN_CONFIG:-$REPO_ROOT/.lakeport/toolchain.json}"
if [[ ! -f "$CONFIG" ]] && command -v git >/dev/null 2>&1; then
  GIT_COMMON="$(git -C "$REPO_ROOT" rev-parse --git-common-dir 2>/dev/null || true)"
  if [[ -n "$GIT_COMMON" ]]; then
    if [[ "$GIT_COMMON" == /* ]]; then
      COMMON_DIR="$GIT_COMMON"
    else
      COMMON_DIR="$REPO_ROOT/$GIT_COMMON"
    fi
    COMMON_ROOT="$(cd "$COMMON_DIR/.." 2>/dev/null && pwd || true)"
    if [[ -n "$COMMON_ROOT" && -f "$COMMON_ROOT/.lakeport/toolchain.json" ]]; then
      CONFIG="$COMMON_ROOT/.lakeport/toolchain.json"
    fi
  fi
fi

TC="${LAKEPORT_LEAN_TC:-}"
OLEAN_BASE="${LAKEPORT_OLEAN_BASE_SOURCE:-}"
if [[ -f "$CONFIG" ]]; then
  if [[ -z "$TC" ]]; then
    TC="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("leanTcDir", ""))' "$CONFIG")"
  fi
  if [[ -z "$OLEAN_BASE" ]]; then
    OLEAN_BASE="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("oleanBaseSource", ""))' "$CONFIG")"
  fi
fi
if [[ -z "$TC" ]] && command -v lean >/dev/null 2>&1; then
  TC="$(lean --print-prefix)"
fi
if [[ -z "$TC" || ! -x "$TC/bin/lean" ]]; then
  echo "generate.sh: Lean toolchain not found (set LAKEPORT_LEAN_TC or configure .lakeport/toolchain.json)" >&2
  exit 1
fi
if [[ -z "$OLEAN_BASE" || ! -d "$OLEAN_BASE" ]]; then
  echo "generate.sh: oleanBaseSource not found (set LAKEPORT_OLEAN_BASE_SOURCE or configure .lakeport/toolchain.json)" >&2
  exit 1
fi

CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
WORK_DIR="${LAKEPORT_API_DOCS_WORK_DIR:-$CACHE_HOME/lakeport/tasks/agent-dx-api-docs-20261129/api-docs-work}"
export TMPDIR="${TMPDIR:-$WORK_DIR/tmp}"
mkdir -p "$WORK_DIR/olean" "$WORK_DIR/gen" "$TMPDIR"

# Refuse /dev/shm per AGENTS.md
for p in "$WORK_DIR" "$TMPDIR"; do
  case "$p" in
    /dev/shm|/dev/shm/*)
      echo "generate.sh: refusing /dev/shm path: $p" >&2
      exit 2
      ;;
  esac
done

LEAN_BIN="$TC/bin/lean"
export PATH="$TC/bin:$PATH"
export LEAN_SYSROOT="$TC"

# Seed $WORK_DIR/olean with per-file symlinks from $OLEAN_BASE so Lean's
# first-directory-wins LEAN_PATH resolution finds sibling modules in shared
# top-level namespaces (e.g. Lakeport.*) while keeping $OLEAN_BASE read-only.
python3 - "$OLEAN_BASE" "$WORK_DIR/olean" <<'PYSEED'
import os, pathlib, sys
src_root = pathlib.Path(sys.argv[1]).resolve()
dst_root = pathlib.Path(sys.argv[2]).resolve()
for fp in src_root.rglob("*.olean*"):
    rel = fp.relative_to(src_root)
    dst = dst_root / rel
    if not dst.exists() and not dst.is_symlink():
        dst.parent.mkdir(parents=True, exist_ok=True)
        os.symlink(fp, dst)
PYSEED

export LEAN_PATH="$WORK_DIR/olean"

compile_mod() {
  local root_dir="$1"
  local rel_lean="$2"
  local mod_rel="${rel_lean%.lean}"
  local src="$root_dir/$rel_lean"
  local out="$WORK_DIR/olean/$mod_rel.olean"
  mkdir -p "$(dirname "$out")"
  if [[ -L "$out" ]] || [[ ! -f "$out" ]] || [[ "$src" -nt "$out" ]]; then
    rm -f "$out" "$out.server" "$out.private"
    nice -n 10 "$LEAN_BIN" -j1 --root="$root_dir" -o "$out" "$src"
  fi
}

# 1. Core ViewApi modules (Element, A11y, Presentation) + CommandBytes + Session2.Spec
# Compile in dependency order so updated docstrings are reflected in the overlay oleans.
compile_mod "$REPO_ROOT/packages/lakeport-core" "Lakeport/Core/Presentation.lean"
compile_mod "$REPO_ROOT/packages/lakeport-core" "Lakeport/Core/A11y.lean"
compile_mod "$REPO_ROOT/packages/lakeport-core" "Lakeport/Core/Element.lean"
compile_mod "$REPO_ROOT/packages/lakeport-core" "Lakeport/Core/View.lean"
compile_mod "$REPO_ROOT/packages/lakeport-core" "Lakeport/Core/Transition.lean"
compile_mod "$REPO_ROOT/packages/lakeport-core" "Lakeport/Core/Component.lean"

compile_mod "$REPO_ROOT/packages/lakeport-command-bytes" "Lakeport/Producer/CommandBytes/Batch.lean"
compile_mod "$REPO_ROOT/packages/lakeport-web" "LakeportWeb/Session2/Spec.lean"

# 2. LakeportStyle
compile_mod "$REPO_ROOT/packages/lakeport-style" "LakeportStyle/KeyIndex.lean"
compile_mod "$REPO_ROOT/packages/lakeport-style" "LakeportStyle/StyledView/Attrs.lean"
compile_mod "$REPO_ROOT/packages/lakeport-style" "LakeportStyle/StyledView/VirtualWindow.lean"
compile_mod "$REPO_ROOT/packages/lakeport-style" "LakeportStyle/StyledView/KeyDedup.lean"
compile_mod "$REPO_ROOT/packages/lakeport-style" "LakeportStyle/StyledView/Elements.lean"
compile_mod "$REPO_ROOT/packages/lakeport-style" "LakeportStyle/StyledView.lean"
compile_mod "$REPO_ROOT/packages/lakeport-style" "LakeportStyle/Memo.lean"
compile_mod "$REPO_ROOT/packages/lakeport-style" "LakeportStyle/Reactive.lean"
compile_mod "$REPO_ROOT/packages/lakeport-style" "LakeportStyle/App.lean"
compile_mod "$REPO_ROOT/packages/lakeport-style" "LakeportStyle/AppLaws.lean"
compile_mod "$REPO_ROOT/packages/lakeport-style" "LakeportStyle/StyleLaws.lean"

# 3. LakeportEffects
compile_mod "$REPO_ROOT/packages/lakeport-effects/src" "LakeportEffects/Types.lean"
compile_mod "$REPO_ROOT/packages/lakeport-effects/src" "LakeportEffects/Codec.lean"
compile_mod "$REPO_ROOT/packages/lakeport-effects/src" "LakeportEffects/Outbox.lean"
compile_mod "$REPO_ROOT/packages/lakeport-effects/src" "LakeportEffects/Plugin.lean"
compile_mod "$REPO_ROOT/packages/lakeport-effects/src" "LakeportEffects/Laws.lean"

# 4. LakeportJson
compile_mod "$REPO_ROOT/packages/lakeport-json/src" "LakeportJson/Types.lean"
compile_mod "$REPO_ROOT/packages/lakeport-json/src" "LakeportJson/Swar.lean"
compile_mod "$REPO_ROOT/packages/lakeport-json/src" "LakeportJson/Monoid.lean"
compile_mod "$REPO_ROOT/packages/lakeport-json/src" "LakeportJson/Serializer.lean"
compile_mod "$REPO_ROOT/packages/lakeport-json/src" "LakeportJson/Parser.lean"
compile_mod "$REPO_ROOT/packages/lakeport-json/src" "LakeportJson/Tape.lean"
compile_mod "$REPO_ROOT/packages/lakeport-json/src" "LakeportJson/Stream.lean"
compile_mod "$REPO_ROOT/packages/lakeport-json/src" "LakeportJson/Codec.lean"
compile_mod "$REPO_ROOT/packages/lakeport-json/src" "LakeportJson/Laws.lean"

# 5. LakeportRouter (pure Lean modules + UI.lp lowered with exact line preservation)
compile_mod "$REPO_ROOT/packages/lakeport-router/src" "LakeportRouter/Url.lean"
compile_mod "$REPO_ROOT/packages/lakeport-router/src" "LakeportRouter/State.lean"
compile_mod "$REPO_ROOT/packages/lakeport-router/src" "LakeportRouter/Protocol.lean"
compile_mod "$REPO_ROOT/packages/lakeport-router/src" "LakeportRouter/RouterLaws.lean"

# Lower LakeportRouter/UI.lp into $WORK_DIR/gen/LakeportRouter/UI.lean preserving exact line numbers
# (only JSX element bodies in NavTabs/StackHeader/ResponsiveSheet/DrawerShell use .lp syntax;
# every public signature and docstring is exact Lean from UI.lp).
# Only rewrite UI.lean if UI.lp is newer, so incremental runs stay fast
if [[ ! -f "$WORK_DIR/gen/LakeportRouter/UI.lean" ]] || [[ "$REPO_ROOT/packages/lakeport-router/src/LakeportRouter/UI.lp" -nt "$WORK_DIR/gen/LakeportRouter/UI.lean" ]]; then
python3 - "$REPO_ROOT/packages/lakeport-router/src/LakeportRouter/UI.lp" \
           "$REPO_ROOT/packages/lakeport-router/src/LakeportRouter/Router.css" \
           "$WORK_DIR/gen/LakeportRouter/UI.lean" \
           "$WORK_DIR/gen/LakeportRouter/RouterCss.lean" <<'PY'
import pathlib, re, sys

ui_lp = pathlib.Path(sys.argv[1])
router_css = pathlib.Path(sys.argv[2])
ui_out = pathlib.Path(sys.argv[3])
css_out = pathlib.Path(sys.argv[4])

ui_out.parent.mkdir(parents=True, exist_ok=True)
css_text = router_css.read_text(encoding="utf-8")
cls_names = sorted(set(re.findall(r'\.([a-zA-Z_][a-zA-Z0-9_-]*)', css_text)))
css_lines = ["import LakeportStyle.StyledView", "namespace RouterCss"]
for c in cls_names:
    ident = c.replace("-", "_")
    css_lines.append(f'def {ident} : LakeportStyle.ClassName := LakeportStyle.ClassName.ofCss "{c}"')
css_lines.append("end RouterCss")
css_out.write_text("\n".join(css_lines) + "\n", encoding="utf-8")

src_lines = ui_lp.read_text(encoding="utf-8").splitlines()
out_lines = []
in_jsx = False
jsx_indent = 0
for line in src_lines:
    if line.strip().startswith("import_css RouterCss"):
        out_lines.append("import LakeportStyle.StyledView")
        continue
    if in_jsx:
        stripped = line.lstrip()
        indent = len(line) - len(stripped)
        if stripped == "" or (indent <= jsx_indent and (stripped.startswith("/--") or stripped.startswith("def ") or stripped.startswith("structure ") or stripped.startswith("end "))):
            in_jsx = False
            out_lines.append(line)
        else:
            out_lines.append("")
        continue
    stripped = line.lstrip()
    if stripped.startswith("<"):
        in_jsx = True
        jsx_indent = len(line) - len(stripped) - 2
        if jsx_indent < 0:
            jsx_indent = 0
        out_lines.append("  LakeportStyle.el .div {} []")
    else:
        out_lines.append(line.replace("RouterCss.shell", '(LakeportStyle.ClassName.ofCss "shell")'))

ui_out.write_text("\n".join(out_lines) + "\n", encoding="utf-8")
PY
fi

if [[ ! -f "$WORK_DIR/olean/LakeportRouter/UI.olean" ]] || [[ "$WORK_DIR/gen/LakeportRouter/UI.lean" -nt "$WORK_DIR/olean/LakeportRouter/UI.olean" ]]; then
  rm -f "$WORK_DIR/olean/LakeportRouter/UI.olean" "$WORK_DIR/olean/LakeportRouter/UI.olean.server" "$WORK_DIR/olean/LakeportRouter/UI.olean.private"
  nice -n 10 "$LEAN_BIN" -j1 -Dlinter.unusedVariables=false --root="$WORK_DIR/gen" -o "$WORK_DIR/olean/LakeportRouter/UI.olean" "$WORK_DIR/gen/LakeportRouter/UI.lean"
fi

# 6. Run the Lean metaprogram generator / linter
nice -n 10 "$LEAN_BIN" --run "$SCRIPT_DIR/GenApiDocs.lean" \
  --out-dir "$REPO_ROOT/docs/api" \
  --allowlist "$SCRIPT_DIR/docstring-allowlist.txt" \
  --package "LakeportEffects:LakeportEffects.Types,LakeportEffects.Codec,LakeportEffects.Outbox,LakeportEffects.Plugin,LakeportEffects.Laws" \
  --package "LakeportJson:LakeportJson.Types,LakeportJson.Codec,LakeportJson.Parser,LakeportJson.Serializer,LakeportJson.Tape,LakeportJson.Stream,LakeportJson.Monoid,LakeportJson.Swar,LakeportJson.Laws" \
  --package "LakeportStyle:LakeportStyle.App,LakeportStyle.Reactive,LakeportStyle.Memo,LakeportStyle.StyledView.Attrs,LakeportStyle.StyledView.Elements,LakeportStyle.StyledView.VirtualWindow,LakeportStyle.StyledView.KeyDedup,LakeportStyle.KeyIndex,LakeportStyle.AppLaws,LakeportStyle.StyleLaws,Lakeport.Core.Element,Lakeport.Core.A11y,Lakeport.Core.Presentation" \
  --package "LakeportRouter:LakeportRouter.Protocol,LakeportRouter.Url,LakeportRouter.State,LakeportRouter.UI,LakeportRouter.RouterLaws" \
  --package "LakeportWeb:LakeportWeb.Session2.Spec,Lakeport.Producer.CommandBytes.Batch" \
  --source-map "LakeportEffects.Types=packages/lakeport-effects/src/LakeportEffects/Types.lean" \
  --source-map "LakeportEffects.Codec=packages/lakeport-effects/src/LakeportEffects/Codec.lean" \
  --source-map "LakeportEffects.Outbox=packages/lakeport-effects/src/LakeportEffects/Outbox.lean" \
  --source-map "LakeportEffects.Plugin=packages/lakeport-effects/src/LakeportEffects/Plugin.lean" \
  --source-map "LakeportEffects.Laws=packages/lakeport-effects/src/LakeportEffects/Laws.lean" \
  --source-map "LakeportJson.Types=packages/lakeport-json/src/LakeportJson/Types.lean" \
  --source-map "LakeportJson.Codec=packages/lakeport-json/src/LakeportJson/Codec.lean" \
  --source-map "LakeportJson.Parser=packages/lakeport-json/src/LakeportJson/Parser.lean" \
  --source-map "LakeportJson.Serializer=packages/lakeport-json/src/LakeportJson/Serializer.lean" \
  --source-map "LakeportJson.Tape=packages/lakeport-json/src/LakeportJson/Tape.lean" \
  --source-map "LakeportJson.Stream=packages/lakeport-json/src/LakeportJson/Stream.lean" \
  --source-map "LakeportJson.Monoid=packages/lakeport-json/src/LakeportJson/Monoid.lean" \
  --source-map "LakeportJson.Swar=packages/lakeport-json/src/LakeportJson/Swar.lean" \
  --source-map "LakeportJson.Laws=packages/lakeport-json/src/LakeportJson/Laws.lean" \
  --source-map "LakeportStyle.App=packages/lakeport-style/LakeportStyle/App.lean" \
  --source-map "LakeportStyle.Reactive=packages/lakeport-style/LakeportStyle/Reactive.lean" \
  --source-map "LakeportStyle.Memo=packages/lakeport-style/LakeportStyle/Memo.lean" \
  --source-map "LakeportStyle.StyledView.Attrs=packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean" \
  --source-map "LakeportStyle.StyledView.Elements=packages/lakeport-style/LakeportStyle/StyledView/Elements.lean" \
  --source-map "LakeportStyle.StyledView.VirtualWindow=packages/lakeport-style/LakeportStyle/StyledView/VirtualWindow.lean" \
  --source-map "LakeportStyle.StyledView.KeyDedup=packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean" \
  --source-map "LakeportStyle.KeyIndex=packages/lakeport-style/LakeportStyle/KeyIndex.lean" \
  --source-map "LakeportStyle.AppLaws=packages/lakeport-style/LakeportStyle/AppLaws.lean" \
  --source-map "LakeportStyle.StyleLaws=packages/lakeport-style/LakeportStyle/StyleLaws.lean" \
  --source-map "Lakeport.Core.Element=packages/lakeport-core/Lakeport/Core/Element.lean" \
  --source-map "Lakeport.Core.A11y=packages/lakeport-core/Lakeport/Core/A11y.lean" \
  --source-map "Lakeport.Core.Presentation=packages/lakeport-core/Lakeport/Core/Presentation.lean" \
  --source-map "LakeportRouter.Protocol=packages/lakeport-router/src/LakeportRouter/Protocol.lean" \
  --source-map "LakeportRouter.Url=packages/lakeport-router/src/LakeportRouter/Url.lean" \
  --source-map "LakeportRouter.State=packages/lakeport-router/src/LakeportRouter/State.lean" \
  --source-map "LakeportRouter.UI=packages/lakeport-router/src/LakeportRouter/UI.lp" \
  --source-map "LakeportRouter.RouterLaws=packages/lakeport-router/src/LakeportRouter/RouterLaws.lean" \
  --source-map "LakeportWeb.Session2.Spec=packages/lakeport-web/LakeportWeb/Session2/Spec.lean" \
  --source-map "Lakeport.Producer.CommandBytes.Batch=packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean" \
  "$@"
