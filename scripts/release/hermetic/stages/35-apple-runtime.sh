#!/usr/bin/env bash
# Stage 35-apple-runtime: cross-compile Lean 4.35 runtime, libInit, libuv, and
# libStd for macOS (x86_64, arm64), iOS Simulator (x86_64, arm64), and iOS device (arm64).
# On non-Darwin hosts, writes an honest `unsupported` receipt and exits 0.
set -euo pipefail

STAGE_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/release/hermetic/lib.sh
source "$STAGE_SCRIPT_DIR/../lib.sh"

WORK_ARG="${WORK:-}"
TARGET_ARG="${TARGET:-}"
JOBS_ARG="${JOBS:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --work) WORK_ARG="${2:?missing --work}"; shift 2 ;;
    --work=*) WORK_ARG="${1#*=}"; shift ;;
    --target) TARGET_ARG="${2:?missing --target}"; shift 2 ;;
    --target=*) TARGET_ARG="${1#*=}"; shift ;;
    --jobs) JOBS_ARG="${2:?missing --jobs}"; shift 2 ;;
    --jobs=*) JOBS_ARG="${1#*=}"; shift ;;
    --help|-h)
      echo "Usage: stages/35-apple-runtime.sh --work <dir> --target <target> [--jobs N]"
      exit 0
      ;;
    *) echo "35-apple-runtime.sh: unknown option '$1'" >&2; exit 2 ;;
  esac
done

if [[ -z "$WORK_ARG" || -z "$TARGET_ARG" ]]; then
  echo "35-apple-runtime.sh: WORK and TARGET must be set" >&2
  exit 2
fi
if [[ -n "$JOBS_ARG" ]]; then
  JOBS="$JOBS_ARG"
fi
hermetic_init "$WORK_ARG" "$TARGET_ARG"

HOST_OS="$(uname -s)"
if [[ "$HOST_OS" != "Darwin" || "$TARGET" != darwin-* ]]; then
  rc=0
  stage_begin 35-apple-runtime || rc=$?
  if [[ "$rc" -eq 10 ]]; then exit 0; fi
  if [[ "$rc" -ne 0 ]]; then exit "$rc"; fi
  stage_end unsupported "Apple runtime cross-compilation requires macOS with Xcode (host=$HOST_OS target=$TARGET)"
  exit 0
fi

rc=0
stage_begin 35-apple-runtime || rc=$?
if [[ "$rc" -eq 10 ]]; then exit 0; fi
if [[ "$rc" -ne 0 ]]; then exit "$rc"; fi

trap 'stage_end failed "35-apple-runtime aborted unexpectedly"' ERR

TC_OUT="$(stage_out_of 10-toolchains)"
TC="$TC_OUT/lean"
LEAN_COMMIT="$(lock_get inputs.lean4-src.commit)"
LIBUV_COMMIT="$(lock_get inputs.libuv-src.commit)"
LEAN4_TAR="$(fetch_input lean4-src)"
LIBUV_TAR="$(fetch_input libuv-src)"
IOS_PATCH="$HERMETIC_ROOT/scripts/release/hermetic/patches/lean4-v4.35.0-ios-no-system.patch"

stage_input \
  "$WORK/stages/10-toolchains/receipt.json" \
  "$LEAN4_TAR" \
  "$LIBUV_TAR" \
  "$IOS_PATCH"

# Verify Xcode + all three Apple SDKs are installed
XCODE_VER="$(/usr/bin/xcodebuild -version 2>/dev/null | tr '\n' ' ' | sed 's/[[:space:]]*$//' || true)"
MACOS_SDK="$(/usr/bin/xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)"
IOS_SIM_SDK="$(/usr/bin/xcrun --sdk iphonesimulator --show-sdk-path 2>/dev/null || true)"
IOS_DEV_SDK="$(/usr/bin/xcrun --sdk iphoneos --show-sdk-path 2>/dev/null || true)"

if [[ -z "$MACOS_SDK" || ! -d "$MACOS_SDK" ]]; then
  stage_end failed "macosx SDK not found via xcrun --sdk macosx --show-sdk-path"
  exit 1
fi
if [[ -z "$IOS_SIM_SDK" || ! -d "$IOS_SIM_SDK" ]]; then
  stage_end failed "iphonesimulator SDK not found via xcrun --sdk iphonesimulator --show-sdk-path"
  exit 1
fi
if [[ -z "$IOS_DEV_SDK" || ! -d "$IOS_DEV_SDK" ]]; then
  stage_end failed "iphoneos SDK not found via xcrun --sdk iphoneos --show-sdk-path"
  exit 1
fi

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
run_clean /usr/bin/patch -d "$LEAN4_SRC" -p1 -t -N -i "$IOS_PATCH"
run_clean /usr/bin/tar -xzf "$LIBUV_TAR" -C "$LIBUV_SRC" --strip-components=1

# 1. Emit Init C (653 modules) and Std C (494 modules) once from pinned Lean toolchain
export HERMETIC_PINNED_PATH="$TC/bin"
with_compile_locks run_clean /usr/bin/python3 -I - "$TC" "$INIT_C_DIR" "$STD_C_DIR" "$JOBS" <<'PY'
import concurrent.futures, pathlib, subprocess, sys

tc = pathlib.Path(sys.argv[1])
init_c_dir = pathlib.Path(sys.argv[2])
std_c_dir = pathlib.Path(sys.argv[3])
jobs = int(sys.argv[4])
lean_src_root = tc / "src/lean"

init_mods = ["Init.lean"] + sorted(
    p.relative_to(lean_src_root).as_posix() for p in (lean_src_root / "Init").rglob("*.lean")
)
std_mods = ["Std.lean"] + sorted(
    p.relative_to(lean_src_root).as_posix() for p in (lean_src_root / "Std").rglob("*.lean")
)
if len(init_mods) != 653:
    raise SystemExit(f"35-apple-runtime: expected 653 Init modules, got {len(init_mods)}")
if len(std_mods) != 494:
    raise SystemExit(f"35-apple-runtime: expected 494 Std modules, got {len(std_mods)}")

tasks = [(rel, init_c_dir) for rel in init_mods] + [(rel, std_c_dir) for rel in std_mods]

def emit_one(item):
    rel, out_base = item
    c_out = out_base / pathlib.Path(rel).with_suffix(".c")
    c_out.parent.mkdir(parents=True, exist_ok=True)
    r = subprocess.run([str(tc / "bin/lean"), "-j1", "-c", str(c_out), rel], cwd=str(lean_src_root), capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"lean -c failed for {rel}:\n{r.stderr}")

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    list(pool.map(emit_one, tasks))

(init_c_dir / "modules.txt").write_text("\n".join(init_mods) + "\n", encoding="utf-8")
(std_c_dir / "modules.txt").write_text("\n".join(std_mods) + "\n", encoding="utf-8")
print(f"35-apple-runtime: emitted {len(init_mods)} Init + {len(std_mods)} Std C files", flush=True)
PY

# 2. Cross-compile all 5 Apple slices deterministically with -ffile-prefix-map + libtool -static -D
# Format: slice:sdk:arch:min_os:triple:suffix:platform_label
SLICES=(
  "macos-x86_64:macosx:x86_64:14.0:x86_64-apple-macos14.0:macos:MACOS"
  "macos-arm64:macosx:arm64:14.0:arm64-apple-macos14.0:macos:MACOS"
  "ios-sim-x86_64:iphonesimulator:x86_64:17.0:x86_64-apple-ios17.0-simulator:ios:IOSSIMULATOR"
  "ios-sim-arm64:iphonesimulator:arm64:17.0:arm64-apple-ios17.0-simulator:ios:IOSSIMULATOR"
  "ios-arm64:iphoneos:arm64:17.0:arm64-apple-ios17.0:ios:IOS"
)

for spec in "${SLICES[@]}"; do
  IFS=':' read -r SLICE SDK ARCH MIN_OS TRIPLE SFX WANT_PLATFORM <<< "$spec"
  case "$SDK" in
    macosx)          SDK_PATH="$MACOS_SDK" ;;
    iphonesimulator) SDK_PATH="$IOS_SIM_SDK" ;;
    iphoneos)        SDK_PATH="$IOS_DEV_SDK" ;;
    *) echo "35-apple-runtime: unknown sdk '$SDK'" >&2; exit 1 ;;
  esac

  CLANG_BIN="$(/usr/bin/xcrun --sdk "$SDK" --find clang)"
  CLANGXX_BIN="$(/usr/bin/xcrun --sdk "$SDK" --find clang++)"
  LIBTOOL_BIN="$(/usr/bin/xcrun --sdk "$SDK" --find libtool)"
  LIPO_BIN="$(/usr/bin/xcrun --sdk "$SDK" --find lipo)"
  VTOOL_BIN="$(/usr/bin/xcrun --sdk "$SDK" --find vtool)"
  AR_BIN="$(/usr/bin/xcrun --sdk "$SDK" --find ar)"

  OUT_SLICE="$STAGE_OUT/apple/$SLICE"
  OBJ_TMP="$STAGE_DIR/tmp/obj-$SLICE"
  rm -rf "$OUT_SLICE" "$OBJ_TMP"
  mkdir -p "$OUT_SLICE/include/lean" "$OBJ_TMP/libuv" "$OBJ_TMP/leanrt" "$OBJ_TMP/init" "$OBJ_TMP/std"

  # Slice headers
  cp "$LEAN4_SRC/src/include/lean/lean.h" \
     "$LEAN4_SRC/src/include/lean/lean_gmp.h" \
     "$LEAN4_SRC/src/include/lean/lean_libuv.h" \
     "$OUT_SLICE/include/lean/"
  printf '#pragma once\n#include <lean/version.h>\n#define LEAN_IS_STAGE0 0\n' > "$OUT_SLICE/include/lean/config.h"
  sed -e "s/#define LEAN_PLATFORM_TARGET .*/#define LEAN_PLATFORM_TARGET \"${TRIPLE}\"/" \
    "$TC/include/lean/version.h" > "$OUT_SLICE/include/lean/version.h"
  printf '#define LEAN_GITHASH "%s"\n' "$LEAN_COMMIT" > "$OUT_SLICE/include/githash.h"

  with_compile_locks run_clean ZERO_AR_DATE=1 /usr/bin/python3 -I - \
    "$SLICE" "$SDK" "$SDK_PATH" "$ARCH" "$MIN_OS" "$TRIPLE" "$SFX" "$WANT_PLATFORM" \
    "$CLANG_BIN" "$CLANGXX_BIN" "$LIBTOOL_BIN" "$LIPO_BIN" "$VTOOL_BIN" "$AR_BIN" \
    "$LEAN4_SRC" "$LIBUV_SRC" "$INIT_C_DIR" "$STD_C_DIR" "$OUT_SLICE" "$OBJ_TMP" \
    "$LEAN_COMMIT" "$LIBUV_COMMIT" "$XCODE_VER" "$JOBS" <<'PY'
import concurrent.futures, hashlib, json, os, pathlib, re, subprocess, sys

(
    slice_name, sdk, sdk_path, arch, min_os, triple, sfx, want_platform,
    clang_bin, clangxx_bin, libtool_bin, lipo_bin, vtool_bin, ar_bin,
    lean4_src_s, libuv_src_s, init_c_s, std_c_s, out_slice_s, obj_tmp_s,
    lean_commit, libuv_commit, xcode_ver, jobs_s,
) = sys.argv[1:25]

lean4_src = pathlib.Path(lean4_src_s)
libuv_src = pathlib.Path(libuv_src_s)
init_c_dir = pathlib.Path(init_c_s)
std_c_dir = pathlib.Path(std_c_s)
out_slice = pathlib.Path(out_slice_s)
obj_tmp = pathlib.Path(obj_tmp_s)
inc_dir = out_slice / "include"
jobs = int(jobs_s)

prefix_maps = [
    f"-ffile-prefix-map={lean4_src}=/lakeport-src/lean4",
    f"-fmacro-prefix-map={lean4_src}=/lakeport-src/lean4",
    f"-ffile-prefix-map={libuv_src}=/lakeport-src/libuv",
    f"-fmacro-prefix-map={libuv_src}=/lakeport-src/libuv",
    f"-ffile-prefix-map={init_c_dir}=/lakeport-src/init-c",
    f"-fmacro-prefix-map={init_c_dir}=/lakeport-src/init-c",
    f"-ffile-prefix-map={std_c_dir}=/lakeport-src/std-c",
    f"-fmacro-prefix-map={std_c_dir}=/lakeport-src/std-c",
    f"-ffile-prefix-map={inc_dir}=/lakeport-src/include",
    f"-fmacro-prefix-map={inc_dir}=/lakeport-src/include",
    f"-ffile-prefix-map={sdk_path}=/lakeport-sdk/{sdk}",
    f"-fmacro-prefix-map={sdk_path}=/lakeport-sdk/{sdk}",
]
target_flags = ["-target", triple, "-isysroot", sdk_path, *prefix_maps]

def run_checked(cmd, desc):
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"35-apple-runtime ({slice_name}): {desc} failed:\n{r.stderr}\n{r.stdout}")
    return r.stdout

def archive_deterministic(out_a: pathlib.Path, objs: list[pathlib.Path]):
    objs_sorted = sorted(objs, key=lambda p: p.name)
    filelist = obj_tmp / f"{out_a.stem}.filelist"
    filelist.write_text("\n".join(str(o) for o in objs_sorted) + "\n", encoding="utf-8")
    run_checked([libtool_bin, "-static", "-D", "-o", str(out_a), "-filelist", str(filelist)], f"libtool {out_a.name}")
    return len(objs_sorted)

# --- 1. libuv.a (37 Darwin C sources) ---
uv_sources = [
    "src/fs-poll.c", "src/idna.c", "src/inet.c", "src/random.c",
    "src/strscpy.c", "src/strtok.c", "src/thread-common.c", "src/threadpool.c",
    "src/timer.c", "src/uv-common.c", "src/uv-data-getter-setters.c", "src/version.c",
    "src/unix/async.c", "src/unix/core.c", "src/unix/dl.c", "src/unix/fs.c",
    "src/unix/getaddrinfo.c", "src/unix/getnameinfo.c", "src/unix/loop-watcher.c",
    "src/unix/loop.c", "src/unix/pipe.c", "src/unix/poll.c", "src/unix/process.c",
    "src/unix/random-devurandom.c", "src/unix/signal.c", "src/unix/stream.c",
    "src/unix/tcp.c", "src/unix/thread.c", "src/unix/tty.c", "src/unix/udp.c",
    "src/unix/proctitle.c", "src/unix/bsd-ifaddrs.c", "src/unix/kqueue.c",
    "src/unix/random-getentropy.c", "src/unix/darwin-proctitle.c",
    "src/unix/darwin.c", "src/unix/fsevents.c",
]
uv_cflags = [
    *target_flags,
    "-std=gnu90", "-O2", "-DNDEBUG", "-fPIC", "-fvisibility=hidden", "-fno-strict-aliasing",
    "-D_FILE_OFFSET_BITS=64", "-D_LARGEFILE_SOURCE",
    "-D_DARWIN_UNLIMITED_SELECT=1", "-D_DARWIN_USE_64_BIT_INODE=1",
    "-w", f"-I{libuv_src / 'include'}", f"-I{libuv_src / 'src'}",
]
def compile_uv(rel: str) -> pathlib.Path:
    obj = obj_tmp / "libuv" / (rel.replace("/", "_") + ".o")
    run_checked([clang_bin, *uv_cflags, "-c", str(libuv_src / rel), "-o", str(obj)], f"libuv {rel}")
    return obj

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    uv_objs = list(pool.map(compile_uv, uv_sources))
uv_count = archive_deterministic(out_slice / "libuv.a", uv_objs)

# --- 2. libleanrt_<sfx>.a (RUNTIME_OBJS minus openssl.cpp) ---
lean_src = lean4_src / "src"
cmake_txt = (lean_src / "runtime/CMakeLists.txt").read_text(encoding="utf-8")
m = re.search(r"set\(\s+RUNTIME_OBJS\b([^)]*)\)", cmake_txt)
if not m:
    raise SystemExit("35-apple-runtime: could not parse RUNTIME_OBJS")
rt_srcs = sorted(s.strip() for s in m.group(1).split() if s.strip().endswith(".cpp") and s.strip() != "openssl.cpp")
if len(rt_srcs) != 33:
    raise SystemExit(f"35-apple-runtime: expected 33 RUNTIME_OBJS (minus openssl.cpp), got {len(rt_srcs)}")

rt_cxxflags = [
    *target_flags,
    "-std=c++20", "-O2", "-DNDEBUG", "-fPIC",
    "-DLEAN_MULTI_THREAD", "-DLEAN_EXPORTING", '-DLEAN_BUILD_TYPE="Release"',
    "-ffp-contract=off", "-fexceptions", "-frtti", "-Wno-unused-parameter", "-Wno-deprecated",
    f"-I{inc_dir}", f"-I{lean_src}", f"-I{lean_src / 'include'}", f"-I{libuv_src / 'include'}",
]
def compile_rt(rel: str) -> pathlib.Path:
    obj = obj_tmp / "leanrt" / (rel.replace("/", "_") + ".o")
    run_checked([clangxx_bin, *rt_cxxflags, "-c", str(lean_src / "runtime" / rel), "-o", str(obj)], f"leanrt {rel}")
    return obj

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    rt_objs = list(pool.map(compile_rt, rt_srcs))
rt_name = f"libleanrt_{sfx}.a"
rt_count = archive_deterministic(out_slice / rt_name, rt_objs)

# --- 3. libInit_<sfx>.a (653 modules) ---
init_mods = [ln.strip() for ln in (init_c_dir / "modules.txt").read_text(encoding="utf-8").splitlines() if ln.strip()]
lean_c_flags = [
    *target_flags,
    "-O2", "-DNDEBUG", "-fPIC", "-ffunction-sections", "-fdata-sections",
    "-fvisibility=hidden", "-w", f"-I{inc_dir}",
]
def compile_init(rel: str) -> pathlib.Path:
    c_rel = pathlib.Path(rel).with_suffix(".c").as_posix()
    obj = obj_tmp / "init" / (c_rel[:-2].replace("/", "_") + ".o")
    run_checked([clang_bin, *lean_c_flags, "-c", str(init_c_dir / c_rel), "-o", str(obj)], f"Init {c_rel}")
    return obj

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    init_objs = list(pool.map(compile_init, init_mods))
init_name = f"libInit_{sfx}.a"
init_count = archive_deterministic(out_slice / init_name, init_objs)

# --- 4. libStd_<sfx>.a (494 modules) ---
std_mods = [ln.strip() for ln in (std_c_dir / "modules.txt").read_text(encoding="utf-8").splitlines() if ln.strip()]
def compile_std(rel: str) -> pathlib.Path:
    c_rel = pathlib.Path(rel).with_suffix(".c").as_posix()
    obj = obj_tmp / "std" / (c_rel[:-2].replace("/", "_") + ".o")
    run_checked([clang_bin, *lean_c_flags, "-c", str(std_c_dir / c_rel), "-o", str(obj)], f"Std {c_rel}")
    return obj

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    std_objs = list(pool.map(compile_std, std_mods))
std_name = f"libStd_{sfx}.a"
std_count = archive_deterministic(out_slice / std_name, std_objs)

# --- 5. Verify Mach-O arch + LC_BUILD_VERSION platform on every archive ---
counts = {
    "libuv.a": uv_count,
    rt_name: rt_count,
    init_name: init_count,
    std_name: std_count,
}
probe_obj = obj_tmp / "probe.o"
for aname, expected_cnt in counts.items():
    ap = out_slice / aname
    lipo_out = run_checked([lipo_bin, "-info", str(ap)], f"lipo -info {aname}").strip()
    if f"architecture: {arch}" not in lipo_out and f": {arch}" not in lipo_out:
        raise SystemExit(f"35-apple-runtime: {slice_name}/{aname} arch mismatch in lipo -info: {lipo_out}")
    members = [m.strip() for m in run_checked([ar_bin, "t", str(ap)], f"ar t {aname}").splitlines() if m.strip() and not m.startswith("__.")]
    if len(members) != expected_cnt:
        raise SystemExit(f"35-apple-runtime: {slice_name}/{aname} member count {len(members)} != {expected_cnt}")
    raw_obj = subprocess.check_output([ar_bin, "p", str(ap), members[0]])
    probe_obj.write_bytes(raw_obj)
    vtool_out = run_checked([vtool_bin, "-show-build", str(probe_obj)], f"vtool {aname}")
    if f"platform {want_platform}" not in vtool_out:
        raise SystemExit(f"35-apple-runtime: {slice_name}/{aname} missing platform {want_platform} in vtool:\n{vtool_out}")
    if f"minos {min_os}" not in vtool_out:
        raise SystemExit(f"35-apple-runtime: {slice_name}/{aname} missing minos {min_os} in vtool:\n{vtool_out}")

def sha_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

files_map = {}
for root_dir, dirnames, filenames in os.walk(out_slice, followlinks=False):
    dirnames.sort()
    filenames.sort()
    rp = pathlib.Path(root_dir)
    for fn in filenames:
        fp = rp / fn
        rel = fp.relative_to(out_slice).as_posix()
        if rel == "receipt.json":
            continue
        files_map[rel] = sha_file(fp)

receipt = {
    "schema": "lakeport.apple-runtime/1",
    "slice": slice_name,
    "triple": triple,
    "sdk": sdk,
    "arch": arch,
    "min_os": min_os,
    "platform": want_platform,
    "source_pin": lean_commit,
    "libuv_pin": libuv_commit,
    "xcode_version": xcode_ver,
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
        "cplusplus_runtime": "Apple libc++",
    },
}
(out_slice / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
print(
    f"35-apple-runtime: verified {slice_name} ({len(files_map)} files, platform={want_platform}, "
    f"minos={min_os}, counts={counts})",
    flush=True,
)
PY

  rm -rf "$OBJ_TMP"
done

rm -rf "$STAGE_DIR/tmp"
trap - ERR
stage_end passed "built and verified 5 Apple runtime slices (macos-x86_64, macos-arm64, ios-sim-x86_64, ios-sim-arm64, ios-arm64)"
