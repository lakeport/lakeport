#!/usr/bin/env bash
# Real CLI/native-host integration smoke. Requires the established native toolchains.
set -euo pipefail
TARGET="${1:-linux}"
case "$TARGET" in linux|macos) ;; *) echo 'Usage: native_plugin_packaging.sh linux|macos' >&2; exit 2;; esac
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TASK="${LAKEPORT_PLUGIN_SMOKE_TASK:-/home/ubuntu/.cache/lakeport/tasks/plugin-packaging-smoke}"
export LAKEPORT_TASK_DIR="$TASK/tooling" TMPDIR="$TASK/tmp"
mkdir -p "$TMPDIR" "$TASK/evidence"
df -h "$TASK"
python3 - "$REPO" "$TASK" <<'PY'
from pathlib import Path
import shutil, sys
repo, task = map(Path, sys.argv[1:])
app = task / 'workspace-board'
app.mkdir(exist_ok=True)
shutil.copytree(repo/'examples/workspace-board/src', app/'src', dirs_exist_ok=True)
shutil.copytree(repo/'packages/lakeport-cli/tests/fixtures/autolink-plugin', task/'plugin', dirs_exist_ok=True)
shutil.copy2(repo/'examples/workspace-board/app.css', app/'app.css')
config = (repo/'examples/workspace-board/lakefile.toml').read_text().replace('path = "../ui-kit"', f'path = "{repo}/examples/ui-kit"')
config += f'\n[[require]]\nname = "autolink-plugin"\npath = "{task}/plugin"\n\n[[require]]\nname = "@lakeport/on-device-ai"\n'
(app/'lakefile.toml').write_text(config)
source = app/'src/App.lp'
source.write_text(source.read_text().replace('<div class="app-shell">', '<div class="app-shell">\n      <native-view view="dev.test.autolink.view"><span>Probe fallback</span></native-view>\n      <native-view view="dev.lakeport.on-device-ai.badge"><span>AI fallback</span></native-view>', 1))
PY
CLI="$REPO/packages/lakeport-cli/bin/lakeport"
"$CLI" build "$TARGET" "$TASK/workspace-board" > "$TASK/evidence/$TARGET-build.log" 2>&1
if [[ "$TARGET" == linux ]]; then
  MARKER="$TASK/evidence/linux-autolink.txt"
  rm -f "$MARKER"
  LAKEPORT_PLUGIN_PROBE_PATH="$MARKER" "$TASK/workspace-board/dist/linux/workspace-board" --headless-png "$TASK/evidence/linux.png" --flush-effects > "$TASK/evidence/linux-launch.log" 2>&1
  test "$(cat "$MARKER")" = registered
  # Compile failure must reject packaging rather than returning a preview host without plugins.
  printf '#error deliberate_plugin_compile_failure\n' > "$TASK/plugin/native/probe.c"
  if "$CLI" build linux "$TASK/workspace-board" > "$TASK/evidence/linux-negative-build.log" 2>&1; then
    echo 'ERROR: broken native plugin unexpectedly packaged' >&2
    exit 1
  fi
  rg -q deliberate_plugin_compile_failure "$TASK/evidence/linux-negative-build.log"
else
  REMOTE="/Users/Shared/lakeport-tasks/autolink-smoke-$(date +%s)"
  ssh -o BatchMode=yes macos-vm "mkdir -p '$REMOTE/app.app'"
  rsync -az "$TASK/workspace-board/dist/macos/workspace-board.app/" "macos-vm:$REMOTE/app.app/"
  ssh -o BatchMode=yes macos-vm "LAKEPORT_PLUGIN_PROBE_PATH='$REMOTE/registered.txt' '$REMOTE/app.app/Contents/MacOS/WorkspaceBoard' --headless-png '$REMOTE/render.png' --flush-effects" > "$TASK/evidence/macos-launch.log" 2>&1
  ssh -o BatchMode=yes macos-vm "test \"\$(cat '$REMOTE/registered.txt')\" = registered"
  rsync -az "macos-vm:$REMOTE/registered.txt" "macos-vm:$REMOTE/render.png" "$TASK/evidence/"
  printf '%s\n' "$REMOTE" > "$TASK/evidence/macos-remote-path.txt"
fi
printf 'PASS: %s real package/autolink smoke; evidence: %s/evidence\n' "$TARGET" "$TASK"
