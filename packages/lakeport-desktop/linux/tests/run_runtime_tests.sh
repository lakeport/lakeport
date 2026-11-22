#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_LINUX_RUNTIME_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/wave2-desktop-runtime}"
mkdir -p "$TASK"
TASK="$(cd "$TASK" && pwd -P)"
case "$TASK/" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Test storage must be under /home/ubuntu/.cache/lakeport/tasks' >&2; exit 2 ;; esac
df -h "$TASK"
export TMPDIR="$TASK/tmp"
mkdir -p "$TMPDIR" "$TASK/build" "$TASK/evidence"
cd "$ROOT"
L=packages/lakeport-desktop/linux
if [[ -z "${LAKEPORT_TEST_STYLESHEET:-}" ]]; then
    export LAKEPORT_TEST_STYLESHEET="$TASK/frame-motion.lpcss"
    "$ROOT/packages/lakeport-cli/bin/lakeport" compile-lpcss "$ROOT/packages/lakeport-host/tests/fixtures/frame-motion.css" "$LAKEPORT_TEST_STYLESHEET"
fi
CC_BIN="${CC:-gcc}"
FLAGS=(-std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I packages/lakeport-web/host)
if [[ ${LAKEPORT_LINUX_SANITIZE:-0} == 1 ]]; then FLAGS+=(-O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer); fi
read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
SOURCES=("$L/lp_native_pure.c" "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" "packages/lakeport-host/native/native_text.c" "packages/lakeport-host/native/native_style_engine.c" "$L/lp2_wire_native.c")
# Including the host exposes static functions to the test; unrelated entry points remain unused.
"$CC_BIN" "${FLAGS[@]}" -Wno-unused-function "$L/tests/wave2_features_test.c" "${SOURCES[@]}" "${GTK_FLAGS[@]}" -lm -pthread -o "$TASK/build/wave2_features_test"
"$CC_BIN" "${FLAGS[@]}" "$L/tests/native_ws_test.c" "$L/lp2_wire_native.c" "${GTK_FLAGS[@]}" -pthread -o "$TASK/build/native_ws_test"
for test in native_ws_test wave2_features_test; do
    ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 timeout 30s "$TASK/build/$test" 2>&1 | tee "$TASK/evidence/$test.log"
done
sha256sum "$L/tests/"{native_ws_test,wave2_features_test}.c "$L/"*.c "$L/"*.h "$TASK/build/"* > "$TASK/evidence/SHA256SUMS"
printf 'Runtime test evidence: %s\n' "$TASK/evidence"
