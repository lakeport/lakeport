#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
TASK="${LP_M9C_TASK:-$HOME/.cache/lakeport/tasks/css-m9c-fonts4-palettes-v1}"
mkdir -p "$TASK/bin" "$TASK/probe"

LIN="$ROOT/packages/lakeport-desktop/linux"
HOST="$ROOT/packages/lakeport-host/native"
WEB="$ROOT/packages/lakeport-web/host"
CLI="${LP_CLI:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW="$HOME/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"

# 1. Generate deterministic COLR v0 + CPAL v1 + GSUB test font
python3 "$LIN/tests/gen_m9c_test_font.py" "$TASK/probe/m9c_test_font.ttf"

# 2. Compile M9c comprehensive fixture to .lpcss
cat > "$TASK/probe/m9c_fixture.css" <<'CSS'
@layer low, high;

@font-feature-values "M9cTestFont", "FallbackFont" {
  @stylistic { v1: 1; v2: 2; bad2: 1 2; }
  @styleset { setA: 1 5; setB: 2; setBad: 105; }
  @character-variant { cvA: 1 2; cvB: 2; }
  @swash { fancy: 1; boldSwash: 2; }
  @ornaments { star: 1; badImp: 2 !important; }
  @annotation { ring: 2; }
}

@font-feature-values "AltFamily" {
  @stylistic { v2: 3; }
}

@layer low {
  @font-feature-values "M9cTestFont" {
    @stylistic { layName: 1; }
  }
}
@layer high {
  @font-feature-values "M9cTestFont" {
    @stylistic { layName: 3; }
  }
}

@font-palette-values --brand {
  font-family: "M9cTestFont";
  base-palette: 1;
  override-colors: 0 #ef4444, 2 rgb(16, 185, 129);
}

@font-palette-values --oob {
  font-family: "M9cTestFont";
  base-palette: 99;
  override-colors: 0 #ff00ff;
}

@font-palette-values --bad-cc {
  font-family: "M9cTestFont";
  base-palette: 0;
  override-colors: 0 currentColor;
}

@font-palette-values --comma-bad {
  font-family: "M9cTestFont", "Other";
  base-palette: 2;
}

@font-palette-values --oklch-ovr {
  font-family: "M9cTestFont";
  base-palette: light;
  override-colors: 0 oklch(0.62 0.25 29);
}

.base-font { font-family: "M9cTestFont", sans-serif; }
.alt-hist { font-variant-alternates: historical-forms; }
.alt-stylistic { font-variant-alternates: stylistic(v2); }
.alt-stylistic-wrong-case { font-variant-alternates: stylistic(V2); }
.alt-styleset { font-variant-alternates: styleset(setA, setB, setBad); }
.alt-cv { font-variant-alternates: character-variant(cvA, cvB); }
.alt-swash-ornm-nalt { font-variant-alternates: swash(fancy) ornaments(star) annotation(ring); }
.alt-bad-arity-imp { font-variant-alternates: stylistic(bad2) ornaments(badImp); }
.alt-dup-invalid { font-variant-alternates: stylistic(v1) stylistic(v2); }
.alt-child-family { font-family: "AltFamily"; }
.alt-ffs-override { font-variant-alternates: historical-forms stylistic(v2); font-feature-settings: "salt" 1; }
.alt-fv-shorthand { font-variant: historical-forms; }
.alt-font-reset { font: 16px "M9cTestFont"; }
.alt-layer-win { font-variant-alternates: stylistic(layName); }

@supports (font-variant-alternates: historical-forms stylistic(foo) styleset(a, b)) and
          (font-palette: palette-mix(in oklch, --brand 30%, dark)) {
  .sup-m9c-ok { opacity: 0.5; }
}
@supports (font-variant-alternates: stylistic(a) stylistic(b)) {
  .sup-m9c-bad { opacity: 0.25; }
}
@supports (font-palette: palette-mix(in bogus, light, dark)) {
  .sup-m9c-bad { opacity: 0.25; }
}

.iacvt-m9c {
  font-variant-alternates: historical-forms;
  font-variant-alternates: var(--does-not-exist);
  font-palette: dark;
  font-palette: var(--does-not-exist);
}

.pal-light { font-palette: light; }
.pal-dark { font-palette: dark; }
.pal-brand { font-palette: --brand; }
.pal-oob { font-palette: --oob; }
.pal-bad-cc { font-palette: --bad-cc; }
.pal-mix-srgb { font-palette: palette-mix(in srgb, light, dark); }
.pal-mix-oklch { font-palette: palette-mix(in oklch, --brand 30%, dark 70%); }
.pal-mix-nested { font-palette: palette-mix(in srgb, palette-mix(in oklch, light, dark), --brand 40%); }
.pal-mix-alpha { font-palette: palette-mix(in srgb, light 20%, dark 20%); }
CSS
"$CLI" compile-lpcss "$TASK/probe/m9c_fixture.css" "$TASK/probe/m9c_fixture.lpcss"

# 3. Live minified Tailwind CSS v4.3.5 M9c fixture -> .lpcss (0 diagnostics)
cat > "$TASK/probe/tw_m9c.html" <<'HTML'
<div class="[font-variant-alternates:historical-forms]"></div>
<div class="[font-palette:dark]"></div>
<div class="[font-palette:palette-mix(in_srgb,light,dark)]"></div>
HTML
cat > "$TASK/probe/tw_in.css" <<CSS
@import "$HOME/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "$TASK/probe/tw_m9c.html";
CSS
"$TW" -i "$TASK/probe/tw_in.css" -o "$TASK/probe/tw_m9c.css" --minify
"$CLI" compile-lpcss "$TASK/probe/tw_m9c.css" "$TASK/probe/tw_m9c.lpcss"

SRCS=(
  "$LIN/tests/css_m9c_fonts4_palettes_test.c"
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
gcc "${CFLAGS[@]}" "${SRCS[@]}" -o "$TASK/bin/m9c_gcc" "${LDFLAGS[@]}"
"$TASK/bin/m9c_gcc" "$TASK/probe/m9c_fixture.lpcss" "$TASK/probe/tw_m9c.lpcss" "$TASK/probe/m9c_test_font.ttf"

echo "=== [2/4] Clang -Werror ==="
clang "${CFLAGS[@]}" "${SRCS[@]}" -o "$TASK/bin/m9c_clang" "${LDFLAGS[@]}"
"$TASK/bin/m9c_clang" "$TASK/probe/m9c_fixture.lpcss" "$TASK/probe/tw_m9c.lpcss" "$TASK/probe/m9c_test_font.ttf"

echo "=== [3/4] GCC ASan + LSan + UBSan ==="
gcc "${CFLAGS[@]}" -g -O1 -fsanitize=address,undefined -fno-omit-frame-pointer \
  "${SRCS[@]}" -o "$TASK/bin/m9c_asan" "${LDFLAGS[@]}"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
  "$TASK/bin/m9c_asan" "$TASK/probe/m9c_fixture.lpcss" "$TASK/probe/tw_m9c.lpcss" "$TASK/probe/m9c_test_font.ttf"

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
