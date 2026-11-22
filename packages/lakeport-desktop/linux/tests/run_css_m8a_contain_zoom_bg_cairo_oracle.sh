#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m8a-contain-zoom-bg-v1/cairo-oracle}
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
  font-size: 14px; line-height: 18px; color: #0f172a;
}
.stage { position: relative; width: 640px; height: 480px; background: #ffffff; }
.panel { position: absolute; width: 190px; height: 100px; background: #f8fafc; padding: 10px; }

/* Row 1: contain: size, contain: inline-size, contain: paint */
.p-c-size   { left: 20px;  top: 16px; }
.p-c-inline { left: 225px; top: 16px; }
.p-c-paint  { left: 430px; top: 16px; }

.c-size {
  contain: size;
  width: 150px;
  padding: 8px;
  border: 3px solid #2563eb;
  background-color: #dbeafe;
}
.c-size-child {
  width: 90px;
  height: 52px;
  background-color: #f43f5e;
}

.c-inline {
  display: inline-block;
  contain: inline-size;
  padding: 8px;
  border: 3px solid #0f766e;
  background-color: #ccfbf1;
}
.c-inline-child {
  width: 110px;
  height: 44px;
  background-color: #14b8a6;
}

.c-paint {
  contain: paint;
  width: 150px;
  height: 70px;
  border: 3px solid #dc2626;
  background-color: #fee2e2;
}
.c-paint-overflow {
  width: 190px;
  height: 92px;
  margin-left: 24px;
  margin-top: 18px;
  background-color: #6366f1;
}
.c-fixed-badge {
  position: fixed;
  left: 10px;
  top: 10px;
  width: 36px;
  height: 24px;
  background-color: #f59e0b;
}

/* Row 2: contain: layout, contain: content, contain: strict */
.p-c-layout  { left: 20px;  top: 132px; }
.p-c-content { left: 225px; top: 132px; }
.p-c-strict  { left: 430px; top: 132px; }

.c-layout {
  contain: layout;
  width: 150px;
  border: 3px solid #4f46e5;
  background-color: #e0e7ff;
  padding: 6px;
}
.c-float-box {
  float: left;
  width: 48px;
  height: 48px;
  background-color: #14b8a6;
}
.c-fixed-right {
  position: fixed;
  right: 8px;
  top: 8px;
  width: 36px;
  height: 24px;
  background-color: #f43f5e;
}

.c-content {
  contain: content;
  width: 150px;
  height: 70px;
  border: 3px solid #7c3aed;
  background-color: #fde68a;
}
.c-blend-child {
  width: 180px;
  height: 85px;
  margin-left: 20px;
  margin-top: 14px;
  background-color: #38bdf8;
  mix-blend-mode: multiply;
}

.c-strict {
  contain: strict;
  width: 150px;
  height: 70px;
  border: 3px solid #b45309;
  background-color: #fef3c7;
}

/* Row 3: zoom: 1.5, zoom: 50%, nested zoom: 2 + zoom: 0.5 cancellation */
.p-z-150    { left: 20px;  top: 248px; }
.p-z-50     { left: 225px; top: 248px; }
.p-z-nested { left: 430px; top: 248px; }

.z-150 {
  zoom: 1.5;
  width: 90px;
  height: 44px;
  padding: 6px;
  border: 2px solid #1d4ed8;
  border-radius: 6px;
  background-color: #3b82f6;
}
.z-150-inner {
  width: 40px;
  height: 18px;
  background-color: #fef08a;
}

.z-50 {
  zoom: 50%;
  width: 240px;
  height: 120px;
  padding: 16px;
  border: 4px solid #047857;
  border-radius: 12px;
  background-color: #10b981;
}
.z-50-inner {
  width: 120px;
  height: 60px;
  background-color: #f43f5e;
}

.z-nest-parent {
  zoom: 2;
  width: 80px;
  height: 36px;
  padding: 4px;
  background-color: #e2e8f0;
}
.z-nest-a {
  width: 32px;
  height: 12px;
  background-color: #2563eb;
  margin-bottom: 2px;
}
.z-nest-b {
  zoom: 0.5;
  width: 64px;
  height: 24px;
  background-color: #f43f5e;
}

/* Row 4: background-attachment: fixed, scroll, local (scrolled) + -webkit-text-decoration */
.p-bg-fixed  { left: 20px;  top: 364px; }
.p-bg-scroll { left: 225px; top: 364px; }
.p-bg-local  { left: 430px; top: 364px; }

.bg-box {
  width: 170px;
  height: 80px;
  background-image: linear-gradient(135deg, #ef4444 0%, #3b82f6 50%, #10b981 100%);
  border: 2px solid #0f172a;
}
.bg-fixed  { background-attachment: fixed; }
.bg-scroll { background-attachment: scroll; }

.bg-local-scroller {
  width: 170px;
  height: 48px;
  overflow: hidden;
  border: 2px solid #0f172a;
  background-image: linear-gradient(180deg, #ef4444 0%, #ef4444 50%, #2563eb 50%, #2563eb 100%);
  background-attachment: local;
}
.bg-local-spacer {
  width: 100%;
  height: 120px;
}
.wtd-text {
  display: block;
  margin-top: 6px;
  font-size: 14px;
  line-height: 20px;
  color: #0f172a;
  -webkit-text-decoration: underline solid #dc2626;
  text-decoration: underline solid #dc2626;
}
CSS

cat >"$TASK/oracle.html" <<HTML
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="panel p-c-size"><div class="c-size"><div class="c-size-child"></div></div></div>
  <div class="panel p-c-inline"><div class="c-inline"><div class="c-inline-child"></div></div></div>
  <div class="panel p-c-paint"><div class="c-paint"><div class="c-paint-overflow"></div><div class="c-fixed-badge"></div></div></div>

  <div class="panel p-c-layout"><div class="c-layout"><div class="c-float-box"></div><div class="c-fixed-right"></div></div></div>
  <div class="panel p-c-content"><div class="c-content"><div class="c-blend-child"></div></div></div>
  <div class="panel p-c-strict"><div class="c-strict"><div class="c-paint-overflow"></div><div class="c-fixed-badge"></div></div></div>

  <div class="panel p-z-150"><div class="z-150"><div class="z-150-inner"></div></div></div>
  <div class="panel p-z-50"><div class="z-50"><div class="z-50-inner"></div></div></div>
  <div class="panel p-z-nested"><div class="z-nest-parent"><div class="z-nest-a"></div><div class="z-nest-b"></div></div></div>

  <div class="panel p-bg-fixed"><div class="bg-box bg-fixed"></div></div>
  <div class="panel p-bg-scroll"><div class="bg-box bg-scroll"></div></div>
  <div class="panel p-bg-local">
    <div id="sc" class="bg-local-scroller"><div class="bg-local-spacer"></div></div>
    <div class="wtd-text">Wavy Decor</div>
  </div>
</div>
<script>document.getElementById('sc').scrollTop = 24;</script>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8a_contain_zoom_bg_cairo_oracle_test.c" \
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
    ("p-c-size",    (20,  16,  210, 116), 2.0),
    ("p-c-inline",  (225, 16,  415, 116), 2.0),
    ("p-c-paint",   (430, 16,  620, 116), 2.0),
    ("p-c-layout",  (20,  132, 210, 232), 2.0),
    ("p-c-content", (225, 132, 415, 232), 2.0),
    ("p-c-strict",  (430, 132, 620, 232), 2.0),
    ("p-z-150",     (20,  248, 210, 348), 2.0),
    ("p-z-50",      (225, 248, 415, 348), 2.0),
    ("p-z-nested",  (430, 248, 620, 348), 2.0),
    ("p-bg-fixed",  (20,  364, 210, 464), 3.0),
    ("p-bg-scroll", (225, 364, 415, 464), 3.0),
    ("p-bg-local",  (430, 364, 620, 464), 3.0),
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
print("M8A_CAIRO_ORACLE_12_OF_12_PASS")
PY
