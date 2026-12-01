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

APPLE_OUT=""
if APPLE_OUT_TRY="$(stage_out_of 35-apple-runtime 2>/dev/null)"; then
  APPLE_OUT="$APPLE_OUT_TRY"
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
if [[ -n "$APPLE_OUT" && -f "$WORK/stages/35-apple-runtime/receipt.json" ]]; then
  STAGE_INPUTS+=("$WORK/stages/35-apple-runtime/receipt.json")
fi
stage_input "${STAGE_INPUTS[@]}"

# If a prior failed 50-closure attempt already produced a verified closure/receipt.json,
# preserve it across stage_begin so build-runtime-closure.py can cryptographically verify
# every tool/source/artifact SHA-256 instead of recompiling unchanged modules from scratch.
_PREV_CLOSURE_SEED=""
if [[ -f "$WORK/stages/50-closure/out/closure/receipt.json" ]]; then
  _prev_st=""
  if [[ -f "$WORK/stages/50-closure/receipt.json" ]]; then
    _prev_st="$("$HERMETIC_PYTHON" -I -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8")).get("status",""))' "$WORK/stages/50-closure/receipt.json" 2>/dev/null || true)"
  fi
  if [[ "$_prev_st" != "passed" ]]; then
    _PREV_CLOSURE_SEED="$WORK/stages/50-closure/.closure-seed.$$"
    rm -rf "$_PREV_CLOSURE_SEED"
    mv "$WORK/stages/50-closure/out/closure" "$_PREV_CLOSURE_SEED"
  fi
fi

rc=0
stage_begin 50-closure || rc=$?
if [[ "$rc" -eq 10 ]]; then
  [[ -n "$_PREV_CLOSURE_SEED" ]] && rm -rf "$_PREV_CLOSURE_SEED"
  exit 0
elif [[ "$rc" -ne 0 ]]; then
  [[ -n "$_PREV_CLOSURE_SEED" ]] && rm -rf "$_PREV_CLOSURE_SEED"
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
"$HERMETIC_PYTHON" -I - "$(_hermetic_to_native_path "$GEN_CONFIG")" "$(_hermetic_to_native_path "$TC_OUT")" "$(_hermetic_to_native_path "$WEBRT_DIR")" "$(_hermetic_to_native_path "$STD_ARCHIVE")" "$(_hermetic_to_native_path "$EMPTY_EM_CACHE")" "$( [[ -n "$ANDROID_OUT" ]] && _hermetic_to_native_path "$ANDROID_OUT" || true )" <<'PY'
import json, pathlib, sys

out_cfg = pathlib.Path(sys.argv[1])
tc_out = pathlib.Path(sys.argv[2]).resolve()
webrt_dir = pathlib.Path(sys.argv[3]).resolve()
std_archive = pathlib.Path(sys.argv[4]).resolve()
empty_em = pathlib.Path(sys.argv[5]).resolve()
android_out = pathlib.Path(sys.argv[6]).resolve() if sys.argv[6] else None

cfg = {
    "leanTcDir": (tc_out / "lean").as_posix(),
    "emsdkDir": (tc_out / "emsdk").as_posix(),
    "webrtDir": webrt_dir.as_posix(),
    "stdArchive": std_archive.as_posix(),
    "emCacheSource": empty_em.as_posix(),
}
if (tc_out / "ndk").is_dir():
    cfg["androidNdkDir"] = (tc_out / "ndk").as_posix()
if android_out and (android_out / "android").is_dir():
    cfg["androidRuntimeDir"] = (android_out / "android").as_posix()
    cfg["androidClosureDir"] = (android_out / "android").as_posix()

out_cfg.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
PY

CLOSURE_OUT="$STAGE_OUT/closure"
if [[ -n "$_PREV_CLOSURE_SEED" && -d "$_PREV_CLOSURE_SEED" ]]; then
  rm -rf "$CLOSURE_OUT"
  mv "$_PREV_CLOSURE_SEED" "$CLOSURE_OUT"
else
  mkdir -p "$CLOSURE_OUT"
fi

# Run build-runtime-closure.py hermetically: pass --config AND set LAKEPORT_TOOLCHAIN_CONFIG
# so neither the script nor WasmNatLit/Toolchain ever probes .lakeport/toolchain.json.
# Pass LAKEPORT_LOCK_DIR pointing to the canonical host lock dir so build-runtime-closure.py
# acquires and releases pure-compile.lock -> lean-build.lock per compiler invocation instead of
# monopolizing the locks across all 200+ modules in a single hold.
REAL_HOME_LOCK="$("$HERMETIC_PYTHON" -I -c 'import os,pathlib,sys
if sys.platform == "win32":
    print(pathlib.Path(os.environ.get("USERPROFILE") or pathlib.Path.home()).as_posix())
else:
    import pwd
    print(pwd.getpwuid(os.getuid()).pw_dir)')"
CANONICAL_LOCK_DIR="${HERMETIC_HOST_LOCK_DIR:-${LAKEPORT_ORIG_HOME:-$REAL_HOME_LOCK}/.cache/lakeport/locks}"
mkdir -p "$CANONICAL_LOCK_DIR"

# Yield briefly with no locks held before invoking per-command locked builds
_YIELD_S="${HERMETIC_LOCK_YIELD_S:-${LAKEPORT_LOCK_YIELD_SECONDS:-30}}"
if [[ "$_YIELD_S" =~ ^[0-9]+$ && "$_YIELD_S" -gt 0 ]]; then
  sleep "$_YIELD_S"
fi

# The closure builder takes the canonical locks per compile command (bounded wait, unlocked
# yields). Pipeline lock-wait class: 3600 s. Exit 75 = compile lock timeout -> receipt `blocked`.
_cl_rc=0
run_clean env \
    "LAKEPORT_TOOLCHAIN_CONFIG=$(_hermetic_to_native_path "$GEN_CONFIG")" \
    "LAKEPORT_REPO=$(_hermetic_to_native_path "$HERMETIC_ROOT")" \
    "LAKEPORT_HERMETIC=1" \
    "LAKEPORT_LOCK_DIR=$(_hermetic_to_native_path "$CANONICAL_LOCK_DIR")" \
    "LAKEPORT_COMPILE_LOCK_WAIT_SEC=${HERMETIC_LOCK_WAIT_S:-3600}" \
    "EM_CONFIG=$(_hermetic_to_native_path "$TC_OUT/emsdk/.emscripten")" \
    "$HERMETIC_PYTHON" -I "$(_hermetic_to_native_path "$HERMETIC_ROOT/tools/build-runtime-closure.py")" \
      --config "$(_hermetic_to_native_path "$GEN_CONFIG")" \
      --cli-olean "$(_hermetic_to_native_path "$CLI_OUT/cli-olean")" \
      --out "$(_hermetic_to_native_path "$CLOSURE_OUT")" || _cl_rc=$?
if [[ "$_cl_rc" -eq 75 ]]; then
  stage_end blocked "compile lock timeout in tools/build-runtime-closure.py (${HERMETIC_LOCK_WAIT_S:-3600}s)"
  exit 75
elif [[ "$_cl_rc" -ne 0 ]]; then
  stage_end failed "tools/build-runtime-closure.py failed (exit $_cl_rc)"
  exit 1
fi

# Verify closure receipt integrity
if ! run_clean "$HERMETIC_PYTHON" -I "$(_hermetic_to_native_path "$HERMETIC_ROOT/tools/verify-runtime-closure.py")" "$(_hermetic_to_native_path "$CLOSURE_OUT/receipt.json")"; then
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
if run_clean env \
    "LAKEPORT_TOOLCHAIN_CONFIG=$(_hermetic_to_native_path "$GEN_CONFIG")" \
    "LAKEPORT_REPO=$(_hermetic_to_native_path "$HERMETIC_ROOT")" \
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
  "$HERMETIC_PYTHON" -I - "$(_hermetic_to_native_path "$FW_CONFIG")" "$(_hermetic_to_native_path "$GEN_CONFIG")" "$(_hermetic_to_native_path "$CLOSURE_OUT")" "$(_hermetic_to_native_path "$TC_OUT/ndk")" "$(_hermetic_to_native_path "$ANDROID_OUT/android")" <<'PY'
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
            for ext in ("", ".exe", ".cmd"):
                tp = bin_dir / (tool + ext)
                if tp.is_file():
                    sha_map[tp.as_posix()] = sha256_file(tp)

base_cfg["closureReleaseDir"] = closure_out.as_posix()
base_cfg["closureArchive"] = (closure_out / "archives/libComponentEntry2Closure.a").as_posix()
base_cfg["oleanBaseSource"] = (closure_out / "lib").as_posix()
base_cfg["androidNdkDir"] = ndk_dir.as_posix()
base_cfg["androidRuntimeDir"] = android_dir.as_posix()
base_cfg["androidClosureDir"] = android_dir.as_posix()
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
        "LAKEPORT_TOOLCHAIN_CONFIG=$(_hermetic_to_native_path "$FW_CONFIG")" \
        "LAKEPORT_REPO=$(_hermetic_to_native_path "$HERMETIC_ROOT")" \
        "LAKEPORT_RELEASE_INPUTS_LOCK=$(_hermetic_to_native_path "$LOCK_FILE_PATH")" \
        "LAKEPORT_HOME=$(_hermetic_to_native_path "$STAGE_DIR/fw-home-$abi")" \
        "LAKEPORT_TASK_DIR=$(_hermetic_to_native_path "$STAGE_DIR/fw-task-$abi")" \
        "$CLI_BIN" internal android-framework \
          --abi "$abi" \
          --closure "$(_hermetic_to_native_path "$CLOSURE_OUT")" \
          --android-runtime "$(_hermetic_to_native_path "$ANDROID_OUT/android")" \
          --ndk "$(_hermetic_to_native_path "$TC_OUT/ndk")" \
          --out "$(_hermetic_to_native_path "$FW_OUT")" \
          --receipt "$(_hermetic_to_native_path "${FW_OUT}.receipt.json")"; then
      rm -rf "$STAGE_DIR/fw-task-$abi" "$STAGE_DIR/fw-home-$abi"
      stage_end failed "lakeport internal android-framework failed for ABI $abi"
      exit 1
    fi
    rm -rf "$STAGE_DIR/fw-task-$abi" "$STAGE_DIR/fw-home-$abi"
    ANDROID_FW_ABIS+=("$abi")
  done
fi

"$HERMETIC_PYTHON" -I - "$(_hermetic_to_native_path "$STAGE_OUT/android/framework-status.json")" "$ANDROID_FW_STATUS" "$ANDROID_FW_REASON" "${ANDROID_FW_ABIS[@]+"${ANDROID_FW_ABIS[@]}"}" <<'PY'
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

# Sub-step: Apple framework closure archives (darwin-* with stage 35-apple-runtime)
APPLE_FW_STATUS="unsupported"
APPLE_FW_REASON="stage 35-apple-runtime not available on this host/target"
APPLE_FW_SLICES=()

if [[ "$(uname -s)" == "Darwin" && "$TARGET" == darwin-* && -n "$APPLE_OUT" && -d "$APPLE_OUT/apple" ]]; then
  mkdir -p "$STAGE_OUT/apple"
  APPLE_FW_STATUS="passed"
  APPLE_FW_REASON="compiled libLakeportFramework_{ios,macos}.a for all Apple slices"
  for slice_dir in "$APPLE_OUT/apple"/*; do
    [[ -d "$slice_dir" && -f "$slice_dir/receipt.json" ]] || continue
    slice="$(basename "$slice_dir")"
    mkdir -p "$STAGE_OUT/apple/$slice"
    if ! with_compile_locks run_clean ZERO_AR_DATE=1 /usr/bin/python3 -I - \
        "$slice" "$slice_dir" "$CLOSURE_OUT" "$STAGE_OUT/apple/$slice" "$STAGE_DIR/apple-fw-$slice" "${JOBS:-4}" <<'PY'
import concurrent.futures, hashlib, json, pathlib, shutil, subprocess, sys

slice_name = sys.argv[1]
slice_dir = pathlib.Path(sys.argv[2]).resolve()
closure_out = pathlib.Path(sys.argv[3]).resolve()
out_dir = pathlib.Path(sys.argv[4]).resolve()
tmp_dir = pathlib.Path(sys.argv[5]).resolve()
jobs = int(sys.argv[6])

rec = json.loads((slice_dir / "receipt.json").read_text(encoding="utf-8"))
triple = rec["triple"]
sdk = rec["sdk"]
sfx = "macos" if slice_name.startswith("macos-") else "ios"
out_a = out_dir / f"libLakeportFramework_{sfx}.a"

sdk_path = subprocess.check_output(["/usr/bin/xcrun", "--sdk", sdk, "--show-sdk-path"], text=True).strip()
clang_bin = subprocess.check_output(["/usr/bin/xcrun", "--sdk", sdk, "--find", "clang"], text=True).strip()
libtool_bin = subprocess.check_output(["/usr/bin/xcrun", "--sdk", sdk, "--find", "libtool"], text=True).strip()

closure_c_dir = closure_out / "c"
c_files = sorted(p for p in closure_c_dir.rglob("*.c") if p.is_file() and not p.name.endswith(".w32.c"))
if not c_files:
    raise SystemExit(f"50-closure: no closure C files found in {closure_c_dir}")

if tmp_dir.exists():
    shutil.rmtree(tmp_dir)
tmp_dir.mkdir(parents=True, exist_ok=True)
inc_dir = slice_dir / "include"

cflags = [
    "-target", triple,
    "-isysroot", sdk_path,
    "-O1", "-DNDEBUG", "-fPIC", "-ffunction-sections", "-fdata-sections", "-w",
    f"-I{inc_dir}",
    f"-ffile-prefix-map={closure_c_dir}=/lakeport-src/closure-c",
    f"-fmacro-prefix-map={closure_c_dir}=/lakeport-src/closure-c",
    f"-ffile-prefix-map={inc_dir}=/lakeport-src/include",
    f"-fmacro-prefix-map={inc_dir}=/lakeport-src/include",
    f"-ffile-prefix-map={sdk_path}=/lakeport-sdk/{sdk}",
    f"-fmacro-prefix-map={sdk_path}=/lakeport-sdk/{sdk}",
]

def compile_one(cf: pathlib.Path) -> pathlib.Path:
    rel = cf.relative_to(closure_c_dir).as_posix()
    obj = tmp_dir / (rel[:-2].replace("/", "_") + ".o")
    r = subprocess.run([clang_bin, *cflags, "-c", str(cf), "-o", str(obj)], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"50-closure ({slice_name}): clang failed for {rel}:\n{r.stderr}")
    return obj

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    objs = list(pool.map(compile_one, c_files))

objs_sorted = sorted(objs, key=lambda p: p.name)
filelist = tmp_dir / "objs.filelist"
filelist.write_text("\n".join(str(o) for o in objs_sorted) + "\n", encoding="utf-8")
r = subprocess.run([libtool_bin, "-static", "-D", "-o", str(out_a), "-filelist", str(filelist)], capture_output=True, text=True)
if r.returncode != 0:
    raise RuntimeError(f"50-closure ({slice_name}): libtool failed:\n{r.stderr}")

def sha_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

fw_receipt = {
    "schema": "lakeport.apple-framework/1",
    "slice": slice_name,
    "triple": triple,
    "sdk": sdk,
    "archive": out_a.name,
    "archive_sha256": sha_file(out_a),
    "object_count": len(objs_sorted),
    "closure_receipt_sha256": sha_file(closure_out / "receipt.json"),
}
(out_dir / f"{out_a.name}.receipt.json").write_text(json.dumps(fw_receipt, indent=2) + "\n", encoding="utf-8")
shutil.rmtree(tmp_dir, ignore_errors=True)
print(f"50-closure: built apple/{slice_name}/{out_a.name} ({len(objs_sorted)} objects)", flush=True)
PY
    then
      rm -rf "$STAGE_DIR/apple-fw-$slice"
      stage_end failed "apple framework closure archive build failed for slice $slice"
      exit 1
    fi
    APPLE_FW_SLICES+=("$slice")
  done
fi

# Sub-step: Windows COFF framework closure archive (`win32-*` targets)
WIN_FW_STATUS="unsupported"
WIN_FW_REASON="Windows COFF closure only built for win32-* targets"
WIN_FW_ARCHS=()

if _hermetic_is_win32 && [[ "$TARGET" == win32-* ]]; then
  mkdir -p "$STAGE_OUT/windows/x64"
  WIN_FW_STATUS="passed"
  WIN_FW_REASON="compiled Windows COFF libComponentEntry2Closure.a (x64)"
  if ! with_compile_locks run_clean "$HERMETIC_PYTHON" -I - \
      "$(_hermetic_to_native_path "$TC_OUT/lean")" \
      "$(_hermetic_to_native_path "$CLOSURE_OUT")" \
      "$(_hermetic_to_native_path "$STAGE_OUT/windows/x64")" \
      "$(_hermetic_to_native_path "$STAGE_DIR/win-fw-x64")" \
      "${JOBS:-2}" <<'PY'
import concurrent.futures, hashlib, json, pathlib, shutil, subprocess, sys

tc_dir = pathlib.Path(sys.argv[1]).resolve()
closure_out = pathlib.Path(sys.argv[2]).resolve()
out_dir = pathlib.Path(sys.argv[3]).resolve()
tmp_dir = pathlib.Path(sys.argv[4]).resolve()
jobs = max(1, int(sys.argv[5]))

clang_exe = tc_dir / "bin/clang.exe"
ar_exe = tc_dir / "bin/llvm-ar.exe"
if not clang_exe.is_file() or not ar_exe.is_file():
    raise SystemExit(f"50-closure (win32): missing clang.exe or llvm-ar.exe in {tc_dir / 'bin'}")

closure_c_dir = closure_out / "c"
excluded = {"ComponentEntry2Root"}
c_files = sorted(
    (p for p in closure_c_dir.glob("*.c")
     if p.is_file() and not p.name.endswith(".w32.c") and p.stem not in excluded),
    key=lambda p: p.name.encode("utf-8"),
)
if not c_files:
    raise SystemExit(f"50-closure (win32): no closure C files found in {closure_c_dir}")

if tmp_dir.exists():
    shutil.rmtree(tmp_dir)
tmp_dir.mkdir(parents=True, exist_ok=True)

tcw = tc_dir.as_posix()
c_dir_posix = closure_c_dir.as_posix()
cflags = [
    "--target=x86_64-w64-windows-gnu",
    "-O3", "-DNDEBUG", "-w", "-nostdinc",
    f"--sysroot={tcw}",
    "-isystem", f"{tcw}/include/clang",
    "-I", f"{tcw}/include",
    "-pthread", "-fstack-clash-protection", "-ffp-contract=off",
    "-mno-incremental-linker-compatible",
    "-fdata-sections", "-ffunction-sections",
    f"-ffile-prefix-map={c_dir_posix}=/lakeport-src/closure-c",
    f"-fmacro-prefix-map={c_dir_posix}=/lakeport-src/closure-c",
    f"-ffile-prefix-map={tcw}=/lakeport-tc/lean",
    f"-fmacro-prefix-map={tcw}=/lakeport-tc/lean",
]

def compile_one(cf: pathlib.Path) -> pathlib.Path:
    obj = tmp_dir / (cf.stem + ".o")
    r = subprocess.run([str(clang_exe), *cflags, "-c", cf.as_posix(), "-o", obj.as_posix()],
                       capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"50-closure (win32): clang failed for {cf.name}:\n{r.stderr}")
    return obj

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    objs = list(pool.map(compile_one, c_files))

objs_sorted = sorted(objs, key=lambda p: p.name.encode("utf-8"))
out_a = out_dir / "libComponentEntry2Closure.a"
if out_a.exists():
    out_a.unlink()

# Pass response file so Windows command-line length limits (32 KB) cannot truncate the object list
rsp = tmp_dir / "objs.rsp"
rsp.write_text("\n".join(o.name for o in objs_sorted) + "\n", encoding="utf-8")
r = subprocess.run([str(ar_exe), "--format=gnu", "rcsD", out_a.as_posix(), f"@{rsp.as_posix()}"],
                   cwd=str(tmp_dir), capture_output=True, text=True)
if r.returncode != 0:
    raise RuntimeError(f"50-closure (win32): llvm-ar failed:\n{r.stderr}")

def sha_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

clang_ver = subprocess.check_output([str(clang_exe), "--version"], text=True).splitlines()[0].strip()
rec = {
    "schema": "lakeport.windows-closure/1",
    "arch": "x64",
    "triple": "x86_64-w64-windows-gnu",
    "archive": out_a.name,
    "archive_sha256": sha_file(out_a),
    "archive_bytes": out_a.stat().st_size,
    "object_count": len(objs_sorted),
    "excluded_stems": sorted(excluded),
    "modules": [cf.stem for cf in c_files],
    "closure_receipt_sha256": sha_file(closure_out / "receipt.json"),
    "clang_version": clang_ver,
    "clang_sha256": sha_file(clang_exe),
    "llvm_ar_sha256": sha_file(ar_exe),
}
(out_dir / "receipt.json").write_text(json.dumps(rec, indent=2) + "\n", encoding="utf-8")
shutil.rmtree(tmp_dir, ignore_errors=True)
print(f"50-closure: built windows/x64/{out_a.name} ({len(objs_sorted)} COFF objects, sha256={rec['archive_sha256'][:12]})", flush=True)
PY
  then
    rm -rf "$STAGE_DIR/win-fw-x64"
    stage_end failed "Windows COFF closure archive build failed"
    exit 1
  fi
  WIN_FW_ARCHS+=("x64")
fi

STAGE_REASON="web runtime closure built and verified; android-framework sub-step: ${ANDROID_FW_STATUS}; apple-framework sub-step: ${APPLE_FW_STATUS}; windows-closure sub-step: ${WIN_FW_STATUS}"
if [[ -n "$ANDROID_FW_REASON" ]]; then
  STAGE_REASON="${STAGE_REASON} (${ANDROID_FW_REASON})"
fi

stage_end passed "$STAGE_REASON"

# Record structured sub-step status inside receipt.json without altering lib.sh schema
if [[ -f "$STAGE_DIR/receipt.json" ]]; then
  "$HERMETIC_PYTHON" -I - "$(_hermetic_to_native_path "$STAGE_DIR/receipt.json")" \
    "$ANDROID_FW_STATUS" "$ANDROID_FW_REASON" "${#ANDROID_FW_ABIS[@]}" "${ANDROID_FW_ABIS[@]+"${ANDROID_FW_ABIS[@]}"}" \
    "$APPLE_FW_STATUS" "$APPLE_FW_REASON" "${#APPLE_FW_SLICES[@]}" "${APPLE_FW_SLICES[@]+"${APPLE_FW_SLICES[@]}"}" \
    "$WIN_FW_STATUS" "$WIN_FW_REASON" "${WIN_FW_ARCHS[@]+"${WIN_FW_ARCHS[@]}"}" <<'PY'
import json, pathlib, sys
rp = pathlib.Path(sys.argv[1])
android_status = sys.argv[2]
android_reason = sys.argv[3]
n_abis = int(sys.argv[4])
abis = sys.argv[5 : 5 + n_abis]
off = 5 + n_abis
apple_status = sys.argv[off]
apple_reason = sys.argv[off + 1]
n_apple = int(sys.argv[off + 2])
apple_slices = sys.argv[off + 3 : off + 3 + n_apple]
off2 = off + 3 + n_apple
win_status = sys.argv[off2]
win_reason = sys.argv[off2 + 1]
win_archs = sys.argv[off2 + 2 :]
data = json.loads(rp.read_text(encoding="utf-8"))
data["substeps"] = {
    "web-closure": {"status": "passed"},
    "android-framework": {
        "status": android_status,
        "reason": android_reason,
        "abis": abis,
    },
    "apple-framework": {
        "status": apple_status,
        "reason": apple_reason,
        "slices": apple_slices,
    },
    "windows-closure": {
        "status": win_status,
        "reason": win_reason,
        "archs": win_archs,
    },
}
rp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY
fi
