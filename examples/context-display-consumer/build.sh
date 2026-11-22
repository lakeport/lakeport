#!/usr/bin/env bash
set -euo pipefail
pkg=$(cd -- "$(dirname -- "$0")" && pwd)
t=/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux
u=/dev/shm/lakeport-context-import/final7
b=${LAKEPORT_DISPLAY_CONSUMER_BUILD:-/dev/shm/lakeport-display-consumer}
mkdir -p "$b/ir" "$b/bin"
export LEAN_PATH="$u/lib/lean"
flock /dev/shm/lakeport-pure-compile.lock "$t/bin/lean" -j1 -c "$b/ir/Main.c" "$pkg/Main.lean"
"$t/bin/leanc" -O2 -c -o "$b/ir/Main.o" "$b/ir/Main.c"
"$t/bin/clang" -o "$b/bin/context-display-consumer" "$u/ir/minimal_init.o" "$b/ir/Main.o" "$u/ir/Bundle.o" "$u/ir/Graph.o" "$u/ir/Record.o" "$u/ir/Codec.o" "$u/ir/Canon.o" "-L$t/lib" "-L$t/lib/lean" -Wl,--gc-sections -Wl,--start-group -lleancpp -lLean -lStd -lInit -lleanrt -Wl,--end-group -Wl,-Bstatic -lc++ -lc++abi -lunwind -Wl,-Bdynamic -lgmp -luv -lssl -lcrypto -ldl -lpthread -lrt -lm
