#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8T_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8t-scroll-state-v1}"
CLI="${M8T_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8t_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.stage { width: 640px; font-size: 16px; line-height: 20px; }

/* 1. @supports (container-type: ...) */
.sup-ss, .sup-is-ss, .sup-ss-is, .sup-sz-ss, .sup-ss-sz,
.sup-bad-norm, .sup-bad-both, .sup-bad-dup, .sup-bad-kw {
  width: 20px; height: 20px; background-color: #3b82f6;
}
@supports (container-type: scroll-state)             { .sup-ss { background-color: #10b981; } }
@supports (container-type: inline-size scroll-state) { .sup-is-ss { background-color: #10b981; } }
@supports (container-type: scroll-state inline-size) { .sup-ss-is { background-color: #10b981; } }
@supports (container-type: size scroll-state)        { .sup-sz-ss { background-color: #10b981; } }
@supports (container-type: scroll-state size)        { .sup-ss-sz { background-color: #10b981; } }
@supports (container-type: normal scroll-state)      { .sup-bad-norm { background-color: #10b981; } }
@supports (container-type: size inline-size)         { .sup-bad-both { background-color: #10b981; } }
@supports (container-type: scroll-state scroll-state){ .sup-bad-dup  { background-color: #10b981; } }
@supports (container-type: bogus)                    { .sup-bad-kw   { background-color: #10b981; } }

.ct-ss { container-type: scroll-state; width: 120px; }
.ct-ss-child { height: 45px; }
.ct-is-ss { container-type: inline-size scroll-state; width: 120px; height: 40px; }
.ct-sz-ss { container-type: scroll-state size; width: 120px; height: 40px; }
.ct-short { container: hdr / scroll-state; width: 120px; height: 40px; }
.ct-short-mix { container: nb / inline-size scroll-state; width: 120px; height: 40px; }
.ct-bad-fallback {
  container-type: inline-size;
  container-type: normal scroll-state;
  width: 120px; height: 40px;
}

.outer-is-200 { container-type: inline-size; width: 200px; }
.inner-ss-100 { container-type: scroll-state; width: 100px; }
.cq-probe-10cqw { width: 10cqw; height: 10px; }

/* 2. scrollable */
.sc-v { width: 100px; height: 80px; overflow: auto; container-type: scroll-state; }
.sc-v-inner { width: 100px; height: 240px; }
.sc-h { width: 100px; height: 60px; overflow: auto; container-type: scroll-state; }
.sc-h-inner { width: 260px; height: 40px; }
.ov-hidden   { width: 100px; height: 80px; overflow: hidden;  container-type: scroll-state; }
.ov-clip     { width: 100px; height: 80px; overflow: clip;    container-type: scroll-state; }
.ov-visible  { width: 100px; height: 80px; overflow: visible; container-type: scroll-state; }
.ov-auto-fit { width: 100px; height: 80px; overflow: auto;    container-type: scroll-state; }
.ov-tall  { width: 100px; height: 200px; }
.ov-short { width: 80px;  height: 40px; }

.probe-sc {
  width: 10px; height: 10px;
  padding: 0; margin: 0; border: 0 solid #000;
  outline: 0 solid #000; letter-spacing: 0px;
}
@container scroll-state(scrollable: top)          { .probe-sc { padding-top: 10px; } }
@container scroll-state(scrollable: bottom)       { .probe-sc { padding-bottom: 10px; } }
@container scroll-state(scrollable: left)         { .probe-sc { padding-left: 10px; } }
@container scroll-state(scrollable: right)        { .probe-sc { padding-right: 10px; } }
@container scroll-state(scrollable: y)            { .probe-sc { margin-top: 10px; } }
@container scroll-state(scrollable: x)            { .probe-sc { margin-bottom: 10px; } }
@container scroll-state(scrollable: none)         { .probe-sc { margin-left: 10px; } }
@container scroll-state(scrollable)               { .probe-sc { margin-right: 10px; } }
@container scroll-state(scrollable: block-start)  { .probe-sc { border-top-width: 2px; } }
@container scroll-state(scrollable: block-end)    { .probe-sc { border-bottom-width: 2px; } }
@container scroll-state(scrollable: inline-start) { .probe-sc { border-left-width: 2px; } }
@container scroll-state(scrollable: inline-end)   { .probe-sc { border-right-width: 2px; } }
@container scroll-state(scrollable: block)        { .probe-sc { outline-width: 3px; } }
@container scroll-state(scrollable: inline)       { .probe-sc { letter-spacing: 4px; } }

/* 3. stuck + nesting + self-exclusion + ::before */
.stuck-sc { width: 120px; height: 100px; overflow: auto; }
.stuck-top {
  position: sticky; top: 0; height: 24px;
  container-type: scroll-state;
  background-color: #cbd5e1;
}
.stuck-top::before { content: "x"; display: block; width: 10px; height: 6px; background-color: #3b82f6; }
.stuck-spacer { height: 220px; }
.stuck-bot {
  position: sticky; bottom: 0; height: 24px;
  container-type: scroll-state;
  background-color: #cbd5e1;
}
.inner-nonsticky-ss { container-type: scroll-state; }
.inner-size-only    { container-type: inline-size; }

.stuck-sc-h { width: 100px; height: 60px; overflow: auto; }
.stuck-track-h { width: 280px; height: 40px; }
.stuck-left { position: sticky; left: 0; width: 30px; height: 30px; container-type: scroll-state; }

.stuck-probe { width: 10px; height: 10px; padding: 0; margin: 0; border: 0 solid #000; }
@container scroll-state(stuck: top)          { .stuck-probe { padding-top: 10px; } .stuck-top { background-color: #ef4444; } .stuck-top::before { background-color: #8b5cf6; } }
@container scroll-state(stuck: bottom)       { .stuck-probe { padding-bottom: 10px; } }
@container scroll-state(stuck: left)         { .stuck-probe { padding-left: 10px; } }
@container scroll-state(stuck: right)        { .stuck-probe { padding-right: 10px; } }
@container scroll-state(stuck: block-start)  { .stuck-probe { border-top-width: 2px; } }
@container scroll-state(stuck: block-end)    { .stuck-probe { border-bottom-width: 2px; } }
@container scroll-state(stuck: inline-start) { .stuck-probe { border-left-width: 2px; } }
@container scroll-state(stuck: none)         { .stuck-probe { margin-left: 10px; } }
@container scroll-state(stuck)               { .stuck-probe { margin-right: 10px; } }

/* Mixed single-container vs split */
.mix-same        { width: 180px; height: 80px; overflow: auto; container-type: inline-size scroll-state; }
.mix-split-outer { width: 180px; height: 80px; container-type: inline-size; }
.mix-split-inner { width: 180px; height: 80px; overflow: auto; container-type: scroll-state; }
.mix-probe { width: 10px; height: 10px; background-color: #3b82f6; }
@container (width >= 150px) and scroll-state(scrollable: bottom) { .mix-probe { background-color: #10b981; } }

/* Unknown with no ancestor */
.no-anc-probe { width: 10px; height: 10px; background-color: #3b82f6; padding: 0; }
@container scroll-state(scrollable: bottom)     { .no-anc-probe { background-color: #ef4444; } }
@container scroll-state(scrollable: none)       { .no-anc-probe { padding-top: 10px; } }
@container not scroll-state(scrollable: bottom) { .no-anc-probe { padding-bottom: 10px; } }

/* 4. snapped */
.snap-y { width: 100px; height: 80px; overflow: auto; scroll-snap-type: y mandatory; }
.snap-item-y { width: 100px; height: 80px; scroll-snap-align: start; container-type: scroll-state; }
.snap-x { width: 80px; height: 60px; overflow: auto; scroll-snap-type: x mandatory; }
.snap-row-x { display: flex; width: 160px; height: 60px; }
.snap-item-x { width: 80px; height: 60px; flex-shrink: 0; scroll-snap-align: start; container-type: scroll-state; }
.snap-2d { width: 80px; height: 80px; overflow: auto; scroll-snap-type: both mandatory; }
.snap-grid { display: grid; grid-template-columns: 80px 80px; grid-template-rows: 80px 80px; width: 160px; height: 160px; }
.snap-cell { width: 80px; height: 80px; scroll-snap-align: start start; container-type: scroll-state; }

.snap-probe { width: 10px; height: 10px; padding: 0; margin: 0; border: 0 solid #000; }
@container scroll-state(snapped: y)      { .snap-probe { padding-top: 10px; } }
@container scroll-state(snapped: x)      { .snap-probe { padding-left: 10px; } }
@container scroll-state(snapped: both)   { .snap-probe { padding-bottom: 10px; } }
@container scroll-state(snapped: block)  { .snap-probe { border-top-width: 2px; } }
@container scroll-state(snapped: inline) { .snap-probe { border-left-width: 2px; } }
@container scroll-state(snapped: none)   { .snap-probe { margin-left: 10px; } }
@container scroll-state(snapped)         { .snap-probe { margin-right: 10px; } }

/* 5. RTL & vertical-rl */
.sc-rtl { width: 100px; height: 60px; overflow: auto; direction: rtl; container-type: scroll-state; }
.sc-rtl-inner { width: 300px; height: 40px; }
.sc-vrl { width: 100px; height: 100px; overflow: auto; writing-mode: vertical-rl; container-type: scroll-state; }
.sc-vrl-inner { width: 240px; height: 240px; }

/* 6. Compound, named, comma, style() + scroll-state() */
.named-box {
  width: 160px; height: 80px; overflow: auto;
  container: nb / inline-size scroll-state;
  --theme: dark;
}
.cmp-probe { width: 10px; height: 10px; background-color: #3b82f6; color: #000000; padding: 0; }
@container scroll-state((scrollable: bottom) and (not (scrollable: top))) {
  .cmp-probe { background-color: #10b981; }
}
@container (width >= 120px) and style(--theme: dark) and scroll-state(scrollable: bottom) {
  .cmp-probe { color: #f59e0b; }
}
@container hdr scroll-state(stuck: top), nb scroll-state(scrollable: top) {
  .cmp-probe { padding-top: 12px; }
}
CSS

"$CLI" compile-lpcss "$OUT/m8t_cases.css" "$OUT/m8t_cases.lpcss"

cat > "$OUT/tw_in.html" <<'HTML'
<div class="w-[160px] h-[80px] overflow-auto [container-type:scroll-state]">
  <div class="h-[240px]">
    <div class="sticky top-0 h-[24px] [container-type:scroll-state]">
      <div class="h-[16px] bg-slate-400 stuck-top:bg-emerald-500"></div>
    </div>
    <div class="h-[16px] bg-slate-400 sc-bot:bg-blue-600 sc-top:bg-amber-500"></div>
  </div>
</div>
HTML

cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
@custom-variant stuck-top (@container scroll-state(stuck: top));
@custom-variant sc-bot (@container scroll-state(scrollable: bottom));
@custom-variant sc-top (@container scroll-state(scrollable: top));
EOF
"$TW" -i "$OUT/tw_in.css" -o "$OUT/m8t_tw4.css" --minify
"$CLI" compile-lpcss "$OUT/m8t_tw4.css" "$OUT/m8t_tw4.lpcss"

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8t_scroll_state_test.c"
  "$L/lpcss_native.c"
  "$L/layout_native.c"
  "$L/lp_native_pure.c"
  "$L/lp2_wire_native.c"
  "$N/native_text.c"
  "$N/json_mini.c"
)
INCS=("-I$L" "-I$N" "-I$L/tests")

echo "[M8t] Compiling & running with GCC (-std=c11 -Wall -Wextra -Werror)..."
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8t_gcc" -lm
"$OUT/m8t_gcc" "$OUT/m8t_cases.lpcss" "$OUT/m8t_tw4.lpcss"

echo "[M8t] Compiling & running with Clang (-std=c11 -Wall -Wextra -Werror)..."
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8t_clang" -lm
"$OUT/m8t_clang" "$OUT/m8t_cases.lpcss" "$OUT/m8t_tw4.lpcss"

echo "[M8t] Compiling & running with GCC ASan+LSan+UBSan..."
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer \
  -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8t_asan" -lm
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$OUT/m8t_asan" "$OUT/m8t_cases.lpcss" "$OUT/m8t_tw4.lpcss"

echo "[M8t] ALL UNIT + LAYOUT + WIRE + TW4 TESTS PASSED (GCC, Clang, GCC ASan+LSan+UBSan)."
