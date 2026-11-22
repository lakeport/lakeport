#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M9D_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m9d-ruby-v1/oracle}"
CLI="${M9D_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
mkdir -p "$TASK/build" "$TASK/tmp" "$TASK/fonts"

# 1. Stage deterministic Ahem.ttf
cp "$ROOT/packages/lakeport-style/fonts/Ahem.ttf" "$TASK/Ahem.ttf"

# 2. Generate live Tailwind CSS v4.3.5 utilities for P12 (without Preflight)
cat > "$TASK/tw_p12.html" <<'HTML'
<div class="[display:ruby] [display:ruby-base] [display:ruby-text] [ruby-position:under] [ruby-align:center] [ruby-overhang:none]"></div>
HTML
cat > "$TASK/tw_in.css" <<CSS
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
  font-family: "Ahem";
  src: url("Ahem.ttf");
  font-weight: 400;
  font-style: normal;
}

.stage {
  position: relative;
  width: 640px; height: 480px;
  background-color: #f1f5f9;
  font-family: "Ahem";
  font-size: 24px;
  line-height: 24px;
  color: #0f172a;
}
.panel {
  position: absolute;
  width: 192px; height: 106px;
  background-color: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  padding: 10px;
  overflow: hidden;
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

.line {
  font-family: "Ahem";
  font-size: 24px;
  line-height: 24px;
}
.lh60 { line-height: 60px; }
.band { background-color: #e2e8f0; }
.row-gap { margin-bottom: 10px; }

.adj {
  display: inline;
  color: #94a3b8;
}
.d-ruby       { display: ruby; }
.d-block-ruby { display: block ruby; font-size: 24px; line-height: 24px; }
.d-rb, .rb-col { display: ruby-base; color: #0f172a; }
.d-rt         { display: ruby-text; font-size: 12px; line-height: 12px; }
.rt-red       { color: #dc2626; font-size: 12px; line-height: 12px; }
.rt-blue      { color: #2563eb; font-size: 12px; line-height: 12px; }
.rt-green     { color: #059669; font-size: 12px; line-height: 12px; }
.rt-purple    { color: #7c3aed; font-size: 12px; line-height: 12px; }

.rp-under  { ruby-position: under; }
.ra-start  { ruby-align: start; }
.ra-center { ruby-align: center; }
.ra-between { ruby-align: space-between; }
.ra-around { ruby-align: space-around; }
.ro-none   { ruby-overhang: none; }

.p12-row {
  display: flex;
  flex-direction: row;
  align-items: center;
  gap: 8px;
}
.vcol {
  width: 44px;
  height: 76px;
  background-color: #f8fafc;
  font-size: 24px;
  line-height: 24px;
}
.wm-vrl { writing-mode: vertical-rl; }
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
  <div class="panel p1"><div class="line"><span class="adj">X</span><span class="d-ruby"><span class="d-rb">BB</span><span class="d-rt rt-red">AA</span></span><span class="adj">Y</span></div></div>
  <div class="panel p2"><div class="line rp-under"><span class="adj">X</span><span class="d-ruby"><span class="d-rb">BB</span><span class="d-rt rt-blue">AA</span></span><span class="adj">Y</span></div></div>
  <div class="panel p3"><div class="line ro-none"><span class="d-ruby"><span class="d-rb">B</span><span class="d-rt rt-red">AAAA</span></span></div></div>
  <div class="panel p4"><div class="line ra-start"><span class="d-ruby"><span class="d-rb">BBBB</span><span class="d-rt rt-red">A B</span></span></div></div>
  <div class="panel p5"><div class="line ra-center"><span class="d-ruby"><span class="d-rb">BBBB</span><span class="d-rt rt-blue">A B</span></span></div></div>
  <div class="panel p6"><div class="line ra-between"><span class="d-ruby"><span class="d-rb">BBBB</span><span class="d-rt rt-green">A B</span></span></div></div>
  <div class="panel p7"><div class="line ra-around"><span class="d-ruby"><span class="d-rb">BBBB</span><span class="d-rt rt-purple">A B</span></span></div></div>
  <div class="panel p8"><div class="line ro-none"><span class="d-ruby"><span class="d-rb">B</span><span class="d-rt rt-red">AAA</span><span class="d-rb">BB</span><span class="d-rt rt-blue">A</span></span></div></div>
  <div class="panel p9"><div class="line row-gap"><span class="adj">X</span><span class="d-ruby"><span class="d-rb">B</span><span class="d-rt rt-red">AAAA</span></span><span class="adj">Y</span></div><div class="line ro-none"><span class="adj">X</span><span class="d-ruby"><span class="d-rb">B</span><span class="d-rt rt-blue">AAAA</span></span><span class="adj">Y</span></div></div>
  <div class="panel p10"><div class="line lh60 band"><span class="adj">X</span><span class="d-ruby"><span class="d-rb">BB</span><span class="d-rt rt-red">AA</span></span><span class="adj">Y</span></div></div>
  <div class="panel p11"><div class="d-block-ruby row-gap"><span class="d-rb">BB</span><span class="d-rt rt-red">AA</span></div><div class="d-block-ruby rp-under"><span class="d-rb">BB</span><span class="d-rt rt-blue">AA</span></div></div>
  <div class="panel p12 p12-row"><div class="vcol wm-vrl"><span class="d-ruby"><span class="d-rb">B</span><span class="d-rt rt-red">A</span></span></div><div class="vcol wm-vrl rp-under"><span class="d-ruby"><span class="d-rb">B</span><span class="d-rt rt-blue">A</span></span></div><div class="line"><span class="[display:ruby] [ruby-position:under] [ruby-align:center] [ruby-overhang:none]"><span class="[display:ruby-base] rb-col">BB</span><span class="[display:ruby-text] rt-green">AA</span></span></div></div>
</div>
</body>
</html>
HTML

# 3. Render Chrome 159 headless DPR 2 reference (short TMPDIR avoids Unix socket path limit)
CHROME_TMP="$HOME/.cache/lakeport/tasks/m9d-t"
mkdir -p "$CHROME_TMP"
TMPDIR="$CHROME_TMP" "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --force-device-scale-factor=2 --window-size=640,480 --hide-scrollbars --virtual-time-budget=1000 \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"
rm -rf "$CHROME_TMP"

# 4. Build & run Lakeport Linux Cairo oracle (ASan + UBSan)
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -Wall -Wextra -Werror -Wno-unused-function \
  -I"$L" -I"$L/tests" -I"$N" -I"$ROOT/packages/lakeport-web/host" \
  $(pkg-config --cflags gtk4 pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0 harfbuzz) \
  "$L/tests/css_m9d_ruby_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$L/text_pango_native.c" "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  -o "$TASK/build/m9d_cairo_oracle" \
  $(pkg-config --libs gtk4 pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0 harfbuzz) -lm

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m9d_cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$TASK/fonts" "$TASK/cairo.png"

# 5. Compare Chrome 159 vs Linux Cairo across all 12 panels + write 4x diff map
python3 - "$TASK/chrome.png" "$TASK/cairo.png" "$TASK/diff_cairo.png" <<'PY'
import sys
from PIL import Image, ImageChops

c_im = Image.open(sys.argv[1]).convert("RGB")
l_im = Image.open(sys.argv[2]).convert("RGB")
assert c_im.size == l_im.size == (1280, 960), f"size mismatch: {c_im.size} vs {l_im.size}"

diff = ImageChops.difference(c_im, l_im)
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
    ("P1-inline-over",     (16, 12)),
    ("P2-inline-under",    (224, 12)),
    ("P3-wider-rt",        (432, 12)),
    ("P4-align-start",     (16, 130)),
    ("P5-align-center",    (224, 130)),
    ("P6-align-between",   (432, 130)),
    ("P7-align-around",    (16, 248)),
    ("P8-multi-pair",      (224, 248)),
    ("P9-overhang",        (432, 248)),
    ("P10-half-leading",   (16, 366)),
    ("P11-block-ruby",     (224, 366)),
    ("P12-vrl-tw4",        (432, 366)),
]
worst = 0.0
for name, (x, y) in panels:
    box = (x * 2, y * 2, (x + 192) * 2, (y + 106) * 2)
    m = region_mae(c_im, l_im, box)
    worst = max(worst, m)
    print(f"  {name:18s}: MAE = {m:.4f}")
print(f"WORST_PANEL_MAE = {worst:.4f}")
PY
