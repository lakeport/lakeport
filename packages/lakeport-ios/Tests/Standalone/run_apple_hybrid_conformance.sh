#!/usr/bin/env bash
# Durable, reproducible macOS/iOS Apple hybrid conformance & regression runner.
#
# Modes:
#   1. --unit-only:
#      Builds fresh LakeportIOS SwiftPM target (-j 2, strict concurrency, -Werror)
#      and runs AppleHybridUnitRegressionMain.swift (no Lean artifacts required).
#   2. AppKit conformance (default when --app-c / --root-c / --fw-archive / --lean-runtime / --lpcss supplied):
#      Hash-verifies reused generated Lean C + framework archive, compiles fresh
#      LakeportIOS + App.c + LakeportAppRoot.c + AppleAppKitHybridConformanceMain.swift,
#      runs post-link symbol-absence gate, executes AppKit conformance suite, and writes
#      a machine-readable receipt.json recording fresh vs reused SHA-256 bindings.
#   3. --ios-app (optional, requires --ios-fw-archive and --ios-lean-runtime):
#      Also compiles & ad-hoc codesigns AppleHybridConformance.app for x86_64-apple-ios17.0-simulator
#      from the exact same fresh Swift/C sources and runs the post-link symbol-absence gate.
set -euo pipefail
ulimit -c 0

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PKG_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
REPO_DIR="$(cd "$PKG_DIR/../.." && pwd)"

OUT_DIR=""
UNIT_ONLY=0
BUILD_IOS_APP=0
APP_C=""
ROOT_C=""
FW_ARCHIVE=""
LEAN_RUNTIME=""
LPCSS=""
FONTS_DIR=""
IOS_FW_ARCHIVE=""
IOS_LEAN_RUNTIME=""
IOS_INFO_PLIST=""
IOS_APP_JSON=""
EXPECT_APP_C_SHA=""
EXPECT_ROOT_C_SHA=""
EXPECT_LPCSS_SHA=""
JOBS=2

usage() {
  cat >&2 <<'EOF'
usage: run_apple_hybrid_conformance.sh --out <dir> [options]
  --unit-only                     Run SwiftPM LakeportIOS build + AppleHybridUnitRegressionMain only
  --app-c <path>                  Verified generated App.c
  --root-c <path>                 Verified generated LakeportAppRoot.c
  --fw-archive <path>             Verified macOS framework Lean object archive (fw-macos.a)
  --lean-runtime <dir>            macOS Lean runtime dir (contains include/ and lib/)
  --lpcss <path>                  Verified bundle.lpcss
  --fonts <dir>                   Optional fonts directory (defaults to <lpcss-dir>/fonts)
  --expect-app-c-sha256 <hex>     Verify App.c SHA-256 before compilation
  --expect-root-c-sha256 <hex>    Verify LakeportAppRoot.c SHA-256 before compilation
  --expect-lpcss-sha256 <hex>     Verify bundle.lpcss SHA-256 before execution
  --ios-app                       Also compile & codesign AppleHybridConformance.app (x86_64-iphonesimulator)
  --ios-fw-archive <path>         Verified iOS simulator framework Lean object archive (fw-ios.a)
  --ios-lean-runtime <dir>        iOS simulator Lean runtime dir (contains include/ and lib/)
  --ios-info-plist <path>         Info.plist for AppleHybridConformance.app
  --ios-app-json <path>           lakeport-app.json for AppleHybridConformance.app
  --jobs <n>                      Max compiler jobs (default: 2)
EOF
  exit 2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) OUT_DIR="$2"; shift 2 ;;
    --unit-only) UNIT_ONLY=1; shift ;;
    --app-c) APP_C="$2"; shift 2 ;;
    --root-c) ROOT_C="$2"; shift 2 ;;
    --fw-archive) FW_ARCHIVE="$2"; shift 2 ;;
    --lean-runtime) LEAN_RUNTIME="$2"; shift 2 ;;
    --lpcss) LPCSS="$2"; shift 2 ;;
    --fonts) FONTS_DIR="$2"; shift 2 ;;
    --expect-app-c-sha256) EXPECT_APP_C_SHA="$2"; shift 2 ;;
    --expect-root-c-sha256) EXPECT_ROOT_C_SHA="$2"; shift 2 ;;
    --expect-lpcss-sha256) EXPECT_LPCSS_SHA="$2"; shift 2 ;;
    --ios-app) BUILD_IOS_APP=1; shift ;;
    --ios-fw-archive) IOS_FW_ARCHIVE="$2"; shift 2 ;;
    --ios-lean-runtime) IOS_LEAN_RUNTIME="$2"; shift 2 ;;
    --ios-info-plist) IOS_INFO_PLIST="$2"; shift 2 ;;
    --ios-app-json) IOS_APP_JSON="$2"; shift 2 ;;
    --jobs) JOBS="$2"; shift 2 ;;
    *) echo "unknown option: $1" >&2; usage ;;
  esac
done

[[ -n "$OUT_DIR" ]] || usage
mkdir -p "$OUT_DIR/obj" "$OUT_DIR/logs"

sha256_file() {
  shasum -a 256 "$1" | awk '{print $1}'
}

verify_sha() {
  local path="$1" expected="$2" label="$3"
  local actual
  actual="$(sha256_file "$path")"
  if [[ -n "$expected" && "$actual" != "$expected" ]]; then
    echo "FAIL: $label SHA-256 mismatch: expected=$expected actual=$actual ($path)" >&2
    exit 1
  fi
  echo "HASH OK [$label]: $actual ($path)"
}

check_forbidden_symbols() {
  local bin="$1" label="$2"
  local sym_file="$OUT_DIR/logs/${label}-symbols.txt"
  nm -gU "$bin" > "$sym_file"
  if grep -Eq 'lp_dev_module_load|dlopen|lean_mini|LpstIosDemoRoot|lp2i_|_lp_native_render_step|_lp_native_frame_emit_legacy|_lp_sim_fake' "$sym_file"; then
    echo "FAIL: forbidden symbol present in $label ($bin)" >&2
    grep -En 'lp_dev_module_load|dlopen|lean_mini|LpstIosDemoRoot|lp2i_|_lp_native_render_step|_lp_native_frame_emit_legacy|_lp_sim_fake' "$sym_file" >&2
    exit 1
  fi
  local required=(_lp_dev_module_api _lakeport_create _lakeport_step _lp_native_frame_build _lpam_create _lpai_open)
  if [[ "$label" == "ios" ]]; then
    required+=(_lakeport_autolink_register_plugins)
  fi
  for sym in "${required[@]}"; do
    if ! grep -Fq " ${sym}" "$sym_file"; then
      echo "FAIL: required symbol ${sym} missing in $label ($bin)" >&2
      exit 1
    fi
  done
  echo "SYMBOL GATE OK [$label]: required symbols present, zero forbidden symbols"
}

# 1. Record fresh Swift/C source hashes
python3 - "$PKG_DIR" "$OUT_DIR/fresh-sources-sha256.json" <<'PY'
import hashlib, json, pathlib, sys
pkg = pathlib.Path(sys.argv[1])
out = pathlib.Path(sys.argv[2])
manifest = {}
for p in sorted(pkg.rglob('*')):
    if not p.is_file():
        continue
    if '.build' in p.parts:
        continue
    if p.suffix in ('.swift', '.c', '.h', '.inc', '.modulemap', '.lp', '.css', '.toml', '.sh'):
        rel = str(p.relative_to(pkg))
        manifest[rel] = hashlib.sha256(p.read_bytes()).hexdigest()
out.write_text(json.dumps(manifest, indent=2) + '\n')
print(f"Recorded {len(manifest)} fresh source hashes in {out}")
PY

# 2. Build fresh LakeportIOS SwiftPM target (-j JOBS)
unset LP_APPLE_NATIVE_DEV LP_APPLE_APPLICATION_ARCHIVE
SCRATCH_DIR="$OUT_DIR/swiftpm-scratch"
echo "=== Building LakeportIOS via swift build -j $JOBS ==="
swift build --package-path "$PKG_DIR" --scratch-path "$SCRATCH_DIR" --target LakeportIOS -j "$JOBS" \
  2>&1 | tee "$OUT_DIR/logs/swift-build.log"
BIN_DIR="$(swift build --package-path "$PKG_DIR" --scratch-path "$SCRATCH_DIR" --show-bin-path)"
MACOS_SDK="$(xcrun --sdk macosx --show-sdk-path)"

# 3. Build & run unit/boundary regression suite (zero Lean required)
echo "=== Building & running AppleHybridUnitRegression ==="
cat > "$OUT_DIR/obj/unit_no_runtime_trap.c" <<'EOF'
#include <stdlib.h>
const void *lp_dev_module_api(void *m) { (void)m; abort(); }
void lp_dev_module_unload(void *m) { (void)m; abort(); }
EOF
clang -O2 -std=c11 -isysroot "$MACOS_SDK" \
  -c "$OUT_DIR/obj/unit_no_runtime_trap.c" -o "$OUT_DIR/obj/unit_no_runtime_trap.o"
swiftc -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  -sdk "$MACOS_SDK" \
  -I "$BIN_DIR/Modules" \
  -I "$PKG_DIR/Sources/CLakeportLP2/include" \
  "$PKG_DIR/Tests/Standalone/AppleHybridUnitRegressionMain.swift" \
  "$BIN_DIR/LakeportIOS.build/"*.o \
  "$BIN_DIR/CLakeportLP2.build/"*.o \
  "$BIN_DIR/CLakeportLP2.build/shared/"*.o \
  "$OUT_DIR/obj/unit_no_runtime_trap.o" \
  -framework AppKit -framework CoreText -framework CoreGraphics -framework ImageIO -framework QuartzCore \
  -lc++ -lpthread -lm \
  -o "$OUT_DIR/AppleHybridUnitRegression" \
  2>&1 | tee "$OUT_DIR/logs/unit-compile.log"

"$OUT_DIR/AppleHybridUnitRegression" 2>&1 | tee "$OUT_DIR/logs/unit-run.log"

if [[ "$UNIT_ONLY" == "1" ]]; then
  echo "UNIT_ONLY_COMPLETE"
  exit 0
fi

# 4. Verify reused generated Lean C / framework archive / bundle.lpcss hashes
[[ -f "$APP_C" && -f "$ROOT_C" && -f "$FW_ARCHIVE" && -d "$LEAN_RUNTIME" && -f "$LPCSS" ]] || {
  echo "missing required AppKit conformance inputs (--app-c, --root-c, --fw-archive, --lean-runtime, --lpcss)" >&2
  usage
}
verify_sha "$APP_C" "$EXPECT_APP_C_SHA" "App.c"
verify_sha "$ROOT_C" "$EXPECT_ROOT_C_SHA" "LakeportAppRoot.c"
verify_sha "$LPCSS" "$EXPECT_LPCSS_SHA" "bundle.lpcss"
verify_sha "$FW_ARCHIVE" "" "fw-macos.a"

# 5. Compile App.c + LakeportAppRoot.c + ABI5 runtime bridge for macOS & link AppleAppKitHybridConformance
HOST_DIR="$REPO_DIR/packages/lakeport-web/host"
DEV_DIR="$REPO_DIR/packages/lakeport-host/native/dev"

echo "=== Compiling verified App.c, LakeportAppRoot.c & ABI5 runtime bridge for macOS ==="
clang -O2 -Wno-unused-command-line-argument -Wno-incompatible-pointer-types \
  -isysroot "$MACOS_SDK" \
  -I"$LEAN_RUNTIME/include" -I"$PKG_DIR/Sources/CLakeportLP2/include" \
  -c "$APP_C" -o "$OUT_DIR/obj/App.macos.o"
clang -O2 -Wno-unused-command-line-argument -Wno-incompatible-pointer-types \
  -isysroot "$MACOS_SDK" \
  -I"$LEAN_RUNTIME/include" -I"$PKG_DIR/Sources/CLakeportLP2/include" \
  -c "$ROOT_C" -o "$OUT_DIR/obj/LakeportAppRoot.macos.o"
clang -O2 -std=c11 -D_DARWIN_C_SOURCE=1 -Wall -Wextra -Wno-unused-function \
  -isysroot "$MACOS_SDK" \
  -I"$HOST_DIR" -I"$LEAN_RUNTIME/include" -DLP_ROOT_INIT=initialize_LakeportAppRoot \
  -c "$HOST_DIR/lakeport_runtime.c" -o "$OUT_DIR/obj/lakeport_runtime.macos.o"
clang -O2 -std=c11 -D_DARWIN_C_SOURCE=1 -Wall -Wextra -Werror \
  -isysroot "$MACOS_SDK" \
  -I"$LEAN_RUNTIME/include" \
  -c "$DEV_DIR/runtime_module.c" -o "$OUT_DIR/obj/runtime_module.macos.o"

echo "=== Linking AppleAppKitHybridConformance ==="
swiftc -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  -sdk "$MACOS_SDK" \
  -I "$BIN_DIR/Modules" \
  -I "$PKG_DIR/Sources/CLakeportLP2/include" \
  "$PKG_DIR/Tests/Standalone/AppleAppKitHybridConformanceMain.swift" \
  "$BIN_DIR/LakeportIOS.build/"*.o \
  "$BIN_DIR/CLakeportLP2.build/"*.o \
  "$BIN_DIR/CLakeportLP2.build/shared/"*.o \
  "$OUT_DIR/obj/lakeport_runtime.macos.o" \
  "$OUT_DIR/obj/runtime_module.macos.o" \
  "$OUT_DIR/obj/App.macos.o" \
  "$OUT_DIR/obj/LakeportAppRoot.macos.o" \
  "$FW_ARCHIVE" \
  "$LEAN_RUNTIME/libComponentEntry2Closure_macos.a" \
  "$LEAN_RUNTIME/libStd_macos.a" \
  "$LEAN_RUNTIME/libInit_macos.a" \
  "$LEAN_RUNTIME/libleanrt_macos.a" \
  "$LEAN_RUNTIME/libuv.a" \
  -framework AppKit -framework CoreText -framework CoreGraphics -framework ImageIO -framework QuartzCore \
  -lc++ -lpthread -lm -liconv -lz \
  -o "$OUT_DIR/AppleAppKitHybridConformance" \
  2>&1 | tee "$OUT_DIR/logs/appkit-compile.log"

check_forbidden_symbols "$OUT_DIR/AppleAppKitHybridConformance" "appkit"

# Stage lpcss + fonts for run
mkdir -p "$OUT_DIR/run-assets"
cp "$LPCSS" "$OUT_DIR/run-assets/bundle.lpcss"
SRC_FONTS="${FONTS_DIR:-$(dirname "$LPCSS")/fonts}"
if [[ -d "$SRC_FONTS" ]]; then
  rm -rf "$OUT_DIR/run-assets/fonts"
  cp -R "$SRC_FONTS" "$OUT_DIR/run-assets/fonts"
fi

echo "=== Running AppleAppKitHybridConformance ==="
"$OUT_DIR/AppleAppKitHybridConformance" "$OUT_DIR/run-assets/bundle.lpcss" \
  2>&1 | tee "$OUT_DIR/logs/appkit-run.log"

IOS_BIN_SHA=""
if [[ "$BUILD_IOS_APP" == "1" ]]; then
  [[ -f "$IOS_FW_ARCHIVE" && -d "$IOS_LEAN_RUNTIME" && -f "$IOS_INFO_PLIST" && -f "$IOS_APP_JSON" ]] || {
    echo "missing required --ios-app inputs (--ios-fw-archive, --ios-lean-runtime, --ios-info-plist, --ios-app-json)" >&2
    usage
  }
  verify_sha "$IOS_FW_ARCHIVE" "" "fw-ios.a"
  IOS_SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
  IOS_TARGET="x86_64-apple-ios17.0-simulator"
  mkdir -p "$OUT_DIR/obj-ios" "$OUT_DIR/app/AppleHybridConformance.app"

  echo "=== Compiling fresh CLakeportLP2 C sources + ABI5 bridge for $IOS_TARGET ==="
  IOS_C_OBJS=()
  for cfile in \
    "$PKG_DIR/Sources/CLakeportLP2/native_instance.c" \
    "$PKG_DIR/Sources/CLakeportLP2/native_model.c" \
    "$PKG_DIR/Sources/CLakeportLP2/shared/"*.c; do
    base="$(basename "$cfile" .c)"
    obj="$OUT_DIR/obj-ios/c_${base}.o"
    clang -target "$IOS_TARGET" -isysroot "$IOS_SDK" \
      -std=c11 -D_DARWIN_C_SOURCE=1 -Wall -Wextra -Werror -O2 \
      -I"$PKG_DIR/Sources/CLakeportLP2/include" \
      -I"$PKG_DIR/Sources/CLakeportLP2/shared" \
      -c "$cfile" -o "$obj"
    IOS_C_OBJS+=("$obj")
  done
  clang -target "$IOS_TARGET" -isysroot "$IOS_SDK" \
    -std=c11 -D_DARWIN_C_SOURCE=1 -Wall -Wextra -Wno-unused-function -O2 \
    -I"$HOST_DIR" -I"$IOS_LEAN_RUNTIME/include" -DLP_ROOT_INIT=initialize_LakeportAppRoot \
    -c "$HOST_DIR/lakeport_runtime.c" -o "$OUT_DIR/obj-ios/lakeport_runtime.ios.o"
  clang -target "$IOS_TARGET" -isysroot "$IOS_SDK" \
    -std=c11 -D_DARWIN_C_SOURCE=1 -Wall -Wextra -Werror -O2 \
    -I"$IOS_LEAN_RUNTIME/include" \
    -c "$DEV_DIR/runtime_module.c" -o "$OUT_DIR/obj-ios/runtime_module.ios.o"
  IOS_C_OBJS+=("$OUT_DIR/obj-ios/lakeport_runtime.ios.o" "$OUT_DIR/obj-ios/runtime_module.ios.o")

  echo "=== Compiling verified App.c & LakeportAppRoot.c for $IOS_TARGET ==="
  clang -target "$IOS_TARGET" -isysroot "$IOS_SDK" -O2 \
    -Wno-unused-command-line-argument -Wno-incompatible-pointer-types \
    -I"$IOS_LEAN_RUNTIME/include" -I"$PKG_DIR/Sources/CLakeportLP2/include" \
    -c "$APP_C" -o "$OUT_DIR/obj-ios/App.ios.o"
  clang -target "$IOS_TARGET" -isysroot "$IOS_SDK" -O2 \
    -Wno-unused-command-line-argument -Wno-incompatible-pointer-types \
    -I"$IOS_LEAN_RUNTIME/include" -I"$PKG_DIR/Sources/CLakeportLP2/include" \
    -c "$ROOT_C" -o "$OUT_DIR/obj-ios/LakeportAppRoot.ios.o"

  echo "=== Compiling & linking fresh LakeportIOS + AppShell + ConformanceBadgePlugin for $IOS_TARGET ==="
  SWIFT_SOURCES=(
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeAppConfiguration.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeRuntimeClient.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeElementEvent.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeFrame.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeRuntimeSession.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeTextProvider.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeFontFamilies.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativePaintAssets.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeCoreGraphicsFrame.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeSceneDescriptors.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeDisplayClock.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeBitmapRasterizer.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeHybridOverlayHost.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeGestureCoordinator.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeAccessibilityBridge.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeBitmapSurface.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeAppKitSurface.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeCoreTextBackend.swift"
    "$PKG_DIR/Sources/LakeportIOS/Session/NativeCoreTextFonts.swift"
    "$PKG_DIR/Sources/LakeportIOS/Hmr/AppleHmrManifest.swift"
    "$PKG_DIR/Sources/LakeportIOS/Hmr/AppleHmrCoordinator.swift"
    "$PKG_DIR/AppShell/LakeportNativeSimAppMain.swift"
    "$PKG_DIR/Tests/Standalone/AppleHybridConformanceApp/ios-plugin/ConformanceBadgePlugin.swift"
  )

  IOS_APP_BIN="$OUT_DIR/app/AppleHybridConformance.app/AppleHybridConformance"
  swiftc -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
    -target "$IOS_TARGET" -sdk "$IOS_SDK" -DLAKEPORT_HAS_AUTOLINK_PLUGINS \
    -I "$PKG_DIR/Sources/CLakeportLP2/include" \
    "${SWIFT_SOURCES[@]}" \
    "${IOS_C_OBJS[@]}" \
    "$OUT_DIR/obj-ios/App.ios.o" \
    "$OUT_DIR/obj-ios/LakeportAppRoot.ios.o" \
    "$IOS_FW_ARCHIVE" \
    "$IOS_LEAN_RUNTIME/libComponentEntry2Closure_ios.a" \
    "$IOS_LEAN_RUNTIME/libStd_ios.a" \
    "$IOS_LEAN_RUNTIME/libInit_ios.a" \
    "$IOS_LEAN_RUNTIME/libleanrt_ios.a" \
    "$IOS_LEAN_RUNTIME/libuv.a" \
    -framework UIKit -framework CoreText -framework CoreGraphics -framework ImageIO -framework QuartzCore \
    -lc++ -lpthread -lm -liconv -lz \
    -o "$IOS_APP_BIN" \
    2>&1 | tee "$OUT_DIR/logs/ios-compile.log"

  check_forbidden_symbols "$IOS_APP_BIN" "ios"
  cp "$IOS_INFO_PLIST" "$OUT_DIR/app/AppleHybridConformance.app/Info.plist"
  cp "$IOS_APP_JSON" "$OUT_DIR/app/AppleHybridConformance.app/lakeport-app.json"
  cp "$LPCSS" "$OUT_DIR/app/AppleHybridConformance.app/bundle.lpcss"
  if [[ -d "$SRC_FONTS" ]]; then
    rm -rf "$OUT_DIR/app/AppleHybridConformance.app/fonts"
    cp -R "$SRC_FONTS" "$OUT_DIR/app/AppleHybridConformance.app/fonts"
  fi
  PRE_SIGN_SHA="$(sha256_file "$IOS_APP_BIN")"
  codesign --force --sign - "$OUT_DIR/app/AppleHybridConformance.app"
  IOS_BIN_SHA="$(sha256_file "$IOS_APP_BIN")"
  echo "IOS APP SIGNED: pre_codesign=$PRE_SIGN_SHA post_codesign=$IOS_BIN_SHA"
fi

# 6. Write machine-readable receipt.json
python3 - "$OUT_DIR" "$APP_C" "$ROOT_C" "$FW_ARCHIVE" "$LPCSS" "${IOS_FW_ARCHIVE:-}" "${IOS_BIN_SHA:-}" "$REPO_DIR/packages/lakeport-desktop/linux/layout_native.c" <<'PY'
import hashlib, json, pathlib, subprocess, sys
out = pathlib.Path(sys.argv[1])
def h(p): return hashlib.sha256(pathlib.Path(p).read_bytes()).hexdigest() if p and pathlib.Path(p).is_file() else None
receipt = {
    "xcode": subprocess.check_output(["xcodebuild", "-version"], text=True).strip(),
    "swift": subprocess.check_output(["swift", "--version"], text=True).splitlines()[0],
    "freshSourcesManifestSHA256": h(out / "fresh-sources-sha256.json"),
    "canonicalSharedLayoutC": {
        "path": "packages/lakeport-desktop/linux/layout_native.c",
        "sha256": h(sys.argv[8]),
    },
    "reusedInputs": {
        "App.c": h(sys.argv[2]),
        "LakeportAppRoot.c": h(sys.argv[3]),
        "fw-macos.a": h(sys.argv[4]),
        "bundle.lpcss": h(sys.argv[5]),
        "fw-ios.a": h(sys.argv[6]),
    },
    "builtOutputs": {
        "AppleHybridUnitRegression": h(out / "AppleHybridUnitRegression"),
        "AppleAppKitHybridConformance": h(out / "AppleAppKitHybridConformance"),
        "AppleHybridConformance.app/AppleHybridConformance": sys.argv[7] or None,
    },
}
(out / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
print(json.dumps(receipt, indent=2))
PY
echo "CONFORMANCE_RUNNER_COMPLETE"
