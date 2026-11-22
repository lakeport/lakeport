#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_PLACEHOLDER_CAIRO_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-placeholder/cairo}"
TAILWIND="${2:?missing actual Tailwind binary}"
FIXTURE="${1:?usage: run_placeholder_cairo_tests.sh actual-fixture.lpcss}"
export TMPDIR="$TASK/tmp";mkdir -p "$TMPDIR" "$TASK/build" "$TASK/evidence"
cd "$ROOT";L=packages/lakeport-desktop/linux
python3 - "$L/lakeport_linux_host.c" "$TASK/build/placeholder_cairo.inc" <<'PY'
import sys,pathlib
text=pathlib.Path(sys.argv[1]).read_text()
a=text.index('static inline void cairo_set_argb(');b=text.index('static void resolve_corner_radii(',a)
c=text.index('static void paint_pango_text(');d=text.index('/* Native plugin properties use validated typed values; no JSON',c)
pathlib.Path(sys.argv[2]).write_text(text[a:b]+text[c:d])
PY
read -r -a TEXT_FLAGS <<< "$(pkg-config --cflags --libs pangocairo pangoft2 cairo fontconfig)"
"${CC:-gcc}" -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -I packages/lakeport-web/host -I "$TASK/build" \
 "$L/tests/placeholder_cairo_test.c" "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" "packages/lakeport-host/native/native_text.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" "${TEXT_FLAGS[@]}" -lm -o "$TASK/build/placeholder_cairo_test"
ASAN_OPTIONS=detect_leaks=1 "$TASK/build/placeholder_cairo_test" "$TASK/evidence/placeholder" "$FIXTURE" "$TAILWIND" "${@:3}" | tee "$TASK/evidence/placeholder-cairo.tap"
sha256sum "$TASK/build/placeholder_cairo.inc" "$L/lakeport_linux_host.c" "$TASK/evidence/"*.png > "$TASK/evidence/SHA256SUMS"
