#!/usr/bin/env bash
set -euo pipefail

# Lakeport release packager.
#
# By default (`--with-runtime-tarball` or `--runtime-only`), delegates to the
# hermetic pipeline (`scripts/release/hermetic/build-release.sh`, stages 40–70,
# or 00–70 when upstream stages are not yet populated in `--work`) and refuses
# `.lakeport/toolchain.json` inputs.
#
# Opt-in `--developer-config [path]` allows packaging against a local developer
# `.lakeport/toolchain.json`, labelling the resulting `release-manifest.json` as
# `hermetic: false` (`build_mode: "non-hermetic"`).

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TARGET=""
VERSION="0.0.0-starter.1"
OUT_DIR=""
WORK_DIR=""
INPUTS_DIR=""
OFFLINE=0
JOBS=""
WITH_RUNTIME=0
RUNTIME_ONLY=0
SDK_SOURCE_DIR="${LAKEPORT_RUNTIME_SDK_SOURCE_DIR:-$ROOT}"
NPM_PACK=0
SKIP_BUILD=0
DEV_CONFIG_ENABLED=0
DEV_CONFIG_PATH=""

usage() {
  cat <<'EOF'
Usage: scripts/release/package-cli.sh [options]

Options:
  --target <platform>         Target triple: linux-x64 | linux-arm64 | darwin-arm64 | darwin-x64 | win32-x64
  --version <ver>             Release version string (default: 0.0.0-starter.1)
  --out-dir <dir>             Disk-backed output directory (required; never /dev/shm)
  --work <dir>                Disk-backed pipeline work dir (default: <out-dir>/work-<target>)
  --inputs <dir>              Content-addressed release input cache dir
  --offline                   Fail rather than fetch missing inputs
  --jobs <N>                  Concurrent compiler workers
  --with-runtime-tarball      Package hermetic runtime bundle v3 + self-contained CLI archive
  --runtime-only              Package only the runtime bundle v3 + SHA256SUMS.txt + release-manifest.json
  --developer-config [path]   Opt-in developer .lakeport/toolchain.json input (labels output non-hermetic)
  --sdk-source-dir <dir>      Git checkout used for SDK snapshot (default: repo root)
  --npm-pack                  Populate packages/lakeport-npm/cli-<target> + checksums.json and run npm pack
  --skip-build                In --developer-config / CLI-only mode, reuse packages/lakeport-cli/bin/lakeport
  --help, -h                  Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target) TARGET="${2:?missing target}"; shift 2 ;;
    --target=*) TARGET="${1#*=}"; shift ;;
    --version) VERSION="${2:?missing version}"; shift 2 ;;
    --version=*) VERSION="${1#*=}"; shift ;;
    --out-dir) OUT_DIR="${2:?missing out-dir}"; shift 2 ;;
    --out-dir=*) OUT_DIR="${1#*=}"; shift ;;
    --work) WORK_DIR="${2:?missing work}"; shift 2 ;;
    --work=*) WORK_DIR="${1#*=}"; shift ;;
    --inputs) INPUTS_DIR="${2:?missing inputs}"; shift 2 ;;
    --inputs=*) INPUTS_DIR="${1#*=}"; shift ;;
    --offline) OFFLINE=1; shift ;;
    --jobs) JOBS="${2:?missing jobs}"; shift 2 ;;
    --jobs=*) JOBS="${1#*=}"; shift ;;
    --with-runtime-tarball) WITH_RUNTIME=1; shift ;;
    --runtime-only) RUNTIME_ONLY=1; WITH_RUNTIME=1; shift ;;
    --developer-config)
      DEV_CONFIG_ENABLED=1
      if [[ $# -ge 2 && "$2" != --* ]]; then
        DEV_CONFIG_PATH="$2"
        shift 2
      else
        shift
      fi
      ;;
    --developer-config=*)
      DEV_CONFIG_ENABLED=1
      DEV_CONFIG_PATH="${1#*=}"
      shift
      ;;
    --sdk-source-dir) SDK_SOURCE_DIR="${2:?missing sdk-source-dir}"; shift 2 ;;
    --sdk-source-dir=*) SDK_SOURCE_DIR="${1#*=}"; shift ;;
    --npm-pack) NPM_PACK=1; shift ;;
    --skip-build) SKIP_BUILD=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "package-cli.sh: unknown option '$1'" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$OUT_DIR" ]]; then
  echo "package-cli.sh: --out-dir is required" >&2
  exit 2
fi

to_native_path() {
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
      if command -v cygpath >/dev/null 2>&1; then
        cygpath -m "$1"
        return 0
      fi
      ;;
  esac
  printf '%s\n' "$1"
}

canonicalize_path() {
  python3 -I -c 'import os,sys; print(os.path.realpath(os.path.abspath(sys.argv[1])))' "$(to_native_path "$1")"
}

assert_not_dev_shm() {
  local label="$1" raw="$2" resolved
  resolved="$(canonicalize_path "$raw")"
  if [[ "$raw" == "/dev/shm" || "$raw" == /dev/shm/* || "$resolved" == "/dev/shm" || "$resolved" == /dev/shm/* ]]; then
    echo "package-cli.sh: refusing /dev/shm path for $label ($raw -> $resolved)" >&2
    exit 2
  fi
}

assert_not_dev_shm "--out-dir" "$OUT_DIR"
assert_not_dev_shm "--sdk-source-dir" "$SDK_SOURCE_DIR"
[[ -n "$WORK_DIR" ]] && assert_not_dev_shm "--work" "$WORK_DIR"

if [[ -z "$TARGET" ]]; then
  RAW_OS="$(uname -s)"
  RAW_ARCH="$(uname -m)"
  case "$RAW_OS" in
    Linux) OS="linux" ;;
    Darwin) OS="darwin" ;;
    MINGW*|MSYS*|CYGWIN*) OS="win32" ;;
    *) echo "package-cli.sh: unsupported OS $RAW_OS" >&2; exit 2 ;;
  esac
  case "$RAW_ARCH" in
    x86_64|amd64) ARCH="x64" ;;
    aarch64|arm64) ARCH="arm64" ;;
    *) echo "package-cli.sh: unsupported arch $RAW_ARCH" >&2; exit 2 ;;
  esac
  TARGET="${OS}-${ARCH}"
fi

case "$TARGET" in
  linux-x64|linux-arm64|darwin-arm64|darwin-x64|win32-x64) ;;
  *) echo "package-cli.sh: invalid target '$TARGET'" >&2; exit 2 ;;
esac

mkdir -p "$OUT_DIR"
OUT_DIR="$(canonicalize_path "$OUT_DIR")"
WORK="${WORK_DIR:-$OUT_DIR/work-${TARGET}}"
assert_not_dev_shm "WORK" "$WORK"

# Refuse .lakeport/toolchain.json unless --developer-config is explicitly passed
if [[ "$DEV_CONFIG_ENABLED" != "1" && -n "${LAKEPORT_TOOLCHAIN_CONFIG:-}" ]]; then
  case "$LAKEPORT_TOOLCHAIN_CONFIG" in
    */.lakeport/toolchain.json|.lakeport/toolchain.json)
      echo "package-cli.sh: refusing .lakeport/toolchain.json without --developer-config (set --developer-config to opt in to a non-hermetic build)" >&2
      exit 2
      ;;
  esac
fi

npm_pack_from_stage() {
  local bin_src="$1" lib_src="$2"
  echo "[npm] Populating @lakeport/cli-${TARGET} and packing npm tarballs..."
  local npm_pkg="$ROOT/packages/lakeport-npm/cli-${TARGET}"
  rm -rf "$npm_pkg/bin" "$npm_pkg/lib"
  mkdir -p "$npm_pkg/bin" "$npm_pkg/lib"
  cp -a "$bin_src/." "$npm_pkg/bin/"
  if [[ -d "$lib_src" ]]; then
    cp -a "$lib_src/." "$npm_pkg/lib/" 2>/dev/null || true
  fi
  python3 -I - "$(to_native_path "$npm_pkg")" "$TARGET" <<'PY'
import hashlib, json, pathlib, sys
pkg = pathlib.Path(sys.argv[1])
target = sys.argv[2]
files = {}
for sub in ("bin", "lib"):
    d = pkg / sub
    if d.is_dir():
        for p in sorted(d.iterdir()):
            if p.is_file():
                files[f"{sub}/{p.name}"] = hashlib.sha256(p.read_bytes()).hexdigest()
(pkg / "checksums.json").write_text(json.dumps({
    "schema": "lakeport.cli-checksums/1",
    "target": target,
    "status": "built",
    "files": files,
}, indent=2) + "\n")
PY
  mkdir -p "$OUT_DIR/npm"
  (cd "$npm_pkg" && npm pack --pack-destination "$OUT_DIR/npm")
  (cd "$ROOT/packages/lakeport-npm/lakeport" && npm pack --pack-destination "$OUT_DIR/npm")
  (cd "$ROOT/packages/create-lakeport" && npm pack --pack-destination "$OUT_DIR/npm")
}

# Hermetic path (default): thin wrapper over scripts/release/hermetic/build-release.sh (stages 40–70)
if [[ "$DEV_CONFIG_ENABLED" != "1" ]]; then
  STAGES_LIST=""
  if [[ "$RUNTIME_ONLY" == "1" ]]; then
    if [[ -f "$WORK/stages/10-toolchains/receipt.json" && -f "$WORK/stages/20-webrt/receipt.json" && -f "$WORK/stages/40-cli/receipt.json" ]]; then
      STAGES_LIST="50-closure,60-em-cache,70-bundle"
    else
      STAGES_LIST="00-fetch,10-toolchains,20-webrt,30-android-runtime,40-cli,50-closure,60-em-cache,70-bundle"
    fi
  elif [[ "$WITH_RUNTIME" == "1" ]]; then
    if [[ -f "$WORK/stages/10-toolchains/receipt.json" && -f "$WORK/stages/20-webrt/receipt.json" ]]; then
      STAGES_LIST="40-cli,50-closure,60-em-cache,70-bundle"
    else
      STAGES_LIST="00-fetch,10-toolchains,20-webrt,30-android-runtime,40-cli,50-closure,60-em-cache,70-bundle"
    fi
  else
    # Default CLI + runtime release (self-contained CLI archive embeds runtime bundle v3)
    if [[ -f "$WORK/stages/10-toolchains/receipt.json" && -f "$WORK/stages/20-webrt/receipt.json" ]]; then
      STAGES_LIST="40-cli,50-closure,60-em-cache,70-bundle"
    else
      STAGES_LIST="00-fetch,10-toolchains,20-webrt,30-android-runtime,40-cli,50-closure,60-em-cache,70-bundle"
    fi
  fi

  DRIVER_ARGS=(
    --target "$TARGET"
    --version "$VERSION"
    --work "$WORK"
    --out "$OUT_DIR"
    --stages "$STAGES_LIST"
  )
  [[ -n "$INPUTS_DIR" ]] && DRIVER_ARGS+=(--inputs "$INPUTS_DIR")
  [[ "$OFFLINE" == "1" ]] && DRIVER_ARGS+=(--offline)
  [[ -n "$JOBS" ]] && DRIVER_ARGS+=(--jobs "$JOBS")

  LAKEPORT_RUNTIME_ONLY="$RUNTIME_ONLY" \
    bash "$ROOT/scripts/release/hermetic/build-release.sh" "${DRIVER_ARGS[@]}"

  if [[ "$NPM_PACK" == "1" && "$RUNTIME_ONLY" != "1" ]]; then
    npm_pack_from_stage "$WORK/stages/40-cli/out/bin" "$WORK/stages/40-cli/out/lib"
  fi
  exit 0
fi

# Opt-in non-hermetic developer-config mode (--developer-config)
CONFIG="${DEV_CONFIG_PATH:-${LAKEPORT_TOOLCHAIN_CONFIG:-$ROOT/.lakeport/toolchain.json}}"
if [[ ! -f "$CONFIG" ]] && command -v git >/dev/null 2>&1; then
  GIT_COMMON="$(git -C "$ROOT" rev-parse --git-common-dir 2>/dev/null || true)"
  if [[ -n "$GIT_COMMON" ]]; then
    COMMON_DIR="$GIT_COMMON"
    [[ "$GIT_COMMON" != /* ]] && COMMON_DIR="$ROOT/$GIT_COMMON"
    COMMON_ROOT="$(cd "$COMMON_DIR/.." 2>/dev/null && pwd || true)"
    if [[ -n "$COMMON_ROOT" && -f "$COMMON_ROOT/.lakeport/toolchain.json" ]]; then
      CONFIG="$COMMON_ROOT/.lakeport/toolchain.json"
    fi
  fi
fi
if [[ ! -f "$CONFIG" ]]; then
  echo "package-cli.sh: --developer-config file not found: $CONFIG" >&2
  exit 1
fi
echo "package-cli.sh: WARNING: using --developer-config ($CONFIG); output will be labelled non-hermetic" >&2

STAGE="$WORK/dev-stage"
rm -rf "$STAGE"
mkdir -p "$STAGE/bin" "$STAGE/lib" "$WORK/tmp"
export TMPDIR="$WORK/tmp"

EXE_EXT=""
[[ "$TARGET" == win32-* ]] && EXE_EXT=".exe"
CC_BIN="${CC:-cc}"

if [[ "$RUNTIME_ONLY" != "1" ]]; then
  TC="${LAKEPORT_LEAN_TC:-$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("leanTcDir", ""))' "$CONFIG")}"
  if [[ -z "$TC" || (! -e "$TC/bin/lean" && ! -e "$TC/bin/lean.exe") ]]; then
    echo "package-cli.sh: Lean toolchain not found in $CONFIG" >&2
    exit 1
  fi
  if [[ "$SKIP_BUILD" != "1" ]]; then
    BUILD_ARGS=()
    [[ -n "$JOBS" ]] && BUILD_ARGS+=(--jobs "$JOBS")
    if [[ "$TARGET" == win32-* ]] && command -v pwsh >/dev/null 2>&1; then
      LAKEPORT_CLI_BUILD_DIR="$WORK/cli-build" LAKEPORT_CLI_TMPDIR="$WORK/tmp" \
        pwsh -NoProfile -ExecutionPolicy Bypass -File "$ROOT/packages/lakeport-cli/build.ps1"
    else
      LAKEPORT_LEAN_TC="$TC" LAKEPORT_CLI_BUILD_DIR="$WORK/cli-build" LAKEPORT_CLI_TMPDIR="$WORK/tmp" KEEP_BUILD_DIR=0 \
        bash "$ROOT/packages/lakeport-cli/build.sh" "${BUILD_ARGS[@]}"
    fi
  fi
  cp "$ROOT/packages/lakeport-cli/bin/lakeport${EXE_EXT}" "$STAGE/bin/lakeport${EXE_EXT}"

  INIT_BUILD="$WORK/init-build"
  rm -rf "$INIT_BUILD"
  mkdir -p "$INIT_BUILD/LakeportCli"
  printf '%s\n' 'import LakeportCli.Init' 'def main (args : List String) : IO UInt32 := LakeportCli.Init.run args' > "$INIT_BUILD/Main.lean"
  LOCK_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/locks"
  mkdir -p "$LOCK_DIR"
  build_init_dev() {
    "$TC/bin/lean" -j1 --root="$ROOT/packages/lakeport-cli/src" -o "$INIT_BUILD/LakeportCli/Init.olean" -c "$INIT_BUILD/Init.c" "$ROOT/packages/lakeport-cli/src/LakeportCli/Init.lean"
    LEAN_PATH="$INIT_BUILD" "$TC/bin/lean" -j1 --root="$INIT_BUILD" -c "$INIT_BUILD/Main.c" "$INIT_BUILD/Main.lean"
    "$CC_BIN" -O2 -I"$TC/include" -c "$INIT_BUILD/Init.c" -o "$INIT_BUILD/Init.o"
    "$CC_BIN" -O2 -I"$TC/include" -c "$INIT_BUILD/Main.c" -o "$INIT_BUILD/Main.o"
    LEAN_CC="$CC_BIN" "$TC/bin/leanc" -O2 -L"$TC/lib" -o "$STAGE/bin/lakeport-init${EXE_EXT}" "$INIT_BUILD/Init.o" "$INIT_BUILD/Main.o"
  }
  if [[ "$TARGET" == linux-* ]] && command -v flock >/dev/null 2>&1; then
    export TC ROOT INIT_BUILD STAGE EXE_EXT CC_BIN
    export -f build_init_dev
    flock "$LOCK_DIR/pure-compile.lock" flock "$LOCK_DIR/lean-build.lock" bash -euo pipefail -c 'build_init_dev'
  else
    build_init_dev
  fi
  if [[ "$TARGET" == linux-* ]]; then
    for LIB in libz.so.1 libgcc_s.so.1; do
      SOURCE="$(ldd "$STAGE/bin/lakeport" | awk -v lib="$LIB" '$1==lib {print $3}')"
      [[ -n "$SOURCE" && -f "$SOURCE" ]] && cp -L "$SOURCE" "$STAGE/lib/$LIB"
    done
    if command -v patchelf >/dev/null 2>&1; then
      patchelf --set-rpath '$ORIGIN/../lib' "$STAGE/bin/lakeport"
      patchelf --set-rpath '$ORIGIN/../lib' "$STAGE/bin/lakeport-init"
    fi
  fi
  chmod +x "$STAGE/bin/lakeport${EXE_EXT}" "$STAGE/bin/lakeport-init${EXE_EXT}"
fi

BUNDLE_ARGS=(
  --contract "$ROOT/packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json"
  --version "$VERSION"
  --target "$TARGET"
  --out-dir "$OUT_DIR"
  --stage-dir "$WORK/bundle-stage"
  --sdk-source-dir "$SDK_SOURCE_DIR"
  --developer-config "$CONFIG"
  --non-hermetic
  --emit-latest-alias
)
if [[ "$RUNTIME_ONLY" == "1" ]]; then
  BUNDLE_ARGS+=(--runtime-only)
else
  BUNDLE_ARGS+=(--cli-bin-dir "$STAGE/bin" --cli-lib-dir "$STAGE/lib")
fi

python3 -I "$ROOT/scripts/release/hermetic/bundle.py" "${BUNDLE_ARGS[@]}"

if [[ "$NPM_PACK" == "1" && "$RUNTIME_ONLY" != "1" ]]; then
  npm_pack_from_stage "$STAGE/bin" "$STAGE/lib"
fi
