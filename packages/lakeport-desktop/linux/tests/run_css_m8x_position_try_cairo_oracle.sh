#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8X_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8x-position-try-v1/oracle}"
CLI="${M8X_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cp "$FONTS_DIR/Inter-Regular.ttf" "$TASK/Inter-Regular.ttf"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="panel p12">
  <div class="absolute left-[20px] top-[12px] w-[44px] h-[22px] bg-slate-700 rounded [anchor-name:--tw-anc]"></div>
  <div class="absolute w-[84px] h-[28px] bg-emerald-500 rounded [position-anchor:--tw-anc] [bottom:anchor(top)] [left:anchor(left)] [position-try-fallbacks:--tw-below]"></div>
</div>
HTML

cat > "$TASK/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$TASK/tw_in.html";
@position-try --tw-below {
  bottom: auto;
  top: anchor(bottom);
  margin-top: 8px;
  width: 112px;
}
EOF
"$TW" -i "$TASK/tw_in.css" -o "$TASK/tw_out.css" --minify

cat > "$TASK/base.css" <<'CSS'
@layer base {
  * { box-sizing: border-box; margin: 0; padding: 0; }
}

@layer lo, hi;

@font-face {
  font-family: "Inter";
  src: url("Inter-Regular.ttf");
  font-weight: 400;
  font-style: normal;
}

/* P1: basic @position-try --p1-below */
@position-try --p1-below {
  bottom: auto;
  top: anchor(bottom);
  margin-top: 8px;
  width: 96px;
}

/* P2: chain (--missing skipped, --p2-still-bad overflows IMCB bottom, --p2-right fits) */
@position-try --p2-still-bad {
  bottom: auto;
  top: 90px;
}
@position-try --p2-right {
  bottom: auto;
  top: anchor(top);
  left: anchor(right);
  margin-left: 8px;
  width: 72px;
  height: 36px;
}

/* P3: combined [--ident flip-inline] & [flip-inline --ident] */
@position-try --p3-right {
  bottom: auto;
  top: anchor(top);
  left: anchor(right);
  right: auto;
  margin-left: 8px;
  width: 64px;
  height: 22px;
}
@position-try --p3-right-lower {
  bottom: auto;
  top: anchor(bottom);
  left: anchor(right);
  right: auto;
  margin-left: 8px;
  margin-top: 6px;
  width: 64px;
  height: 22px;
}

/* P4: preserve base position-area vs position-area: none */
@position-try --p4-shrink {
  height: 22px;
}
@position-try --p4-clear {
  position-area: none;
  top: anchor(bottom);
  left: anchor(left);
  margin-top: 6px;
  width: 72px;
  height: 22px;
}

/* P5: var() inside @position-try */
@position-try --p5-var {
  bottom: auto;
  top: anchor(bottom);
  margin-top: var(--gap);
  width: var(--pw);
  height: 22px;
}

/* P6: switch position-anchor to --p6-b */
@position-try --p6-alt {
  position-anchor: --p6-b;
  bottom: auto;
  top: anchor(bottom);
  left: anchor(left);
  margin-top: 6px;
  width: 68px;
  height: 22px;
}

/* P7: @layer + @media + @supports gating */
@layer hi {
  @position-try --p7-lay {
    bottom: auto;
    top: 46px;
    left: 16px;
    width: 76px;
    height: 22px;
  }
}
@layer lo {
  @position-try --p7-lay {
    bottom: auto;
    top: 80px;
    left: 16px;
    width: 76px;
    height: 22px;
  }
}
@position-try --p7-med {
  bottom: auto;
  top: 76px;
  left: 100px;
  width: 76px;
  height: 22px;
}
@media (min-width: 500px) {
  @supports (position-try-fallbacks: --x) {
    @position-try --p7-med {
      bottom: auto;
      top: 46px;
      left: 100px;
      width: 76px;
      height: 22px;
    }
  }
}

/* P8: logical properties + shorthands + RTL + place-self */
@position-try --p8-rtl {
  inset-block: 44px auto;
  inset-inline: 18px auto;
  inline-size: 74px;
  block-size: 26px;
  margin-block: 4px 0;
  place-self: center end;
}

/* P9: anchor-size() + calc(anchor()) inside @position-try */
@position-try --p9-asize {
  bottom: auto;
  top: calc(anchor(bottom) + 8px);
  left: anchor(left);
  width: calc(anchor-size(width) + 24px);
  height: anchor-size(height);
}

/* P10: position-try-order: most-width */
@position-try --p10-wide {
  position-area: right;
  margin-left: 8px;
  width: 82px;
  height: 28px;
}

/* P11: overflowing fallback */
@position-try --p11-bad {
  bottom: auto;
  top: -40px;
}
@position-try --p11-ok {
  bottom: auto;
  top: anchor(bottom);
  left: anchor(left);
  margin-top: 8px;
  width: 72px;
  height: 24px;
}

html, body {
  width: 640px;
  height: 480px;
  background: #f8fafc;
  font-family: "Inter", sans-serif;
  overflow: hidden;
}

.stage {
  width: 640px;
  height: 480px;
  padding: 12px 16px;
  display: grid;
  grid-template-columns: repeat(3, 192px);
  grid-template-rows: repeat(4, 106px);
  column-gap: 16px;
  row-gap: 12px;
  background: #f8fafc;
}

.panel {
  position: relative;
  width: 192px;
  height: 106px;
  background: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  overflow: hidden;
}

.rtl { direction: rtl; }

.anc {
  position: absolute;
  width: 44px;
  height: 22px;
  background: #334155;
  border-radius: 4px;
}
.anc2 {
  position: absolute;
  width: 44px;
  height: 22px;
  background: #64748b;
  border-radius: 4px;
}
.pop {
  position: absolute;
  width: 60px;
  height: 28px;
  border-radius: 4px;
}

/* P1 */
.p1-anc { left: 20px; top: 10px; anchor-name: --p1; }
.p1-pop { position-anchor: --p1; bottom: anchor(top); left: anchor(left); background: #10b981; position-try-fallbacks: --p1-below; }

/* P2 */
.p2-anc { left: 16px; top: 12px; anchor-name: --p2; }
.p2-pop { position-anchor: --p2; bottom: anchor(top); left: anchor(left); background: #0ea5e9; position-try-fallbacks: --missing, --p2-still-bad, --p2-right; }

/* P3 */
.p3-anc { left: 132px; top: 16px; anchor-name: --p3; }
.p3-pop-a { position-anchor: --p3; bottom: anchor(top); left: anchor(left); background: #8b5cf6; position-try-fallbacks: --p3-right, --p3-right flip-inline; }
.p3-pop-b { position-anchor: --p3; bottom: anchor(top); left: anchor(left); background: #f59e0b; position-try-fallbacks: --p3-right-lower, flip-inline --p3-right-lower; }

/* P4 */
.p4-anc { left: 60px; top: 36px; anchor-name: --p4; }
.p4-keep { position-anchor: --p4; position-area: top; width: 44px; height: 48px; background: #14b8a6; position-try-fallbacks: --p4-shrink; }
.p4-none { position-anchor: --p4; position-area: top; width: 44px; height: 48px; background: #f43f5e; position-try-fallbacks: --p4-clear; }

/* P5 */
.p5-anc { left: 20px; top: 10px; anchor-name: --p5; }
.p5-pop-a { --gap: 6px; --pw: 68px; position-anchor: --p5; bottom: anchor(top); left: anchor(left); background: #3b82f6; position-try-fallbacks: --p5-var; }
.p5-pop-b { --gap: 36px; --pw: 108px; position-anchor: --p5; bottom: anchor(top); left: anchor(left); background: #ec4899; position-try-fallbacks: --p5-var; }

/* P6 */
.p6-anc-a { left: 12px; top: 8px; anchor-name: --p6-a; }
.p6-anc-b { left: 96px; top: 38px; anchor-name: --p6-b; }
.p6-pop { position-anchor: --p6-a; bottom: anchor(top); left: anchor(left); background: #22c55e; position-try-fallbacks: --p6-alt; }

/* P7 */
.p7-anc { left: 20px; top: 8px; anchor-name: --p7; }
.p7-layer { position-anchor: --p7; bottom: anchor(top); left: 16px; background: #6366f1; position-try-fallbacks: --p7-lay; }
.p7-media { position-anchor: --p7; bottom: anchor(top); left: 100px; background: #06b6d4; position-try-fallbacks: --p7-med; }

/* P8 */
.p8-anc { left: 72px; top: 10px; anchor-name: --p8; }
.p8-pop { position-anchor: --p8; bottom: anchor(top); left: 0; background: #f97316; position-try-fallbacks: --p8-rtl; }

/* P9 */
.p9-anc { left: 24px; top: 12px; width: 64px; height: 24px; anchor-name: --p9; }
.p9-pop { position-anchor: --p9; bottom: anchor(top); left: anchor(left); background: #0d9488; position-try-fallbacks: --p9-asize; }

/* P10 */
.p10-anc { left: 40px; top: 32px; width: 24px; height: 28px; anchor-name: --p10; }
.p10-pop { position-anchor: --p10; position-area: left; width: 28px; height: 28px; background: #a855f7; position-try: most-width --p10-wide; }

/* P11 */
.p11-anc { left: 16px; top: 12px; anchor-name: --p11; }
.p11-hide { position-anchor: --p11; bottom: anchor(top); left: anchor(left); background: #ef4444; position-try-fallbacks: --p11-bad; position-visibility: no-overflow; }
.p11-show { position-anchor: --p11; bottom: anchor(top); left: anchor(left); background: #10b981; position-try-fallbacks: --p11-ok; position-visibility: no-overflow; }
.p11-dots { position: absolute; right: 12px; bottom: 12px; display: flex; gap: 6px; }
.dot { width: 14px; height: 14px; border-radius: 7px; background: #cbd5e1; }
@supports (position-try-fallbacks: --below flip-inline) { .d-ok1 { background: #16a34a; } }
@supports (position-try: most-width flip-block --below) { .d-ok2 { background: #16a34a; } }
@supports (position-try-fallbacks: below) { .d-no1 { background: #dc2626; } }
CSS

cat "$TASK/tw_out.css" "$TASK/base.css" > "$TASK/oracle.css"

cat > "$TASK/oracle.html" <<'HTML'
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<link rel="stylesheet" href="oracle.css">
</head>
<body>
<div class="stage">
  <div class="panel p1">
    <div class="anc p1-anc"></div>
    <div class="pop p1-pop"></div>
  </div>
  <div class="panel p2">
    <div class="anc p2-anc"></div>
    <div class="pop p2-pop"></div>
  </div>
  <div class="panel p3">
    <div class="anc p3-anc"></div>
    <div class="pop p3-pop-a"></div>
    <div class="pop p3-pop-b"></div>
  </div>
  <div class="panel p4">
    <div class="anc p4-anc"></div>
    <div class="pop p4-keep"></div>
    <div class="pop p4-none"></div>
  </div>
  <div class="panel p5">
    <div class="anc p5-anc"></div>
    <div class="pop p5-pop-a"></div>
    <div class="pop p5-pop-b"></div>
  </div>
  <div class="panel p6">
    <div class="anc p6-anc-a"></div>
    <div class="anc2 p6-anc-b"></div>
    <div class="pop p6-pop"></div>
  </div>
  <div class="panel p7">
    <div class="anc p7-anc"></div>
    <div class="pop p7-layer"></div>
    <div class="pop p7-media"></div>
  </div>
  <div class="panel p8 rtl">
    <div class="anc p8-anc"></div>
    <div class="pop p8-pop"></div>
  </div>
  <div class="panel p9">
    <div class="anc p9-anc"></div>
    <div class="pop p9-pop"></div>
  </div>
  <div class="panel p10">
    <div class="anc p10-anc"></div>
    <div class="pop p10-pop"></div>
  </div>
  <div class="panel p11">
    <div class="anc p11-anc"></div>
    <div class="pop p11-hide"></div>
    <div class="pop p11-show"></div>
    <div class="p11-dots">
      <div class="dot d-ok1"></div>
      <div class="dot d-ok2"></div>
      <div class="dot d-no1"></div>
    </div>
  </div>
  <div class="panel p12">
    <div class="absolute left-[20px] top-[12px] w-[44px] h-[22px] bg-slate-700 rounded [anchor-name:--tw-anc]"></div>
    <div class="absolute w-[84px] h-[28px] bg-emerald-500 rounded [position-anchor:--tw-anc] [bottom:anchor(top)] [left:anchor(left)] [position-try-fallbacks:--tw-below]"></div>
  </div>
</div>
</body>
</html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

mapfile -t GTK_FLAGS < <(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig freetype2 | tr ' ' '\n' | sed '/^$/d')

cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8x_position_try_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

CHROME_TMP="$HOME/.cache/lakeport/tasks/m8x-t"
mkdir -p "$CHROME_TMP"
TMPDIR="$CHROME_TMP" "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 --virtual-time-budget=1000 \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"
rm -rf "$CHROME_TMP"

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
    ("p1-basic-below",    (16,  12,  208, 118), 1.5),
    ("p2-chain-missing",  (224, 12,  416, 118), 1.5),
    ("p3-tactic-orders",  (432, 12,  624, 118), 1.5),
    ("p4-pos-area-ov",    (16,  130, 208, 236), 1.5),
    ("p5-var-subst",      (224, 130, 416, 236), 1.5),
    ("p6-switch-anchor",  (432, 130, 624, 236), 1.5),
    ("p7-layer-med-sup",  (16,  248, 208, 354), 1.5),
    ("p8-logical-rtl",    (224, 248, 416, 354), 1.5),
    ("p9-anchor-size",    (432, 248, 624, 354), 1.5),
    ("p10-try-order",     (16,  366, 208, 472), 1.5),
    ("p11-vis-supports",  (224, 366, 416, 472), 1.5),
    ("p12-tailwind-v4",   (432, 366, 624, 472), 1.5),
]

full_mae = box_mae((0, 0, 640, 480))
print(f"Full-image 1280x960 MAE = {full_mae:.4f} ({full_mae/255.0*100:.3f}%)")
failed = 1 if full_mae > 1.0 else 0
for name, box, limit in checks:
    m = box_mae(box)
    ok = m <= limit
    if not ok:
        failed += 1
    print(f"  [{'PASS' if ok else 'FAIL'}] {name:18s} MAE={m:.4f} (limit {limit:.1f})")
sys.exit(1 if failed else 0)
PY
echo "=== M8x 12-PANEL CHROME vs LINUX CAIRO ORACLE PASS ==="
