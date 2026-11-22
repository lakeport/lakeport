#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${LAKEPORT_NATIVE_EVENT_TASK:-/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/native-events/repro}
case "$TASK/" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) exit 2;; esac
mkdir -p "$TASK/tmp"; export TMPDIR="$TASK/tmp"
df -h "$TASK"
cd "$ROOT"
L=packages/lakeport-desktop/linux
for mode in plain sanitized; do
 FLAGS=(-std=c11 -D_POSIX_C_SOURCE=200809L -O1 -g -Wall -Wextra -Werror)
 if [[ $mode == sanitized ]]; then FLAGS+=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
 for test in element_event_test semantic_element_test; do
  cc "${FLAGS[@]}" "$L/tests/$test.c" "$L/lp2_wire_native.c" -o "$TASK/$test-$mode"
  ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/$test-$mode" | tee "$TASK/$test-$mode.log"
 done
done
cc -std=c11 -D_POSIX_C_SOURCE=200809L -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -DLP_EFFECT_TEST_ALLOC_OVERRIDE -include "$L/tests/effect_req_test_alloc.h" -c "$L/lp2_wire_native.c" -o "$TASK/codec-alloc.o"
cc -std=c11 -D_POSIX_C_SOURCE=200809L -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined "$L/tests/element_event_alloc_test.c" "$TASK/codec-alloc.o" -o "$TASK/alloc-test"
ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/alloc-test" | tee "$TASK/alloc-test.log"
cc -std=c11 -D_POSIX_C_SOURCE=200809L -Wall -Wextra -Werror "$L/tests/element_event_vectors.c" "$L/lp2_wire_native.c" -o "$TASK/c-vectors"
"$TASK/c-vectors" > "$TASK/c-vectors.txt"
# The caller may supply LEAN/LEAN_PATH, or fall back to repo .lakeport/toolchain.json.
if [[ -z "${LEAN:-}" || -z "${LEAN_PATH:-}" ]]; then
  if [[ -f "$ROOT/.lakeport/toolchain.json" ]]; then
    read -r TC_LEAN TC_OLEAN < <(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("leanTcDir",""), d.get("oleanBaseSource",""))' "$ROOT/.lakeport/toolchain.json")
    : "${LEAN:=$TC_LEAN/bin/lean}"
    : "${LEAN_PATH:=$TC_OLEAN}"
    export LEAN_PATH
  fi
fi
: "${LEAN:?Set LEAN to the installed compiler and LEAN_PATH to the checked dependency closure}"
flock /dev/shm/lakeport-pure-compile.lock flock /tmp/lakeport-lean-build.lock "$LEAN" -j1 --run "$L/tests/NativeEventVectors.lean" > "$TASK/lean-vectors.txt"
cmp "$TASK/c-vectors.txt" "$TASK/lean-vectors.txt"
sha256sum "$L/lp2_wire_native.c" "$L/lp2_wire_native.h" packages/lakeport-host/native/{element_event.h,semantic_props.c} "$L/tests/"{element_event_test.c,element_event_vectors.c,NativeEventVectors.lean} "$TASK/"*-vectors.txt > "$TASK/SHA256SUMS"
printf '%s\n' 'PASS all17 exact pure-Lean event bytes; plain/ASan/UBSan DTO and semantic tests'
