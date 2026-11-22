#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m8h-relative-color-v1/cairo-oracle}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="${M8H_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_BIN="$TW_NODE/.bin/tailwindcss"

cat >"$TASK/tw_in.html" <<'HTML'
<div class="bg-[oklch(from_#3b82f6_calc(l+0.15)_calc(c*0.8)_calc(h+120))]
            bg-[hsl(from_#3b82f6_calc(h+180)_s_l)]
            border-[color(from_#3b82f6_display-p3_calc(r*0.5)_calc(g*1.1)_b)]
            bg-[color-mix(in_oklch,oklch(from_#3b82f6_calc(l+0.15)_c_h),#ffffff_25%)]"></div>
HTML
cat >"$TASK/tw_in.css" <<'CSS'
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
CSS
NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw4.css" --minify >"$TASK/tw.log" 2>&1

cat >"$TASK/oracle.css" <<CSS
$(cat "$TASK/tw4.css")

:root { --brand: #3b82f6; --semi: rgba(239, 68, 68, 0.5); }

* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  width: 640px; height: 480px; background: #ffffff; overflow: hidden;
}
.stage { position: relative; width: 640px; height: 480px; background: #ffffff; }
.panel {
  position: absolute; width: 192px; height: 106px;
  background: #f1f5f9; border: 2px solid #cbd5e1; border-radius: 6px;
  padding: 10px; overflow: hidden;
}
.p1  { left: 16px;  top: 12px; }
.p2  { left: 224px; top: 12px; }
.p3  { left: 432px; top: 12px; }
.p4  { left: 16px;  top: 130px; }
.p5  { left: 224px; top: 130px; }
.p6  { left: 432px; top: 130px; }
.p7  { left: 16px;  top: 248px; }
.p8  { left: 224px; top: 248px; }
.p9  { left: 432px; top: 248px; }
.p10 { left: 16px;  top: 366px; }
.p11 { left: 224px; top: 366px; }
.p12 { left: 432px; top: 366px; }

.row  { display: flex; flex-direction: row; gap: 6px; align-items: center; }
.row6 { display: flex; flex-direction: row; gap: 4px; align-items: center; }
.sw2  { width: 81px; height: 82px; border: 3px solid #334155; border-radius: 5px; }
.sw3  { width: 52px; height: 82px; border: 3px solid #334155; border-radius: 5px; }
.sw4  { width: 37px; height: 82px; border: 3px solid #334155; border-radius: 4px; }
.sw6  { width: 24px; height: 82px; border: 2px solid #334155; border-radius: 3px; }

/* P1: rgb/rgba(from ...) */
.p1-a { background-color: rgb(from #3b82f6 calc(255 - r) calc(255 - g) calc(255 - b)); }
.p1-b { background-color: rgb(from var(--semi) r g b / calc(alpha * 0.5)); }
.p1-c { background-color: rgb(from var(--semi) r g b); }
.p1-d { background-color: rgb(from #3b82f6 50% g b); }

/* P2: hsl/hsla(from ...) */
.p2-a { background-color: hsl(from #3b82f6 calc(h + 180) s l); }
.p2-b { background-color: hsl(from #3b82f6 h calc(s * 0.5) calc(l + 15)); }
.p2-c { background-color: hsl(from #808080 h 50 50); }
.p2-d { background-color: hsla(from #3b82f6 calc(h + 60) s l / 0.5); }

/* P3: hwb(from ...) & absolute hwb() */
.p3-a { background-color: hwb(from #3b82f6 calc(h + 120) calc(w + 10) b); }
.p3-b { background-color: hwb(120deg 20% 30%); }
.p3-c { background-color: hwb(from #e11d48 h calc(w + 25) calc(b + 10)); }

/* P4: lab/lch(from ...) */
.p4-a { background-color: lab(from #3b82f6 calc(l + 15) a b); }
.p4-b { background-color: lch(from #3b82f6 l calc(c * 0.6) calc(h + 90)); }
.p4-c { background-color: lab(from #3b82f6 60% 20% -20%); }

/* P5: oklab/oklch(from ...) */
.p5-a { background-color: oklab(from #3b82f6 calc(l + 0.12) calc(a * -1) calc(b * -1)); }
.p5-b { background-color: oklch(from #3b82f6 calc(l + 0.15) calc(c * 0.8) calc(h + 120)); }
.p5-c { background-color: oklch(from #3b82f6 80% 50% h); }
.p5-d { background-color: oklch(from #3b82f6 l c h / 0.4); }

/* P6: color(from ... <space>) across 6 spaces */
.p6-a { background-color: color(from #3b82f6 srgb calc(r * 0.5) g calc(b * 0.8)); }
.p6-b { background-color: color(from #3b82f6 display-p3 calc(r * 0.5) calc(g * 1.1) b); }
.p6-c { background-color: color(from #3b82f6 a98-rgb calc(r * 0.8) g b); }
.p6-d { background-color: color(from #3b82f6 prophoto-rgb calc(r * 0.8) g b); }
.p6-e { background-color: color(from #3b82f6 rec2020 calc(r * 0.8) g b); }
.p6-f { background-color: color(from #3b82f6 xyz-d50 calc(x * 0.8) y z); }

/* P7: from currentColor + nested relative colors */
.p7-a { color: #e11d48; background-color: oklch(from currentColor calc(l + 0.2) calc(c * 0.6) h); }
.p7-b { background-color: oklch(from rgb(from #3b82f6 calc(r + 40) g calc(b - 40)) calc(l * 0.85) c h / 0.8); }

/* P8: color-mix() + light-dark() with relative colors */
.p8-a { background-color: color-mix(in oklch, oklch(from var(--brand) calc(l + 0.15) c h), #ffffff 25%); }
.p8-b { background-color: color-mix(in srgb, rgb(from #3b82f6 r g b / 0.5), #ff0000); }
.p8-c { color-scheme: light; background-color: light-dark(oklch(from #3b82f6 calc(l + 0.1) c h), oklch(from #3b82f6 calc(l - 0.15) c h)); }
.p8-d { color-scheme: dark;  background-color: light-dark(oklch(from #3b82f6 calc(l + 0.1) c h), oklch(from #3b82f6 calc(l - 0.15) c h)); }

/* P9: CSS Values 4 math functions */
.p9-a { background-color: rgb(from #3b82f6 calc(min(255, r * 2)) calc(max(0, g - 50)) calc(clamp(0, b, 200))); }
.p9-b { background-color: rgb(from #3b82f6 calc(abs(r - 200)) calc(round(g, 50)) b); }
.p9-c { background-color: hsl(from #3b82f6 calc(mod(h + 200, 360)) s l); }

/* P10: Border + linear-gradient with relative color stops */
.p10-grad {
  width: 168px; height: 82px; border-radius: 6px;
  border: 5px solid oklch(from #3b82f6 calc(l - 0.2) c calc(h + 140));
  background-image: linear-gradient(to right, oklch(from #3b82f6 calc(l + 0.15) calc(c * 0.65) h), oklch(from #3b82f6 calc(l - 0.15) calc(c * 0.65) calc(h + 120)));
}

/* P11: none channels, invalid rejection fallback, @supports */
.p11-a { background-color: rgb(from rgb(100 none 200) r calc(g + 50) b); }
.p11-b { background-color: #10b981; background-color: hsl(from #3b82f6 calc(h + 60deg) s l); }
.p11-c { background-color: #dc2626; }
@supports (color: oklch(from red l c h)) { .p11-c { background-color: #22c55e; } }
.p11-d { background-color: #dc2626; }
@supports not (color: rgb(from red h s l)) { .p11-d { background-color: #0ea5e9; } }
CSS

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss"

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1"><div class="row"><div class="sw4 p1-a"></div><div class="sw4 p1-b"></div><div class="sw4 p1-c"></div><div class="sw4 p1-d"></div></div></div>
  <div class="panel p2"><div class="row"><div class="sw4 p2-a"></div><div class="sw4 p2-b"></div><div class="sw4 p2-c"></div><div class="sw4 p2-d"></div></div></div>
  <div class="panel p3"><div class="row"><div class="sw3 p3-a"></div><div class="sw3 p3-b"></div><div class="sw3 p3-c"></div></div></div>
  <div class="panel p4"><div class="row"><div class="sw3 p4-a"></div><div class="sw3 p4-b"></div><div class="sw3 p4-c"></div></div></div>
  <div class="panel p5"><div class="row"><div class="sw4 p5-a"></div><div class="sw4 p5-b"></div><div class="sw4 p5-c"></div><div class="sw4 p5-d"></div></div></div>
  <div class="panel p6"><div class="row6"><div class="sw6 p6-a"></div><div class="sw6 p6-b"></div><div class="sw6 p6-c"></div><div class="sw6 p6-d"></div><div class="sw6 p6-e"></div><div class="sw6 p6-f"></div></div></div>
  <div class="panel p7"><div class="row"><div class="sw2 p7-a"></div><div class="sw2 p7-b"></div></div></div>
  <div class="panel p8"><div class="row"><div class="sw4 p8-a"></div><div class="sw4 p8-b"></div><div class="sw4 p8-c"></div><div class="sw4 p8-d"></div></div></div>
  <div class="panel p9"><div class="row"><div class="sw3 p9-a"></div><div class="sw3 p9-b"></div><div class="sw3 p9-c"></div></div></div>
  <div class="panel p10"><div class="p10-grad"></div></div>
  <div class="panel p11"><div class="row"><div class="sw4 p11-a"></div><div class="sw4 p11-b"></div><div class="sw4 p11-c"></div><div class="sw4 p11-d"></div></div></div>
  <div class="panel p12"><div class="row"><div class="sw3 bg-[oklch(from_#3b82f6_calc(l+0.15)_calc(c*0.8)_calc(h+120))]"></div><div class="sw3 bg-[hsl(from_#3b82f6_calc(h+180)_s_l)] border-[color(from_#3b82f6_display-p3_calc(r*0.5)_calc(g*1.1)_b)]"></div><div class="sw3 bg-[color-mix(in_oklch,oklch(from_#3b82f6_calc(l+0.15)_c_h),#ffffff_25%)]"></div></div></div>
</div>
</body></html>
HTML

TMPDIR=/tmp "$CHROME" --headless --disable-gpu --no-sandbox --force-device-scale-factor=2 \
  --window-size=640,480 --hide-scrollbars --screenshot="$TASK/chrome.png" \
  "file://$TASK/oracle.html" 2>/dev/null

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8h_relative_color_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/m8h_cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m8h_cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/cairo.png"

python3 - "$TASK/chrome.png" "$TASK/cairo.png" "$TASK/diff.png" <<'PY'
import sys
from PIL import Image

ch = Image.open(sys.argv[1]).convert("RGB")
ca = Image.open(sys.argv[2]).convert("RGB")
assert ch.size == ca.size, f"shape mismatch {ch.size} vs {ca.size}"
w, h = ch.size
cb = ch.tobytes()
kb = ca.tobytes()

total_px = w * h
sum_abs = 0
max_ch = 0
px_gt4 = 0
vis = bytearray(len(cb))
for i in range(0, len(cb), 3):
    dr = abs(cb[i] - kb[i])
    dg = abs(cb[i+1] - kb[i+1])
    db = abs(cb[i+2] - kb[i+2])
    sum_abs += dr + dg + db
    m = dr if dr >= dg else dg
    if db > m:
        m = db
    if m > max_ch:
        max_ch = m
    if m > 4:
        px_gt4 += 1
    vis[i] = min(255, dr * 6)
    vis[i+1] = min(255, dg * 6)
    vis[i+2] = min(255, db * 6)

Image.frombytes("RGB", (w, h), bytes(vis)).save(sys.argv[3])
mae = sum_abs / (3.0 * total_px)
print(f"M8h Cairo vs Chrome 159 (12-panel, {w}x{h} DPR 2): full-image MAE={mae:.4f}, max_ch_diff={max_ch}, px_gt4={px_gt4}/{total_px} ({100.0*px_gt4/total_px:.3f}%)")

# Per-panel breakdown (3 cols x 4 rows on 640x480@2x = 1280x960)
pw, ph = w // 3, h // 4
for row in range(4):
    for col in range(3):
        idx = row * 3 + col + 1
        p_sum = 0
        p_max = 0
        p_gt4 = 0
        for y in range(row * ph, (row + 1) * ph):
            off = (y * w + col * pw) * 3
            for x in range(pw):
                j = off + x * 3
                dr = abs(cb[j] - kb[j])
                dg = abs(cb[j+1] - kb[j+1])
                db = abs(cb[j+2] - kb[j+2])
                p_sum += dr + dg + db
                m = max(dr, dg, db)
                if m > p_max:
                    p_max = m
                if m > 4:
                    p_gt4 += 1
        p_mae = p_sum / (3.0 * pw * ph)
        print(f"  P{idx:02d}: MAE={p_mae:.4f} max_ch={p_max} px_gt4={p_gt4}")

if mae > 0.35:
    sys.exit(1)
PY
