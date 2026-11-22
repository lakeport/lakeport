#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m8d-font-face-v1/cairo-oracle}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="${LP_CLI:-/home/ubuntu/.cache/lakeport/tasks/css-m8d-font-face-v1/cli-src/bin/lakeport}"
if [ ! -x "$CLI" ]; then
    CLI="$ROOT/packages/lakeport-cli/bin/lakeport"
fi
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"

AHEM_B64="$(base64 -w0 "$FONTS_DIR/Ahem.ttf")"
INTER_REG_B64="$(base64 -w0 "$FONTS_DIR/Inter-Regular.ttf")"
INTER_BOLD_B64="$(base64 -w0 "$FONTS_DIR/Inter-Bold.ttf")"
cp "$FONTS_DIR/Ahem.ttf" "$TASK/rel_ahem.ttf"

cat >"$TASK/oracle.css" <<CSS
@font-face {
  font-family: "M8dInter";
  src: url("data:font/ttf;base64,${INTER_REG_B64}") format("truetype");
  font-weight: 400;
  font-style: normal;
}
@font-face {
  font-family: "M8dInter";
  src: url("data:font/ttf;base64,${INTER_BOLD_B64}") format("truetype");
  font-weight: 700;
  font-style: normal;
}
@font-face {
  font-family: "M8dAhem";
  src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
  font-display: swap;
}
@font-face {
  font-family: "M8dFileAhem";
  src: url("rel_ahem.ttf") format("truetype");
}
@font-face {
  font-family: "M8dWtSelect";
  src: url("data:font/ttf;base64,${INTER_REG_B64}") format("truetype");
  font-weight: 300;
}
@font-face {
  font-family: "M8dWtSelect";
  src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
  font-weight: 700;
}
@font-face {
  font-family: "M8dStyleFam";
  src: url("data:font/ttf;base64,${INTER_REG_B64}") format("truetype");
  font-style: normal;
}
@font-face {
  font-family: "M8dStyleFam";
  src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
  font-style: italic;
}
@font-face {
  font-family: "M8dDigits";
  src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
  unicode-range: U+0030-0039;
}
@font-face {
  font-family: "M8dAdj150";
  src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
  size-adjust: 150%;
}
@font-face {
  font-family: "M8dMetrics";
  src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
  ascent-override: 120%;
  descent-override: 30%;
  line-gap-override: 10%;
}
@font-face {
  font-family: "M8dSrcFb";
  src: local("NonExistentLakeportFontXYZ"),
       url("data:font/woff2;base64,d09GMg==") format("woff2"),
       url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
}
@media (min-width: 500px) {
  @supports (display: grid) {
    @font-face {
      font-family: "M8dMediaOn";
      src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
    }
  }
}
@media (max-width: 300px) {
  @font-face {
    font-family: "M8dMediaOff";
    src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
  }
}
@font-face {
  font-family: "M8dTie";
  src: url("data:font/ttf;base64,${INTER_REG_B64}") format("truetype");
  font-weight: 400;
}
@font-face {
  font-family: "M8dTie";
  src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
  font-weight: 400;
}

* { box-sizing: border-box; margin: 0; padding: 0; }
:root { --font-brand: "M8dAhem", "M8dInter", sans-serif; }
html, body {
  width: 640px; height: 480px; background: #ffffff; overflow: hidden;
  font-family: "M8dInter", sans-serif;
  font-size: 16px; line-height: 24px; color: #0f172a;
}
.stage { position: relative; width: 640px; height: 480px; background: #ffffff; }
.panel { position: absolute; width: 190px; height: 100px; background: #f8fafc; padding: 10px; overflow: hidden; }
.row   { display: block; margin-bottom: 6px; }

.p1  { left: 20px;  top: 16px; }
.p2  { left: 225px; top: 16px; }
.p3  { left: 430px; top: 16px; }
.p4  { left: 20px;  top: 132px; }
.p5  { left: 225px; top: 132px; }
.p6  { left: 430px; top: 132px; }
.p7  { left: 20px;  top: 248px; }
.p8  { left: 225px; top: 248px; }
.p9  { left: 430px; top: 248px; }
.p10 { left: 20px;  top: 364px; }
.p11 { left: 225px; top: 364px; }
.p12 { left: 430px; top: 364px; }

.f-inter    { font-family: "M8dInter", sans-serif; font-size: 15px; line-height: 22px; color: #334155; }
.f-ahem     { font-family: "M8dAhem", sans-serif; font-size: 18px; line-height: 24px; color: #0f172a; }
.f-file     { font-family: "M8dFileAhem", sans-serif; font-size: 18px; line-height: 24px; color: #2563eb; }
.w400       { font-weight: 400; }
.w600       { font-weight: 600; }
.w700       { font-weight: 700; }
.f-wtsel    { font-family: "M8dWtSelect", sans-serif; font-size: 16px; line-height: 24px; color: #7c3aed; }
.f-style    { font-family: "M8dStyleFam", sans-serif; font-size: 16px; line-height: 24px; color: #0d9488; }
.st-norm    { font-style: normal; }
.st-ital    { font-style: italic; }
.f-ur       { font-family: "M8dDigits", "M8dInter", sans-serif; font-size: 16px; line-height: 24px; color: #dc2626; }
.f-ahem-16  { font-family: "M8dAhem", sans-serif; font-size: 16px; line-height: 24px; color: #64748b; }
.f-adj150   { font-family: "M8dAdj150", sans-serif; font-size: 16px; line-height: 28px; color: #ea580c; }
.metric-box { display: block; background: #dbeafe; border: 2px solid #2563eb; }
.f-metric   { font-family: "M8dMetrics", sans-serif; font-size: 20px; line-height: normal; color: #1d4ed8; }
.f-srcfb    { font-family: "M8dSrcFb", sans-serif; font-size: 18px; line-height: 24px; color: #059669; }
.f-media-on { font-family: "M8dMediaOn", "M8dInter", sans-serif; font-size: 18px; line-height: 24px; color: #16a34a; }
.f-media-off { font-family: "M8dMediaOff", "M8dInter", sans-serif; font-size: 15px; line-height: 22px; color: #475569; }
.f-tie      { font-family: "M8dTie", sans-serif; font-size: 18px; line-height: 24px; color: #be123c; }
.f-twbrand  { font-family: var(--font-brand); font-size: 18px; line-height: 24px; color: #4f46e5; }
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1">
    <div class="row f-ahem">ABCD</div>
    <div class="row f-inter">Data Alias</div>
  </div>
  <div class="panel p2">
    <div class="row f-file">EFGH</div>
    <div class="row f-inter">File URL</div>
  </div>
  <div class="panel p3">
    <div class="row f-inter w400">Regular 400</div>
    <div class="row f-inter w700">Bold 700</div>
  </div>
  <div class="panel p4">
    <div class="row f-wtsel w400">w400-&gt;300</div>
    <div class="row f-wtsel w600">ABCD</div>
  </div>
  <div class="panel p5">
    <div class="row f-style st-norm">Normal</div>
    <div class="row f-style st-ital">ABCD</div>
  </div>
  <div class="panel p6">
    <div class="row f-ur">12 ab 34</div>
    <div class="row f-ur">09 xyz</div>
  </div>
  <div class="panel p7">
    <div class="row f-ahem-16">ABC</div>
    <div class="row f-adj150">ABC</div>
  </div>
  <div class="panel p8">
    <div class="metric-box f-metric">AB</div>
  </div>
  <div class="panel p9">
    <div class="row f-srcfb">WXYZ</div>
    <div class="row f-inter">SrcFallback</div>
  </div>
  <div class="panel p10">
    <div class="row f-media-on">ABCD</div>
    <div class="row f-media-off">MediaOff</div>
  </div>
  <div class="panel p11">
    <div class="row f-tie">ABCD</div>
    <div class="row f-inter">LastWins</div>
  </div>
  <div class="panel p12">
    <div class="row f-twbrand">ABCD</div>
    <div class="row f-inter">TW4 Theme</div>
  </div>
</div>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8d_font_face_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"

python3 - "$TASK/lakeport.png" "$TASK/chrome.png" "$TASK/diff.png" <<'PY'
import sys
from PIL import Image

lp = Image.open(sys.argv[1]).convert("RGB")
ch = Image.open(sys.argv[2]).convert("RGB")
assert lp.size == ch.size == (1280, 960), f"size mismatch: {lp.size} vs {ch.size}"
lp_px = lp.load()
ch_px = ch.load()

diff_img = Image.new("RGB", lp.size)
df_px = diff_img.load()
for y in range(lp.size[1]):
    for x in range(lp.size[0]):
        a = lp_px[x, y]
        b = ch_px[x, y]
        d = max(abs(a[0]-b[0]), abs(a[1]-b[1]), abs(a[2]-b[2]))
        if d > 8:
            df_px[x, y] = (255, max(0, 255 - d), 0)
        else:
            df_px[x, y] = (a[0]//3 + 170, a[1]//3 + 170, a[2]//3 + 170)
diff_img.save(sys.argv[3])

panels = [
    ("p1-data-alias",   (20,  16,  210, 116), 5.0),
    ("p2-file-url",     (225, 16,  415, 116), 5.0),
    ("p3-inter-wt",     (430, 16,  620, 116), 5.0),
    ("p4-wt-match",     (20,  132, 210, 232), 5.0),
    ("p5-style-match",  (225, 132, 415, 232), 5.0),
    ("p6-unicode-rng",  (430, 132, 620, 232), 5.0),
    ("p7-size-adjust",  (20,  248, 210, 348), 5.0),
    ("p8-metric-ovr",   (225, 248, 415, 348), 5.0),
    ("p9-src-fallback", (430, 248, 620, 348), 5.0),
    ("p10-media-supp",  (20,  364, 210, 464), 5.0),
    ("p11-last-wins",   (225, 364, 415, 464), 5.0),
    ("p12-tw4-theme",   (430, 364, 620, 464), 5.0),
]

fails = 0
for name, (x0, y0, x1, y1), max_mae in panels:
    sx0, sy0, sx1, sy1 = x0 * 2, y0 * 2, x1 * 2, y1 * 2
    total = 0
    count = 0
    for y in range(sy0, sy1):
        for x in range(sx0, sx1):
            a = lp_px[x, y]
            b = ch_px[x, y]
            total += abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2])
            count += 3
    mae = total / count
    status = "PASS" if mae <= max_mae else "FAIL"
    if mae > max_mae:
        fails += 1
    print(f"  [{status}] {name:16s} MAE={mae:.3f} (limit {max_mae:.1f})")

if fails > 0:
    sys.exit(1)
print("[M8d] 12/12 Cairo vs Chrome 159 DPR 2 visual oracle panels PASSED!")
PY
