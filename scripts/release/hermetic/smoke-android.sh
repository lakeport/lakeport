#!/usr/bin/env bash
# Runnable smoke test for stage 30-android-runtime outputs:
# Compiles Transition.lean with the pinned Lean compiler, links the Transition
# native driver against the freshly built Android x86_64 (and arm64-v8a) archives,
# and inspects the resulting ELF executables with NDK llvm-readelf -h.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/release/hermetic/lib.sh
source "$SCRIPT_DIR/lib.sh"

WORK="${1:-${WORK:-}}"
TARGET="${2:-${TARGET:-linux-x64}}"
if [[ -z "$WORK" ]]; then
  echo "usage: smoke-android.sh <work> [target]" >&2
  exit 2
fi
hermetic_init "$WORK" "$TARGET"

TC_OUT="$(stage_out_of 10-toolchains)"
ANDROID_OUT="$(stage_out_of 30-android-runtime)"
TC="$TC_OUT/lean"
NDK="$TC_OUT/ndk"
PREBUILT="$(lock_get "inputs.android-ndk.hosts.$TARGET.prebuilt")"
NDK_LLVM="$NDK/toolchains/llvm/prebuilt/$PREBUILT/bin"

SMOKE_DIR="$WORK/tmp/smoke-android"
rm -rf "$SMOKE_DIR"
mkdir -p "$SMOKE_DIR"

cat > "$SMOKE_DIR/Transition.lean" <<'EOF'
/-- Bounded pure native ABI probe; UInt32 arithmetic wraps modulo 2^32. -/
@[export lakeport_native_transition]
def nativeTransition (state event : UInt32) : UInt32 := state + event
EOF

cat > "$SMOKE_DIR/driver.c" <<'EOF'
#include <lean/lean.h>
#include <stdint.h>
#include <stdio.h>
extern void lean_initialize_runtime_module(void);
extern uint32_t lakeport_native_transition(uint32_t, uint32_t);
extern lean_object *initialize_Transition(uint8_t);
int main(void) {
  lean_initialize_runtime_module();
  lean_object *initialized = initialize_Transition(1);
  if (lean_io_result_is_error(initialized)) {
    fprintf(stderr, "Lean module initialization failed (IO error)\n");
    lean_dec_ref(initialized);
    return 2;
  }
  lean_dec_ref(initialized);
  lean_object *value = lean_mk_string("native-runtime-linked");
  if (lakeport_native_transition(40, 2) != 42 ||
      lakeport_native_transition(UINT32_MAX, 1) != 0) {
    lean_dec(value);
    return 3;
  }
  printf("%s: 40+2=42; uint32-wrap=0\n", lean_string_cstr(value));
  lean_dec(value);
  return 0;
}
EOF

export HERMETIC_PINNED_PATH="$TC/bin:$NDK_LLVM"
_run_android_smoke_build() {
  run_clean "$TC/bin/lean" -j1 --root="$SMOKE_DIR" -c "$SMOKE_DIR/Transition.c" "$SMOKE_DIR/Transition.lean"
  for ABI in x86_64 arm64-v8a; do
    case "$ABI" in
      x86_64)    CXX="x86_64-linux-android24-clang++";  CC="x86_64-linux-android24-clang" ;;
      arm64-v8a) CXX="aarch64-linux-android24-clang++"; CC="aarch64-linux-android24-clang" ;;
    esac
    RT="$ANDROID_OUT/android/$ABI"
    run_clean "$NDK_LLVM/$CC" -O2 -DNDEBUG -fPIC -I"$RT/include" \
      -c "$SMOKE_DIR/Transition.c" -o "$SMOKE_DIR/Transition-$ABI.o"
    run_clean "$NDK_LLVM/$CC" -O2 -DNDEBUG -fPIC -I"$RT/include" \
      -c "$SMOKE_DIR/driver.c" -o "$SMOKE_DIR/driver-$ABI.o"
    run_clean "$NDK_LLVM/$CXX" -O2 -fPIE -pie -static-libstdc++ \
      "$SMOKE_DIR/driver-$ABI.o" "$SMOKE_DIR/Transition-$ABI.o" \
      "$RT/libStd_android.a" "$RT/libInit_android.a" "$RT/libleanrt_android.a" "$RT/libuv.a" \
      -llog -lm -ldl -Wl,--no-undefined \
      -o "$SMOKE_DIR/transition-android-$ABI"
  done
}
with_compile_locks _run_android_smoke_build

for ABI in x86_64 arm64-v8a; do
  case "$ABI" in
    x86_64)    WANT="Advanced Micro Devices X86-64" ;;
    arm64-v8a) WANT="AArch64" ;;
  esac
  echo "=== llvm-readelf -h transition-android-$ABI ==="
  hdr="$(run_clean "$NDK_LLVM/llvm-readelf" -h "$SMOKE_DIR/transition-android-$ABI")"
  printf '%s\n' "$hdr"
  grep -q "$WANT" <<<"$hdr"
done

echo "android-smoke: PASS linked x86_64 and arm64-v8a Transition ELF executables (device execution: unverified)"
rm -rf "$SMOKE_DIR"
