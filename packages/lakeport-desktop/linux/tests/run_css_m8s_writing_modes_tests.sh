#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8S_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8s-writing-modes-v1}"
CLI="${M8S_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8s_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.stage { width: 640px; font-size: 16px; line-height: 20px; }

/* 1. @supports */
.sup-wm-htb, .sup-wm-vrl, .sup-wm-vlr, .sup-wm-srl, .sup-wm-slr,
.sup-wm-leg-tb, .sup-to-mix, .sup-to-up, .sup-to-side,
.sup-oi, .sup-ob, .sup-wm-bad, .sup-to-bad, .sup-oi-bad {
  width: 20px; height: 20px; background-color: #3b82f6;
}
@supports (writing-mode: horizontal-tb) { .sup-wm-htb { background-color: #10b981; } }
@supports (writing-mode: vertical-rl)   { .sup-wm-vrl { background-color: #10b981; } }
@supports (writing-mode: vertical-lr)   { .sup-wm-vlr { background-color: #10b981; } }
@supports (writing-mode: sideways-rl)   { .sup-wm-srl { background-color: #10b981; } }
@supports (writing-mode: sideways-lr)   { .sup-wm-slr { background-color: #10b981; } }
@supports (writing-mode: tb-rl)         { .sup-wm-leg-tb { background-color: #10b981; } }
@supports (text-orientation: mixed)     { .sup-to-mix { background-color: #10b981; } }
@supports (text-orientation: upright)   { .sup-to-up  { background-color: #10b981; } }
@supports (text-orientation: sideways)  { .sup-to-side { background-color: #10b981; } }
@supports (overflow-inline: hidden)     { .sup-oi { background-color: #10b981; } }
@supports (overflow-block: scroll)      { .sup-ob { background-color: #10b981; } }
@supports (writing-mode: diagonal)      { .sup-wm-bad { background-color: #10b981; } }
@supports (text-orientation: upside)    { .sup-to-bad { background-color: #10b981; } }
@supports (overflow-inline: bogus)      { .sup-oi-bad { background-color: #10b981; } }

/* 2. Parsing, inheritance, CSS-wide, var(), legacy */
.wm-vrl-up { writing-mode: vertical-rl; text-orientation: upright; }
.wm-init { writing-mode: initial; text-orientation: initial; }
.wm-var { --wm: vertical-lr; writing-mode: var(--wm); inline-size: 111px; block-size: 55px; }
.wm-legacy-tbrl { writing-mode: tb-rl; }

/* 3. 5x2 Logical-to-Physical Mapping Matrix */
.m-htb-ltr, .m-htb-rtl, .m-vrl-ltr, .m-vrl-rtl,
.m-vlr-ltr, .m-vlr-rtl, .m-srl-ltr, .m-slr-ltr, .m-slr-rtl {
  inline-size: 120px; block-size: 60px;
  margin-inline: 1px 2px; margin-block: 3px 4px;
  padding-inline: 5px 6px; padding-block: 7px 8px;
  border-inline-start: 1px solid #111; border-inline-end: 2px solid #222;
  border-block-start: 3px solid #333; border-block-end: 4px solid #444;
  inset-inline: 9px 10px; inset-block: 11px 12px;
  border-start-start-radius: 13px; border-start-end-radius: 14px;
  border-end-start-radius: 15px; border-end-end-radius: 16px;
  overflow-inline: hidden; overflow-block: scroll;
}
.m-htb-ltr { writing-mode: horizontal-tb; direction: ltr; }
.m-htb-rtl { writing-mode: horizontal-tb; direction: rtl; }
.m-vrl-ltr { writing-mode: vertical-rl;   direction: ltr; }
.m-vrl-rtl { writing-mode: vertical-rl;   direction: rtl; }
.m-vlr-ltr { writing-mode: vertical-lr;   direction: ltr; }
.m-vlr-rtl { writing-mode: vertical-lr;   direction: rtl; }
.m-srl-ltr { writing-mode: sideways-rl;   direction: ltr; }
.m-slr-ltr { writing-mode: sideways-lr;   direction: ltr; }
.m-slr-rtl { writing-mode: sideways-lr;   direction: rtl; }

/* 4. Cascade precedence */
.casc-1 { writing-mode: vertical-rl; width: 40px; block-size: 80px; }
.casc-2 { writing-mode: vertical-rl; block-size: 80px; width: 40px; }
.casc-4 { block-size: 80px !important; width: 40px; writing-mode: vertical-rl; }

/* 5. Logical viewport units */
.vp-htb { writing-mode: horizontal-tb; width: 10vi; height: 10vb; }
.vp-vrl { writing-mode: vertical-rl;   width: 10vi; height: 10vb; }

/* 6. Layout cases */
.ortho { writing-mode: vertical-rl; height: 100px; }
.ortho-kid { width: 30px; }
.vlr-box { writing-mode: vertical-lr; width: 120px; height: 100px; }
.slr-box { writing-mode: sideways-lr; width: 120px; height: 120px; }
.fix-30-40 { width: 30px; height: 40px; }
.mi-auto { margin-inline: auto; }
.vflex-r { display: flex; writing-mode: vertical-rl; width: 160px; height: 120px; gap: 10px; }
.vflex-c { display: flex; flex-direction: column; writing-mode: vertical-rl; width: 160px; height: 120px; gap: 10px; }
.vgrid {
  display: grid; writing-mode: vertical-rl; width: 160px; height: 120px;
  grid-template-columns: 40px 50px; grid-template-rows: 30px 40px;
  column-gap: 10px; row-gap: 8px;
}
.txt-up     { writing-mode: vertical-rl; text-orientation: upright; font-size: 16px; line-height: 20px; }
.txt-srl-up { writing-mode: sideways-rl; text-orientation: upright; font-size: 16px; line-height: 20px; }

/* 7. Container Queries in vertical-rl */
.cq-is { writing-mode: vertical-rl; container-type: inline-size; width: 100px; height: 220px; }
.cq-sz { writing-mode: vertical-rl; container-type: size;        width: 100px; height: 220px; }
.probe-q { color: rgb(0, 0, 0); width: 10px; height: 10px; }
@container (inline-size > 150px) { .q-is { color: rgb(1, 0, 0); } }
@container (block-size < 150px)  { .q-bs { color: rgb(1, 1, 0); } }
.cq-units-v { width: 10cqi; height: 10cqb; }
.cq-units-h { writing-mode: horizontal-tb; width: 10cqi; height: 10cqb; }
CSS

"$CLI" compile-lpcss "$OUT/m8s_cases.css" "$OUT/m8s_cases.lpcss"

cat > "$OUT/tw_in.html" <<'HTML'
<div class="[writing-mode:vertical-rl] [text-orientation:upright] ps-4 pe-2 ms-auto me-auto border-s-4 rounded-ss-lg"></div>
<div class="[writing-mode:sideways-lr] ps-4 border-e-2 rounded-ee-sm"></div>
HTML

cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
EOF
"$TW" -i "$OUT/tw_in.css" -o "$OUT/m8s_tw4.css" --minify
"$CLI" compile-lpcss "$OUT/m8s_tw4.css" "$OUT/m8s_tw4.lpcss"

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8s_writing_modes_test.c"
  "$L/lpcss_native.c"
  "$L/layout_native.c"
  "$L/lp_native_pure.c"
  "$L/lp2_wire_native.c"
  "$N/native_text.c"
  "$N/json_mini.c"
)
INCS=("-I$L" "-I$N" "-I$L/tests")

echo "[M8s] Compiling & running with GCC (-std=c11 -Wall -Wextra -Werror)..."
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8s_gcc" -lm
"$OUT/m8s_gcc" "$OUT/m8s_cases.lpcss" "$OUT/m8s_tw4.lpcss"

echo "[M8s] Compiling & running with Clang (-std=c11 -Wall -Wextra -Werror)..."
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8s_clang" -lm
"$OUT/m8s_clang" "$OUT/m8s_cases.lpcss" "$OUT/m8s_tw4.lpcss"

echo "[M8s] Compiling & running with GCC ASan+LSan+UBSan..."
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer \
  -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8s_asan" -lm
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$OUT/m8s_asan" "$OUT/m8s_cases.lpcss" "$OUT/m8s_tw4.lpcss"

echo "[M8s] ALL UNIT + LAYOUT + CQ + TW4 TESTS PASSED (GCC, Clang, GCC ASan+LSan+UBSan)."
