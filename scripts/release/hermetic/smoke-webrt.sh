#!/usr/bin/env bash
# Runnable smoke test for stage 20-webrt outputs:
# Compiles and executes probe.c (Unicode A λ 🙂 + empty List.nil scalar check)
# against the freshly built Wasm runtime archives under node.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/release/hermetic/lib.sh
source "$SCRIPT_DIR/lib.sh"

WORK="${1:-${WORK:-}}"
TARGET="${2:-${TARGET:-linux-x64}}"
if [[ -z "$WORK" ]]; then
  echo "usage: smoke-webrt.sh <work> [target]" >&2
  exit 2
fi
hermetic_init "$WORK" "$TARGET"

TC_OUT="$(stage_out_of 10-toolchains)"
WEBRT_OUT="$(stage_out_of 20-webrt)"
EMSDK_DIR="$TC_OUT/emsdk"
EM_BIN="$EMSDK_DIR/upstream/emscripten"
EM_LLVM="$EMSDK_DIR/upstream/bin"
WEBRT_BUILD="$WEBRT_OUT/webrt/build"
STD_A="$WEBRT_OUT/webrt/std/libStd.a"

SMOKE_DIR="$WORK/tmp/smoke-webrt"
rm -rf "$SMOKE_DIR"
mkdir -p "$SMOKE_DIR/em-cache"

cat > "$SMOKE_DIR/probe.c" <<'EOF'
#include <lean/lean.h>
#include <assert.h>
#include <stdio.h>
extern void lean_initialize_runtime_module(void);
int main(void) {
  lean_initialize_runtime_module();
  lean_object *s = lean_mk_string("A\xce\xbb\xf0\x9f\x99\x82");
  lean_object *xs = lean_string_data(s), *p = xs;
  unsigned expected[] = {65, 955, 128578};
  for (unsigned i = 0; i < 3; i++) {
    assert(!lean_is_scalar(p));
    assert(lean_unbox_uint32(lean_ctor_get(p, 0)) == expected[i]);
    p = lean_ctor_get(p, 1);
  }
  assert(lean_is_scalar(p));
  assert(lean_unbox(p) == 0);
  lean_dec(xs);
  lean_object *empty = lean_string_data(lean_mk_string(""));
  assert(lean_is_scalar(empty));
  assert(lean_unbox(empty) == 0);
  printf("webrt-smoke: PASS Unicode A/lambda/emoji + empty List.nil scalar\n");
  return 0;
}
EOF

export HERMETIC_PINNED_PATH="$EM_BIN:$EM_LLVM"
echo "smoke-webrt: linking probe.c against libInit.a, libStd.a, libleanrt.a, libuv.a..." >&2
with_compile_locks run_clean \
  EM_CONFIG="$EMSDK_DIR/.emscripten" EM_CACHE="$SMOKE_DIR/em-cache" EM_TMPDIR="$TMPDIR" EMCC_CORES="${JOBS:-2}" \
  "$EM_BIN/emcc" -O2 -fwasm-exceptions \
    -I"$WEBRT_BUILD/include" \
    "$SMOKE_DIR/probe.c" \
    "$WEBRT_BUILD/init/libInit.a" \
    "$STD_A" \
    "$WEBRT_BUILD/leanrt/libleanrt.a" \
    "$WEBRT_BUILD/libuv/libuv.a" \
    -sENVIRONMENT=node -sSINGLE_FILE=1 -sEXIT_RUNTIME=1 \
    -o "$SMOKE_DIR/probe.js"

NODE_BIN=""
for p in /usr/bin/node /usr/local/bin/node /opt/homebrew/bin/node; do
  if [[ -x "$p" ]]; then NODE_BIN="$p"; break; fi
done
if [[ -z "$NODE_BIN" ]]; then
  echo "smoke-webrt.sh: node not found" >&2
  exit 1
fi

echo "smoke-webrt: running probe.js under $NODE_BIN..." >&2
run_clean "$NODE_BIN" "$SMOKE_DIR/probe.js"
rm -rf "$SMOKE_DIR"
