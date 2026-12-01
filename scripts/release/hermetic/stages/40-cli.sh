#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERMETIC_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib.sh
source "${LAKEPORT_HERMETIC_LIB:-$HERMETIC_DIR/lib.sh}"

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
      echo "Usage: stages/40-cli.sh --work <dir> --target <target> [--jobs N]"
      exit 0
      ;;
    *) echo "40-cli.sh: unknown option '$1'" >&2; exit 2 ;;
  esac
done

if [[ -z "$WORK_ARG" || -z "$TARGET_ARG" ]]; then
  echo "40-cli.sh: --work and --target (or WORK/TARGET env) are required" >&2
  exit 2
fi

hermetic_init "$WORK_ARG" "$TARGET_ARG"

TC_OUT="$(stage_out_of 10-toolchains)"
LEAN_TC="$TC_OUT/lean"
if [[ ! -x "$LEAN_TC/bin/lean" && ! -x "$LEAN_TC/bin/lean.exe" ]]; then
  echo "40-cli.sh: stage 10-toolchains lean binary not found under $LEAN_TC" >&2
  exit 1
fi

stage_input \
  "$WORK/stages/10-toolchains/receipt.json" \
  "$HERMETIC_ROOT/packages/lakeport-cli/build.sh" \
  "$HERMETIC_ROOT/packages/lakeport-cli/src" \
  "$HERMETIC_ROOT/packages/lakeport-cli/c" \
  "$HERMETIC_ROOT/packages/lakeport-cli/web-runtime" \
  "$HERMETIC_ROOT/packages/lakeport-cli/templates"

ZLIB_TAR=""
if [[ "$TARGET" == win32-* ]]; then
  ZLIB_TAR="$(fetch_input host-prereqs.zlib)"
  stage_input "$ZLIB_TAR"
fi
# darwin-* ships a zstd helper (stock macOS tar lacks zstd). It is built from the pinned source
# tarball as a self-contained binary; a host zstd (e.g. Homebrew's) links libzstd.dylib dynamically
# and would not run on a consumer Mac.
ZSTD_TAR=""
if [[ "$TARGET" == darwin-* ]]; then
  ZSTD_TAR="$(fetch_input host-prereqs.zstd)"
  stage_input "$ZSTD_TAR"
fi

rc=0
stage_begin 40-cli || rc=$?
if [[ "$rc" -eq 10 ]]; then
  exit 0
elif [[ "$rc" -ne 0 ]]; then
  exit "$rc"
fi

EXE_EXT=""
[[ "$TARGET" == win32-* ]] && EXE_EXT=".exe"
CC_BIN="${CC:-cc}"
if [[ "$TARGET" == win32-* ]]; then
  CC_BIN="$LEAN_TC/bin/clang.exe"
fi

mkdir -p "$STAGE_OUT/bin" "$STAGE_OUT/lib" "$STAGE_OUT/cli-olean"
CLI_BUILD_DIR="$STAGE_DIR/cli-build"
INIT_BUILD_DIR="$STAGE_DIR/init-build"
CLI_RECEIPT="$STAGE_DIR/cli-build-receipt.json"
rm -rf "$CLI_BUILD_DIR" "$INIT_BUILD_DIR"
mkdir -p "$CLI_BUILD_DIR" "$INIT_BUILD_DIR/LakeportCli"

# On win32-*, compile pinned static libz.a (fetched before stage_begin) using stage-10
# clang.exe + llvm-ar.exe against discovered MSVC/SDK headers.
WIN_ZLIB_ENV=()
WIN_SDK_JSON=""
if [[ "$TARGET" == win32-* ]]; then
  ZLIB_WORK="$STAGE_DIR/zlib-build"
  rm -rf "$ZLIB_WORK"
  mkdir -p "$ZLIB_WORK/src" "$ZLIB_WORK/obj" "$ZLIB_WORK/out/include"
  /usr/bin/tar -xzf "$ZLIB_TAR" -C "$ZLIB_WORK/src" --strip-components=1
  WIN_SDK_JSON="$STAGE_DIR/win-sdk.json"
  "$HERMETIC_PYTHON" -I - "$WIN_SDK_JSON" <<'PY'
import json, os, pathlib, re, subprocess, sys

def ver_key(name: str):
    parts = [int(x) for x in re.findall(r"\d+", name)]
    return tuple(parts)

vs_root = None
vswhere = pathlib.Path(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")) / "Microsoft Visual Studio/Installer/vswhere.exe"
if vswhere.is_file():
    r = subprocess.run(
        [str(vswhere), "-latest", "-products", "*", "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"],
        capture_output=True, text=True, check=False
    )
    if r.returncode == 0 and r.stdout.strip():
        vs_root = pathlib.Path(r.stdout.strip())
if vs_root is None:
    for cand in (pathlib.Path(r"C:\BuildTools"), pathlib.Path(r"C:\Program Files\Microsoft Visual Studio\2022\BuildTools")):
        if (cand / "VC/Tools/MSVC").is_dir():
            vs_root = cand
            break
if vs_root is None or not (vs_root / "VC/Tools/MSVC").is_dir():
    raise SystemExit("40-cli.sh: Visual Studio BuildTools (VC/Tools/MSVC) not found")

msvc_vers = sorted([p for p in (vs_root / "VC/Tools/MSVC").iterdir() if p.is_dir() and (p / "include").is_dir() and (p / "lib/x64/libcmt.lib").is_file()], key=lambda p: ver_key(p.name))
if not msvc_vers:
    raise SystemExit("40-cli.sh: no MSVC version found under VC/Tools/MSVC")
msvc_dir = msvc_vers[-1]

kits_root = pathlib.Path(os.environ.get("WindowsSdkDir") or (pathlib.Path(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")) / "Windows Kits/10"))
inc_root = kits_root / "Include"
lib_root = kits_root / "Lib"
if not inc_root.is_dir() or not lib_root.is_dir():
    raise SystemExit(f"40-cli.sh: Windows 10/11 SDK not found under {kits_root}")
sdk_vers = sorted([
    p.name for p in inc_root.iterdir()
    if p.is_dir() and (p / "ucrt").is_dir() and (p / "um").is_dir() and (lib_root / p.name / "ucrt/x64").is_dir()
], key=ver_key)
if not sdk_vers:
    raise SystemExit(f"40-cli.sh: no complete Windows SDK version found under {kits_root}")
sdk_ver = sdk_vers[-1]

redist_crt = ""
redist_root = vs_root / "VC/Redist/MSVC"
if redist_root.is_dir():
    cands = []
    for vdir in redist_root.iterdir():
        if not vdir.is_dir():
            continue
        x64_dir = vdir / "x64"
        if not x64_dir.is_dir():
            continue
        for crt in x64_dir.glob("Microsoft.VC*.CRT"):
            if crt.is_dir():
                cands.append((ver_key(vdir.name), crt))
    if cands:
        cands.sort(key=lambda x: x[0])
        redist_crt = str(cands[-1][1])

dumpbin = msvc_dir / "bin/Hostx64/x64/dumpbin.exe"
info = {
    "vs_root": str(vs_root),
    "msvc_dir": str(msvc_dir),
    "msvc_include": str(msvc_dir / "include"),
    "msvc_lib": str(msvc_dir / "lib/x64"),
    "sdk_root": str(kits_root),
    "sdk_ver": sdk_ver,
    "sdk_ucrt_include": str(inc_root / sdk_ver / "ucrt"),
    "sdk_um_include": str(inc_root / sdk_ver / "um"),
    "sdk_shared_include": str(inc_root / sdk_ver / "shared"),
    "sdk_ucrt_lib": str(lib_root / sdk_ver / "ucrt/x64"),
    "sdk_um_lib": str(lib_root / sdk_ver / "um/x64"),
    "dumpbin": str(dumpbin) if dumpbin.is_file() else "",
    "redist_crt": redist_crt,
}
pathlib.Path(sys.argv[1]).write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")
PY

  build_pinned_zlib() {
    "$HERMETIC_PYTHON" -I - "$WIN_SDK_JSON" "$LEAN_TC" "$ZLIB_WORK" "${JOBS_ARG:-2}" <<'PY'
import concurrent.futures, json, pathlib, shutil, subprocess, sys

sdk = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
tc = pathlib.Path(sys.argv[2]).resolve()
zw = pathlib.Path(sys.argv[3]).resolve()
jobs = max(1, int(sys.argv[4]))

clang = str(tc / "bin/clang.exe")
llvm_ar = str(tc / "bin/llvm-ar.exe")
src_dir = zw / "src"
obj_dir = zw / "obj"
out_dir = zw / "out"

srcs = [
    "adler32.c", "compress.c", "crc32.c", "deflate.c",
    "gzclose.c", "gzlib.c", "gzread.c", "gzwrite.c",
    "infback.c", "inffast.c", "inflate.c", "inftrees.c",
    "trees.c", "uncompr.c", "zutil.c",
]
cflags = [
    "--target=x86_64-pc-windows-msvc",
    "-fms-runtime-lib=static",
    "-O2", "-DNDEBUG", "-D_CRT_SECURE_NO_WARNINGS", "-D_CRT_NONSTDC_NO_DEPRECATE", "-w",
    "-ffunction-sections", "-fdata-sections",
    "-isystem", sdk["msvc_include"],
    "-isystem", sdk["sdk_ucrt_include"],
    "-isystem", sdk["sdk_um_include"],
    "-isystem", sdk["sdk_shared_include"],
    f"-I{src_dir}",
]

def comp(name: str) -> pathlib.Path:
    obj = obj_dir / (name[:-2] + ".o")
    r = subprocess.run([clang, *cflags, "-c", str(src_dir / name), "-o", str(obj)], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"zlib compile failed for {name}:\n{r.stderr}")
    return obj

with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    objs = list(pool.map(comp, srcs))

libz = out_dir / "libz.a"
r = subprocess.run([llvm_ar, "rcsD", str(libz), *[str(o) for o in sorted(objs)]], capture_output=True, text=True)
if r.returncode != 0:
    raise RuntimeError(f"zlib archive failed:\n{r.stderr}")

for hdr in ("zlib.h", "zconf.h"):
    shutil.copyfile(src_dir / hdr, out_dir / "include" / hdr)
print(f"40-cli: built pinned static {libz} ({libz.stat().st_size} bytes)", flush=True)
PY
  }
  if ! with_compile_locks build_pinned_zlib; then
    stage_end failed "pinned static zlib build failed on win32"
    exit 1
  fi
  WIN_ZLIB_ENV=(
    "LAKEPORT_ZLIB_INCLUDE=$(_hermetic_to_native_path "$ZLIB_WORK/out/include")"
    "LAKEPORT_ZLIB_LIB=$(_hermetic_to_native_path "$ZLIB_WORK/out/libz.a")"
    "LAKEPORT_WIN_SDK_JSON=$(_hermetic_to_native_path "$WIN_SDK_JSON")"
  )
fi

BUILD_ARGS=()
if [[ -n "$JOBS_ARG" ]]; then
  BUILD_ARGS+=(--jobs "$JOBS_ARG")
fi

# 1. Build bin/lakeport with stage-10 pinned Lean using DAG-parallel build.sh inside one compile lock hold.
if ! with_compile_locks run_clean env \
    "LAKEPORT_LEAN_TC=$LEAN_TC" \
    "LAKEPORT_CLI_BUILD_DIR=$CLI_BUILD_DIR" \
    "LAKEPORT_CLI_TMPDIR=$TMPDIR" \
    "LAKEPORT_CLI_OUT_BIN=$STAGE_OUT/bin/lakeport${EXE_EXT}" \
    "LAKEPORT_CLI_BUILD_RECEIPT=$CLI_RECEIPT" \
    "LAKEPORT_CLI_FORCE_REBUILD=1" \
    "KEEP_BUILD_DIR=1" \
    "HERMETIC_PYTHON=$HERMETIC_PYTHON" \
    "CC=$CC_BIN" \
    ${WIN_ZLIB_ENV[@]+"${WIN_ZLIB_ENV[@]}"} \
    bash "$HERMETIC_ROOT/packages/lakeport-cli/build.sh" "${BUILD_ARGS[@]}"; then
  stage_end failed "packages/lakeport-cli/build.sh failed"
  exit 1
fi

# Preserve CLI oleans (needed by 50-closure for WasmNatLit --cli-olean)
cp -a "$CLI_BUILD_DIR/olean/." "$STAGE_OUT/cli-olean/"

# 2. Build standalone bin/lakeport-init with stage-10 pinned Lean
printf '%s\n' \
  'import LakeportCli.Init' \
  'def main (args : List String) : IO UInt32 := LakeportCli.Init.run args' \
  > "$INIT_BUILD_DIR/Main.lean"

cp "$CLI_BUILD_DIR/olean/LakeportCli/Init.olean" "$INIT_BUILD_DIR/LakeportCli/Init.olean"
cp "$CLI_BUILD_DIR/c/Init.c" "$INIT_BUILD_DIR/Init.c"
cp "$CLI_BUILD_DIR/obj/Init.o" "$INIT_BUILD_DIR/Init.o"

build_init_helper() {
  if [[ "$TARGET" == win32-* ]]; then
    local init_native
    init_native="$(_hermetic_to_native_path "$INIT_BUILD_DIR")"
    local out_native
    out_native="$(_hermetic_to_native_path "$STAGE_OUT/bin/lakeport-init.exe")"
    run_clean env "LEAN_PATH=$init_native" "LEAN_NUM_THREADS=1" \
      "$LEAN_TC/bin/lean.exe" -j1 "--root=$init_native" -c "$init_native/Main.c" "$init_native/Main.lean"
    run_clean "$LEAN_TC/bin/leanc.exe" -O2 -ffunction-sections -fdata-sections \
      -c "$init_native/Main.c" -o "$init_native/Main.o"
    run_clean "$LEAN_TC/bin/leanc.exe" -O2 -Wl,--gc-sections \
      -o "$out_native" \
      "$init_native/Init.o" "$init_native/Main.o"
  else
    run_clean env "LEAN_PATH=$INIT_BUILD_DIR" "LEAN_NUM_THREADS=1" \
      "$LEAN_TC/bin/lean" -j1 --root="$INIT_BUILD_DIR" -c "$INIT_BUILD_DIR/Main.c" "$INIT_BUILD_DIR/Main.lean"
    run_clean "$CC_BIN" -O2 -ffunction-sections -fdata-sections -I"$LEAN_TC/include" \
      -c "$INIT_BUILD_DIR/Main.c" -o "$INIT_BUILD_DIR/Main.o"
    if [[ "$TARGET" == darwin-* ]]; then
      run_clean env "LEAN_CC=$CC_BIN" "$LEAN_TC/bin/leanc" -O2 -Wl,-dead_strip \
        -L"$LEAN_TC/lib" \
        -Wl,-rpath,@loader_path/../lib \
        -o "$STAGE_OUT/bin/lakeport-init${EXE_EXT}" \
        "$INIT_BUILD_DIR/Init.o" "$INIT_BUILD_DIR/Main.o"
    else
      run_clean env "LEAN_CC=$CC_BIN" "$LEAN_TC/bin/leanc" -O2 -Wl,--gc-sections \
        -L"$LEAN_TC/lib" \
        -Wl,-rpath,'$ORIGIN/../lib' \
        -o "$STAGE_OUT/bin/lakeport-init${EXE_EXT}" \
        "$INIT_BUILD_DIR/Init.o" "$INIT_BUILD_DIR/Main.o"
    fi
  fi
}

if ! with_compile_locks build_init_helper; then
  stage_end failed "standalone lakeport-init build failed"
  exit 1
fi

if [[ "$TARGET" == darwin-* ]]; then
  strip -x "$STAGE_OUT/bin/lakeport-init${EXE_EXT}" 2>/dev/null || true
elif [[ "$TARGET" == linux-* ]]; then
  strip -s "$STAGE_OUT/bin/lakeport-init${EXE_EXT}" 2>/dev/null || true
fi

# 3. Bundle runtime shared libraries and normalize RPATH (strip build-host toolchain RPATHs)
if [[ "$TARGET" == linux-* ]]; then
  for LIB in libz.so.1 libgcc_s.so.1; do
    SOURCE="$(ldd "$STAGE_OUT/bin/lakeport" | awk -v lib="$LIB" '$1==lib {print $3}')"
    if [[ -n "$SOURCE" && -f "$SOURCE" ]]; then
      cp -L "$SOURCE" "$STAGE_OUT/lib/$LIB"
      chmod 0644 "$STAGE_OUT/lib/$LIB"
    fi
  done
  if command -v patchelf >/dev/null 2>&1; then
    run_clean patchelf --set-rpath '$ORIGIN/../lib' "$STAGE_OUT/bin/lakeport"
    run_clean patchelf --set-rpath '$ORIGIN/../lib' "$STAGE_OUT/bin/lakeport-init"
  fi
elif [[ "$TARGET" == darwin-* ]]; then
  # Copy any @rpath/*.dylib dependencies from stage-10 Lean toolchain into STAGE_OUT/lib
  # and strip build-host toolchain rpaths so installed Mach-O binaries are self-contained.
  for BIN in "$STAGE_OUT/bin/lakeport" "$STAGE_OUT/bin/lakeport-init"; do
    if command -v otool >/dev/null 2>&1; then
      while IFS= read -r dep; do
        [[ -n "$dep" ]] || continue
        rel="${dep#@rpath/}"
        if [[ ! -f "$STAGE_OUT/lib/$rel" ]]; then
          for cand in "$LEAN_TC/lib/lean/$rel" "$LEAN_TC/lib/$rel"; do
            if [[ -f "$cand" ]]; then
              cp -L "$cand" "$STAGE_OUT/lib/$rel"
              chmod 0644 "$STAGE_OUT/lib/$rel"
              break
            fi
          done
        fi
      done < <(otool -L "$BIN" | tail -n +2 | awk '$1 ~ /^@rpath\// {print $1}')
    fi
    if command -v install_name_tool >/dev/null 2>&1; then
      install_name_tool -delete_rpath "$LEAN_TC/lib/lean" "$BIN" 2>/dev/null || true
      install_name_tool -delete_rpath "$LEAN_TC/lib" "$BIN" 2>/dev/null || true
      install_name_tool -add_rpath '@executable_path/../lib' "$BIN" 2>/dev/null || true
    fi
  done
  # Bundle a self-contained zstd helper for darwin-* consumers (stock macOS tar lacks zstd), built
  # from the pinned source with optional codecs disabled, then verified to link only system libraries.
  ZSTD_WORK="$STAGE_DIR/zstd-build"
  rm -rf "$ZSTD_WORK"; mkdir -p "$ZSTD_WORK"
  /usr/bin/tar -xzf "$ZSTD_TAR" -C "$ZSTD_WORK" --strip-components=1
  if ! run_clean make -C "$ZSTD_WORK/programs" -j"${JOBS_ARG:-4}" zstd-release \
      HAVE_ZLIB=0 HAVE_LZMA=0 HAVE_LZ4=0 MOREFLAGS="-ffile-prefix-map=$ZSTD_WORK=/lakeport-src/zstd" >"$STAGE_DIR/zstd-build.log" 2>&1; then
    tail -20 "$STAGE_DIR/zstd-build.log" >&2
    stage_end failed "pinned zstd helper build failed on $TARGET"
    exit 1
  fi
  ZSTD_DEPS="$(otool -L "$ZSTD_WORK/programs/zstd" | tail -n +2 | awk '{print $1}' | grep -vE '^/usr/lib/|^/System/' || true)"
  if [[ -n "$ZSTD_DEPS" ]]; then
    stage_end failed "pinned zstd helper links non-system libraries: $ZSTD_DEPS"
    exit 1
  fi
  cp "$ZSTD_WORK/programs/zstd" "$STAGE_OUT/bin/zstd"
  chmod 0755 "$STAGE_OUT/bin/zstd"
  rm -rf "$ZSTD_WORK"
elif [[ "$TARGET" == win32-* && -n "$WIN_SDK_JSON" && -f "$WIN_SDK_JSON" ]]; then
  # Audit PE DLL imports for lakeport.exe and lakeport-init.exe; stage any VC CRT DLLs if required.
  "$HERMETIC_PYTHON" -I - "$WIN_SDK_JSON" "$STAGE_OUT/bin" <<'PY'
import json, pathlib, re, shutil, subprocess, sys

sdk = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
bin_dir = pathlib.Path(sys.argv[2]).resolve()
dumpbin = sdk.get("dumpbin") or ""
redist = pathlib.Path(sdk["redist_crt"]) if sdk.get("redist_crt") else None
sys32 = pathlib.Path(r"C:\Windows\System32")

if not dumpbin or not pathlib.Path(dumpbin).is_file():
    print("40-cli: dumpbin.exe not found; skipping PE DLL audit", flush=True)
    sys.exit(0)

for exe_name in ("lakeport.exe", "lakeport-init.exe"):
    exe_p = bin_dir / exe_name
    out = subprocess.check_output([dumpbin, "/dependents", str(exe_p)], text=True, stderr=subprocess.STDOUT)
    dlls = []
    for line in out.splitlines():
        s = line.strip()
        if re.fullmatch(r"[A-Za-z0-9_.-]+\.[dD][lL][lL]", s):
            dlls.append(s)
    print(f"40-cli: {exe_name} DLL imports: {dlls}", flush=True)
    for dll in dlls:
        lo = dll.lower()
        if lo.startswith("api-ms-win-") or (sys32 / lo).is_file() or (sys32 / "downlevel" / lo).is_file():
            continue
        if redist and (redist / lo).is_file():
            dst = bin_dir / lo
            if not dst.is_file():
                shutil.copyfile(redist / lo, dst)
                print(f"40-cli: staged app-local CRT DLL {lo}", flush=True)
        else:
            raise SystemExit(f"40-cli: {exe_name} has unexpected non-system DLL dependency: {dll}")
PY
fi

chmod +x "$STAGE_OUT/bin/lakeport${EXE_EXT}" "$STAGE_OUT/bin/lakeport-init${EXE_EXT}"

if [[ -f "$CLI_RECEIPT" ]]; then
  cp "$CLI_RECEIPT" "$STAGE_OUT/cli-build-receipt.json"
fi
if [[ -f "$CLI_BUILD_DIR/dag-metrics.json" ]]; then
  cp "$CLI_BUILD_DIR/dag-metrics.json" "$STAGE_OUT/dag-metrics.json"
fi

# Clean large intermediate build dirs after copying cli-olean/metrics
rm -rf "$CLI_BUILD_DIR" "$INIT_BUILD_DIR" "$STAGE_DIR/zlib-build" "$STAGE_DIR/win-sdk.json"

stage_end passed "built lakeport and lakeport-init with pinned stage-10 Lean"
