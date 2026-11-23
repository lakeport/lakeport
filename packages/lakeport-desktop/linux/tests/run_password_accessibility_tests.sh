#!/usr/bin/env bash
set -euo pipefail

# Host-Only Linux GTK4 Password Accessibility & Canonical Heading Ordinal Suite
#
# Requires NO Lean/SDK/CLI rebuild. Builds and runs `password_accessibility_test.c`
# in both plain and ASan/UBSan modes under an isolated Xvfb display + private
# D-Bus / AT-SPI2 session, plus drives `--interactive-bus` externally via
# `probe_password_atspi.py` using the exact strict confidentiality gates from
# `drive_linux_gtk_e2e.py`.

ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
W="$ROOT/packages/lakeport-web/host"
CONFORMANCE_DIR="$ROOT/packages/lakeport-desktop/tests/linux-compiled-conformance"

TASK="${LAKEPORT_PASSWORD_A11Y_TASK:-$HOME/.cache/lakeport/tasks/linux-password-a11y}"
case "$TASK" in
  "$HOME"/.cache/lakeport/tasks/*) ;;
  *) echo "FATAL: TASK must reside under $HOME/.cache/lakeport/tasks/*" >&2; exit 2 ;;
esac

mkdir -p "$TASK/tmp" "$TASK/build" "$TASK/evidence"
export TMPDIR="$TASK/tmp"

echo "=== [1/5] Resource Guard Check ==="
python3 - <<'PY'
import pathlib, shutil, sys
mem = {}
for line in pathlib.Path("/proc/meminfo").read_text().splitlines():
    k, v = line.split(":", 1)
    mem[k.strip()] = int(v.strip().split()[0]) * 1024
avail_gib = mem["MemAvailable"] / (1024**3)
cg_path = pathlib.Path("/proc/self/cgroup").read_text().strip().splitlines()[0].split(":")[-1]
p = pathlib.Path("/sys/fs/cgroup") / cg_path.lstrip("/")
min_headroom = float("inf")
while True:
    mmax, mcur = p / "memory.max", p / "memory.current"
    if mmax.exists() and mcur.exists():
        mv = mmax.read_text().strip()
        cv = int(mcur.read_text().strip())
        if mv != "max":
            hd = (int(mv) - cv) / (1024**3)
            min_headroom = min(min_headroom, hd)
    if p == pathlib.Path("/sys/fs/cgroup"):
        break
    p = p.parent
disk_gib = shutil.disk_usage("/home/ubuntu/.cache").free / (1024**3)
print(f"MemAvailable={avail_gib:.2f}GiB min_cgroup_headroom={min_headroom:.2f}GiB disk_free={disk_gib:.2f}GiB")
if avail_gib < 16.0 or min_headroom < 16.0 or disk_gib < 10.0:
    print("RESOURCE GUARD FAILED: refusing to launch build/GUI", file=sys.stderr)
    sys.exit(3)
PY

echo "=== [2/5] Pure-Python Password Confidentiality Gate Self-Test ==="
python3 -m unittest -v "$CONFORMANCE_DIR/test_password_accessibility_gate.py" \
  | tee "$TASK/evidence/python_gate_unittest.log"

echo "=== [3/5] Compiling Host-Only Password Accessibility Suite (plain + ASan/UBSan, 1 job at a time) ==="
read -r -a GTK_CFLAGS <<< "$(pkg-config --cflags gtk4 pangocairo pangoft2 cairo fontconfig)"
read -r -a GTK_LIBS <<< "$(pkg-config --libs gtk4 pangocairo pangoft2 cairo fontconfig)"

SHARED_SRCS=(
  "$L/lp2_wire_native.c"
  "$L/lpcss_native.c"
  "$L/layout_native.c"
  "$L/lp_native_pure.c"
  "$L/text_pango_native.c"
  "$N/native_text.c"
  "$N/native_style_engine.c"
  "$N/json_mini.c"
  "$N/dev/module_loader.c"
)

for mode in plain sanitized; do
  mode_dir="$TASK/build/$mode"
  mkdir -p "$mode_dir"
  san_flags=()
  if [[ "$mode" == "sanitized" ]]; then
    san_flags=(-fsanitize=address,undefined -fno-omit-frame-pointer)
  fi

  objs=()
  for src in "${SHARED_SRCS[@]}"; do
    base=$(basename "$src" .c)
    obj="$mode_dir/${base}.o"
    cc -std=c11 -O1 -g -fPIC -ffunction-sections -fdata-sections "${san_flags[@]}" \
      -I "$W" -I "$L" -I "$N" "${GTK_CFLAGS[@]}" \
      -c "$src" -o "$obj"
    objs+=("$obj")
  done

  cc -std=c11 -O1 -g -fPIC -Wall -Wextra -Werror -Wno-unused-function -ffunction-sections -fdata-sections \
    "${san_flags[@]}" -I "$W" -I "$L" -I "$N" "${GTK_CFLAGS[@]}" \
    -c "$L/tests/password_accessibility_test.c" -o "$mode_dir/password_accessibility_test.o"

  cc -O1 -g "${san_flags[@]}" -Wl,--gc-sections \
    "$mode_dir/password_accessibility_test.o" "${objs[@]}" \
    "${GTK_LIBS[@]}" -lpthread -ldl -lrt -lm \
    -o "$TASK/build/password_accessibility_test_${mode}"
done

echo "=== [4/5] Running Isolated Xvfb + Private D-Bus + AT-SPI2 Tests (plain + ASan/UBSan) ==="
PICK_DISPLAY=""
for d in $(seq 81 99); do
  if [ ! -e "/tmp/.X${d}-lock" ] && [ ! -S "/tmp/.X11-unix/X${d}" ]; then
    PICK_DISPLAY=":${d}"
    break
  fi
done
if [ -z "$PICK_DISPLAY" ]; then
  echo "FATAL: no free Xvfb display in :81..:99" >&2
  exit 1
fi

XVFB_PID=""
cleanup() {
  if [ -n "$XVFB_PID" ] && kill -0 "$XVFB_PID" 2>/dev/null; then
    kill -TERM "$XVFB_PID" 2>/dev/null || true
    wait "$XVFB_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

/usr/bin/Xvfb "$PICK_DISPLAY" -screen 0 640x480x24 -nolisten tcp -noreset \
  >"$TASK/evidence/xvfb.log" 2>&1 &
XVFB_PID=$!

for _ in $(seq 1 40); do
  if [ -S "/tmp/.X11-unix/X${PICK_DISPLAY#:}" ]; then
    break
  fi
  sleep 0.1
done
if [ ! -S "/tmp/.X11-unix/X${PICK_DISPLAY#:}" ]; then
  echo "FATAL: Xvfb failed to start on $PICK_DISPLAY" >&2
  cat "$TASK/evidence/xvfb.log" >&2 || true
  exit 1
fi

export DISPLAY="$PICK_DISPLAY"
export GDK_BACKEND=x11
export GSK_RENDERER=cairo
export GTK_A11Y=atspi
export NO_AT_BRIDGE=0
export GTK_USE_PORTAL=0
export GALLIUM_NUM_THREADS=1
export LP_NUM_THREADS=1
export MESA_GLTHREAD=false
export LIBGL_ALWAYS_SOFTWARE=1
export OMP_NUM_THREADS=1
export OPENBLAS_NUM_THREADS=1

DETECT_LEAKS="${LAKEPORT_ASAN_DETECT_LEAKS:-0}"

dbus-run-session -- bash -euo pipefail -c '
  AT_PID=""
  cleanup_inner() {
    if [ -n "$AT_PID" ] && kill -0 "$AT_PID" 2>/dev/null; then
      kill -TERM "$AT_PID" 2>/dev/null || true
      wait "$AT_PID" 2>/dev/null || true
    fi
  }
  trap cleanup_inner EXIT INT TERM

  /usr/libexec/at-spi-bus-launcher --launch-immediately >"'"$TASK"'/evidence/atspi_launcher.log" 2>&1 &
  AT_PID=$!
  sleep 0.5

  echo "--- [4a] Plain in-process heading + LpPasswordSurface + transition test ---"
  timeout 45 "'"$TASK"'/build/password_accessibility_test_plain" \
    | tee "'"$TASK"'/evidence/inproc_plain.log"

  echo "--- [4b] Plain external private-bus AT-SPI2 transition/event/redaction probe ---"
  timeout 60 python3 -u "'"$L"'/tests/probe_password_atspi.py" \
    --bin "'"$TASK"'/build/password_accessibility_test_plain" \
    --out-json "'"$TASK"'/evidence/atspi_probe_plain.json" \
    | tee "'"$TASK"'/evidence/atspi_probe_plain.log"

  echo "--- [4c] ASan/UBSan in-process heading + LpPasswordSurface + transition test ---"
  ASAN_OPTIONS="detect_leaks='"$DETECT_LEAKS"':abort_on_error=1" \
  UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1" \
    timeout 60 "'"$TASK"'/build/password_accessibility_test_sanitized" \
    | tee "'"$TASK"'/evidence/inproc_sanitized.log"

  echo "--- [4d] ASan/UBSan external private-bus AT-SPI2 transition/event/redaction probe ---"
  ASAN_OPTIONS="detect_leaks='"$DETECT_LEAKS"':abort_on_error=1" \
  UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1" \
    timeout 75 python3 -u "'"$L"'/tests/probe_password_atspi.py" \
    --bin "'"$TASK"'/build/password_accessibility_test_sanitized" \
    --out-json "'"$TASK"'/evidence/atspi_probe_sanitized.json" \
    | tee "'"$TASK"'/evidence/atspi_probe_sanitized.log"
'

echo "=== [5/5] Recording Source SHA-256 Digest ==="
sha256sum \
  "$L/lakeport_linux_host.c" \
  "$L/host/host_state.h" \
  "$L/host/host_password_surface.inc" \
  "$L/host/host_native_inputs.inc" \
  "$L/host/host_a11y.inc" \
  "$L/host/host_gestures.inc" \
  "$L/tests/password_accessibility_test.c" \
  "$L/tests/probe_password_atspi.py" \
  "$CONFORMANCE_DIR/drive_linux_gtk_e2e.py" \
  "$CONFORMANCE_DIR/test_password_accessibility_gate.py" \
  | tee "$TASK/evidence/source-sha256.txt"

echo "PASS: Host-only Linux GTK4 password accessibility & heading suite passed. Evidence: $TASK"
