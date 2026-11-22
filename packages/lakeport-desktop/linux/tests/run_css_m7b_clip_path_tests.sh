#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m7b-clip-path-v1/unit-run}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"

cat >"$TASK/unit.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.root { font-size: 16px; width: 800px; height: 1200px; position: relative; }

.s-inset         { width: 100px; height: 100px; clip-path: inset(10px 20px 30px 40px); }
.s-inset-round   { width: 100px; height: 100px; clip-path: inset(8px round 10px 20px / 5px 15px); }
.s-rect          { width: 100px; height: 100px; clip-path: rect(auto 80% 70% auto round 8px); }
.s-xywh          { width: 100px; height: 100px; clip-path: xywh(10px 20px 60% 50% round 10px); }
.s-circle-at     { width: 100px; height: 100px; clip-path: circle(40px at 30% 40%); }
.s-circle-closest { width: 100px; height: 100px; clip-path: circle(closest-side at right 10px bottom 15px); }
.s-ellipse       { width: 100px; height: 100px; clip-path: ellipse(40% 25% at left 20px top 30px); }
.s-poly-diamond  { width: 100px; height: 100px; clip-path: polygon(50% 0%, 100% 50%, 50% 100%, 0% 50%); }
.s-poly-star-eo  { width: 100px; height: 100px; clip-path: polygon(evenodd, 50% 5%, 20% 95%, 95% 35%, 5% 35%, 80% 95%); }
.s-poly-star-nz  { width: 100px; height: 100px; clip-path: polygon(nonzero, 50% 5%, 20% 95%, 95% 35%, 5% 35%, 80% 95%); }
.s-path-donut    { width: 100px; height: 100px; clip-path: path(evenodd, "M 0 0 H 100 V 100 H 0 Z M 25 25 H 75 V 75 H 25 Z"); }
.s-path-arc      { width: 100px; height: 100px; clip-path: path("M 10 50 A 40 40 0 1 0 90 50 Q 50 10 10 50 Z"); }
.s-box-padding   { width: 100px; height: 100px; clip-path: padding-box; }
.s-box-content   { width: 100px; height: 100px; clip-path: content-box; }
.s-box-margin    { width: 100px; height: 100px; clip-path: margin-box; }
.s-box-combo     { width: 100px; height: 100px; clip-path: content-box circle(50%); }
.s-webkit-alias  { width: 100px; height: 100px; -webkit-clip-path: circle(25px); }
.s-empty-clip    { width: 100px; height: 100px; clip-path: circle(0px); }

.s-invalid-clip {
  clip-path: circle(-10px);
  clip-path: xywh(0px 0px -5px 10px);
  clip-path: polygon();
  clip-path: path(M 0 0 L 10 10);
  clip-path: bogus-box;
  transform-box: bogus-box;
  will-change: all;
  will-change: none;
  will-change: auto, transform;
  will-change: will-change;
}

.kw-parent {
  clip-path: polygon(0% 0%, 100% 0%, 50% 100%);
  transform-box: content-box;
  will-change: transform;
}
.kw-inherit { clip-path: inherit; transform-box: inherit; will-change: inherit; }
.kw-initial { clip-path: circle(20px); clip-path: initial; transform-box: border-box; transform-box: initial; will-change: opacity; will-change: initial; }
.kw-unset   { clip-path: circle(20px); clip-path: unset; transform-box: border-box; transform-box: unset; will-change: opacity; will-change: unset; }

.supports-probe { opacity: 0.1; }
@supports (clip-path: circle(50%)) and (-webkit-clip-path: inset(10px round 8px)) and (clip-path: path(evenodd, "M 0 0 L 10 10 Z")) and (clip-path: rect(auto 80% 70% auto)) and (clip-path: xywh(10px 20px 60% 50%)) and (clip-path: padding-box) and (transform-box: content-box) and (will-change: transform, opacity) {
  .supports-probe { opacity: 0.88; }
}
@supports (clip-path: circle(-5px)) { .supports-probe { opacity: 0.05; } }
@supports (transform-box: bogus) { .supports-probe { opacity: 0.05; } }
@supports (will-change: all) { .supports-probe { opacity: 0.05; } }
@supports (will-change: auto, transform) { .supports-probe { opacity: 0.05; } }

.tb-border  { width: 200px; height: 100px; border: 10px solid #000; padding: 10px 10px 10px 30px; transform-box: border-box;  transform-origin: 50% 50%; transform: translateX(50%); }
.tb-content { width: 200px; height: 100px; border: 10px solid #000; padding: 10px 10px 10px 30px; transform-box: content-box; transform-origin: 50% 50%; transform: translateX(50%); }
.tb-fill    { width: 100px; height: 100px; transform-box: fill-box; }
.tb-stroke  { width: 100px; height: 100px; transform-box: stroke-box; }
.tb-view    { width: 100px; height: 100px; transform-box: view-box; }

.wc-transform { position: absolute; left: 120px; top: 80px; width: 120px; height: 80px; will-change: transform; }
.wc-opacity   { position: absolute; left: 260px; top: 80px; width: 120px; height: 80px; will-change: opacity; }
.wc-fixed-child { position: fixed; left: 10px; top: 10px; width: 30px; height: 30px; }
.wc-multi     { will-change: scroll-position, contents, filter, clip-path; }
.wc-invalid   { will-change: auto, opacity; will-change: none; will-change: all; will-change: will-change; }

.hit-arena { position: absolute; left: 0px; top: 500px; width: 600px; height: 300px; }
.hit-circle      { position: absolute; left: 0px;   top: 0px;   width: 100px; height: 100px; clip-path: circle(40px at 50px 50px); }
.hit-star-eo     { position: absolute; left: 120px; top: 0px;   width: 100px; height: 100px; clip-path: polygon(evenodd, 50% 5%, 20% 95%, 95% 35%, 5% 35%, 80% 95%); }
.hit-star-nz     { position: absolute; left: 240px; top: 0px;   width: 100px; height: 100px; clip-path: polygon(nonzero, 50% 5%, 20% 95%, 95% 35%, 5% 35%, 80% 95%); }
.hit-donut       { position: absolute; left: 360px; top: 0px;   width: 100px; height: 100px; clip-path: path(evenodd, "M 0 0 H 100 V 100 H 0 Z M 25 25 H 75 V 75 H 25 Z"); }
.hit-parent-clip { position: absolute; left: 0px;   top: 120px; width: 100px; height: 100px; clip-path: circle(35px at 50px 50px); }
.hit-child-overflow { position: absolute; left: 0px; top: 0px; width: 100px; height: 100px; }
.hit-inset-round { position: absolute; left: 120px; top: 120px; width: 100px; height: 100px; clip-path: inset(10px round 30px); }
.hit-empty       { position: absolute; left: 240px; top: 120px; width: 100px; height: 100px; clip-path: circle(0px); }
CSS

"$CLI" compile-lpcss "$TASK/unit.css" "$TASK/unit.lpcss" >"$TASK/unit-compile.log" 2>&1

TW_BIN="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_LPCSS=""
if [ -x "$TW_BIN" ]; then
  cat >"$TASK/tw_in.html" <<'HTML'
<div class="w-full will-change-auto will-change-scroll will-change-contents will-change-transform [clip-path:circle(40%_at_50%_50%)] [clip-path:polygon(50%_0%,100%_100%,0%_100%)] [clip-path:inset(10px_round_12px)] [transform-box:content-box]"></div>
HTML
  cat >"$TASK/tw_in.css" <<'CSS'
@import "tailwindcss" source(none);
@source "./tw_in.html";
CSS
  NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw_m7b.css" --minify >"$TASK/tw.log" 2>&1
  "$CLI" compile-lpcss "$TASK/tw_m7b.css" "$TASK/tw_m7b.lpcss" >"$TASK/tw-compile.log" 2>&1
  TW_LPCSS="$TASK/tw_m7b.lpcss"
fi

PANGO_CFLAGS=$(pkg-config --cflags pangocairo pangoft2 pango cairo)
PANGO_LIBS=$(pkg-config --libs pangocairo pangoft2 pango cairo)
SRCS=(
  "$L/tests/css_m7b_clip_path_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

echo "=== M7b plain (-O2 -Wall -Wextra -Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m7b_test"
"$TASK/build/m7b_test" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "=== M7b ASan + UBSan ==="
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m7b_test_asan"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m7b_test_asan" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "M7B_UNIT_AND_TW4_GREEN"
