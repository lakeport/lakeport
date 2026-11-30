#!/usr/bin/env bash
set -euo pipefail

# Current-221-Module Compiled-Lean Linux GTK4 Native Conformance Runner
#
# Explicitly source-bound to the current 221-module Linux SDK closure
# (never relabels archived 219 artifacts). Re-emits AppleHybridConformanceApp
# via borrowed prior CLI + SDK source checkout + 221 toolchain overlay into
# an owned task directory, verifies all 7 logical app proofs use only standard
# Lean axioms, compiles/links against the current 221 Linux archive and the
# candidate Linux GTK4 host (-Wall -Wextra -Werror), and runs headless +
# in-proc + standalone live Xvfb/AT-SPI2/clipboard/screenshot E2E conformance.

ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
FIXTURE_DIR="$ROOT/packages/lakeport-desktop/tests/linux-compiled-conformance"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
W="$ROOT/packages/lakeport-web/host"

TASK="${LAKEPORT_LINUX_CONFORMANCE_221_TASK:-$HOME/.cache/lakeport/tasks/linux-compiled-gtk-conformance-221}"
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

CLOSURE_221_DIR="${LAKEPORT_221_CLOSURE_DIR:-$HOME/.cache/lakeport/tasks/renderer-221-replay-20261123/closure}"
OVERLAY_221="${LAKEPORT_221_OVERLAY:-$HOME/.cache/lakeport/tasks/renderer-221-replay-20261123/wasm-apps/workspace-board-task/toolchain.json}"
SDK_REPO="${LAKEPORT_221_SDK_REPO:-$HOME/.t3/worktrees/lakeport/t3-4d640d7a}"
CLI_DIR="${LAKEPORT_PRIOR_CLI_DIR:-$HOME/.t3/worktrees/lakeport/t3-3cd206b3/packages/lakeport-cli}"
CLI_BIN="$CLI_DIR/bin/lakeport"
LEAN_HOME="${LAKEPORT_LEAN_HOME:-$HOME/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux}"

CLOSURE_RECEIPT="$CLOSURE_221_DIR/receipt.json"
CLOSURE_ARCHIVE="$CLOSURE_221_DIR/archives/libComponentEntry2Closure_linux.a"
APP_LP="$ROOT/packages/lakeport-ios/Tests/Standalone/AppleHybridConformanceApp/src/App.lp"
APP_CSS="$ROOT/packages/lakeport-ios/Tests/Standalone/AppleHybridConformanceApp/src/app.css"
APP_LAKEFILE="$ROOT/packages/lakeport-ios/Tests/Standalone/AppleHybridConformanceApp/lakefile.toml"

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

echo "=== [1/7] Resource Guard & 221 Closure Verification ==="
check_guard "preflight-221"
python3 "$FIXTURE_DIR/source_inventory.py" capture --repo "$ROOT" --snapshot "$TASK/evidence/source-inventory-before.json"
python3 "$ROOT/tools/verify-runtime-closure.py" "$CLOSURE_RECEIPT"
python3 - "$CLOSURE_RECEIPT" "$CLOSURE_ARCHIVE" "$OVERLAY_221" "$CLI_BIN" "$L/layout_native.c" <<'PY'
import hashlib, json, pathlib, sys
rcpt_p, arch_p, ovl_p, cli_p, layout_c = [pathlib.Path(x) for x in sys.argv[1:]]
def sha256(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()

expected = {
    rcpt_p:   "7c1c9858ac3733be7618f75ea1ada8f9a3fd211770c0c1638cf3778d395d32cd",
    arch_p:   "59fba36fcdd254ba1d57c703cbedf1f60251e64ee21050978c60612c77117393",
    ovl_p:    "7addafcff59e83e93d8b01708a4a197a64cf6dcb0e712493ed0d8eafed73fd0f",
    cli_p:    "5038da1970b2674e30740ab8680ad4fc87c86f4639ae94bc8707ba05f87ef350",
    layout_c: "95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37",
}
for p, want in expected.items():
    got = sha256(p)
    if got != want:
        raise SystemExit(f"SHA-256 mismatch for {p}: expected {want}, got {got}")

rcpt = json.loads(rcpt_p.read_text())
assert rcpt["schema"] == "lakeport.current-runtime-closure/1"
assert len(rcpt["modules"]) == 221
assert rcpt["archives"][str(arch_p)] == expected[arch_p]
print("Verified 221-module Linux closure receipt, archive, overlay, borrowed prior CLI, and layout_native.c.")
PY
python3 -m unittest -v "$FIXTURE_DIR/test_password_accessibility_gate.py"

echo "=== [2/7] Re-Emitting AppleHybridConformanceApp Under Current 221 Closure ==="
check_guard "prepare-native-221"
python3 - "$ROOT" <<'PY'
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(sys.argv[1]) / "tools" / "proof-audit"))
import audit
with audit.acquire_compile_locks_nonblocking("probe-prepare-native-221"):
    pass
PY

rm -rf "$TASK/project"
mkdir -p "$TASK/project/src"
cp "$APP_LAKEFILE" "$TASK/project/"
cp "$APP_LP" "$TASK/project/src/"
cp "$APP_CSS" "$TASK/project/src/"

LAKEPORT_REPO="$SDK_REPO" \
LAKEPORT_CLI_DIR="$CLI_DIR" \
LAKEPORT_TOOLCHAIN_CONFIG="$OVERLAY_221" \
  timeout 180 "$CLI_BIN" prepare-native "$TASK/project" --target linux \
  | tee "$TASK/evidence/prepare_native_221.log"

APP_C="$TASK/project/.lakeport/native/linux/c/App.c"
ROOT_C="$TASK/project/.lakeport/native/linux/c/LakeportAppRoot.c"
BUNDLE_LPCSS="$TASK/project/.lakeport/native/linux/bundle.lpcss"

echo "=== [3/7] Auditing All 7 Logical App Proofs Against Current 221 Oleands (Standard 3 Axioms Only) ==="
check_guard "proof-audit-221"
PROOF_LOG="$TASK/evidence/proof-axioms-221.log"
AUDIT_LEAN="$TASK/tmp/AuditAppAxioms.lean"
cat > "$AUDIT_LEAN" <<'LEAN'
import App
#print axioms App.applyEvent_increment_clicks
#print axioms App.applyEvent_scrollClick_increments
#print axioms App.applyEvent_submitName_enter
#print axioms App.applyEvent_submitName_nonEnter
#print axioms App.applyEdit_name_updates
#print axioms App.applyEdit_passcode_preserves_name
#print axioms App.applyEvent_reset_restores_locked
LEAN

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
(
  acquire_compile_locks
  LEAN_PATH="$TASK/project/.lakeport/build/linux/olean:$CLOSURE_221_DIR/olean:$LEAN_HOME/lib/lean" \
    "$LEAN_HOME/bin/lean" "$AUDIT_LEAN" > "$PROOF_LOG" 2>&1
)
cat "$PROOF_LOG"
python3 "$FIXTURE_DIR/verify_lean_axioms.py" --log "$PROOF_LOG" --fixture "$AUDIT_LEAN"

echo "=== [4/7] Compiling 221 Objects & Candidate Linux GTK4 Host (-Wall -Wextra -Werror) ==="
check_guard "compile-221"
read -r -a GTK_CFLAGS <<< "$(pkg-config --cflags gtk4 pangocairo pangoft2 cairo fontconfig)"
read -r -a GTK_LIBS <<< "$(pkg-config --libs gtk4 pangocairo pangoft2 cairo fontconfig)"

APP_BIN="$TASK/app/lakeport-linux-conformance-app-221"
CANDIDATE_SO="$TASK/build/candidate_app_221.lpdev.so"
INPROC_BIN="$TASK/build/linux_compiled_inproc_conformance_test_221"

(
  acquire_compile_locks

  cc -O2 -fPIC -DNDEBUG -ffunction-sections -fdata-sections -w \
    -I "$LEAN_HOME/include" -c "$APP_C" -MMD -MF "$TASK/build/App.o.d" -o "$TASK/build/App.o"
  cc -O2 -fPIC -DNDEBUG -ffunction-sections -fdata-sections -w \
    -I "$LEAN_HOME/include" -c "$ROOT_C" -MMD -MF "$TASK/build/LakeportAppRoot.o.d" -o "$TASK/build/LakeportAppRoot.o"
  cc -std=c11 -O2 -fPIC -DNDEBUG -ffunction-sections -fdata-sections \
    -I "$LEAN_HOME/include" -I "$W" -DLP_ROOT_INIT=initialize_LakeportAppRoot \
    -c "$W/lakeport_runtime.c" -MMD -MF "$TASK/build/lakeport_runtime.o.d" -o "$TASK/build/lakeport_runtime.o"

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
      -c "$src" -MMD -MF "$TASK/build/${base}.o.d" -o "$TASK/build/${base}.o"
  done

  cc -std=c11 -O2 -fPIC -Wall -Wextra -Werror -ffunction-sections -fdata-sections \
    -I "$W" -I "$L" -I "$N" "${GTK_CFLAGS[@]}" \
    -c "$L/lakeport_linux_host.c" -MMD -MF "$TASK/build/lakeport_linux_host.o.d" -o "$TASK/build/lakeport_linux_host.o"

  cc -std=c11 -O2 -fPIC -Wall -Wextra -Werror -ffunction-sections -fdata-sections \
    -I "$W" -I "$L" -I "$N" "${GTK_CFLAGS[@]}" \
    -c "$FIXTURE_DIR/linux_conformance_badge_plugin.c" -MMD -MF "$TASK/build/linux_conformance_badge_plugin.o.d" -o "$TASK/build/linux_conformance_badge_plugin.o"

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
  "name": "LakeportLinuxConformance221",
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

  cc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -ffunction-sections -fdata-sections \
    -I "$W" -I "$L" -I "$N" "${GTK_CFLAGS[@]}" \
    -MMD -MF "$INPROC_BIN.o.d" \
    "$FIXTURE_DIR/linux_compiled_inproc_conformance_test.c" \
    "${COMMON_OBJS[@]}" \
    "${LEAN_STATIC_LIBS[@]}" \
    "${GTK_LIBS[@]}" -Wl,--gc-sections -lpthread -ldl -lrt -lm \
    -o "$INPROC_BIN"
)

echo "=== [5/7] Running Headless Smoke & PNG Render on 221 Standalone Binary ==="
check_guard "headless-smoke-221"
"$APP_BIN" --smoke | tee "$TASK/evidence/headless_smoke.log"
"$APP_BIN" --headless-png "$TASK/evidence/00_headless_initial.png"
test -s "$TASK/evidence/00_headless_initial.png"

echo "=== [6/7] Launching Isolated Xvfb + Private D-Bus + AT-SPI2 221 Conformance Suite ==="
check_guard "gui-xvfb-221"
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

  echo "--- [6a] Running in-process 221 compiled-Lean GTK4 conformance test ---"
  check_guard "inproc-221"
  timeout 60 "'"$INPROC_BIN"'" "'"$BUNDLE_LPCSS"'" "'"$CANDIDATE_SO"'" | tee "'"$TASK"'/evidence/inproc_conformance.log"

  echo "--- [6b] Running standalone 221 compiled-Lean GTK4 E2E + external AT-SPI2 test ---"
  check_guard "standalone-e2e-221"
  timeout 90 python3 -u "'"$FIXTURE_DIR"'/drive_linux_gtk_e2e.py" \
    --app-bin "'"$APP_BIN"'" \
    --out-dir "'"$TASK"'/evidence" \
    --screen-size 640x900 | tee "'"$TASK"'/evidence/standalone_e2e.log"
'

python3 "$FIXTURE_DIR/source_inventory.py" verify --repo "$ROOT" --snapshot "$TASK/evidence/source-inventory-before.json" --build "$TASK/build" --out "$TASK/evidence/compiler-dependencies.json"

echo "=== [7/7] Writing Current-221 Component Acceptance Receipt ==="
python3 - "$TASK" "$CLOSURE_RECEIPT" "$CLOSURE_ARCHIVE" "$OVERLAY_221" "$CLI_BIN" \
  "$APP_C" "$ROOT_C" "$BUNDLE_LPCSS" "$APP_LP" "$APP_CSS" "$L/layout_native.c" \
  "$PROOF_LOG" "$APP_BIN" "$CANDIDATE_SO" "$INPROC_BIN" "$L" "$FIXTURE_DIR" <<'PY'
import hashlib, json, pathlib, sys
(task, rcpt, arch, ovl, cli, app_c, root_c, lpcss, app_lp, app_css, layout_c,
 proof_log, app_bin, cand_so, inproc_bin, linux_dir, fixture_dir) = [pathlib.Path(x) for x in sys.argv[1:]]

def sha256(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()

host_sources = {
    "lakeport_linux_host.c": linux_dir / "lakeport_linux_host.c",
    "host/host_state.h": linux_dir / "host" / "host_state.h",
    "host/host_password_surface.inc": linux_dir / "host" / "host_password_surface.inc",
    "host/host_native_inputs.inc": linux_dir / "host" / "host_native_inputs.inc",
    "host/host_frame_pipeline.inc": linux_dir / "host" / "host_frame_pipeline.inc",
    "host/host_a11y.inc": linux_dir / "host" / "host_a11y.inc",
    "host/host_gestures.inc": linux_dir / "host" / "host_gestures.inc",
    "dev_hmr.inc": linux_dir / "dev_hmr.inc",
    "linux_compiled_inproc_conformance_test.c": fixture_dir / "linux_compiled_inproc_conformance_test.c",
    "drive_linux_gtk_e2e.py": fixture_dir / "drive_linux_gtk_e2e.py",
    "verify_lean_axioms.py": fixture_dir / "verify_lean_axioms.py",
}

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
    "schema": "lakeport.linux-compiled-gtk-conformance-221/1",
    "component_scope": "borrowed-prior-cli-220-compiler + current-221-sdk-closure + candidate-linux-gtk-host",
    "final_current_head_cli_build": "UNRUN",
    "inputs_sha256": {
        "closure_221_receipt_json": sha256(rcpt),
        "libComponentEntry2Closure_linux_a_221": sha256(arch),
        "toolchain_overlay_221_json": sha256(ovl),
        "borrowed_prior_cli_bin": sha256(cli),
        "App_c_reemitted_221": sha256(app_c),
        "LakeportAppRoot_c_reemitted_221": sha256(root_c),
        "bundle_lpcss_reemitted_221": sha256(lpcss),
        "App_lp": sha256(app_lp),
        "app_css": sha256(app_css),
        "layout_native_c": sha256(layout_c),
        "proof_axioms_221_log": sha256(proof_log),
    },
    "host_sources_sha256": {k: sha256(p) for k, p in host_sources.items()},
    "source_inventory_and_user_dependencies": {
        "path": str(task / "evidence" / "compiler-dependencies.json"),
        "sha256": sha256(task / "evidence" / "compiler-dependencies.json"),
        "system_headers_included": False,
    },
    "outputs_sha256": {
        "lakeport_linux_conformance_app_221": sha256(app_bin),
        "candidate_app_221_lpdev_so": sha256(cand_so),
        "linux_compiled_inproc_conformance_test_221": sha256(inproc_bin),
    },
    "screenshots": screenshots,
    "e2e_summary": e2e,
}
out = task / "receipt.json"
out.write_text(json.dumps(receipt, indent=2) + "\n")
print(f"Wrote 221 receipt: {out}")
PY

echo "PASS: Current-221 Linux compiled-Lean GTK4 conformance suite completed cleanly. Evidence: $TASK"
