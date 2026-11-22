#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
task=/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/web-projection
mkdir -p "$task/tmp"
export TMPDIR="$task/tmp"
sources=(packages/lakeport-cli/tests/web_projection_c_test.c packages/lakeport-desktop/linux/lp2_wire_native.c)
cc -std=c11 -Wall -Wextra -Werror -DLP_WIRE_TEST_HOOKS "${sources[@]}" -o "$task/projection-native"
"$task/projection-native"
cc -std=c11 -g -fsanitize=address,undefined -DLP_WIRE_TEST_HOOKS "${sources[@]}" -o "$task/projection-san"
"$task/projection-san"
: "${EMCC:=emcc}"
"$EMCC" -std=c11 -O1 -DLP_WIRE_TEST_HOOKS "${sources[@]}" -sENVIRONMENT=node -sSINGLE_FILE=1 -sWASM_ASYNC_COMPILATION=0 -sALLOW_MEMORY_GROWTH=1 -sASSERTIONS=2 -o "$task/projection-wasm.cjs"
node "$task/projection-wasm.cjs"
lean=/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux
cc -std=c11 -Wall -Wextra -Werror -DLP_ROOT_INIT=initialize_Test -I"$lean/include" -c packages/lakeport-web/host/lakeport_runtime.c -o "$task/native-runtime.o"
if nm -u "$task/native-runtime.o" | rg 'lp_web_|lp_raw_'; then exit 1; fi
hooks=(packages/lakeport-host/native/web_codec.c packages/lakeport-host/native/web_codec_values.c packages/lakeport-cli/tests/web_projection_runtime_test.c packages/lakeport-host/native/web_host.c packages/lakeport-host/native/web_projection.c packages/lakeport-desktop/linux/lp2_wire_native.c)
cc -std=c11 -ffunction-sections -fdata-sections -I"$lean/include" "${hooks[@]}" -Wl,--gc-sections -L"$lean/lib/lean" -Wl,-rpath,"$lean/lib/lean" -lleanshared -o "$task/runtime-hooks"
"$task/runtime-hooks"
cc -std=c11 -g -fsanitize=address,undefined -ffunction-sections -fdata-sections -I"$lean/include" "${hooks[@]}" -Wl,--gc-sections -L"$lean/lib/lean" -Wl,-rpath,"$lean/lib/lean" -lleanshared -o "$task/runtime-hooks-san"
ASAN_OPTIONS=detect_leaks=0 "$task/runtime-hooks-san"
"$EMCC" -std=c11 -O1 -I"$lean/include" packages/lakeport-cli/tests/web_projection_wasm_fixture.c packages/lakeport-host/native/web_codec.c packages/lakeport-host/native/web_codec_values.c packages/lakeport-host/native/web_host.c packages/lakeport-host/native/web_projection.c packages/lakeport-desktop/linux/lp2_wire_native.c -sMODULARIZE=1 -sENVIRONMENT=node -sSINGLE_FILE=1 -sWASM_ASYNC_COMPILATION=0 -sALLOW_MEMORY_GROWTH=1 -sEXPORTED_FUNCTIONS='["_fixture_open","_fixture_exhaust","_lp_web_accept","_lp_web_project","_lp_web_json_ptr","_lp_web_json_len","_lp_dispose","_lp_release","_lp_lifecycle","_malloc"]' -o "$task/runtime-fixture.cjs"
node --test packages/lakeport-cli/tests/canonical_runtime_client.test.mjs packages/lakeport-cli/tests/canonical_runtime_wasm.test.mjs
