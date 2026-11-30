#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERMETIC_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib.sh
source "${LAKEPORT_HERMETIC_LIB:-$HERMETIC_DIR/lib.sh}"

WORK_ARG="${WORK:-}"
TARGET_ARG="${TARGET:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --work) WORK_ARG="${2:?missing --work}"; shift 2 ;;
    --work=*) WORK_ARG="${1#*=}"; shift ;;
    --target) TARGET_ARG="${2:?missing --target}"; shift 2 ;;
    --target=*) TARGET_ARG="${1#*=}"; shift ;;
    --help|-h)
      echo "Usage: stages/60-em-cache.sh --work <dir> --target <target>"
      exit 0
      ;;
    *) echo "60-em-cache.sh: unknown option '$1'" >&2; exit 2 ;;
  esac
done

if [[ -z "$WORK_ARG" || -z "$TARGET_ARG" ]]; then
  echo "60-em-cache.sh: --work and --target (or WORK/TARGET env) are required" >&2
  exit 2
fi

hermetic_init "$WORK_ARG" "$TARGET_ARG"

TC_OUT="$(stage_out_of 10-toolchains)"
WEBRT_OUT="$(stage_out_of 20-webrt)"
CLI_OUT="$(stage_out_of 40-cli)"
CLOSURE_OUT="$(stage_out_of 50-closure)"

stage_input \
  "$WORK/stages/10-toolchains/receipt.json" \
  "$WORK/stages/20-webrt/receipt.json" \
  "$WORK/stages/40-cli/receipt.json" \
  "$WORK/stages/50-closure/receipt.json"

rc=0
stage_begin 60-em-cache || rc=$?
if [[ "$rc" -eq 10 ]]; then
  exit 0
elif [[ "$rc" -ne 0 ]]; then
  exit "$rc"
fi

EXE_EXT=""
[[ "$TARGET" == win32-* ]] && EXE_EXT=".exe"
CLI_BIN="$CLI_OUT/bin/lakeport${EXE_EXT}"

STD_ARCHIVE="$WEBRT_OUT/webrt/std/libStd.a"
if [[ ! -f "$STD_ARCHIVE" && -f "$WEBRT_OUT/std/libStd.a" ]]; then
  STD_ARCHIVE="$WEBRT_OUT/std/libStd.a"
fi
WEBRT_DIR="$WEBRT_OUT/webrt"
if [[ ! -d "$WEBRT_DIR/build" && -d "$WEBRT_OUT/build" ]]; then
  WEBRT_DIR="$WEBRT_OUT"
fi

_link_entry() {
  local src="$1" dst="$2"
  if _hermetic_is_win32; then
    if [[ -d "$src" ]]; then
      local wsrc wdst
      wsrc="$(cygpath -w "$src")"
      wdst="$(cygpath -w "$dst")"
      "$HERMETIC_PYTHON" -I -c 'import subprocess,sys; subprocess.run(["cmd.exe","/c","mklink","/J",sys.argv[1],sys.argv[2]], check=True, stdout=subprocess.DEVNULL)' "$wdst" "$wsrc"
    else
      cp -p "$src" "$dst"
    fi
  else
    ln -s "$src" "$dst"
  fi
}

_rm_view_tree() {
  local dir="$1"
  [[ -e "$dir" ]] || return 0
  if _hermetic_is_win32; then
    "$HERMETIC_PYTHON" -I - "$(_hermetic_to_native_path "$dir")" <<'PY'
import os, pathlib, shutil, subprocess, sys
root = pathlib.Path(sys.argv[1])
def rm(p: pathlib.Path):
    if not p.exists() and not p.is_symlink():
        return
    if p.is_dir():
        # Detect NTFS junction via os.path.isjunction (Python 3.12+) or reparse point
        is_j = getattr(os.path, "isjunction", lambda x: False)(p) or p.is_symlink()
        if is_j:
            subprocess.run(["cmd.exe", "/c", "rmdir", str(p)], check=False)
            return
        for child in list(p.iterdir()):
            rm(child)
        try:
            p.rmdir()
        except OSError:
            shutil.rmtree(p, ignore_errors=True)
    else:
        p.unlink(missing_ok=True)
rm(root)
PY
  else
    rm -rf "$dir"
  fi
}

# Build a clean emsdk view whose upstream/emscripten/cache is empty so WasmCache.ensureWarmEmCache
# cannot short-circuit from any pre-populated SDK cache and Emscripten populates strictly what
# the reference dev + --release mobile template builds need.
EMSDK_SRC="$TC_OUT/emsdk"
EMSDK_VIEW="$STAGE_DIR/emsdk-clean"
_rm_view_tree "$EMSDK_VIEW"
mkdir -p "$EMSDK_VIEW/upstream/emscripten/cache"
for entry in "$EMSDK_SRC"/* "$EMSDK_SRC"/.[!.]*; do
  [[ -e "$entry" ]] || continue
  base="$(basename "$entry")"
  [[ "$base" == "upstream" ]] && continue
  [[ "$base" == ".emscripten" ]] && continue
  _link_entry "$entry" "$EMSDK_VIEW/$base"
done
for entry in "$EMSDK_SRC/upstream"/*; do
  [[ -e "$entry" ]] || continue
  base="$(basename "$entry")"
  [[ "$base" == "emscripten" ]] && continue
  _link_entry "$entry" "$EMSDK_VIEW/upstream/$base"
done
for entry in "$EMSDK_SRC/upstream/emscripten"/*; do
  [[ -e "$entry" ]] || continue
  base="$(basename "$entry")"
  [[ "$base" == "cache" ]] && continue
  _link_entry "$entry" "$EMSDK_VIEW/upstream/emscripten/$base"
done

# Generate .emscripten inside EMSDK_VIEW pointing at EMSDK_VIEW/upstream and host node
NODE_BIN="${HERMETIC_NODE:-$(command -v node || true)}"
if [[ -z "$NODE_BIN" && -x /usr/local/bin/node ]]; then
  NODE_BIN="/usr/local/bin/node"
fi
if [[ -z "$NODE_BIN" && -x /usr/bin/node ]]; then
  NODE_BIN="/usr/bin/node"
fi
if [[ -n "$NODE_BIN" && -x "$NODE_BIN" ]]; then
  NODE_DIR="$(dirname "$NODE_BIN")"
  export HERMETIC_PINNED_PATH="${HERMETIC_PINNED_PATH:+${HERMETIC_PINNED_PATH}:}${NODE_DIR}"
fi
EMSDK_VIEW_CFG="$(_hermetic_to_native_path "$EMSDK_VIEW")"
NODE_BIN_CFG="$( [[ -n "$NODE_BIN" ]] && _hermetic_to_native_path "$NODE_BIN" || echo "node" )"
cat > "$EMSDK_VIEW/.emscripten" <<EOF
LLVM_ROOT = '${EMSDK_VIEW_CFG}/upstream/bin'
BINARYEN_ROOT = '${EMSDK_VIEW_CFG}/upstream'
EMSCRIPTEN_ROOT = '${EMSDK_VIEW_CFG}/upstream/emscripten'
NODE_JS = '${NODE_BIN_CFG}'
EOF

# Locate pinned Tailwind if available in stage 10 or input lock; otherwise scaffold with --no-tailwind
TAILWIND_BIN=""
for cand in \
  "$TC_OUT/tailwind/tailwindcss${EXE_EXT}" \
  "$TC_OUT/bin/tailwindcss${EXE_EXT}" \
  "$TC_OUT/tailwindcss${EXE_EXT}"; do
  if [[ -x "$cand" ]]; then
    TAILWIND_BIN="$cand"
    break
  fi
done
if [[ -z "$TAILWIND_BIN" ]]; then
  if TW_CACHED="$(fetch_input tailwind "$TARGET" 2>/dev/null || true)"; then
    if [[ -n "$TW_CACHED" && -f "$TW_CACHED" ]]; then
      mkdir -p "$STAGE_DIR/bin"
      cp "$TW_CACHED" "$STAGE_DIR/bin/tailwindcss${EXE_EXT}"
      chmod +x "$STAGE_DIR/bin/tailwindcss${EXE_EXT}"
      TAILWIND_BIN="$STAGE_DIR/bin/tailwindcss${EXE_EXT}"
    fi
  fi
fi

# Assemble stage-local LAKEPORT_HOME with toolchains/ pointing strictly at stage outputs
LP_HOME="$STAGE_DIR/lakeport-home"
LP_TASK="$STAGE_DIR/task"
LP_RTCACHE="$STAGE_DIR/runtime-cache"
EMPTY_EM_SRC="$STAGE_DIR/empty-em-cache"
PROBE_APP="$STAGE_DIR/mobile-probe"
_rm_view_tree "$LP_HOME"
rm -rf "$LP_TASK" "$LP_RTCACHE" "$EMPTY_EM_SRC" "$PROBE_APP"
mkdir -p "$LP_HOME/toolchains" "$LP_TASK" "$LP_RTCACHE" "$EMPTY_EM_SRC"

# Wire toolchains/ symlinks (or junctions on Windows) matching managed layout (lean-4.35.0, emsdk-3.1.44, repo)
_link_entry "$TC_OUT/lean" "$LP_HOME/toolchains/lean-4.35.0"
_link_entry "$EMSDK_VIEW" "$LP_HOME/toolchains/emsdk-3.1.44"
_link_entry "$HERMETIC_ROOT" "$LP_HOME/toolchains/repo"

TC_JSON="$LP_HOME/toolchains/toolchain.json"
"$HERMETIC_PYTHON" -I - \
    "$(_hermetic_to_native_path "$TC_JSON")" \
    "$(_hermetic_to_native_path "$TC_OUT/lean")" \
    "$(_hermetic_to_native_path "$EMSDK_VIEW")" \
    "$(_hermetic_to_native_path "$WEBRT_DIR")" \
    "$(_hermetic_to_native_path "$STD_ARCHIVE")" \
    "$(_hermetic_to_native_path "$CLOSURE_OUT/closure")" \
    "$(_hermetic_to_native_path "$EMPTY_EM_SRC")" <<'PY'
import hashlib, json, pathlib, sys

out_path = pathlib.Path(sys.argv[1])
lean_dir = pathlib.Path(sys.argv[2]).resolve()
emsdk_dir = pathlib.Path(sys.argv[3]).resolve()
webrt_dir = pathlib.Path(sys.argv[4]).resolve()
std_arch = pathlib.Path(sys.argv[5]).resolve()
closure_dir = pathlib.Path(sys.argv[6]).resolve()
empty_em = pathlib.Path(sys.argv[7]).resolve()

def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

closure_arch = closure_dir / "archives/libComponentEntry2Closure.a"
leanrt_arch = webrt_dir / "build/leanrt/libleanrt.a"
init_arch = webrt_dir / "build/init/libInit.a"
libuv_arch = webrt_dir / "build/libuv/libuv.a"
cflags_file = webrt_dir / "build/init/cflags.txt"

cfg = {
    "leanTcDir": lean_dir.as_posix(),
    "emsdkDir": emsdk_dir.as_posix(),
    "webrtDir": webrt_dir.as_posix(),
    "stdArchive": std_arch.as_posix(),
    "closureReleaseDir": closure_dir.as_posix(),
    "closureArchive": closure_arch.as_posix(),
    "oleanBaseSource": (closure_dir / "lib").as_posix(),
    "emCacheSource": empty_em.as_posix(),
    "sha256": {
        closure_arch.as_posix(): sha256_file(closure_arch),
        std_arch.as_posix(): sha256_file(std_arch),
        leanrt_arch.as_posix(): sha256_file(leanrt_arch),
        # Bind the freshly built hermetic webrt (as consumer setup does from the v3 manifest);
        # otherwise Toolchain.webrtPins falls back to the legacy developer-archive hashes.
        init_arch.as_posix(): sha256_file(init_arch),
        libuv_arch.as_posix(): sha256_file(libuv_arch),
        cflags_file.as_posix(): sha256_file(cflags_file),
    },
}
out_path.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
PY

CLI_ENV=(
  "LAKEPORT_HOME=$(_hermetic_to_native_path "$LP_HOME")"
  "LAKEPORT_TOOLCHAIN_CONFIG=$(_hermetic_to_native_path "$TC_JSON")"
  "LAKEPORT_TASK_DIR=$(_hermetic_to_native_path "$LP_TASK")"
  "LAKEPORT_RUNTIME_CACHE_DIR=$(_hermetic_to_native_path "$LP_RTCACHE")"
  "LAKEPORT_REPO=$(_hermetic_to_native_path "$HERMETIC_ROOT")"
  "LAKEPORT_CLI_DIR=$(_hermetic_to_native_path "$HERMETIC_ROOT/packages/lakeport-cli")"
  "EM_CONFIG=$(_hermetic_to_native_path "$EMSDK_VIEW/.emscripten")"
)
if [[ -n "$TAILWIND_BIN" ]]; then
  CLI_ENV+=("LAKEPORT_TAILWIND_BIN=$(_hermetic_to_native_path "$TAILWIND_BIN")")
fi

# Scaffold mobile template app using stage-40 CLI with --no-setup.
PROBE_APP_CLI="$(_hermetic_to_native_path "$PROBE_APP")"
INIT_ARGS=(init "$PROBE_APP_CLI" --template mobile --yes --no-setup)
if [[ -z "$TAILWIND_BIN" ]]; then
  INIT_ARGS+=(--no-tailwind)
fi

if ! run_clean env "${CLI_ENV[@]}" "$CLI_BIN" "${INIT_ARGS[@]}"; then
  stage_end failed "lakeport init mobile probe failed"
  exit 1
fi

# Run reference web builds (dev then --release) from a fresh empty EM_CACHE.
# Note: cold release build may take several minutes; record both wall times verbatim.
DEV_T0="$("$HERMETIC_PYTHON" -I -c 'import time; print(f"{time.time():.6f}")')"
if ! with_compile_locks run_clean env "${CLI_ENV[@]}" "$CLI_BIN" build web "$PROBE_APP_CLI"; then
  stage_end failed "reference dev 'lakeport build web' failed"
  exit 1
fi
DEV_T1="$("$HERMETIC_PYTHON" -I -c 'import time; print(f"{time.time():.6f}")')"

REL_T0="$("$HERMETIC_PYTHON" -I -c 'import time; print(f"{time.time():.6f}")')"
if ! with_compile_locks run_clean env "${CLI_ENV[@]}" "$CLI_BIN" build web "$PROBE_APP_CLI" --release; then
  stage_end failed "reference release 'lakeport build web --release' failed"
  exit 1
fi
REL_T1="$("$HERMETIC_PYTHON" -I -c 'import time; print(f"{time.time():.6f}")')"

# Read pinned Emscripten metadata from input lock (with safe fallback if lock lacks a key in non-hermetic test mode)
EM_VER="$(lock_get inputs.emsdk.version 2>/dev/null || true)"
if [[ -z "$EM_VER" && -f "$EMSDK_SRC/upstream/emscripten/emscripten-version.txt" ]]; then
  EM_VER="$(tr -d '"\r\n ' < "$EMSDK_SRC/upstream/emscripten/emscripten-version.txt" | sed 's/-git$//')"
fi
EM_VER="${EM_VER:-3.1.44}"

EM_REL_HASH="$(lock_get inputs.emsdk.releases_hash 2>/dev/null || true)"
EM_REL_HASH="${EM_REL_HASH:-b90507fcf011da61bacfca613569d882f7749552}"

# Copy populated EM_CACHE into STAGE_OUT/em-cache, excluding *.lock and sanity.txt, keeping symbol_lists/
POPULATED_CACHE="$LP_TASK/em-cache"
OUT_CACHE="$STAGE_OUT/em-cache"
rm -rf "$OUT_CACHE"
mkdir -p "$OUT_CACHE"

"$HERMETIC_PYTHON" -I - \
    "$(_hermetic_to_native_path "$POPULATED_CACHE")" \
    "$(_hermetic_to_native_path "$OUT_CACHE")" \
    "$(_hermetic_to_native_path "$EMSDK_SRC/upstream/bin/clang${EXE_EXT}")" \
    "$EM_VER" "$EM_REL_HASH" "$DEV_T0" "$DEV_T1" "$REL_T0" "$REL_T1" \
    "$(_hermetic_to_native_path "$STAGE_DIR/timings.json")" <<'PY'
import hashlib, json, os, pathlib, re, shutil, subprocess, sys

src_cache = pathlib.Path(sys.argv[1]).resolve()
dst_cache = pathlib.Path(sys.argv[2]).resolve()
clang_bin = pathlib.Path(sys.argv[3]).resolve()
em_ver = sys.argv[4]
em_rel_hash = sys.argv[5]
dev_s = round(max(0.0, float(sys.argv[7]) - float(sys.argv[6])), 3)
rel_s = round(max(0.0, float(sys.argv[9]) - float(sys.argv[8])), 3)
timings_path = pathlib.Path(sys.argv[10])

if not src_cache.is_dir():
    raise SystemExit(f"60-em-cache: populated em-cache not found at {src_cache}")
if not clang_bin.is_file():
    raise SystemExit(f"60-em-cache: emsdk clang not found at {clang_bin}")

def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

# Copy regular files (skip *.lock, sanity.txt, transient build/ intermediates, and sysroot/lib/wasm32-emscripten/lto)
copied_count = 0
lto_detected = []
for root_dir, dirnames, filenames in os.walk(src_cache, followlinks=False):
    dirnames.sort()
    filenames.sort()
    root_p = pathlib.Path(root_dir)
    rel_dir = root_p.relative_to(src_cache)
    # Skip transient build/ object scratch dir if present at top level
    if rel_dir == pathlib.Path(".") and "build" in dirnames:
        dirnames.remove("build")
    # Never ship sysroot/lib/wasm32-emscripten/lto (WS2 contract: sysroot is linked non-LTO only)
    if rel_dir.as_posix() == "sysroot/lib/wasm32-emscripten" and "lto" in dirnames:
        lto_dir = root_p / "lto"
        for lto_f in sorted(lto_dir.rglob("*")):
            if lto_f.is_file():
                lto_detected.append(lto_f.relative_to(src_cache).as_posix())
        dirnames.remove("lto")
        sys.stderr.write(
            f"60-em-cache: WARNING: reference builds produced {len(lto_detected)} /lto file(s); excluding sysroot/lib/wasm32-emscripten/lto per WS2 contract\n"
        )
    for d in list(dirnames):
        if (root_p / d).is_symlink():
            raise SystemExit(f"60-em-cache: refusing symlink dir in em-cache: {root_p / d}")
    for fname in filenames:
        if fname.endswith(".lock") or fname == "sanity.txt":
            continue
        sp = root_p / fname
        if sp.is_symlink():
            raise SystemExit(f"60-em-cache: refusing symlink file in em-cache: {sp}")
        if not sp.is_file():
            continue
        rel = sp.relative_to(src_cache)
        dp = dst_cache / rel
        dp.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(sp, dp)
        os.chmod(dp, 0o644)
        copied_count += 1

# Parse LLVM major.minor from `clang --version`
clang_ver_out = subprocess.check_output([str(clang_bin), "--version"], text=True)
m = re.search(r"clang version\s+(\d+\.\d+)", clang_ver_out)
if not m:
    raise SystemExit(f"60-em-cache: cannot parse llvm_major_minor from clang --version: {clang_ver_out!r}")
llvm_major_minor = m.group(1)
clang_sha = sha256_file(clang_bin)

# Inventory all non-LTO compiled sysroot archives (.a) and CRT objects (.o) under sysroot/lib/wasm32-emscripten/
archives = {}
sysroot_lib = dst_cache / "sysroot" / "lib" / "wasm32-emscripten"
if sysroot_lib.is_dir():
    for fp in sorted(sysroot_lib.iterdir()):
        if fp.is_file() and (fp.suffix in (".a", ".o")):
            rel = fp.relative_to(dst_cache).as_posix()
            archives[rel] = sha256_file(fp)

if not archives:
    raise SystemExit("60-em-cache: no sysroot archives were produced under sysroot/lib/wasm32-emscripten")

record = {
    "schema": "lakeport.em-cache/1",
    "emscripten_version": em_ver,
    "emsdk_releases_hash": em_rel_hash,
    "clang_sha256": clang_sha,
    "llvm_major_minor": llvm_major_minor,
    "variants": ["wasm32-emscripten"],
    "archives": dict(sorted(archives.items())),
}
rec_path = dst_cache / "lakeport-em-cache.json"
rec_path.write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8")
os.chmod(rec_path, 0o644)

timings = {
    "dev_build_seconds": dev_s,
    "release_build_seconds": rel_s,
    "copied_files": copied_count,
    "archive_count": len(archives),
    "lto_files_detected_and_excluded": lto_detected,
    "has_symbol_lists": (dst_cache / "symbol_lists").is_dir(),
    "clang_sha256": clang_sha,
    "llvm_major_minor": llvm_major_minor,
}
timings_path.write_text(json.dumps(timings, indent=2) + "\n", encoding="utf-8")
print(
    f"60-em-cache: populated {len(archives)} sysroot archives ({copied_count} total files, "
    f"dev={dev_s}s, release={rel_s}s, llvm={llvm_major_minor})",
    flush=True,
)
PY

cp "$STAGE_DIR/timings.json" "$STAGE_OUT/timings.json"
# Clean probe/task scratch dirs to keep disk usage lean (safely unlink Windows junctions first!)
_rm_view_tree "$LP_HOME"
_rm_view_tree "$EMSDK_VIEW"
rm -rf "$PROBE_APP" "$LP_TASK" "$LP_RTCACHE" "$EMPTY_EM_SRC"

DEV_S="$("$HERMETIC_PYTHON" -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["dev_build_seconds"])' "$(_hermetic_to_native_path "$STAGE_DIR/timings.json")")"
REL_S="$("$HERMETIC_PYTHON" -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["release_build_seconds"])' "$(_hermetic_to_native_path "$STAGE_DIR/timings.json")")"
stage_end passed "populated em-cache from clean mobile template builds (dev=${DEV_S}s, release=${REL_S}s)"
