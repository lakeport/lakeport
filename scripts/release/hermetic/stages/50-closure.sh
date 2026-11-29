#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERMETIC_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib.sh
source "${LAKEPORT_HERMETIC_LIB:-$HERMETIC_DIR/lib.sh}"

WORK_ARG="${WORK:-}"
TARGET_ARG="${TARGET:-}"
ANDROID_ABIS_DEFAULT="arm64-v8a x86_64"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --work) WORK_ARG="${2:?missing --work}"; shift 2 ;;
    --work=*) WORK_ARG="${1#*=}"; shift ;;
    --target) TARGET_ARG="${2:?missing --target}"; shift 2 ;;
    --target=*) TARGET_ARG="${1#*=}"; shift ;;
    --help|-h)
      echo "Usage: stages/50-closure.sh --work <dir> --target <target>"
      exit 0
      ;;
    *) echo "50-closure.sh: unknown option '$1'" >&2; exit 2 ;;
  esac
done

if [[ -z "$WORK_ARG" || -z "$TARGET_ARG" ]]; then
  echo "50-closure.sh: --work and --target (or WORK/TARGET env) are required" >&2
  exit 2
fi

hermetic_init "$WORK_ARG" "$TARGET_ARG"

TC_OUT="$(stage_out_of 10-toolchains)"
WEBRT_OUT="$(stage_out_of 20-webrt)"
CLI_OUT="$(stage_out_of 40-cli)"

ANDROID_OUT=""
if ANDROID_OUT_TRY="$(stage_out_of 30-android-runtime 2>/dev/null)"; then
  ANDROID_OUT="$ANDROID_OUT_TRY"
fi

STAGE_INPUTS=(
  "$WORK/stages/10-toolchains/receipt.json"
  "$WORK/stages/20-webrt/receipt.json"
  "$WORK/stages/40-cli/receipt.json"
  "$HERMETIC_ROOT/tools/build-runtime-closure.py"
  "$HERMETIC_ROOT/tools/verify-runtime-closure.py"
  "$HERMETIC_ROOT/packages/lakeport-web"
  "$HERMETIC_ROOT/packages/lakeport-style"
  "$HERMETIC_ROOT/packages/lakeport-router"
  "$HERMETIC_ROOT/packages/lakeport-effects"
  "$HERMETIC_ROOT/packages/lakeport-json"
  "$HERMETIC_ROOT/packages/lakeport-xml"
)
if [[ -n "$ANDROID_OUT" && -f "$WORK/stages/30-android-runtime/receipt.json" ]]; then
  STAGE_INPUTS+=("$WORK/stages/30-android-runtime/receipt.json")
fi
stage_input "${STAGE_INPUTS[@]}"

rc=0
stage_begin 50-closure || rc=$?
if [[ "$rc" -eq 10 ]]; then
  exit 0
elif [[ "$rc" -ne 0 ]]; then
  exit "$rc"
fi

# Resolve stage outputs cleanly (support both webrt/std/libStd.a and std/libStd.a)
STD_ARCHIVE="$WEBRT_OUT/webrt/std/libStd.a"
if [[ ! -f "$STD_ARCHIVE" && -f "$WEBRT_OUT/std/libStd.a" ]]; then
  STD_ARCHIVE="$WEBRT_OUT/std/libStd.a"
fi
WEBRT_DIR="$WEBRT_OUT/webrt"
if [[ ! -d "$WEBRT_DIR/build" && -d "$WEBRT_OUT/build" ]]; then
  WEBRT_DIR="$WEBRT_OUT"
fi

EMPTY_EM_CACHE="$STAGE_DIR/empty-em-cache"
rm -rf "$EMPTY_EM_CACHE"
mkdir -p "$EMPTY_EM_CACHE"

GEN_CONFIG="$STAGE_DIR/toolchain-closure.json"
python3 -I - "$GEN_CONFIG" "$TC_OUT" "$WEBRT_DIR" "$STD_ARCHIVE" "$EMPTY_EM_CACHE" "$ANDROID_OUT" <<'PY'
import json, pathlib, sys

out_cfg = pathlib.Path(sys.argv[1])
tc_out = pathlib.Path(sys.argv[2]).resolve()
webrt_dir = pathlib.Path(sys.argv[3]).resolve()
std_archive = pathlib.Path(sys.argv[4]).resolve()
empty_em = pathlib.Path(sys.argv[5]).resolve()
android_out = pathlib.Path(sys.argv[6]).resolve() if sys.argv[6] else None

cfg = {
    "leanTcDir": str(tc_out / "lean"),
    "emsdkDir": str(tc_out / "emsdk"),
    "webrtDir": str(webrt_dir),
    "stdArchive": str(std_archive),
    "emCacheSource": str(empty_em),
}
if (tc_out / "ndk").is_dir():
    cfg["androidNdkDir"] = str(tc_out / "ndk")
if android_out and (android_out / "android").is_dir():
    cfg["androidRuntimeDir"] = str(android_out / "android")
    cfg["androidClosureDir"] = str(android_out / "android")

out_cfg.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
PY

CLOSURE_OUT="$STAGE_OUT/closure"
mkdir -p "$CLOSURE_OUT"

# Run build-runtime-closure.py hermetically: pass --config AND set LAKEPORT_TOOLCHAIN_CONFIG
# so neither the script nor WasmNatLit/Toolchain ever probes .lakeport/toolchain.json.
# Pass LAKEPORT_LOCK_DIR pointing to the canonical host lock dir so build-runtime-closure.py
# acquires and releases pure-compile.lock -> lean-build.lock per compiler invocation instead of
# monopolizing the locks across all 200+ modules in a single hold.
REAL_HOME_LOCK="$(python3 -I -c 'import os,pwd; print(pwd.getpwuid(os.getuid()).pw_dir)')"
CANONICAL_LOCK_DIR="${HERMETIC_HOST_LOCK_DIR:-${LAKEPORT_ORIG_HOME:-$REAL_HOME_LOCK}/.cache/lakeport/locks}"
mkdir -p "$CANONICAL_LOCK_DIR"

# Yield briefly with no locks held before invoking per-command locked builds
_YIELD_S="${HERMETIC_LOCK_YIELD_S:-${LAKEPORT_LOCK_YIELD_SECONDS:-30}}"
if [[ "$_YIELD_S" =~ ^[0-9]+$ && "$_YIELD_S" -gt 0 ]]; then
  sleep "$_YIELD_S"
fi

if ! run_clean env \
    "LAKEPORT_TOOLCHAIN_CONFIG=$GEN_CONFIG" \
    "LAKEPORT_REPO=$HERMETIC_ROOT" \
    "LAKEPORT_HERMETIC=1" \
    "LAKEPORT_LOCK_DIR=$CANONICAL_LOCK_DIR" \
    "EM_CONFIG=$TC_OUT/emsdk/.emscripten" \
    python3 -I "$HERMETIC_ROOT/tools/build-runtime-closure.py" \
      --config "$GEN_CONFIG" \
      --cli-olean "$CLI_OUT/cli-olean" \
      --out "$CLOSURE_OUT"; then
  stage_end failed "tools/build-runtime-closure.py failed"
  exit 1
fi

# Verify closure receipt integrity
if ! run_clean python3 -I "$HERMETIC_ROOT/tools/verify-runtime-closure.py" "$CLOSURE_OUT/receipt.json"; then
  stage_end failed "tools/verify-runtime-closure.py failed"
  exit 1
fi

# Remove transient em-cache created inside closure/ during emcc -c so stage 50 out stays minimal & clean
rm -rf "$CLOSURE_OUT/em-cache" "$CLOSURE_OUT/tmp"

# Sub-step: Android framework closure archives via `<stage40>/bin/lakeport internal android-framework`
EXE_EXT=""
[[ "$TARGET" == win32-* ]] && EXE_EXT=".exe"
CLI_BIN="$CLI_OUT/bin/lakeport${EXE_EXT}"
mkdir -p "$STAGE_OUT/android"

ANDROID_FW_STATUS="blocked"
ANDROID_FW_REASON=""
ANDROID_FW_ABIS=()

# Check whether stage-40 CLI supports `internal android-framework` (implemented by worker C).
# Pass LAKEPORT_TOOLCHAIN_CONFIG so Toolchain.config initialize never probes .lakeport/toolchain.json.
HAS_ANDROID_FW_CMD=0
if run_clean env "LAKEPORT_TOOLCHAIN_CONFIG=$GEN_CONFIG" "LAKEPORT_REPO=$HERMETIC_ROOT" \
    "$CLI_BIN" internal android-framework --help >/dev/null 2>&1; then
  HAS_ANDROID_FW_CMD=1
fi

if [[ "$HAS_ANDROID_FW_CMD" -eq 0 ]]; then
  ANDROID_FW_STATUS="blocked"
  ANDROID_FW_REASON="stage-40 CLI does not support 'internal android-framework'"
elif [[ -z "$ANDROID_OUT" || ! -d "$ANDROID_OUT/android" ]]; then
  ANDROID_FW_STATUS="blocked"
  ANDROID_FW_REASON="stage 30-android-runtime output not available"
elif [[ ! -d "$TC_OUT/ndk" ]]; then
  ANDROID_FW_STATUS="blocked"
  ANDROID_FW_REASON="stage 10-toolchains output missing ndk/"
else
  # Generate config with closure paths + sha256 pins for NDK tools & android runtime
  FW_CONFIG="$STAGE_DIR/toolchain-android-framework.json"
  python3 -I - "$FW_CONFIG" "$GEN_CONFIG" "$CLOSURE_OUT" "$TC_OUT/ndk" "$ANDROID_OUT/android" <<'PY'
import hashlib, json, pathlib, sys

out_cfg = pathlib.Path(sys.argv[1])
base_cfg = json.loads(pathlib.Path(sys.argv[2]).read_text(encoding="utf-8"))
closure_out = pathlib.Path(sys.argv[3]).resolve()
ndk_dir = pathlib.Path(sys.argv[4]).resolve()
android_dir = pathlib.Path(sys.argv[5]).resolve()

def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

sha_map = {}
prebuilt_root = ndk_dir / "toolchains/llvm/prebuilt"
if prebuilt_root.is_dir():
    for host_dir in sorted(prebuilt_root.iterdir()):
        bin_dir = host_dir / "bin"
        if not bin_dir.is_dir():
            continue
        for tool in (
            "clang", "ld.lld", "llvm-strip", "llvm-readelf", "llvm-nm", "llvm-ar",
            "aarch64-linux-android24-clang", "aarch64-linux-android24-clang++",
            "x86_64-linux-android24-clang", "x86_64-linux-android24-clang++",
        ):
            tp = bin_dir / tool
            if tp.is_file():
                sha_map[str(tp)] = sha256_file(tp)

base_cfg["closureReleaseDir"] = str(closure_out)
base_cfg["closureArchive"] = str(closure_out / "archives/libComponentEntry2Closure.a")
base_cfg["oleanBaseSource"] = str(closure_out / "lib")
base_cfg["androidNdkDir"] = str(ndk_dir)
base_cfg["androidRuntimeDir"] = str(android_dir)
base_cfg["androidClosureDir"] = str(android_dir)
base_cfg["sha256"] = sha_map
out_cfg.write_text(json.dumps(base_cfg, indent=2) + "\n", encoding="utf-8")
PY

  LOCK_FILE_PATH="${LAKEPORT_INPUT_LOCK:-$HERMETIC_ROOT/packages/lakeport-cli/release-inputs.lock.json}"
  ANDROID_FW_STATUS="passed"
  ANDROID_FW_REASON="compiled libLakeportFramework_android.a for all Android ABIs"
  for abi in $ANDROID_ABIS_DEFAULT; do
    mkdir -p "$STAGE_OUT/android/$abi"
    FW_OUT="$STAGE_OUT/android/$abi/libLakeportFramework_android.a"
    if ! with_compile_locks run_clean env \
        "LAKEPORT_TOOLCHAIN_CONFIG=$FW_CONFIG" \
        "LAKEPORT_REPO=$HERMETIC_ROOT" \
        "LAKEPORT_RELEASE_INPUTS_LOCK=$LOCK_FILE_PATH" \
        "LAKEPORT_HOME=$STAGE_DIR/fw-home-$abi" \
        "LAKEPORT_TASK_DIR=$STAGE_DIR/fw-task-$abi" \
        "$CLI_BIN" internal android-framework \
          --abi "$abi" \
          --closure "$CLOSURE_OUT" \
          --android-runtime "$ANDROID_OUT/android" \
          --ndk "$TC_OUT/ndk" \
          --out "$FW_OUT" \
          --receipt "${FW_OUT}.receipt.json"; then
      rm -rf "$STAGE_DIR/fw-task-$abi" "$STAGE_DIR/fw-home-$abi"
      stage_end failed "lakeport internal android-framework failed for ABI $abi"
      exit 1
    fi
    rm -rf "$STAGE_DIR/fw-task-$abi" "$STAGE_DIR/fw-home-$abi"
    ANDROID_FW_ABIS+=("$abi")
  done
fi

python3 -I - "$STAGE_OUT/android/framework-status.json" "$ANDROID_FW_STATUS" "$ANDROID_FW_REASON" "${ANDROID_FW_ABIS[@]+"${ANDROID_FW_ABIS[@]}"}" <<'PY'
import json, pathlib, sys

out_p = pathlib.Path(sys.argv[1])
status = sys.argv[2]
reason = sys.argv[3]
abis = sys.argv[4:]
payload = {
    "schema": "lakeport.android-framework-substep/1",
    "status": status,
    "reason": reason,
    "abis": abis,
}
out_p.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
PY

STAGE_REASON="web runtime closure built and verified; android-framework sub-step: ${ANDROID_FW_STATUS}"
if [[ -n "$ANDROID_FW_REASON" ]]; then
  STAGE_REASON="${STAGE_REASON} (${ANDROID_FW_REASON})"
fi

stage_end passed "$STAGE_REASON"

# Record structured sub-step status inside receipt.json without altering lib.sh schema
if [[ -f "$STAGE_DIR/receipt.json" ]]; then
  python3 -I - "$STAGE_DIR/receipt.json" "$ANDROID_FW_STATUS" "$ANDROID_FW_REASON" "${ANDROID_FW_ABIS[@]+"${ANDROID_FW_ABIS[@]}"}" <<'PY'
import json, pathlib, sys
rp = pathlib.Path(sys.argv[1])
data = json.loads(rp.read_text(encoding="utf-8"))
data["substeps"] = {
    "web-closure": {"status": "passed"},
    "android-framework": {
        "status": sys.argv[2],
        "reason": sys.argv[3],
        "abis": sys.argv[4:],
    },
}
rp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY
fi
