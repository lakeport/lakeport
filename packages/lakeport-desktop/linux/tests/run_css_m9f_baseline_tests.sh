#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
TASK="${LP_M9F_TASK:-$HOME/.cache/lakeport/tasks/css-m9f-baseline-v1}"
mkdir -p "$TASK/bin" "$TASK/probe"

LIN="$ROOT/packages/lakeport-desktop/linux"
HOST="$ROOT/packages/lakeport-host/native"
WEB="$ROOT/packages/lakeport-web/host"
CLI="${LP_CLI:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"

# 1. Compile M9f fixture stylesheet with live Lean CLI (exercises :lang() + all M9f properties)
cat > "$TASK/probe/m9f_fixture.css" <<'CSS'
* { box-sizing: border-box; }
html, body { margin: 0; padding: 0; font-family: sans-serif; font-size: 16px; }
.stage { position: relative; width: 1200px; }
:lang(de) {
  border-left: 4px solid #2563eb;
  color: #dc2626;
}
:lang("*-CH") {
  color: #1d4ed8;
}
.m9f-props {
  display: inline-block;
  hyphens: auto;
  hyphenate-character: "~";
  hyphenate-limit-chars: 8 3 4;
  content-visibility: hidden;
  contain-intrinsic-width: auto 240px;
  contain-intrinsic-height: 90px;
  font-size-adjust: cap-height 0.72;
  unicode-bidi: bidi-override;
  text-combine-upright: all;
  page-break-before: always;
  page-break-after: avoid;
  page-break-inside: avoid;
}
.inherit-parent {
  hyphens: auto;
  hyphenate-character: "~";
  hyphenate-limit-chars: 8 3 4;
  font-size-adjust: cap-height 0.72;
  text-combine-upright: all;
  content-visibility: visible;
  unicode-bidi: bidi-override;
  contain-intrinsic-width: 120px;
}
.vert-cis {
  display: inline-block;
  writing-mode: vertical-rl;
  contain: size;
  contain-intrinsic-inline-size: 140px;
  contain-intrinsic-block-size: 75px;
}
.vert-tcu {
  writing-mode: vertical-rl;
  height: 200px;
  font-size: 20px;
}
.tcu-box {
  display: inline-block;
  text-combine-upright: all;
  font-size: 20px;
}
.narrow-auto {
  width: 96px;
  font-size: 16px;
  hyphens: auto;
}
.narrow-none {
  width: 96px;
  font-size: 16px;
  hyphens: none;
}
.narrow-custom-hc {
  width: 108px;
  font-size: 16px;
  hyphens: auto;
  hyphenate-character: "==";
}
.fsa-base {
  display: inline-block;
  font-size: 20px;
  font-size-adjust: none;
}
.fsa-big {
  display: inline-block;
  font-size: 20px;
  font-size-adjust: ex-height 0.80;
}
@supports selector(:lang(de)) and (hyphenate-character: "~") and (hyphenate-limit-chars: 6 3 3)
  and (content-visibility: hidden) and (contain-intrinsic-size: auto 200px)
  and (font-size-adjust: cap-height 0.7) and (unicode-bidi: bidi-override)
  and (text-combine-upright: all) and (page-break-before: always) {
  .sup-check { background-color: #16a34a; }
}
CSS
"$CLI" compile-lpcss "$TASK/probe/m9f_fixture.css" "$TASK/probe/m9f_fixture.lpcss"

# 2. Generate & compile live minified Tailwind CSS v4.3.5
cat > "$TASK/probe/tw4_in.css" <<CSS
@import "$TW_NODE/tailwindcss/theme.css";
@import "$TW_NODE/tailwindcss/utilities.css" source(none);
@source inline("hyphens-auto hyphens-manual hyphens-none p-4 rounded-lg bg-blue-600 text-white font-semibold");
CSS
"$TW" -i "$TASK/probe/tw4_in.css" -o "$TASK/probe/tw4.min.css" --minify
"$CLI" compile-lpcss "$TASK/probe/tw4.min.css" "$TASK/probe/tw4.lpcss"

PANGO_CFLAGS=$(pkg-config --cflags pangocairo pangoft2 fontconfig)
PANGO_LIBS=$(pkg-config --libs pangocairo pangoft2 fontconfig)
SRCS=(
  "$LIN/tests/css_m9f_baseline_test.c"
  "$LIN/lp_native_pure.c"
  "$LIN/lpcss_native.c"
  "$LIN/layout_native.c"
  "$LIN/lp2_wire_native.c"
  "$LIN/text_pango_native.c"
  "$HOST/native_text.c"
  "$HOST/native_style_engine.c"
  "$HOST/json_mini.c"
)

echo "=== [1/4] GCC -std=c11 -O2 -Wall -Wextra -Werror ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror $PANGO_CFLAGS -I"$LIN" -I"$LIN/tests" -I"$HOST" -I"$WEB" \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/bin/m9f_gcc"
"$TASK/bin/m9f_gcc" "$TASK/probe/m9f_fixture.lpcss" "$TASK/probe/tw4.lpcss"

echo "=== [2/4] Clang -std=c11 -O2 -Wall -Wextra -Werror ==="
clang -std=c11 -O2 -Wall -Wextra -Werror $PANGO_CFLAGS -I"$LIN" -I"$LIN/tests" -I"$HOST" -I"$WEB" \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/bin/m9f_clang"
"$TASK/bin/m9f_clang" "$TASK/probe/m9f_fixture.lpcss" "$TASK/probe/tw4.lpcss"

echo "=== [3/4] GCC ASan + LSan + UBSan ==="
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  $PANGO_CFLAGS -I"$LIN" -I"$LIN/tests" -I"$HOST" -I"$WEB" \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/bin/m9f_asan"
# Run pure+cascade+layout under strict LSan (GLib/Fontconfig has process-global one-time caches),
# and run full Pango under ASan+UBSan (detect_leaks=0).
ASAN_OPTIONS=detect_leaks=1:abort_on_error=1:halt_on_error=1 \
UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
  "$TASK/bin/m9f_asan" "$TASK/probe/m9f_fixture.lpcss" "$TASK/probe/tw4.lpcss" --no-pango
ASAN_OPTIONS=detect_leaks=0:abort_on_error=1:halt_on_error=1 \
UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
  "$TASK/bin/m9f_asan" "$TASK/probe/m9f_fixture.lpcss" "$TASK/probe/tw4.lpcss"

echo "=== [4/4] GTK4 Linux Host Compile Check (-Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror \
  $(pkg-config --cflags gtk4 cairo pangocairo) \
  -I"$LIN" -I"$HOST" -I"$WEB" \
  -c "$LIN/lakeport_linux_host.c" -o "$TASK/bin/lakeport_linux_host.o"

echo "M9F_TEST_SUITE_GREEN"
