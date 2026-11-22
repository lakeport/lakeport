#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_PLACEHOLDER_CENSUS_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-placeholder/census-native}"
CENSUS="${1:?usage: run_placeholder_census.sh census-dir}"
mkdir -p "$TASK/tmp" "$TASK/build" "$TASK/evidence";export TMPDIR="$TASK/tmp"
cd "$ROOT";L=packages/lakeport-desktop/linux
read -r -a TEXT_FLAGS <<< "$(pkg-config --cflags --libs pangocairo pangoft2 cairo fontconfig)"
"${CC:-gcc}" -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined "$L/tests/placeholder_census_probe.c" "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" "packages/lakeport-host/native/native_text.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" "${TEXT_FLAGS[@]}" -lm -o "$TASK/build/placeholder_census_probe"
for mode in optimized nested;do ASAN_OPTIONS=detect_leaks=1 "$TASK/build/placeholder_census_probe" "$CENSUS/$mode.lpcss" "$CENSUS/$mode-browser-reference.json" > "$TASK/evidence/$mode-native-comparison.json";done
