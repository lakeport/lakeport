#!/usr/bin/env bash
# Host C validation with real compiled Lean modules. No Apple machine is accessed.
set -euo pipefail
ulimit -c 0
if [[ $# != 3 ]]; then
  echo 'usage: run_native_instance_bridge.sh <Linux-v1.lpdev.so> <Linux-v2.lpdev.so> <Linux-incompatible.lpdev.so>' >&2
  exit 2
fi
repo="$(cd "$(dirname "$0")/../../../.." && pwd)"
parent="${LAKEPORT_BRIDGE_TASK_ROOT:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks}"
[[ "$parent" != /dev/shm* ]] || { echo 'disk-backed task storage required' >&2; exit 2; }
mkdir -p "$parent"
available="$(df --output=avail -B1 "$parent" | tail -1 | tr -d ' ')"
(( available > 512*1024*1024 )) || { echo 'insufficient disk space' >&2; exit 2; }
task="$(mktemp -d "$parent/apple-byte-bridge-XXXXXXXX")"
export TMPDIR="$task/tmp"
mkdir -p "$TMPDIR" "$task/modules"
v1="$(realpath "$1")"
for pair in "v2:$2" "incompatible:$3"; do
  name="${pair%%:*}"; source="$(realpath "${pair#*:}")"
  cp -- "$source" "$task/modules/$name.so"
  [[ "$(sha256sum "$source" | cut -d' ' -f1)" == "$(sha256sum "$task/modules/$name.so" | cut -d' ' -f1)" ]]
  chmod 444 "$task/modules/$name.so"
done
sources=(
  "$repo/packages/lakeport-ios/Tests/Standalone/native_instance_bridge_test.c"
  "$repo/packages/lakeport-ios/Sources/CLakeportLP2/native_instance.c"
  "$repo/packages/lakeport-host/native/web_host.c"
  "$repo/packages/lakeport-host/native/web_projection.c"
  "$repo/packages/lakeport-desktop/linux/lp2_wire_native.c"
)
flags=(-std=c11 -D_POSIX_C_SOURCE=200809L -Wall -Wextra -Werror -g -O1)
"${CC:-cc}" "${flags[@]}" "${sources[@]}" "$v1" -ldl -lpthread -lm -o "$task/production-test"
nm "$task/production-test" > "$task/production-symbols.txt"
if rg -q 'lp_dev_module_load' "$task/production-symbols.txt"; then
  echo 'production host unexpectedly contains the module loader' >&2; exit 1
fi
"$task/production-test" production "$task/modules/v2.so" | tee "$task/production.log"
"${CC:-cc}" "${flags[@]}" -DLP_APPLE_NATIVE_DEV=1 "${sources[@]}" \
  "$repo/packages/lakeport-host/native/dev/module_loader.c" "$v1" -ldl -lpthread -lm -o "$task/dev-test"
"$task/dev-test" "$task/modules/v2.so" "$task/modules/incompatible.so" | tee "$task/dev.log"
sha256sum "${sources[@]}" \
  "$repo/packages/lakeport-ios/Sources/CLakeportLP2/include/lp2_native_instance.h" \
  "$repo/packages/lakeport-host/native/dev/runtime_module.h" \
  "$repo/packages/lakeport-host/native/dev/module_loader.c" \
  "$repo/packages/lakeport-host/native/"*.[ch] \
  "$repo/packages/lakeport-desktop/linux/"*.h \
  "$repo/packages/lakeport-web/host/lakeport.h" \
  "$v1" "$task/modules/"*.so > "$task/input-sha256.txt"
echo "Evidence: $task (host C + actual Lean only; Apple loader/signing/UI unrun)"
if [[ "${LAKEPORT_BRIDGE_SANITIZERS:-0}" == 1 ]]; then
  "${CC:-cc}" "${flags[@]}" -DLP_APPLE_NATIVE_DEV=1 -fsanitize=address,undefined -fno-omit-frame-pointer \
    "${sources[@]}" "$repo/packages/lakeport-host/native/dev/module_loader.c" "$v1" \
    -ldl -lpthread -lm -o "$task/sanitized-test"
  ASAN_OPTIONS=detect_leaks=1 "$task/sanitized-test" "$task/modules/v2.so" "$task/modules/incompatible.so" \
    > "$task/sanitized.log" 2>&1
fi
