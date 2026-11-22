#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
TASK="${LP_M9B_TASK:-$HOME/.cache/lakeport/tasks/css-m9b-svg-refs-v1}"
mkdir -p "$TASK/bin" "$TASK/probe"

LIN="$ROOT/packages/lakeport-desktop/linux"
HOST="$ROOT/packages/lakeport-host/native"
WEB="$ROOT/packages/lakeport-web/host"
CLI="${LP_CLI:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW="$HOME/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"

# 1. Compile binary .lpcss fixture for M9b url(#id) parsing & @supports
cat > "$TASK/probe/bin_fixture.css" <<'CSS'
.cp-url { clip-path: url(#cp1); }
.cp-quoted { clip-path: url('#cp1'); }
.cp-bad-box { clip-path: url(#cp1) border-box; }
.cp-bad-empty { clip-path: url(); }
.flt-url { filter: url(#f1); }
.flt-chain { filter: blur(2px) url(#f1) contrast(1.5); }
.bd-url { backdrop-filter: url(#f1); }
.msk-url { mask-image: url(#m1); }
@supports (clip-path: url(#cp)) and (filter: url(#f)) and (mask-image: url(#m)) {
  .sup-ok { opacity: 0.5; }
}
@supports (clip-path: url(#cp) border-box) {
  .sup-bad { opacity: 0.25; }
}
CSS
"$CLI" compile-lpcss "$TASK/probe/bin_fixture.css" "$TASK/probe/bin_fixture.lpcss"

# 2. Generate live minified Tailwind CSS v4.3.5 fixture & compile to .lpcss
cat > "$TASK/probe/tw_m9b.html" <<'HTML'
<div class="[clip-path:url(#tw-cp)]"></div>
<div class="[mask-image:url(#tw-mask)] mask-type-alpha"></div>
<div class="[filter:url(#tw-flt)]"></div>
<div class="[backdrop-filter:url(#tw-bd)]"></div>
HTML
cat > "$TASK/probe/tw_in.css" <<CSS
@import "$HOME/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss";
@source "./tw_m9b.html";
CSS
"$TW" -i "$TASK/probe/tw_in.css" -o "$TASK/probe/tw_m9b.css" --minify
"$CLI" compile-lpcss "$TASK/probe/tw_m9b.css" "$TASK/probe/tw_m9b.lpcss"

SRCS=(
  "$LIN/tests/css_m9b_svg_refs_test.c"
  "$LIN/lpcss_native.c"
  "$LIN/layout_native.c"
  "$LIN/lp_native_pure.c"
  "$LIN/lp2_wire_native.c"
  "$LIN/text_pango_native.c"
  "$HOST/native_text.c"
  "$HOST/json_mini.c"
)
CFLAGS=(
  -std=c11 -O2 -Wall -Wextra -Werror -DLP_M9B_USE_PANGO
  -I"$LIN" -I"$LIN/tests" -I"$HOST" -I"$WEB"
  $(pkg-config --cflags pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0)
)
LDFLAGS=(
  $(pkg-config --libs pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0) -lm
)

echo "=== [1/4] GCC -Werror ==="
gcc "${CFLAGS[@]}" "${SRCS[@]}" -o "$TASK/bin/m9b_gcc" "${LDFLAGS[@]}"
"$TASK/bin/m9b_gcc" "$TASK/probe/bin_fixture.lpcss" "$TASK/probe/tw_m9b.lpcss"

echo "=== [2/4] Clang -Werror ==="
clang "${CFLAGS[@]}" "${SRCS[@]}" -o "$TASK/bin/m9b_clang" "${LDFLAGS[@]}"
"$TASK/bin/m9b_clang" "$TASK/probe/bin_fixture.lpcss" "$TASK/probe/tw_m9b.lpcss"

echo "=== [3/4] GCC ASan + LSan + UBSan ==="
gcc "${CFLAGS[@]}" -g -O1 -fsanitize=address,undefined -fno-omit-frame-pointer \
  "${SRCS[@]}" -o "$TASK/bin/m9b_asan" "${LDFLAGS[@]}"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
  "$TASK/bin/m9b_asan" "$TASK/probe/bin_fixture.lpcss" "$TASK/probe/tw_m9b.lpcss"

echo "=== [4/4] Linux GTK4 Host -Werror Compile ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -c \
  -I"$LIN" -I"$HOST" -I"$WEB" \
  $(pkg-config --cflags gtk4 pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0) \
  "$LIN/lakeport_linux_host.c" -o "$TASK/bin/lakeport_linux_host.o"
echo "Linux GTK4 host compiled cleanly (-Werror)."
