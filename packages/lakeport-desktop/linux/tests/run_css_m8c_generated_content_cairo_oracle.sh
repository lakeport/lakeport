#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m8c-generated-content-v1/cairo-oracle}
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
  width: 640px; height: 480px; background: #ffffff; overflow: hidden;
  font-family: "DejaVu Sans", sans-serif;
  font-size: 13px; line-height: 18px; color: #0f172a;
}
.stage { position: relative; width: 640px; height: 480px; background: #ffffff; }
.panel { position: absolute; width: 190px; height: 100px; background: #f8fafc; padding: 10px; overflow: hidden; }
.row   { display: block; margin-bottom: 4px; }

.p1  { left: 20px;  top: 16px; }
.p2  { left: 225px; top: 16px; }
.p3  { left: 430px; top: 16px; }
.p4  { left: 20px;  top: 132px; }
.p5  { left: 225px; top: 132px; }
.p6  { left: 430px; top: 132px; }
.p7  { left: 20px;  top: 248px; }
.p8  { left: 225px; top: 248px; }
.p9  { left: 430px; top: 248px; }
.p10 { left: 20px;  top: 364px; padding-left: 34px; }
.p11 { left: 225px; top: 364px; }
.p12 { left: 430px; top: 364px; }

/* Panel 1: Multi-item content + hex escape + / alt text */
.p1-multi::before { content: "[" "\2605" "] "; color: #d97706; }
.p1-multi::after  { content: " \2192" " Go"; color: #2563eb; }
.p1-alt::before   { content: "OK: " / "Accessible alt"; color: #16a34a; }

/* Panel 2: attr() + fallback */
.p2-attr::before { content: "[" attr(data-tag, "NONE") "]"; color: #7c3aed; }

/* Panel 3: Simple counter-reset + counter-increment */
.p3-wrap { counter-reset: step; }
.p3-step { counter-increment: step; }
.p3-step::before { content: counter(step) ". "; color: #0284c7; }

/* Panel 4: Counter styles */
.p4-wrap { counter-reset: a 3 b 2 c 5; }
.p4-rom { counter-increment: a; }
.p4-rom::before { content: counter(a, upper-roman) "."; color: #dc2626; }
.p4-alp { counter-increment: b; }
.p4-alp::before { content: counter(b, lower-alpha) ")"; color: #0d9488; }
.p4-dlz { counter-increment: c; }
.p4-dlz::before { content: counter(c, decimal-leading-zero) ":"; color: #4f46e5; }

/* Panel 5: Nested counters(sec, ".") */
.p5-toc { counter-reset: sec; }
.p5-indent { padding-left: 14px; }
.p5-item { display: block; counter-increment: sec; }
.p5-item::before { content: counters(sec, "."); color: #1d4ed8; }

/* Panel 6: counter-set + display:none / display:contents skipping */
.p6-wrap { counter-reset: n; }
.p6-set  { counter-set: n 10; counter-increment: n 2; }
.p6-set::before { content: "#" counter(n); color: #be123c; }
.p6-dnone { display: none; counter-increment: n 50; }
.p6-dcont { display: contents; counter-increment: n 20; }
.p6-inc  { counter-increment: n; }
.p6-inc::before { content: "#" counter(n); color: #15803d; }

/* Panel 7: quotes: auto nested */
.p7-q, .p7-qin { quotes: auto; }
.p7-qin { display: inline; color: #2563eb; }
.p7-q::before, .p7-qin::before { content: open-quote; }
.p7-q::after,  .p7-qin::after  { content: close-quote; }

/* Panel 8: custom quotes + no-open-quote + quotes: none */
.p8-fr, .p8-noopen { quotes: "«" "»" "‹" "›"; }
.p8-frin { display: inline; color: #9333ea; }
.p8-fr::before, .p8-frin::before { content: open-quote; }
.p8-fr::after,  .p8-frin::after  { content: close-quote; }
.p8-noopen::before { content: no-open-quote; }
.p8-noopen::after  { content: no-close-quote; }
.p8-qnone { quotes: none; }
.p8-qnone::before { content: open-quote; }
.p8-qnone::after  { content: close-quote; }

/* Panel 9: Decorative empty content: "" boxes */
.p9-dot::before {
  content: "";
  display: inline-block;
  width: 12px;
  height: 12px;
  border-radius: 6px;
  background-color: #ef4444;
  margin-right: 6px;
}
.p9-bar { display: block; margin-top: 6px; }
.p9-bar::after {
  content: "";
  display: block;
  width: 120px;
  height: 4px;
  background-color: #3b82f6;
  margin-top: 6px;
}

/* Panel 10: display: list-item + counter-reset: list-item 10 */
.p10-wrap { counter-reset: list-item 10; }
.p10-li { display: list-item; list-style-type: disc; counter-increment: list-item; margin-bottom: 6px; }
.p10-li::after { content: " (#" counter(list-item) ")"; color: #0f766e; }

/* Panel 11: content: none override */
.p11-box::before { content: "HIDDEN "; color: #dc2626; }
.p11-box::after  { content: " OK"; color: #16a34a; }
.p11-suppress::before { content: none; }

/* Panel 12: Tailwind v4 --tw-content pattern + attr() */
.p12-tw { --tw-content: "\2605 "; }
.p12-tw::before { content: var(--tw-content); color: #ea580c; }
.p12-tw::after  { content: "[" attr(data-v) "]"; color: #2563eb; }
.p12-chip::before {
  content: "";
  display: inline-block;
  width: 10px;
  height: 10px;
  border-radius: 2px;
  background-color: #10b981;
  margin-right: 6px;
}
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1">
    <div class="row p1-multi">Title</div>
    <div class="row p1-alt">AltCheck</div>
  </div>

  <div class="panel p2">
    <div class="row p2-attr" data-tag="PRO"> Plan</div>
    <div class="row p2-attr"> Plan</div>
  </div>

  <div class="panel p3 p3-wrap">
    <div class="row p3-step">Alpha</div>
    <div class="row p3-step">Beta</div>
    <div class="row p3-step">Gamma</div>
  </div>

  <div class="panel p4 p4-wrap">
    <div class="row p4-rom"> Roman</div>
    <div class="row p4-alp"> Alpha</div>
    <div class="row p4-dlz"> Zero</div>
  </div>

  <div class="panel p5 p5-toc">
    <div class="p5-item"> Intro<div class="p5-toc p5-indent"><div class="p5-item"> SubA</div><div class="p5-item"> SubB</div></div></div>
    <div class="p5-item"> End</div>
  </div>

  <div class="panel p6 p6-wrap">
    <div class="row p6-set"> Set10</div>
    <div class="p6-dnone"><div class="row p6-inc"></div></div>
    <div class="p6-dcont"><div class="row p6-inc"> Next11</div></div>
  </div>

  <div class="panel p7">
    <div class="row p7-q">Outer <div class="p7-qin">Inner</div></div>
  </div>

  <div class="panel p8">
    <div class="row p8-fr">A <div class="p8-frin">B</div></div>
    <div class="row p8-noopen"><div class="p8-frin">Deep</div></div>
    <div class="row p8-qnone">Bare</div>
  </div>

  <div class="panel p9">
    <div class="row p9-dot">Live Status</div>
    <div class="p9-bar">Divider</div>
  </div>

  <div class="panel p10 p10-wrap">
    <div class="p10-li">ItemX</div>
    <div class="p10-li">ItemY</div>
  </div>

  <div class="panel p11">
    <div class="row p11-box p11-suppress">Clean</div>
  </div>

  <div class="panel p12">
    <div class="row p12-tw" data-v="v4">Tailwind </div>
    <div class="row p12-chip">Badge</div>
  </div>
</div>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8c_generated_content_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK/lakeport.png"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"

python3 - "$TASK/lakeport.png" "$TASK/chrome.png" <<'PY'
import sys
from PIL import Image

lp = Image.open(sys.argv[1]).convert("RGB")
ch = Image.open(sys.argv[2]).convert("RGB")
assert lp.size == ch.size == (1280, 960), f"size mismatch: {lp.size} vs {ch.size}"
lp_px = lp.load()
ch_px = ch.load()

panels = [
    ("p1-multi-esc",  (20,  16,  210, 116), 5.0),
    ("p2-attr-fb",    (225, 16,  415, 116), 5.0),
    ("p3-counters",   (430, 16,  620, 116), 5.0),
    ("p4-cstyles",    (20,  132, 210, 232), 5.0),
    ("p5-nested",     (225, 132, 415, 232), 5.0),
    ("p6-set-skip",   (430, 132, 620, 232), 5.0),
    ("p7-q-auto",     (20,  248, 210, 348), 5.0),
    ("p8-q-custom",   (225, 248, 415, 348), 5.0),
    ("p9-decor",      (430, 248, 620, 348), 5.0),
    ("p10-list-cnt",  (20,  364, 210, 464), 5.0),
    ("p11-none-ovr",  (225, 364, 415, 464), 5.0),
    ("p12-tw4-pat",   (430, 364, 620, 464), 5.0),
]

fails = 0
for name, (x0, y0, x1, y1), max_mae in panels:
    tot_err = 0
    cnt_gt8 = 0
    n_px = (x1 - x0) * 2 * (y1 - y0) * 2
    for y in range(y0 * 2, y1 * 2):
        for x in range(x0 * 2, x1 * 2):
            ar, ag, ab = lp_px[x, y]
            br, bg, bb = ch_px[x, y]
            dr, dg, db = abs(ar - br), abs(ag - bg), abs(ab - bb)
            tot_err += dr + dg + db
            if max(dr, dg, db) > 8:
                cnt_gt8 += 1
    mae = tot_err / (3.0 * n_px)
    pct_diff = cnt_gt8 * 100.0 / n_px
    ok = mae <= max_mae
    print(f"panel {name:14s}: MAE={mae:6.2f} (limit {max_mae:4.1f}) diff>8={pct_diff:5.2f}% -> {'PASS' if ok else 'FAIL'}")
    if not ok:
        fails += 1

assert fails == 0, f"{fails} oracle checks failed"
print("M8C_CAIRO_ORACLE_12_OF_12_PASS")
PY
