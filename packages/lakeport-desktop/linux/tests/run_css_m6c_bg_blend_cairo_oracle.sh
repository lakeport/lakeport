#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m6c-bg-blend-v1/cairo-oracle}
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
}
.stage { position: relative; width: 640px; height: 480px; background: #ffffff; }
.panel { position: absolute; width: 190px; height: 100px; }

/* Row 1: background-size, background-position, background-repeat */
.p-size-pos {
  left: 20px; top: 16px;
  background-color: #e2e8f0;
  background-image: linear-gradient(135deg, #ef4444, #3b82f6);
  background-size: 70px 44px;
  background-position: right 14px bottom 12px;
  background-repeat: no-repeat;
}
.p-repeat-tile {
  left: 225px; top: 16px;
  background-image: linear-gradient(90deg, #10b981 0%, #10b981 50%, #065f46 50%, #065f46 100%);
  background-size: 38px 25px;
  background-repeat: repeat;
}
.p-repeat-space {
  left: 430px; top: 16px;
  background-color: #fef3c7;
  background-image: linear-gradient(180deg, #f59e0b, #b45309);
  background-size: 32px 30px;
  background-repeat: space round;
}

/* Row 2: background-clip, background-origin, multi-layer shorthand */
.p-clip-content {
  left: 20px; top: 132px;
  border: 10px solid rgba(15, 23, 42, 0.35);
  padding: 12px;
  background-color: #dc2626;
  background-clip: content-box;
}
.p-clip-padding {
  left: 225px; top: 132px;
  border: 10px solid rgba(15, 23, 42, 0.35);
  padding: 12px;
  background-image: linear-gradient(90deg, #2563eb, #9333ea);
  background-origin: content-box;
  background-clip: padding-box;
  background-repeat: no-repeat;
}
.p-multilayer {
  left: 430px; top: 132px;
  background:
    radial-gradient(circle, rgba(250, 204, 21, 0.9) 0%, rgba(250, 204, 21, 0.9) 42%, rgba(250, 204, 21, 0) 48%) center / 64px 64px no-repeat,
    linear-gradient(90deg, #ec4899, #3b82f6) #1e293b;
}

/* Row 3: background-blend-mode + background-clip: text */
.p-bg-blend-mult {
  left: 20px; top: 248px;
  background-color: #38bdf8;
  background-image: linear-gradient(90deg, #f43f5e, #facc15);
  background-blend-mode: multiply;
}
.p-bg-blend-screen {
  left: 225px; top: 248px;
  background-color: #1d4ed8;
  background-image: linear-gradient(180deg, #ef4444, #22c55e);
  background-blend-mode: screen;
}
.p-clip-text {
  left: 430px; top: 248px;
  padding: 18px 16px;
  font-size: 48px;
  line-height: 60px;
  font-weight: 700;
  color: transparent;
  background-image: linear-gradient(90deg, #ef4444, #eab308, #3b82f6);
  -webkit-background-clip: text;
  background-clip: text;
}

/* Row 4: mix-blend-mode + isolation: isolate vs auto */
.p-mix-mult-diff {
  left: 20px; top: 364px;
  background-color: #fb7185;
}
.p-mix-plus {
  left: 225px; top: 364px;
  background-color: #334155;
}
.badge { position: absolute; top: 16px; width: 76px; height: 68px; border-radius: 8px; }
.b-mult         { left: 16px; background-color: #38bdf8; mix-blend-mode: multiply; }
.b-diff         { left: 98px; background-color: #facc15; mix-blend-mode: difference; }
.b-plus-lighter { left: 16px; background-color: #38bdf8; mix-blend-mode: plus-lighter; }
.b-screen       { left: 98px; background-color: #fbbf24; mix-blend-mode: screen; }

.p-isolation {
  left: 430px; top: 364px;
  background-color: #2563eb;
}
.iso-wrap { position: absolute; top: 14px; width: 78px; height: 72px; }
.iso-auto    { left: 14px; isolation: auto; }
.iso-isolate { left: 98px; isolation: isolate; }
.iso-chip    { position: absolute; left: 8px; top: 8px; width: 62px; height: 56px; background-color: #facc15; mix-blend-mode: difference; }
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="panel p-size-pos"></div>
  <div class="panel p-repeat-tile"></div>
  <div class="panel p-repeat-space"></div>
  <div class="panel p-clip-content"></div>
  <div class="panel p-clip-padding"></div>
  <div class="panel p-multilayer"></div>
  <div class="panel p-bg-blend-mult"></div>
  <div class="panel p-bg-blend-screen"></div>
  <div class="panel p-clip-text">CLIP</div>
  <div class="panel p-mix-mult-diff">
    <div class="badge b-mult"></div>
    <div class="badge b-diff"></div>
  </div>
  <div class="panel p-mix-plus">
    <div class="badge b-plus-lighter"></div>
    <div class="badge b-screen"></div>
  </div>
  <div class="panel p-isolation">
    <div class="iso-wrap iso-auto"><div class="iso-chip"></div></div>
    <div class="iso-wrap iso-isolate"><div class="iso-chip"></div></div>
  </div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m6c_bg_blend_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK/lakeport.png"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 --hide-scrollbars \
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
    ("p-size-pos",       (20,  16, 210, 116), 3.0),
    ("p-repeat-tile",    (225, 16, 415, 116), 3.0),
    ("p-repeat-space",   (430, 16, 620, 116), 5.0),
    ("p-clip-content",   (20,  132, 210, 232), 3.0),
    ("p-clip-padding",   (225, 132, 415, 232), 3.0),
    ("p-multilayer",     (430, 132, 620, 232), 4.0),
    ("p-bg-blend-mult",  (20,  248, 210, 348), 3.0),
    ("p-bg-blend-screen",(225, 248, 415, 348), 3.0),
    ("p-clip-text",      (430, 248, 620, 348), 22.0),  # glyph hinting tolerance
    ("p-mix-mult-diff",  (20,  364, 210, 464), 3.0),
    ("p-mix-plus",       (225, 364, 415, 464), 3.0),
    ("p-isolation",      (430, 364, 620, 464), 3.0),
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
    print(f"panel {name:18s}: MAE={mae:6.2f} (limit {max_mae:4.1f}) diff>8={pct_diff:5.2f}% -> {'PASS' if ok else 'FAIL'}")
    if not ok:
        fails += 1

auto_px = lp_px[(430 + 14 + 30) * 2, (364 + 14 + 30) * 2]
iso_px  = lp_px[(430 + 98 + 30) * 2, (364 + 14 + 30) * 2]
ch_auto = ch_px[(430 + 14 + 30) * 2, (364 + 14 + 30) * 2]
ch_iso  = ch_px[(430 + 98 + 30) * 2, (364 + 14 + 30) * 2]
print(f"isolation center pixel: LP auto={auto_px} CH auto={ch_auto} | LP iso={iso_px} CH iso={ch_iso}")
if max(abs(a - b) for a, b in zip(auto_px, ch_auto)) > 4 or max(abs(a - b) for a, b in zip(iso_px, ch_iso)) > 4:
    print("FAIL: isolation center pixel mismatch")
    fails += 1

colored = 0
for y in range(248 * 2, 348 * 2):
    for x in range(430 * 2, 620 * 2):
        r, g, b = lp_px[x, y]
        if abs(r - b) > 40:
            colored += 1
print(f"clip-text colored pixels: {colored}")
if colored < 500:
    print("FAIL: clip-text rendered too few colored gradient pixels")
    fails += 1

assert fails == 0, f"{fails} oracle checks failed"
print("M6C_CAIRO_ORACLE_12_OF_12_PASS")
PY
