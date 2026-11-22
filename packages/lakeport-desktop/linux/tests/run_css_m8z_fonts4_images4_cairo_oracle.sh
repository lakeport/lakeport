#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8Z_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8z-fonts4-images4-v1/oracle}"
CLI="${M8Z_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cp "$FONTS_DIR/Inter-Regular.ttf" "$TASK/Inter-Regular.ttf"

# Generate deterministic PNG & EXIF-oriented JPEG fixtures
python3 - "$TASK" <<'PY'
import sys, os
from PIL import Image, ImageDraw

task = sys.argv[1]

# 1. pix_2x2.png: 2x2 sharp RGBY quadrants
im = Image.new("RGBA", (2, 2))
im.putpixel((0, 0), (239, 68, 68, 255))    # red
im.putpixel((1, 0), (34, 197, 94, 255))    # green
im.putpixel((0, 1), (59, 130, 246, 255))   # blue
im.putpixel((1, 1), (250, 204, 21, 255))   # yellow
im.save(os.path.join(task, "pix_2x2.png"))

# 2. exif_rot6.jpg: raw 64x32 landscape (left red, right blue, top-left yellow corner)
#    tagged with EXIF Orientation=6 (rotate 90 deg CW -> 32x64 portrait: top red, bottom blue, top-right yellow)
raw = Image.new("RGB", (64, 32), (220, 38, 38))
dr = ImageDraw.Draw(raw)
dr.rectangle([32, 0, 63, 31], fill=(37, 99, 235))
dr.rectangle([0, 0, 15, 15], fill=(250, 204, 21))
exif = raw.getexif()
exif[0x0112] = 6  # Orientation = Rotate 90 CW
raw.save(os.path.join(task, "exif_rot6.jpg"), format="JPEG", quality=98, subsampling=0, exif=exif)

# 3. iset_1x.png (orange, wrong at 2x) vs iset_2x.png (emerald with crisp white band, right at 2x)
im1 = Image.new("RGBA", (32, 32), (249, 115, 22, 255))
im1.save(os.path.join(task, "iset_1x.png"))
im2 = Image.new("RGBA", (64, 64), (16, 185, 129, 255))
d2 = ImageDraw.Draw(im2)
d2.rectangle([0, 22, 63, 41], fill=(255, 255, 255, 255))
im2.save(os.path.join(task, "iset_2x.png"))

# 4. dpi_lo.png (magenta) vs dpi_hi.png (indigo with sky stripe)
dlo = Image.new("RGBA", (32, 32), (217, 70, 239, 255))
dlo.save(os.path.join(task, "dpi_lo.png"))
dhi = Image.new("RGBA", (64, 64), (79, 70, 229, 255))
dd = ImageDraw.Draw(dhi)
dd.rectangle([22, 0, 41, 63], fill=(56, 189, 248, 255))
dhi.save(os.path.join(task, "dpi_hi.png"))

# 5. border_2x.png: 48x48 2x asset (= 24x24 CSS px: 8px corners, 8px purple edges, 8px pale cyan fill)
bi = Image.new("RGBA", (48, 48), (124, 58, 237, 255))
dbi = ImageDraw.Draw(bi)
dbi.rectangle([16, 16, 31, 31], fill=(224, 242, 254, 255))
dbi.rectangle([0, 0, 15, 15], fill=(236, 72, 153, 255))
dbi.rectangle([32, 0, 47, 15], fill=(236, 72, 153, 255))
dbi.rectangle([0, 32, 15, 47], fill=(236, 72, 153, 255))
dbi.rectangle([32, 32, 47, 47], fill=(236, 72, 153, 255))
bi.save(os.path.join(task, "border_2x.png"))

import base64
with open(os.path.join(task, "exif_rot6.jpg"), "rb") as f:
    open(os.path.join(task, "exif_rot6.b64"), "w").write(base64.b64encode(f.read()).decode("ascii"))
PY

cat > "$TASK/tw_in.html" <<'HTML'
<div class="panel p12">
  <div class="w-full text-[15px] leading-[24px] text-slate-900 [font-variant-caps:small-caps] [font-kerning:none]">TW4 SmallCaps</div>
  <div class="mt-[6px] w-[168px] h-[48px] [image-rendering:pixelated] [background-image:image-set(url('iset_1x.png')_1x,url('iset_2x.png')_2x)] bg-cover"></div>
</div>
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

@font-face {
  font-family: "Inter";
  src: url("Inter-Regular.ttf");
  font-weight: 400;
  font-style: normal;
}

body, .stage {
  font-family: "Inter", sans-serif;
  color: #0f172a;
}

.stage {
  position: relative;
  width: 640px;
  height: 480px;
  background: #f8fafc;
}

.panel {
  position: absolute;
  width: 192px;
  height: 106px;
  background: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  padding: 10px 11px;
  overflow: hidden;
}

.flex-row {
  display: flex;
  flex-direction: row;
  align-items: center;
  justify-content: space-between;
}

.p1  { left: 16px;  top: 12px;  }
.p2  { left: 224px; top: 12px;  }
.p3  { left: 432px; top: 12px;  }
.p4  { left: 16px;  top: 130px; }
.p5  { left: 224px; top: 130px; }
.p6  { left: 432px; top: 130px; }
.p7  { left: 16px;  top: 248px; }
.p8  { left: 224px; top: 248px; }
.p9  { left: 432px; top: 248px; }
.p10 { left: 16px;  top: 366px; }
.p11 { left: 224px; top: 366px; }
.p12 { left: 432px; top: 366px; }

.swatch {
  width: 74px;
  height: 74px;
  display: block;
}

/* P1: <img> pixelated vs auto */
.ir-pix  { image-rendering: pixelated; }
.ir-auto { image-rendering: auto; }

/* P2: background-image pixelated vs auto */
.bg-pix {
  background-image: url("pix_2x2.png");
  background-size: 74px 74px;
  background-repeat: no-repeat;
  image-rendering: pixelated;
}
.bg-auto {
  background-image: url("pix_2x2.png");
  background-size: 74px 74px;
  background-repeat: no-repeat;
  image-rendering: auto;
}

/* P3: EXIF image-orientation: from-image vs none */
.exif-box {
  background: #e2e8f0;
  object-fit: contain;
}
.io-from { image-orientation: from-image; }
.io-none { image-orientation: none; }

/* P4: image-set() DPR 2x, -webkit-image-set(), dpi */
.tile {
  width: 50px;
  height: 74px;
  background-size: cover;
  background-position: center;
  background-repeat: no-repeat;
}
.is-dpr {
  background-image: image-set(url("iset_1x.png") 1x, url("iset_2x.png") 2x);
}
.is-wk {
  background-image: -webkit-image-set(url("iset_1x.png") 1x, url("iset_2x.png") 2x);
}
.is-dpi {
  background-image: image-set(url("dpi_lo.png") 96dpi, url("dpi_hi.png") 192dpi);
}

/* P5: image-set() type() fallback + gradient */
.is-type {
  background-image: image-set(
    url("iset_1x.png") type("image/x-unsupported"),
    url("iset_2x.png") type("image/png")
  );
  background-size: cover;
}
.is-grad {
  background-image: image-set(
    linear-gradient(90deg, #0ea5e9, #8b5cf6) 2x,
    linear-gradient(90deg, #ef4444, #f97316) 1x
  );
}

/* P6: image-set() in border-image-source */
.bi-box {
  width: 168px;
  height: 84px;
  border: 14px solid transparent;
  border-image-source: image-set(url("iset_1x.png") 1x, url("border_2x.png") 2x);
  border-image-slice: 8 fill;
  border-image-width: 14px;
  border-image-repeat: stretch;
  image-rendering: pixelated;
}

/* P7: font-variant-caps */
.trow {
  font-size: 16px;
  line-height: 27px;
}
.fvc-norm { font-variant-caps: normal; }
.fvc-sm   { font-variant-caps: small-caps; }
.fvc-all  { font-variant-caps: all-small-caps; }

/* P8: font-synthesis-small-caps & font-variant shorthand */
.fsc-none { font-variant-caps: small-caps; font-synthesis-small-caps: none; }
.fsc-auto { font-variant-caps: small-caps; font-synthesis-small-caps: auto; }
.fv-short { font-variant: small-caps tabular-nums; }

/* P9: font-kerning */
.krow {
  font-size: 18px;
  line-height: 40px;
}
.fk-norm { font-kerning: normal; }
.fk-none { font-kerning: none; }

/* P10: font-synthesis-weight */
.fsw-none { font-weight: 700; font-synthesis-weight: none; }
.fsw-auto { font-weight: 700; font-synthesis-weight: auto; }

/* P11: font-synthesis-style */
.fss-none { font-style: italic; font-synthesis-style: none; }
.fss-auto { font-style: italic; font-synthesis-style: auto; }
CSS

cat "$TASK/tw_out.css" "$TASK/base.css" > "$TASK/oracle.css"

EXIF_B64="$(cat "$TASK/exif_rot6.b64")"
cat > "$TASK/oracle.html" <<HTML
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<link rel="stylesheet" href="oracle.css">
</head>
<body>
<div class="stage">
  <div class="panel p1 flex-row">
    <img class="swatch ir-pix" src="pix_2x2.png" alt="">
    <img class="swatch ir-auto" src="pix_2x2.png" alt="">
  </div>
  <div class="panel p2 flex-row">
    <div class="swatch bg-pix"></div>
    <div class="swatch bg-auto"></div>
  </div>
  <div class="panel p3 flex-row">
    <img class="swatch exif-box io-from" src="data:image/jpeg;base64,${EXIF_B64}" alt="">
    <img class="swatch exif-box io-none" src="data:image/jpeg;base64,${EXIF_B64}" alt="">
  </div>
  <div class="panel p4 flex-row">
    <div class="tile is-dpr"></div>
    <div class="tile is-wk"></div>
    <div class="tile is-dpi"></div>
  </div>
  <div class="panel p5 flex-row">
    <div class="swatch is-type"></div>
    <div class="swatch is-grad"></div>
  </div>
  <div class="panel p6">
    <div class="bi-box"></div>
  </div>
  <div class="panel p7">
    <div class="trow fvc-norm">Hello World</div>
    <div class="trow fvc-sm">Hello World</div>
    <div class="trow fvc-all">Hello World</div>
  </div>
  <div class="panel p8">
    <div class="trow fsc-none">No Synth Caps</div>
    <div class="trow fsc-auto">Auto Synth 12</div>
    <div class="trow fv-short">Short 01234</div>
  </div>
  <div class="panel p9">
    <div class="krow fk-norm">AVATAR To Wa</div>
    <div class="krow fk-none">AVATAR To Wa</div>
  </div>
  <div class="panel p10">
    <div class="krow fsw-none">Bold NoSynth</div>
    <div class="krow fsw-auto">Bold AutoSyn</div>
  </div>
  <div class="panel p11">
    <div class="krow fss-none">Italic NoSyn</div>
    <div class="krow fss-auto">Italic AutoS</div>
  </div>
  <div class="panel p12">
    <div class="w-full text-[15px] leading-[24px] text-slate-900 [font-variant-caps:small-caps] [font-kerning:none]">TW4 SmallCaps</div>
    <div class="mt-[6px] w-[168px] h-[48px] [image-rendering:pixelated] [background-image:image-set(url('iset_1x.png')_1x,url('iset_2x.png')_2x)] bg-cover"></div>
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
  "$L/tests/css_m8z_fonts4_images4_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

CHROME_TMP="$HOME/.cache/lakeport/tasks/m8z-t"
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
    ("p1-img-rendering",  (16,  12,  208, 118), 8.0),
    ("p2-bg-rendering",   (224, 12,  416, 118), 8.0),
    ("p3-exif-orient",    (432, 12,  624, 118), 6.0),
    ("p4-imageset-dpr",   (16,  130, 208, 236), 6.0),
    ("p5-imageset-type",  (224, 130, 416, 236), 6.0),
    ("p6-imageset-bimg",  (432, 130, 624, 236), 6.0),
    ("p7-fvc-smallcaps",  (16,  248, 208, 354), 8.0),
    ("p8-synth-sc-short", (224, 248, 416, 354), 8.0),
    ("p9-font-kerning",   (432, 248, 624, 354), 8.0),
    ("p10-synth-weight",  (16,  366, 208, 472), 8.0),
    ("p11-synth-style",   (224, 366, 416, 472), 8.0),
    ("p12-tailwind-v4",   (432, 366, 624, 472), 8.0),
]

full_mae = box_mae((0, 0, 640, 480))
print(f"Full-image 1280x960 MAE = {full_mae:.4f} ({full_mae/255.0*100:.3f}%)")
failed = 1 if full_mae > 4.5 else 0
for name, box, limit in checks:
    m = box_mae(box)
    ok = m <= limit
    if not ok:
        failed += 1
    print(f"  [{'PASS' if ok else 'FAIL'}] {name:18s} MAE={m:.4f} (limit {limit:.1f})")
sys.exit(1 if failed else 0)
PY
echo "=== M8z 12-PANEL CHROME vs LINUX CAIRO ORACLE PASS ==="
