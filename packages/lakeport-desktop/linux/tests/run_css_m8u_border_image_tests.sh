#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8U_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8u-border-image-v1}"
CLI="${M8U_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8u_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.stage { width: 640px; font-size: 16px; line-height: 20px; }

.bi-init { width: 80px; height: 60px; border: 8px solid #000; }
.bi-long-url { border-image-source: url("frame.png"); }
.bi-long-grad { border-image-source: linear-gradient(90deg, #ef4444, #3b82f6); }
.bi-conic { border-image-source: conic-gradient(#ef4444, #3b82f6, #ef4444); }

.bi-slice-1 { border-image-slice: 12; }
.bi-slice-2-fill { border-image-slice: 20% 15 fill; }
.bi-slice-3 { border-image-slice: 10 20 30; }
.bi-slice-4-pre { border-image-slice: fill 5 10 15 20; }
.bi-calc-slice { border-image-slice: calc(10% + 15%); }

.bi-width-mix { border-image-width: 12px 10% 2 auto; }
.bi-width-em { font-size: 20px; border-image-width: 1em 1rem; }

.bi-outset-mix {
  border: 10px solid #000;
  border-image-source: linear-gradient(#f00, #00f);
  border-image-outset: 6px 1.5;
}

.bi-repeat-1 { border-image-repeat: round; }
.bi-repeat-2 { border-image-repeat: repeat space; }

.bi-sh-full {
  border-image: linear-gradient(90deg, #ef4444, #3b82f6) 10 fill / 14px / 4px round space;
}
.bi-sh-reorder {
  border-image: space round 25% / auto url("x.png");
}
.bi-sh-skip-w {
  border-image-width: 24px;
  border-image: linear-gradient(#f00, #00f) 12 / / 6px;
}
.bi-sh-attached {
  border-image: linear-gradient(#f00, #00f) 30/12px/4px;
}
.bi-sh-reset {
  border-image-slice: 10 fill;
  border-image-repeat: round;
  border-image: linear-gradient(#f00, #00f);
}

.bi-border-reset {
  border-image: linear-gradient(#f00, #00f) 15 fill / 12px / 4px round;
  border: 4px solid #000;
}
.bi-border-keep {
  border-image: linear-gradient(#f00, #00f) 15 / 12px round;
  border-top: 6px solid red;
  border-width: 8px;
}

.bi-bad-slice {
  border-image-slice: 12;
  border-image-slice: -10;
  border-image-slice: fill;
  border-image-slice: 10px;
  border-image-slice: 1 2 3 4 5;
}
.bi-bad-width {
  border-image-width: 10px;
  border-image-width: -4px;
  border-image-width: 1 2 3 4 5;
  border-image-width: bogus;
}
.bi-bad-outset {
  border-image-outset: 5px;
  border-image-outset: -2px;
  border-image-outset: 10%;
  border-image-outset: auto;
  border-image-outset: 1 2 3 4 5;
}
.bi-bad-repeat {
  border-image-repeat: space;
  border-image-repeat: bogus;
  border-image-repeat: round space stretch;
}
.bi-bad-sh {
  border-image: linear-gradient(#f00, #00f) 20;
  border-image: linear-gradient(#f00, #00f) 10 / 2px / 3px / 4px;
  border-image: linear-gradient(#f00, #00f) -5;
  border-image: url("a.png") url("b.png") 10;
}

.bi-parent {
  border-image: linear-gradient(#f00, #00f) 18 fill round;
}
.bi-child-inh {
  border-image-source: inherit;
  border-image-slice: inherit;
  border-image-repeat: inherit;
}
.bi-child-init {
  border-image: linear-gradient(#0f0, #00f) 12;
  border-image-source: initial;
  border-image-slice: initial;
}
.bi-child-unset {
  border-image: linear-gradient(#0f0, #00f) 12 round;
  border-image-source: unset;
  border-image-repeat: unset;
}
.bi-all-init {
  border-image: linear-gradient(#f00, #00f) 12 round;
  border-image: initial;
}

.bi-var-ok {
  --bi: linear-gradient(#f00, #00f) 12 round;
  border-image: var(--bi);
}
.bi-var-iacvt {
  --bad-bi: 10 / 2px / 3px / 4px;
  border-image: linear-gradient(#f00, #00f) 12 round;
  border-image: var(--bad-bi);
}
.bi-var-slice-ok {
  --sl: 22 fill;
  border-image-slice: var(--sl);
}
.bi-var-slice-bad {
  --sl-bad: -99;
  border-image-slice: 15;
  border-image-slice: var(--sl-bad);
}

.sup-src, .sup-slice, .sup-width, .sup-outset, .sup-repeat, .sup-sh,
.sup-bad-slice, .sup-bad-outset, .sup-bad-repeat, .sup-bad-sh {
  width: 20px; height: 20px; background-color: #3b82f6;
}
@supports (border-image-source: linear-gradient(#f00, #00f)) { .sup-src    { background-color: #10b981; } }
@supports (border-image-slice: 10 fill)                    { .sup-slice  { background-color: #10b981; } }
@supports (border-image-width: 12px auto)                  { .sup-width  { background-color: #10b981; } }
@supports (border-image-outset: 4px 1.5)                   { .sup-outset { background-color: #10b981; } }
@supports (border-image-repeat: round space)               { .sup-repeat { background-color: #10b981; } }
@supports (border-image: linear-gradient(#f00, #00f) 10 / 12px / 4px round) { .sup-sh { background-color: #10b981; } }
@supports (border-image-slice: -5)                         { .sup-bad-slice  { background-color: #10b981; } }
@supports (border-image-outset: 10%)                       { .sup-bad-outset { background-color: #10b981; } }
@supports (border-image-repeat: bogus)                     { .sup-bad-repeat { background-color: #10b981; } }
@supports (border-image: url("a.png") 10 / 2px / 3px / 4px){ .sup-bad-sh     { background-color: #10b981; } }
CSS

"$CLI" compile-lpcss "$OUT/m8u_cases.css" "$OUT/m8u_cases.lpcss"

cat > "$OUT/tw_in.html" <<'HTML'
<div class="w-[160px] h-[80px] border-[10px] border-solid [border-image:linear-gradient(90deg,#ef4444,#3b82f6)_1]"></div>
<div class="w-[120px] h-[60px] border-[8px] border-solid [border-image-source:linear-gradient(180deg,#10b981,#f59e0b)] [border-image-slice:10_fill] [border-image-width:12px] [border-image-outset:4px] [border-image-repeat:round_space]"></div>
HTML

cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
EOF
"$TW" -i "$OUT/tw_in.css" -o "$OUT/m8u_tw4.css" --minify
"$CLI" compile-lpcss "$OUT/m8u_tw4.css" "$OUT/m8u_tw4.lpcss"

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8u_border_image_test.c"
  "$L/lpcss_native.c"
  "$L/layout_native.c"
  "$L/lp_native_pure.c"
  "$L/lp2_wire_native.c"
  "$N/native_text.c"
  "$N/json_mini.c"
)
INCS=("-I$L" "-I$N" "-I$L/tests")

echo "[M8u] Compiling & running with GCC (-std=c11 -Wall -Wextra -Werror)..."
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8u_gcc" -lm
"$OUT/m8u_gcc" "$OUT/m8u_cases.lpcss" "$OUT/m8u_tw4.lpcss"

echo "[M8u] Compiling & running with Clang (-std=c11 -Wall -Wextra -Werror)..."
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8u_clang" -lm
"$OUT/m8u_clang" "$OUT/m8u_cases.lpcss" "$OUT/m8u_tw4.lpcss"

echo "[M8u] Compiling & running with GCC ASan+LSan+UBSan..."
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer \
  -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8u_asan" -lm
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$OUT/m8u_asan" "$OUT/m8u_cases.lpcss" "$OUT/m8u_tw4.lpcss"

echo "[M8u] ALL UNIT + PIXEL + LIVE TW4 TESTS PASSED (GCC, Clang, GCC ASan+LSan+UBSan)."
