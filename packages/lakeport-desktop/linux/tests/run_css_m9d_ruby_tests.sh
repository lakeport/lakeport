#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
TASK="${LP_M9D_TASK:-$HOME/.cache/lakeport/tasks/css-m9d-ruby-v1}"
mkdir -p "$TASK/bin" "$TASK/probe"

LIN="$ROOT/packages/lakeport-desktop/linux"
HOST="$ROOT/packages/lakeport-host/native"
WEB="$ROOT/packages/lakeport-web/host"
CLI="${LP_CLI:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"

# 1. Compile M9d comprehensive fixture to .lpcss
cat > "$TASK/probe/m9d_fixture.css" <<'CSS'
* { box-sizing: border-box; }
html, body { margin: 0; padding: 0; }
.stage { width: 400px; font-size: 24px; line-height: 24px; }
.box { width: 400px; font-size: 24px; }
.mb10 { margin-bottom: 10px; }
.lh24 { line-height: 24px; }
.lh60 { line-height: 60px; }
.rt12 { font-size: 12px; line-height: 12px; }
.dir-rtl { direction: rtl; }

.vbox { width: 120px; height: 120px; font-size: 24px; line-height: 24px; }
.wm-vrl { writing-mode: vertical-rl; }
.wm-vlr { writing-mode: vertical-lr; }

.d-ruby        { display: ruby; }
.d-inline-ruby { display: inline ruby; }
.d-block-ruby  { display: block ruby; }
.d-ruby-block  { display: ruby block; }
.d-rb          { display: ruby-base; }
.d-rt          { display: ruby-text; }
.d-rbc         { display: ruby-base-container; }
.d-rtc         { display: ruby-text-container; }
.float-left    { float: left; }

.rp-under     { ruby-position: under; }
.rp-alt       { ruby-position: alternate; }
.rp-alt-over  { ruby-position: alternate over; }
.rp-over-alt  { ruby-position: over alternate; }
.rp-alt-under { ruby-position: alternate under; }
.rp-under-alt { ruby-position: under alternate; }
.rp-inter     { ruby-position: inter-character; }
.rp-bad       { ruby-position: over under; }

.ra-start   { ruby-align: start; }
.ra-center  { ruby-align: center; }
.ra-between { ruby-align: space-between; }
.ra-around  { ruby-align: space-around; }
.ra-bad     { ruby-align: justify; }

.ro-none { ruby-overhang: none; }
.ro-bad  { ruby-overhang: start; }

@supports (display: ruby) and (display: block ruby) and (display: ruby-base) and
          (display: ruby-text) and (display: ruby-base-container) and (display: ruby-text-container) and
          (ruby-position: alternate under) and (ruby-align: space-between) and (ruby-overhang: none) {
  .sup-ok { opacity: 0.5; }
}
@supports (ruby-position: over under) {
  .sup-bad { opacity: 0.25; }
}
@supports (ruby-align: bogus) {
  .sup-bad { opacity: 0.25; }
}
@supports (ruby-overhang: bogus) {
  .sup-bad { opacity: 0.25; }
}

.var-ok {
  --rp: under;
  --ra: center;
  --ro: none;
  ruby-position: var(--rp);
  ruby-align: var(--ra);
  ruby-overhang: var(--ro);
}

.iacvt-box {
  ruby-position: under;
  ruby-position: var(--missing-rp);
  ruby-align: start;
  ruby-align: var(--missing-ra);
  ruby-overhang: none;
  ruby-overhang: var(--missing-ro);
}
CSS
"$CLI" compile-lpcss "$TASK/probe/m9d_fixture.css" "$TASK/probe/m9d_fixture.lpcss"

# 2. Live minified Tailwind CSS v4.3.5 M9d utilities -> .lpcss (0 diagnostics)
cat > "$TASK/probe/tw_m9d.html" <<'HTML'
<div class="[display:ruby] [display:block_ruby] [display:ruby-base] [display:ruby-text] [ruby-position:under] [ruby-position:alternate_under] [ruby-align:space-between] [ruby-overhang:none]"></div>
HTML
cat > "$TASK/probe/tw_in.css" <<CSS
@import "$TW_NODE/tailwindcss/utilities.css" source(none);
@source "$TASK/probe/tw_m9d.html";
CSS
"$TW" -i "$TASK/probe/tw_in.css" -o "$TASK/probe/tw_m9d.css" --minify
"$CLI" compile-lpcss "$TASK/probe/tw_m9d.css" "$TASK/probe/tw_m9d.lpcss"

SRCS=(
  "$LIN/tests/css_m9d_ruby_test.c"
  "$LIN/lpcss_native.c"
  "$LIN/layout_native.c"
  "$LIN/lp_native_pure.c"
  "$LIN/lp2_wire_native.c"
  "$HOST/native_text.c"
  "$HOST/json_mini.c"
)
CFLAGS=(
  -std=c11 -O2 -Wall -Wextra -Werror
  -I"$LIN" -I"$LIN/tests" -I"$HOST" -I"$WEB"
)
LDFLAGS=(-lm)

echo "=== [1/4] GCC -Werror ==="
gcc "${CFLAGS[@]}" "${SRCS[@]}" -o "$TASK/bin/m9d_gcc" "${LDFLAGS[@]}"
"$TASK/bin/m9d_gcc" "$TASK/probe/m9d_fixture.lpcss" "$TASK/probe/tw_m9d.lpcss"

echo "=== [2/4] Clang -Werror ==="
clang "${CFLAGS[@]}" "${SRCS[@]}" -o "$TASK/bin/m9d_clang" "${LDFLAGS[@]}"
"$TASK/bin/m9d_clang" "$TASK/probe/m9d_fixture.lpcss" "$TASK/probe/tw_m9d.lpcss"

echo "=== [3/4] GCC ASan + LSan + UBSan ==="
gcc "${CFLAGS[@]}" -g -O1 -fsanitize=address,undefined -fno-omit-frame-pointer \
  "${SRCS[@]}" -o "$TASK/bin/m9d_asan" "${LDFLAGS[@]}"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
  "$TASK/bin/m9d_asan" "$TASK/probe/m9d_fixture.lpcss" "$TASK/probe/tw_m9d.lpcss"

echo "=== [4/4] Linux GTK4 Host + text_pango_native -Werror Compile ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -c \
  -I"$LIN" -I"$HOST" -I"$WEB" \
  $(pkg-config --cflags pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0 harfbuzz) \
  "$LIN/text_pango_native.c" -o "$TASK/bin/text_pango_native.o"
gcc -std=c11 -O2 -Wall -Wextra -Werror -c \
  -I"$LIN" -I"$HOST" -I"$WEB" \
  $(pkg-config --cflags gtk4 pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0 harfbuzz) \
  "$LIN/lakeport_linux_host.c" -o "$TASK/bin/lakeport_linux_host.o"
echo "Linux GTK4 host + text_pango_native compiled cleanly (-Werror)."
