#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:?Supply a fresh disk-backed task directory under /home/ubuntu/.cache/lakeport/tasks}
TW_LPCSS=${2:-}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use the disk-backed Lakeport task directory' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/obj-plain" "$TASK/obj-san"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"

cat >"$TASK/m4-spec.css" <<'CSS'
.all-ten {
  filter: blur(4px) brightness(130%) contrast(1.5) grayscale(75%) hue-rotate(90deg) invert(0.8) opacity(50%) saturate(200%) sepia(60%) drop-shadow(4px -2px 6px rgba(255, 0, 0, 0.5));
}
.defaults-and-clamp {
  filter: blur() brightness() contrast() grayscale() hue-rotate() invert(150%) opacity(250%) saturate() sepia(3);
}
.angles-and-shadow {
  color: #123456;
  filter: hue-rotate(0.25turn) hue-rotate(3.14159265rad) hue-rotate(100grad) hue-rotate(calc(1deg * -45)) hue-rotate(0) drop-shadow(blue 3px 5px) drop-shadow(2px 4px 8px);
}
.webkit-bd-only {
  -webkit-backdrop-filter: blur(12px);
}
.webkit-bd-override {
  -webkit-backdrop-filter: blur(12px);
  backdrop-filter: blur(6px) saturate(180%);
}
.supports-probe {
  color: #111111;
  background-color: #222222;
  border-top-color: #333333;
  border-bottom-color: #444444;
  border-left-color: #555555;
}
@supports (filter: blur(4px)) {
  .supports-probe { color: #008000; }
}
@supports (backdrop-filter: blur(8px)) {
  .supports-probe { background-color: #0000ff; }
}
@supports (-webkit-backdrop-filter: saturate(1.5)) {
  .supports-probe { border-top-color: #ff00ff; }
}
@supports (filter: blur(-2px)) {
  .supports-probe { border-bottom-color: #ff0000; }
}
@supports (backdrop-filter: bogus(1px)) {
  .supports-probe { border-left-color: #ff0000; }
}
.filter-parent {
  filter: blur(5px);
}
.filter-inherit {
  filter: inherit;
}
.filter-none {
  filter: none;
}
.bad-neg-blur { filter: blur(-4px); }
.bad-neg-brightness { filter: brightness(-0.5); }
.bad-unknown-fn { filter: bogus(10px); }
.bad-shadow-4len { filter: drop-shadow(1px 2px 3px 4px red); }
.bad-shadow-neg-blur { filter: drop-shadow(1px 2px -3px red); }
.bad-shadow-empty { filter: drop-shadow(); }
CSS

"$CLI" compile-lpcss "$TASK/m4-spec.css" "$TASK/m4-spec.lpcss" >"$TASK/compile-spec.log" 2>&1

PLAIN_FLAGS=(-std=c11 -O2 -Wall -Wextra -Werror -pthread)
for source in "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp2_wire_native.c" "$L/lp_native_pure.c" "$N/native_text.c" "$N/json_mini.c"; do
  gcc "${PLAIN_FLAGS[@]}" -c "$source" -o "$TASK/obj-plain/$(basename "$source" .c).o"
done
gcc "${PLAIN_FLAGS[@]}" "$L/tests/css_m4_filter_test.c" "$TASK/obj-plain/"*.o -lm -o "$TASK/test-plain"

SAN_FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -pthread)
for source in "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp2_wire_native.c" "$L/lp_native_pure.c" "$N/native_text.c" "$N/json_mini.c"; do
  gcc "${SAN_FLAGS[@]}" -c "$source" -o "$TASK/obj-san/$(basename "$source" .c).o"
done
gcc "${SAN_FLAGS[@]}" "$L/tests/css_m4_filter_test.c" "$TASK/obj-san/"*.o -lm -o "$TASK/test-san"

if [[ -n "$TW_LPCSS" ]]; then
  "$TASK/test-plain" "$TASK/m4-spec.lpcss" "$TW_LPCSS" >"$TASK/plain.log" 2>"$TASK/plain.err"
  ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    "$TASK/test-san" "$TASK/m4-spec.lpcss" "$TW_LPCSS" >"$TASK/san.log" 2>"$TASK/san.err"
else
  "$TASK/test-plain" "$TASK/m4-spec.lpcss" >"$TASK/plain.log" 2>"$TASK/plain.err"
  ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    "$TASK/test-san" "$TASK/m4-spec.lpcss" >"$TASK/san.log" 2>"$TASK/san.err"
fi

echo "PLAIN: $(tail -n 1 "$TASK/plain.log")"
echo "SAN:   $(tail -n 1 "$TASK/san.log")"
