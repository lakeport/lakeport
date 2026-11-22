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

cat >"$TASK/m4b-spec.css" <<'CSS'
.all-3d {
  transform: perspective(500px) translate3d(10px, 20px, 30px) translateZ(-15px) scale3d(2, 1.5, 0.5) scaleZ(3) rotateX(30deg) rotateY(45deg) rotateZ(0.25turn) rotate3d(1, 2, 3, 60deg) skew(15deg, -10deg);
}
.matrices-and-persp {
  transform: matrix(1, 0.5, -0.5, 1, 12, 24) matrix3d(1,0,0,0, 0,1,0,0, 0,0,1,-0.002, 0,0,5,1) perspective(0px) perspective(none);
}
.indiv-3d {
  translate: 10px 20px 30px;
  rotate: y 45deg;
  scale: 2 3 4;
}
.scene-3d {
  perspective: 600px;
  perspective-origin: 20% 80%;
  transform-style: preserve-3d;
  backface-visibility: hidden;
  transform-origin: 50% 50% -25px;
}
.webkit-aliases {
  -webkit-perspective: 450px;
  -webkit-transform-style: preserve-3d;
  -webkit-backface-visibility: hidden;
  -webkit-transform-origin: 50% 50% 12px;
}
.invalid-stuff {
  perspective: -100px;
  transform-origin: 10px 20px 30%;
  transform: perspective(-50px);
}
.supports-probe {
  color: #111111;
  background-color: #222222;
  border-top-color: #333333;
  border-bottom-color: #444444;
  border-left-color: #555555;
}
@supports (transform-style: preserve-3d) {
  .supports-probe { color: #008000; }
}
@supports (perspective: 500px) {
  .supports-probe { background-color: #0000ff; }
}
@supports (backface-visibility: hidden) {
  .supports-probe { border-top-color: #ff00ff; }
}
@supports (perspective: -10px) {
  .supports-probe { border-bottom-color: #ff0000; }
}
@supports (transform-origin: 10px 20px 30%) {
  .supports-probe { border-left-color: #ff0000; }
}
html, body { margin: 0; padding: 0; }
.stage { position: relative; width: 480px; height: 360px; }
.skew-btn { position: absolute; left: 20px; top: 20px; width: 100px; height: 40px; transform: skewX(45deg); }
.bf-hidden-btn { position: absolute; left: 20px; top: 100px; width: 80px; height: 40px; transform: rotateY(180deg); backface-visibility: hidden; }
.bf-flip-btn { position: absolute; left: 140px; top: 100px; width: 80px; height: 40px; transform: scaleX(-1); backface-visibility: hidden; }
.p3d-scene { position: absolute; left: 20px; top: 180px; width: 120px; height: 120px; perspective: 400px; transform-style: preserve-3d; }
.p3d-front { position: absolute; left: 10px; top: 10px; width: 100px; height: 100px; transform: translateZ(60px); }
.p3d-back { position: absolute; left: 10px; top: 10px; width: 100px; height: 100px; transform: translateZ(-60px); }
CSS

"$CLI" compile-lpcss "$TASK/m4b-spec.css" "$TASK/m4b-spec.lpcss" >"$TASK/compile-spec.log" 2>&1

PLAIN_FLAGS=(-std=c11 -O2 -Wall -Wextra -Werror -pthread)
for source in "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp2_wire_native.c" "$L/lp_native_pure.c" "$N/native_text.c" "$N/json_mini.c"; do
  gcc "${PLAIN_FLAGS[@]}" -c "$source" -o "$TASK/obj-plain/$(basename "$source" .c).o"
done
gcc "${PLAIN_FLAGS[@]}" "$L/tests/css_m4b_transform3d_test.c" "$TASK/obj-plain/"*.o -lm -o "$TASK/test-plain"

SAN_FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -pthread)
for source in "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp2_wire_native.c" "$L/lp_native_pure.c" "$N/native_text.c" "$N/json_mini.c"; do
  gcc "${SAN_FLAGS[@]}" -c "$source" -o "$TASK/obj-san/$(basename "$source" .c).o"
done
gcc "${SAN_FLAGS[@]}" "$L/tests/css_m4b_transform3d_test.c" "$TASK/obj-san/"*.o -lm -o "$TASK/test-san"

"$TASK/test-plain" "$TASK/m4b-spec.lpcss" "$TW_LPCSS"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/test-san" "$TASK/m4b-spec.lpcss" "$TW_LPCSS"
echo "M4b unit+ASan+UBSan+LSan GREEN"
