#!/usr/bin/env bash
# Stage 30-android-runtime: cross-compile Lean 4.35 runtime, libInit, libuv, and
# libStd for Android arm64-v8a and x86_64 (API 24, c++_static, rtti+exceptions).
set -euo pipefail

STAGE_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/release/hermetic/lib.sh
source "$STAGE_SCRIPT_DIR/../lib.sh"

if [[ -z "${WORK:-}" || -z "${TARGET:-}" ]]; then
  echo "30-android-runtime.sh: WORK and TARGET must be set" >&2
  exit 2
fi
hermetic_init "$WORK" "$TARGET"

rc=0
stage_begin 30-android-runtime || rc=$?
if [[ "$rc" -eq 10 ]]; then exit 0; fi
if [[ "$rc" -ne 0 ]]; then exit "$rc"; fi

trap 'stage_end failed "30-android-runtime aborted unexpectedly"' ERR

TC_OUT="$(stage_out_of 10-toolchains)"
TC="$TC_OUT/lean"
NDK="$TC_OUT/ndk"
PREBUILT="$(lock_get "inputs.android-ndk.hosts.$TARGET.prebuilt")"
NDK_LLVM="$NDK/toolchains/llvm/prebuilt/$PREBUILT/bin"
NDK_VER="$(lock_get inputs.android-ndk.version)"
NDK_SP_SHA="$(lock_get inputs.android-ndk.source_properties_sha256)"
LEAN_COMMIT="$(lock_get inputs.lean4-src.commit)"
LIBUV_COMMIT="$(lock_get inputs.libuv-src.commit)"
LEAN4_TAR="$(fetch_input lean4-src)"
LIBUV_TAR="$(fetch_input libuv-src)"

stage_input \
  "$WORK/stages/10-toolchains/receipt.json" \
  "$LEAN4_TAR" \
  "$LIBUV_TAR"

SRC_TMP="$STAGE_DIR/tmp/src"
LEAN4_SRC="$SRC_TMP/lean4"
LIBUV_SRC="$SRC_TMP/libuv"
INIT_C_DIR="$STAGE_DIR/tmp/init-c"
STD_C_DIR="$STAGE_DIR/tmp/std-c"
mkdir -p "$LEAN4_SRC" "$LIBUV_SRC" "$INIT_C_DIR" "$STD_C_DIR"

# Extract pristine Lean 4 runtime/headers and libuv (NO Emscripten patches)
TAR_WILDCARDS=()
if [[ "${HERMETIC_TAR_IS_GNU:-0}" == "1" ]]; then
  TAR_WILDCARDS=(--wildcards)
fi
run_clean /usr/bin/tar -xzf "$LEAN4_TAR" -C "$LEAN4_SRC" --strip-components=1 \
  ${TAR_WILDCARDS[@]+"${TAR_WILDCARDS[@]}"} \
  '*/src/runtime/*' '*/src/include/*' '*/src/util/*' \
  '*/src/config.h.in' '*/src/version.h.in' '*/src/githash.h.in'
run_clean /usr/bin/tar -xzf "$LIBUV_TAR" -C "$LIBUV_SRC" --strip-components=1

# 1. Emit Init C (653 modules) and Std C (494 modules) once from pinned Lean toolchain
export HERMETIC_PINNED_PATH="$TC/bin:$NDK_LLVM"
with_compile_locks run_clean "$HERMETIC_PYTHON" -I - "$TC" "$INIT_C_DIR" "$STD_C_DIR" "$JOBS" <<'PY'
import concurrent.futures, os, pathlib, subprocess, sys

tc = pathlib.Path(sys.argv[1])
init_c_dir = pathlib.Path(sys.argv[2])
std_c_dir = pathlib.Path(sys.argv[3])
jobs = int(sys.argv[4])
lean_exe = tc / ("bin/lean.exe" if os.name == "nt" else "bin/lean")
lean_src_root = tc / "src/lean"

init_mods = ["Init.lean"] + sorted(
    p.relative_to(lean_src_root).as_posix() for p in (lean_src_root / "Init").rglob("*.lean")
)
std_mods = ["Std.lean"] + sorted(
    p.relative_to(lean_src_root).as_posix() for p in (lean_src_root / "Std").rglob("*.lean")
)
if len(init_mods) != 653:
    raise SystemExit(f"30-android-runtime: expected 653 Init modules, got {len(init_mods)}")
if len(std_mods) != 494:
    raise SystemExit(f"30-android-runtime: expected 494 Std modules, got {len(std_mods)}")

tasks = [(rel, init_c_dir) for rel in init_mods] + [(rel, std_c_dir) for rel in std_mods]

def emit_one(item):
    rel, out_base = item
    c_out = out_base / pathlib.Path(rel).with_suffix(".c")
    c_out.parent.mkdir(parents=True, exist_ok=True)
    r = subprocess.run([str(lean_exe), "-j1", "-c", str(c_out), rel], cwd=str(lean_src_root), capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"lean -c failed for {rel}:\n{r.stderr}")

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    list(pool.map(emit_one, tasks))

(init_c_dir / "modules.txt").write_text("\n".join(init_mods) + "\n", encoding="utf-8")
(std_c_dir / "modules.txt").write_text("\n".join(std_mods) + "\n", encoding="utf-8")
print(f"30-android-runtime: emitted {len(init_mods)} Init + {len(std_mods)} Std C files", flush=True)
PY

# Shared base headers (config.h, lean.h, lean_gmp.h, lean_libuv.h)
BASE_INC="$STAGE_DIR/tmp/base-include"
mkdir -p "$BASE_INC/lean"
cp "$LEAN4_SRC/src/include/lean/lean.h" \
   "$LEAN4_SRC/src/include/lean/lean_gmp.h" \
   "$LEAN4_SRC/src/include/lean/lean_libuv.h" \
   "$BASE_INC/lean/"
printf '#pragma once\n#include <lean/version.h>\n#define LEAN_IS_STAGE0 0\n' > "$BASE_INC/lean/config.h"

# Write CMake project for Android runtime (mirrors experiments/android-runtime/CMakeLists.txt)
CMAKE_SRC="$STAGE_DIR/tmp/cmake-project"
mkdir -p "$CMAKE_SRC"
cat > "$CMAKE_SRC/CMakeLists.txt" <<'CMAKE'
cmake_minimum_required(VERSION 3.22)
project(LakeportAndroidRuntime LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(LP_PREFIX_FLAGS "-ffile-prefix-map=${LP_LIBUV_SRC}=/lakeport-src/libuv -fmacro-prefix-map=${LP_LIBUV_SRC}=/lakeport-src/libuv -ffile-prefix-map=${LP_LEAN4_SRC}=/lakeport-src/lean4 -fmacro-prefix-map=${LP_LEAN4_SRC}=/lakeport-src/lean4 -ffile-prefix-map=${LP_INIT_C_DIR}=/lakeport-src/init-c -fmacro-prefix-map=${LP_INIT_C_DIR}=/lakeport-src/init-c -ffile-prefix-map=${LP_BASE_INC}=/lakeport-src/base-include -fmacro-prefix-map=${LP_BASE_INC}=/lakeport-src/base-include -ffile-prefix-map=${CMAKE_BINARY_DIR}/include=/lakeport-src/gen-include -fmacro-prefix-map=${CMAKE_BINARY_DIR}/include=/lakeport-src/gen-include")
set(CMAKE_C_FLAGS_RELEASE "-O2 -DNDEBUG ${LP_PREFIX_FLAGS}")
set(CMAKE_CXX_FLAGS_RELEASE "-O2 -DNDEBUG ${LP_PREFIX_FLAGS}")
set(CMAKE_C_ARCHIVE_CREATE "<CMAKE_AR> qcD <TARGET> <LINK_FLAGS> <OBJECTS>")
set(CMAKE_CXX_ARCHIVE_CREATE "<CMAKE_AR> qcD <TARGET> <LINK_FLAGS> <OBJECTS>")
set(CMAKE_C_ARCHIVE_FINISH "<CMAKE_RANLIB> -D <TARGET>")
set(CMAKE_CXX_ARCHIVE_FINISH "<CMAKE_RANLIB> -D <TARGET>")

set(LIBUV_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(LIBUV_BUILD_SHARED OFF CACHE BOOL "" FORCE)
add_subdirectory("${LP_LIBUV_SRC}" uv)

set(LEAN_SOURCE "${LP_LEAN4_SRC}/src")
file(READ "${LEAN_SOURCE}/runtime/CMakeLists.txt" upstream)
string(REGEX MATCH "set\\([ \n]+RUNTIME_OBJS([^)]*)\\)" runtime_match "${upstream}")
string(REGEX REPLACE "[ \n]+" ";" runtime_files "${CMAKE_MATCH_1}")
list(FILTER runtime_files EXCLUDE REGEX "^$")
# Omitted intentionally: supplies only empty init/fini and an unused OpenSSL version query.
list(REMOVE_ITEM runtime_files openssl.cpp)
list(SORT runtime_files)
list(TRANSFORM runtime_files PREPEND "${LEAN_SOURCE}/runtime/")

file(MAKE_DIRECTORY "${CMAKE_BINARY_DIR}/include/lean")
file(READ "${LP_TC_VERSION_H}" version_header)
string(REPLACE "\r\n" "\n" version_header "${version_header}")
string(REGEX REPLACE "#define LEAN_PLATFORM_TARGET [^\n]*" "#define LEAN_PLATFORM_TARGET \"${ANDROID_ABI}-android24\"" version_header "${version_header}")
file(CONFIGURE OUTPUT "${CMAKE_BINARY_DIR}/include/lean/version.h" CONTENT "${version_header}" NEWLINE_STYLE LF)
file(CONFIGURE OUTPUT "${CMAKE_BINARY_DIR}/include/githash.h" CONTENT "#define LEAN_GITHASH \"${LP_LEAN_COMMIT}\"\n" NEWLINE_STYLE LF)

include_directories("${CMAKE_BINARY_DIR}/include" "${LP_BASE_INC}" "${LEAN_SOURCE}" "${LP_LIBUV_SRC}/include")

add_library(leanrt_android STATIC ${runtime_files})
target_compile_definitions(leanrt_android PRIVATE LEAN_MULTI_THREAD LEAN_EXPORTING LEAN_BUILD_TYPE="Release")
target_compile_options(leanrt_android PRIVATE -ffp-contract=off -fexceptions -frtti)

file(STRINGS "${LP_INIT_C_DIR}/modules.txt" init_mods)
set(init_files)
foreach(m IN LISTS init_mods)
  string(REGEX REPLACE "\\.lean$" ".c" mc "${m}")
  list(APPEND init_files "${LP_INIT_C_DIR}/${mc}")
endforeach()
add_library(Init_android STATIC ${init_files})
target_compile_options(Init_android PRIVATE -w)
CMAKE

# 2. Build for arm64-v8a and x86_64
if [[ -z "${HERMETIC_CMAKE:-}" || ! -x "$HERMETIC_CMAKE" ]]; then
  echo "30-android-runtime: host cmake binary not found" >&2
  exit 1
fi
CMAKE_GEN_ARGS=()
# Windows: without -G, CMake defaults to a Visual Studio generator, so always pick Ninja when
# available (as on windows-dev), else MinGW Makefiles; never pair a generator with another's tool.
if [[ -n "${HERMETIC_NINJA:-}" ]] && { _hermetic_is_win32 || [[ -z "${HERMETIC_MAKE:-}" ]]; }; then
  CMAKE_GEN_ARGS=(-G Ninja "-DCMAKE_MAKE_PROGRAM=$(_hermetic_to_native_path "$HERMETIC_NINJA")")
elif _hermetic_is_win32; then
  CMAKE_GEN_ARGS=(-G "MinGW Makefiles" "-DCMAKE_MAKE_PROGRAM=$(_hermetic_to_native_path "$HERMETIC_MAKE")")
else
  CMAKE_GEN_ARGS=("-DCMAKE_MAKE_PROGRAM=${HERMETIC_MAKE:-/usr/bin/make}")
fi

for ABI in arm64-v8a x86_64; do
  case "$ABI" in
    arm64-v8a) TRIPLE="aarch64-linux-android24-clang"; WANT_MACHINE="AArch64" ;;
    x86_64)    TRIPLE="x86_64-linux-android24-clang";  WANT_MACHINE="Advanced Micro Devices X86-64" ;;
  esac
  TRIPLE_BIN="$NDK_LLVM/$TRIPLE"
  if _hermetic_is_win32; then
    TRIPLE_BIN="$NDK_LLVM/${TRIPLE}.cmd"
  fi

  BLD="$STAGE_DIR/tmp/build-$ABI"
  OUT_ABI="$STAGE_OUT/android/$ABI"
  mkdir -p "$BLD" "$OUT_ABI/include/lean"

  with_compile_locks run_clean "${HERMETIC_CMAKE:-/usr/bin/cmake}" "${CMAKE_GEN_ARGS[@]}" \
    -S "$(_hermetic_to_native_path "$CMAKE_SRC")" -B "$(_hermetic_to_native_path "$BLD")" \
    -DCMAKE_TOOLCHAIN_FILE="$(_hermetic_to_native_path "$NDK/build/cmake/android.toolchain.cmake")" \
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
    -DANDROID_ABI="$ABI" \
    -DANDROID_PLATFORM=android-24 \
    -DANDROID_STL=c++_static \
    -DANDROID_CPP_FEATURES="rtti exceptions" \
    -DCMAKE_BUILD_TYPE=Release \
    -DLP_LIBUV_SRC="$(_hermetic_to_native_path "$LIBUV_SRC")" \
    -DLP_LEAN4_SRC="$(_hermetic_to_native_path "$LEAN4_SRC")" \
    -DLP_BASE_INC="$(_hermetic_to_native_path "$BASE_INC")" \
    -DLP_INIT_C_DIR="$(_hermetic_to_native_path "$INIT_C_DIR")" \
    -DLP_TC_VERSION_H="$(_hermetic_to_native_path "$TC/include/lean/version.h")" \
    -DLP_LEAN_COMMIT="$LEAN_COMMIT"

  with_compile_locks run_clean "${HERMETIC_CMAKE:-/usr/bin/cmake}" --build "$(_hermetic_to_native_path "$BLD")" --parallel "$JOBS"

  cp "$BLD/libInit_android.a" "$OUT_ABI/libInit_android.a"
  cp "$BLD/libleanrt_android.a" "$OUT_ABI/libleanrt_android.a"
  cp "$BLD/uv/libuv.a" "$OUT_ABI/libuv.a"
  cp "$BASE_INC/lean/lean.h" "$BASE_INC/lean/lean_gmp.h" "$BASE_INC/lean/lean_libuv.h" "$BASE_INC/lean/config.h" \
     "$OUT_ABI/include/lean/"
  cp "$BLD/include/lean/version.h" "$OUT_ABI/include/lean/version.h"
  cp "$BLD/include/githash.h" "$OUT_ABI/include/githash.h"

  # Build libStd_android.a (494 modules) with exact Android NDK flags
  STD_OBJ="$STAGE_DIR/tmp/std-obj-$ABI"
  mkdir -p "$STD_OBJ"
  with_compile_locks run_clean "$HERMETIC_PYTHON" -I - \
    "$TRIPLE_BIN" "$NDK_LLVM/llvm-ar${HERMETIC_EXE_EXT}" "$STD_C_DIR" "$STD_OBJ" "$OUT_ABI/include" "$OUT_ABI/libStd_android.a" "$JOBS" <<'PY'
import concurrent.futures, pathlib, subprocess, sys

clang_bin = sys.argv[1]
ar_bin = sys.argv[2]
std_c_dir = pathlib.Path(sys.argv[3])
obj_dir = pathlib.Path(sys.argv[4])
inc_dir = pathlib.Path(sys.argv[5])
out_a = pathlib.Path(sys.argv[6]).resolve()
jobs = int(sys.argv[7])

mods = [ln.strip() for ln in (std_c_dir / "modules.txt").read_text(encoding="utf-8").splitlines() if ln.strip()]
flags = [
    "-O2", "-DNDEBUG", "-fPIC", "-ffunction-sections", "-fdata-sections",
    "-fvisibility=hidden", "-w", f"-I{inc_dir}",
    f"-ffile-prefix-map={std_c_dir}=/lakeport-src/std-c",
    f"-fmacro-prefix-map={std_c_dir}=/lakeport-src/std-c",
    f"-ffile-prefix-map={inc_dir}=/lakeport-src/include",
    f"-fmacro-prefix-map={inc_dir}=/lakeport-src/include",
]

def compile_one(rel: str) -> pathlib.Path:
    c_rel = pathlib.Path(rel).with_suffix(".c").as_posix()
    stem = c_rel[:-2].replace("/", "_")
    obj = obj_dir / (stem + ".o")
    r = subprocess.run([clang_bin, *flags, "-c", str(std_c_dir / c_rel), "-o", str(obj)], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"{clang_bin} failed for {c_rel}:\n{r.stderr}")
    return obj

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    objs = list(pool.map(compile_one, mods))

objs_sorted = sorted(objs, key=lambda p: p.name)
rsp = obj_dir / "objs.rsp"
rsp.write_text("\n".join(o.name for o in objs_sorted) + "\n", encoding="utf-8")
subprocess.run([ar_bin, "rcsD", str(out_a), f"@{rsp.name}"], cwd=str(obj_dir), check=True)
print(f"30-android-runtime: built {out_a.parent.name}/libStd_android.a ({len(objs_sorted)} objects)", flush=True)
PY

  # Verify archive member counts, ELF machine, and write lakeport.android-runtime/2 receipt (relative paths)
  run_clean "$HERMETIC_PYTHON" -I - \
    "$OUT_ABI" "$ABI" "$WANT_MACHINE" "$NDK_LLVM/llvm-ar${HERMETIC_EXE_EXT}" "$NDK_LLVM/llvm-readelf${HERMETIC_EXE_EXT}" \
    "$LEAN_COMMIT" "$LIBUV_COMMIT" "$NDK_VER" "$NDK_SP_SHA" <<'PY'
import hashlib, json, os, pathlib, subprocess, sys

out_abi = pathlib.Path(sys.argv[1])
abi = sys.argv[2]
want_machine = sys.argv[3]
llvm_ar = sys.argv[4]
llvm_readelf = sys.argv[5]
lean_commit = sys.argv[6]
libuv_commit = sys.argv[7]
ndk_ver = sys.argv[8]
ndk_sp_sha = sys.argv[9]

expected_counts = {
    "libInit_android.a": 653,
    "libleanrt_android.a": 33,
    "libuv.a": 36,
    "libStd_android.a": 494,
}
counts = {}
for name, want in expected_counts.items():
    ap = out_abi / name
    members = [m for m in subprocess.check_output([llvm_ar, "t", str(ap)], text=True).splitlines() if m.strip()]
    if len(members) != want:
        raise SystemExit(f"30-android-runtime: {abi}/{name} has {len(members)} members, expected {want}")
    counts[name] = len(members)

# Spot-check ELF machine header of libleanrt_android.a via llvm-readelf
hdr = subprocess.check_output([llvm_readelf, "-h", str(out_abi / "libleanrt_android.a")], text=True)
if want_machine not in hdr:
    raise SystemExit(f"30-android-runtime: {abi}/libleanrt_android.a missing expected ELF machine '{want_machine}'")

def sha_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

files_map = {}
for root_dir, dirnames, filenames in os.walk(out_abi, followlinks=False):
    dirnames.sort()
    filenames.sort()
    rp = pathlib.Path(root_dir)
    for fn in filenames:
        fp = rp / fn
        rel = fp.relative_to(out_abi).as_posix()
        if rel == "receipt.json":
            continue
        files_map[rel] = sha_file(fp)

receipt = {
    "schema": "lakeport.android-runtime/2",
    "abi": abi,
    "api": 24,
    "source_pin": lean_commit,
    "libuv_pin": libuv_commit,
    "ndk_version": ndk_ver,
    "ndk_source_properties_sha256": ndk_sp_sha,
    "files": files_map,
    "hashes": files_map,
    "archive_member_counts": counts,
    "runtime_omissions": [
        "openssl.cpp: no OpenSSL query or TLS capability; no stub substituted"
    ],
    "runtime_options": {
        "multithread": True,
        "gmp": False,
        "mimalloc": False,
        "cpp_standard": 20,
        "cpp_exceptions": True,
        "rtti": True,
        "cplusplus_runtime": "NDK libc++ static",
    },
}
(out_abi / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
print(f"30-android-runtime: verified {abi} ({len(files_map)} files, receipt schema lakeport.android-runtime/2)", flush=True)
PY

  # Reclaim per-ABI intermediate objects immediately to stay within disk budget
  rm -rf "$BLD" "$STD_OBJ"
done

rm -rf "$STAGE_DIR/tmp"
trap - ERR
stage_end passed
