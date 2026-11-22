#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_SHADOW_TASK:-/home/ubuntu/.cache/lakeport/tasks/css-shadows/desktop/cairo}"
REF="${1:-$ROOT/packages/lakeport-desktop/linux/tests/fixtures/box-shadows-browser-dpr2-v2}"
mkdir -p "$TASK/tmp" "$TASK/build" "$TASK/evidence";export TMPDIR="$TASK/tmp"
cd "$ROOT";L=packages/lakeport-desktop/linux
python3 - "$L/lakeport_linux_host.c" "$TASK/build/shadow_cairo.inc" <<'PY'
import sys,pathlib
s=pathlib.Path(sys.argv[1]).read_text();pathlib.Path(sys.argv[2]).write_text(s[s.index('static inline void cairo_set_argb('):s.index('static void paint_pango_text_ex(')])
PY
python3 "$L/tests/generate_shadow_cases.py" "${LAKEPORT_SHADOW_FIXTURE:-packages/lakeport-cli/tests/fixtures/box-shadows/cases.json}" "$REF" "$TASK/build/shadow_cases.inc"
read -r -a FLAGS <<< "$(pkg-config --cflags --libs pangocairo pangoft2 cairo)"
gcc -std=c11 -O2 -g -Wall -Wextra -Werror -Wno-unused-function -I "$TASK/build" -I "$L" "$L/tests/shadow_cairo_test.c" "$L/lp_native_pure.c" "$L/lpcss_native.c" "$L/lp2_wire_native.c" "${FLAGS[@]}" -lm -o "$TASK/build/shadow_cairo_test"
"$TASK/build/shadow_cairo_test" "$TASK/evidence" | tee "$TASK/evidence/shadow-cairo.log"
