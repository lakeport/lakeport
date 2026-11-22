#!/usr/bin/env bash
# Actual Swift + C byte client with real Lean Linux modules; no Apple access.
set -euo pipefail
ulimit -c 0
if [[ $# != 3 ]]; then
  echo 'usage: SWIFTC=/path/to/swiftc run_native_runtime_client.sh <v1.so> <v2.so> <incompatible.so>' >&2
  exit 2
fi
: "${SWIFTC:?set SWIFTC explicitly to the local Swift compiler}"
repo="$(cd "$(dirname "$0")/../../../.." && pwd)"
parent="${LAKEPORT_BRIDGE_TASK_ROOT:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks}"
[[ "$parent" != /dev/shm* ]] || { echo 'disk-backed task storage required' >&2; exit 2; }
mkdir -p "$parent"
available="$(df --output=avail -B1 "$parent" | tail -1 | tr -d ' ')"
(( available > 1024*1024*1024 )) || { echo 'insufficient disk space' >&2; exit 2; }
task="$(mktemp -d "$parent/swift-native-client-XXXXXXXX")"
export TMPDIR="$task/tmp"
mkdir -p "$TMPDIR" "$task/obj" "$task/module" "$task/modules"
v1="$(realpath "$1")"
for pair in "v2:$2" "incompatible:$3"; do
  name="${pair%%:*}"; source="$(realpath "${pair#*:}")"
  cp -- "$source" "$task/modules/$name.so"
  [[ "$(sha256sum "$source" | cut -d' ' -f1)" == "$(sha256sum "$task/modules/$name.so" | cut -d' ' -f1)" ]]
  chmod 444 "$task/modules/$name.so"
done
python3 - "$repo" "$task" <<'PY'
from pathlib import Path
import json,sys
repo,task=map(Path,sys.argv[1:])
headers=[repo/'packages/lakeport-ios/Sources/CLakeportLP2/include/lp2_native_instance.h',
         repo/'packages/lakeport-ios/Tests/Standalone/native_runtime_fixture.h']
(task/'module/module.modulemap').write_text('module CLakeportLP2 {\n'+''.join('  header '+json.dumps(str(p))+'\n' for p in headers)+'  export *\n}\n')
PY
sources=(
  "$repo/packages/lakeport-ios/Sources/CLakeportLP2/native_instance.c"
  "$repo/packages/lakeport-ios/Tests/Standalone/native_runtime_fixture.c"
  "$repo/packages/lakeport-host/native/dev/module_loader.c"
  "$repo/packages/lakeport-host/native/web_host.c"
  "$repo/packages/lakeport-host/native/web_projection.c"
  "$repo/packages/lakeport-desktop/linux/lp2_wire_native.c"
)
objects=()
for source in "${sources[@]}"; do
  object="$task/obj/$(basename "$source").o"
  "${CC:-cc}" -std=c11 -D_POSIX_C_SOURCE=200809L -DLP_APPLE_NATIVE_DEV=1 -fPIC -O1 -Wall -Wextra -Werror \
    -c "$source" -o "$object"
  objects+=("$object")
done
swift=("$repo/packages/lakeport-ios/Sources/LakeportIOS/Session/NativeRuntimeClient.swift"
       "$repo/packages/lakeport-ios/Tests/Standalone/NativeRuntimeClientMain.swift")
"$SWIFTC" --version > "$task/compiler.txt"
"$SWIFTC" -parse-as-library -swift-version "${SWIFT_LANGUAGE_VERSION:-5}" -strict-concurrency=complete -warnings-as-errors \
  -module-cache-path "$task/module/cache" -I "$task/module" "${swift[@]}" "${objects[@]}" "$v1" \
  -Xlinker -ldl -Xlinker -lpthread -Xlinker -lm -o "$task/test"
"$task/test" "$task/modules/v2.so" "$task/modules/incompatible.so" | tee "$task/run.log"
sha256sum "${sources[@]}" "${swift[@]}" \
  "$repo/packages/lakeport-ios/Sources/CLakeportLP2/include/lp2_native_instance.h" \
  "$repo/packages/lakeport-ios/Tests/Standalone/native_runtime_fixture.h" \
  "$repo/packages/lakeport-host/native/"*.[ch] "$repo/packages/lakeport-desktop/linux/"*.h \
  "$v1" "$task/modules/"*.so > "$task/input-sha256.txt"
echo "Evidence: $task (actual host Swift/C/Lean; Apple UI/loader/signing unrun)"
