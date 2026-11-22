#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
task=${LAKEPORT_CODEC_RUNTIME_TASK:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/web-codec-runtime}
mkdir -p "$task/tmp"
export TMPDIR="$task/tmp"
lean=/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux
sources=(packages/lakeport-cli/tests/web_codec_runtime_test.c packages/lakeport-host/native/web_codec{,_values}.c packages/lakeport-host/native/web_host.c packages/lakeport-host/native/web_projection.c packages/lakeport-desktop/linux/lp2_wire_native.c)
for mode in plain san; do
 flags=(); if [[ $mode == san ]]; then flags=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
 cc -std=c11 -Wall -Wextra -Werror -g -O1 "${flags[@]}" -ffunction-sections -fdata-sections -I"$lean/include" "${sources[@]}" -Wl,--gc-sections -L"$lean/lib/lean" -Wl,-rpath,"$lean/lib/lean" -lleanshared -o "$task/runtime-$mode"
 ASAN_OPTIONS=detect_leaks=1 "$task/runtime-$mode"
done

emcc=/home/ubuntu/.cache/lakeport-web-runtime/emsdk-3.1.44/upstream/emscripten/emcc
exports=$(python3 -c 'import re,json; s=open("packages/lakeport-web/host/web_codec_runtime.inc").read(); print(json.dumps(["_main","_lp_open","_lp_reserve","_lp_release","_lp_in_cap","_lp_public_cap","_lp_held_cap","_lp_in_buf"]+["_"+n for n in re.findall(r"LP_EXPORT \w+ (lp_codec_\w+)\(",s)]))')
"$emcc" -std=c11 -O1 -I"$lean/include" packages/lakeport-cli/tests/web_codec_runtime_wasm_fixture.c "${sources[@]:1}" -sMODULARIZE=1 -sENVIRONMENT=node -sSINGLE_FILE=1 -sWASM_ASYNC_COMPILATION=0 -sALLOW_MEMORY_GROWTH=1 -sEXPORTED_FUNCTIONS="$exports" -o "$task/runtime-wasm.cjs"
node -e 'Promise.resolve(require(process.argv[1])()).catch(e=>{console.error(e);process.exitCode=1;})' "$task/runtime-wasm.cjs"
