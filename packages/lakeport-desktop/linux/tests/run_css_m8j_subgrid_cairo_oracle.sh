#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m8j-subgrid-v1/cairo-oracle}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="${M8J_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_BIN="$TW_NODE/.bin/tailwindcss"

cat >"$TASK/tw_in.html" <<'HTML'
<div class="grid grid-cols-3 gap-2">
  <div class="col-span-3 grid grid-cols-subgrid">
    <div class="h-4 rounded bg-emerald-500"></div>
    <div class="col-span-2 h-4 rounded bg-sky-500"></div>
  </div>
  <div class="col-span-3 grid grid-cols-2 gap-2">
    <div class="row-span-2 grid grid-rows-subgrid rounded bg-slate-200 p-1">
      <div class="h-6 rounded bg-amber-500"></div>
      <div class="h-3 rounded bg-indigo-500"></div>
    </div>
    <div class="row-span-2 grid grid-rows-subgrid rounded bg-slate-200 p-1">
      <div class="h-3 rounded bg-amber-500"></div>
      <div class="h-5 rounded bg-indigo-500"></div>
    </div>
  </div>
</div>
HTML
cat >"$TASK/tw_in.css" <<CSS
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
CSS
NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw4.css" --minify >"$TASK/tw.log" 2>&1

cat >"$TASK/oracle.css" <<CSS
$(cat "$TASK/tw4.css")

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
.p12 { left: 432px; top: 366px; padding: 8px; }

.c-slate   { background-color: #94a3b8; }
.c-emerald { background-color: #10b981; }
.c-sky     { background-color: #0ea5e9; }
.c-amber   { background-color: #f59e0b; }
.c-violet  { background-color: #8b5cf6; }
.c-teal    { background-color: #14b8a6; }
.c-rose    { background-color: #f43f5e; }
.ref       { height: 14px; border-radius: 3px; }
.bar       { height: 22px; border-radius: 3px; }
.smbar     { height: 18px; border-radius: 3px; }

/* P1: Col subgrid + MBP eating into fixed tracks */
.g1 { display: grid; grid-template-columns: 44px 60px 52px; column-gap: 6px; row-gap: 6px; width: 168px; }
.g1-sub {
  display: grid; grid-column: 1 / -1; grid-template-columns: subgrid;
  margin-left: 4px; margin-right: 4px;
  border: 2px solid #334155; border-radius: 4px;
  padding: 4px 6px; background-color: #e2e8f0;
}

/* P2: Col subgrid contributing to parent auto tracks + padding */
.g2 { display: grid; grid-template-columns: auto auto 1fr; column-gap: 6px; row-gap: 6px; width: 168px; }
.g2-sub {
  display: grid; grid-column: 1 / -1; grid-template-columns: subgrid;
  padding: 4px 8px 4px 12px; background-color: #e2e8f0; border-radius: 4px;
}
.g2-a { width: 28px; height: 26px; border-radius: 3px; }
.g2-b { width: 36px; height: 26px; border-radius: 3px; }
.g2-c { height: 26px; border-radius: 3px; }

/* P3: Subgrid column-gap override (0px vs 18px vs parent 12px) */
.g3 { display: grid; grid-template-columns: 48px 48px 48px; column-gap: 12px; row-gap: 5px; width: 168px; }
.g3-sub0 { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; column-gap: 0px; }
.g3-sub18 { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; column-gap: 18px; }
.g3 .bar { height: 18px; }

/* P4: Both-axes subgrid */
.g4 { display: grid; grid-template-columns: 78px 78px; grid-template-rows: 32px 38px; gap: 8px; width: 164px; }
.g4-sub {
  display: grid; grid-column: 1 / -1; grid-row: 1 / -1;
  grid-template-columns: subgrid; grid-template-rows: subgrid;
}
.tile { border-radius: 4px; }

/* P5: Row subgrid card alignment */
.g5 { display: grid; grid-template-columns: 80px 80px; column-gap: 8px; row-gap: 4px; width: 168px; }
.g5-card {
  display: grid; grid-row: span 3; grid-template-rows: subgrid;
  padding: 4px 5px 6px 5px; background-color: #e2e8f0; border-radius: 4px;
}
.h12 { height: 12px; border-radius: 3px; }
.h14 { height: 14px; border-radius: 3px; }
.h20 { height: 20px; border-radius: 3px; }
.h30 { height: 30px; border-radius: 3px; }

/* P6: Clamping in 2-col subgrid */
.g6 { display: grid; grid-template-columns: 80px 80px; column-gap: 8px; width: 168px; }
.g6-sub { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; row-gap: 6px; }
.g6-c3 { grid-column: 3; height: 20px; border-radius: 3px; }
.g6-s3 { grid-column: span 3; height: 20px; border-radius: 3px; }
.g6-full { grid-column: 1 / -1; height: 20px; border-radius: 3px; }

/* P7: Inherited parent named lines + local subgrid named lines */
.g7 { display: grid; grid-template-columns: [p-a] 44px [p-b] 58px [p-c] 54px [p-d]; column-gap: 6px; row-gap: 5px; width: 168px; }
.g7-sub { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid [s1] [s2] [s3] [s4]; row-gap: 5px; }
.g7-p { grid-column: p-b / p-d; height: 20px; border-radius: 3px; }
.g7-l { grid-column: s1 / s3; height: 20px; border-radius: 3px; }

/* P8: repeat(auto-fill, [x]) + auto-placed subgrid span 1 */
.g8 { display: grid; grid-template-columns: 44px 58px 54px; column-gap: 6px; row-gap: 5px; width: 168px; }
.g8-sub { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid repeat(auto-fill, [x]); }
.g8-x23 { grid-column: x 2 / x 3; height: 20px; border-radius: 3px; }
.g8-auto { display: grid; grid-template-columns: subgrid [x1] [x2] [x3]; height: 20px; border-radius: 3px; }

/* P9: Nested depth-2 subgrid */
.g9 { display: grid; grid-template-columns: 52px 52px 52px; column-gap: 6px; row-gap: 5px; width: 168px; }
.g9-mid {
  display: grid; grid-column: 1 / -1; grid-template-columns: subgrid;
  padding: 4px 6px; border: 2px solid #475569; border-radius: 4px; background-color: #e2e8f0;
}
.g9-inner {
  display: grid; grid-column: 1 / -1; grid-template-columns: subgrid;
  padding: 4px 5px; border: 2px solid #0f172a; border-radius: 3px; background-color: #cbd5e1;
}

/* P10: overflow:hidden keeps subgrid vs contain:layout disables subgrid */
.g10 { display: grid; grid-template-columns: 60px 100px; column-gap: 8px; row-gap: 6px; width: 168px; }
.g10-ovf { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; overflow: hidden; }
.g10-clay { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; contain: layout; row-gap: 4px; }

/* P11: @supports valid vs invalid */
.g11-row { display: flex; flex-direction: row; gap: 7px; align-items: center; }
.sw { width: 28px; height: 68px; border: 3px solid #334155; border-radius: 4px; background-color: #cbd5e1; }
@supports (grid-template-columns: subgrid) { .sup-ok { background-color: #22c55e; border-color: #15803d; } }
@supports (grid-template-columns: subgrid [a] [b]) { .sup-names { background-color: #22c55e; border-color: #15803d; } }
@supports (grid-template-rows: subgrid repeat(auto-fill, [r])) { .sup-auto { background-color: #22c55e; border-color: #15803d; } }
@supports (grid-template-columns: subgrid 1fr) { .sup-bad1 { background-color: #ef4444; } }
@supports (grid-template-columns: subgrid repeat(auto-fit, [a])) { .sup-bad2 { background-color: #ef4444; } }
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="panel p1"><div class="g1">
    <div class="ref c-slate"></div><div class="ref c-slate"></div><div class="ref c-slate"></div>
    <div class="g1-sub"><div class="bar c-emerald"></div><div class="bar c-sky"></div><div class="bar c-amber"></div></div>
  </div></div>

  <div class="panel p2"><div class="g2">
    <div class="ref c-slate"></div><div class="ref c-slate"></div><div class="ref c-slate"></div>
    <div class="g2-sub"><div class="g2-a c-violet"></div><div class="g2-b c-teal"></div><div class="g2-c c-rose"></div></div>
  </div></div>

  <div class="panel p3"><div class="g3">
    <div class="ref c-slate"></div><div class="ref c-slate"></div><div class="ref c-slate"></div>
    <div class="g3-sub0"><div class="bar c-emerald"></div><div class="bar c-sky"></div><div class="bar c-amber"></div></div>
    <div class="g3-sub18"><div class="bar c-rose"></div><div class="bar c-violet"></div><div class="bar c-teal"></div></div>
  </div></div>

  <div class="panel p4"><div class="g4">
    <div class="g4-sub">
      <div class="tile c-sky"></div><div class="tile c-emerald"></div>
      <div class="tile c-amber"></div><div class="tile c-violet"></div>
    </div>
  </div></div>

  <div class="panel p5"><div class="g5">
    <div class="g5-card"><div class="h12 c-sky"></div><div class="h30 c-emerald"></div><div class="h12 c-amber"></div></div>
    <div class="g5-card"><div class="h20 c-sky"></div><div class="h14 c-emerald"></div><div class="h12 c-amber"></div></div>
  </div></div>

  <div class="panel p6"><div class="g6">
    <div class="g6-sub">
      <div class="g6-c3 c-rose"></div>
      <div class="g6-s3 c-sky"></div>
      <div class="g6-full c-emerald"></div>
    </div>
  </div></div>

  <div class="panel p7"><div class="g7">
    <div class="ref c-slate"></div><div class="ref c-slate"></div><div class="ref c-slate"></div>
    <div class="g7-sub"><div class="g7-p c-violet"></div><div class="g7-l c-amber"></div></div>
  </div></div>

  <div class="panel p8"><div class="g8">
    <div class="ref c-slate"></div><div class="ref c-slate"></div><div class="ref c-slate"></div>
    <div class="g8-sub"><div class="g8-x23 c-teal"></div></div>
    <div class="g8-auto c-rose"></div>
  </div></div>

  <div class="panel p9"><div class="g9">
    <div class="ref c-slate"></div><div class="ref c-slate"></div><div class="ref c-slate"></div>
    <div class="g9-mid"><div class="g9-inner">
      <div class="bar c-emerald"></div><div class="bar c-sky"></div><div class="bar c-amber"></div>
    </div></div>
  </div></div>

  <div class="panel p10"><div class="g10">
    <div class="g10-ovf"><div class="smbar c-emerald"></div><div class="smbar c-sky"></div></div>
    <div class="g10-clay"><div class="smbar c-rose"></div><div class="smbar c-amber"></div></div>
  </div></div>

  <div class="panel p11"><div class="g11-row">
    <div class="sw sup-ok"></div><div class="sw sup-names"></div><div class="sw sup-auto"></div>
    <div class="sw sup-bad1"></div><div class="sw sup-bad2"></div>
  </div></div>

  <div class="panel p12">
    <div class="grid grid-cols-3 gap-2">
      <div class="col-span-3 grid grid-cols-subgrid">
        <div class="h-4 rounded bg-emerald-500"></div>
        <div class="col-span-2 h-4 rounded bg-sky-500"></div>
      </div>
      <div class="col-span-3 grid grid-cols-2 gap-2">
        <div class="row-span-2 grid grid-rows-subgrid rounded bg-slate-200 p-1">
          <div class="h-6 rounded bg-amber-500"></div>
          <div class="h-3 rounded bg-indigo-500"></div>
        </div>
        <div class="row-span-2 grid grid-rows-subgrid rounded bg-slate-200 p-1">
          <div class="h-3 rounded bg-amber-500"></div>
          <div class="h-5 rounded bg-indigo-500"></div>
        </div>
      </div>
    </div>
  </div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

mapfile -t GTK_FLAGS < <(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig freetype2 | tr ' ' '\n' | sed '/^$/d')

cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8j_subgrid_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"

python3 - "$TASK" <<'PY'
import sys, os
from PIL import Image

task = sys.argv[1]
lp = Image.open(os.path.join(task, "lakeport.png")).convert("RGB")
ch = Image.open(os.path.join(task, "chrome.png")).convert("RGB")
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
diff_img.save(os.path.join(task, "diff.png"))

def box_mae(box):
    x0, y0, x1, y1 = [v * 2 for v in box]
    total = 0
    count = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            a, b = lp_px[x, y], ch_px[x, y]
            total += abs(a[0]-b[0]) + abs(a[1]-b[1]) + abs(a[2]-b[2])
            count += 3
    return total / count

checks = [
    ("p1-col-mbp-fixed",   (16,  12,  208, 118), 2.0),
    ("p2-col-auto-mbp",    (224, 12,  416, 118), 2.0),
    ("p3-col-gap-ovr",     (432, 12,  624, 118), 2.0),
    ("p4-both-axes",       (16,  130, 208, 236), 2.0),
    ("p5-row-cards",       (224, 130, 416, 236), 2.0),
    ("p6-clamp-2col",      (432, 130, 624, 236), 2.0),
    ("p7-named-lines",     (16,  248, 208, 354), 2.0),
    ("p8-autofill-auto",   (224, 248, 416, 354), 2.0),
    ("p9-nested-depth2",   (432, 248, 624, 354), 2.0),
    ("p10-ovf-contain",    (16,  366, 208, 472), 2.0),
    ("p11-supports",       (224, 366, 416, 472), 2.0),
    ("p12-tailwind-v4",    (432, 366, 624, 472), 2.0),
]

full_mae = box_mae((0, 0, 640, 480))
print(f"  Full-image 1280x960 MAE = {full_mae:.4f}")
fails = 0
for name, box, lim in checks:
    mae = box_mae(box)
    st = "PASS" if mae <= lim else "FAIL"
    if mae > lim: fails += 1
    print(f"  [{st}] {name:20s} MAE={mae:.4f} (limit {lim:.1f})")

if fails > 0:
    sys.exit(1)
print("[M8j] 12/12 Cairo vs Chrome 159 DPR 2 visual oracle panels PASSED!")
PY
