#!/usr/bin/env bash
# Check an already built task-local tree. No shared-core rebuild or downloads.
set -euo pipefail
context_package=$(cd -- "$(dirname -- "$0")" && pwd)
context_cache=${XDG_CACHE_HOME:-$HOME/.cache}
context_toolchain=${LAKEPORT_TOOLCHAIN:-${LAKEPORT_LEAN_TC:-$(lean --print-prefix 2>/dev/null || echo "$context_cache/lakeport/toolchains/lean-4.35.0")}}
context_build=${LAKEPORT_CONTEXT_BUILD:-$context_cache/lakeport/tasks/lakeport-context-build}
export LEAN_PATH="$context_build/lib/lean"
export LAKEPORT_LEAN="$context_toolchain/bin/lean"
export LAKEPORT_CODEC_OLEAN="$context_build/lib/lean"
export LAKEPORT_OFFLINE_OLEAN="$context_build/lib/lean"
export LAKEPORT_OFFLINE_BIN="$context_build/bin/lakeport-context-offline"
for context_test in CanonTest CodecTest RecordGraphTest OfflineTest; do
  "$LAKEPORT_LEAN" -j1 --run "$context_package/tests/$context_test.lean"
done
for context_test in canon_oracle codec_oracle offline_adversarial; do
  python3 "$context_package/tests/$context_test.py"
done
