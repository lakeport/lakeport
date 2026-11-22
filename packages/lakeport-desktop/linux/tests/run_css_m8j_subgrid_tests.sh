#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8J_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8j-subgrid-v1}"
CLI="${M8J_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/subgrid_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.stage { width: 800px; }

/* P1: Fixed parent tracks + subgrid MBP eating into outer tracks */
.p1-grid { display: grid; grid-template-columns: 60px 100px 80px; column-gap: 10px; width: 260px; }
.p1-sub {
  display: grid; grid-column: 1 / -1; grid-template-columns: subgrid;
  margin-left: 4px; margin-right: 6px;
  border-left: 2px solid #000; border-right: 4px solid #000;
  padding-left: 10px; padding-right: 8px;
}
.p1-a, .p1-b, .p1-c { height: 24px; }

/* P2: Auto parent tracks + subgrid intrinsic contribution + MBP */
.p2-grid { display: grid; grid-template-columns: auto auto 1fr; column-gap: 10px; width: 300px; }
.p2-sub { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; padding-left: 20px; padding-right: 10px; }
.p2-a { width: 40px; height: 24px; }
.p2-b { width: 50px; height: 24px; }
.p2-c { height: 24px; }

/* P3: Subgrid column-gap override (0px and 24px vs parent 16px) */
.p3-grid { display: grid; grid-template-columns: 60px 60px 60px; column-gap: 16px; width: 212px; }
.p3-sub0 { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; column-gap: 0px; }
.p3-sub24 { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; column-gap: 24px; }
.p3-cell { height: 20px; }

/* P4: Both-axes subgrid */
.p4-grid { display: grid; grid-template-columns: 100px 100px; grid-template-rows: 30px 40px; gap: 10px; width: 210px; }
.p4-sub { display: grid; grid-column: 1 / -1; grid-row: 1 / -1; grid-template-columns: subgrid; grid-template-rows: subgrid; }
.p4-cell { background-color: #38bdf8; }

/* P5: Row subgrid card alignment + vertical padding */
.p5-grid { display: grid; grid-template-columns: 120px 120px; column-gap: 10px; row-gap: 8px; width: 250px; }
.p5-card { display: grid; grid-row: span 3; grid-template-rows: subgrid; padding: 6px 8px 10px 8px; }
.p5-h20 { height: 20px; }
.p5-h26 { height: 26px; }
.p5-h30 { height: 30px; }
.p5-h50 { height: 50px; }
.p5-h18 { height: 18px; }

/* P6: Clamping in 2-col subgrid */
.p6-grid { display: grid; grid-template-columns: 60px 60px; width: 120px; }
.p6-sub { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; }
.p6-c3 { grid-column: 3; height: 20px; }
.p6-s3 { grid-column: span 3; height: 20px; }
.p6-full { grid-column: 1 / -1; height: 20px; }

/* P7: Named lines (inherited + local + repeat(auto-fill, [x]) + auto-placed span 1) */
.p7-grid { display: grid; grid-template-columns: [p-start] 60px [p-mid] 80px [p-end] 70px [p-last]; column-gap: 10px; width: 230px; }
.p7-sub-named { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid [s-a] [s-b] [s-c] [s-d]; }
.p7-by-parent { grid-column: p-mid / p-last; height: 20px; }
.p7-by-local { grid-column: s-a / s-c; height: 20px; }
.p7-sub-autofill { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid repeat(auto-fill, [x]); }
.p7-x2-x3 { grid-column: x 2 / x 3; height: 20px; }
.p7-auto-sub { display: grid; grid-template-columns: subgrid [x1] [x2] [x3]; height: 20px; }

/* P8: Nested depth-2 subgrid */
.p8-auto-grid { display: grid; grid-template-columns: auto auto auto; width: 140px; }
.p8-fixed-grid { display: grid; grid-template-columns: 50px 50px 50px; width: 150px; }
.p8-mid { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; padding-left: 6px; padding-right: 6px; }
.p8-inner { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; padding-left: 4px; padding-right: 4px; }
.p8-i1 { width: 50px; height: 20px; }
.p8-i2 { width: 40px; height: 20px; }
.p8-i3 { width: 30px; height: 20px; }
.p8-cell { height: 20px; }

/* P9: overflow:hidden (keeps), contain:layout (disables), contain:size (keeps tracks, suppresses contrib), non-grid parent */
.p9-grid { display: grid; grid-template-columns: 60px 100px; column-gap: 10px; width: 170px; }
.p9-ovf { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; overflow: hidden; }
.p9-clayout { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; contain: layout; }
.p9-cell { height: 20px; }

.p9-csize-grid { display: grid; grid-template-columns: auto 1fr; width: 200px; }
.p9-csize-sub { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; contain: size; height: 24px; }
.p9-wide100 { width: 100px; height: 20px; }
.p9-ref20 { width: 20px; height: 20px; }

.p9-block-parent { display: block; width: 200px; }
.p9-orphan-sub { display: grid; grid-template-columns: subgrid; }

/* P10: @supports + inherit/initial */
.p10-sup-ok, .p10-sup-names, .p10-sup-auto, .p10-sup-bad1, .p10-sup-bad2 {
  background-color: #cbd5e1; width: 20px; height: 20px;
}
@supports (grid-template-columns: subgrid) { .p10-sup-ok { background-color: #22c55e; } }
@supports (grid-template-columns: subgrid [a] [b]) { .p10-sup-names { background-color: #22c55e; } }
@supports (grid-template-rows: subgrid repeat(auto-fill, [r])) { .p10-sup-auto { background-color: #22c55e; } }
@supports (grid-template-columns: subgrid 1fr) { .p10-sup-bad1 { background-color: #ef4444; } }
@supports (grid-template-columns: subgrid repeat(auto-fit, [a])) { .p10-sup-bad2 { background-color: #ef4444; } }

.p10-inh-parent { display: grid; grid-template-columns: subgrid [a] [b]; }
.p10-inh-child { display: grid; grid-template-columns: inherit; }
.p10-init-child { display: grid; grid-template-columns: initial; }
.p10-invalid-keep { display: grid; grid-template-columns: subgrid; }
CSS

cat > "$OUT/invalid_keep.css" <<'CSS'
.bad-keep {
  display: grid;
  grid-template-columns: subgrid [a] [b];
  grid-template-columns: subgrid 1fr;
}
CSS

"$CLI" compile-lpcss "$OUT/subgrid_cases.css" "$OUT/subgrid_cases.lpcss"
"$CLI" compile-lpcss "$OUT/invalid_keep.css" "$OUT/invalid_keep.lpcss"

cat > "$OUT/tw_in.html" <<'HTML'
<div class="w-[320px] grid grid-cols-3 gap-4">
  <div class="col-span-3 grid grid-cols-subgrid">
    <div class="h-8 bg-emerald-500"></div>
    <div class="col-span-2 h-8 bg-sky-500"></div>
  </div>
  <div class="col-span-3 grid grid-cols-2 gap-4">
    <div class="row-span-2 grid grid-rows-subgrid p-2">
      <div class="h-12 bg-amber-500"></div>
      <div class="h-6 bg-indigo-500"></div>
    </div>
    <div class="row-span-2 grid grid-rows-subgrid p-2">
      <div class="h-6 bg-amber-500"></div>
      <div class="h-10 bg-indigo-500"></div>
    </div>
  </div>
</div>
HTML

cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
EOF
"$TW" -i "$OUT/tw_in.css" -o "$OUT/tw_out.css" --minify
"$CLI" compile-lpcss "$OUT/tw_out.css" "$OUT/tw_out.lpcss"

SRCS=(
  "$ROOT/packages/lakeport-desktop/linux/tests/css_m8j_subgrid_test.c"
  "$ROOT/packages/lakeport-host/native/native_text.c"
  "$ROOT/packages/lakeport-desktop/linux/lpcss_native.c"
  "$ROOT/packages/lakeport-desktop/linux/lp_native_pure.c"
  "$ROOT/packages/lakeport-desktop/linux/lp2_wire_native.c"
)

echo "[M8j] Compiling & running plain (-O2 -Wall -Wextra -Werror)..."
cc -std=c11 -O2 -Wall -Wextra -Werror "${SRCS[@]}" -lm -o "$OUT/m8j_plain"
"$OUT/m8j_plain" "$OUT/subgrid_cases.lpcss" "$OUT/invalid_keep.lpcss" "$OUT/tw_out.lpcss"

echo "[M8j] Compiling & running ASan/LSan/UBSan..."
cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer -Wall -Wextra -Werror "${SRCS[@]}" -lm -o "$OUT/m8j_asan"
ASAN_OPTIONS=detect_leaks=1 "$OUT/m8j_asan" "$OUT/subgrid_cases.lpcss" "$OUT/invalid_keep.lpcss" "$OUT/tw_out.lpcss"
