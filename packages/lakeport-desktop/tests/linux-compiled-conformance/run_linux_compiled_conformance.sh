#!/usr/bin/env bash
set -euo pipefail

# Compiled-Lean Linux GTK4 Native Conformance Runner
#
# Links the preserved real compiled-Lean `App.c` + `LakeportAppRoot.c` +
# `bundle.lpcss` against the matching archived 219-module Linux closure
# `libComponentEntry2Closure_linux.a` and the live Linux GTK4 host
# (`packages/lakeport-desktop/linux/lakeport_linux_host.c`), then runs:
#   1. In-process GTK4 compiled-Lean geometry/layout/resize/HMR-refusal/masking test
#   2. Standalone compiled-Lean GTK4 executable under isolated Xvfb + private
#      D-Bus + AT-SPI2 driven externally via X11 (`xdotool`), inspected via
#      `gi.repository.Atspi`, private X11 clipboard, and real Xvfb screenshots
#   3. Headless `--smoke` and `--headless-png` verification of the standalone binary

ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
FIXTURE_DIR="$ROOT/packages/lakeport-desktop/tests/linux-compiled-conformance"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
W="$ROOT/packages/lakeport-web/host"

TASK="${LAKEPORT_LINUX_CONFORMANCE_TASK:-$HOME/.cache/lakeport/tasks/linux-compiled-gtk-conformance-20261122}"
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

CLOSURE_DIR="${LAKEPORT_219_CLOSURE_DIR:-$HOME/.cache/lakeport/tasks/unify-history.drzeyr/root-promotion/closure}"
APP_ARTIFACTS_DIR="${LAKEPORT_APP_ARTIFACTS_DIR:-$HOME/.cache/lakeport/tasks/apple-acceptance-closeout-20261122/artifacts}"
LEAN_HOME="${LAKEPORT_LEAN_HOME:-$HOME/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux}"

APP_C="$APP_ARTIFACTS_DIR/c/App.c"
ROOT_C="$APP_ARTIFACTS_DIR/c/LakeportAppRoot.c"
BUNDLE_LPCSS="$APP_ARTIFACTS_DIR/assets/bundle.lpcss"
PROOF_LOG="$APP_ARTIFACTS_DIR/proof-axioms.log"
CLOSURE_RECEIPT="$CLOSURE_DIR/receipt.json"
CLOSURE_ARCHIVE="$CLOSURE_DIR/archives/libComponentEntry2Closure_linux.a"
APP_LP="$ROOT/packages/lakeport-ios/Tests/Standalone/AppleHybridConformanceApp/src/App.lp"
APP_CSS="$ROOT/packages/lakeport-ios/Tests/Standalone/AppleHybridConformanceApp/src/app.css"

mkdir -p "$TASK/tmp" "$TASK/build" "$TASK/app" "$TASK/evidence"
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

echo "=== [1/6] Resource Guard Check ==="
check_guard "preflight"

echo "=== [2/6] Verifying 219-Module Archive, App.c, Toolchain, and Canonical Shared C SHA-256 ==="
python3 - "$CLOSURE_RECEIPT" "$CLOSURE_ARCHIVE" "$APP_C" "$ROOT_C" "$BUNDLE_LPCSS" "$L/layout_native.c" <<'PY'
import hashlib, json, pathlib, sys
receipt_p, archive_p, app_c, root_c, lpcss_p, layout_c = [pathlib.Path(x) for x in sys.argv[1:]]
def sha256(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

expected = {
    receipt_p: "ade7b2aca1771bc1815604f7625ecf0171a0d7869aee16bf1b511817d1dbd5b6",
    archive_p: "306a8ebe61a55ac0239506d37d1bc389c91484bcbf48486c4416d9b2f78790bf",
    app_c:     "1247bc3d009a182a26c1ebde23d05d597618f91674c486dea496689d3aca167e",
    root_c:    "6603f074311528781c6720121a174a37f8c97781b7cce2a8332fffff525e2ae3",
    lpcss_p:   "b33303873fb196ae93b8f9ff0eb71db2cedda9b55a624a4344bb2a45706bf415",
    layout_c:  "95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37",
}
for p, want in expected.items():
    got = sha256(p)
    if got != want:
        raise SystemExit(f"SHA-256 mismatch for {p}: expected {want}, got {got}")

rcpt = json.loads(receipt_p.read_text())
assert rcpt["schema"] == "lakeport.current-runtime-closure/1"
assert len(rcpt["modules"]) == 219
assert rcpt["archives"][str(archive_p)] == expected[archive_p]
for k, want in rcpt["tools_sha256"].items():
    p = pathlib.Path(k)
    if p.exists():
        got = sha256(p)
        if got != want:
            raise SystemExit(f"Toolchain SHA-256 mismatch for {p}: expected {want}, got {got}")
print("Verified 219-module Linux closure receipt, archive, App.c, LakeportAppRoot.c, bundle.lpcss, layout_native.c, and toolchain.")
PY
python3 -m unittest -v "$FIXTURE_DIR/test_password_accessibility_gate.py"

echo "=== [3/6] Compiling Compiled-Lean Objects & Linux GTK4 Host (1 job at a time, -Wall -Wextra -Werror on owned C) ==="
check_guard "compile-219"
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
read -r -a GTK_CFLAGS <<< "$(pkg-config --cflags gtk4 pangocairo pangoft2 cairo fontconfig)"
read -r -a GTK_LIBS <<< "$(pkg-config --libs gtk4 pangocairo pangoft2 cairo fontconfig)"

APP_BIN="$TASK/app/lakeport-linux-conformance-app"
CANDIDATE_SO="$TASK/build/candidate_app.lpdev.so"
INPROC_BIN="$TASK/build/linux_compiled_inproc_conformance_test"

# Generated Lean C (compiled with -w matching DesktopPackager.lean)
(
acquire_compile_locks
cc -O2 -fPIC -DNDEBUG -ffunction-sections -fdata-sections -w \
  -I "$LEAN_HOME/include" -c "$APP_C" -o "$TASK/build/App.o"
cc -O2 -fPIC -DNDEBUG -ffunction-sections -fdata-sections -w \
  -I "$LEAN_HOME/include" -c "$ROOT_C" -o "$TASK/build/LakeportAppRoot.o"
cc -std=c11 -O2 -fPIC -DNDEBUG -ffunction-sections -fdata-sections \
  -I "$LEAN_HOME/include" -I "$W" -DLP_ROOT_INIT=initialize_LakeportAppRoot \
  -c "$W/lakeport_runtime.c" -o "$TASK/build/lakeport_runtime.o"

# Shared native C & Linux host C (1 job at a time)
for src in \
  "$L/lp2_wire_native.c" \
  "$L/lpcss_native.c" \
  "$L/layout_native.c" \
  "$L/lp_native_pure.c" \
  "$L/text_pango_native.c" \
  "$N/native_text.c" \
  "$N/native_style_engine.c" \
  "$N/json_mini.c" \
  "$N/dev/module_loader.c" \
  "$N/dev/runtime_module.c"
do
  base=$(basename "$src" .c)
  cc -std=c11 -O2 -fPIC -ffunction-sections -fdata-sections \
    -I "$W" -I "$L" -I "$N" "${GTK_CFLAGS[@]}" \
    -c "$src" -o "$TASK/build/${base}.o"
done

# Owned Linux host + badge plugin compiled strictly with -Wall -Wextra -Werror
cc -std=c11 -O2 -fPIC -Wall -Wextra -Werror -ffunction-sections -fdata-sections \
  -I "$W" -I "$L" -I "$N" "${GTK_CFLAGS[@]}" \
  -c "$L/lakeport_linux_host.c" -o "$TASK/build/lakeport_linux_host.o"

cc -std=c11 -O2 -fPIC -Wall -Wextra -Werror -ffunction-sections -fdata-sections \
  -I "$W" -I "$L" -I "$N" "${GTK_CFLAGS[@]}" \
  -c "$FIXTURE_DIR/linux_conformance_badge_plugin.c" -o "$TASK/build/linux_conformance_badge_plugin.o"

LEAN_STATIC_LIBS=(
  "$CLOSURE_ARCHIVE"
  -L "$LEAN_HOME/lib/lean" -lStd -Wl,--start-group -lInit -lleanrt -Wl,--end-group
  -L "$LEAN_HOME/lib" -Wl,-Bstatic -luv -lgmp -lc++ -lc++abi -lunwind -Wl,-Bdynamic
)
COMMON_OBJS=(
  "$TASK/build/App.o"
  "$TASK/build/LakeportAppRoot.o"
  "$TASK/build/lakeport_runtime.o"
  "$TASK/build/linux_conformance_badge_plugin.o"
  "$TASK/build/lp2_wire_native.o"
  "$TASK/build/lpcss_native.o"
  "$TASK/build/layout_native.o"
  "$TASK/build/lp_native_pure.o"
  "$TASK/build/text_pango_native.o"
  "$TASK/build/native_text.o"
  "$TASK/build/native_style_engine.o"
  "$TASK/build/json_mini.o"
  "$TASK/build/module_loader.o"
)

# 1. Real standalone compiled-Lean GTK4 executable
APP_BIN="$TASK/app/lakeport-linux-conformance-app"
cc -O2 -Wl,--gc-sections \
  "$TASK/build/lakeport_linux_host.o" \
  "${COMMON_OBJS[@]}" \
  "${LEAN_STATIC_LIBS[@]}" \
  "${GTK_LIBS[@]}" -lpthread -ldl -lrt -lm \
  -o "$APP_BIN"

cp -f "$BUNDLE_LPCSS" "$TASK/app/bundle.lpcss"
cat > "$TASK/app/lakeport-app.json" <<'JSON'
{
  "schema": "lakeport.linux-app/2",
  "name": "LakeportLinuxConformance",
  "title": "Lakeport Linux Compiled Conformance",
  "bundleId": "dev.lakeport.linux.conformance",
  "hostEpoch": [42, 1, 1],
  "publicCap": 1048576,
  "heldCap": 1048576,
  "width": 460,
  "height": 820,
  "stylesheet": "bundle.lpcss"
}
JSON

# 2. Real compiled-Lean .lpdev.so HMR candidate module
CANDIDATE_SO="$TASK/build/candidate_app.lpdev.so"
cc -O2 -shared -Wl,--no-undefined -Wl,-Bsymbolic \
  -Wl,--version-script="$N/dev/module.exports" \
  "$TASK/build/runtime_module.o" \
  "$TASK/build/lakeport_runtime.o" \
  "$TASK/build/App.o" \
  "$TASK/build/LakeportAppRoot.o" \
  "$CLOSURE_ARCHIVE" \
  -L "$LEAN_HOME/lib/lean" -Wl,-rpath,"$LEAN_HOME/lib/lean" -lleanshared \
  -lpthread -ldl -lrt -lm \
  -o "$CANDIDATE_SO"

# 3. In-process GTK4 compiled-Lean conformance binary (zero stubs)
INPROC_BIN="$TASK/build/linux_compiled_inproc_conformance_test"
cc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -ffunction-sections -fdata-sections \
  -I "$W" -I "$L" -I "$N" "${GTK_CFLAGS[@]}" \
  "$FIXTURE_DIR/linux_compiled_inproc_conformance_test.c" \
  "${COMMON_OBJS[@]}" \
  "${LEAN_STATIC_LIBS[@]}" \
  "${GTK_LIBS[@]}" -Wl,--gc-sections -lpthread -ldl -lrt -lm \
  -o "$INPROC_BIN"
)

echo "=== [4/6] Running Headless Smoke & PNG Render on Standalone Binary ==="
check_guard "headless-smoke"
"$APP_BIN" --smoke | tee "$TASK/evidence/headless_smoke.log"
"$APP_BIN" --headless-png "$TASK/evidence/00_headless_initial.png"
test -s "$TASK/evidence/00_headless_initial.png"

echo "=== [5/6] Launching Isolated Xvfb + Private D-Bus + AT-SPI2 Conformance Suite ==="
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

/usr/bin/Xvfb "$PICK_DISPLAY" -screen 0 640x900x24 -nolisten tcp -noreset \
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

export ROOT BASELINE_OOM_KILL
export -f check_guard

# Run both in-process and standalone E2E inside a private dbus-run-session with AT-SPI2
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

  echo "--- [5a] Running in-process compiled-Lean GTK4 geometry/layout/resize/HMR-refusal/masking test ---"
  check_guard "inproc-conformance"
  timeout 60 "'"$INPROC_BIN"'" "'"$BUNDLE_LPCSS"'" "'"$CANDIDATE_SO"'" | tee "'"$TASK"'/evidence/inproc_conformance.log"

  echo "--- [5b] Running standalone compiled-Lean GTK4 E2E + external AT-SPI2 + clipboard + screenshot test ---"
  check_guard "standalone-e2e"
  timeout 90 python3 -u "'"$FIXTURE_DIR"'/drive_linux_gtk_e2e.py" \
    --app-bin "'"$APP_BIN"'" \
    --out-dir "'"$TASK"'/evidence" \
    --screen-size 640x900 | tee "'"$TASK"'/evidence/standalone_e2e.log"
'

echo "=== [6/6] Writing Acceptance Receipt ==="
python3 - "$TASK" "$CLOSURE_RECEIPT" "$CLOSURE_ARCHIVE" "$APP_C" "$ROOT_C" "$BUNDLE_LPCSS" \
  "$APP_LP" "$APP_CSS" "$L/layout_native.c" "$PROOF_LOG" "$APP_BIN" "$CANDIDATE_SO" "$INPROC_BIN" <<'PY'
import hashlib, json, pathlib, sys
(task, rcpt, arch, app_c, root_c, lpcss, app_lp, app_css, layout_c, proof_log,
 app_bin, cand_so, inproc_bin) = [pathlib.Path(x) for x in sys.argv[1:]]

def sha256(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()

e2e = json.loads((task / "evidence" / "e2e_summary.json").read_text())
screenshots = {}
for k, v in e2e.get("screenshots", {}).items():
    p = pathlib.Path(v)
    if p.exists():
        screenshots[k] = {"path": str(p), "sha256": sha256(p), "bytes": p.stat().st_size}
hl_png = task / "evidence" / "00_headless_initial.png"
if hl_png.exists():
    screenshots["00_headless_initial"] = {"path": str(hl_png), "sha256": sha256(hl_png), "bytes": hl_png.stat().st_size}

receipt = {
    "schema": "lakeport.linux-compiled-gtk-conformance/1",
    "component_scope": "archived-219-module-sdk-component",
    "full_current_221_new_renderer_closure": "UNRUN",
    "inputs_sha256": {
        "closure_receipt_json": sha256(rcpt),
        "libComponentEntry2Closure_linux_a": sha256(arch),
        "App_c": sha256(app_c),
        "LakeportAppRoot_c": sha256(root_c),
        "bundle_lpcss": sha256(lpcss),
        "App_lp": sha256(app_lp),
        "app_css": sha256(app_css),
        "layout_native_c": sha256(layout_c),
        "proof_axioms_log": sha256(proof_log) if proof_log.exists() else None,
    },
    "outputs_sha256": {
        "lakeport_linux_conformance_app": sha256(app_bin),
        "candidate_app_lpdev_so": sha256(cand_so),
        "linux_compiled_inproc_conformance_test": sha256(inproc_bin),
    },
    "screenshots": screenshots,
    "e2e_summary": e2e,
}
out = task / "receipt.json"
out.write_text(json.dumps(receipt, indent=2) + "\n")
print(f"Wrote receipt: {out}")
PY

echo "PASS: Linux compiled-Lean GTK4 conformance suite completed cleanly. Evidence: $TASK"
