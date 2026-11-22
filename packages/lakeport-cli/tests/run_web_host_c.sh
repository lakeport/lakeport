#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
task=/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/complete-web
mkdir -p "$task/tmp"
export TMPDIR="$task/tmp"
sources=(packages/lakeport-cli/tests/web_host_c_test.c packages/lakeport-host/native/web_host.c packages/lakeport-desktop/linux/lp2_wire_native.c)
cc -std=c11 -g -fsanitize=address,undefined -DLP_WIRE_TEST_HOOKS "${sources[@]}" -o "$task/web-host-san"
"$task/web-host-san"
: "${EMCC:=emcc}"
"$EMCC" -std=c11 -O1 -DLP_WIRE_TEST_HOOKS "${sources[@]}" -sENVIRONMENT=node -sSINGLE_FILE=1 -sWASM_ASYNC_COMPILATION=0 -sALLOW_MEMORY_GROWTH=1 -sASSERTIONS=2 -o "$task/web-host-wasm.cjs"
node "$task/web-host-wasm.cjs"
