#!/usr/bin/env bash
set -euo pipefail

# Current-221-Module Compiled-Lean Positive No-Native-View HMR Acceptance Runner
#
# Builds four real Lean applications against the verified 221-module Linux SDK
# closure (Gen1 +1 step, Gen2 +2 step with compatible proved Hmr.save/Hmr.load,
# Bad incompatible codec version 0x02), audits Hmr.law against standard 3 Lean
# axioms only (zero sorry/native_decide), compiles Gen1 host test + Gen2/Bad
# .lpdev.so modules under -Wall -Wextra -Werror, and verifies live GTK4 HMR
# refusal + positive canonical checkpoint restore + focus/selection retention +
# post-HMR +2 execution under isolated Xvfb + private D-Bus/AT-SPI2.

ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
FIXTURE_DIR="$ROOT/packages/lakeport-desktop/tests/linux-compiled-conformance"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
W="$ROOT/packages/lakeport-web/host"

TASK="${LAKEPORT_LINUX_HMR_221_TASK:-$HOME/.cache/lakeport/tasks/linux-compiled-hmr-221}"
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
CLOSURE_OLEAN_DIR="${LAKEPORT_221_OLEAN_DIR:-$CLOSURE_221_DIR/lib}"
if [[ ! -d "$CLOSURE_OLEAN_DIR" && -d "$CLOSURE_221_DIR/olean" ]]; then
  CLOSURE_OLEAN_DIR="$CLOSURE_221_DIR/olean"
fi
CLI_RECEIPT="${LAKEPORT_CLI_BUILD_RECEIPT:-}"
CLI_RETAINED_MANIFEST="${LAKEPORT_CLI_RETAINED_MANIFEST:-}"
CLI_RECEIPT_CONFIG="${LAKEPORT_CLI_RECEIPT_CONFIG:-$OVERLAY_221}"
REQUIRE_OBSERVED_CLI="${LAKEPORT_REQUIRE_OBSERVED_CLI:-0}"
CLOSURE_ARCHIVE="$CLOSURE_221_DIR/archives/libComponentEntry2Closure_linux.a"

if [[ -e "$TASK" || -L "$TASK" ]]; then
  echo "FATAL: TASK must be new; preserve previous sources and receipts: $TASK" >&2
  exit 2
fi
if [[ "$REQUIRE_OBSERVED_CLI" == 1 || -n "$CLI_RECEIPT" || -n "$CLI_RETAINED_MANIFEST" ]]; then
  if [[ ! -f "$CLI_RECEIPT" || ! -f "$CLI_RETAINED_MANIFEST" || ! -f "$CLI_RECEIPT_CONFIG" ]]; then
    echo "FATAL: observed CLI receipt, retained manifest and original toolchain config are required" >&2
    exit 2
  fi
fi

BASELINE_OOM_KILL=$(python3 - "$ROOT" <<'PY'
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(sys.argv[1]) / "tools" / "proof-audit"))
import audit
r = audit.check_resource_guard(None)
print(r["cgroup_oom_kill"] if r["cgroup_oom_kill"] is not None else "")
PY
)

mkdir -p "$TASK/tmp" "$TASK/build/gen1" "$TASK/build/gen2" "$TASK/build/gen3" "$TASK/build/bad" "$TASK/evidence"
export TMPDIR="$TASK/tmp"
if [[ -n "$CLI_RECEIPT" ]]; then
  node "$ROOT/packages/lakeport-cli/tests/check_initializer_cli_receipt.mjs"     "$ROOT" "$CLI_BIN" "$CLI_RECEIPT" "$CLI_RECEIPT_CONFIG" "$CLI_RETAINED_MANIFEST"     > "$TASK/evidence/cli-provenance.json"
fi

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

probe_locks() {
  local label="$1"
  python3 - "$ROOT" "$label" <<'PY'
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(sys.argv[1]) / "tools" / "proof-audit"))
import audit
with audit.acquire_compile_locks_nonblocking(sys.argv[2]):
    pass
PY
}

emit_hmr_variant() {
  local name="$1"
  local gen_label="$2"
  local step_delta="$3"
  local version_byte="$4"
  local proj="$TASK/projects/$name"
  mkdir -p "$proj/src"

  cat > "$proj/lakefile.toml" <<'TOML'
name = "linux_hmr_fixture"
version = "0.1.0"

[[lean_lib]]
name = "App"
srcDir = "src"
roots = ["App"]

[lakeport]
entry = "App"
app = "App.app"
hmrSave = "Hmr.save"
hmrLoad = "Hmr.load"
hmrLaw = "Hmr.law"
css = "src/app.css"
outDir = "dist"
TOML

  cat > "$proj/src/app.css" <<'CSS'
.root { width: 100%; min-height: 100vh; padding: 12px; background: #ffffff; color: #111827; display: flex; flex-direction: column; gap: 8px; }
.status { font-size: 14px; color: #111827; }
.field { width: 100%; height: 34px; border: 1px solid #9ca3af; padding: 6px 10px; font-size: 14px; }
.textarea { width: 100%; height: 56px; border: 1px solid #9ca3af; padding: 6px 10px; font-size: 14px; }
.btnRow { display: flex; flex-direction: row; gap: 8px; }
.btn { width: 160px; height: 34px; background: #2563eb; color: #ffffff; font-size: 14px; }
CSS

  cat > "$proj/src/HmrState.lean" <<'LEAN'
namespace HmrState

structure State where
  count      : Nat := 0
  draft      : String := ""
  commits    : Nat := 0
  showSecret : Bool := true
  deriving Repr, DecidableEq, Inhabited

end HmrState
LEAN

  cat > "$proj/src/Hmr.lean" <<LEAN
import HmrState
import LakeportDataCodec.Prim

namespace Hmr
open HmrState
open Lakeport.DataCodec

private def splitCount : List UInt8 → Nat → Option (Nat × List UInt8)
  | 0 :: rest, acc => splitCount rest (acc + 1)
  | 0xFE :: rest, acc => some (acc, rest)
  | _, _ => none

private theorem splitCount_replicate (n acc : Nat) (rest : List UInt8) :
    splitCount (List.replicate n (0 : UInt8) ++ (0xFE : UInt8) :: rest) acc = some (acc + n, rest) := by
  induction n generalizing acc with
  | zero => rfl
  | succ k ih =>
    simpa [List.replicate_succ, splitCount, Nat.add_assoc, Nat.add_comm, Nat.add_left_comm] using ih (acc + 1)

private def splitCommits : List UInt8 → Nat → Option (Nat × List UInt8)
  | 0 :: rest, acc => splitCommits rest (acc + 1)
  | 0xFF :: rest, acc => some (acc, rest)
  | _, _ => none

private theorem splitCommits_replicate (n acc : Nat) (rest : List UInt8) :
    splitCommits (List.replicate n (0 : UInt8) ++ (0xFF : UInt8) :: rest) acc = some (acc + n, rest) := by
  induction n generalizing acc with
  | zero => rfl
  | succ k ih =>
    simpa [List.replicate_succ, splitCommits, Nat.add_assoc, Nat.add_comm, Nat.add_left_comm] using ih (acc + 1)

def versionTag : UInt8 := ${version_byte}

def save (s : State) : ByteArray :=
  toArray
    (versionTag :: (if s.showSecret then (1 : UInt8) else 0) ::
      (List.replicate s.count (0 : UInt8) ++
        (0xFE : UInt8) :: (List.replicate s.commits (0 : UInt8) ++
          (0xFF : UInt8) :: utf8Bytes s.draft)))

def load (b : ByteArray) : Option State :=
  match toList b with
  | v :: sec :: rest0 =>
    if v == versionTag then
      match splitCount rest0 0 with
      | some (count, rest1) =>
        match splitCommits rest1 0 with
        | some (commits, rest2) =>
          match parseUTF8 rest2 with
          | .ok draft => some { count, draft, commits, showSecret := sec != 0 }
          | .error _ => none
        | none => none
      | none => none
    else
      none
  | _ => none

theorem law (s : State) : load (save s) = some s := by
  cases s with
  | mk count draft commits showSecret =>
    cases showSecret <;> simp [load, save, splitCount_replicate, splitCommits_replicate, utf8_roundtrip]

end Hmr
LEAN

  cat > "$proj/src/App.lp" <<LEAN
import LakeportStyle
import HmrState
import Hmr

import_css Css from "./app.css"

namespace App
open LakeportStyle Lakeport.Signals HmrState

inductive Field where
  | draft
  | notes
  | secret
  deriving Repr, DecidableEq, Inhabited

inductive Action where
  | inc
  | toggleSecret
  deriving Repr, DecidableEq, Inhabited

def applyEdit (s : State) (field : Field) (value : String) : Option (State × List Unit) :=
  match field with
  | .draft  => some ({ s with draft := value, commits := s.commits + 1 }, [])
  | .notes  => some ({ s with commits := s.commits + 1 }, [])
  | .secret => some ({ s with commits := s.commits + 1 }, [])

def applyEvent (s : State) (action : Action) (ev : ViewApi.ElementEvent) : Option (State × List Unit) :=
  match action, ev with
  | .inc, ⟨.click, _⟩ =>
    some ({ s with count := s.count + ${step_delta}, commits := s.commits + 1 }, [])
  | .toggleSecret, ⟨.click, _⟩ =>
    some ({ s with showSecret := !s.showSecret, commits := s.commits + 1 }, [])
  | _, _ => none

def statusText (s : State) : String :=
  s!"GEN=${gen_label}|C={s.count}|D={s.draft}"

def secretSlot (s : State) : StyledView Action Field :=
  if s.showSecret then
    <input
      id="secret-input"
      class={Css.field}
      type="password"
      label="Secret"
      placeholder="Enter secret"
      value=""
      field={Field.secret}
    />
  else
    <p id="secret-hidden" class={Css.status}>SECRET_HIDDEN</p>

def view (s : State) : StyledView Action Field :=
  <div class={Css.root}>
    <p id="hmr-status" class={Css.status}>{statusText s}</p>
    <input
      id="draft-input"
      class={Css.field}
      label="Draft"
      placeholder="Enter draft"
      value={s.draft}
      field={Field.draft}
    />
    <textarea
      id="notes-input"
      class={Css.textarea}
      label="Notes"
      placeholder="Enter notes"
      value=""
      field={Field.notes}
    />
    {secretSlot s}
    <div class={Css.btnRow}>
      <button id="inc-btn" class={Css.btn} onClick={Action.inc}>Increment</button>
      <button id="toggle-secret-btn" class={Css.btn} onClick={Action.toggleSecret}>Toggle Secret</button>
    </div>
  </div>

def app : StyledApp State Unit Action Field Unit where
  initial := fun _ => {}
  view := view
  handleEvent := applyEvent
  edit := applyEdit
  message := fun s _ => (s, [])
  decodeNamed := fun _ _ => .error (.codec .badTag)
  commandImage := fun _ _ => .ok []
  appCommit := fun s => s.commits
  descriptor := "linux-hmr-no-native-221/1"

end App
LEAN

  check_guard "prepare-hmr-${name}"
  probe_locks "probe-hmr-${name}"
  LAKEPORT_REPO="$SDK_REPO" \
  LAKEPORT_CLI_DIR="$CLI_DIR" \
  LAKEPORT_TOOLCHAIN_CONFIG="$OVERLAY_221" \
    timeout 180 "$CLI_BIN" prepare-native "$proj" --target linux \
    > "$TASK/evidence/prepare_${name}.log" 2>&1
  echo "Prepared HMR variant '${name}' (gen=${gen_label}, step=+${step_delta}, ver=${version_byte})."
}

echo "=== [1/5] Resource Guard & 221 Closure Verification ==="
check_guard "preflight-hmr-221"
python3 "$FIXTURE_DIR/source_inventory.py" capture --repo "$ROOT" --snapshot "$TASK/evidence/source-inventory-before.json"
python3 "$ROOT/tools/verify-runtime-closure.py" "$CLOSURE_RECEIPT"

echo "=== [2/5] Emitting Gen1 (+1, v1), Gen2 (+2, v1), Gen3 (+5, v1), and Bad (+1, v2) Against 221 Closure ==="
emit_hmr_variant "gen1" "1" "1" "0x01"
emit_hmr_variant "gen2" "2" "2" "0x01"
emit_hmr_variant "gen3" "3" "5" "0x01"
emit_hmr_variant "bad"  "9" "1" "0x02"

echo "=== [3/5] Auditing Hmr.law Axioms (Standard 3 Axioms Only, Zero sorry/native_decide) ==="
check_guard "audit-hmr-axioms"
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
AUDIT_LEAN="$TASK/tmp/AuditHmrLaw.lean"
cat > "$AUDIT_LEAN" <<'LEAN'
import Hmr
#print axioms Hmr.law
LEAN

for name in gen1 gen2 gen3 bad; do
  LOG="$TASK/evidence/hmr_axioms_${name}.log"
  (
    acquire_compile_locks
    LEAN_PATH="$TASK/projects/$name/.lakeport/build/linux/olean:$CLOSURE_OLEAN_DIR:$LEAN_HOME/lib/lean" \
      "$LEAN_HOME/bin/lean" "$AUDIT_LEAN" > "$LOG" 2>&1
  )
  cat "$LOG"
  python3 "$FIXTURE_DIR/verify_lean_axioms.py" --log "$LOG" --fixture "$AUDIT_LEAN"
done

echo "=== [4/5] Compiling Gen1 In-Proc Test + Gen2/Gen3/Bad .lpdev.so Modules (-Wall -Wextra -Werror) ==="
check_guard "compile-hmr-221"
read -r -a GTK_CFLAGS <<< "$(pkg-config --cflags gtk4 pangocairo pangoft2 cairo fontconfig)"
read -r -a GTK_LIBS <<< "$(pkg-config --libs gtk4 pangocairo pangoft2 cairo fontconfig)"

TEST_BIN="$TASK/build/linux_compiled_hmr_inproc_test_221"
GEN2_SO="$TASK/build/gen2/gen2.lpdev.so"
GEN3_SO="$TASK/build/gen3/gen3.lpdev.so"
BAD_SO="$TASK/build/bad/bad.lpdev.so"

(
  acquire_compile_locks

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

  for name in gen1 gen2 gen3 bad; do
    cdir="$TASK/projects/$name/.lakeport/native/linux/c"
    bdir="$TASK/build/$name"
    cp -f "$TASK/projects/$name/.lakeport/native/linux/bundle.lpcss" "$bdir/bundle.lpcss"
    objs=()
    for cf in "$cdir"/*.c; do
      bn=$(basename "$cf" .c)
      cc -O2 -fPIC -DNDEBUG -ffunction-sections -fdata-sections -w \
        -I "$LEAN_HOME/include" -c "$cf" -MMD -MF "$bdir/${bn}.o.d" -o "$bdir/${bn}.o"
      objs+=("$bdir/${bn}.o")
    done
    if [ "$name" != "gen1" ]; then
      cc -O2 -shared -Wl,--no-undefined -Wl,-Bsymbolic \
        -Wl,--version-script="$N/dev/module.exports" \
        "$TASK/build/runtime_module.o" \
        "$TASK/build/lakeport_runtime.o" \
        "${objs[@]}" \
        "$CLOSURE_ARCHIVE" \
        -L "$LEAN_HOME/lib/lean" -Wl,-rpath,"$LEAN_HOME/lib/lean" -lleanshared \
        -lpthread -ldl -lrt -lm \
        -o "$bdir/${name}.lpdev.so"
    fi
  done

  GEN1_OBJS=()
  for of in "$TASK/build/gen1"/*.o; do
    GEN1_OBJS+=("$of")
  done

  cc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -ffunction-sections -fdata-sections \
    -I "$W" -I "$L" -I "$N" "${GTK_CFLAGS[@]}" \
    -MMD -MF "$TEST_BIN.o.d" \
    "$FIXTURE_DIR/linux_compiled_hmr_inproc_test.c" \
    "${GEN1_OBJS[@]}" \
    "$TASK/build/lakeport_runtime.o" \
    "$TASK/build/lp2_wire_native.o" \
    "$TASK/build/lpcss_native.o" \
    "$TASK/build/layout_native.o" \
    "$TASK/build/lp_native_pure.o" \
    "$TASK/build/text_pango_native.o" \
    "$TASK/build/native_text.o" \
    "$TASK/build/native_style_engine.o" \
    "$TASK/build/json_mini.o" \
    "$TASK/build/module_loader.o" \
    "$CLOSURE_ARCHIVE" \
    -L "$LEAN_HOME/lib/lean" -lStd -Wl,--start-group -lInit -lleanrt -Wl,--end-group \
    -L "$LEAN_HOME/lib" -Wl,-Bstatic -luv -lgmp -lc++ -lc++abi -lunwind -Wl,-Bdynamic \
    "${GTK_LIBS[@]}" -Wl,--gc-sections -lpthread -ldl -lrt -lm \
    -o "$TEST_BIN"
)

echo "=== [5/5] Running Live GTK4 Positive No-Native-View HMR + Native Composition Test Under Xvfb + Private D-Bus ==="
check_guard "run-hmr-221"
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

/usr/bin/Xvfb "$PICK_DISPLAY" -screen 0 640x600x24 -nolisten tcp -noreset \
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

dbus-run-session -- bash -euo pipefail -c '
  timeout 60 "'"$TEST_BIN"'" \
    "'"$TASK/build/gen1/bundle.lpcss"'" \
    "'"$BAD_SO"'" \
    "'"$GEN2_SO"'" \
    "'"$GEN3_SO"'" \
    "'"$TASK/build"'" 2>&1 \
    | tee "'"$TASK/evidence/hmr_inproc_221.log"'"
'

python3 "$FIXTURE_DIR/source_inventory.py" verify --repo "$ROOT" --snapshot "$TASK/evidence/source-inventory-before.json" --build "$TASK/build" --out "$TASK/evidence/compiler-dependencies.json"

python3 - "$TASK" "$CLOSURE_RECEIPT" "$CLOSURE_ARCHIVE" "$OVERLAY_221" "$CLI_BIN" \
  "$L/layout_native.c" "$GEN2_SO" "$GEN3_SO" "$BAD_SO" "$TEST_BIN" "$L" "$FIXTURE_DIR" <<'PY'
import hashlib, json, pathlib, sys
(task, rcpt, arch, ovl, cli, layout_c, gen2_so, gen3_so, bad_so, test_bin,
 linux_dir, fixture_dir) = [pathlib.Path(x) for x in sys.argv[1:]]
def sha256(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()

provenance_path = task / "evidence" / "cli-provenance.json"
provenance = json.loads(provenance_path.read_text()) if provenance_path.exists() else None
if provenance is not None and not provenance.get("ok"):
    raise SystemExit("FATAL: CLI provenance was not admitted")

host_sources = {
    "lakeport_linux_host.c": linux_dir / "lakeport_linux_host.c",
    "host/host_state.h": linux_dir / "host" / "host_state.h",
    "host/host_password_surface.inc": linux_dir / "host" / "host_password_surface.inc",
    "host/host_native_inputs.inc": linux_dir / "host" / "host_native_inputs.inc",
    "host/host_frame_pipeline.inc": linux_dir / "host" / "host_frame_pipeline.inc",
    "host/host_a11y.inc": linux_dir / "host" / "host_a11y.inc",
    "host/host_gestures.inc": linux_dir / "host" / "host_gestures.inc",
    "dev_hmr.inc": linux_dir / "dev_hmr.inc",
    "dev_watch.inc": linux_dir / "dev_watch.inc",
    "linux_compiled_hmr_inproc_test.c": fixture_dir / "linux_compiled_hmr_inproc_test.c",
    "verify_lean_axioms.py": fixture_dir / "verify_lean_axioms.py",
}

receipt = {
    "schema": "lakeport.linux-compiled-hmr-221/2",
    "component_scope": ("observed-cli + selected-221-sdk + current-linux-gtk-host"
                        if provenance is not None else "legacy-cli + selected-221-sdk + current-linux-gtk-host"),
    "cli_provenance": provenance,
    "cli_provenance_path": str(provenance_path) if provenance is not None else None,
    "cli_provenance_sha256": sha256(provenance_path) if provenance is not None else None,
    "hmr_mode": "positive-actual-lean-no-native-view-checkpoint-restore-and-synthetic-native-ime-deferral",
    "inputs_sha256": {
        "closure_221_receipt_json": sha256(rcpt),
        "libComponentEntry2Closure_linux_a_221": sha256(arch),
        "toolchain_overlay_221_json": sha256(ovl),
        "selected_cli_bin": sha256(cli),
        "layout_native_c": sha256(layout_c),
        "hmr_axioms_gen1_log": sha256(task / "evidence" / "hmr_axioms_gen1.log"),
        "hmr_axioms_gen2_log": sha256(task / "evidence" / "hmr_axioms_gen2.log"),
        "hmr_axioms_gen3_log": sha256(task / "evidence" / "hmr_axioms_gen3.log"),
        "hmr_axioms_bad_log": sha256(task / "evidence" / "hmr_axioms_bad.log"),
    },
    "host_sources_sha256": {k: sha256(p) for k, p in host_sources.items()},
    "source_inventory_and_user_dependencies": {
        "path": str(task / "evidence" / "compiler-dependencies.json"),
        "sha256": sha256(task / "evidence" / "compiler-dependencies.json"),
        "system_headers_included": False,
    },
    "outputs_sha256": {
        "linux_compiled_hmr_inproc_test_221": sha256(test_bin),
        "gen2_lpdev_so": sha256(gen2_so),
        "gen3_lpdev_so": sha256(gen3_so),
        "bad_lpdev_so": sha256(bad_so),
        "hmr_inproc_221_log": sha256(task / "evidence" / "hmr_inproc_221.log"),
    },
    "result": "PASS",
}
(task / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
print(f"Wrote HMR 221 receipt: {task / 'receipt.json'}")
PY

echo "PASS: Current-221 actual-Lean positive no-native-view HMR suite completed cleanly. Evidence: $TASK"
