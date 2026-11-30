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
CANON_TASK=$(python3 - "$ROOT" "$TASK" <<'PY'
import pathlib, sys
root, raw = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
sys.path.insert(0, str(root / "tools" / "proof-audit"))
import audit
resolved = audit.require_disk_backed_path(raw)
tasks_root = audit.require_disk_backed_path(pathlib.Path.home() / ".cache" / "lakeport" / "tasks")
if resolved != tasks_root and tasks_root not in resolved.parents:
    raise SystemExit(f"FATAL: canonical TASK {resolved} must reside under {tasks_root}")
print(resolved)
PY
)
TASK="$CANON_TASK"
mkdir -p "$TASK/tmp" "$TASK/build" "$TASK/evidence"
export TMPDIR="$TASK/tmp"

BASELINE_OOM_KILL=$(python3 - "$ROOT" <<'PY'
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(sys.argv[1]) / "tools" / "proof-audit"))
import audit
r = audit.check_resource_guard(None)
print(r["cgroup_oom_kill"] if r["cgroup_oom_kill"] is not None else "")
PY
)

check_guard() {
  local label="$1"
  python3 - "$ROOT" "$BASELINE_OOM_KILL" "$label" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
base_s, label = sys.argv[2], sys.argv[3]
base = int(base_s) if base_s else None
sys.path.insert(0, str(root / "tools" / "proof-audit"))
import audit
r = audit.check_resource_guard(base)
print(
    f"[guard:{label}] MemAvailable={r['mem_available_gib']:.2f}GiB "
    f"raw_cgroup_headroom={r['cgroup_headroom_gib']:.2f}GiB "
    f"disk_free={r['disk_free_gib']:.2f}GiB oom_kill={r['cgroup_oom_kill']}"
)
PY
}

echo "=== [1/5] Resource Guard Check ==="
check_guard "preflight"
python3 "$CONFORMANCE_DIR/source_inventory.py" capture --repo "$ROOT" --snapshot "$TASK/evidence/source-inventory-before.json"

echo "=== [2/5] Pure-Python Password Confidentiality Gate Self-Test ==="
python3 -m unittest -v "$CONFORMANCE_DIR/test_password_accessibility_gate.py" 2>&1 \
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

LOCK_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/locks"
mkdir -p "$LOCK_DIR"

acquire_compile_locks() {
  local wait_sec="${LAKEPORT_COMPILE_LOCK_WAIT_SEC:-900}"
  local report_sec="${LAKEPORT_COMPILE_LOCK_REPORT_WAIT_SEC:-10}"
  local start_s now_s deadline_s rem_s waited_s
  start_s="$(date +%s)"
  deadline_s=$((start_s + wait_sec))
  exec 9>"$LOCK_DIR/pure-compile.lock"
  if ! flock -n -E 75 9 2>/dev/null; then
    if [[ "$wait_sec" -le 0 ]] || ! flock -w "$wait_sec" -E 75 9; then
      exec 9>&-
      echo "blocked: compile lock timeout ($LOCK_DIR/pure-compile.lock)" >&2
      exit 75
    fi
  fi
  now_s="$(date +%s)"
  rem_s=$((deadline_s - now_s))
  exec 8>"$LOCK_DIR/lean-build.lock"
  if ! flock -n -E 75 8 2>/dev/null; then
    if [[ "$rem_s" -le 0 ]] || ! flock -w "$rem_s" -E 75 8; then
      exec 8>&- 9>&-
      echo "blocked: compile lock timeout ($LOCK_DIR/lean-build.lock)" >&2
      exit 75
    fi
  fi
  waited_s=$(($(date +%s) - start_s))
  if [[ "$waited_s" -gt "$report_sec" ]]; then
    echo "waited ${waited_s}s for compile locks" >&2
  fi
}

for mode in plain sanitized; do
  check_guard "compile-${mode}"
  mode_dir="$TASK/build/$mode"
  mkdir -p "$mode_dir"
  san_flags=()
  if [[ "$mode" == "sanitized" ]]; then
    san_flags=(-fsanitize=address,undefined -fno-omit-frame-pointer)
  fi

  (
    acquire_compile_locks

    objs=()
    for src in "${SHARED_SRCS[@]}"; do
      base=$(basename "$src" .c)
      obj="$mode_dir/${base}.o"
      cc -std=c11 -O1 -g -fPIC -ffunction-sections -fdata-sections "${san_flags[@]}" \
        -I "$W" -I "$L" -I "$N" "${GTK_CFLAGS[@]}" \
        -c "$src" -MMD -MF "$obj.d" -o "$obj"
      objs+=("$obj")
    done

    cc -std=c11 -O1 -g -fPIC -Wall -Wextra -Werror -Wno-unused-function -ffunction-sections -fdata-sections \
      "${san_flags[@]}" -I "$W" -I "$L" -I "$N" "${GTK_CFLAGS[@]}" \
      -c "$L/tests/password_accessibility_test.c" -MMD -MF "$mode_dir/password_accessibility_test.o.d" -o "$mode_dir/password_accessibility_test.o"

    cc -O1 -g "${san_flags[@]}" -Wl,--gc-sections \
      "$mode_dir/password_accessibility_test.o" "${objs[@]}" \
      "${GTK_LIBS[@]}" -lpthread -ldl -lrt -lm \
      -o "$TASK/build/password_accessibility_test_${mode}"
  )
done

echo "=== [4/5] Running Isolated Xvfb + Private D-Bus + AT-SPI2 Tests (plain + ASan/UBSan) ==="
check_guard "gui-xvfb"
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

export ROOT BASELINE_OOM_KILL
export -f check_guard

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
  check_guard "inproc-plain"
  timeout 45 "'"$TASK"'/build/password_accessibility_test_plain" 2>&1 \
    | tee "'"$TASK"'/evidence/inproc_plain.log"

  echo "--- [4b] Plain external private-bus AT-SPI2 transition/event/redaction probe ---"
  check_guard "atspi-probe-plain"
  timeout 60 python3 -u "'"$L"'/tests/probe_password_atspi.py" \
    --bin "'"$TASK"'/build/password_accessibility_test_plain" \
    --out-json "'"$TASK"'/evidence/atspi_probe_plain.json" 2>&1 \
    | tee "'"$TASK"'/evidence/atspi_probe_plain.log"

  echo "--- [4c] ASan/UBSan in-process heading + LpPasswordSurface + transition test ---"
  check_guard "inproc-sanitized"
  ASAN_OPTIONS="detect_leaks='"$DETECT_LEAKS"':abort_on_error=1" \
  UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1" \
    timeout 60 "'"$TASK"'/build/password_accessibility_test_sanitized" 2>&1 \
    | tee "'"$TASK"'/evidence/inproc_sanitized.log"

  echo "--- [4d] ASan/UBSan external private-bus AT-SPI2 transition/event/redaction probe ---"
  check_guard "atspi-probe-sanitized"
  ASAN_OPTIONS="detect_leaks='"$DETECT_LEAKS"':abort_on_error=1" \
  UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1" \
    timeout 75 python3 -u "'"$L"'/tests/probe_password_atspi.py" \
    --bin "'"$TASK"'/build/password_accessibility_test_sanitized" \
    --out-json "'"$TASK"'/evidence/atspi_probe_sanitized.json" 2>&1 \
    | tee "'"$TASK"'/evidence/atspi_probe_sanitized.log"
'

python3 "$CONFORMANCE_DIR/source_inventory.py" verify --repo "$ROOT" --snapshot "$TASK/evidence/source-inventory-before.json" --build "$TASK/build" --out "$TASK/evidence/compiler-dependencies.json"

echo "=== [5/5] Recording Source SHA-256 Digest ==="
sha256sum \
  "$L/lakeport_linux_host.c" \
  "$L/host/host_state.h" \
  "$L/host/host_password_surface.inc" \
  "$L/host/host_native_inputs.inc" \
  "$L/host/host_frame_pipeline.inc" \
  "$L/host/host_a11y.inc" \
  "$L/host/host_gestures.inc" \
  "$L/dev_hmr.inc" \
  "$L/tests/password_accessibility_test.c" \
  "$L/tests/probe_password_atspi.py" \
  "$L/tests/run_password_accessibility_tests.sh" \
  "$CONFORMANCE_DIR/drive_linux_gtk_e2e.py" \
  "$CONFORMANCE_DIR/test_password_accessibility_gate.py" \
  | tee "$TASK/evidence/source-sha256.txt"

echo "PASS: Host-only Linux GTK4 password accessibility & heading suite passed. Evidence: $TASK"
