#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
base=${LAKEPORT_TASK_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks}
explicit=${LAKEPORT_CLI_IO_TASK:-}
task=${explicit:-$base}
case "$(realpath -m "$task")/" in /dev/shm/*) echo "CLI I/O tests require disk-backed output" >&2; exit 2 ;; esac
if [[ -n "$explicit" ]]; then
  [[ ! -e "$task" ]] || { echo "Refusing existing test output directory: $task" >&2; exit 2; }
  mkdir -p "$(dirname "$task")"
  mkdir "$task"
else
  mkdir -p "$base"
  task=$(mktemp -d "$base/cli-io-bounds.XXXXXX")
fi
export TMPDIR="$task"
config=${LAKEPORT_TOOLCHAIN_CONFIG:-$repo/.lakeport/toolchain.json}
lean=${LAKEPORT_LEAN_TC:-}
if [[ -z "$lean" && -f "$config" ]]; then
  lean=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("leanTcDir", ""))' "$config")
fi
lean=${lean:-$(lean --print-prefix)}
[[ -f "$lean/include/lean/lean.h" ]] || { echo "Missing Lean headers: $lean" >&2; exit 2; }
cd "$task"
python3 - <<'PY_FIXTURE'
import zipfile
with zipfile.ZipFile('base.zip','w') as z: z.writestr('hello','world')
open('empty','wb').close()
PY_FIXTURE
for mode in plain sanitize; do
 flags=()
 if [ "$mode" = sanitize ]; then flags=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
 gcc -g -O1 "${flags[@]}" -I"$lean/include" "$repo/tests/cli-io-bounds/native.c" -L"$lean/lib/lean" -Wl,-rpath,"$lean/lib/lean" -lleanshared -lz -o "$task/$mode"
 ASAN_OPTIONS=detect_leaks=0 "$task/$mode" > "$task/$mode.log" 2>&1
 cat "$task/$mode.log"
done
sha256sum "$repo/packages/lakeport-cli/c/cli_ffi.c" "$repo/tests/cli-io-bounds/native.c" "$repo/tests/cli-io-bounds/run.sh" "$task/plain" "$task/sanitize" > "$task/inputs-outputs.sha256"
printf 'Evidence: %s\n' "$task"
