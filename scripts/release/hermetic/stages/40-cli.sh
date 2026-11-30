#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERMETIC_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib.sh
source "${LAKEPORT_HERMETIC_LIB:-$HERMETIC_DIR/lib.sh}"

WORK_ARG="${WORK:-}"
TARGET_ARG="${TARGET:-}"
JOBS_ARG="${JOBS:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --work) WORK_ARG="${2:?missing --work}"; shift 2 ;;
    --work=*) WORK_ARG="${1#*=}"; shift ;;
    --target) TARGET_ARG="${2:?missing --target}"; shift 2 ;;
    --target=*) TARGET_ARG="${1#*=}"; shift ;;
    --jobs) JOBS_ARG="${2:?missing --jobs}"; shift 2 ;;
    --jobs=*) JOBS_ARG="${1#*=}"; shift ;;
    --help|-h)
      echo "Usage: stages/40-cli.sh --work <dir> --target <target> [--jobs N]"
      exit 0
      ;;
    *) echo "40-cli.sh: unknown option '$1'" >&2; exit 2 ;;
  esac
done

if [[ -z "$WORK_ARG" || -z "$TARGET_ARG" ]]; then
  echo "40-cli.sh: --work and --target (or WORK/TARGET env) are required" >&2
  exit 2
fi

hermetic_init "$WORK_ARG" "$TARGET_ARG"

TC_OUT="$(stage_out_of 10-toolchains)"
LEAN_TC="$TC_OUT/lean"
if [[ ! -x "$LEAN_TC/bin/lean" && ! -x "$LEAN_TC/bin/lean.exe" ]]; then
  echo "40-cli.sh: stage 10-toolchains lean binary not found under $LEAN_TC" >&2
  exit 1
fi

stage_input \
  "$WORK/stages/10-toolchains/receipt.json" \
  "$HERMETIC_ROOT/packages/lakeport-cli/build.sh" \
  "$HERMETIC_ROOT/packages/lakeport-cli/src" \
  "$HERMETIC_ROOT/packages/lakeport-cli/c" \
  "$HERMETIC_ROOT/packages/lakeport-cli/web-runtime" \
  "$HERMETIC_ROOT/packages/lakeport-cli/templates"

rc=0
stage_begin 40-cli || rc=$?
if [[ "$rc" -eq 10 ]]; then
  exit 0
elif [[ "$rc" -ne 0 ]]; then
  exit "$rc"
fi

EXE_EXT=""
[[ "$TARGET" == win32-* ]] && EXE_EXT=".exe"
CC_BIN="${CC:-cc}"

mkdir -p "$STAGE_OUT/bin" "$STAGE_OUT/lib" "$STAGE_OUT/cli-olean"
CLI_BUILD_DIR="$STAGE_DIR/cli-build"
INIT_BUILD_DIR="$STAGE_DIR/init-build"
CLI_RECEIPT="$STAGE_DIR/cli-build-receipt.json"
rm -rf "$CLI_BUILD_DIR" "$INIT_BUILD_DIR"
mkdir -p "$CLI_BUILD_DIR" "$INIT_BUILD_DIR/LakeportCli"

BUILD_ARGS=()
if [[ -n "$JOBS_ARG" ]]; then
  BUILD_ARGS+=(--jobs "$JOBS_ARG")
fi

# 1. Build bin/lakeport with stage-10 pinned Lean using DAG-parallel build.sh inside one compile lock hold.
if ! with_compile_locks run_clean env \
    "LAKEPORT_LEAN_TC=$LEAN_TC" \
    "LAKEPORT_CLI_BUILD_DIR=$CLI_BUILD_DIR" \
    "LAKEPORT_CLI_TMPDIR=$TMPDIR" \
    "LAKEPORT_CLI_OUT_BIN=$STAGE_OUT/bin/lakeport${EXE_EXT}" \
    "LAKEPORT_CLI_BUILD_RECEIPT=$CLI_RECEIPT" \
    "LAKEPORT_CLI_FORCE_REBUILD=1" \
    "KEEP_BUILD_DIR=1" \
    "CC=$CC_BIN" \
    bash "$HERMETIC_ROOT/packages/lakeport-cli/build.sh" "${BUILD_ARGS[@]}"; then
  stage_end failed "packages/lakeport-cli/build.sh failed"
  exit 1
fi

# Preserve CLI oleans (needed by 50-closure for WasmNatLit --cli-olean)
cp -a "$CLI_BUILD_DIR/olean/." "$STAGE_OUT/cli-olean/"

# 2. Build standalone bin/lakeport-init with stage-10 pinned Lean
printf '%s\n' \
  'import LakeportCli.Init' \
  'def main (args : List String) : IO UInt32 := LakeportCli.Init.run args' \
  > "$INIT_BUILD_DIR/Main.lean"

cp "$CLI_BUILD_DIR/olean/LakeportCli/Init.olean" "$INIT_BUILD_DIR/LakeportCli/Init.olean"
cp "$CLI_BUILD_DIR/c/Init.c" "$INIT_BUILD_DIR/Init.c"
cp "$CLI_BUILD_DIR/obj/Init.o" "$INIT_BUILD_DIR/Init.o"

build_init_helper() {
  run_clean env "LEAN_PATH=$INIT_BUILD_DIR" "LEAN_NUM_THREADS=1" \
    "$LEAN_TC/bin/lean" -j1 --root="$INIT_BUILD_DIR" -c "$INIT_BUILD_DIR/Main.c" "$INIT_BUILD_DIR/Main.lean"
  run_clean "$CC_BIN" -O2 -ffunction-sections -fdata-sections -I"$LEAN_TC/include" \
    -c "$INIT_BUILD_DIR/Main.c" -o "$INIT_BUILD_DIR/Main.o"
  if [[ "$TARGET" == darwin-* ]]; then
    run_clean env "LEAN_CC=$CC_BIN" "$LEAN_TC/bin/leanc" -O2 -Wl,-dead_strip \
      -L"$LEAN_TC/lib" \
      -Wl,-rpath,@loader_path/../lib \
      -o "$STAGE_OUT/bin/lakeport-init${EXE_EXT}" \
      "$INIT_BUILD_DIR/Init.o" "$INIT_BUILD_DIR/Main.o"
  else
    run_clean env "LEAN_CC=$CC_BIN" "$LEAN_TC/bin/leanc" -O2 -Wl,--gc-sections \
      -L"$LEAN_TC/lib" \
      -Wl,-rpath,'$ORIGIN/../lib' \
      -o "$STAGE_OUT/bin/lakeport-init${EXE_EXT}" \
      "$INIT_BUILD_DIR/Init.o" "$INIT_BUILD_DIR/Main.o"
  fi
}

if ! with_compile_locks build_init_helper; then
  stage_end failed "standalone lakeport-init build failed"
  exit 1
fi

if [[ "$TARGET" == darwin-* ]]; then
  strip -x "$STAGE_OUT/bin/lakeport-init${EXE_EXT}" 2>/dev/null || true
else
  strip -s "$STAGE_OUT/bin/lakeport-init${EXE_EXT}" 2>/dev/null || true
fi

# 3. Bundle runtime shared libraries and normalize RPATH (strip build-host toolchain RPATHs)
if [[ "$TARGET" == linux-* ]]; then
  for LIB in libz.so.1 libgcc_s.so.1; do
    SOURCE="$(ldd "$STAGE_OUT/bin/lakeport" | awk -v lib="$LIB" '$1==lib {print $3}')"
    if [[ -n "$SOURCE" && -f "$SOURCE" ]]; then
      cp -L "$SOURCE" "$STAGE_OUT/lib/$LIB"
      chmod 0644 "$STAGE_OUT/lib/$LIB"
    fi
  done
  if command -v patchelf >/dev/null 2>&1; then
    run_clean patchelf --set-rpath '$ORIGIN/../lib' "$STAGE_OUT/bin/lakeport"
    run_clean patchelf --set-rpath '$ORIGIN/../lib' "$STAGE_OUT/bin/lakeport-init"
  fi
elif [[ "$TARGET" == darwin-* ]]; then
  # Copy any @rpath/*.dylib dependencies from stage-10 Lean toolchain into STAGE_OUT/lib
  # and strip build-host toolchain rpaths so installed Mach-O binaries are self-contained.
  for BIN in "$STAGE_OUT/bin/lakeport" "$STAGE_OUT/bin/lakeport-init"; do
    if command -v otool >/dev/null 2>&1; then
      while IFS= read -r dep; do
        [[ -n "$dep" ]] || continue
        rel="${dep#@rpath/}"
        if [[ ! -f "$STAGE_OUT/lib/$rel" ]]; then
          for cand in "$LEAN_TC/lib/lean/$rel" "$LEAN_TC/lib/$rel"; do
            if [[ -f "$cand" ]]; then
              cp -L "$cand" "$STAGE_OUT/lib/$rel"
              chmod 0644 "$STAGE_OUT/lib/$rel"
              break
            fi
          done
        fi
      done < <(otool -L "$BIN" | tail -n +2 | awk '$1 ~ /^@rpath\// {print $1}')
    fi
    if command -v install_name_tool >/dev/null 2>&1; then
      install_name_tool -delete_rpath "$LEAN_TC/lib/lean" "$BIN" 2>/dev/null || true
      install_name_tool -delete_rpath "$LEAN_TC/lib" "$BIN" 2>/dev/null || true
      install_name_tool -add_rpath '@executable_path/../lib' "$BIN" 2>/dev/null || true
    fi
  done
  # Bundle verified standalone zstd helper for darwin-* consumers (stock macOS tar lacks zstd).
  if [[ -n "${HERMETIC_ZSTD:-}" && -x "$HERMETIC_ZSTD" ]]; then
    cp -L "$HERMETIC_ZSTD" "$STAGE_OUT/bin/zstd"
    chmod 0755 "$STAGE_OUT/bin/zstd"
  fi
fi

chmod +x "$STAGE_OUT/bin/lakeport${EXE_EXT}" "$STAGE_OUT/bin/lakeport-init${EXE_EXT}"

if [[ -f "$CLI_RECEIPT" ]]; then
  cp "$CLI_RECEIPT" "$STAGE_OUT/cli-build-receipt.json"
fi
if [[ -f "$CLI_BUILD_DIR/dag-metrics.json" ]]; then
  cp "$CLI_BUILD_DIR/dag-metrics.json" "$STAGE_OUT/dag-metrics.json"
fi

# Clean large intermediate build dirs after copying cli-olean/metrics
rm -rf "$CLI_BUILD_DIR" "$INIT_BUILD_DIR"

stage_end passed "built lakeport and lakeport-init with pinned stage-10 Lean"
