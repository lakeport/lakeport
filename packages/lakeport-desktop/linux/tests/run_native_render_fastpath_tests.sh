#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_FASTPATH_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/wave3-subagent-3c/fastpath-test}"
export TMPDIR="$TASK/tmp"
mkdir -p "$TMPDIR" "$TASK/build" "$TASK/evidence"
cd "$ROOT"

L=packages/lakeport-desktop/linux
N=packages/lakeport-host/native
read -r -a TEXT_FLAGS <<< "$(pkg-config --cflags --libs pangocairo pangoft2 cairo fontconfig)"

compile_obj() {
    local out="$1" src="$2"; shift 2
    if [[ ! -f "$out" || "$src" -nt "$out" ]]; then
        "${CC:-gcc}" "$@" -c "$src" -o "$out"
    fi
}

ASAN_FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -I packages/lakeport-web/host -I "$L" -I "$N")
compile_obj "$TASK/build/lp_native_pure_asan.o"     "$L/lp_native_pure.c"          "${ASAN_FLAGS[@]}" -include "$L/lpcss_native.h"
compile_obj "$TASK/build/lpcss_native_asan.o"       "$L/lpcss_native.c"            "${ASAN_FLAGS[@]}"
compile_obj "$TASK/build/layout_native_asan.o"      "$L/layout_native.c"           "${ASAN_FLAGS[@]}"
compile_obj "$TASK/build/text_pango_native_asan.o"  "$L/text_pango_native.c"       "${ASAN_FLAGS[@]}" "${TEXT_FLAGS[@]}"
compile_obj "$TASK/build/lp2_wire_native_asan.o"    "$N/lp2_wire_native.c"         "${ASAN_FLAGS[@]}"
compile_obj "$TASK/build/native_text_asan.o"        "$N/native_text.c"             "${ASAN_FLAGS[@]}"
compile_obj "$TASK/build/native_style_engine_asan.o" "$N/native_style_engine.c"    "${ASAN_FLAGS[@]}"

"${CC:-gcc}" "${ASAN_FLAGS[@]}" \
    "$L/tests/native_render_fastpath_test.c" \
    "$TASK/build/native_style_engine_asan.o" \
    "$TASK/build/native_text_asan.o" \
    "$TASK/build/layout_native_asan.o" \
    "$TASK/build/lpcss_native_asan.o" \
    "$TASK/build/text_pango_native_asan.o" \
    "$TASK/build/lp2_wire_native_asan.o" \
    "$TASK/build/lp_native_pure_asan.o" \
    "${TEXT_FLAGS[@]}" -lm -lpthread \
    -o "$TASK/build/native_render_fastpath_test"

unset LSAN_OPTIONS
ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    "$TASK/build/native_render_fastpath_test" | tee "$TASK/evidence/fastpath-diff.log"

if [[ "${1:-}" == "--bench" ]]; then
    OPT_FLAGS=(-std=c11 -O2 -Wall -Wextra -Werror -I packages/lakeport-web/host -I "$L" -I "$N")
    compile_obj "$TASK/build/lp_native_pure_opt.o"      "$L/lp_native_pure.c"          "${OPT_FLAGS[@]}" -include "$L/lpcss_native.h"
    compile_obj "$TASK/build/lpcss_native_opt.o"        "$L/lpcss_native.c"            "${OPT_FLAGS[@]}"
    compile_obj "$TASK/build/layout_native_opt.o"       "$L/layout_native.c"           "${OPT_FLAGS[@]}"
    compile_obj "$TASK/build/text_pango_native_opt.o"   "$L/text_pango_native.c"       "${OPT_FLAGS[@]}" "${TEXT_FLAGS[@]}"
    compile_obj "$TASK/build/lp2_wire_native_opt.o"     "$N/lp2_wire_native.c"         "${OPT_FLAGS[@]}"
    compile_obj "$TASK/build/native_text_opt.o"         "$N/native_text.c"             "${OPT_FLAGS[@]}"
    compile_obj "$TASK/build/native_style_engine_opt.o" "$N/native_style_engine.c"     "${OPT_FLAGS[@]}"

    "${CC:-gcc}" "${OPT_FLAGS[@]}" \
        "$L/tests/native_render_fastpath_test.c" \
        "$TASK/build/native_style_engine_opt.o" \
        "$TASK/build/native_text_opt.o" \
        "$TASK/build/layout_native_opt.o" \
        "$TASK/build/lpcss_native_opt.o" \
        "$TASK/build/text_pango_native_opt.o" \
        "$TASK/build/lp2_wire_native_opt.o" \
        "$TASK/build/lp_native_pure_opt.o" \
        "${TEXT_FLAGS[@]}" -lm -lpthread \
        -o "$TASK/build/native_render_fastpath_bench"
    if [[ $# -gt 1 ]]; then
        shift
        "$TASK/build/native_render_fastpath_bench" "$@" | tee -a "$TASK/evidence/fastpath-bench.log"
    else
        "$TASK/build/native_render_fastpath_bench" --bench | tee "$TASK/evidence/fastpath-bench.log"
    fi
fi
