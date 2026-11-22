#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m8a-contain-zoom-bg-v1/unit-run}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"

cat >"$TASK/unit.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.root { font-size: 16px; width: 800px; height: 1200px; font-family: "DejaVu Sans", sans-serif; }

.c-size {
  contain: size;
  padding: 8px;
  border: 2px solid #334155;
}
.tall-child { width: 100px; height: 80px; }

.c-inline-size {
  display: inline-block;
  contain: inline-size;
  padding: 6px;
  border: 2px solid #0f766e;
}
.wide-tall-child { width: 120px; height: 80px; }

.c-paint {
  contain: paint;
  border: 2px solid #dc2626;
  width: 240px;
}
.c-layout {
  contain: layout;
  border: 2px solid #2563eb;
  width: 240px;
}
.fl-box { float: left; width: 60px; height: 50px; }
.fixed-child { position: fixed; left: 10px; top: 12px; width: 30px; height: 20px; }
.abs-child { position: absolute; left: 16px; top: 18px; width: 30px; height: 20px; }

.c-content { contain: content; }
.c-strict  { contain: strict; }
.c-multi   { contain: inline-size layout style; }

.z-150   { zoom: 1.5; width: 100px; height: 40px; border: 2px solid #000; }
.z-50pct { zoom: 50%; width: 100px; height: 40px; }
.z-zero  { zoom: 0;   width: 100px; height: 40px; }
.z-calc  { zoom: calc(1 + 0.25); width: 100px; height: 40px; }

.z-parent-2 { zoom: 2; width: 200px; }
.z-child-default { width: 50px; height: 20px; }
.z-child-half { zoom: 0.5; font-size: inherit; width: 50px; height: 20px; }
.z-child-units {
  width: 50%;
  height: 2em;
  padding-left: 2rem;
  border-top: thin solid #000;
}

.z-inh-parent {
  letter-spacing: 2px;
  line-height: 20px;
  text-indent: 10px;
}
.z-inh-child { zoom: 1.5; }

.m8a-props-parent {
  background-attachment: fixed, local, scroll;
  box-decoration-break: clone;
  mask-type: alpha;
  forced-color-adjust: none;
  -webkit-font-smoothing: antialiased;
  -moz-osx-font-smoothing: grayscale;
  text-size-adjust: 100%;
  -webkit-tap-highlight-color: rgba(0, 0, 0, 0.2);
}
.m8a-props-child { width: 40px; height: 20px; }

.m8a-aliases {
  -webkit-box-decoration-break: clone;
  -webkit-text-size-adjust: none;
  -webkit-text-decoration: underline wavy #ef4444;
}

.bg-attach-shorthand {
  background: linear-gradient(180deg, #ff0000, #0000ff) no-repeat fixed;
}

.m8a-invalid {
  contain: size inline-size;
  zoom: -1;
  background-attachment: sticky;
  box-decoration-break: split;
  mask-type: opacity;
  forced-color-adjust: always;
  -webkit-font-smoothing: crisp;
  -moz-osx-font-smoothing: subpixel;
  text-size-adjust: -10%;
  -webkit-tap-highlight-color: notacolor;
}

.supports-probe { opacity: 0.1; }
@supports (contain: strict)
      and (contain: content)
      and (contain: inline-size layout paint)
      and (zoom: 1.5)
      and (zoom: 50%)
      and (zoom: normal)
      and (background-attachment: fixed, local, scroll)
      and (box-decoration-break: clone)
      and (-webkit-box-decoration-break: clone)
      and (-webkit-text-decoration: underline)
      and (mask-type: alpha)
      and (forced-color-adjust: none)
      and (-webkit-font-smoothing: antialiased)
      and (-moz-osx-font-smoothing: grayscale)
      and (text-size-adjust: 100%)
      and (-webkit-text-size-adjust: 100%)
      and (-webkit-tap-highlight-color: transparent) {
  .supports-probe { opacity: 0.93; }
}
@supports (contain: size inline-size) { .supports-probe { opacity: 0.05; } }
@supports (contain: strict layout) { .supports-probe { opacity: 0.05; } }
@supports (zoom: -1) { .supports-probe { opacity: 0.05; } }
@supports (background-attachment: sticky) { .supports-probe { opacity: 0.05; } }
@supports (box-decoration-break: split) { .supports-probe { opacity: 0.05; } }
@supports (mask-type: opacity) { .supports-probe { opacity: 0.05; } }
@supports (forced-color-adjust: always) { .supports-probe { opacity: 0.05; } }
@supports (-webkit-font-smoothing: crisp) { .supports-probe { opacity: 0.05; } }
@supports (-moz-osx-font-smoothing: subpixel) { .supports-probe { opacity: 0.05; } }
@supports (text-size-adjust: -10%) { .supports-probe { opacity: 0.05; } }
CSS

"$CLI" compile-lpcss "$TASK/unit.css" "$TASK/unit.lpcss" >"$TASK/unit-compile.log" 2>&1

TW_BIN="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_LPCSS=""
if [ -x "$TW_BIN" ]; then
  cat >"$TASK/tw_in.html" <<'HTML'
<div class="contain-none contain-content contain-strict contain-size contain-inline-size contain-layout contain-style contain-paint bg-fixed bg-local bg-scroll box-decoration-clone box-decoration-slice mask-type-alpha mask-type-luminance forced-color-adjust-none forced-color-adjust-auto antialiased subpixel-antialiased [zoom:1.5] [-webkit-text-decoration:underline]"></div>
HTML
  cat >"$TASK/tw_in.css" <<'CSS'
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
CSS
  NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw_m8a.css" --minify >"$TASK/tw.log" 2>&1
  "$CLI" compile-lpcss "$TASK/tw_m8a.css" "$TASK/tw_m8a.lpcss" >"$TASK/tw-compile.log" 2>&1
  TW_LPCSS="$TASK/tw_m8a.lpcss"
fi

PANGO_CFLAGS=$(pkg-config --cflags pangocairo pangoft2 pango cairo)
PANGO_LIBS=$(pkg-config --libs pangocairo pangoft2 pango cairo)
SRCS=(
  "$L/tests/css_m8a_contain_zoom_bg_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

echo "=== M8a plain (-O2 -Wall -Wextra -Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m8a_test"
"$TASK/build/m8a_test" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "=== M8a ASan + UBSan ==="
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m8a_test_asan"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m8a_test_asan" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "M8A_UNIT_AND_TW4_GREEN"
