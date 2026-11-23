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
RUNTIME_ONLY=0
SDK_SOURCE_DIR="${LAKEPORT_RUNTIME_SDK_SOURCE_DIR:-$ROOT}"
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
  --runtime-only            Package only the prebuilt runtime tarball + SHA256SUMS.txt + release-manifest.json
  --sdk-source-dir <dir>    Git checkout used for git ls-files SDK/host/web-runtime snapshot (default: repo root)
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
    --runtime-only) RUNTIME_ONLY=1; WITH_RUNTIME=1; shift ;;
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
if [[ "$RUNTIME_ONLY" != "1" ]]; then
  if [[ -z "$TC" || ! -e "$TC/bin/lean" && ! -e "$TC/bin/lean.exe" ]]; then
    echo "package-cli.sh: Lean toolchain not found (set LAKEPORT_LEAN_TC or install lean)" >&2
    exit 1
  fi
fi

EXE_EXT=""
[[ "$TARGET" == win32-* ]] && EXE_EXT=".exe"
CC_BIN="${CC:-cc}"

ARCHIVE_VER=""
ARCHIVE_LATEST=""
if [[ "$RUNTIME_ONLY" != "1" ]]; then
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
else
  echo "[1-4/5] Skipping CLI binary archive (--runtime-only)..."
fi

RUNTIME_ARCHIVE=""
RUNTIME_CONTRACT="$ROOT/packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json"
if [[ "$WITH_RUNTIME" == "1" ]]; then
  echo "[4b/5] Packaging prebuilt Lakeport runtime tarball (shared contract v2)..."
  RT_STAGE="$WORK/runtime-stage"
  rm -rf "$RT_STAGE"
  mkdir -p "$RT_STAGE"
  python3 - "$CONFIG" "$RT_STAGE" "$VERSION" "$TARGET" "$RUNTIME_CONTRACT" "$SDK_SOURCE_DIR" <<'PY'
import hashlib, json, os, pathlib, re, shutil, subprocess, sys

cfg_path = pathlib.Path(sys.argv[1])
rt_stage = pathlib.Path(sys.argv[2]).resolve()
version = sys.argv[3]
target = sys.argv[4]
contract_path = pathlib.Path(sys.argv[5])
sdk_source_dir = pathlib.Path(sys.argv[6]).resolve()

if not contract_path.is_file():
    raise SystemExit(f"runtime-bundle contract not found: {contract_path}")
contract = json.loads(contract_path.read_text(encoding="utf-8"))

if target not in contract["supported_targets"]:
    raise SystemExit(f"target '{target}' not in contract supported_targets")
if version == "latest" or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._+-]{0,127}", version) or ".." in version:
    raise SystemExit(f"invalid concrete release version '{version}'")

if not cfg_path.is_file():
    raise SystemExit(f"toolchain config not found: {cfg_path}")
cfg = json.loads(cfg_path.read_text(encoding="utf-8"))

for req_key in ("closureArchive", "closureReleaseDir", "stdArchive", "webrtDir", "oleanBaseSource", "emCacheSource"):
    if not cfg.get(req_key):
        raise SystemExit(f"toolchain config missing required key '{req_key}': {cfg_path}")

manifest_files = {}

def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()

def copy_regular_tracked(src: pathlib.Path, rel_dst: str) -> str:
    if src.is_symlink():
        raise SystemExit(f"refusing symlink in runtime bundle source: {src}")
    if not src.is_file():
        raise SystemExit(f"missing regular runtime artifact: {src}")
    if rel_dst in manifest_files:
        raise SystemExit(f"duplicate staged runtime bundle path: {rel_dst}")
    dst = rt_stage / rel_dst
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dst)
    os.chmod(dst, 0o644)
    digest = sha256_file(dst)
    manifest_files[rel_dst] = digest
    return digest

def write_bytes_tracked(data: bytes, rel_dst: str) -> str:
    if rel_dst in manifest_files:
        raise SystemExit(f"duplicate staged runtime bundle path: {rel_dst}")
    dst = rt_stage / rel_dst
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_bytes(data)
    os.chmod(dst, 0o644)
    digest = hashlib.sha256(data).hexdigest()
    manifest_files[rel_dst] = digest
    return digest

# 1. Core archives & closure historical receipt + closure/lib
closure_archive_src = pathlib.Path(cfg["closureArchive"])
closure_release_dir = pathlib.Path(cfg["closureReleaseDir"])
olean_base_src = pathlib.Path(cfg["oleanBaseSource"])
std_archive_src = pathlib.Path(cfg["stdArchive"])
webrt_dir = pathlib.Path(cfg["webrtDir"])
em_cache_src = pathlib.Path(cfg["emCacheSource"])

if olean_base_src.resolve() != (closure_release_dir / "lib").resolve():
    raise SystemExit(
        f"oleanBaseSource ({olean_base_src}) must resolve to closureReleaseDir/lib ({closure_release_dir / 'lib'})"
    )

closure_arch_sha = copy_regular_tracked(closure_archive_src, "closure/archives/libComponentEntry2Closure.a")
copy_regular_tracked(std_archive_src, "archives/libStd.a")

hist_receipt_src = closure_release_dir / "receipt.json"
hist_receipt_sha = copy_regular_tracked(hist_receipt_src, "closure/historical-receipt.json")
hist_receipt = json.loads(hist_receipt_src.read_text(encoding="utf-8"))
if hist_receipt.get("schema") != "lakeport.current-runtime-closure/1":
    raise SystemExit(f"unexpected historical closure receipt schema: {hist_receipt.get('schema')}")

closure_lib_files = {}
for root_dir, dirnames, filenames in os.walk(olean_base_src, followlinks=False):
    dirnames.sort()
    filenames.sort()
    root_p = pathlib.Path(root_dir)
    for dname in dirnames:
        dp = root_p / dname
        if dp.is_symlink():
            raise SystemExit(f"refusing symlink directory in closure/lib: {dp}")
    for fname in filenames:
        fp = root_p / fname
        rel = fp.relative_to(olean_base_src).as_posix()
        rel_dst = f"closure/lib/{rel}"
        closure_lib_files[rel] = copy_regular_tracked(fp, rel_dst)

# 2. Webrt archives, cflags, and headers
for rel in ("build/init/libInit.a", "build/init/cflags.txt", "build/leanrt/libleanrt.a", "build/libuv/libuv.a"):
    copy_regular_tracked(webrt_dir / rel, f"webrt/{rel}")

webrt_inc = webrt_dir / "build/include"
if not webrt_inc.is_dir():
    raise SystemExit(f"missing webrt headers directory: {webrt_inc}")
for root_dir, dirnames, filenames in os.walk(webrt_inc, followlinks=False):
    dirnames.sort()
    filenames.sort()
    root_p = pathlib.Path(root_dir)
    for dname in dirnames:
        if (root_p / dname).is_symlink():
            raise SystemExit(f"refusing symlink in webrt headers: {root_p / dname}")
    for fname in filenames:
        fp = root_p / fname
        rel = fp.relative_to(webrt_dir).as_posix()
        copy_regular_tracked(fp, f"webrt/{rel}")

# 3. Prebuilt Emscripten sysroot cache (skip transient *.lock files)
if not em_cache_src.is_dir():
    raise SystemExit(f"missing em-cache directory: {em_cache_src}")
for root_dir, dirnames, filenames in os.walk(em_cache_src, followlinks=False):
    dirnames.sort()
    filenames.sort()
    root_p = pathlib.Path(root_dir)
    for dname in dirnames:
        if (root_p / dname).is_symlink():
            raise SystemExit(f"refusing symlink in em-cache: {root_p / dname}")
    for fname in filenames:
        if fname.endswith(".lock"):
            continue
        fp = root_p / fname
        rel = fp.relative_to(em_cache_src).as_posix()
        copy_regular_tracked(fp, f"em-cache/{rel}")

# 4. Explicit git ls-files SDK, host, web-runtime, and template snapshot (zero untracked/binary leakage)
git_commit = subprocess.check_output(
    ["git", "-C", str(sdk_source_dir), "rev-parse", "HEAD"], text=True
).strip()

tracked_paths = []
for rel_dir in contract["sdk_tracked_dirs"]:
    raw = subprocess.check_output(
        ["git", "-C", str(sdk_source_dir), "ls-files", "-z", "--", rel_dir]
    )
    items = [x.decode("utf-8") for x in raw.split(b"\x00") if x]
    if not items:
        raise SystemExit(f"git ls-files returned no tracked files for '{rel_dir}' in {sdk_source_dir}")
    tracked_paths.extend(items)

for rel_file in contract["sdk_tracked_files"]:
    raw = subprocess.check_output(
        ["git", "-C", str(sdk_source_dir), "ls-files", "-z", "--", rel_file]
    )
    items = [x.decode("utf-8") for x in raw.split(b"\x00") if x]
    if items != [rel_file]:
        raise SystemExit(f"git ls-files missing required tracked file '{rel_file}' in {sdk_source_dir}")
    tracked_paths.extend(items)

for rel in sorted(set(tracked_paths)):
    src_p = sdk_source_dir / rel
    if src_p.is_symlink():
        raise SystemExit(f"refusing git-tracked symlink in SDK snapshot: {src_p}")
    if not src_p.is_file():
        raise SystemExit(f"missing git-tracked SDK file: {src_p}")
    copy_regular_tracked(src_p, f"sdk/{rel}")

marker_payload = json.dumps({
    "schema": "lakeport.managed-sdk-marker/1",
    "bundle_schema": contract["bundle_schema"],
    "contract_schema": contract["contract_schema"],
    "version": version,
    "target": target,
    "sdk_git_commit": git_commit,
}, indent=2).encode("utf-8") + b"\n"
write_bytes_tracked(marker_payload, "sdk/packages/lakeport-cli/src/.lakeport-sdk-marker")

# 5. Verify closure historical receipt coherence & emit closure/relocation-manifest.json
archives_map = hist_receipt.get("archives") or {}
hist_arch_key = None
for k, v in archives_map.items():
    if k.endswith("/archives/libComponentEntry2Closure.a"):
        hist_arch_key = k
        if str(v).lower() != closure_arch_sha:
            raise SystemExit(f"closure archive SHA mismatch: receipt={v}, staged={closure_arch_sha}")
        break
if not hist_arch_key:
    raise SystemExit("historical closure receipt does not bind libComponentEntry2Closure.a")

hist_prefix = hist_arch_key[:-len("/archives/libComponentEntry2Closure.a")]
hist_lib_pfx = hist_prefix + "/lib/"

roots = set(hist_receipt.get("roots") or [])
for req_root in contract["required_closure_roots"]:
    if req_root not in roots:
        raise SystemExit(f"historical closure receipt missing required root '{req_root}'")

req_sdk_pkgs = set(contract["required_sdk_packages"])
expected_lib_rels = set()
matched_sdk_modules = 0

for row in hist_receipt.get("modules") or []:
    mod_name = row["module"]
    rec_src = row["source"]
    rec_sha = str(row["source_sha256"]).lower()
    if "/packages/" in rec_src:
        pkg_rel = "packages/" + rec_src.split("/packages/")[-1]
        parts = pkg_rel.split("/")
        if len(parts) >= 3 and parts[1] in req_sdk_pkgs:
            sdk_key = "sdk/" + pkg_rel
            if sdk_key not in manifest_files:
                raise SystemExit(
                    f"SDK snapshot ({sdk_source_dir}) missing '{sdk_key}' required by closure module '{mod_name}'"
                )
            if manifest_files[sdk_key] != rec_sha:
                raise SystemExit(
                    f"SDK source SHA drift for '{sdk_key}' ({mod_name}): snapshot={manifest_files[sdk_key]} vs closure={rec_sha}"
                )
            matched_sdk_modules += 1
    own_olean = mod_name.replace(".", "/") + ".olean"
    saw_own = False
    for ak, av in (row.get("artifacts") or {}).items():
        if ak.startswith(hist_lib_pfx):
            lib_rel = ak[len(hist_lib_pfx):]
            if lib_rel not in closure_lib_files:
                raise SystemExit(f"closure/lib missing '{lib_rel}' declared by module '{mod_name}'")
            if closure_lib_files[lib_rel] != str(av).lower():
                raise SystemExit(f"closure/lib SHA mismatch for '{lib_rel}'")
            expected_lib_rels.add(lib_rel)
            if lib_rel == own_olean:
                saw_own = True
    if not saw_own:
        raise SystemExit(f"closure module '{mod_name}' missing its own .olean '{own_olean}' in historical receipt")

stray_libs = set(closure_lib_files.keys()) - expected_lib_rels
if stray_libs:
    raise SystemExit(f"closure/lib contains unattested stray files: {sorted(stray_libs)[:5]}")
if matched_sdk_modules == 0:
    raise SystemExit("closure receipt did not match any bundled SDK modules")

reloc_manifest = {
    "schema": "lakeport.closure-relocation/1",
    "historical_receipt_rel": "closure/historical-receipt.json",
    "historical_receipt_sha256": hist_receipt_sha,
    "historical_closure_prefix": hist_prefix,
    "closure_archive_rel": "closure/archives/libComponentEntry2Closure.a",
    "closure_archive_sha256": closure_arch_sha,
    "lib_dir_rel": "closure/lib",
    "sdk_root_rel": "sdk",
    "sdk_git_commit": git_commit,
    "module_count": len(hist_receipt["modules"]),
    "lib_file_count": len(closure_lib_files),
    "verified_sdk_module_count": matched_sdk_modules,
}
write_bytes_tracked(
    json.dumps(reloc_manifest, indent=2).encode("utf-8") + b"\n",
    "closure/relocation-manifest.json",
)

# 6. Validate shared contract invariants BEFORE emitting manifest.json
for req_file in contract["required_files"]:
    if req_file == "manifest.json":
        continue
    if req_file not in manifest_files:
        raise SystemExit(f"contract violation: missing required file '{req_file}'")

for req_arch in contract["required_archive_files"]:
    ap = rt_stage / req_arch
    with ap.open("rb") as f:
        hdr = f.read(9)
    if len(hdr) < 9 or hdr[:8] != b"!<arch>\n":
        raise SystemExit(f"contract violation: '{req_arch}' is not a valid ar archive")

for pin_rel, pin_sha in contract["required_webrt_pins"].items():
    got = manifest_files.get(pin_rel)
    if got != pin_sha.lower():
        raise SystemExit(f"contract violation: webrt pin mismatch for '{pin_rel}': got {got}, expected {pin_sha}")

for req_pfx in contract["required_non_empty_prefixes"]:
    if not any(k.startswith(req_pfx) for k in manifest_files):
        raise SystemExit(f"contract violation: no files under required prefix '{req_pfx}'")

manifest = {
    "schema": contract["bundle_schema"],
    "contract_schema": contract["contract_schema"],
    "version": version,
    "target": target,
    "sdk_git_commit": git_commit,
    "pins": contract["pins"],
    "capabilities": contract["capabilities"],
    "files": dict(sorted(manifest_files.items())),
}
(rt_stage / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
os.chmod(rt_stage / "manifest.json", 0o644)
print(
    f"Staged {contract['bundle_schema']} bundle: {len(manifest_files)} files, "
    f"{len(hist_receipt['modules'])} closure modules, {len(closure_lib_files)} closure/lib artifacts, "
    f"{matched_sdk_modules} verified SDK closure modules (commit {git_commit[:12]})"
)
PY
  RUNTIME_ARCHIVE="lakeport-runtime-${VERSION}-${TARGET}.tar.gz"
  if tar --version 2>/dev/null | grep -qi gnu; then
    tar --sort=name --mtime='UTC 2026-01-01' --owner=0 --group=0 --numeric-owner \
      -C "$RT_STAGE" -czf "$OUT_DIR/$RUNTIME_ARCHIVE" .
  else
    tar -C "$RT_STAGE" -czf "$OUT_DIR/$RUNTIME_ARCHIVE" .
  fi
fi

if [[ "$NPM_PACK" == "1" && "$RUNTIME_ONLY" != "1" ]]; then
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
python3 - "$OUT_DIR" "$VERSION" "$TARGET" "$ARCHIVE_VER" "$ARCHIVE_LATEST" "$RUNTIME_ARCHIVE" "$RUNTIME_CONTRACT" <<'PY'
import hashlib, json, pathlib, sys

out_dir = pathlib.Path(sys.argv[1])
version, target, archive_ver, archive_latest, rt_archive, contract_path = sys.argv[2:8]
contract = json.loads(pathlib.Path(contract_path).read_text(encoding="utf-8"))

artifacts = []
if archive_ver:
    artifacts.append(archive_ver)
if archive_latest:
    artifacts.append(archive_latest)
if rt_archive:
    artifacts.append(rt_archive)

lines = []
entries = {}
for name in artifacts:
    p = out_dir / name
    h = hashlib.sha256()
    with p.open("rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    sha = h.hexdigest()
    lines.append(f"{sha}  {name}")
    entries[name] = {"sha256": sha, "bytes": p.stat().st_size}

(out_dir / "SHA256SUMS.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
manifest = {
    "schema": "lakeport.release-manifest/1",
    "version": version,
    "target": target,
    "pins": contract["pins"],
    "artifacts": entries,
}
if rt_archive:
    manifest["runtime_bundle_schema"] = contract["bundle_schema"]
    manifest["runtime_bundle_contract_schema"] = contract["contract_schema"]
(out_dir / "release-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
PY

rm -rf "$WORK"
echo "Done. Artifacts written to $OUT_DIR:"
cat "$OUT_DIR/SHA256SUMS.txt"
