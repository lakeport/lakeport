#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8K_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8k-math-v1/oracle}"
CLI="${M8K_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="h-2.5 bg-emerald-500 w-[round(nearest,50%,20px)]"></div>
<div class="h-2.5 bg-sky-500 w-[hypot(25%,30px)]"></div>
<div class="h-2.5 bg-amber-500 w-[calc(sin(30deg)*100%)] opacity-[calc(sin(30deg)+0.25)]"></div>
<div class="h-2.5 bg-violet-500 w-[mod(100%,45px)]"></div>
<div class="w-5 h-5 bg-rose-500 ml-8 rotate-[atan2(1,1)]"></div>
HTML

cat > "$TASK/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$TASK/tw_in.html";
EOF
"$TW" -i "$TASK/tw_in.css" -o "$TASK/tw_out.css" --minify

cat > "$TASK/base.css" <<'CSS'
@layer base {
  * { box-sizing: border-box; margin: 0; padding: 0; }
}
html, body { width: 640px; height: 480px; background: #ffffff; overflow: hidden; }
.stage {
  position: relative;
  width: 640px;
  height: 480px;
  display: grid;
  grid-template-columns: 192px 192px 192px;
  grid-template-rows: 106px 106px 106px 106px;
  column-gap: 16px;
  row-gap: 12px;
  padding: 12px 16px;
  background: #f8fafc;
}
.panel {
  background: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  padding: 8px;
  display: flex;
  flex-direction: column;
  gap: 5px;
  overflow: hidden;
}
.bar { height: 12px; border-radius: 3px; }
.c-emerald { background-color: #10b981; }
.c-sky     { background-color: #0ea5e9; }
.c-amber   { background-color: #f59e0b; }
.c-violet  { background-color: #8b5cf6; }
.c-rose    { background-color: #f43f5e; }
.c-teal    { background-color: #14b8a6; }

/* P1: round() 4 modes + dynamic % (panel content width = 174px, 50% = 87px -> round(nearest,87,30)=90px) */
.p1-near   { width: round(nearest, 110px, 20px); } /* 120px */
.p1-up     { width: round(up, 81px, 20px); }       /* 100px */
.p1-down   { width: round(down, 79px, 20px); }     /* 60px  */
.p1-tozero { width: round(to-zero, 155px, 20px); } /* 140px */
.p1-dyn    { width: round(nearest, 50%, 30px); }   /* 90px  */

/* P2: mod() & rem() */
.p2-mod1     { width: mod(155px, 40px); }                 /* 35px  */
.p2-modneg   { width: mod(-25px, 90px); }                 /* 65px  */
.p2-rem1     { width: rem(145px, 60px); }                 /* 25px  */
.p2-moddyn   { width: mod(50%, 50px); }                   /* 87%50=37px */
.p2-remshift { width: calc(100px + rem(-25px, 60px)); }   /* 75px  */

/* P3: abs() & sign() incl. dynamic % in 100px vs 160px containers */
.p3-abs       { width: abs(20px - 115px); }               /* 95px  */
.p3-sign-neg  { width: calc(90px + sign(-5px) * 35px); }  /* 55px  */
.p3-sign-pos  { width: calc(90px + sign(5px) * 35px); }   /* 125px */
.p3-box-narrow { width: 100px; }
.p3-box-wide   { width: 160px; }
.p3-dyn-sign   { width: calc(70px + sign(50% - 60px) * 30px); } /* 40px in 100px, 100px in 160px */

/* P4: Trig + pi */
.p4-sin    { width: calc(sin(30deg) * 160px); }           /* 80px */
.p4-cos    { width: calc(cos(60deg) * 120px); }           /* 60px */
.p4-tan    { width: calc(tan(45deg) * 110px); }           /* 110px */
.p4-sinrad { width: calc(sin(calc(pi / 3)) * 160px); }    /* ~138.56px */
.p4-pi     { width: calc(pi * 45px); }                    /* ~141.37px */

/* P5: Exp + e */
.p5-pow  { width: calc(pow(2, 6) * 2px); }                /* 128px */
.p5-sqrt { width: calc(sqrt(81) * 12px); }                /* 108px */
.p5-log  { width: calc(log(100, 10) * 50px); }            /* 100px */
.p5-exp  { width: calc(exp(1) * 35px); }                  /* ~95.14px */
.p5-e    { width: calc(e * 48px); }                       /* ~130.48px */

/* P6: hypot() 2D/3D + dynamic % + dim division */
.p6-h2     { width: hypot(60px, 80px); }                  /* 100px */
.p6-h3     { width: hypot(30px, 40px, 120px); }           /* 130px */
.p6-hdyn   { width: hypot(30%, 60px); }                   /* hypot(52.2, 60) ~ 79.53px */
.p6-div    { width: calc(150px / 50px * 45px); }          /* 135px */
.p6-angdiv { width: calc(atan2(1, 1) / 45deg * 90px); }   /* 90px */

/* P7: infinity / -infinity clamping + invalid preservation */
.p7-inf     { width: clamp(20px, calc(infinity * 1px), 140px); }  /* 140px */
.p7-ninf    { width: clamp(35px, calc(-infinity * 1px), 140px); } /* 35px */
.p7-expninf { width: calc(exp(-infinity) * 100px + 65px); }       /* 65px */
.p7-signinf { width: calc(70px + sign(infinity) * 45px); }        /* 115px */
.p7-invkeep { width: 88px; width: calc(-cos(180deg) * 10px); width: round(10px); } /* 88px preserved */

/* P8: Inverse trig rotations */
.p8-grid { display: grid; grid-template-columns: repeat(4, 1fr); gap: 8px; padding-top: 24px; justify-items: center; }
.p8-tile { width: 28px; height: 28px; border-radius: 4px; }
.p8-asin    { transform: rotate(asin(0.5)); }       /* 30deg */
.p8-acos    { transform: rotate(acos(0.5)); }       /* 60deg */
.p8-atan2   { transform: rotate(atan2(1, 1)); }     /* 45deg */
.p8-ataninf { transform: rotate(atan(infinity)); }  /* 90deg */

/* P9: Gradient angles */
.p9-row { display: flex; gap: 10px; height: 88px; }
.p9-box { flex: 1; height: 88px; border-radius: 6px; }
.p9-lin   { background-image: linear-gradient(atan2(1, 1), #2563eb, #22c55e); }
.p9-conic { background-image: conic-gradient(from atan(1), #ef4444, #f59e0b, #22c55e, #3b82f6); }

/* P10: opacity + z-index + order math */
.p10-stack { position: relative; height: 48px; }
.p10-card  { position: absolute; width: 92px; height: 32px; border-radius: 5px; }
.p10-top   { left: 8px; top: 4px; z-index: calc(round(nearest, 3.6, 1) * 10); opacity: calc(sin(30deg) + 0.25); }
.p10-bot   { left: 44px; top: 14px; z-index: calc(round(down, 1.9, 1) * 10); }
.p10-flex  { display: flex; gap: 6px; margin-top: 6px; }
.p10-pill  { width: 46px; height: 22px; border-radius: 4px; }
.p10-ord2  { order: calc(sign(5) * 2); }
.p10-ord1  { order: calc(sign(-5) * 2); }
.p10-op2   { opacity: round(55%, 10%); order: 3; }

/* P11: @supports matrix (6 valid + 6 invalid-not) */
.p11-grid { display: grid; grid-template-columns: repeat(6, 22px); gap: 7px; padding-top: 14px; justify-content: center; }
.dot { width: 22px; height: 22px; border-radius: 5px; background-color: #ef4444; }
@supports (width: round(nearest, 10px, 5px)) { .s-round { background-color: #22c55e; } }
@supports (width: mod(10px, 3px))            { .s-mod   { background-color: #22c55e; } }
@supports (width: abs(-10px))                { .s-abs   { background-color: #22c55e; } }
@supports (width: calc(sin(30deg) * 10px))   { .s-sin   { background-color: #22c55e; } }
@supports (width: hypot(3px, 4px))           { .s-hypot { background-color: #22c55e; } }
@supports (transform: rotate(atan2(1, 1)))   { .s-atan2 { background-color: #22c55e; } }
@supports not (width: round(10px))                  { .s-bad-round { background-color: #10b981; } }
@supports not (width: sin(10px))                    { .s-bad-sin   { background-color: #10b981; } }
@supports not (width: pow(2px, 3))                  { .s-bad-pow   { background-color: #10b981; } }
@supports not (width: sqrt(16px))                   { .s-bad-sqrt  { background-color: #10b981; } }
@supports not (width: calc(-cos(180deg) * 10px))    { .s-bad-unary { background-color: #10b981; } }
@supports not (width: pi)                           { .s-bad-pi    { background-color: #10b981; } }
CSS

cat "$TASK/tw_out.css" "$TASK/base.css" > "$TASK/oracle.css"

cat > "$TASK/oracle.html" <<HTML
<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head><body>
<div class="stage">
  <div class="panel p1">
    <div class="bar p1-near c-emerald"></div>
    <div class="bar p1-up c-sky"></div>
    <div class="bar p1-down c-amber"></div>
    <div class="bar p1-tozero c-violet"></div>
    <div class="bar p1-dyn c-rose"></div>
  </div>
  <div class="panel p2">
    <div class="bar p2-mod1 c-emerald"></div>
    <div class="bar p2-modneg c-sky"></div>
    <div class="bar p2-rem1 c-amber"></div>
    <div class="bar p2-moddyn c-violet"></div>
    <div class="bar p2-remshift c-teal"></div>
  </div>
  <div class="panel p3">
    <div class="bar p3-abs c-emerald"></div>
    <div class="bar p3-sign-neg c-sky"></div>
    <div class="bar p3-sign-pos c-amber"></div>
    <div class="p3-box-narrow"><div class="bar p3-dyn-sign c-rose"></div></div>
    <div class="p3-box-wide"><div class="bar p3-dyn-sign c-violet"></div></div>
  </div>
  <div class="panel p4">
    <div class="bar p4-sin c-emerald"></div>
    <div class="bar p4-cos c-sky"></div>
    <div class="bar p4-tan c-amber"></div>
    <div class="bar p4-sinrad c-violet"></div>
    <div class="bar p4-pi c-rose"></div>
  </div>
  <div class="panel p5">
    <div class="bar p5-pow c-emerald"></div>
    <div class="bar p5-sqrt c-sky"></div>
    <div class="bar p5-log c-amber"></div>
    <div class="bar p5-exp c-violet"></div>
    <div class="bar p5-e c-teal"></div>
  </div>
  <div class="panel p6">
    <div class="bar p6-h2 c-emerald"></div>
    <div class="bar p6-h3 c-sky"></div>
    <div class="bar p6-hdyn c-amber"></div>
    <div class="bar p6-div c-violet"></div>
    <div class="bar p6-angdiv c-rose"></div>
  </div>
  <div class="panel p7">
    <div class="bar p7-inf c-emerald"></div>
    <div class="bar p7-ninf c-sky"></div>
    <div class="bar p7-expninf c-amber"></div>
    <div class="bar p7-signinf c-violet"></div>
    <div class="bar p7-invkeep c-teal"></div>
  </div>
  <div class="panel p8">
    <div class="p8-grid">
      <div class="p8-tile p8-asin c-emerald"></div>
      <div class="p8-tile p8-acos c-sky"></div>
      <div class="p8-tile p8-atan2 c-amber"></div>
      <div class="p8-tile p8-ataninf c-violet"></div>
    </div>
  </div>
  <div class="panel p9">
    <div class="p9-row">
      <div class="p9-box p9-lin"></div>
      <div class="p9-box p9-conic"></div>
    </div>
  </div>
  <div class="panel p10">
    <div class="p10-stack">
      <div class="p10-card p10-top c-emerald"></div>
      <div class="p10-card p10-bot c-rose"></div>
    </div>
    <div class="p10-flex">
      <div class="p10-pill p10-ord2 c-sky"></div>
      <div class="p10-pill p10-ord1 c-amber"></div>
      <div class="p10-pill p10-op2 c-violet"></div>
    </div>
  </div>
  <div class="panel p11">
    <div class="p11-grid">
      <div class="dot s-round"></div>
      <div class="dot s-mod"></div>
      <div class="dot s-abs"></div>
      <div class="dot s-sin"></div>
      <div class="dot s-hypot"></div>
      <div class="dot s-atan2"></div>
      <div class="dot s-bad-round"></div>
      <div class="dot s-bad-sin"></div>
      <div class="dot s-bad-pow"></div>
      <div class="dot s-bad-sqrt"></div>
      <div class="dot s-bad-unary"></div>
      <div class="dot s-bad-pi"></div>
    </div>
  </div>
  <div class="panel p12">
    <div class="h-2.5 bg-emerald-500 w-[round(nearest,50%,20px)]"></div>
    <div class="h-2.5 bg-sky-500 w-[hypot(25%,30px)]"></div>
    <div class="h-2.5 bg-amber-500 w-[calc(sin(30deg)*100%)] opacity-[calc(sin(30deg)+0.25)]"></div>
    <div class="h-2.5 bg-violet-500 w-[mod(100%,45px)]"></div>
    <div class="w-5 h-5 bg-rose-500 ml-8 rotate-[atan2(1,1)]"></div>
  </div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

mapfile -t GTK_FLAGS < <(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig freetype2 | tr ' ' '\n' | sed '/^$/d')

cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8k_math_cairo_oracle_test.c" \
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
    ("p1-round-modes",   (16,  12,  208, 118), 2.0),
    ("p2-mod-rem",       (224, 12,  416, 118), 2.0),
    ("p3-abs-sign-dyn",  (432, 12,  624, 118), 2.0),
    ("p4-trig-pi",       (16,  130, 208, 236), 2.0),
    ("p5-exp-e",         (224, 130, 416, 236), 2.0),
    ("p6-hypot-div",     (432, 130, 624, 236), 2.0),
    ("p7-inf-clamp",     (16,  248, 208, 354), 2.0),
    ("p8-inv-trig-rot",  (224, 248, 416, 354), 2.0),
    ("p9-grad-angles",   (432, 248, 624, 354), 2.5),
    ("p10-op-z-order",   (16,  366, 208, 472), 2.0),
    ("p11-supports",     (224, 366, 416, 472), 2.0),
    ("p12-tailwind-v4",  (432, 366, 624, 472), 2.0),
]

full_mae = box_mae((0, 0, 640, 480))
print(f"Full-image 1280x960 MAE = {full_mae:.4f} ({full_mae/255.0*100:.3f}%)")
failed = 0
for name, box, limit in checks:
    m = box_mae(box)
    ok = m <= limit
    if not ok:
        failed += 1
    print(f"  [{'PASS' if ok else 'FAIL'}] {name:18s} MAE={m:.4f} (limit {limit:.1f})")
sys.exit(1 if failed else 0)
PY
