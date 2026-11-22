#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m7d-scroll-v1/unit-run}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"

cat >"$TASK/unit.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.root { font-size: 16px; width: 800px; height: 1200px; font-family: "DejaVu Sans", sans-serif; }

.sb-parent {
  direction: rtl;
  scrollbar-width: thin;
  scrollbar-color: #1d4ed8 #e2e8f0;
  scrollbar-gutter: both-edges stable;
  overscroll-behavior: contain none;
  scroll-behavior: smooth;
  scroll-snap-type: both mandatory;
}
.sb-child { width: 100px; }
.sb-initial {
  direction: initial;
  scrollbar-width: initial;
  scrollbar-color: initial;
  scrollbar-gutter: initial;
}
.sb-curcolor {
  color: #dc2626;
  scrollbar-color: currentcolor #f1f5f9;
}
.sb-light-dark {
  color-scheme: light;
  scrollbar-color: light-dark(#112233, #445566) light-dark(#eeeeee, #222222);
}
.sb-invalid {
  scrollbar-width: thick;
  scrollbar-color: #ff0000;
  scrollbar-gutter: both-edges;
  overscroll-behavior: bounce;
  scroll-behavior: instant;
}

.snap-shorthands {
  scroll-snap-align: start end;
  scroll-snap-stop: always;
  scroll-margin: -4px 8px 12px 16px;
  scroll-padding: 10px 10% auto 20px;
}
.snap-logical {
  overscroll-behavior-inline: none;
  overscroll-behavior-block: contain;
  scroll-margin-inline-start: 6px;
  scroll-margin-inline-end: 14px;
  scroll-margin-block-start: 3px;
  scroll-margin-block-end: 9px;
  scroll-padding-inline: 5px 15px;
}
.snap-invalid {
  scroll-snap-type: mandatory;
  scroll-snap-align: left;
  scroll-snap-stop: never;
  scroll-margin-top: 10%;
  scroll-padding-top: -5px;
}

.supports-probe { opacity: 0.1; }
@supports (scrollbar-width: thin) and (scrollbar-width: none)
      and (scrollbar-color: #1d4ed8 #e2e8f0)
      and (scrollbar-gutter: stable) and (scrollbar-gutter: stable both-edges)
      and (overscroll-behavior: contain none) and (overscroll-behavior-y: none)
      and (scroll-behavior: smooth)
      and (scroll-snap-type: x mandatory) and (scroll-snap-type: both proximity)
      and (scroll-snap-align: start end) and (scroll-snap-stop: always)
      and (scroll-margin: -4px 8px) and (scroll-padding: 10px 20%) {
  .supports-probe { opacity: 0.91; }
}
@supports (scrollbar-width: thick) { .supports-probe { opacity: 0.05; } }
@supports (scrollbar-color: red) { .supports-probe { opacity: 0.05; } }
@supports (scrollbar-gutter: both-edges) { .supports-probe { opacity: 0.05; } }
@supports (scroll-snap-type: mandatory) { .supports-probe { opacity: 0.05; } }
@supports (scroll-margin-top: 10%) { .supports-probe { opacity: 0.05; } }
@supports (scroll-padding-top: -4px) { .supports-probe { opacity: 0.05; } }

/* Scrollbar gutter layout tests */
.box-gutter-ltr     { width: 200px; height: 60px; overflow-y: auto; scrollbar-gutter: stable; }
.box-gutter-rtl     { width: 200px; height: 60px; overflow-y: auto; scrollbar-gutter: stable; direction: rtl; }
.box-gutter-both    { width: 200px; height: 60px; overflow-y: auto; scrollbar-gutter: stable both-edges; }
.box-gutter-thin    { width: 200px; height: 60px; overflow-y: auto; scrollbar-gutter: stable; scrollbar-width: thin; }
.box-gutter-none    { width: 200px; height: 60px; overflow-y: auto; scrollbar-gutter: stable; scrollbar-width: none; }
.box-gutter-hidden  { width: 200px; height: 60px; overflow: hidden; scrollbar-gutter: stable; }
.box-gutter-visible { width: 200px; height: 60px; overflow: visible; scrollbar-gutter: stable; }
.box-gutter-clip    { width: 200px; height: 60px; overflow: clip; scrollbar-gutter: stable; }
.fill-w             { width: 100%; height: 20px; }

/* Chrome 156 verified exact scroll-snap math */
.snap-chrome-box {
  position: relative;
  width: 200px; height: 100px;
  overflow: auto;
  scrollbar-width: none;
  scroll-snap-type: both mandatory;
  scroll-padding: 10px 20px 30px 40px;
}
.snap-chrome-canvas { position: relative; width: 600px; height: 400px; }
.snap-chrome-target {
  position: absolute;
  left: 150px; top: 120px; width: 100px; height: 80px;
  scroll-snap-align: start end;
  scroll-margin: 5px 10px 15px 20px;
}

/* Overscroll chaining tests */
.os-outer-auto, .os-outer-contain, .os-outer-none {
  width: 200px; height: 100px; overflow-y: auto;
}
.os-inner-auto    { width: 180px; height: 60px; overflow-y: auto; overscroll-behavior-y: auto; }
.os-inner-contain { width: 180px; height: 60px; overflow-y: auto; overscroll-behavior-y: contain; }
.os-inner-none    { width: 180px; height: 60px; overflow-y: auto; overscroll-behavior-y: none; }
.os-tall          { width: 100%; height: 300px; }
CSS

"$CLI" compile-lpcss "$TASK/unit.css" "$TASK/unit.lpcss" >"$TASK/unit-compile.log" 2>&1

TW_BIN="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_LPCSS=""
if [ -x "$TW_BIN" ]; then
  cat >"$TASK/tw_in.html" <<'HTML'
<div class="scroll-auto scroll-smooth overscroll-auto overscroll-contain overscroll-none overscroll-x-contain overscroll-y-none snap-none snap-x snap-y snap-both snap-mandatory snap-proximity snap-start snap-end snap-center snap-align-none snap-normal snap-always scroll-m-4 -scroll-m-2 scroll-mx-3 scroll-my-2 scroll-ms-5 scroll-me-6 scroll-mt-1 scroll-mr-2 scroll-mb-3 scroll-ml-4 scroll-p-4 scroll-px-6 scroll-py-2 scroll-ps-3 scroll-pe-5 scroll-pt-1 scroll-pr-2 scroll-pb-3 scroll-pl-4 [scrollbar-width:thin] [scrollbar-width:none] [scrollbar-color:#1d4ed8_#e2e8f0] [scrollbar-gutter:stable] [scrollbar-gutter:stable_both-edges]"></div>
HTML
  cat >"$TASK/tw_in.css" <<'CSS'
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
CSS
  NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw_m7d.css" --minify >"$TASK/tw.log" 2>&1
  "$CLI" compile-lpcss "$TASK/tw_m7d.css" "$TASK/tw_m7d.lpcss" >"$TASK/tw-compile.log" 2>&1
  TW_LPCSS="$TASK/tw_m7d.lpcss"
fi

PANGO_CFLAGS=$(pkg-config --cflags pangocairo pangoft2 pango cairo)
PANGO_LIBS=$(pkg-config --libs pangocairo pangoft2 pango cairo)
SRCS=(
  "$L/tests/css_m7d_scroll_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

echo "=== M7d plain (-O2 -Wall -Wextra -Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m7d_test"
"$TASK/build/m7d_test" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "=== M7d ASan + UBSan ==="
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m7d_test_asan"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m7d_test_asan" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "M7D_UNIT_AND_TW4_GREEN"
