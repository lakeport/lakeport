#!/usr/bin/env bash
set -euo pipefail

# Reproducible cross-platform CLI & prebuilt runtime tarball packager
# Produces:
#   - lakeport-<version>-<target>.tar.gz (or .zip on win32-x64)
#   - lakeport-<target>.tar.gz (latest alias)
#   - Optional prebuilt runtime tarball: lakeport-runtime-<version>-<target>.tar.gz
#   - SHA256SUMS.txt & release-manifest.json
#   - Optional npm packages (--npm-pack) with generated checksums.json

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TARGET=""
VERSION="0.0.0-starter.1"
OUT_DIR=""
WITH_RUNTIME=0
NPM_PACK=0
SKIP_BUILD=0

usage() {
  cat <<'EOF'
Usage: scripts/release/package-cli.sh [options]

Options:
  --target <platform>       Target triple: linux-x64 | linux-arm64 | darwin-arm64 | darwin-x64 | win32-x64
  --version <ver>           Release version string (default: 0.0.0-starter.1)
  --out-dir <dir>           Disk-backed output directory (required; never /dev/shm)
  --with-runtime-tarball    Also package prebuilt Lakeport runtime closure + web runtime tarball
  --npm-pack                Populate packages/lakeport-npm/cli-<target> + checksums.json and run npm pack
  --skip-build              Use existing packages/lakeport-cli/bin/lakeport instead of rebuilding
  --help, -h                Show this help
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
    --with-runtime-tarball) WITH_RUNTIME=1; shift ;;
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
if [[ "$OUT_DIR" == /dev/shm* ]]; then
  echo "package-cli.sh: refusing /dev/shm output directory: $OUT_DIR" >&2
  exit 2
fi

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
OUT_DIR="$(realpath "$OUT_DIR")"
WORK="$OUT_DIR/work-${TARGET}"
STAGE="$WORK/stage"
rm -rf "$WORK"
mkdir -p "$STAGE/bin" "$STAGE/lib" "$WORK/tmp"
export TMPDIR="$WORK/tmp"

CONFIG="${LAKEPORT_TOOLCHAIN_CONFIG:-$ROOT/.lakeport/toolchain.json}"
if [[ ! -f "$CONFIG" ]] && command -v git >/dev/null 2>&1; then
  GIT_COMMON="$(git -C "$ROOT" rev-parse --git-common-dir 2>/dev/null || true)"
  if [[ -n "$GIT_COMMON" ]]; then
    if [[ "$GIT_COMMON" == /* ]]; then
      COMMON_DIR="$GIT_COMMON"
    else
      COMMON_DIR="$ROOT/$GIT_COMMON"
    fi
    COMMON_ROOT="$(cd "$COMMON_DIR/.." 2>/dev/null && pwd || true)"
    if [[ -n "$COMMON_ROOT" && -f "$COMMON_ROOT/.lakeport/toolchain.json" ]]; then
      CONFIG="$COMMON_ROOT/.lakeport/toolchain.json"
    fi
  fi
fi
TC="${LAKEPORT_LEAN_TC:-}"
if [[ -z "$TC" && -f "$CONFIG" ]]; then
  TC="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("leanTcDir", ""))' "$CONFIG")"
fi
if [[ -z "$TC" ]] && command -v lean >/dev/null 2>&1; then
  TC="$(lean --print-prefix)"
fi
if [[ -z "$TC" || ! -e "$TC/bin/lean" && ! -e "$TC/bin/lean.exe" ]]; then
  echo "package-cli.sh: Lean toolchain not found (set LAKEPORT_LEAN_TC or install lean)" >&2
  exit 1
fi

EXE_EXT=""
[[ "$TARGET" == win32-* ]] && EXE_EXT=".exe"
CC_BIN="${CC:-cc}"

if [[ "$SKIP_BUILD" != "1" ]]; then
  echo "[1/5] Building lakeport CLI for $TARGET..."
  if [[ "$TARGET" == win32-* ]] && command -v pwsh >/dev/null 2>&1; then
    LAKEPORT_CLI_BUILD_DIR="$WORK/cli-build" \
    LAKEPORT_CLI_TMPDIR="$WORK/tmp" \
    pwsh -NoProfile -ExecutionPolicy Bypass -File "$ROOT/packages/lakeport-cli/build.ps1"
  else
    LAKEPORT_CLI_BUILD_DIR="$WORK/cli-build" \
    LAKEPORT_CLI_TMPDIR="$WORK/tmp" \
    KEEP_BUILD_DIR=0 \
    bash "$ROOT/packages/lakeport-cli/build.sh"
  fi
else
  echo "[1/5] Reusing existing lakeport binary (--skip-build)..."
fi

cp "$ROOT/packages/lakeport-cli/bin/lakeport${EXE_EXT}" "$STAGE/bin/lakeport${EXE_EXT}"

echo "[2/5] Building standalone lakeport-init for $TARGET..."
INIT_BUILD="$WORK/init-build"
mkdir -p "$INIT_BUILD/LakeportCli"
printf '%s\n' 'import LakeportCli.Init' 'def main (args : List String) : IO UInt32 := LakeportCli.Init.run args' > "$INIT_BUILD/Main.lean"

LOCK_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/locks"
mkdir -p "$LOCK_DIR"
build_init_bin() {
  "$TC/bin/lean" -j1 --root="$ROOT/packages/lakeport-cli/src" -o "$INIT_BUILD/LakeportCli/Init.olean" -c "$INIT_BUILD/Init.c" "$ROOT/packages/lakeport-cli/src/LakeportCli/Init.lean"
  LEAN_PATH="$INIT_BUILD" "$TC/bin/lean" -j1 --root="$INIT_BUILD" -c "$INIT_BUILD/Main.c" "$INIT_BUILD/Main.lean"
  "$CC_BIN" -O2 -I"$TC/include" -c "$INIT_BUILD/Init.c" -o "$INIT_BUILD/Init.o"
  "$CC_BIN" -O2 -I"$TC/include" -c "$INIT_BUILD/Main.c" -o "$INIT_BUILD/Main.o"
  LEAN_CC="$CC_BIN" "$TC/bin/leanc" -O2 -L"$TC/lib" -o "$STAGE/bin/lakeport-init${EXE_EXT}" "$INIT_BUILD/Init.o" "$INIT_BUILD/Main.o"
}

if [[ "$TARGET" == linux-* ]] && command -v flock >/dev/null 2>&1; then
  export TC ROOT INIT_BUILD STAGE EXE_EXT CC_BIN
  export -f build_init_bin
  flock "$LOCK_DIR/pure-compile.lock" \
    flock "$LOCK_DIR/lean-build.lock" \
    bash -euo pipefail -c 'build_init_bin'
else
  build_init_bin
fi

echo "[3/5] Bundling runtime shared libraries and patching RPATH..."
if [[ "$TARGET" == linux-* ]]; then
  for LIB in libz.so.1 libgcc_s.so.1; do
    SOURCE="$(ldd "$STAGE/bin/lakeport" | awk -v lib="$LIB" '$1==lib {print $3}')"
    if [[ -n "$SOURCE" && -f "$SOURCE" ]]; then
      cp -L "$SOURCE" "$STAGE/lib/$LIB"
    fi
  done
  if command -v patchelf >/dev/null 2>&1; then
    patchelf --set-rpath '$ORIGIN/../lib' "$STAGE/bin/lakeport"
    patchelf --set-rpath '$ORIGIN/../lib' "$STAGE/bin/lakeport-init"
  fi
elif [[ "$TARGET" == darwin-* ]]; then
  if command -v install_name_tool >/dev/null 2>&1; then
    install_name_tool -add_rpath '@executable_path/../lib' "$STAGE/bin/lakeport" 2>/dev/null || true
    install_name_tool -add_rpath '@executable_path/../lib' "$STAGE/bin/lakeport-init" 2>/dev/null || true
  fi
fi

chmod +x "$STAGE/bin/lakeport${EXE_EXT}" "$STAGE/bin/lakeport-init${EXE_EXT}"

echo "[4/5] Creating CLI archive..."
ARCHIVE_VER="lakeport-${VERSION}-${TARGET}.tar.gz"
ARCHIVE_LATEST="lakeport-${TARGET}.tar.gz"
if [[ "$TARGET" == win32-* ]]; then
  ARCHIVE_VER="lakeport-${VERSION}-${TARGET}.zip"
  ARCHIVE_LATEST="lakeport-${TARGET}.zip"
  (cd "$STAGE" && zip -q -r "$OUT_DIR/$ARCHIVE_VER" bin lib)
else
  # Deterministic tar archive when GNU tar supports --sort
  if tar --version 2>/dev/null | grep -qi gnu; then
    tar --sort=name --mtime='UTC 2026-01-01' --owner=0 --group=0 --numeric-owner \
      -C "$STAGE" -czf "$OUT_DIR/$ARCHIVE_VER" bin lib
  else
    tar -C "$STAGE" -czf "$OUT_DIR/$ARCHIVE_VER" bin lib
  fi
fi
cp -f "$OUT_DIR/$ARCHIVE_VER" "$OUT_DIR/$ARCHIVE_LATEST"

RUNTIME_ARCHIVE=""
if [[ "$WITH_RUNTIME" == "1" ]]; then
  echo "[4b/5] Packaging prebuilt Lakeport runtime tarball..."
  RT_STAGE="$WORK/runtime-stage"
  mkdir -p "$RT_STAGE/archives" "$RT_STAGE/webrt/build/init" "$RT_STAGE/webrt/build/leanrt" "$RT_STAGE/webrt/build/libuv"
  python3 - "$CONFIG" "$RT_STAGE" "$VERSION" "$TARGET" <<'PY'
import hashlib, json, pathlib, shutil, sys

cfg_path = pathlib.Path(sys.argv[1])
rt_stage = pathlib.Path(sys.argv[2])
version = sys.argv[3]
target = sys.argv[4]

if not cfg_path.is_file():
    raise SystemExit(f"toolchain config not found: {cfg_path}")
cfg = json.loads(cfg_path.read_text())

manifest_files = {}

def copy_tracked(src, rel_dst):
    src_p = pathlib.Path(src)
    if not src_p.is_file():
        raise SystemExit(f"missing runtime artifact: {src_p}")
    dst_p = rt_stage / rel_dst
    dst_p.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src_p, dst_p)
    manifest_files[rel_dst] = hashlib.sha256(dst_p.read_bytes()).hexdigest()

closure_src = pathlib.Path(cfg["closureArchive"])
closure_name = closure_src.name if closure_src.name in ("libLakeportCoreClosure.a", "libComponentEntry2Closure.a") else "libLakeportCoreClosure.a"
copy_tracked(closure_src, f"archives/{closure_name}")
copy_tracked(cfg["stdArchive"], "archives/libStd.a")

webrt = pathlib.Path(cfg["webrtDir"])
for rel in ("build/init/libInit.a", "build/init/cflags.txt", "build/leanrt/libleanrt.a", "build/libuv/libuv.a"):
    copy_tracked(webrt / rel, f"webrt/{rel}")

manifest = {
    "schema": "lakeport.runtime-bundle/1",
    "version": version,
    "target": target,
    "pins": {
        "lean": "4.35.0",
        "emsdk": "3.1.44",
        "tailwind": "4.3.5",
    },
    "files": manifest_files,
}
(rt_stage / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
PY
  RUNTIME_ARCHIVE="lakeport-runtime-${VERSION}-${TARGET}.tar.gz"
  if tar --version 2>/dev/null | grep -qi gnu; then
    tar --sort=name --mtime='UTC 2026-01-01' --owner=0 --group=0 --numeric-owner \
      -C "$RT_STAGE" -czf "$OUT_DIR/$RUNTIME_ARCHIVE" .
  else
    tar -C "$RT_STAGE" -czf "$OUT_DIR/$RUNTIME_ARCHIVE" .
  fi
fi

if [[ "$NPM_PACK" == "1" ]]; then
  echo "[4c/5] Populating @lakeport/cli-${TARGET} and packing npm tarballs..."
  NPM_PKG="$ROOT/packages/lakeport-npm/cli-${TARGET}"
  rm -rf "$NPM_PKG/bin" "$NPM_PKG/lib"
  mkdir -p "$NPM_PKG/bin" "$NPM_PKG/lib"
  cp -a "$STAGE/bin/." "$NPM_PKG/bin/"
  cp -a "$STAGE/lib/." "$NPM_PKG/lib/" 2>/dev/null || true
  python3 - "$NPM_PKG" "$TARGET" <<'PY'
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
  (cd "$NPM_PKG" && npm pack --pack-destination "$OUT_DIR/npm")
  (cd "$ROOT/packages/lakeport-npm/lakeport" && npm pack --pack-destination "$OUT_DIR/npm")
  (cd "$ROOT/packages/create-lakeport" && npm pack --pack-destination "$OUT_DIR/npm")
fi

echo "[5/5] Writing SHA256SUMS.txt and release-manifest.json..."
python3 - "$OUT_DIR" "$VERSION" "$TARGET" "$ARCHIVE_VER" "$ARCHIVE_LATEST" "$RUNTIME_ARCHIVE" <<'PY'
import hashlib, json, pathlib, sys

out_dir = pathlib.Path(sys.argv[1])
version, target, archive_ver, archive_latest, rt_archive = sys.argv[2:7]

artifacts = [archive_ver, archive_latest]
if rt_archive:
    artifacts.append(rt_archive)

lines = []
entries = {}
for name in artifacts:
    p = out_dir / name
    sha = hashlib.sha256(p.read_bytes()).hexdigest()
    lines.append(f"{sha}  {name}")
    entries[name] = {"sha256": sha, "bytes": p.stat().st_size}

(out_dir / "SHA256SUMS.txt").write_text("\n".join(lines) + "\n")
manifest = {
    "schema": "lakeport.release-manifest/1",
    "version": version,
    "target": target,
    "pins": {
        "lean": "4.35.0",
        "leanToolchain": "leanprover/lean4:v4.35.0",
        "emsdk": "3.1.44",
        "tailwind": "4.3.5",
    },
    "artifacts": entries,
}
(out_dir / "release-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
PY

rm -rf "$WORK"
echo "Done. Artifacts written to $OUT_DIR:"
cat "$OUT_DIR/SHA256SUMS.txt"
