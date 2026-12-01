#!/usr/bin/env bash
# Stage 20-webrt: build wasm32-emscripten libuv, libleanrt (with List.nil fix),
# libInit, and libStd (with wasm32 NatLit lowering) from pinned sources + toolchain.
set -euo pipefail

STAGE_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/release/hermetic/lib.sh
source "$STAGE_SCRIPT_DIR/../lib.sh"

if [[ -z "${WORK:-}" || -z "${TARGET:-}" ]]; then
  echo "20-webrt.sh: WORK and TARGET must be set" >&2
  exit 2
fi
hermetic_init "$WORK" "$TARGET"

rc=0
stage_begin 20-webrt || rc=$?
if [[ "$rc" -eq 10 ]]; then exit 0; fi
if [[ "$rc" -ne 0 ]]; then exit "$rc"; fi

trap 'stage_end failed "20-webrt aborted unexpectedly"' ERR

TC_OUT="$(stage_out_of 10-toolchains)"
TC="$TC_OUT/lean"
EMSDK_DIR="$TC_OUT/emsdk"
EM_BIN="$EMSDK_DIR/upstream/emscripten"
EM_LLVM="$EMSDK_DIR/upstream/bin"
LEAN4_TAR="$(fetch_input lean4-src)"
LIBUV_TAR="$(fetch_input libuv-src)"
LEAN_COMMIT="$(lock_get inputs.lean4-src.commit)"
PATCH_DIR="$HERMETIC_ROOT/scripts/release/hermetic/patches"
NATLIT_PY="$HERMETIC_ROOT/scripts/release/hermetic/wasm32-natlit.py"

stage_input \
  "$WORK/stages/10-toolchains/receipt.json" \
  "$LEAN4_TAR" \
  "$LIBUV_TAR" \
  "$PATCH_DIR/lean4-v4.35.0-emscripten-get-group-stub.patch" \
  "$PATCH_DIR/lean4-v4.35.0-wasm32-list-nil.patch" \
  "$PATCH_DIR/libuv-v1.48.0-emscripten.patch" \
  "$NATLIT_PY"

SRC_TMP="$STAGE_DIR/tmp/src"
LEAN4_SRC="$SRC_TMP/lean4"
LIBUV_SRC="$SRC_TMP/libuv"
EM_CACHE_DIR="$STAGE_DIR/tmp/em-cache"
mkdir -p "$LEAN4_SRC" "$LIBUV_SRC" "$EM_CACHE_DIR"

# Extract only needed Lean 4 runtime/header/template paths from the pinned archive
TAR_WILDCARDS=()
if [[ "${HERMETIC_TAR_IS_GNU:-0}" == "1" ]]; then
  TAR_WILDCARDS=(--wildcards)
fi
run_clean /usr/bin/tar -xzf "$LEAN4_TAR" -C "$LEAN4_SRC" --strip-components=1 \
  ${TAR_WILDCARDS[@]+"${TAR_WILDCARDS[@]}"} \
  '*/src/runtime/*' '*/src/include/*' '*/src/util/*' \
  '*/src/config.h.in' '*/src/version.h.in' '*/src/githash.h.in'

run_clean /usr/bin/tar -xzf "$LIBUV_TAR" -C "$LIBUV_SRC" --strip-components=1

# Apply verified patches (non-interactive, fail-closed; -t -N works on both GNU and Apple BSD patch)
run_clean /usr/bin/patch -d "$LEAN4_SRC" -p1 -t -N -i "$PATCH_DIR/lean4-v4.35.0-emscripten-get-group-stub.patch"
run_clean /usr/bin/patch -d "$LEAN4_SRC" -p1 -t -N -i "$PATCH_DIR/lean4-v4.35.0-wasm32-list-nil.patch"
run_clean /usr/bin/patch -d "$LIBUV_SRC" -p1 -t -N -i "$PATCH_DIR/libuv-v1.48.0-emscripten.patch"

export HERMETIC_PINNED_PATH="$EM_BIN:$EM_LLVM:$TC/bin"

WEBRT_BUILD="$STAGE_OUT/webrt/build"
INC_DIR="$WEBRT_BUILD/include"
LIBUV_OUT="$WEBRT_BUILD/libuv"
LEANRT_OUT="$WEBRT_BUILD/leanrt"
INIT_OUT="$WEBRT_BUILD/init"
STD_OUT="$STAGE_OUT/webrt/std"
mkdir -p "$INC_DIR/lean" "$LIBUV_OUT" "$LEANRT_OUT" "$INIT_OUT" "$STD_OUT"

# 1. Generate headers under webrt/build/include/
cp "$LEAN4_SRC/src/include/lean/lean.h" \
   "$LEAN4_SRC/src/include/lean/lean_gmp.h" \
   "$LEAN4_SRC/src/include/lean/lean_libuv.h" \
   "$INC_DIR/lean/"
sed -e 's/@LEAN_MIMALLOC@//' -e 's/@LEAN_IS_STAGE0@/#define LEAN_IS_STAGE0 0/' \
  "$LEAN4_SRC/src/config.h.in" > "$INC_DIR/lean/config.h"
sed -e 's/@LEAN_VERSION_MAJOR@/4/;s/@LEAN_VERSION_MINOR@/35/;s/@LEAN_VERSION_PATCH@/0/;s/@LEAN_VERSION_IS_RELEASE@/1/' \
    -e 's/@LEAN_SPECIAL_VERSION_DESC@//;s/@LEAN_VERSION_STRING@/4.35.0/;s/@LEAN_PLATFORM_TARGET@/wasm32-unknown-emscripten/' \
    -e 's#@LEAN_MANUAL_ROOT@#https://lean-lang.org/doc/reference/4.35.0/#' \
  "$LEAN4_SRC/src/version.h.in" > "$INC_DIR/lean/version.h"
sed -e "s/@GIT_SHA1@/$LEAN_COMMIT/" \
  "$LEAN4_SRC/src/githash.h.in" > "$INC_DIR/githash.h"

# 2. Build libuv.a (threadless wasm32-emscripten)
if [[ -z "${HERMETIC_CMAKE:-}" || ! -x "$HERMETIC_CMAKE" ]]; then
  echo "20-webrt: host cmake binary not found" >&2
  exit 1
fi
LIBUV_BLD="$STAGE_DIR/tmp/build-libuv"
mkdir -p "$LIBUV_BLD"
EM_CFG_NATIVE="$(_hermetic_to_native_path "$EMSDK_DIR/.emscripten")"
EM_CACHE_NATIVE="$(_hermetic_to_native_path "$EM_CACHE_DIR")"
EM_TMP_NATIVE="$(_hermetic_to_native_path "$TMPDIR")"
CMAKE_GEN_ARGS=()
# On Windows, emcmake.py injects `-G Ninja` whenever no generator is given and ninja is on PATH,
# so a MinGW `make` as CMAKE_MAKE_PROGRAM would contradict the generator (hosted windows-2022 has
# both). Windows therefore always uses Ninja when available, which is also the configuration whose
# libuv.a matched linux-x64 byte-for-byte on windows-dev.
if [[ -n "${HERMETIC_NINJA:-}" ]] && { _hermetic_is_win32 || [[ -z "${HERMETIC_MAKE:-}" ]]; }; then
  CMAKE_GEN_ARGS=(-G Ninja "-DCMAKE_MAKE_PROGRAM=$(_hermetic_to_native_path "$HERMETIC_NINJA")")
elif _hermetic_is_win32; then
  CMAKE_GEN_ARGS=(-G "MinGW Makefiles" "-DCMAKE_MAKE_PROGRAM=$(_hermetic_to_native_path "$HERMETIC_MAKE")")
else
  CMAKE_GEN_ARGS=("-DCMAKE_MAKE_PROGRAM=${HERMETIC_MAKE:-/usr/bin/make}")
fi
EMCMAKE_CMD=("$EM_BIN/emcmake")
if _hermetic_is_win32; then
  EMCMAKE_CMD=("$HERMETIC_PYTHON" "$(_hermetic_to_native_path "$EM_BIN/emcmake.py")")
fi
LIBUV_SRC_NATIVE="$(_hermetic_to_native_path "$LIBUV_SRC")"
with_compile_locks run_clean \
  EM_CONFIG="$EM_CFG_NATIVE" EM_CACHE="$EM_CACHE_NATIVE" EM_TMPDIR="$EM_TMP_NATIVE" EMCC_CORES="$JOBS" \
  "${EMCMAKE_CMD[@]}" "${HERMETIC_CMAKE:-/usr/bin/cmake}" "${CMAKE_GEN_ARGS[@]}" \
    -S "$LIBUV_SRC_NATIVE" -B "$(_hermetic_to_native_path "$LIBUV_BLD")" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
    -DLIBUV_BUILD_TESTS=OFF \
    -DLIBUV_BUILD_SHARED=OFF \
    -DCMAKE_C_FLAGS="-fwasm-exceptions -ffile-prefix-map=$LIBUV_SRC_NATIVE=/lakeport-src/libuv -fmacro-prefix-map=$LIBUV_SRC_NATIVE=/lakeport-src/libuv"
with_compile_locks run_clean \
  EM_CONFIG="$EM_CFG_NATIVE" EM_CACHE="$EM_CACHE_NATIVE" EM_TMPDIR="$EM_TMP_NATIVE" EMCC_CORES=1 \
  "${HERMETIC_CMAKE:-/usr/bin/cmake}" --build "$(_hermetic_to_native_path "$LIBUV_BLD")" -j "$JOBS"
cp "$LIBUV_BLD/libuv.a" "$LIBUV_OUT/libuv.a"
rm -rf "$LIBUV_BLD"

# 3. Build libleanrt.a (with List.nil fix and get-group stub fix)
CXXFLAGS='-std=c++20 -O3 -DNDEBUG -D LEAN_EMSCRIPTEN -DLEAN_EXPORTING -DLEAN_BUILD_TYPE="Release" -fwasm-exceptions -ffp-contract=off -D__CLANG__ -Wno-unused-parameter -Wno-deprecated'
printf '%s\n' "$CXXFLAGS" > "$LEANRT_OUT/cxxflags.txt"

LEANRT_OBJ="$STAGE_DIR/tmp/obj-leanrt"
mkdir -p "$LEANRT_OBJ"
with_compile_locks run_clean \
  EM_CONFIG="$EM_CFG_NATIVE" EM_CACHE="$EM_CACHE_NATIVE" EM_TMPDIR="$EM_TMP_NATIVE" EMCC_CORES=1 \
  "$HERMETIC_PYTHON" -I - "$LEAN4_SRC/src" "$INC_DIR" "$LIBUV_SRC/include" "$LEANRT_OBJ" "$LEANRT_OUT/libleanrt.a" "$EM_BIN" "$JOBS" <<'PY'
import concurrent.futures, os, pathlib, re, shlex, subprocess, sys

src_dir = pathlib.Path(sys.argv[1])
inc_dir = pathlib.Path(sys.argv[2])
uv_inc = pathlib.Path(sys.argv[3])
obj_dir = pathlib.Path(sys.argv[4])
out_a = pathlib.Path(sys.argv[5]).resolve()
em_bin = pathlib.Path(sys.argv[6])
jobs = int(sys.argv[7])

def em_cmd(tool: str) -> list[str]:
    if os.name == "nt":
        return [sys.executable, str(em_bin / f"{tool}.py")]
    return [str(em_bin / tool)]

cmake_txt = (src_dir / "runtime/CMakeLists.txt").read_text(encoding="utf-8")
m = re.search(r"set\(\s+RUNTIME_OBJS\b([^)]*)\)", cmake_txt)
if not m:
    raise SystemExit("20-webrt: could not parse RUNTIME_OBJS in src/runtime/CMakeLists.txt")
srcs = [s.strip() for s in m.group(1).split() if s.strip().endswith(".cpp")]
if not srcs:
    raise SystemExit("20-webrt: empty RUNTIME_OBJS")

cxxflags = shlex.split('-std=c++20 -O3 -DNDEBUG -D LEAN_EMSCRIPTEN -DLEAN_EXPORTING -DLEAN_BUILD_TYPE="Release" -fwasm-exceptions -ffp-contract=off -D__CLANG__ -Wno-unused-parameter -Wno-deprecated')
cxxflags += [
    f"-ffile-prefix-map={src_dir}=/lakeport-src/lean4",
    f"-fmacro-prefix-map={src_dir}=/lakeport-src/lean4",
    f"-ffile-prefix-map={inc_dir}=/lakeport-src/include",
    f"-fmacro-prefix-map={inc_dir}=/lakeport-src/include",
    f"-ffile-prefix-map={uv_inc}=/lakeport-src/libuv/include",
    f"-fmacro-prefix-map={uv_inc}=/lakeport-src/libuv/include",
]
incs = [f"-I{inc_dir}", f"-I{src_dir}", f"-I{src_dir / 'include'}", f"-I{uv_inc}"]

def build_one(rel: str) -> pathlib.Path:
    obj = obj_dir / (rel.replace("/", "_") + ".o")
    cmd = [*em_cmd("em++"), *cxxflags, *incs, "-c", str(src_dir / "runtime" / rel), "-o", str(obj)]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"em++ failed for {rel}:\n{r.stderr}")
    return obj

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    objs = list(pool.map(build_one, srcs))

objs_sorted = sorted(objs, key=lambda p: p.name)
rsp = obj_dir / "objs.rsp"
rsp.write_text("\n".join(o.name for o in objs_sorted) + "\n", encoding="utf-8")
subprocess.run([*em_cmd("emar"), "rcsD", str(out_a), f"@{rsp.name}"], cwd=str(obj_dir), check=True)
print(f"20-webrt: built libleanrt.a ({len(objs_sorted)} objects)", flush=True)
PY
rm -rf "$LEANRT_OBJ" "$LEAN4_SRC" "$LIBUV_SRC"

# 4. Emit Init C (653 modules) and compile libInit.a
INIT_C_DIR="$STAGE_DIR/tmp/init-c"
INIT_OBJ_DIR="$STAGE_DIR/tmp/obj-init"
mkdir -p "$INIT_C_DIR" "$INIT_OBJ_DIR"
# Relocatable template matching Toolchain.lean & runtime-bundle-contract.json
printf '%s\n' '-O3 -DNDEBUG -ffp-contract=off -fdata-sections -ffunction-sections -fvisibility=hidden -fwasm-exceptions -w -I/dev/shm/lakeport-web-runtime/build/include' > "$INIT_OUT/cflags.txt"

with_compile_locks run_clean \
  EM_CONFIG="$EM_CFG_NATIVE" EM_CACHE="$EM_CACHE_NATIVE" EM_TMPDIR="$EM_TMP_NATIVE" EMCC_CORES=1 \
  "$HERMETIC_PYTHON" -I - "$TC" "$INIT_C_DIR" "$INIT_OBJ_DIR" "$INC_DIR" "$INIT_OUT/libInit.a" "$EM_BIN" "$JOBS" <<'PY'
import concurrent.futures, os, pathlib, subprocess, sys

tc = pathlib.Path(sys.argv[1])
c_dir = pathlib.Path(sys.argv[2])
obj_dir = pathlib.Path(sys.argv[3])
inc_dir = pathlib.Path(sys.argv[4])
out_a = pathlib.Path(sys.argv[5]).resolve()
em_bin = pathlib.Path(sys.argv[6])
jobs = int(sys.argv[7])

def em_cmd(tool: str) -> list[str]:
    if os.name == "nt":
        return [sys.executable, str(em_bin / f"{tool}.py")]
    return [str(em_bin / tool)]

lean_exe = tc / ("bin/lean.exe" if os.name == "nt" else "bin/lean")
lean_src_root = tc / "src/lean"
mods = ["Init.lean"] + sorted(
    p.relative_to(lean_src_root).as_posix() for p in (lean_src_root / "Init").rglob("*.lean")
)
if len(mods) != 653:
    raise SystemExit(f"20-webrt: expected 653 Init modules, found {len(mods)}")

cflags = [
    "-O3", "-DNDEBUG", "-ffp-contract=off", "-fdata-sections",
    "-ffunction-sections", "-fvisibility=hidden", "-fwasm-exceptions",
    "-w", f"-I{inc_dir}",
    f"-ffile-prefix-map={c_dir}=/lakeport-src/init-c",
    f"-fmacro-prefix-map={c_dir}=/lakeport-src/init-c",
    f"-ffile-prefix-map={inc_dir}=/lakeport-src/include",
    f"-fmacro-prefix-map={inc_dir}=/lakeport-src/include",
]

def emit_and_compile(rel: str) -> pathlib.Path:
    c_out = c_dir / pathlib.Path(rel).with_suffix(".c")
    c_out.parent.mkdir(parents=True, exist_ok=True)
    r1 = subprocess.run([str(lean_exe), "-j1", "-c", str(c_out), rel], cwd=str(lean_src_root), capture_output=True, text=True)
    if r1.returncode != 0:
        raise RuntimeError(f"lean -c failed for {rel}:\n{r1.stderr}")
    obj = obj_dir / (pathlib.Path(rel).with_suffix(".c").as_posix().replace("/", "_") + ".o")
    r2 = subprocess.run([*em_cmd("emcc"), *cflags, "-c", str(c_out), "-o", str(obj)], capture_output=True, text=True)
    c_out.unlink(missing_ok=True)
    if r2.returncode != 0:
        raise RuntimeError(f"emcc failed for {rel}:\n{r2.stderr}")
    return obj

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    objs = list(pool.map(emit_and_compile, mods))

objs_sorted = sorted(objs, key=lambda p: p.name)
rsp = obj_dir / "objs.rsp"
rsp.write_text("\n".join(o.name for o in objs_sorted) + "\n", encoding="utf-8")
subprocess.run([*em_cmd("emar"), "rcsD", str(out_a), f"@{rsp.name}"], cwd=str(obj_dir), check=True)
print(f"20-webrt: built libInit.a ({len(objs_sorted)} objects)", flush=True)
PY
rm -rf "$INIT_C_DIR" "$INIT_OBJ_DIR"

# 5. Emit Std C (494 modules), apply wasm32 NatLit lowering, and compile libStd.a
STD_C_DIR="$STAGE_DIR/tmp/std-c"
STD_W32_DIR="$STAGE_DIR/tmp/std-w32"
STD_OBJ_DIR="$STAGE_DIR/tmp/obj-std"
mkdir -p "$STD_C_DIR" "$STD_W32_DIR" "$STD_OBJ_DIR"

with_compile_locks run_clean \
  EM_CONFIG="$EM_CFG_NATIVE" EM_CACHE="$EM_CACHE_NATIVE" EM_TMPDIR="$EM_TMP_NATIVE" EMCC_CORES=1 \
  "$HERMETIC_PYTHON" -I - "$TC" "$STD_C_DIR" "$STD_W32_DIR" "$STD_OBJ_DIR" "$INC_DIR" "$STD_OUT/libStd.a" "$EM_BIN" "$NATLIT_PY" "$JOBS" <<'PY'
import concurrent.futures, os, pathlib, subprocess, sys

tc = pathlib.Path(sys.argv[1])
c_dir = pathlib.Path(sys.argv[2])
w32_dir = pathlib.Path(sys.argv[3])
obj_dir = pathlib.Path(sys.argv[4])
inc_dir = pathlib.Path(sys.argv[5])
out_a = pathlib.Path(sys.argv[6]).resolve()
em_bin = pathlib.Path(sys.argv[7])
natlit_py = pathlib.Path(sys.argv[8])
jobs = int(sys.argv[9])

def em_cmd(tool: str) -> list[str]:
    if os.name == "nt":
        return [sys.executable, str(em_bin / f"{tool}.py")]
    return [str(em_bin / tool)]

lean_exe = tc / ("bin/lean.exe" if os.name == "nt" else "bin/lean")
lean_src_root = tc / "src/lean"
mods = ["Std.lean"] + sorted(
    p.relative_to(lean_src_root).as_posix() for p in (lean_src_root / "Std").rglob("*.lean")
)
if len(mods) != 494:
    raise SystemExit(f"20-webrt: expected 494 Std modules, found {len(mods)}")

def emit_one(rel: str) -> str:
    c_out = c_dir / pathlib.Path(rel).with_suffix(".c")
    c_out.parent.mkdir(parents=True, exist_ok=True)
    r = subprocess.run([str(lean_exe), "-j1", "-c", str(c_out), rel], cwd=str(lean_src_root), capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"lean -c failed for {rel}:\n{r.stderr}")
    return pathlib.Path(rel).with_suffix(".c").as_posix()

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    c_rels = list(pool.map(emit_one, mods))

subprocess.run([sys.executable, "-I", str(natlit_py), str(c_dir), str(w32_dir)], check=True)

cflags = [
    "-O3", "-DNDEBUG", "-DLEAN_EMSCRIPTEN", "-ffp-contract=off",
    "-fdata-sections", "-ffunction-sections", "-fvisibility=hidden",
    "-fwasm-exceptions", "-w", f"-I{inc_dir}",
    f"-ffile-prefix-map={w32_dir}=/lakeport-src/std-w32",
    f"-fmacro-prefix-map={w32_dir}=/lakeport-src/std-w32",
    f"-ffile-prefix-map={inc_dir}=/lakeport-src/include",
    f"-fmacro-prefix-map={inc_dir}=/lakeport-src/include",
]

def compile_one(c_rel: str) -> pathlib.Path:
    stem = c_rel[:-2].replace("/", "_")
    obj = obj_dir / (stem + ".o")
    r = subprocess.run([*em_cmd("emcc"), *cflags, "-c", str(w32_dir / c_rel), "-o", str(obj)], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"emcc failed for {c_rel}:\n{r.stderr}")
    return obj

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    objs = list(pool.map(compile_one, c_rels))

objs_sorted = sorted(objs, key=lambda p: p.name)
rsp = obj_dir / "objs.rsp"
rsp.write_text("\n".join(o.name for o in objs_sorted) + "\n", encoding="utf-8")
subprocess.run([*em_cmd("emar"), "rcsD", str(out_a), f"@{rsp.name}"], cwd=str(obj_dir), check=True)
print(f"20-webrt: built libStd.a ({len(objs_sorted)} objects)", flush=True)
PY
rm -rf "$STD_C_DIR" "$STD_W32_DIR" "$STD_OBJ_DIR" "$EM_CACHE_DIR"

# 6. Verify all 4 Wasm archives contain strictly valid Wasm v1 object members
"$HERMETIC_PYTHON" -I - \
  "$(_hermetic_to_native_path "$LIBUV_OUT/libuv.a")" 31 \
  "$(_hermetic_to_native_path "$LEANRT_OUT/libleanrt.a")" 34 \
  "$(_hermetic_to_native_path "$INIT_OUT/libInit.a")" 653 \
  "$(_hermetic_to_native_path "$STD_OUT/libStd.a")" 494 <<'PY'
import pathlib, sys

WASM_MAGIC = b"\x00asm\x01\x00\x00\x00"
SPECIAL = {"/", "/SYM64/", "__.SYMDEF", "__.SYMDEF SORTED", "__.SYMDEF_64", "__.SYMDEF_64 SORTED", "//"}

args = sys.argv[1:]
for idx in range(0, len(args), 2):
    path_s, want = args[idx], int(args[idx + 1])
    raw = pathlib.Path(path_s).read_bytes()
    if raw[:8] != b"!<arch>\n":
        raise SystemExit(f"20-webrt: {path_s} invalid ar magic")
    pos, count = 8, 0
    while pos < len(raw):
        hdr = raw[pos : pos + 60]
        if len(hdr) != 60 or hdr[58:60] != b"`\n":
            raise SystemExit(f"20-webrt: {path_s} corrupt ar header at {pos}")
        name = hdr[:16].decode("ascii").strip()
        size = int(hdr[48:58].decode("ascii").strip())
        payload = raw[pos + 60 : pos + 60 + size]
        pos += 60 + size + (size & 1)
        if name in SPECIAL:
            continue
        if payload[:8] != WASM_MAGIC:
            raise SystemExit(f"20-webrt: {path_s} member {name} is not Wasm v1 ({payload[:8].hex()})")
        count += 1
    if count != want:
        raise SystemExit(f"20-webrt: {path_s} member count {count} != expected {want}")
    print(f"20-webrt: verified {path_s} ({count} Wasm v1 members)", flush=True)
PY

rm -rf "$STAGE_DIR/tmp"
trap - ERR
stage_end passed
