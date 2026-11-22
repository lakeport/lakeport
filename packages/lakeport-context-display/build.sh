#!/usr/bin/env bash
set -euo pipefail
pkg=$(cd -- "$(dirname -- "$0")" && pwd)
cache_root=${LAKEPORT_CACHE_ROOT:-"${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks"}
if [[ -n "${LAKEPORT_TOOLCHAIN:-}" ]]; then
  toolchain="$LAKEPORT_TOOLCHAIN"
elif command -v lean >/dev/null 2>&1; then
  toolchain=$(cd -- "$(dirname -- "$(command -v lean)")/.." && pwd)
else
  toolchain="$HOME/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux"
fi
upstream=${LAKEPORT_CONTEXT_UPSTREAM:-"$cache_root/lakeport-context"}
build=${LAKEPORT_CONTEXT_DISPLAY_BUILD:-"$cache_root/lakeport-context-display"}
lockfile=${LAKEPORT_COMPILE_LOCK:-"$build/compile.lock"}
mkdir -p "$build/lib/lean/Lakeport/ContextDisplay" "$build/ir" "$build/bin"
if [[ -d "$upstream/lib/lean/Lakeport/Context" ]]; then
  ln -sfn "$upstream/lib/lean/Lakeport/Context" "$build/lib/lean/Lakeport/Context"
fi
export LEAN_PATH="$build/lib/lean:$upstream/lib/lean"
cd "$pkg"
for module in View Main; do
  flock "$lockfile" "$toolchain/bin/lean" -j1 -o "$build/lib/lean/Lakeport/ContextDisplay/$module.olean" -c "$build/ir/$module.c" "Lakeport/ContextDisplay/$module.lean"
  "$toolchain/bin/leanc" -O2 -c -o "$build/ir/$module.o" "$build/ir/$module.c"
done
# Reuse accepted read-only startup object; link only offline module closure.
link_display() {
  "$toolchain/bin/clang" -o "$1" "$upstream/ir/minimal_init.o" "$2" \
    "$build/ir/View.o" "$upstream/ir/Bundle.o" "$upstream/ir/Graph.o" \
    "$upstream/ir/Record.o" "$upstream/ir/Codec.o" "$upstream/ir/Canon.o" \
    "-L$toolchain/lib" "-L$toolchain/lib/lean" \
    -Wl,--gc-sections -Wl,--start-group -lleancpp -lLean -lStd -lInit -lleanrt -Wl,--end-group \
    -Wl,-Bstatic -lc++ -lc++abi -lunwind -Wl,-Bdynamic \
    -lgmp -luv -lssl -lcrypto -ldl -lpthread -lrt -lm
}
link_display "$build/bin/context-display" "$build/ir/Main.o"
cd "$pkg/../.."
flock "$lockfile" "$toolchain/bin/lean" -j1 -c "$build/ir/Harness.c" "$pkg/../../examples/context-display/Harness.lean"
"$toolchain/bin/leanc" -O2 -c -o "$build/ir/Harness.o" "$build/ir/Harness.c"
link_display "$build/bin/display-harness" "$build/ir/Harness.o"
