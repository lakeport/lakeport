#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../" && pwd)"
DEST="${1:?supply disk-backed output directory}"
DEST="$(realpath -m -- "$DEST")"
if [[ "$DEST" == /dev/shm || "$DEST" == /dev/shm/* ]]; then
  echo "pack-linux.sh: refusing /dev/shm output directory: $DEST" >&2
  exit 2
fi
mkdir -p "$DEST"
DEST="$(realpath "$DEST")"
export TMPDIR="$DEST/tmp"
mkdir -p "$TMPDIR"
PKG="$ROOT/packages/lakeport-npm/cli-linux-x64"
mkdir -p "$PKG/bin" "$PKG/lib"
cp "$ROOT/packages/lakeport-cli/bin/lakeport" "$PKG/bin/lakeport"
# The init entrypoint imports only the shared scaffold module, so it has no
# compiler/repository initialization dependency.
TC="${LAKEPORT_LEAN_TC:-$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["leanTcDir"])' "$ROOT/.lakeport/toolchain.json")}"
BUILD="$DEST/init-build"
mkdir -p "$BUILD/LakeportCli"
printf '%s\n' 'import LakeportCli.Init' 'def main (args : List String) : IO UInt32 := LakeportCli.Init.run args' > "$BUILD/Main.lean"
CACHE_HOME="$(realpath -m -- "${XDG_CACHE_HOME:-${HOME:-/tmp}/.cache}")"
if [[ "$CACHE_HOME" == /dev/shm || "$CACHE_HOME" == /dev/shm/* ]]; then
  echo "pack-linux.sh: refusing /dev/shm cache directory: $CACHE_HOME" >&2
  exit 2
fi
LOCK_DIR="$CACHE_HOME/lakeport/locks"
mkdir -p "$LOCK_DIR"
CC_BIN="${CC:-$(command -v cc || command -v clang || command -v gcc || echo /usr/bin/cc)}"
build_init_bin() {
  set -euo pipefail
  "$TC/bin/lean" -j1 --root="$ROOT/packages/lakeport-cli/src" -o "$BUILD/LakeportCli/Init.olean" -c "$BUILD/Init.c" "$ROOT/packages/lakeport-cli/src/LakeportCli/Init.lean"
  LEAN_PATH="$BUILD" "$TC/bin/lean" -j1 --root="$BUILD" -c "$BUILD/Main.c" "$BUILD/Main.lean"
  "$CC_BIN" -O2 -I"$TC/include" -c "$BUILD/Init.c" -o "$BUILD/Init.o"
  "$CC_BIN" -O2 -I"$TC/include" -c "$BUILD/Main.c" -o "$BUILD/Main.o"
  LEAN_CC="$CC_BIN" "$TC/bin/leanc" -O2 -L"$TC/lib" -o "$PKG/bin/lakeport-init" "$BUILD/Init.o" "$BUILD/Main.o"
}
if ! command -v flock >/dev/null 2>&1; then
  echo "pack-linux.sh: flock is required to coordinate Lean compilation" >&2
  exit 2
fi
export TC ROOT BUILD PKG CC_BIN
export -f build_init_bin
flock "$LOCK_DIR/pure-compile.lock" \
  flock "$LOCK_DIR/lean-build.lock" \
  bash -euo pipefail -c 'build_init_bin'

for LIB in libz.so.1 libgcc_s.so.1; do
  SOURCE=$(ldd "$PKG/bin/lakeport" | awk -v lib="$LIB" '$1==lib {print $3}')
  if [[ -n "$SOURCE" && -f "$SOURCE" ]]; then
    cp -L "$SOURCE" "$PKG/lib/$LIB"
  fi
done
patchelf --set-rpath '$ORIGIN/../lib' "$PKG/bin/lakeport"
patchelf --set-rpath '$ORIGIN/../lib' "$PKG/bin/lakeport-init"

# Emit SHA-256 checksums.json verified by lakeport/lib/resolve.cjs before execution
python3 - "$PKG" <<'PY'
import hashlib, json, pathlib, sys
pkg = pathlib.Path(sys.argv[1])
files = {}
for sub in ("bin", "lib"):
    d = pkg / sub
    if d.is_dir():
        for p in sorted(d.iterdir()):
            if p.is_file():
                rel = f"{sub}/{p.name}"
                files[rel] = hashlib.sha256(p.read_bytes()).hexdigest()
manifest = {
    "schema": "lakeport.cli-checksums/1",
    "target": "linux-x64",
    "status": "built",
    "files": files,
}
(pkg / "checksums.json").write_text(json.dumps(manifest, indent=2) + "\n")
PY

for SUB in cli-linux-x64 lakeport create-lakeport; do
  (cd "$ROOT/packages/lakeport-npm/$SUB" && npm pack --pack-destination "$DEST")
done
