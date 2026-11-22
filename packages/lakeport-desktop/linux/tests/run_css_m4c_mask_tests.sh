#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:?Supply a disk-backed task directory under /home/ubuntu/.cache/lakeport/tasks}
TW_LPCSS=${2:-}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/obj-plain" "$TASK/obj-san"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"

cat >"$TASK/m4c-spec.css" <<'CSS'
.m-multi {
  mask-image: linear-gradient(to right, black, transparent), radial-gradient(circle, black, transparent), conic-gradient(from 45deg, black, transparent);
  mask-mode: luminance, alpha;
  mask-repeat: no-repeat, space round;
  mask-position: right 10px bottom 5px, 50% 25%;
  mask-size: cover, 40px auto;
  mask-origin: content-box, padding-box;
  mask-clip: no-clip, border-box;
  mask-composite: intersect, subtract;
}
.m-short {
  mask: linear-gradient(to bottom, black, transparent) 50% 50% / contain no-repeat padding-box luminance exclude,
        url("icon.svg") content-box no-clip;
}
.m-webkit {
  -webkit-mask-image: repeating-linear-gradient(45deg, black 0px 8px, transparent 8px 16px);
  -webkit-mask-composite: source-in;
  -webkit-mask-source-type: luminance;
  -webkit-mask-repeat: no-repeat;
  -webkit-mask-size: cover;
  -webkit-mask-clip: content-box;
  -webkit-mask-position-x: 25%;
  -webkit-mask-position-y: 75%;
}
.m-none {
  mask-image: linear-gradient(black, transparent);
  mask-image: none;
}
.m-conic {
  mask-image: conic-gradient(from 0deg at 50% 50%, #ff0000 0deg 180deg, #0000ff 180deg 360deg);
}
.supports-probe {
  color: #111111;
  background-color: #222222;
  border-top-color: #333333;
  border-right-color: #383838;
  border-bottom-color: #444444;
  border-left-color: #555555;
}
@supports (mask-image: linear-gradient(black, transparent)) {
  .supports-probe { color: #008000; }
}
@supports (mask-composite: intersect) {
  .supports-probe { background-color: #0000ff; }
}
@supports (mask-mode: luminance) {
  .supports-probe { border-top-color: #ff00ff; }
}
@supports (-webkit-mask-composite: source-in) {
  .supports-probe { border-right-color: #008080; }
}
@supports (mask-mode: bogus) {
  .supports-probe { border-bottom-color: #ff0000; }
}
@supports (mask-composite: bogus) {
  .supports-probe { border-left-color: #ff0000; }
}
CSS

"$CLI" compile-lpcss "$TASK/m4c-spec.css" "$TASK/m4c-spec.lpcss" >"$TASK/compile-spec.log" 2>&1

if [ -z "$TW_LPCSS" ] && [ -x /home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss ]; then
  cat >"$TASK/tw-m4c.html" <<'HTML'
<div class="mask-b-from-50% mask-r-from-30% mask-t-from-20% mask-l-from-10%"></div>
<div class="mask-radial-from-50% mask-radial-to-80% mask-conic-from-50% mask-conic-to-80%"></div>
<div class="mask-b-from-20% mask-luminance mask-alpha mask-add mask-subtract mask-intersect mask-exclude"></div>
<div class="mask-no-repeat mask-repeat mask-repeat-space mask-repeat-round mask-cover mask-contain mask-center"></div>
<div class="mask-clip-padding mask-clip-content mask-clip-border mask-no-clip mask-origin-content mask-origin-padding mask-none"></div>
HTML
  printf '@import "tailwindcss";\n@source "%s/tw-m4c.html";\n' "$TASK" >"$TASK/tw-m4c-in.css"
  NODE_PATH=/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules \
    /home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss \
    -i "$TASK/tw-m4c-in.css" -o "$TASK/tw-m4c.css" --minify >"$TASK/tw-compile.log" 2>&1
  "$CLI" compile-lpcss "$TASK/tw-m4c.css" "$TASK/tw-m4c.lpcss" >"$TASK/tw-lpcss.log" 2>&1
  TW_LPCSS="$TASK/tw-m4c.lpcss"
fi

PLAIN_FLAGS=(-std=c11 -O2 -Wall -Wextra -Werror -pthread)
for source in "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp2_wire_native.c" "$L/lp_native_pure.c" "$N/native_text.c" "$N/json_mini.c"; do
  gcc "${PLAIN_FLAGS[@]}" -c "$source" -o "$TASK/obj-plain/$(basename "$source" .c).o"
done
gcc "${PLAIN_FLAGS[@]}" "$L/tests/css_m4c_mask_test.c" "$TASK/obj-plain/"*.o -lm -o "$TASK/test-plain"

SAN_FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -pthread)
for source in "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp2_wire_native.c" "$L/lp_native_pure.c" "$N/native_text.c" "$N/json_mini.c"; do
  gcc "${SAN_FLAGS[@]}" -c "$source" -o "$TASK/obj-san/$(basename "$source" .c).o"
done
gcc "${SAN_FLAGS[@]}" "$L/tests/css_m4c_mask_test.c" "$TASK/obj-san/"*.o -lm -o "$TASK/test-san"

"$TASK/test-plain" "$TASK/m4c-spec.lpcss" "$TW_LPCSS"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/test-san" "$TASK/m4c-spec.lpcss" "$TW_LPCSS"
echo "M4c unit+ASan+UBSan+LSan+TailwindV4 GREEN"
