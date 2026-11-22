#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
TASK="${LP_M9A_TASK:-$HOME/.cache/lakeport/tasks/css-m9a-form-linebreak-v1}"
mkdir -p "$TASK/bin" "$TASK/probe"

LIN="$ROOT/packages/lakeport-desktop/linux"
HOST="$ROOT/packages/lakeport-host/native"
WEB="$ROOT/packages/lakeport-web/host"
CLI="${LP_CLI:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW="$HOME/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"

# 1. Compile binary .lpcss fixture containing ::file-selector-button, ::placeholder, and line-break
cat > "$TASK/probe/bin_fixture.css" <<'CSS'
.bin-file::file-selector-button {
  background-color: #ede9fe;
  color: #6d28d9;
  border: 0;
  padding: 6px 14px;
  border-radius: 9999px;
}
.bin-ph::placeholder { color: #e11d48; opacity: 0.75; }
.bin-lb { line-break: anywhere; }
@supports (line-break: anywhere) { .sup-lb-ok { opacity: 0.5; } }
@supports (line-break: loose) and (not (line-break: bogus)) { .sup-lb-combo { opacity: 0.5; } }
@supports (line-break: bogus) { .sup-lb-bad { opacity: 0.25; } }
@supports selector(::file-selector-button) { .sup-sel-opaque { opacity: 0.25; } }
CSS
"$CLI" compile-lpcss "$TASK/probe/bin_fixture.css" "$TASK/probe/bin_fixture.lpcss"

# 2. Generate live minified Tailwind CSS v4.3.5 fixture & compile to .lpcss
cat > "$TASK/probe/tw_m9a.html" <<'HTML'
<input class="placeholder:italic placeholder:text-rose-500 placeholder:opacity-75 placeholder:bg-amber-100" />
<input type="file" class="file:mr-4 file:rounded-full file:border-0 file:bg-violet-50 file:px-4 file:py-2 file:text-sm file:font-semibold file:text-violet-700 hover:file:bg-violet-100" />
<div class="[line-break:anywhere] [line-break:strict] [line-break:loose]"></div>
HTML
cat > "$TASK/probe/tw_in.css" <<CSS
@import "$HOME/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss";
@source "./tw_m9a.html";
CSS
"$TW" -i "$TASK/probe/tw_in.css" -o "$TASK/probe/tw_m9a.css" --minify
"$CLI" compile-lpcss "$TASK/probe/tw_m9a.css" "$TASK/probe/tw_m9a.lpcss"

SRCS=(
  "$LIN/tests/css_m9a_form_linebreak_test.c"
  "$LIN/lpcss_native.c"
  "$LIN/layout_native.c"
  "$LIN/lp_native_pure.c"
  "$LIN/lp2_wire_native.c"
  "$LIN/text_pango_native.c"
  "$HOST/native_text.c"
  "$HOST/json_mini.c"
)
CFLAGS=(
  -std=c11 -O2 -Wall -Wextra -Werror -DLP_M9A_USE_PANGO
  -I"$LIN" -I"$LIN/tests" -I"$HOST" -I"$WEB"
  $(pkg-config --cflags pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0)
)
LDFLAGS=(
  $(pkg-config --libs pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0) -lm
)

echo "=== [1/4] GCC -Werror ==="
gcc "${CFLAGS[@]}" "${SRCS[@]}" -o "$TASK/bin/m9a_gcc" "${LDFLAGS[@]}"
"$TASK/bin/m9a_gcc" "$TASK/probe/bin_fixture.lpcss" "$TASK/probe/tw_m9a.lpcss"

echo "=== [2/4] Clang -Werror ==="
clang "${CFLAGS[@]}" "${SRCS[@]}" -o "$TASK/bin/m9a_clang" "${LDFLAGS[@]}"
"$TASK/bin/m9a_clang" "$TASK/probe/bin_fixture.lpcss" "$TASK/probe/tw_m9a.lpcss"

echo "=== [3/4] GCC ASan + LSan + UBSan ==="
gcc "${CFLAGS[@]}" -g -O1 -fsanitize=address,undefined -fno-omit-frame-pointer \
  "${SRCS[@]}" -o "$TASK/bin/m9a_asan" "${LDFLAGS[@]}"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
  "$TASK/bin/m9a_asan" "$TASK/probe/bin_fixture.lpcss" "$TASK/probe/tw_m9a.lpcss"

echo "=== [4/4] Linux GTK4 Host -Werror Compile ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -c \
  -I"$LIN" -I"$HOST" -I"$WEB" \
  $(pkg-config --cflags gtk4 pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0) \
  "$LIN/lakeport_linux_host.c" -o "$TASK/bin/lakeport_linux_host.o"
echo "Linux GTK4 host compiled cleanly (-Werror)."
