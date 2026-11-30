#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
task=${LAKEPORT_WEB_FIXTURE_TASK:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/web-fixtures}
mkdir -p "$task/tmp"
export TMPDIR="$task/tmp"
: "${EMCC:=emcc}"
"$EMCC" -std=c11 -O1 packages/lakeport-cli/tests/fixtures/canonical-host.c packages/lakeport-host/native/web_host.c packages/lakeport-host/native/web_projection.c packages/lakeport-desktop/linux/lp2_wire_native.c -sENVIRONMENT=node -sSINGLE_FILE=1 -sWASM_ASYNC_COMPILATION=0 -sALLOW_MEMORY_GROWTH=1 -sMODULARIZE=1 -sEXPORTED_FUNCTIONS='["_malloc","_free","_fixture_new","_fixture_free","_fixture_error","_fixture_accept","_fixture_query","_fixture_size","_fixture_observe"]' -o "$task/canonical-host.cjs"
"$EMCC" -std=c11 -O1 packages/lakeport-cli/tests/fixtures/emscripten-loader-probe.c --no-entry -sMODULARIZE=1 -sEXPORT_ES6=1 -sEXPORT_NAME=createLakeportRuntime -sENVIRONMENT=web,node -sEXPORTED_FUNCTIONS='["_lp_probe_ping"]' -o "$task/emscripten-loader-probe.mjs"
export LAKEPORT_TEST_CANONICAL_HOST="$task/canonical-host.cjs"
export LAKEPORT_TEST_EMSCRIPTEN_PROBE="$task/emscripten-loader-probe.mjs"
if [ "$#" -gt 0 ]; then node --test "$@"; else
  status=0
  node --test packages/lakeport-cli/tests/nontext_input_handoff.test.mjs packages/lakeport-cli/tests/elements_a11y.test.mjs packages/lakeport-cli/tests/typed_elements.test.mjs packages/lakeport-cli/tests/hmr_effects.test.mjs packages/lakeport-cli/tests/hmr_sse_composition_supersession.test.mjs packages/lakeport-cli/tests/transports_media_plugins.test.mjs packages/lakeport-cli/tests/ssg_svg_release.test.mjs packages/lakeport-cli/tests/wasm_startup_failure.test.mjs packages/lakeport-cli/tests/dom_reorder_composition.test.mjs packages/lakeport-cli/tests/ssg_fixture_bootstrap.test.mjs packages/lakeport-cli/tests/workspace_stage_reuse.test.mjs packages/lakeport-cli/tests/startup_and_document_keys.test.mjs || status=1
  node packages/lakeport-cli/tests/test_web_router_motion.mjs || status=1
  exit "$status"
fi
