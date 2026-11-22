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
  width: 500px; height: 620px; background: #ffffff; overflow: hidden;
  font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 24px; color: #111827;
}
.stage {
  position: relative; width: 500px; height: 620px; background: #ffffff;
  font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 24px; color: #111827;
}
.card {
  position: absolute; width: 220px; background: #eef2f7;
  font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 24px; color: #111827;
}
.c1  { left: 16px;  top: 16px; }
.c2  { left: 16px;  top: 84px; }
.c3  { left: 16px;  top: 128px; }
.c4  { left: 16px;  top: 270px; }
.c5  { left: 16px;  top: 412px; }
.c6  { left: 264px; top: 16px; }
.c7  { left: 264px; top: 84px; }
.c8  { left: 264px; top: 152px; }
.c9  { left: 264px; top: 220px; }
.c10 { left: 264px; top: 364px; }

.lc1      { overflow: hidden; display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 1; }
.lc2      { overflow: hidden; display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; }
.lc-nobox { overflow: hidden; -webkit-line-clamp: 2; }
.lc-horiz { overflow: hidden; display: -webkit-box; -webkit-box-orient: horizontal; -webkit-line-clamp: 2; }
.p-item   { display: block; width: 220px; }

.bal        { text-wrap: balance; }
.bal-center { text-wrap: balance; text-align: center; }
.bal-right  { text-wrap: balance; text-align: right; }
.pretty     { text-wrap: pretty; }
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div id="c1" class="card c1 lc2">The quick brown fox jumps over the lazy dog and keeps running through the forest all afternoon.</div>
  <div id="c2" class="card c2 lc1">The quick brown fox jumps over the lazy dog and keeps running through the forest all afternoon.</div>
  <div id="c3" class="card c3 lc-nobox">The quick brown fox jumps over the lazy dog and keeps running through the forest all afternoon.</div>
  <div id="c4" class="card c4 lc-horiz">The quick brown fox jumps over the lazy dog and keeps running through the forest all afternoon.</div>
  <div id="c5" class="card c5 lc2">
    <div class="p-item">First paragraph with several words here.</div>
    <div class="p-item">Second paragraph with more words here.</div>
  </div>
  <div id="c6" class="card c6 bal">Build fast native apps with Lakeport CSS engine</div>
  <div id="c7" class="card c7 bal-center">Build fast native apps with Lakeport CSS engine</div>
  <div id="c8" class="card c8 bal-right">Build fast native apps with Lakeport CSS engine</div>
  <div id="c9" class="card c9 bal">Modern cross-platform interfaces rendered natively with full standards compliance across six targets</div>
  <div id="c10" class="card c10 pretty">Building fast native user interfaces with modern standards is really fun today.</div>
</div></body></html>
HTML

cat >"$TASK/oracle_probe.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div id="c1" class="card c1 lc2">The quick brown fox jumps over the lazy dog and keeps running through the forest all afternoon.</div>
  <div id="c2" class="card c2 lc1">The quick brown fox jumps over the lazy dog and keeps running through the forest all afternoon.</div>
  <div id="c3" class="card c3 lc-nobox">The quick brown fox jumps over the lazy dog and keeps running through the forest all afternoon.</div>
  <div id="c4" class="card c4 lc-horiz">The quick brown fox jumps over the lazy dog and keeps running through the forest all afternoon.</div>
  <div id="c5" class="card c5 lc2">
    <div class="p-item">First paragraph with several words here.</div>
    <div class="p-item">Second paragraph with more words here.</div>
  </div>
  <div id="c6" class="card c6 bal">Build fast native apps with Lakeport CSS engine</div>
  <div id="c7" class="card c7 bal-center">Build fast native apps with Lakeport CSS engine</div>
  <div id="c8" class="card c8 bal-right">Build fast native apps with Lakeport CSS engine</div>
  <div id="c9" class="card c9 bal">Modern cross-platform interfaces rendered natively with full standards compliance across six targets</div>
  <div id="c10" class="card c10 pretty">Building fast native user interfaces with modern standards is really fun today.</div>
</div>
<script>
const out = {};
for (let i = 1; i <= 10; i++) {
  const id = 'c' + i;
  const el = document.getElementById(id);
  const r = el.getBoundingClientRect();
  const range = document.createRange();
  range.selectNodeContents(el);
  const rects = Array.from(range.getClientRects()).filter(q => q.width > 0.5 && q.height > 0.5);
  const lines = [];
  for (const q of rects) {
    const existing = lines.find(l => Math.abs(l.top - q.top) < 4);
    if (existing) {
      existing.left = Math.min(existing.left, q.left);
      existing.right = Math.max(existing.right, q.right);
      existing.width = existing.right - existing.left;
    } else {
      lines.push({top: q.top, left: q.left, right: q.right, width: q.width});
    }
  }
  out[id] = {
    x: +r.left.toFixed(2), y: +r.top.toFixed(2),
    w: +r.width.toFixed(2), h: +r.height.toFixed(2),
    lines: lines.map(l => ({left: +(l.left - r.left).toFixed(2), width: +l.width.toFixed(2)}))
  };
}
document.body.setAttribute('data-probe', JSON.stringify(out));
</script></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m4d_clamp_wrap_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK/lakeport.png" "$TASK/lakeport.json"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=500,620 --force-device-scale-factor=2 --hide-scrollbars \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=500,620 --force-device-scale-factor=2 --dump-dom \
  "file://$TASK/oracle_probe.html" >"$TASK/chrome_probe.html" 2>>"$TASK/chrome.err"

python3 - "$TASK/lakeport.json" "$TASK/chrome_probe.html" "$TASK/lakeport.png" "$TASK/chrome.png" <<'PY'
import sys, json, re, html
from PIL import Image

lp_geo = json.load(open(sys.argv[1]))
dom = open(sys.argv[2]).read()
m = re.search(r'data-probe="([^"]+)"', dom)
assert m, "failed to extract Chrome probe JSON"
ch_geo = json.loads(html.unescape(m.group(1)))

lp_img = Image.open(sys.argv[3]).convert("RGB")
ch_img = Image.open(sys.argv[4]).convert("RGB")
assert lp_img.size == ch_img.size == (1000, 1240), f"size mismatch: {lp_img.size} vs {ch_img.size}"

def ink_bbox(im, x0, y0, x1, y1):
    """Find ink bounding box (dark text pixels luminance < 180) inside CSS box."""
    minx, maxx, miny, maxy = 10**9, -1, 10**9, -1
    ink_count = 0
    for py in range(int(y0*2), int(y1*2)):
        for px in range(int(x0*2), int(x1*2)):
            r, g, b = im.getpixel((px, py))
            if r < 180 and g < 180 and b < 180:
                ink_count += 1
                if px < minx: minx = px
                if px > maxx: maxx = px
                if py < miny: miny = py
                if py > maxy: maxy = py
    if ink_count == 0:
        return None
    return ((minx/2.0 - x0), (maxx/2.0 - x0), (miny/2.0 - y0), (maxy/2.0 - y0), ink_count)

def row_bands(im, x0, y0, x1, y1):
    """Count distinct horizontal ink bands (lines) and their [left, right] extents in CSS px."""
    bands = []
    in_band = False
    b_start = 0
    for py in range(int(y0*2), int(y1*2)):
        row_min, row_max = 10**9, -1
        for px in range(int(x0*2), int(x1*2)):
            r, g, b = im.getpixel((px, py))
            if r < 180 and g < 180 and b < 180:
                if px < row_min: row_min = px
                if px > row_max: row_max = px
        if row_max >= 0:
            if not in_band:
                in_band = True
                b_start = py
                b_min, b_max = row_min, row_max
            else:
                b_min = min(b_min, row_min)
                b_max = max(b_max, row_max)
        elif in_band:
            if py - b_start >= 6:
                bands.append((round(b_min/2.0 - x0, 1), round(b_max/2.0 - x0, 1), round((b_max - b_min)/2.0, 1)))
            in_band = False
    if in_band and (int(y1*2) - b_start >= 6):
        bands.append((round(b_min/2.0 - x0, 1), round(b_max/2.0 - x0, 1), round((b_max - b_min)/2.0, 1)))
    return bands

def card_mae(im1, im2, x0, y0, w, h):
    tot, cnt = 0, 0
    for py in range(int(y0*2), int((y0+h)*2)):
        for px in range(int(x0*2), int((x0+w)*2)):
            a = im1.getpixel((px, py))
            b = im2.getpixel((px, py))
            tot += max(abs(a[0]-b[0]), abs(a[1]-b[1]), abs(a[2]-b[2]))
            cnt += 1
    return tot / max(1, cnt)

failures = 0
max_mae = 0.0
for cid in [f"c{i}" for i in range(1, 11)]:
    lg = lp_geo[cid]
    cg = ch_geo[cid]
    dh = abs(lg["h"] - cg["h"])
    dx = abs(lg["x"] - cg["x"])
    dy = abs(lg["y"] - cg["y"])
    lp_bands = row_bands(lp_img, lg["x"], lg["y"], lg["x"] + lg["w"], lg["y"] + lg["h"])
    ch_bands = row_bands(ch_img, cg["x"], cg["y"], cg["x"] + cg["w"], cg["y"] + cg["h"])
    mae = card_mae(lp_img, ch_img, cg["x"], cg["y"], cg["w"], cg["h"])
    max_mae = max(max_mae, mae)
    ok = (dx <= 1.0 and dy <= 1.0 and dh <= 1.0 and len(lp_bands) == len(ch_bands) and mae <= 10.0)
    extra = f" MAE={mae:.2f}"
    if ok and lp_bands:
        is_single_node_clamp = cid in ("c1", "c2")
        max_w_diff = 0.0
        max_l_diff = 0.0
        for idx, (a, b) in enumerate(zip(lp_bands, ch_bands)):
            is_ellip_line = is_single_node_clamp and (idx == len(lp_bands) - 1)
            wd = abs(a[2] - b[2])
            ld = abs(a[0] - b[0])
            if not is_ellip_line:
                max_w_diff = max(max_w_diff, wd)
                max_l_diff = max(max_l_diff, ld)
            else:
                # CSS Overflow 4: UA may ellipsize at word or grapheme boundary on the clamped last line
                if a[1] > lg["w"] + 0.5 or a[2] < 140.0 or wd > 32.0 or ld > 4.0:
                    ok = False
        extra += f" non_ellip_w_diff={max_w_diff:.1f}px l_diff={max_l_diff:.1f}px"
        if max_w_diff > 4.0 or max_l_diff > 4.0:
            ok = False
    print(f"[{'PASS' if ok else 'FAIL'}] {cid:3s} h: lp={lg['h']:5.1f} ch={cg['h']:5.1f} | "
          f"lines: lp={len(lp_bands)} ch={len(ch_bands)} | clamp={lg['clamp']} wrap_w={lg['wrap_w']:.1f}{extra}")
    if not ok:
        print(f"      lp_bands={lp_bands}")
        print(f"      ch_bands={ch_bands}")
        failures += 1

print(f"Summary: max_mae={max_mae:.2f}, failures={failures}/10")
if failures > 0:
    sys.exit(1)
print("M4D_CAIRO_CHROME156_ORACLE_GREEN")
PY
