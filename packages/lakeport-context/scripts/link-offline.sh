#!/usr/bin/env bash
# Link the Lean-authored offline CLI without stock lean_initialize's full frontend.
set -euo pipefail
context_toolchain=${1:?usage: link-offline.sh TOOLCHAIN BUILD_DIR}
context_build=${2:?usage: link-offline.sh TOOLCHAIN BUILD_DIR}
context_package=$(cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$context_build/ir" "$context_build/bin"
"$context_toolchain/bin/clang" -O2 -c \
  -o "$context_build/ir/minimal_init.o" "$context_package/scripts/minimal_init.c"
"$context_toolchain/bin/clang" -o "$context_build/bin/lakeport-context-offline" \
  "$context_build/ir/minimal_init.o" \
  "$context_build/ir/Canon.o" "$context_build/ir/Codec.o" \
  "$context_build/ir/Record.o" "$context_build/ir/Graph.o" \
  "$context_build/ir/Bundle.o" "$context_build/ir/OfflineMain.o" \
  "-L$context_toolchain/lib" "-L$context_toolchain/lib/lean" \
  -Wl,--gc-sections -Wl,--start-group \
  -lleancpp -lLean -lStd -lInit -lleanrt -Wl,--end-group \
  -Wl,-Bstatic -lc++ -lc++abi -lunwind -Wl,-Bdynamic \
  -lgmp -luv -lssl -lcrypto -ldl -lpthread -lrt -lm
