#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8M_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8m-anchor-v1}"
CLI="${M8M_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8m_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.stage, .stage-clamp, .stage-rtl, .stage-fb, .stage-fi, .stage-ord, .stage-vis, .stage-scope, .stage-misc {
  position: relative;
  width: 300px;
  height: 200px;
  display: flow-root;
}
.stage-clamp { width: 200px; height: 120px; }
.stage-rtl { direction: rtl; }
.stage-vis { width: 120px; height: 120px; }

/* Basic anchor */
.anc {
  margin-left: 100px;
  margin-top: 80px;
  width: 80px;
  height: 40px;
  anchor-name: --a;
}
.t-basic { position: absolute; position-anchor: --a; top: anchor(bottom); left: anchor(left); width: 50px; height: 20px; }
.t-calc  { position: absolute; position-anchor: --a; top: calc(anchor(bottom) + 8px); left: calc(anchor(right) + 6px); width: 50px; height: 20px; }
.t-pct   { position: absolute; position-anchor: --a; top: anchor(50%); left: anchor(25%); width: 50px; height: 20px; }
.t-inout { position: absolute; position-anchor: --a; bottom: anchor(outside); right: anchor(inside); width: 50px; height: 20px; }
.t-order { position: absolute; top: anchor(bottom --a); left: anchor(--a center); width: 50px; height: 20px; }
.t-fb-miss { position: absolute; top: anchor(--missing bottom, 15px); left: anchor(--missing left, 25px); width: 50px; height: 20px; }
.t-fb-axis { position: absolute; position-anchor: --a; left: anchor(top, 33px); top: anchor(left, 44px); width: 50px; height: 20px; }
.t-size { position: absolute; position-anchor: --a; top: 0; left: 0; width: anchor-size(width); height: anchor-size(); }
.t-size-cross { position: absolute; top: 0; left: 0; width: calc(anchor-size(--a height) * 2); height: anchor-size(--a width); }
.t-size-margin { position: absolute; top: 0; left: 10px; margin-left: anchor-size(--a height); width: 20px; height: 20px; }

/* position-area & anchor-center */
.pa-top        { position: absolute; position-anchor: --a; position-area: top; width: 50px; height: 20px; }
.pa-top-left   { position: absolute; position-anchor: --a; position-area: top left; width: 50px; height: 20px; }
.pa-bot-right  { position: absolute; position-anchor: --a; position-area: bottom right; width: 50px; height: 20px; }
.pa-bot-span-r { position: absolute; position-anchor: --a; position-area: bottom span-right; width: 50px; height: 20px; }
.pa-top-span-l { position: absolute; position-anchor: --a; position-area: top span-left; width: 50px; height: 20px; }
.pa-center     { position: absolute; position-anchor: --a; position-area: center; width: 50px; height: 20px; }
.pa-spanall-r  { position: absolute; position-anchor: --a; position-area: span-all right; width: 50px; height: 20px; }
.ac-both       { position: absolute; position-anchor: --a; inset: 0; place-self: anchor-center; width: 50px; height: 20px; }

.anc-edge     { margin-left: 10px; margin-top: 10px; width: 20px; height: 20px; anchor-name: --edge; }
.ac-clamped   { position: absolute; position-anchor: --edge; inset: 0; justify-self: anchor-center; width: 80px; height: 20px; }
.ac-oversized { position: absolute; position-anchor: --edge; inset: 0; justify-self: anchor-center; width: 240px; height: 20px; }

.anc-rtl      { position: relative; margin-right: 120px; margin-top: 80px; width: 80px; height: 40px; anchor-name: --rtl; }
.pa-rtl-start { position: absolute; position-anchor: --rtl; position-area: inline-start; width: 50px; height: 20px; }

/* position-try-fallbacks, position-try-order, position-try shorthand */
.anc-bot    { margin-left: 100px; margin-top: 160px; width: 80px; height: 30px; anchor-name: --bot; }
.fb-block   { position: absolute; position-anchor: --bot; top: anchor(bottom); left: anchor(left); margin-top: 10px; width: 60px; height: 40px; position-try-fallbacks: flip-block; }
.fb-calc    { position: absolute; position-anchor: --bot; top: calc(anchor(bottom) + 8px); left: anchor(left); width: 60px; height: 40px; position-try-fallbacks: flip-block; }
.fb-pa-list { position: absolute; position-anchor: --bot; position-area: bottom; width: 60px; height: 40px; position-try-fallbacks: top; }

.anc-right  { margin-left: 250px; margin-top: 80px; width: 40px; height: 40px; anchor-name: --right; }
.fb-inline  { position: absolute; position-anchor: --right; position-area: right; width: 60px; height: 30px; position-try-fallbacks: flip-inline; }
.fb-start   { position: absolute; position-anchor: --right; position-area: right; width: 60px; height: 30px; position-try-fallbacks: flip-start; }

.anc-high   { margin-left: 100px; margin-top: 50px; width: 80px; height: 30px; anchor-name: --high; }
.fb-most-h  { position: absolute; position-anchor: --high; position-area: top; width: 60px; height: 30px; position-try: most-height flip-block; }

/* position-visibility */
.anc-tiny   { margin-left: 20px; margin-top: 90px; width: 40px; height: 20px; anchor-name: --tiny; }
.vis-no-ov  { position: absolute; position-anchor: --tiny; position-area: bottom; width: 40px; height: 80px; position-visibility: no-overflow; }
.vis-valid  { position: absolute; position-anchor: --does-not-exist; top: anchor(bottom, 10px); left: 10px; width: 40px; height: 20px; position-visibility: anchors-valid; }
.anc-hid    { width: 20px; height: 20px; visibility: hidden; anchor-name: --hid; }
.vis-ah     { position: absolute; position-anchor: --hid; top: anchor(bottom); left: 0; width: 20px; height: 20px; position-visibility: anchors-visible; }
.clip-box   { width: 100px; height: 40px; overflow: hidden; display: flow-root; }
.anc-off    { margin-top: 80px; width: 20px; height: 20px; anchor-name: --off; }
.vis-clip   { position: absolute; position-anchor: --off; top: 0; left: anchor(left); width: 20px; height: 20px; position-visibility: anchors-visible; }
.vis-ok     { position: absolute; position-anchor: --tiny; top: 0; left: anchor(left); width: 20px; height: 20px; position-visibility: anchors-visible; }

/* anchor-scope, duplicates, comma multi-name, later sibling, OOF chaining, wide keywords */
.card-scoped { position: relative; width: 300px; height: 80px; anchor-scope: --btn; display: flow-root; }
.sc-anc-1 { margin-left: 20px; margin-top: 10px; width: 40px; height: 20px; anchor-name: --btn; }
.sc-anc-2 { margin-left: 140px; margin-top: 10px; width: 40px; height: 20px; anchor-name: --btn; }
.sc-tip   { position: absolute; position-anchor: --btn; left: anchor(left); top: anchor(bottom); width: 30px; height: 15px; }

.anc-dup-1 { margin-left: 10px; width: 40px; height: 20px; anchor-name: --dup; }
.anc-dup-2 { margin-left: 90px; width: 40px; height: 20px; anchor-name: --dup; }
.tip-before-sib { position: absolute; left: anchor(--dup right); top: 0; width: 20px; height: 20px; }
.tip-dup { position: absolute; left: anchor(--dup left); top: 0; width: 20px; height: 20px; }
.anc-multi { position: relative; left: 20px; top: 10px; width: 60px; height: 30px; anchor-name: --m1, --m2; }
.tip-m2 { position: absolute; left: anchor(--m2 right); top: anchor(--m2 top); width: 40px; height: 20px; anchor-name: --chain; }
.tip-chain { position: absolute; left: anchor(--chain right); top: anchor(--chain bottom); width: 20px; height: 20px; }
.tip-wide-reset { position: absolute; top: anchor(--m1 bottom); top: initial; left: 0; width: 20px; height: 20px; }
CSS

cat > "$OUT/tw_in.html" <<'HTML'
<div class="relative flow-root w-[300px] h-[200px]">
  <div class="ml-[100px] mt-[80px] w-[80px] h-[40px] [anchor-name:--tw-btn]"></div>
  <div class="absolute [position-anchor:--tw-btn] [position-area:bottom_span-right] [position-try-fallbacks:flip-block,flip-inline] [position-visibility:no-overflow] w-[anchor-size(width)] h-[24px]"></div>
  <div class="absolute [position-anchor:--tw-btn] top-[anchor(bottom)] left-[calc(anchor(right)+8px)] w-[50px] h-[20px]"></div>
</div>
HTML

cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
EOF

"$TW" -i "$OUT/tw_in.css" -o "$OUT/tw_out.css" --minify
"$CLI" compile-lpcss "$OUT/m8m_cases.css" "$OUT/m8m_cases.lpcss" > "$OUT/compile_cases.log" 2>&1
"$CLI" compile-lpcss "$OUT/tw_out.css"    "$OUT/tw_out.lpcss"    > "$OUT/compile_tw.log" 2>&1

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8m_anchor_test.c"
  "$L/lpcss_native.c"
  "$L/lp_native_pure.c"
  "$L/lp2_wire_native.c"
  "$N/native_text.c"
  "$N/json_mini.c"
)

echo "=== 1. GCC plain (-Wall -Wextra -Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function \
  -I "$L" -I "$N" "${SRCS[@]}" -lm -o "$OUT/m8m_gcc"
"$OUT/m8m_gcc" "$OUT/m8m_cases.lpcss" "$OUT/tw_out.lpcss"

echo "=== 2. Clang plain (-Wall -Wextra -Werror) ==="
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function \
  -I "$L" -I "$N" "${SRCS[@]}" -lm -o "$OUT/m8m_clang"
"$OUT/m8m_clang" "$OUT/m8m_cases.lpcss" "$OUT/tw_out.lpcss"

echo "=== 3. GCC ASan + LSan + UBSan (-Wall -Wextra -Werror) ==="
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$L" -I "$N" "${SRCS[@]}" -lm -o "$OUT/m8m_asan"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$OUT/m8m_asan" "$OUT/m8m_cases.lpcss" "$OUT/tw_out.lpcss"

echo "ALL_M8M_UNIT_RUNS_PASS"
