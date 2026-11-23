#!/usr/bin/env bash
# Durable, reproducible macOS/iOS Apple hybrid conformance & regression runner.
#
# Guarantees:
#   - Canonical disk-backed path guard (refuses /dev/shm and symlinks, including TMPDIR)
#     runs BEFORE any mkdir or file mutation.
#   - Fail-closed macOS/Linux resource guard (>= 16 GiB conservative available RAM,
#     >= 10 GiB free disk) runs BEFORE each heavy compiler wave (no wait/poll/retry).
#   - Sequential compilation by default (--jobs 1) passed to both `swift build` and `swiftc`.
#   - NEVER links duplicate/stale `$LEAN_RUNTIME/libComponentEntry2Closure_*.a`;
#     links ONLY the verified framework archive (`--fw-archive` / `--ios-fw-archive`)
#     plus separated, Mach-O-verified Lean 4.35.0 platform runtime archives
#     (`libStd`, `libInit`, `libleanrt`, `libuv`).
#   - Emits Apple ld64 linker maps (`-Wl,-map`) and runs `apple_archive_verifier.py`
#     to verify Mach-O x86_64 + target platform, 221-module archive/closure bijection,
#     post-link indexed-renderer symbols/callchain, and per-archive attribution.
#   - Snapshots & hashes BOTH `packages/lakeport-ios/` sources AND all canonical
#     shared C/header sources included via `Sources/CLakeportLP2/shared/*.c` wrappers.
set -euo pipefail
ulimit -c 0

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PKG_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
REPO_DIR="$(cd "$PKG_DIR/../.." && pwd)"
VERIFIER="$SCRIPT_DIR/apple_archive_verifier.py"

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
EXPECT_FW_MACOS_SHA=""
EXPECT_FW_IOS_SHA=""
PINNED_RUNTIME_SHAS=()
CLOSURE_RECEIPT=""
CLOSURE_C_DIR=""
CLOSURE_SOURCE_ROOT=""
REQUIRE_221_BIJECTION=0
MIN_MEM_GIB="16.0"
MIN_DISK_GIB="10.0"
RSS_LIMIT_MIB="3072.0"
JOBS=1

usage() {
  cat >&2 <<'EOF'
usage: run_apple_hybrid_conformance.sh --out <dir> [options]
  --unit-only                     Run SwiftPM LakeportIOS build + AppleHybridUnitRegressionMain only
  --app-c <path>                  Verified generated App.c
  --root-c <path>                 Verified generated LakeportAppRoot.c
  --fw-archive <path>             Verified macOS framework Lean object archive (Mach-O x86_64 MACOS)
  --lean-runtime <dir>            macOS Lean 4.35.0 platform runtime dir (include/ + libStd/libInit/libleanrt/libuv)
  --lpcss <path>                  Verified bundle.lpcss
  --fonts <dir>                   Optional fonts directory (defaults to <lpcss-dir>/fonts)
  --expect-app-c-sha256 <hex>     Verify App.c SHA-256 before compilation
  --expect-root-c-sha256 <hex>    Verify LakeportAppRoot.c SHA-256 before compilation
  --expect-lpcss-sha256 <hex>     Verify bundle.lpcss SHA-256 before execution
  --expect-fw-macos-sha256 <hex>  Verify fw-macos archive SHA-256 before linking
  --expect-fw-ios-sha256 <hex>    Verify fw-ios archive SHA-256 before linking
  --pin-runtime-sha256 <k=hex>    Pin runtime archive SHA-256 (e.g. macos/libStd_macos.a=<hex>, repeatable)
  --closure-receipt <path>        221-module closure receipt.json for strict bijection + source checks
  --closure-c-dir <dir>           Staged 221-module emitted C directory (optional coherence check)
  --closure-source-root <dir>     Current repo root to verify all 221 Lean sources against receipt
  --require-221-bijection         Require exact 221-module bijection on fw-macos and fw-ios archives
  --ios-app                       Also compile & codesign AppleHybridConformance.app (x86_64-iphonesimulator)
  --ios-fw-archive <path>         Verified iOS simulator framework Lean object archive (Mach-O x86_64 IOSSIMULATOR)
  --ios-lean-runtime <dir>        iOS simulator Lean 4.35.0 platform runtime dir
  --ios-info-plist <path>         Info.plist for AppleHybridConformance.app
  --ios-app-json <path>           lakeport-app.json for AppleHybridConformance.app
  --min-mem-gib <float>           Conservative available RAM floor in GiB (default: 16.0)
  --min-disk-gib <float>          Free disk floor in GiB (default: 10.0)
  --rss-limit-mib <float>         Per-process-group RSS limit in MiB (default: 3072.0)
  --jobs <n>                      Max compiler jobs (default: 1)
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
    --expect-fw-macos-sha256) EXPECT_FW_MACOS_SHA="$2"; shift 2 ;;
    --expect-fw-ios-sha256) EXPECT_FW_IOS_SHA="$2"; shift 2 ;;
    --pin-runtime-sha256) PINNED_RUNTIME_SHAS+=("$2"); shift 2 ;;
    --closure-receipt) CLOSURE_RECEIPT="$2"; shift 2 ;;
    --closure-c-dir) CLOSURE_C_DIR="$2"; shift 2 ;;
    --closure-source-root) CLOSURE_SOURCE_ROOT="$2"; shift 2 ;;
    --require-221-bijection) REQUIRE_221_BIJECTION=1; shift ;;
    --ios-app) BUILD_IOS_APP=1; shift ;;
    --ios-fw-archive) IOS_FW_ARCHIVE="$2"; shift 2 ;;
    --ios-lean-runtime) IOS_LEAN_RUNTIME="$2"; shift 2 ;;
    --ios-info-plist) IOS_INFO_PLIST="$2"; shift 2 ;;
    --ios-app-json) IOS_APP_JSON="$2"; shift 2 ;;
    --min-mem-gib) MIN_MEM_GIB="$2"; shift 2 ;;
    --min-disk-gib) MIN_DISK_GIB="$2"; shift 2 ;;
    --rss-limit-mib) RSS_LIMIT_MIB="$2"; shift 2 ;;
    --jobs) JOBS="$2"; shift 2 ;;
    *) echo "unknown option: $1" >&2; usage ;;
  esac
done

[[ -n "$OUT_DIR" ]] || usage
[[ -f "$VERIFIER" ]] || { echo "FAIL: missing verifier $VERIFIER" >&2; exit 1; }

# 0. Canonical disk-backed path guard BEFORE any mkdir or mutation!
python3 "$VERIFIER" check-path --path "$OUT_DIR" >/dev/null
OUT_DIR="$(python3 -c 'import pathlib, sys; sys.path.insert(0, sys.argv[1]); import apple_archive_verifier as av; print(av.assert_disk_backed_path(sys.argv[2]))' "$SCRIPT_DIR" "$OUT_DIR")"

if [[ -e "$OUT_DIR" ]]; then
  echo "FAIL: --out must be a new directory (preserving prior receipts/artifacts): $OUT_DIR" >&2
  exit 1
fi

# Initial resource check BEFORE creating directories or compiling
RESOURCE_PRE_INIT="$(python3 "$VERIFIER" check-resources --min-mem-gib "$MIN_MEM_GIB" --min-disk-gib "$MIN_DISK_GIB" --disk-path "$OUT_DIR")"
echo "RESOURCE GUARD OK [init]: $(echo "$RESOURCE_PRE_INIT" | tr '\n' ' ')"

mkdir -p "$OUT_DIR/obj" "$OUT_DIR/logs"
echo "$RESOURCE_PRE_INIT" > "$OUT_DIR/logs/resource-init.json"

check_resources_wave() {
  local wave="$1"
  local out_json="$OUT_DIR/logs/resource-${wave}.json"
  python3 "$VERIFIER" check-resources --min-mem-gib "$MIN_MEM_GIB" --min-disk-gib "$MIN_DISK_GIB" --disk-path "$OUT_DIR" > "$out_json"
  echo "RESOURCE GUARD OK [$wave]: $(tr '\n' ' ' < "$out_json")"
}

run_bounded_step() {
  local step="$1" walltime="$2" stdout_log="$3" stderr_log="$4"
  shift 4
  if [[ "${1:-}" == "--" ]]; then
    shift
  fi
  local json_out="$OUT_DIR/logs/watchdog-${step}.json"
  python3 "$VERIFIER" run-bounded \
    --check-resources \
    --min-mem-gib "$MIN_MEM_GIB" \
    --min-disk-gib "$MIN_DISK_GIB" \
    --disk-path "$OUT_DIR" \
    --rss-limit-mib "$RSS_LIMIT_MIB" \
    --walltime-sec "$walltime" \
    --stdout-log "$stdout_log" \
    --stderr-log "$stderr_log" \
    --json-out "$json_out" \
    -- "$@" >/dev/null
  echo "BOUNDED STEP OK [$step]: $(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(f"elapsed={d[\"elapsed_sec\"]}s peak_rss={d[\"peak_rss_mib\"]}MiB stdout={d[\"stdout_bytes\"]}B stderr={d[\"stderr_bytes\"]}B")' "$json_out")"
}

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

lookup_pinned_rt_sha() {
  local key="$1"
  local entry=""
  for entry in "${PINNED_RUNTIME_SHAS[@]+"${PINNED_RUNTIME_SHAS[@]}"}"; do
    if [[ "${entry%%=*}" == "$key" ]]; then
      echo "${entry#*=}"
      return 0
    fi
  done
  echo ""
}

# 1. Record fresh Swift/C source hashes INCLUDING all resolved canonical shared C/header files
python3 - "$PKG_DIR" "$REPO_DIR" "$OUT_DIR/fresh-sources-sha256.json" "$OUT_DIR/canonical-shared-c-sha256.json" <<'PY'
import hashlib, json, pathlib, re, sys
pkg = pathlib.Path(sys.argv[1])
repo = pathlib.Path(sys.argv[2])
out_pkg = pathlib.Path(sys.argv[3])
out_shared = pathlib.Path(sys.argv[4])

manifest = {}
for p in sorted(pkg.rglob('*')):
    if not p.is_file():
        continue
    if '.build' in p.parts or '__pycache__' in p.parts:
        continue
    if p.suffix in ('.swift', '.c', '.h', '.inc', '.modulemap', '.lp', '.css', '.toml', '.sh', '.py'):
        rel = str(p.relative_to(pkg))
        manifest[rel] = hashlib.sha256(p.read_bytes()).hexdigest()
out_pkg.write_text(json.dumps(manifest, indent=2) + '\n')

# Resolve canonical shared C files included by Sources/CLakeportLP2/shared/*.c plus runtime C/headers
shared = {}
shared_dir = pkg / "Sources/CLakeportLP2/shared"
inc_re = re.compile(r'#\s*include\s+"([^"]+)"')
for wrapper in sorted(shared_dir.glob("*.c")):
    for m in inc_re.finditer(wrapper.read_text()):
        target = (wrapper.parent / m.group(1)).resolve()
        if target.is_file():
            try:
                rel = str(target.relative_to(repo.resolve()))
            except ValueError:
                rel = str(target)
            shared[rel] = hashlib.sha256(target.read_bytes()).hexdigest()

extra_dirs_and_files = [
    repo / "packages/lakeport-web/host/lakeport_runtime.c",
    repo / "packages/lakeport-web/host/lakeport.h",
    repo / "packages/lakeport-host/native/dev/runtime_module.c",
    repo / "packages/lakeport-host/native/dev/module_loader.h",
]
for ef in extra_dirs_and_files:
    if ef.is_file():
        rel = str(ef.resolve().relative_to(repo.resolve()))
        shared[rel] = hashlib.sha256(ef.read_bytes()).hexdigest()
for hdr_dir in (repo / "packages/lakeport-desktop/linux", repo / "packages/lakeport-host/native"):
    if hdr_dir.is_dir():
        for h in sorted(hdr_dir.glob("*.h")):
            if h.is_file():
                rel = str(h.resolve().relative_to(repo.resolve()))
                shared[rel] = hashlib.sha256(h.read_bytes()).hexdigest()

out_shared.write_text(json.dumps(dict(sorted(shared.items())), indent=2) + '\n')
print(f"Recorded {len(manifest)} package source hashes and {len(shared)} canonical shared C/header hashes")
PY

# 2. Build fresh LakeportIOS SwiftPM target (-j JOBS)
check_resources_wave "swift-build"
unset LP_APPLE_NATIVE_DEV LP_APPLE_APPLICATION_ARCHIVE
SCRATCH_DIR="$OUT_DIR/swiftpm-scratch"
echo "=== Building LakeportIOS via swift build -j $JOBS (bounded watchdog) ==="
run_bounded_step "swift-build" 900 \
  "$OUT_DIR/logs/swift-build.stdout.log" \
  "$OUT_DIR/logs/swift-build.stderr.log" \
  -- swift build --package-path "$PKG_DIR" --scratch-path "$SCRATCH_DIR" --target LakeportIOS -j "$JOBS"
BIN_DIR="$(swift build --package-path "$PKG_DIR" --scratch-path "$SCRATCH_DIR" --show-bin-path)"
MACOS_SDK="$(xcrun --sdk macosx --show-sdk-path)"

# 3. Build & run unit/boundary regression suite (zero Lean required)
check_resources_wave "unit-compile"
echo "=== Building & running AppleHybridUnitRegression (-j $JOBS, bounded watchdog) ==="
cat > "$OUT_DIR/obj/unit_no_runtime_trap.c" <<'EOF'
#include <stdlib.h>
const void *lp_dev_module_api(void *m) { (void)m; abort(); }
void lp_dev_module_unload(void *m) { (void)m; abort(); }
EOF
run_bounded_step "unit-trap-clang" 180 \
  "$OUT_DIR/logs/unit-trap-clang.stdout.log" \
  "$OUT_DIR/logs/unit-trap-clang.stderr.log" \
  -- clang -O2 -std=c11 -isysroot "$MACOS_SDK" \
    -c "$OUT_DIR/obj/unit_no_runtime_trap.c" -o "$OUT_DIR/obj/unit_no_runtime_trap.o"
run_bounded_step "unit-swiftc" 600 \
  "$OUT_DIR/logs/unit-compile.stdout.log" \
  "$OUT_DIR/logs/unit-compile.stderr.log" \
  -- swiftc -j "$JOBS" -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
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
    -o "$OUT_DIR/AppleHybridUnitRegression"

run_bounded_step "unit-run" 180 \
  "$OUT_DIR/logs/unit-run.log" \
  "$OUT_DIR/logs/unit-run.stderr.log" \
  -- "$OUT_DIR/AppleHybridUnitRegression"
UNIT_PASS_COUNT="$(grep -c '^PASS: ' "$OUT_DIR/logs/unit-run.log" || true)"
if ! grep -q '^ALL_UNIT_REGRESSION_CHECKS_PASSED' "$OUT_DIR/logs/unit-run.log"; then
  echo "FAIL: missing ALL_UNIT_REGRESSION_CHECKS_PASSED marker in $OUT_DIR/logs/unit-run.log" >&2
  exit 1
fi
echo "UNIT PASS VERIFIED: $UNIT_PASS_COUNT PASS lines + completion marker"

if [[ "$UNIT_ONLY" == "1" ]]; then
  echo "UNIT_ONLY_COMPLETE"
  exit 0
fi

# 4. Verify reused app fixture inputs, fresh macOS framework archive, and separated Lean 4.35.0 runtime archives
[[ -f "$APP_C" && -f "$ROOT_C" && -f "$FW_ARCHIVE" && -d "$LEAN_RUNTIME" && -f "$LPCSS" ]] || {
  echo "missing required AppKit conformance inputs (--app-c, --root-c, --fw-archive, --lean-runtime, --lpcss)" >&2
  usage
}
verify_sha "$APP_C" "$EXPECT_APP_C_SHA" "App.c"
verify_sha "$ROOT_C" "$EXPECT_ROOT_C_SHA" "LakeportAppRoot.c"
verify_sha "$LPCSS" "$EXPECT_LPCSS_SHA" "bundle.lpcss"
verify_sha "$FW_ARCHIVE" "$EXPECT_FW_MACOS_SHA" "fw-macos.a"

if [[ -n "$CLOSURE_RECEIPT" && -n "$CLOSURE_C_DIR" && -n "$CLOSURE_SOURCE_ROOT" ]]; then
  echo "=== Verifying 221-module closure coherence against $CLOSURE_SOURCE_ROOT ==="
  python3 "$VERIFIER" verify-closure \
    --closure-receipt "$CLOSURE_RECEIPT" \
    --closure-c-dir "$CLOSURE_C_DIR" \
    --source-root "$CLOSURE_SOURCE_ROOT" \
    --expected-module-count 221 \
    --json-out "$OUT_DIR/logs/closure-coherence.json"
fi

echo "=== Verifying macOS framework archive Mach-O x86_64 MACOS + bijection ==="
MAC_VERIFY_ARGS=(verify-archive --archive "$FW_ARCHIVE" --platform macos --json-out "$OUT_DIR/logs/fw-macos-verify.json")
if [[ -n "$CLOSURE_RECEIPT" ]]; then
  MAC_VERIFY_ARGS+=(--closure-receipt "$CLOSURE_RECEIPT")
fi
if [[ "$REQUIRE_221_BIJECTION" == "1" ]]; then
  MAC_VERIFY_ARGS+=(--expected-members 221 --require-bijection)
fi
python3 "$VERIFIER" "${MAC_VERIFY_ARGS[@]}"

echo "=== Verifying separated macOS Lean 4.35.0 platform runtime archives ==="
for rtlib in libStd_macos.a libInit_macos.a libleanrt_macos.a libuv.a; do
  python3 "$VERIFIER" verify-archive \
    --archive "$LEAN_RUNTIME/$rtlib" \
    --platform macos \
    --allow-duplicate-basenames \
    --json-out "$OUT_DIR/logs/rt-macos-${rtlib}.json" >/dev/null
  pin_sha="$(lookup_pinned_rt_sha "macos/$rtlib")"
  verify_sha "$LEAN_RUNTIME/$rtlib" "$pin_sha" "macos-runtime/$rtlib"
done

# 5. Compile App.c + LakeportAppRoot.c + ABI5 runtime bridge for macOS & link AppleAppKitHybridConformance
check_resources_wave "appkit-compile"
HOST_DIR="$REPO_DIR/packages/lakeport-web/host"
DEV_DIR="$REPO_DIR/packages/lakeport-host/native/dev"

echo "=== Compiling verified App.c, LakeportAppRoot.c & ABI5 runtime bridge for macOS (bounded watchdog) ==="
run_bounded_step "appkit-clang-app" 300 \
  "$OUT_DIR/logs/appkit-clang-app.stdout.log" \
  "$OUT_DIR/logs/appkit-clang-app.stderr.log" \
  -- clang -O2 -Wno-unused-command-line-argument -Wno-incompatible-pointer-types \
    -isysroot "$MACOS_SDK" \
    -I"$LEAN_RUNTIME/include" -I"$PKG_DIR/Sources/CLakeportLP2/include" \
    -c "$APP_C" -o "$OUT_DIR/obj/App.macos.o"
run_bounded_step "appkit-clang-root" 300 \
  "$OUT_DIR/logs/appkit-clang-root.stdout.log" \
  "$OUT_DIR/logs/appkit-clang-root.stderr.log" \
  -- clang -O2 -Wno-unused-command-line-argument -Wno-incompatible-pointer-types \
    -isysroot "$MACOS_SDK" \
    -I"$LEAN_RUNTIME/include" -I"$PKG_DIR/Sources/CLakeportLP2/include" \
    -c "$ROOT_C" -o "$OUT_DIR/obj/LakeportAppRoot.macos.o"
run_bounded_step "appkit-clang-runtime" 300 \
  "$OUT_DIR/logs/appkit-clang-runtime.stdout.log" \
  "$OUT_DIR/logs/appkit-clang-runtime.stderr.log" \
  -- clang -O2 -std=c11 -D_DARWIN_C_SOURCE=1 -Wall -Wextra -Wno-unused-function \
    -isysroot "$MACOS_SDK" \
    -I"$HOST_DIR" -I"$LEAN_RUNTIME/include" -DLP_ROOT_INIT=initialize_LakeportAppRoot \
    -c "$HOST_DIR/lakeport_runtime.c" -o "$OUT_DIR/obj/lakeport_runtime.macos.o"
run_bounded_step "appkit-clang-module" 300 \
  "$OUT_DIR/logs/appkit-clang-module.stdout.log" \
  "$OUT_DIR/logs/appkit-clang-module.stderr.log" \
  -- clang -O2 -std=c11 -D_DARWIN_C_SOURCE=1 -Wall -Wextra -Werror \
    -isysroot "$MACOS_SDK" \
    -I"$LEAN_RUNTIME/include" \
    -c "$DEV_DIR/runtime_module.c" -o "$OUT_DIR/obj/runtime_module.macos.o"

echo "=== Linking AppleAppKitHybridConformance (NO secondary libComponentEntry2Closure_macos.a, bounded watchdog) ==="
run_bounded_step "appkit-swiftc" 600 \
  "$OUT_DIR/logs/appkit-compile.stdout.log" \
  "$OUT_DIR/logs/appkit-compile.stderr.log" \
  -- swiftc -j "$JOBS" -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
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
    "$LEAN_RUNTIME/libStd_macos.a" \
    "$LEAN_RUNTIME/libInit_macos.a" \
    "$LEAN_RUNTIME/libleanrt_macos.a" \
    "$LEAN_RUNTIME/libuv.a" \
    -Xlinker -map -Xlinker "$OUT_DIR/logs/appkit-link.map" \
    -framework AppKit -framework CoreText -framework CoreGraphics -framework ImageIO -framework QuartzCore \
    -lc++ -lpthread -lm -liconv -lz \
    -o "$OUT_DIR/AppleAppKitHybridConformance"

echo "=== Capturing raw nm -gU and otool -tV disassembly for AppleAppKitHybridConformance ==="
run_bounded_step "appkit-nm" 180 \
  "$OUT_DIR/logs/appkit-symbols.txt" \
  "$OUT_DIR/logs/appkit-nm.stderr.log" \
  -- nm -gU "$OUT_DIR/AppleAppKitHybridConformance"
run_bounded_step "appkit-otool" 300 \
  "$OUT_DIR/logs/appkit-disasm.txt" \
  "$OUT_DIR/logs/appkit-otool.stderr.log" \
  -- otool -tV "$OUT_DIR/AppleAppKitHybridConformance"
python3 "$VERIFIER" verify-linked-binary \
  --binary "$OUT_DIR/AppleAppKitHybridConformance" \
  --platform macos \
  --label appkit \
  --link-map "$OUT_DIR/logs/appkit-link.map" \
  --expected-fw-archive "$FW_ARCHIVE" \
  --symbols-file "$OUT_DIR/logs/appkit-symbols.txt" \
  --disasm-file "$OUT_DIR/logs/appkit-disasm.txt" \
  --json-out "$OUT_DIR/logs/appkit-link-proof.json"

# Stage lpcss + fonts for run
mkdir -p "$OUT_DIR/run-assets"
cp "$LPCSS" "$OUT_DIR/run-assets/bundle.lpcss"
SRC_FONTS="${FONTS_DIR:-$(dirname "$LPCSS")/fonts}"
if [[ -d "$SRC_FONTS" ]]; then
  rm -rf "$OUT_DIR/run-assets/fonts"
  cp -R "$SRC_FONTS" "$OUT_DIR/run-assets/fonts"
fi

echo "=== Running AppleAppKitHybridConformance (bounded watchdog) ==="
run_bounded_step "appkit-run" 180 \
  "$OUT_DIR/logs/appkit-run.log" \
  "$OUT_DIR/logs/appkit-run.stderr.log" \
  -- "$OUT_DIR/AppleAppKitHybridConformance" "$OUT_DIR/run-assets/bundle.lpcss"
APPKIT_PASS_COUNT="$(grep -c '^PASS: ' "$OUT_DIR/logs/appkit-run.log" || true)"
if ! grep -q '^ALL_APPKIT_CONFORMANCE_CHECKS_PASSED$' "$OUT_DIR/logs/appkit-run.log"; then
  echo "FAIL: missing ALL_APPKIT_CONFORMANCE_CHECKS_PASSED marker in $OUT_DIR/logs/appkit-run.log" >&2
  exit 1
fi
echo "APPKIT PASS VERIFIED: $APPKIT_PASS_COUNT PASS lines + completion marker"

IOS_BIN_PRE_SHA=""
IOS_BIN_SHA=""
IOS_SDK=""
if [[ "$BUILD_IOS_APP" == "1" ]]; then
  [[ -f "$IOS_FW_ARCHIVE" && -d "$IOS_LEAN_RUNTIME" && -f "$IOS_INFO_PLIST" && -f "$IOS_APP_JSON" ]] || {
    echo "missing required --ios-app inputs (--ios-fw-archive, --ios-lean-runtime, --ios-info-plist, --ios-app-json)" >&2
    usage
  }
  verify_sha "$IOS_FW_ARCHIVE" "$EXPECT_FW_IOS_SHA" "fw-ios.a"

  echo "=== Verifying iOS Simulator framework archive Mach-O x86_64 IOSSIMULATOR + bijection ==="
  IOS_VERIFY_ARGS=(verify-archive --archive "$IOS_FW_ARCHIVE" --platform ios-sim --json-out "$OUT_DIR/logs/fw-ios-verify.json")
  if [[ -n "$CLOSURE_RECEIPT" ]]; then
    IOS_VERIFY_ARGS+=(--closure-receipt "$CLOSURE_RECEIPT")
  fi
  if [[ "$REQUIRE_221_BIJECTION" == "1" ]]; then
    IOS_VERIFY_ARGS+=(--expected-members 221 --require-bijection)
  fi
  python3 "$VERIFIER" "${IOS_VERIFY_ARGS[@]}"

  echo "=== Verifying separated iOS Simulator Lean 4.35.0 platform runtime archives ==="
  for rtlib in libStd_ios.a libInit_ios.a libleanrt_ios.a libuv.a; do
    python3 "$VERIFIER" verify-archive \
      --archive "$IOS_LEAN_RUNTIME/$rtlib" \
      --platform ios-sim \
      --allow-duplicate-basenames \
      --json-out "$OUT_DIR/logs/rt-ios-${rtlib}.json" >/dev/null
    pin_sha="$(lookup_pinned_rt_sha "ios/$rtlib")"
    verify_sha "$IOS_LEAN_RUNTIME/$rtlib" "$pin_sha" "ios-runtime/$rtlib"
  done

  check_resources_wave "ios-compile"
  IOS_SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
  IOS_TARGET="x86_64-apple-ios17.0-simulator"
  mkdir -p "$OUT_DIR/obj-ios" "$OUT_DIR/app/AppleHybridConformance.app"

  echo "=== Compiling fresh CLakeportLP2 C sources + ABI5 bridge for $IOS_TARGET (bounded watchdog) ==="
  IOS_C_OBJS=()
  for cfile in \
    "$PKG_DIR/Sources/CLakeportLP2/native_instance.c" \
    "$PKG_DIR/Sources/CLakeportLP2/native_model.c" \
    "$PKG_DIR/Sources/CLakeportLP2/shared/"*.c; do
    base="$(basename "$cfile" .c)"
    obj="$OUT_DIR/obj-ios/c_${base}.o"
    run_bounded_step "ios-clang-c-${base}" 300 \
      "$OUT_DIR/logs/ios-clang-c-${base}.stdout.log" \
      "$OUT_DIR/logs/ios-clang-c-${base}.stderr.log" \
      -- clang -target "$IOS_TARGET" -isysroot "$IOS_SDK" \
        -std=c11 -D_DARWIN_C_SOURCE=1 -Wall -Wextra -Werror -O2 \
        -I"$PKG_DIR/Sources/CLakeportLP2/include" \
        -I"$PKG_DIR/Sources/CLakeportLP2/shared" \
        -c "$cfile" -o "$obj"
    IOS_C_OBJS+=("$obj")
  done
  run_bounded_step "ios-clang-runtime" 300 \
    "$OUT_DIR/logs/ios-clang-runtime.stdout.log" \
    "$OUT_DIR/logs/ios-clang-runtime.stderr.log" \
    -- clang -target "$IOS_TARGET" -isysroot "$IOS_SDK" \
      -std=c11 -D_DARWIN_C_SOURCE=1 -Wall -Wextra -Wno-unused-function -O2 \
      -I"$HOST_DIR" -I"$IOS_LEAN_RUNTIME/include" -DLP_ROOT_INIT=initialize_LakeportAppRoot \
      -c "$HOST_DIR/lakeport_runtime.c" -o "$OUT_DIR/obj-ios/lakeport_runtime.ios.o"
  run_bounded_step "ios-clang-module" 300 \
    "$OUT_DIR/logs/ios-clang-module.stdout.log" \
    "$OUT_DIR/logs/ios-clang-module.stderr.log" \
    -- clang -target "$IOS_TARGET" -isysroot "$IOS_SDK" \
      -std=c11 -D_DARWIN_C_SOURCE=1 -Wall -Wextra -Werror -O2 \
      -I"$IOS_LEAN_RUNTIME/include" \
      -c "$DEV_DIR/runtime_module.c" -o "$OUT_DIR/obj-ios/runtime_module.ios.o"
  IOS_C_OBJS+=("$OUT_DIR/obj-ios/lakeport_runtime.ios.o" "$OUT_DIR/obj-ios/runtime_module.ios.o")

  echo "=== Compiling verified App.c & LakeportAppRoot.c for $IOS_TARGET (bounded watchdog) ==="
  run_bounded_step "ios-clang-app" 300 \
    "$OUT_DIR/logs/ios-clang-app.stdout.log" \
    "$OUT_DIR/logs/ios-clang-app.stderr.log" \
    -- clang -target "$IOS_TARGET" -isysroot "$IOS_SDK" -O2 \
      -Wno-unused-command-line-argument -Wno-incompatible-pointer-types \
      -I"$IOS_LEAN_RUNTIME/include" -I"$PKG_DIR/Sources/CLakeportLP2/include" \
      -c "$APP_C" -o "$OUT_DIR/obj-ios/App.ios.o"
  run_bounded_step "ios-clang-root" 300 \
    "$OUT_DIR/logs/ios-clang-root.stdout.log" \
    "$OUT_DIR/logs/ios-clang-root.stderr.log" \
    -- clang -target "$IOS_TARGET" -isysroot "$IOS_SDK" -O2 \
      -Wno-unused-command-line-argument -Wno-incompatible-pointer-types \
      -I"$IOS_LEAN_RUNTIME/include" -I"$PKG_DIR/Sources/CLakeportLP2/include" \
      -c "$ROOT_C" -o "$OUT_DIR/obj-ios/LakeportAppRoot.ios.o"

  echo "=== Compiling & linking fresh LakeportIOS + AppShell + ConformanceBadgePlugin (-j $JOBS, NO secondary libComponentEntry2Closure_ios.a, bounded watchdog) ==="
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
  run_bounded_step "ios-swiftc" 600 \
    "$OUT_DIR/logs/ios-compile.stdout.log" \
    "$OUT_DIR/logs/ios-compile.stderr.log" \
    -- swiftc -j "$JOBS" -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
      -target "$IOS_TARGET" -sdk "$IOS_SDK" -DLAKEPORT_HAS_AUTOLINK_PLUGINS \
      -I "$PKG_DIR/Sources/CLakeportLP2/include" \
      "${SWIFT_SOURCES[@]}" \
      "${IOS_C_OBJS[@]}" \
      "$OUT_DIR/obj-ios/App.ios.o" \
      "$OUT_DIR/obj-ios/LakeportAppRoot.ios.o" \
      "$IOS_FW_ARCHIVE" \
      "$IOS_LEAN_RUNTIME/libStd_ios.a" \
      "$IOS_LEAN_RUNTIME/libInit_ios.a" \
      "$IOS_LEAN_RUNTIME/libleanrt_ios.a" \
      "$IOS_LEAN_RUNTIME/libuv.a" \
      -Xlinker -map -Xlinker "$OUT_DIR/logs/ios-link.map" \
      -framework UIKit -framework CoreText -framework CoreGraphics -framework ImageIO -framework QuartzCore \
      -lc++ -lpthread -lm -liconv -lz \
      -o "$IOS_APP_BIN"

  echo "=== Capturing raw nm -gU and otool -tV disassembly for AppleHybridConformance.app ==="
  run_bounded_step "ios-nm" 180 \
    "$OUT_DIR/logs/ios-symbols.txt" \
    "$OUT_DIR/logs/ios-nm.stderr.log" \
    -- nm -gU "$IOS_APP_BIN"
  run_bounded_step "ios-otool" 300 \
    "$OUT_DIR/logs/ios-disasm.txt" \
    "$OUT_DIR/logs/ios-otool.stderr.log" \
    -- otool -tV "$IOS_APP_BIN"
  python3 "$VERIFIER" verify-linked-binary \
    --binary "$IOS_APP_BIN" \
    --platform ios-sim \
    --label ios \
    --link-map "$OUT_DIR/logs/ios-link.map" \
    --expected-fw-archive "$IOS_FW_ARCHIVE" \
    --symbols-file "$OUT_DIR/logs/ios-symbols.txt" \
    --disasm-file "$OUT_DIR/logs/ios-disasm.txt" \
    --json-out "$OUT_DIR/logs/ios-link-proof.json"

  cp "$IOS_INFO_PLIST" "$OUT_DIR/app/AppleHybridConformance.app/Info.plist"
  cp "$IOS_APP_JSON" "$OUT_DIR/app/AppleHybridConformance.app/lakeport-app.json"
  cp "$LPCSS" "$OUT_DIR/app/AppleHybridConformance.app/bundle.lpcss"
  if [[ -d "$SRC_FONTS" ]]; then
    rm -rf "$OUT_DIR/app/AppleHybridConformance.app/fonts"
    cp -R "$SRC_FONTS" "$OUT_DIR/app/AppleHybridConformance.app/fonts"
  fi
  IOS_BIN_PRE_SHA="$(sha256_file "$IOS_APP_BIN")"
  codesign --force --sign - "$OUT_DIR/app/AppleHybridConformance.app"
  IOS_BIN_SHA="$(sha256_file "$IOS_APP_BIN")"
  echo "IOS APP SIGNED (ad-hoc, not production authority): pre_codesign=$IOS_BIN_PRE_SHA post_codesign=$IOS_BIN_SHA"
fi

# 6. Write machine-readable receipt.json with strict fresh vs reused separation & full retained artifact hashes
python3 - "$OUT_DIR" "$APP_C" "$ROOT_C" "$FW_ARCHIVE" "$LEAN_RUNTIME" "$LPCSS" \
  "${IOS_FW_ARCHIVE:-}" "${IOS_LEAN_RUNTIME:-}" "${IOS_BIN_PRE_SHA:-}" "${IOS_BIN_SHA:-}" \
  "${CLOSURE_RECEIPT:-}" "$JOBS" "$MACOS_SDK" "${IOS_SDK:-}" \
  "${IOS_INFO_PLIST:-}" "${IOS_APP_JSON:-}" "$RSS_LIMIT_MIB" <<'PY'
import hashlib, json, pathlib, subprocess, sys

out = pathlib.Path(sys.argv[1])
(
    app_c, root_c, fw_mac, rt_mac, lpcss, fw_ios, rt_ios, ios_pre, ios_post,
    closure_rec, jobs, macos_sdk, ios_sdk, ios_plist, ios_app_json, rss_limit_mib
) = sys.argv[2:]

def h(p):
    fp = pathlib.Path(p) if p else None
    if not fp or not fp.is_file():
        return None
    digest = hashlib.sha256()
    with fp.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()

def file_record(p):
    fp = pathlib.Path(p) if p else None
    if not fp or not fp.is_file():
        return None
    return {"path": str(fp), "bytes": fp.stat().st_size, "sha256": h(fp)}

def load_json(p):
    fp = pathlib.Path(p)
    return json.loads(fp.read_text()) if fp.is_file() else None

def tool_info(name):
    try:
        path = subprocess.check_output(["xcrun", "--find", name], text=True).strip()
    except Exception:
        try:
            path = subprocess.check_output(["which", name], text=True).strip()
        except Exception:
            return None
    return {"path": path, "sha256": h(path)}

def hash_headers(rt_dir):
    if not rt_dir:
        return None
    inc = pathlib.Path(rt_dir) / "include"
    if not inc.is_dir():
        return None
    return {str(p.relative_to(inc)): h(p) for p in sorted(inc.rglob("*")) if p.is_file()}

def hash_rt_libs(rt_dir, names):
    if not rt_dir:
        return None
    d = pathlib.Path(rt_dir)
    return {name: file_record(d / name) for name in names}

def parse_run_log(path, marker_prefix):
    fp = pathlib.Path(path)
    if not fp.is_file():
        return None
    lines = fp.read_text(errors="replace").splitlines()
    pass_count = sum(1 for ln in lines if ln.startswith("PASS: "))
    markers = [ln for ln in lines if ln.startswith(marker_prefix)]
    return {
        "log": file_record(fp),
        "passCount": pass_count,
        "completionMarkerFound": bool(markers),
        "completionMarkerLine": markers[-1] if markers else None,
    }

compiled_objs = {}
for sub in ("obj", "obj-ios"):
    d = out / sub
    if d.is_dir():
        for op in sorted(d.glob("*.o")):
            compiled_objs[f"{sub}/{op.name}"] = file_record(op)

watchdog_steps = {}
for wp in sorted((out / "logs").glob("watchdog-*.json")):
    watchdog_steps[wp.stem[len("watchdog-"):]] = load_json(wp)

post_link_artifacts = {}
for rel in (
    "logs/appkit-link.map",
    "logs/appkit-symbols.txt",
    "logs/appkit-disasm.txt",
    "logs/appkit-link-proof.json",
    "logs/ios-link.map",
    "logs/ios-symbols.txt",
    "logs/ios-disasm.txt",
    "logs/ios-link-proof.json",
    "logs/swift-build.stdout.log",
    "logs/swift-build.stderr.log",
    "logs/unit-compile.stdout.log",
    "logs/unit-compile.stderr.log",
    "logs/unit-run.log",
    "logs/unit-run.stderr.log",
    "logs/appkit-compile.stdout.log",
    "logs/appkit-compile.stderr.log",
    "logs/appkit-run.log",
    "logs/appkit-run.stderr.log",
    "logs/ios-compile.stdout.log",
    "logs/ios-compile.stderr.log",
):
    rec = file_record(out / rel)
    if rec is not None:
        post_link_artifacts[rel] = rec

fw_mac_ver = load_json(out / "logs/fw-macos-verify.json")
fw_ios_ver = load_json(out / "logs/fw-ios-verify.json")
appkit_proof = load_json(out / "logs/appkit-link-proof.json")
ios_proof = load_json(out / "logs/ios-link-proof.json")
clang_ver = subprocess.check_output(["clang", "--version"], text=True).splitlines()[0]

receipt = {
    "schema": "lakeport.apple-conformance-receipt/3",
    "xcode": subprocess.check_output(["xcodebuild", "-version"], text=True).strip(),
    "swift": subprocess.check_output(["swift", "--version"], text=True).splitlines()[0],
    "clang": clang_ver,
    "jobs": int(jobs),
    "rssLimitMiB": float(rss_limit_mib),
    "tools": {
        "clang": tool_info("clang"),
        "swiftc": tool_info("swiftc"),
        "swift": tool_info("swift"),
        "nm": tool_info("nm"),
        "otool": tool_info("otool"),
        "codesign": tool_info("codesign"),
        "macosSDK": macos_sdk,
        "iosSDK": ios_sdk or None,
        "compilerFlags": {
            "swift": ["-j", str(jobs), "-parse-as-library", "-swift-version", "6", "-strict-concurrency=complete", "-warnings-as-errors"],
            "cHostStrict": ["-O2", "-std=c11", "-D_DARWIN_C_SOURCE=1", "-Wall", "-Wextra", "-Werror"],
            "cRuntime": ["-O2", "-std=c11", "-D_DARWIN_C_SOURCE=1", "-Wall", "-Wextra", "-Wno-unused-function"],
            "cGeneratedApp": ["-O2", "-Wno-unused-command-line-argument", "-Wno-incompatible-pointer-types"],
        },
    },
    "freshHostSources": {
        "packageSourcesManifestSHA256": h(out / "fresh-sources-sha256.json"),
        "canonicalSharedCManifestSHA256": h(out / "canonical-shared-c-sha256.json"),
        "canonicalSharedC": load_json(out / "canonical-shared-c-sha256.json"),
    },
    "freshFrameworkArchives": {
        "closureReceiptSHA256": h(closure_rec),
        "macos": {
            "path": fw_mac,
            "sha256": h(fw_mac),
            "bytes": pathlib.Path(fw_mac).stat().st_size if pathlib.Path(fw_mac).is_file() else None,
            "memberCount": fw_mac_ver["member_count"] if fw_mac_ver else None,
            "arch": fw_mac_ver["arch"] if fw_mac_ver else None,
            "platform": fw_mac_ver["platform"] if fw_mac_ver else None,
            "minosVersions": fw_mac_ver["minos_versions"] if fw_mac_ver else None,
            "exactBijection": fw_mac_ver["bijection"]["exact_bijection"] if (fw_mac_ver and fw_mac_ver.get("bijection")) else None,
        },
        "iosSimulator": {
            "path": fw_ios or None,
            "sha256": h(fw_ios),
            "bytes": pathlib.Path(fw_ios).stat().st_size if fw_ios and pathlib.Path(fw_ios).is_file() else None,
            "memberCount": fw_ios_ver["member_count"] if fw_ios_ver else None,
            "arch": fw_ios_ver["arch"] if fw_ios_ver else None,
            "platform": fw_ios_ver["platform"] if fw_ios_ver else None,
            "minosVersions": fw_ios_ver["minos_versions"] if fw_ios_ver else None,
            "exactBijection": fw_ios_ver["bijection"]["exact_bijection"] if (fw_ios_ver and fw_ios_ver.get("bijection")) else None,
        } if fw_ios else None,
    },
    "reusedAppFixtureInputs": {
        "provenanceNote": "Explicitly reused older 219-era generated fixture C & CSS; NOT fresh Lean app re-emission",
        "App.c": file_record(app_c),
        "LakeportAppRoot.c": file_record(root_c),
        "bundle.lpcss": file_record(lpcss),
        "Info.plist": file_record(ios_plist),
        "lakeport-app.json": file_record(ios_app_json),
    },
    "reusedPlatformRuntimeArchives": {
        "secondaryFrameworkArchiveLinked": False,
        "macos": {
            "runtimeDir": rt_mac,
            "headersSHA256": hash_headers(rt_mac),
            "archives": hash_rt_libs(rt_mac, ["libStd_macos.a", "libInit_macos.a", "libleanrt_macos.a", "libuv.a"]),
        },
        "iosSimulator": {
            "runtimeDir": rt_ios,
            "headersSHA256": hash_headers(rt_ios),
            "archives": hash_rt_libs(rt_ios, ["libStd_ios.a", "libInit_ios.a", "libleanrt_ios.a", "libuv.a"]),
        } if rt_ios else None,
    },
    "compiledObjects": compiled_objs,
    "postLinkArtifacts": post_link_artifacts,
    "postLinkProof": {
        "appkit": appkit_proof,
        "iosSimulator": ios_proof,
    },
    "testResults": {
        "unit": parse_run_log(out / "logs/unit-run.log", "ALL_UNIT_REGRESSION_CHECKS_PASSED"),
        "appkit": parse_run_log(out / "logs/appkit-run.log", "ALL_APPKIT_CONFORMANCE_CHECKS_PASSED"),
    },
    "builtOutputs": {
        "AppleHybridUnitRegression": file_record(out / "AppleHybridUnitRegression"),
        "AppleAppKitHybridConformance": file_record(out / "AppleAppKitHybridConformance"),
        "AppleHybridConformance.app/AppleHybridConformance_preCodesign": ios_pre or None,
        "AppleHybridConformance.app/AppleHybridConformance_postCodesign": file_record(out / "app/AppleHybridConformance.app/AppleHybridConformance"),
        "codesignAuthority": "ad-hoc (codesign --sign -; NOT production signing authority)" if ios_post else None,
    },
    "resourceTelemetry": {
        "init": load_json(out / "logs/resource-init.json"),
        "swiftBuild": load_json(out / "logs/resource-swift-build.json"),
        "unitCompile": load_json(out / "logs/resource-unit-compile.json"),
        "appkitCompile": load_json(out / "logs/resource-appkit-compile.json"),
        "iosCompile": load_json(out / "logs/resource-ios-compile.json"),
    },
    "watchdogTelemetry": watchdog_steps,
}
(out / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
print("WROTE RECEIPT:", out / "receipt.json")
PY
echo "CONFORMANCE_RUNNER_COMPLETE"
