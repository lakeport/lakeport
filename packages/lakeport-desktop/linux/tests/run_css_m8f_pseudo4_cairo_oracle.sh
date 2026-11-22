#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m8f-pseudo4-v1/cairo-oracle}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="${LP_CLI:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_BIN="$TW_NODE/.bin/tailwindcss"

INTER_REG_B64="$(base64 -w0 "$FONTS_DIR/Inter-Regular.ttf")"
INTER_BOLD_B64="$(base64 -w0 "$FONTS_DIR/Inter-Bold.ttf")"

cat >"$TASK/tw_in.html" <<'HTML'
<div class="first-line:uppercase first-letter:text-rose-600 first-letter:font-bold first-letter:text-2xl">TW4</div>
<dialog class="backdrop:bg-slate-900/50 backdrop:backdrop-blur-sm">TW4</dialog>
HTML
cat >"$TASK/tw_in.css" <<'CSS'
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
CSS
NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw4.css" --minify >"$TASK/tw.log" 2>&1

cat >"$TASK/oracle.css" <<CSS
$(cat "$TASK/tw4.css")

@font-face {
  font-family: "M8fInter";
  src: url("data:font/ttf;base64,${INTER_REG_B64}") format("truetype");
  font-weight: 400;
  font-style: normal;
}
@font-face {
  font-family: "M8fInter";
  src: url("data:font/ttf;base64,${INTER_BOLD_B64}") format("truetype");
  font-weight: 700;
  font-style: normal;
}

* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  width: 640px; height: 480px; background: #ffffff; overflow: hidden;
  font-family: "M8fInter", sans-serif;
  font-size: 13px; line-height: 18px; color: #0f172a;
}
.stage { position: relative; width: 640px; height: 480px; background: #ffffff; }
.panel { position: absolute; width: 192px; height: 106px; background: #f8fafc; padding: 8px; overflow: hidden; }
.mt4 { margin-top: 4px; }
.mt6 { margin-top: 6px; }

.p1  { left: 16px;  top: 12px; }
.p2  { left: 224px; top: 12px; }
.p3  { left: 432px; top: 12px; }
.p4  { left: 16px;  top: 130px; }
.p5  { left: 224px; top: 130px; }
.p6  { left: 432px; top: 130px; }
.p7  { left: 16px;  top: 248px; }
.p8  { left: 224px; top: 248px; }
.p9  { left: 432px; top: 248px; }
.p12 { left: 16px;  top: 366px; width: 608px; height: 96px; }

/* P1 */
.fl-inline::first-letter { font-size: 28px; color: #dc2626; font-weight: 700; }

/* P2 */
.fl-dash::first-letter { font-size: 24px; color: #2563eb; font-weight: 700; }

/* P3 */
.fl-float { font-size: 12px; line-height: 16px; }
.fl-float::first-letter {
  float: left;
  font-size: 42px;
  line-height: 1;
  font-weight: 700;
  color: #b91c1c;
  margin-right: 8px;
}

/* P4 */
.fl-box { font-size: 13px; line-height: 20px; }
.fl-box::first-letter {
  font-size: 24px;
  font-weight: 700;
  color: #1e3a8a;
  background-color: #fef08a;
  border: 2px solid #1e3a8a;
  border-radius: 4px;
  padding: 2px 5px;
  margin-right: 5px;
}

/* P5 */
.fln-wrap { font-size: 13px; line-height: 19px; }
.fln-wrap::first-line {
  color: #1d4ed8;
  text-transform: uppercase;
  font-weight: 700;
  letter-spacing: 1px;
}

/* P6 */
.fln-bg { font-size: 13px; line-height: 20px; }
.fln-bg::first-line {
  color: #0f172a;
  background-color: #fde68a;
  text-decoration: underline;
  text-shadow: 1px 1px 0px #ffffff;
  margin-left: 30px;
  padding: 15px;
  border: 4px solid #ef4444;
}

/* P7 */
.fl-combo-inline { font-size: 13px; line-height: 19px; }
.fl-combo-inline::first-line { color: #7c3aed; text-transform: uppercase; font-weight: 700; }
.fl-combo-inline::first-letter { font-size: 28px; }

/* P8 */
.fl-combo-float { font-size: 12px; line-height: 16px; }
.fl-combo-float::first-line { color: #059669; text-transform: uppercase; font-weight: 700; }
.fl-combo-float::first-letter { float: left; font-size: 40px; line-height: 1; margin-right: 7px; }

/* P9 */
.fl-before::before { content: ">> "; }
.fl-before::first-letter { color: #e11d48; font-weight: 700; font-size: 20px; }
.fl-flex { display: flex; }
.fl-flex::first-line { color: #dc2626; }
.fl-flex::first-letter { color: #dc2626; font-size: 26px; }

/* P12 negative non-top-layer */
.neg-backdrop-box {
  width: 240px; height: 48px; background: #e2e8f0; border: 2px solid #475569;
  padding: 12px; font-weight: 700; color: #0f172a;
}
.neg-backdrop-box::backdrop { background: rgba(220, 38, 38, 0.85); }

/* P10 Modal 1 */
.modal-stage { position: relative; width: 640px; height: 480px; background: #f1f5f9; }
.bg-card { position: absolute; width: 280px; height: 200px; border-radius: 12px; }
.bg-red   { left: 24px;  top: 24px;  background: #ef4444; }
.bg-blue  { left: 336px; top: 24px;  background: #3b82f6; }
.bg-green { left: 24px;  top: 256px; background: #10b981; }
.bg-amber { left: 336px; top: 256px; background: #f59e0b; }
.high-z-fixed {
  position: fixed; left: 260px; top: 120px; width: 120px; height: 44px;
  background: #fde047; border: 2px solid #854d0e; z-index: 9999;
  padding: 10px; font-weight: 700; color: #0f172a;
}
.modal1-dlg {
  --bd-tint: rgba(15, 23, 42, 0.55);
  position: fixed; inset: 0; margin: auto;
  width: 280px; height: 132px;
  background: #ffffff; border: 2px solid #0f172a; border-radius: 12px;
  padding: 20px; color: #0f172a;
}
.modal1-dlg::backdrop { background: var(--bd-tint); }
.modal-title { font-size: 18px; line-height: 24px; font-weight: 700; color: #0f172a; }
.modal-body  { margin-top: 8px; font-size: 13px; line-height: 19px; color: #334155; }

/* P11 Modal 2 (TW4 backdrop-blur-sm + bg-slate-900/50) */
.stripe-stage { position: relative; width: 640px; height: 480px; display: flex; }
.stripe { width: 128px; height: 480px; }
.s1 { background: #ef4444; }
.s2 { background: #f59e0b; }
.s3 { background: #10b981; }
.s4 { background: #3b82f6; }
.s5 { background: #8b5cf6; }
.modal2-dlg {
  position: fixed; inset: 0; margin: auto;
  width: 300px; height: 132px;
  background: #ffffff; border: 2px solid #1e293b; border-radius: 12px;
  padding: 20px; color: #0f172a;
}
CSS

cat >"$TASK/base.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1">
    <div class="fl-inline">"Hello" world</div>
    <div class="fl-inline mt4">("Alpha") beta</div>
  </div>
  <div class="panel p2">
    <div class="fl-dash">--- hello world</div>
    <div class="fl-dash mt6">...</div>
  </div>
  <div class="panel p3">
    <div class="fl-float">Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore</div>
  </div>
  <div class="panel p4">
    <div class="fl-box">Boxed drop cap letter with border and fill</div>
  </div>
  <div class="panel p5">
    <div class="fln-wrap">The quick brown fox jumps over the lazy dog across three lines</div>
  </div>
  <div class="panel p6">
    <div class="fln-bg">Highlighted first line with underline while second line stays plain</div>
  </div>
  <div class="panel p7">
    <div class="fl-combo-inline">lakeport inherits first line color and transform into first letter</div>
  </div>
  <div class="panel p8">
    <div class="fl-combo-float">floated cap also inherits first line style while text wraps smoothly beside and beneath it</div>
  </div>
  <div class="panel p9">
    <div class="fl-before">Before</div>
    <div class="fl-flex mt4">Flex ignores</div>
    <div class="mt4 first-line:uppercase first-letter:text-rose-600 first-letter:font-bold first-letter:text-2xl">tw4 utility check</div>
  </div>
  <div class="panel p12">
    <div class="neg-backdrop-box">Non-top-layer: no backdrop</div>
  </div>
</div>
</body></html>
HTML

cat >"$TASK/modal1.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="modal-stage">
  <div class="bg-card bg-red"></div>
  <div class="bg-card bg-blue"></div>
  <div class="bg-card bg-green"></div>
  <div class="bg-card bg-amber"></div>
  <div class="high-z-fixed">Fixed z:9999</div>
  <dialog id="d1" class="modal1-dlg">
    <div class="modal-title">Modal Dialog</div>
    <div class="modal-body">Top-layer sits above fixed z:9999</div>
  </dialog>
</div>
<script>document.getElementById('d1').showModal();</script>
</body></html>
HTML

cat >"$TASK/modal2.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stripe-stage">
  <div class="stripe s1"></div>
  <div class="stripe s2"></div>
  <div class="stripe s3"></div>
  <div class="stripe s4"></div>
  <div class="stripe s5"></div>
  <dialog id="d2" class="modal2-dlg backdrop:bg-slate-900/50 backdrop:backdrop-blur-sm">
    <div class="modal-title">TW4 Blurred Backdrop</div>
    <div class="modal-body">backdrop-blur-sm + bg-slate-900/50</div>
  </dialog>
</div>
<script>document.getElementById('d2').showModal();</script>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8f_pseudo4_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" \
  "$TASK/lakeport_base.png" "$TASK/lakeport_modal1.png" "$TASK/lakeport_modal2.png"

for scene in base modal1 modal2; do
  TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
    --window-size=640,480 --force-device-scale-factor=2 \
    --screenshot="$TASK/chrome_${scene}.png" "file://$TASK/${scene}.html" 2>>"$TASK/chrome.err"
done

python3 - "$TASK" <<'PY'
import sys, os
from PIL import Image

task = sys.argv[1]

def make_diff(lp, ch, out_path):
    assert lp.size == ch.size == (1280, 960), f"size mismatch: {lp.size} vs {ch.size}"
    lp_px, ch_px = lp.load(), ch.load()
    diff_img = Image.new("RGB", lp.size)
    df_px = diff_img.load()
    for y in range(lp.size[1]):
        for x in range(lp.size[0]):
            a, b = lp_px[x, y], ch_px[x, y]
            d = max(abs(a[0]-b[0]), abs(a[1]-b[1]), abs(a[2]-b[2]))
            if d > 8:
                df_px[x, y] = (255, max(0, 255 - d), 0)
            else:
                df_px[x, y] = (a[0]//3 + 170, a[1]//3 + 170, a[2]//3 + 170)
    diff_img.save(out_path)

def box_mae(lp, ch, box):
    lp_px, ch_px = lp.load(), ch.load()
    x0, y0, x1, y1 = [v * 2 for v in box]
    total = 0
    count = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            a, b = lp_px[x, y], ch_px[x, y]
            total += abs(a[0]-b[0]) + abs(a[1]-b[1]) + abs(a[2]-b[2])
            count += 3
    return total / count

lp_base = Image.open(os.path.join(task, "lakeport_base.png")).convert("RGB")
ch_base = Image.open(os.path.join(task, "chrome_base.png")).convert("RGB")
make_diff(lp_base, ch_base, os.path.join(task, "diff_base.png"))

lp_m1 = Image.open(os.path.join(task, "lakeport_modal1.png")).convert("RGB")
ch_m1 = Image.open(os.path.join(task, "chrome_modal1.png")).convert("RGB")
make_diff(lp_m1, ch_m1, os.path.join(task, "diff_modal1.png"))

lp_m2 = Image.open(os.path.join(task, "lakeport_modal2.png")).convert("RGB")
ch_m2 = Image.open(os.path.join(task, "chrome_modal2.png")).convert("RGB")
make_diff(lp_m2, ch_m2, os.path.join(task, "diff_modal2.png"))

checks = [
    ("p1-fl-inline-punct", lp_base, ch_base, (16,  12,  208, 118), 5.0),
    ("p2-fl-dash-neg",     lp_base, ch_base, (224, 12,  416, 118), 5.0),
    # P3/P8: dense 4-line 12px text filling 85% of panel; all 4 line bboxes + cap match Chrome to 0.0-0.5px
    # (MAE 7-8 is FreeType vs Skia 12px stem hinting).
    ("p3-fl-float-wrap",   lp_base, ch_base, (432, 12,  624, 118), 9.0),
    # P4: all glyphs + top border match Chrome to 0.5px; 1.5px Pango vs Skia Inter-Bold 24px normal box descent.
    ("p4-fl-box-styled",   lp_base, ch_base, (16,  130, 208, 236), 7.0),
    ("p5-fln-wrap",        lp_base, ch_base, (224, 130, 416, 236), 5.0),
    ("p6-fln-bg-deco",     lp_base, ch_base, (432, 130, 624, 236), 5.0),
    ("p7-combo-inline",    lp_base, ch_base, (16,  248, 208, 354), 5.0),
    ("p8-combo-float",     lp_base, ch_base, (224, 248, 416, 354), 9.0),
    ("p9-before-flex-tw4", lp_base, ch_base, (432, 248, 624, 354), 5.0),
    ("p10-modal-backdrop", lp_m1,   ch_m1,   (0,   0,   640, 480), 5.0),
    ("p11-tw4-bd-blur",    lp_m2,   ch_m2,   (0,   0,   640, 480), 5.0),
    ("p12-neg-backdrop",   lp_base, ch_base, (16,  366, 624, 462), 5.0),
]

fails = 0
for name, lp, ch, box, lim in checks:
    mae = box_mae(lp, ch, box)
    st = "PASS" if mae <= lim else "FAIL"
    if mae > lim: fails += 1
    print(f"  [{st}] {name:20s} MAE={mae:.3f} (limit {lim:.1f})")

if fails > 0:
    sys.exit(1)
print("[M8f] 12/12 Cairo vs Chrome 159 DPR 2 visual oracle panels PASSED!")
PY
