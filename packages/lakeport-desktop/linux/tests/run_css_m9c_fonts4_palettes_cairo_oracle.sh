#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M9C_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m9c-fonts4-palettes-v1/oracle}"
CLI="${M9C_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
mkdir -p "$TASK/build" "$TASK/tmp" "$TASK/fonts"
export TMPDIR="$TASK/tmp"

# 1. Generate deterministic M9cTestFont (GSUB + COLR v0 + CPAL v1)
python3 "$L/tests/gen_m9c_test_font.py" "$TASK/m9c_test_font.ttf"

# 2. Generate live Tailwind CSS v4.3.5 utilities for P12 (without Preflight)
cat > "$TASK/tw_p12.html" <<'HTML'
<div class="[font-variant-alternates:historical-forms] [font-palette:dark]"></div>
<div class="[font-palette:palette-mix(in_srgb,light,dark)]"></div>
HTML
cat > "$TASK/tw_in.css" <<CSS
@import "$TW_NODE/tailwindcss/theme.css";
@import "$TW_NODE/tailwindcss/utilities.css" source(none);
@source "$TASK/tw_p12.html";
CSS
"$TW" -i "$TASK/tw_in.css" -o "$TASK/tw_p12.css" --minify

cat > "$TASK/base.css" <<'CSS'
* { box-sizing: border-box; }
html, body {
  margin: 0; padding: 0;
  width: 640px; height: 480px;
  background-color: #f1f5f9;
  overflow: hidden;
}

@font-face {
  font-family: "M9cTestFont";
  src: url("m9c_test_font.ttf");
  font-weight: 400;
  font-style: normal;
}

@font-feature-values "M9cTestFont" {
  @stylistic { v1: 1; v2: 2; v3: 3; }
  @styleset { setA: 1; setB: 2; }
  @character-variant { cvA: 1 2; cvA1: 1 1; cvB: 2; }
  @swash { fancy: 1; altSwash: 2; }
  @ornaments { star: 1; }
  @annotation { trio: 1; ring: 2; }
}

@font-palette-values --brand {
  font-family: "M9cTestFont";
  base-palette: 1;
  override-colors: 0 #ef4444, 2 #10b981;
}

@font-palette-values --oklch-ovr {
  font-family: "M9cTestFont";
  base-palette: 0;
  override-colors: 1 oklch(0.68 0.22 320), 3 #0ea5e9;
}

.stage {
  position: relative;
  width: 640px; height: 480px;
  background-color: #f1f5f9;
  font-family: "M9cTestFont";
}
.panel {
  position: absolute;
  width: 192px; height: 106px;
  background-color: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  padding: 8px;
  overflow: hidden;
}
.flex-row {
  display: flex;
  flex-direction: row;
  align-items: center;
  justify-content: space-around;
}
.p1  { left: 16px;  top: 12px;  }
.p2  { left: 224px; top: 12px;  }
.p3  { left: 432px; top: 12px;  }
.p4  { left: 16px;  top: 130px; }
.p5  { left: 224px; top: 130px; }
.p6  { left: 432px; top: 130px; }
.p7  { left: 16px;  top: 248px; }
.p8  { left: 224px; top: 248px; }
.p9  { left: 432px; top: 248px; }
.p10 { left: 16px;  top: 366px; }
.p11 { left: 224px; top: 366px; }
.p12 { left: 432px; top: 366px; }

.glyph {
  font-family: "M9cTestFont";
  font-size: 40px;
  line-height: 40px;
  color: #0f172a;
}

.g-norm     { font-variant-alternates: normal; }
.g-hist     { font-variant-alternates: historical-forms; }
.g-salt1    { font-variant-alternates: stylistic(v1); }
.g-salt2    { font-variant-alternates: stylistic(v2); }
.g-salt3    { font-variant-alternates: stylistic(v3); }
.g-styleset { font-variant-alternates: styleset(setA, setB); }
.g-cv       { font-variant-alternates: character-variant(cvA, cvB); }
.g-cv1      { font-variant-alternates: character-variant(cvA1); }
.g-swash1   { font-variant-alternates: swash(fancy); }
.g-swash2   { font-variant-alternates: swash(altSwash); }
.g-ornm     { font-variant-alternates: ornaments(star); }
.g-nalt1    { font-variant-alternates: annotation(trio); }
.g-nalt2    { font-variant-alternates: annotation(ring); }

.pal-norm       { font-palette: normal; }
.pal-light      { font-palette: light; }
.pal-dark       { font-palette: dark; }
.pal-brand      { font-palette: --brand; }
.pal-oklch      { font-palette: --oklch-ovr; }
.pal-mix-srgb   { font-palette: palette-mix(in srgb, light, dark); }
.pal-mix-oklch  { font-palette: palette-mix(in oklch, --brand 35%, dark 65%); }
.pal-mix-nested { font-palette: palette-mix(in srgb, palette-mix(in oklch, light, dark), --brand 40%); }

.g-combo-parent {
  font-variant-alternates: styleset(setA, setB);
  font-palette: --brand;
}
CSS

cat "$TASK/base.css" "$TASK/tw_p12.css" > "$TASK/oracle.css"
"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

cat > "$TASK/oracle.html" <<'HTML'
<!doctype html>
<html>
<head>
<meta charset="utf-8" />
<link rel="stylesheet" href="oracle.css" />
</head>
<body>
<div class="stage">
  <div class="panel p1 flex-row"><div class="glyph g-norm">ABCD</div></div>
  <div class="panel p2 flex-row"><div class="glyph g-hist">ABCD</div></div>
  <div class="panel p3 flex-row"><div class="glyph g-salt1">A</div><div class="glyph g-salt2">A</div><div class="glyph g-salt3">A</div></div>
  <div class="panel p4 flex-row"><div class="glyph g-styleset">AB</div><div class="glyph g-norm">AB</div></div>
  <div class="panel p5 flex-row"><div class="glyph g-cv">AB</div><div class="glyph g-cv1">A</div></div>
  <div class="panel p6 flex-row"><div class="glyph g-swash1">AD</div><div class="glyph g-swash2">AD</div></div>
  <div class="panel p7 flex-row"><div class="glyph g-ornm">A</div><div class="glyph g-nalt1">A</div><div class="glyph g-nalt2">A</div></div>
  <div class="panel p8 flex-row"><div class="glyph pal-norm">C</div><div class="glyph pal-light">C</div><div class="glyph pal-dark">C</div></div>
  <div class="panel p9 flex-row"><div class="glyph pal-brand">CA</div><div class="glyph pal-oklch">C</div></div>
  <div class="panel p10 flex-row"><div class="glyph pal-mix-srgb">C</div><div class="glyph pal-mix-oklch">C</div><div class="glyph pal-mix-nested">C</div></div>
  <div class="panel p11 flex-row g-combo-parent"><div class="glyph">AB</div><div class="glyph">C</div></div>
  <div class="panel p12 flex-row"><div class="glyph [font-variant-alternates:historical-forms] [font-palette:dark]">AC</div><div class="glyph [font-palette:palette-mix(in_srgb,light,dark)]">C</div></div>
</div>
</body>
</html>
HTML

# 3. Render Chrome 159 headless DPR 2 reference (short TMPDIR avoids Unix socket path limit)
CHROME_TMP="$HOME/.cache/lakeport/tasks/m9c-t"
mkdir -p "$CHROME_TMP"
TMPDIR="$CHROME_TMP" "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --force-device-scale-factor=2 --window-size=640,480 --hide-scrollbars --virtual-time-budget=1000 \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"
rm -rf "$CHROME_TMP"

# 4. Build & run Lakeport Linux Cairo oracle (ASan + UBSan)
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -Wall -Wextra -Werror -Wno-unused-function \
  -I"$L" -I"$L/tests" -I"$N" -I"$ROOT/packages/lakeport-web/host" \
  $(pkg-config --cflags gtk4 pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0 harfbuzz) \
  "$L/tests/css_m9c_fonts4_palettes_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$L/text_pango_native.c" "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  -o "$TASK/build/m9c_cairo_oracle" \
  $(pkg-config --libs gtk4 pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0 harfbuzz) -lm

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m9c_cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$TASK/fonts" "$TASK/cairo.png"

# 5. Compare Chrome 159 vs Linux Cairo across all 12 panels + write 4x diff map
python3 - "$TASK/chrome.png" "$TASK/cairo.png" "$TASK/diff_cairo.png" <<'PY'
import sys
from PIL import Image, ImageChops

c_im = Image.open(sys.argv[1]).convert("RGB")
l_im = Image.open(sys.argv[2]).convert("RGB")
assert c_im.size == l_im.size == (1280, 960), f"size mismatch: {c_im.size} vs {l_im.size}"

diff = ImageChops.difference(c_im, l_im)
# 4x amplified diff map
diff4 = diff.point(lambda x: min(255, x * 4))
diff4.save(sys.argv[3])

def region_mae(a, b, box):
    ca = a.crop(box).tobytes()
    cb = b.crop(box).tobytes()
    total = sum(abs(x - y) for x, y in zip(ca, cb))
    return total / len(ca)

full_mae = region_mae(c_im, l_im, (0, 0, 1280, 960))
print(f"FULL 1280x960 MAE = {full_mae:.4f} ({100.0*(1.0 - full_mae/255.0):.3f}% match)")

panels = [
    ("P1-normal",        (16, 12)),
    ("P2-hist",          (224, 12)),
    ("P3-stylistic",     (432, 12)),
    ("P4-styleset",      (16, 130)),
    ("P5-char-var",      (224, 130)),
    ("P6-swash",         (432, 130)),
    ("P7-ornm-nalt",     (16, 248)),
    ("P8-pal-n-l-d",     (224, 248)),
    ("P9-pal-overrides", (432, 248)),
    ("P10-pal-mix",      (16, 366)),
    ("P11-combo-inh",    (224, 366)),
    ("P12-tw4",          (432, 366)),
]
worst = 0.0
for name, (x, y) in panels:
    box = (x * 2, y * 2, (x + 192) * 2, (y + 106) * 2)
    m = region_mae(c_im, l_im, box)
    worst = max(worst, m)
    print(f"  {name:18s}: MAE = {m:.4f}")
print(f"WORST_PANEL_MAE = {worst:.4f}")
PY
