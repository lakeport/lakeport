#!/usr/bin/env bash
# Sequential local build; no downloads, installation or shared-core rebuild.
set -euo pipefail
context_package=$(cd -- "$(dirname -- "$0")" && pwd)
context_cache=${XDG_CACHE_HOME:-$HOME/.cache}
context_toolchain=${LAKEPORT_TOOLCHAIN:-${LAKEPORT_LEAN_TC:-$(lean --print-prefix 2>/dev/null || echo "$context_cache/lakeport/toolchains/lean-4.35.0")}}
context_build=${LAKEPORT_CONTEXT_BUILD:-$context_cache/lakeport/tasks/lakeport-context-build}
mkdir -p "$context_build/lib/lean/Lakeport/Context" "$context_build/ir" "$context_build/bin"
export LEAN_PATH="$context_build/lib/lean"
cd "$context_package"
context_modules=(Canon Codec Record Graph Bundle Import Export ImportMain ExportMain OfflineMain Cli)
for context_module in "${context_modules[@]}"; do
  "$context_toolchain/bin/lean" -j1 \
    -o "$context_build/lib/lean/Lakeport/Context/$context_module.olean" \
    -c "$context_build/ir/$context_module.c" "Lakeport/Context/$context_module.lean"
  # Canon and graph/codec loops process full artifact and declaration data.
  "$context_toolchain/bin/leanc" -O2 -c \
    -o "$context_build/ir/$context_module.o" "$context_build/ir/$context_module.c"
done
context_base=()
for context_module in Canon Codec Record Graph; do
  context_base+=("$context_build/ir/$context_module.o")
done
"$context_package/scripts/link-offline.sh" "$context_toolchain" "$context_build"
"$context_toolchain/bin/leanc" -O0 -rdynamic -Wl,--no-as-needed -lleanshared \
  "-Wl,-rpath,$context_toolchain/lib/lean" \
  -o "$context_build/bin/lakeport-context-import" \
  "${context_base[@]}" "$context_build/ir/Import.o" "$context_build/ir/ImportMain.o"
"$context_toolchain/bin/leanc" -O0 -rdynamic -Wl,--no-as-needed -lleanshared \
  "-Wl,-rpath,$context_toolchain/lib/lean" \
  -o "$context_build/bin/lakeport-context-export" \
  "${context_base[@]}" "$context_build/ir/Bundle.o" "$context_build/ir/Import.o" "$context_build/ir/Export.o" \
  "$context_build/ir/ExportMain.o"
"$context_toolchain/bin/leanc" -O0 -o "$context_build/bin/lakeport-context" \
  "$context_build/ir/Cli.o"
