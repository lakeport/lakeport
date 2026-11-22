#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
task=/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/web-complete-consumer
mkdir -p "$task/tmp"
export TMPDIR="$task/tmp"
: "${EMCC:=/home/ubuntu/.cache/lakeport-web-runtime/emsdk-3.1.44/upstream/emscripten/emcc}"
sources=(packages/lakeport-cli/tests/canonical_web_projection_fixture.c packages/lakeport-host/native/web_host.c packages/lakeport-host/native/web_projection.c packages/lakeport-desktop/linux/lp2_wire_native.c)
cc -std=c11 -g -fsanitize=address,undefined "${sources[@]}" -o "$task/canonical-fixture-san"
"$task/canonical-fixture-san" > "$task/native-fixture.jsonl"
"$EMCC" -std=c11 -O1 "${sources[@]}" -sENVIRONMENT=node -sSINGLE_FILE=1 -sWASM_ASYNC_COMPILATION=0 -sALLOW_MEMORY_GROWTH=1 -o "$task/canonical-fixture.cjs"
export LAKEPORT_CANONICAL_FIXTURE="$task/canonical-fixture.cjs"
node --test packages/lakeport-cli/tests/canonical_web_consumer.test.mjs
