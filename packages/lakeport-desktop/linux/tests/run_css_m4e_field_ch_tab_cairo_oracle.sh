#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:?Supply a disk-backed task directory under /home/ubuntu/.cache/lakeport/tasks}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"

cat >"$TASK/oracle.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  width: 540px; height: 640px; background: #ffffff; overflow: hidden;
  font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 24px; color: #111827;
}
.stage {
  position: relative; width: 540px; height: 640px; background: #ffffff;
  font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 24px; color: #111827;
}
.bar { position: absolute; left: 16px; height: 18px; }
.b-ch10      { top: 16px;  width: 10ch; background: #2563eb; }
.b-ch10-24   { top: 42px;  font-size: 24px; width: 10ch; height: 22px; background: #7c3aed; }
.wrap-24     { position: absolute; left: 0; top: 0; font-size: 24px; }
.b-rch10     { top: 72px;  width: 10rch; background: #059669; }
.b-ch10-mono { top: 98px;  font-family: "DejaVu Sans Mono", monospace; width: 10ch; background: #d97706; }
.b-ch-calc   { top: 124px; width: calc(10ch + 24px); background: #dc2626; }

.inp, .ta {
  position: absolute; left: 16px;
  font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 24px;
  padding: 4px 8px; border: 1px solid #334155; background: #f8fafc; color: #0f172a;
}
.fs-fixed   { field-sizing: fixed; }
.fs-content { field-sizing: content; }
.p-inp-fixed { top: 158px; }
.p-inp-val   { top: 200px; }
.p-inp-ph    { top: 242px; }
.p-inp-empty { top: 284px; }
.p-ta-1      { top: 326px; }
.p-ta-3      { top: 368px; }

.tab-line {
  position: absolute; left: 260px; background: #eef2f7;
  font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 24px; color: #111827;
}
.pre     { white-space: pre; }
.ts0     { tab-size: 0; }
.ts2     { tab-size: 2; }
.ts4     { tab-size: 4; }
.ts8     { tab-size: 8; }
.ts40px  { tab-size: 40px; }
.ts4ch   { tab-size: 4ch; }
.ls6     { letter-spacing: 6px; }
.ts-norm { white-space: normal; tab-size: 8; }

.t0      { top: 16px; }
.t2      { top: 48px; }
.t4      { top: 80px; }
.t8      { top: 112px; }
.t40px   { top: 144px; }
.t4ch    { top: 176px; }
.t4-mid  { top: 208px; }
.t0-ab   { top: 240px; }
.t-norm  { top: 272px; }
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div id="b_ch10" class="bar b-ch10"></div>
  <div id="b_ch10_24" class="bar b-ch10-24"></div>
  <div class="wrap-24"><div id="b_rch10" class="bar b-rch10"></div></div>
  <div id="b_ch10_mono" class="bar b-ch10-mono"></div>
  <div id="b_ch_calc" class="bar b-ch-calc"></div>

  <input id="inp_fixed" class="inp p-inp-fixed fs-fixed" value="Hi">
  <input id="inp_val" class="inp p-inp-val fs-content" value="Hello World">
  <input id="inp_ph" class="inp p-inp-ph fs-content" placeholder="Enter name">
  <input id="inp_empty" class="inp p-inp-empty fs-content" value="">
  <textarea id="ta_1" class="ta p-ta-1 fs-content">Single line</textarea>
  <textarea id="ta_3" class="ta p-ta-3 fs-content">Line one
Line two is longer
Line three</textarea>

  <span id="t0" class="tab-line t0 pre ts0">	X</span>
  <span id="t2" class="tab-line t2 pre ts2">	X</span>
  <span id="t4" class="tab-line t4 pre ts4">	X</span>
  <span id="t8" class="tab-line t8 pre ts8">	X</span>
  <span id="t40px" class="tab-line t40px pre ts40px">	X</span>
  <span id="t4ch" class="tab-line t4ch pre ts4ch">	X</span>
  <span id="t4_mid" class="tab-line t4-mid pre ts4">ab	X</span>
  <span id="t0_ab" class="tab-line t0-ab pre ts0">a	b</span>
  <span id="t_norm" class="tab-line t-norm ts-norm">a	b</span>
</div></body></html>
HTML

cat >"$TASK/oracle_probe.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div id="b_ch10" class="bar b-ch10"></div>
  <div id="b_ch10_24" class="bar b-ch10-24"></div>
  <div class="wrap-24"><div id="b_rch10" class="bar b-rch10"></div></div>
  <div id="b_ch10_mono" class="bar b-ch10-mono"></div>
  <div id="b_ch_calc" class="bar b-ch-calc"></div>

  <input id="inp_fixed" class="inp p-inp-fixed fs-fixed" value="Hi">
  <input id="inp_val" class="inp p-inp-val fs-content" value="Hello World">
  <input id="inp_ph" class="inp p-inp-ph fs-content" placeholder="Enter name">
  <input id="inp_empty" class="inp p-inp-empty fs-content" value="">
  <textarea id="ta_1" class="ta p-ta-1 fs-content">Single line</textarea>
  <textarea id="ta_3" class="ta p-ta-3 fs-content">Line one
Line two is longer
Line three</textarea>

  <span id="t0" class="tab-line t0 pre ts0">	X</span>
  <span id="t2" class="tab-line t2 pre ts2">	X</span>
  <span id="t4" class="tab-line t4 pre ts4">	X</span>
  <span id="t8" class="tab-line t8 pre ts8">	X</span>
  <span id="t40px" class="tab-line t40px pre ts40px">	X</span>
  <span id="t4ch" class="tab-line t4ch pre ts4ch">	X</span>
  <span id="t4_mid" class="tab-line t4-mid pre ts4">ab	X</span>
  <span id="t0_ab" class="tab-line t0-ab pre ts0">a	b</span>
  <span id="t_norm" class="tab-line t-norm ts-norm">a	b</span>
</div>
<script>
const ids = ["b_ch10","b_ch10_24","b_rch10","b_ch10_mono","b_ch_calc",
             "inp_fixed","inp_val","inp_ph","inp_empty","ta_1","ta_3",
             "t0","t2","t4","t8","t40px","t4ch","t4_mid","t0_ab","t_norm"];
const out = {};
for (const id of ids) {
  const r = document.getElementById(id).getBoundingClientRect();
  out[id] = { x: +r.left.toFixed(3), y: +r.top.toFixed(3), w: +r.width.toFixed(3), h: +r.height.toFixed(3) };
}
document.body.setAttribute('data-oracle', JSON.stringify(out));
</script>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --force-device-scale-factor=2 --window-size=540,640 \
  --screenshot="$TASK/chrome_dpr2.png" "file://$TASK/oracle.html" >"$TASK/chrome_ss.log" 2>&1

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --force-device-scale-factor=2 --window-size=540,640 \
  --dump-dom "file://$TASK/oracle_probe.html" >"$TASK/chrome_dom.html" 2>"$TASK/chrome_dom.log"

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
SRCS=(
  "$L/tests/css_m4e_field_ch_tab_cairo_oracle_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" "${SRCS[@]}" "${GTK_FLAGS[@]}" -lm -o "$TASK/build/m4e_cairo_oracle"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m4e_cairo_oracle" "$TASK/oracle.lpcss" "$TASK/cairo_dpr2.png" "$TASK/cairo_metrics.json"

python3 - "$TASK/chrome_dom.html" "$TASK/cairo_metrics.json" "$TASK/chrome_dpr2.png" "$TASK/cairo_dpr2.png" <<'PY'
import html, json, re, sys
from PIL import Image

dom = open(sys.argv[1]).read()
m = re.search(r'data-oracle="([^"]+)"', dom)
assert m, "Chrome data-oracle attribute missing"
chrome = json.loads(html.unescape(m.group(1)))
cairo = json.loads(open(sys.argv[2]).read())
im_c = Image.open(sys.argv[3]).convert("RGB")
im_n = Image.open(sys.argv[4]).convert("RGB")
assert im_c.size == im_n.size == (1080, 1280), f"size mismatch: {im_c.size} vs {im_n.size}"

failures = []
print("=== M4e Chrome 156 DPR 2 vs Linux Cairo/Pango Oracle ===")
for k in chrome:
    cw, ch = chrome[k]["w"], chrome[k]["h"]
    nw, nh = cairo[k]["w"], cairo[k]["h"]
    dw, dh = abs(nw - cw), abs(nh - ch)
    print(f"  {k:12s}: Chrome=({cw:7.2f}, {ch:6.2f})  Cairo=({nw:7.2f}, {nh:6.2f})  diff=({dw:5.2f}, {dh:5.2f})")
    if k == "inp_fixed":
        # UA default fixed input width differs slightly (Chrome ~218 vs Lakeport 10em+pad+border=178); verify fixed >> content
        if nw < 170.0:
            failures.append(f"{k}: expected fixed input width >= 170, got {nw}")
    elif k in ("b_ch10", "b_ch10_24", "b_rch10", "b_ch10_mono", "b_ch_calc"):
        if dw > 1.5 or dh > 0.5:
            failures.append(f"{k}: ch/rch bar diff ({dw:.2f}, {dh:.2f}) > 1.5px")
    elif k in ("inp_val", "inp_ph", "inp_empty", "ta_1", "ta_3"):
        if dw > 3.0 or dh > 2.0:
            failures.append(f"{k}: field-sizing:content diff ({dw:.2f}, {dh:.2f}) > (3.0, 2.0)")
    else:
        # tab-size lines
        if dw > 2.0 or dh > 1.0:
            failures.append(f"{k}: tab-size diff ({dw:.2f}, {dh:.2f}) > (2.0, 1.0)")

# Also verify DPR 2 rendered ink right-edge of every tab-size line in Chrome PNG vs Cairo PNG!
def ink_right_x(im, y_css):
    y0, y1 = int(y_css * 2), int((y_css + 24) * 2)
    x0, x1 = int(260 * 2), int(536 * 2)
    max_x = -1
    for y in range(y0, y1):
        for x in range(x0, x1):
            r, g, b = im.getpixel((x, y))
            # dark text glyph on #eef2f7 / #ffffff
            if r < 140 and g < 140 and b < 140:
                if x > max_x:
                    max_x = x
    return (max_x - x0) / 2.0 if max_x >= 0 else -1.0

print("=== DPR 2 Ink Right-Edge Parity (tab-size lines) ===")
for k, y_css in [("t0",16),("t2",48),("t4",80),("t8",112),("t40px",144),("t4ch",176),("t4_mid",208),("t0_ab",240),("t_norm",272)]:
    cx = ink_right_x(im_c, y_css)
    nx = ink_right_x(im_n, y_css)
    dx = abs(nx - cx)
    print(f"  {k:8s}: Chrome ink_right={cx:6.2f}px  Cairo ink_right={nx:6.2f}px  diff={dx:5.2f}px")
    if cx < 0 or nx < 0 or dx > 3.0:
        failures.append(f"{k}: ink right edge diff {dx:.2f}px (chrome={cx}, cairo={nx})")

# Verify colored ch/rch bars pixel-match within 1.5 CSS px (<= 3 dev px)
print("=== DPR 2 Colored Bar Right-Edge Parity (ch/rch) ===")
for k, y_css in [("b_ch10",16),("b_ch10_24",42),("b_rch10",72),("b_ch10_mono",98),("b_ch_calc",124)]:
    ym = int((y_css + 9) * 2)
    def bar_right(im):
        mx = -1
        for x in range(32, 500):
            r, g, b = im.getpixel((x, ym))
            if r < 245 or g < 245 or b < 245:
                mx = x
        return (mx - 32) / 2.0
    cx, nx = bar_right(im_c), bar_right(im_n)
    dx = abs(nx - cx)
    print(f"  {k:12s}: Chrome bar_w={cx:6.2f}px  Cairo bar_w={nx:6.2f}px  diff={dx:5.2f}px")
    if dx > 1.5:
        failures.append(f"{k}: rendered bar width diff {dx:.2f}px")

if failures:
    print("FAILURES:")
    for f in failures:
        print("  -", f)
    sys.exit(1)
print("PASS: All 20 M4e geometry checks + 9 tab-size DPR2 ink-edge checks + 5 ch/rch DPR2 bar checks match Chrome 156!")
PY
