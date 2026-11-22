#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8H_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8h-relative-color-v1}"
CLI="${M8H_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8h_probe.css" <<'CSS'
:root { --brand: #3b82f6; --semi: rgba(239, 68, 68, 0.5); }
@property --rel-tint { syntax: "<color>"; inherits: true; initial-value: hsl(from #3b82f6 h calc(s * 0.5) calc(l + 15)); }

.c1  { background-color: rgb(from #3b82f6 r g b); }
.c2  { background-color: rgb(from #3b82f6 calc(255 - r) calc(255 - g) calc(255 - b)); }
.c3  { background-color: rgb(from var(--semi) r g b / calc(alpha * 0.5)); }
.c4  { background-color: rgb(from var(--semi) r g b); }
.c5  { background-color: rgb(from #ff8000 r calc(g * 0.5) b / 75%); }
.c6  { background-color: hsl(from #3b82f6 calc(h + 180) s l); }
.c7  { background-color: hsl(from #3b82f6 h calc(s * 0.5) calc(l + 15)); }
.c8  { background-color: hsl(from hsl(120 80% 40%) calc(h + 60deg) s l); }
.c9  { background-color: hwb(from #3b82f6 calc(h + 120) calc(w + 10) b); }
.c10 { background-color: lab(from #3b82f6 calc(l + 15) a b); }
.c11 { background-color: lch(from #3b82f6 l calc(c * 0.6) calc(h + 90)); }
.c12 { background-color: oklab(from #3b82f6 calc(l + 0.12) calc(a * -1) calc(b * -1)); }
.c13 { background-color: oklch(from #3b82f6 calc(l + 0.15) calc(c * 0.8) calc(h + 120)); }
.c14 { background-color: oklch(from #3b82f6 l c h / 0.4); }
.c15 { background-color: color(from #3b82f6 srgb calc(r * 0.5) g calc(b * 0.8)); }
.c16 { background-color: color(from #3b82f6 srgb-linear r g b); }
.c17 { background-color: color(from #3b82f6 display-p3 r g b); }
.c18 { background-color: color(from #3b82f6 xyz-d65 x y z); }
.c19 { color: #e11d48; background-color: oklch(from currentColor calc(l + 0.2) calc(c * 0.6) h); }
.c20 { background-color: oklch(from rgb(from #3b82f6 calc(r + 40) g calc(b - 40)) calc(l * 0.85) c h / 0.8); }
.c21 { background-color: color-mix(in oklch, oklch(from var(--brand) calc(l + 0.15) c h), #ffffff 25%); }
.c22 { background-color: rgb(from rgb(100 none 200) r calc(g + 50) b); }
.c23 { background-color: rgb(from #3b82f6 r none b); }
.c24 { background-color: oklch(from #ffffff l c calc(h + 120)); }
.c25 { background-color: hsl(from #3b82f6 calc(h + 0.5turn) s l); }
.c26 { background-color: rgb(from #3b82f6 50% g b); }
.c27 { background-color: oklch(from #3b82f6 80% 50% h); }
.c28 { background-color: lab(from #3b82f6 60% 20% -20%); }

.bad1 { background-color: rgb(from #3b82f6 h s l); }
.bad2 { background-color: hsl(from #3b82f6 r g b); }
.bad3 { background-color: oklch(from #3b82f6 l c); }
.bad4 { background-color: rgb(from #3b82f6 r, g, b); }
.bad5 { background-color: rgb(from notacolor r g b); }

.sup1 { color: rgb(1, 1, 1); }
@supports (color: oklch(from red l c h)) { .sup1 { color: rgb(0, 200, 0); } }
.sup2 { color: rgb(1, 1, 1); }
@supports (color: rgb(from red h s l)) { .sup2 { color: rgb(200, 0, 0); } }
.sup3 { color: rgb(1, 1, 1); }
@supports not (color: rgb(from red h s l)) { .sup3 { color: rgb(0, 180, 90); } }

.p1  { background-color: rgb(from rgb(100 none 200) r g b); }
.p2  { background-color: rgb(from rgb(100 none 200) r calc(g) b); }
.p3  { background-color: rgb(from #3b82f6 calc(r + 10%) g b); }
.p4  { background-color: hsl(from #3b82f6 h calc(s + 10%) l); }
.p5  { background-color: color(from #3b82f6 a98-rgb r g b); }
.p6  { background-color: color(from #3b82f6 prophoto-rgb r g b); }
.p7  { background-color: color(from #3b82f6 rec2020 r g b); }
.p8  { background-color: color(from #3b82f6 xyz x y z); }
.p9  { background-color: color(from #3b82f6 xyz-d50 x y z); }
.p10 { background-color: color(from #3b82f6 display-p3 calc(r * 0.5) calc(g * 1.1) b); }
.p11 { background-color: color(from #3b82f6 a98-rgb calc(r * 0.8) g b); }
.p12 { background-color: color(from #3b82f6 prophoto-rgb calc(r * 0.8) g b); }
.p13 { background-color: color(from #3b82f6 rec2020 calc(r * 0.8) g b); }
.p14 { background-color: color(from #3b82f6 xyz-d50 calc(x * 0.8) y z); }
.p15 { background-color: hsl(from #808080 h 50 50); }
.p16 { background-color: hsl(from #808080 calc(h + 120) 50 50); }
.p17 { background-color: rgb(from #3b82f6 r g b / calc(alpha - 0.3)); }
.p18 { background-color: rgb(from #3b82f6 r g b / none); }
.p19 { background-color: oklch(from #3b82f6 calc(l - 0.1) c h / calc(alpha * 0.5)); }
.p20 { background-color: rgb(from #3b82f6 calc(min(255, r * 2)) calc(max(0, g - 50)) calc(clamp(0, b, 200))); }
.p21 { background-color: rgb(from #3b82f6 calc(abs(r - 200)) calc(round(g, 50)) b); }
.p22 { background-color: hsl(from #3b82f6 calc(mod(h + 200, 360)) s l); }
.p23 { background-color: rgb(from rgba(100, 150, 200, 0.5) r g b / 1); }
.p24 { background-color: rgba(from #3b82f6 r g b / 0.5); }
.p25 { background-color: hsla(from #3b82f6 calc(h + 60) s l / 0.5); }
.p26 { background-color: color-mix(in srgb, rgb(from #3b82f6 r g b / 0.5), #ff0000); }
.p27 { color-scheme: dark; background-color: light-dark(oklch(from #3b82f6 calc(l + 0.1) c h), oklch(from #3b82f6 calc(l - 0.15) c h)); }
.p28 { background-color: color(from #3b82f6 xyz r g b); }
.p29 { background-color: color(from #3b82f6 srgb x y z); }

.extra-props {
  color: hsl(from #3b82f6 calc(h + 180) s l);
  border: 2px solid oklch(from #3b82f6 calc(l + 0.15) calc(c * 0.8) calc(h + 120));
  outline: 2px solid rgb(from #3b82f6 r g b / 0.5);
  box-shadow: 0 4px 12px color(from #3b82f6 srgb calc(r * 0.5) g calc(b * 0.8) / 75%);
  background-color: var(--rel-tint);
}
.fallback-rel {
  background-color: #10b981;
  background-color: hsl(from #3b82f6 calc(h + 60deg) s l);
}
CSS

"$CLI" compile-lpcss "$OUT/m8h_probe.css" "$OUT/m8h_probe.lpcss"

cat > "$OUT/tw_in.html" <<'HTML'
<div class="bg-[oklch(from_#3b82f6_calc(l+0.15)_calc(c*0.8)_calc(h+120))]
            text-[hsl(from_#3b82f6_calc(h+180)_s_l)]
            border-[color(from_#3b82f6_display-p3_calc(r*0.5)_calc(g*1.1)_b)]
            bg-[rgb(from_#ef4444_r_g_b/0.5)]
            bg-[color-mix(in_oklch,oklch(from_#3b82f6_calc(l+0.15)_c_h),#ffffff_25%)]"></div>
HTML

cat > "$OUT/tw_in.css" <<CSS
@import "tailwindcss";
@source "$OUT/tw_in.html";
CSS

NODE_PATH="$TW_NODE" "$TW" --cwd "$OUT" -i "$OUT/tw_in.css" -o "$OUT/tw_out.css" --minify
"$CLI" compile-lpcss "$OUT/tw_out.css" "$OUT/tw_out.lpcss"

SRC_DIR="$ROOT/packages/lakeport-desktop/linux"
COMMON_SRCS=(
  "$SRC_DIR/tests/css_m8h_relative_color_test.c"
  "$ROOT/packages/lakeport-host/native/native_text.c"
  "$SRC_DIR/lpcss_native.c"
  "$SRC_DIR/lp_native_pure.c"
  "$SRC_DIR/lp2_wire_native.c"
)

cc -std=c11 -O2 -Wall -Wextra -Werror \
  -I"$SRC_DIR" \
  "${COMMON_SRCS[@]}" \
  -lm -o "$OUT/css_m8h_relative_color_test"
"$OUT/css_m8h_relative_color_test" "$OUT/m8h_probe.lpcss" "$OUT/tw_out.lpcss"

cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer -Wall -Wextra -Werror \
  -I"$SRC_DIR" \
  "${COMMON_SRCS[@]}" \
  -lm -o "$OUT/css_m8h_relative_color_test_asan"
ASAN_OPTIONS=detect_leaks=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
  "$OUT/css_m8h_relative_color_test_asan" "$OUT/m8h_probe.lpcss" "$OUT/tw_out.lpcss"

echo "M8h unit + live Tailwind CSS v4.3.5 tests PASSED (plain + ASan/LSan/UBSan)"
