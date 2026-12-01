#!/usr/bin/env bash
# Stage 10-toolchains: extract verified pinned toolchains (lean, emsdk, ndk, android-sdk, tailwind)
# into $STAGE_OUT. Selectively trims unused NDK binaries/ABIs on Linux to keep disk usage compact.
set -euo pipefail

STAGE_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/release/hermetic/lib.sh
source "$STAGE_SCRIPT_DIR/../lib.sh"

if [[ -z "${WORK:-}" || -z "${TARGET:-}" ]]; then
  echo "10-toolchains.sh: WORK and TARGET must be set" >&2
  exit 2
fi
hermetic_init "$WORK" "$TARGET"

rc=0
stage_begin 10-toolchains || rc=$?
if [[ "$rc" -eq 10 ]]; then exit 0; fi
if [[ "$rc" -ne 0 ]]; then exit "$rc"; fi

trap 'stage_end failed "10-toolchains aborted unexpectedly"' ERR

FETCH_OUT="$(stage_out_of 00-fetch)"
LEAN_ARC="$(fetch_input lean-toolchain "$TARGET")"
EMSDK_ARC="$(fetch_input emsdk "$TARGET")"
NDK_ARC="$(fetch_input android-ndk "$TARGET")"
BT_ARC="$(fetch_input android-sdk-packages.build-tools-archive "$TARGET")"
PLAT_ARC="$(fetch_input android-sdk-packages.platform-archive)"
TW_BIN="$(fetch_input tailwind "$TARGET")"

stage_input \
  "$WORK/stages/00-fetch/receipt.json" \
  "$LEAN_ARC" \
  "$EMSDK_ARC" \
  "$NDK_ARC" \
  "$BT_ARC" \
  "$PLAT_ARC" \
  "$TW_BIN"

mkdir -p "$STAGE_OUT/lean" "$STAGE_OUT/emsdk" "$STAGE_OUT/ndk" \
         "$STAGE_OUT/android-sdk/build-tools/35.0.0" \
         "$STAGE_OUT/android-sdk/platforms/android-35" \
         "$STAGE_OUT/tailwind"

# 1. Extract Lean 4.35.0 toolchain (skip IDE-only .ilean files and unused compiler sources)
LEAN_STRIP="$(lock_get "inputs.lean-toolchain.hosts.$TARGET.strip")"
case "$TARGET" in
  win32-*)
    run_clean /usr/bin/unzip -q "$LEAN_ARC" -d "$STAGE_DIR/tmp/lean-unpack" \
      -x '*.ilean' '*/src/lean/Lean/*' '*/src/lean/lake/*'
    mv "$STAGE_DIR/tmp/lean-unpack"/*/* "$STAGE_OUT/lean/"
    ;;
  *)
    if [[ "${HERMETIC_TAR_IS_GNU:-0}" == "1" ]] && [[ -x /usr/bin/zstd ]]; then
      run_clean /usr/bin/tar --zstd -xf "$LEAN_ARC" -C "$STAGE_OUT/lean" --strip-components="$LEAN_STRIP" \
        --exclude='*.ilean' --exclude='*/src/lean/Lean' --exclude='*/src/lean/lake'
    else
      if [[ -z "${HERMETIC_ZSTD:-}" || ! -x "$HERMETIC_ZSTD" ]]; then
        echo "10-toolchains: host zstd binary not found (install user-local zstd under ~/.cache/lakeport/host-prereqs/bin/zstd)" >&2
        exit 1
      fi
      run_clean /bin/bash -euo pipefail -c \
        '"$1" -dc "$2" | /usr/bin/tar -xf - -C "$3" --strip-components="$4" --exclude="*.ilean" --exclude="*/src/lean/Lean" --exclude="*/src/lean/lake"' \
        _ "$HERMETIC_ZSTD" "$LEAN_ARC" "$STAGE_OUT/lean" "$LEAN_STRIP"
    fi
    ;;
esac
run_clean "$STAGE_OUT/lean/bin/lean${HERMETIC_EXE_EXT}" --version

# 2. Extract emsdk 3.1.44 wasm-binaries (skip prebuilt cache/tests/docs and unused binaryen tools)
case "$TARGET" in
  win32-*)
    run_clean /usr/bin/unzip -q "$EMSDK_ARC" -d "$STAGE_OUT/emsdk" \
      -x 'install/emscripten/test/*' 'install/emscripten/site/*' \
         'install/emscripten/cache/*' 'install/emscripten/docs/*' 'install/emscripten/media/*' \
         'install/bin/llvm-dwp.exe' 'install/bin/wasm-fuzz-*.exe' \
         'install/bin/wasm-shell.exe' 'install/bin/wasm-reduce.exe' \
         'install/bin/wasm-merge.exe' 'install/bin/wasm-split.exe' \
         'install/bin/wasm-ctor-eval.exe' 'install/bin/wasm2js.exe'
    ;;
  *)
    run_clean /usr/bin/tar -xjf "$EMSDK_ARC" -C "$STAGE_OUT/emsdk" \
      --exclude='install/emscripten/test' --exclude='install/emscripten/site' \
      --exclude='install/emscripten/cache' --exclude='install/emscripten/docs' \
      --exclude='install/emscripten/media' \
      --exclude='install/bin/llvm-dwp' \
      --exclude='install/bin/wasm-fuzz-*' \
      --exclude='install/bin/wasm-shell' \
      --exclude='install/bin/wasm-reduce' \
      --exclude='install/bin/wasm-merge' \
      --exclude='install/bin/wasm-split' \
      --exclude='install/bin/wasm-ctor-eval' \
      --exclude='install/bin/wasm2js'
    ;;
esac
mv "$STAGE_OUT/emsdk/install" "$STAGE_OUT/emsdk/upstream"

# Verify emsdk clang sha256 against lock
WANT_EM_CLANG="$(lock_get "inputs.emsdk.hosts.$TARGET.clang_sha256")"
run_clean "$HERMETIC_PYTHON" -I - "$STAGE_OUT/emsdk/upstream/bin/clang${HERMETIC_EXE_EXT}" "$WANT_EM_CLANG" <<'PY'
import hashlib, pathlib, sys
p = pathlib.Path(sys.argv[1]).resolve()
want = sys.argv[2]
got = hashlib.sha256(p.read_bytes()).hexdigest()
if got != want:
    raise SystemExit(f"10-toolchains: emsdk clang sha256 mismatch: got {got}, want {want}")
print(f"10-toolchains: verified emsdk clang sha256={got}", flush=True)
PY

NODE_BIN="${HERMETIC_NODE:-}"
if [[ -z "$NODE_BIN" || ! -x "$NODE_BIN" ]]; then
  echo "10-toolchains: host node binary not found in /usr/bin, /usr/local/bin, /opt/homebrew/bin, ~/.cache/lakeport/host-prereqs/bin, or ~/.local/bin" >&2
  exit 1
fi

EM_LLVM_ROOT="$(_hermetic_to_native_path "$STAGE_OUT/emsdk/upstream/bin")"
EM_BINARYEN_ROOT="$(_hermetic_to_native_path "$STAGE_OUT/emsdk/upstream")"
EM_EMSCRIPTEN_ROOT="$(_hermetic_to_native_path "$STAGE_OUT/emsdk/upstream/emscripten")"
EM_NODE_JS="$(_hermetic_to_native_path "$NODE_BIN")"
cat > "$STAGE_OUT/emsdk/.emscripten" <<EOF
LLVM_ROOT = '$EM_LLVM_ROOT'
BINARYEN_ROOT = '$EM_BINARYEN_ROOT'
EMSCRIPTEN_ROOT = '$EM_EMSCRIPTEN_ROOT'
NODE_JS = '$EM_NODE_JS'
EOF

# 3. Extract Android NDK r28c selectively (keep build/cmake, meta, source.properties,
#    and only the arm64-v8a/x86_64 LLVM toolchain files needed by later stages).
PREBUILT="$(lock_get "inputs.android-ndk.hosts.$TARGET.prebuilt")"
run_clean "$HERMETIC_PYTHON" -I - "$NDK_ARC" "$STAGE_OUT/ndk" "$PREBUILT" <<'PY'
import os, pathlib, sys, zipfile

zip_path = pathlib.Path(sys.argv[1])
out_dir = pathlib.Path(sys.argv[2])
prebuilt = sys.argv[3]

# Tools in bin/ that we need (plus clang-19, lld, llvm-objcopy, llvm-readobj, llvm-ar, etc.)
SKIP_BIN_NAMES = {
    "clang-check", "clang-scan-deps", "clang-tidy", "clangd", "clang-format",
    "clang-refactor", "clang-query", "clang-change-namespace", "clang-doc",
    "clang-extdef-mapping", "clang-include-fixer", "clang-move", "clang-offload-bundler",
    "clang-offload-packager", "clang-pseudo", "clang-reorder-fields", "clang-repl",
    "llvm-bolt", "llvm-bolt-heatmap", "merge-fdata", "perf2bolt",
    "dsymutil", "llvm-dwp", "llvm-cfi-verify", "sancov", "llvm-ml", "llvm-lipo",
    "llvm-dwarfdump", "llvm-objdump", "llvm-cov", "llvm-profdata", "llvm-profgen",
    "llvm-symbolizer", "llvm-cxxfilt", "llvm-strings", "llvm-size", "llvm-rc",
    "llvm-mt", "llvm-lib", "llvm-dlltool", "llvm-windres", "llvm-as", "llvm-dis",
    "llvm-link", "llvm-lto", "llvm-lto2", "llvm-mca", "llvm-modextract", "llvm-opt-report",
    "llvm-pdbutil", "llvm-rtdyld", "llvm-split", "llvm-stress", "llvm-undname", "llvm-xray",
    "lldb", "lldb-argdumper", "lldb-server", "lldb-vscode", "lldb-dap",
    "bisect_driver.py", "git-clang-format", "scan-build", "scan-view", "yasm",
}

SKIP_LIB_TOP = {
    "libclang-cpp.so", "libclang-cpp.so.19", "libclang.so", "libclang.so.19",
    "liblldb.so", "liblldb.so.19", "liblldb.so.19.0.0git",
    "LLVMPolly.so", "x86_64-w64-windows-gnu", "i386-unknown-linux-gnu",
    "aarch64-unknown-linux-musl", "x86_64-unknown-linux-musl",
    "arm-unknown-linux-musleabihf", "i686-unknown-linux-musl",
    "python3", "cmake", "pkgconfig",
}

SKIP_SYSROOT_ARCHS = {"arm-linux-androideabi", "i686-linux-android", "riscv64-linux-android"}
SKIP_CLANG_RT_ARCHS = {"arm", "i386", "riscv64"}
SKIP_SANITIZER_SUBSTR = (".asan", ".hwasan", ".tsan", ".ubsan", ".scudo", ".xray", ".orc", ".fuzzer", ".lsan", ".msan", ".dfsan", ".memprof", ".profile", ".stats", ".cfi")

llvm_pfx = f"toolchains/llvm/prebuilt/{prebuilt}/"

def want_entry(rel: str) -> bool:
    if rel in ("source.properties", "NOTICE", "NOTICE.toolchain"):
        return True
    if rel.startswith("meta/") or rel.startswith("build/cmake/"):
        return True
    if not rel.startswith(llvm_pfx):
        return False
    sub = rel[len(llvm_pfx):]
    if sub in ("AndroidVersion.txt", "BUILD_INFO", "NOTICE"):
        return True
    if sub.startswith("bin/"):
        name = sub[4:]
        if "/" in name:
            return False
        stem = name[:-4] if name.endswith(".exe") else name
        if name in SKIP_BIN_NAMES or stem in SKIP_BIN_NAMES:
            return False
        if name.startswith(("armv7a-", "i686-", "riscv64-")):
            return False
        # Keep only API 24 wrappers + core tools (skip other API levels' duplicate wrappers)
        if "-linux-android" in name and not ("android24-" in name or name.endswith("-android-ld") or name.endswith("-android-ld.exe")):
            return False
        return True
    if sub.startswith("lib/"):
        parts = sub.split("/")
        if len(parts) >= 2 and parts[1] in SKIP_LIB_TOP:
            return False
        if len(parts) >= 2 and parts[1].startswith(("libclang", "liblldb")):
            return False
        if len(parts) >= 5 and parts[1] == "clang" and parts[3] == "lib" and parts[4] == "linux":
            if len(parts) >= 6 and parts[5] in SKIP_CLANG_RT_ARCHS:
                return False
            fname = parts[-1]
            if any(x in fname for x in ("-arm-", "-i386-", "-i686-", "-riscv64-")):
                return False
            if any(s in fname for s in SKIP_SANITIZER_SUBSTR):
                return False
        return True
    if sub.startswith("sysroot/"):
        parts = sub.split("/")
        # sysroot/usr/lib/<arch>/...
        if len(parts) >= 4 and parts[1] == "usr" and parts[2] == "lib" and parts[3] in SKIP_SYSROOT_ARCHS:
            return False
        if len(parts) >= 4 and parts[1] == "usr" and parts[2] == "include" and parts[3] in SKIP_SYSROOT_ARCHS:
            return False
        return True
    if sub.startswith("include/"):
        return True
    return False

extracted = 0
total_bytes = 0
with zipfile.ZipFile(zip_path) as zf:
    for info in zf.infolist():
        name = info.filename
        if "/" not in name:
            continue
        rel = name.split("/", 1)[1]
        if not rel or rel.endswith("/"):
            continue
        if not want_entry(rel):
            continue
        dst = out_dir / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        mode = (info.external_attr >> 16) & 0o177777
        ftype = mode & 0o170000
        if ftype == 0o120000:
            target = zf.read(info).decode("utf-8")
            if dst.exists() or dst.is_symlink():
                dst.unlink()
            os.symlink(target, dst)
        else:
            with zf.open(info, "r") as src_f, dst.open("wb") as dst_f:
                while True:
                    chunk = src_f.read(1 << 20)
                    if not chunk:
                        break
                    dst_f.write(chunk)
            perms = mode & 0o777
            os.chmod(dst, perms if perms else 0o644)
            total_bytes += info.file_size
        extracted += 1

print(f"10-toolchains: selectively extracted {extracted} NDK entries ({total_bytes / 1e6:.1f} MB)", flush=True)
PY

# Verify NDK source.properties and all 9 pinned tool hashes against lock
run_clean "$HERMETIC_PYTHON" -I - "$HERMETIC_LOCK_FILE" "$STAGE_OUT/ndk" "$TARGET" "$PREBUILT" <<'PY'
import hashlib, json, pathlib, sys

lock = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
ndk_dir = pathlib.Path(sys.argv[2])
target = sys.argv[3]
prebuilt = sys.argv[4]

ndk_cfg = lock["inputs"]["android-ndk"]
def sha(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.resolve().open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

want_sp = ndk_cfg["source_properties_sha256"]
got_sp = sha(ndk_dir / "source.properties")
if got_sp != want_sp:
    raise SystemExit(f"10-toolchains: NDK source.properties sha256 mismatch: got {got_sp}, want {want_sp}")

tools_bin = ndk_dir / "toolchains/llvm/prebuilt" / prebuilt / "bin"
for tool_name, want_sha in ndk_cfg["hosts"][target]["tools"].items():
    if want_sha == "unmeasured":
        raise SystemExit(f"10-toolchains: refusing unmeasured NDK tool hash for {tool_name}")
    if target.startswith("win32-"):
        cands = [tools_bin / f"{tool_name}.exe", tools_bin / f"{tool_name}.cmd", tools_bin / tool_name]
        tp = next((c for c in cands if c.exists()), cands[0])
    else:
        tp = tools_bin / tool_name
    if not tp.exists():
        raise SystemExit(f"10-toolchains: missing extracted NDK tool {tp}")
    got_sha = sha(tp)
    if got_sha != want_sha:
        raise SystemExit(f"10-toolchains: NDK tool {tool_name} ({tp.name}) sha256 mismatch: got {got_sha}, want {want_sha}")

print(f"10-toolchains: verified NDK source.properties + {len(ndk_cfg['hosts'][target]['tools'])} tool hashes", flush=True)
PY

# 4. Extract Android SDK build-tools 35.0.0 and platform android-35
run_clean "$HERMETIC_PYTHON" -I - "$BT_ARC" "$STAGE_OUT/android-sdk/build-tools/35.0.0" <<'PY'
import os, pathlib, sys, zipfile
zp, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
with zipfile.ZipFile(zp) as zf:
    for info in zf.infolist():
        if "/" not in info.filename:
            continue
        rel = info.filename.split("/", 1)[1]
        if not rel or rel.endswith("/"):
            continue
        dst = out / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        mode = (info.external_attr >> 16) & 0o177777
        if (mode & 0o170000) == 0o120000:
            if dst.exists() or dst.is_symlink():
                dst.unlink()
            os.symlink(zf.read(info).decode("utf-8"), dst)
        else:
            with zf.open(info, "r") as s, dst.open("wb") as d:
                d.write(s.read())
            perms = mode & 0o777
            os.chmod(dst, perms if perms else 0o644)
PY

run_clean "$HERMETIC_PYTHON" -I - "$PLAT_ARC" "$STAGE_OUT/android-sdk/platforms/android-35" <<'PY'
import os, pathlib, sys, zipfile
zp, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
# Extract only files needed for APK compilation/packaging (skip 10k+ javadoc/skin/templates if unneeded? Keep android.jar, data/, framework.aidl, build.prop, source.properties, sdk.properties, core-for-system-modules.jar, uiautomator.jar)
KEEP_TOP = {
    "android.jar", "build.prop", "core-for-system-modules.jar",
    "framework.aidl", "package.xml", "sdk.properties", "source.properties",
    "uiautomator.jar", "optional", "data",
}
with zipfile.ZipFile(zp) as zf:
    for info in zf.infolist():
        if "/" not in info.filename:
            continue
        rel = info.filename.split("/", 1)[1]
        if not rel or rel.endswith("/"):
            continue
        top = rel.split("/", 1)[0]
        if top not in KEEP_TOP:
            continue
        dst = out / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        with zf.open(info, "r") as s, dst.open("wb") as d:
            d.write(s.read())
        os.chmod(dst, 0o644)
PY

case "$TARGET" in
  win32-*)
    test -x "$STAGE_OUT/android-sdk/build-tools/35.0.0/aapt2.exe"
    test -f "$STAGE_OUT/android-sdk/build-tools/35.0.0/d8.bat"
    test -x "$STAGE_OUT/android-sdk/build-tools/35.0.0/zipalign.exe"
    test -f "$STAGE_OUT/android-sdk/build-tools/35.0.0/apksigner.bat"
    ;;
  *)
    test -x "$STAGE_OUT/android-sdk/build-tools/35.0.0/aapt2"
    test -x "$STAGE_OUT/android-sdk/build-tools/35.0.0/d8"
    test -x "$STAGE_OUT/android-sdk/build-tools/35.0.0/zipalign"
    test -x "$STAGE_OUT/android-sdk/build-tools/35.0.0/apksigner"
    ;;
esac
test -f "$STAGE_OUT/android-sdk/platforms/android-35/android.jar"
test -f "$STAGE_OUT/android-sdk/platforms/android-35/data/api-versions.xml"

# 5. Stage Tailwind standalone binary
TW_NAME="tailwindcss"
[[ "$TARGET" == win32-* ]] && TW_NAME="tailwindcss.exe"
cp "$TW_BIN" "$STAGE_OUT/tailwind/$TW_NAME"
chmod +x "$STAGE_OUT/tailwind/$TW_NAME"

rm -rf "$STAGE_DIR/tmp"
trap - ERR
stage_end passed
