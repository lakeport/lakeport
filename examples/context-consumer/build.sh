#!/usr/bin/env bash
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
toolchain_dir=/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin
build_dir="${LAKEPORT_CONTEXT_CONSUMER_BUILD:-/home/ubuntu/shm-offload-20261110/lakeport-context-consumer}"
mkdir -p "$build_dir"

"$toolchain_dir/lean" -j1 -c "$build_dir/Main.c" "$source_dir/Main.lean"
"$toolchain_dir/leanc" -O2 -o "$build_dir/context-consumer" "$build_dir/Main.c"
"$toolchain_dir/lean" -j1 -c "$build_dir/Activation.c" "$source_dir/Activation.lean"
"$toolchain_dir/leanc" -O2 -o "$build_dir/context-activation" "$build_dir/Activation.c"
