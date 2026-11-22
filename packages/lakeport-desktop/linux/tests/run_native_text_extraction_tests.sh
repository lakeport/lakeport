#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_NATIVE_EXTRACTION_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/native-engine-extraction}"
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
cd "$ROOT"
L=packages/lakeport-desktop/linux
N=packages/lakeport-host/native
read -r -a FLAGS <<< "$(pkg-config --cflags --libs pangocairo pangoft2 fontconfig)"
"${CC:-cc}" -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined \
 "$L/tests/native_text_extraction_test.c" "$L/text_pango_native.c" "$N/native_text.c" \
 "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" "${FLAGS[@]}" -lm -o "$TASK/build/native_text_test"
ASAN_OPTIONS=detect_leaks=1 LSAN_OPTIONS="suppressions=$ROOT/$L/tests/fontconfig_init_lsan.supp" "$TASK/build/native_text_test" > "$TASK/text-current.txt"
# Platform-free production units must compile with no pkg-config/SDK flags.
for src in "$N/native_text.c" "$N/native_style_engine.c" "$L/layout_native.c"; do
 "${CC:-cc}" -std=c11 -Wall -Wextra -Werror -c "$src" -o "$TASK/build/$(basename "$src" .c).o"
done
printf '#include "%s/%s/native_style_engine.h"\n#include "%s/%s/native_text.h"\n' "$ROOT" "$N" "$ROOT" "$N" > "$TASK/build/header.cpp"
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror -c "$TASK/build/header.cpp" -o "$TASK/build/header.o"
echo 'PASS: text callbacks, NUL refusal, output preservation, platform-free C11/C++17 compile'
