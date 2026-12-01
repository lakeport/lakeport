#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERMETIC_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib.sh
source "${LAKEPORT_HERMETIC_LIB:-$HERMETIC_DIR/lib.sh}"

WORK_ARG="${WORK:-}"
TARGET_ARG="${TARGET:-}"
VERSION_ARG="${VERSION:-0.0.0-dev}"
OUT_DIR_ARG="${OUT_DIR:-${OUT:-}}"
NON_HERMETIC="${LAKEPORT_NON_HERMETIC:-0}"
NON_HERMETIC_REASON="${LAKEPORT_NON_HERMETIC_REASON:-}"
RUNTIME_ONLY="${LAKEPORT_RUNTIME_ONLY:-0}"
EMIT_LATEST_ALIAS="${LAKEPORT_EMIT_LATEST_ALIAS:-1}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --work) WORK_ARG="${2:?missing --work}"; shift 2 ;;
    --work=*) WORK_ARG="${1#*=}"; shift ;;
    --target) TARGET_ARG="${2:?missing --target}"; shift 2 ;;
    --target=*) TARGET_ARG="${1#*=}"; shift ;;
    --version) VERSION_ARG="${2:?missing --version}"; shift 2 ;;
    --version=*) VERSION_ARG="${1#*=}"; shift ;;
    --out) OUT_DIR_ARG="${2:?missing --out}"; shift 2 ;;
    --out=*) OUT_DIR_ARG="${1#*=}"; shift ;;
    --runtime-only) RUNTIME_ONLY=1; shift ;;
    --non-hermetic) NON_HERMETIC=1; shift ;;
    --help|-h)
      echo "Usage: stages/70-bundle.sh --work <dir> --target <target> --version <ver> [--out <dir>]"
      exit 0
      ;;
    *) echo "70-bundle.sh: unknown option '$1'" >&2; exit 2 ;;
  esac
done

if [[ -z "$WORK_ARG" || -z "$TARGET_ARG" ]]; then
  echo "70-bundle.sh: --work and --target (or WORK/TARGET env) are required" >&2
  exit 2
fi

hermetic_init "$WORK_ARG" "$TARGET_ARG"

WEBRT_OUT="$(stage_out_of 20-webrt)"
CLOSURE_OUT="$(stage_out_of 50-closure)"
EM_OUT="$(stage_out_of 60-em-cache)"

CLI_OUT=""
if [[ "$RUNTIME_ONLY" != "1" ]]; then
  CLI_OUT="$(stage_out_of 40-cli)"
fi

ANDROID_OUT=""
if ANDROID_OUT_TRY="$(stage_out_of 30-android-runtime 2>/dev/null)"; then
  ANDROID_OUT="$ANDROID_OUT_TRY"
fi

APPLE_OUT=""
if APPLE_OUT_TRY="$(stage_out_of 35-apple-runtime 2>/dev/null)"; then
  APPLE_OUT="$APPLE_OUT_TRY"
fi

STAGE_INPUTS=(
  "$WORK/stages/20-webrt/receipt.json"
  "$WORK/stages/50-closure/receipt.json"
  "$WORK/stages/60-em-cache/receipt.json"
  "$HERMETIC_ROOT/scripts/release/hermetic/bundle.py"
  "$HERMETIC_ROOT/packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json"
)
if [[ -n "$CLI_OUT" ]]; then
  STAGE_INPUTS+=("$WORK/stages/40-cli/receipt.json")
fi
if [[ -n "$ANDROID_OUT" && -f "$WORK/stages/30-android-runtime/receipt.json" ]]; then
  STAGE_INPUTS+=("$WORK/stages/30-android-runtime/receipt.json")
fi
if [[ -n "$APPLE_OUT" && -f "$WORK/stages/35-apple-runtime/receipt.json" ]]; then
  STAGE_INPUTS+=("$WORK/stages/35-apple-runtime/receipt.json")
fi
if [[ -f "$WORK/stages/65-sdk-cache/receipt.json" ]]; then
  STAGE_INPUTS+=("$WORK/stages/65-sdk-cache/receipt.json")
fi
LOCK_FILE="${LAKEPORT_INPUT_LOCK:-$HERMETIC_ROOT/packages/lakeport-cli/release-inputs.lock.json}"
if [[ -f "$LOCK_FILE" ]]; then
  STAGE_INPUTS+=("$LOCK_FILE")
fi
stage_input "${STAGE_INPUTS[@]}"

rc=0
stage_begin 70-bundle || rc=$?
if [[ "$rc" -eq 10 ]]; then
  if [[ -n "$OUT_DIR_ARG" ]]; then
    mkdir -p "$OUT_DIR_ARG"
    cp -f "$STAGE_OUT"/* "$OUT_DIR_ARG/"
  fi
  exit 0
elif [[ "$rc" -ne 0 ]]; then
  exit "$rc"
fi

STD_ARCHIVE="$WEBRT_OUT/webrt/std/libStd.a"
if [[ ! -f "$STD_ARCHIVE" && -f "$WEBRT_OUT/std/libStd.a" ]]; then
  STD_ARCHIVE="$WEBRT_OUT/std/libStd.a"
fi
WEBRT_DIR="$WEBRT_OUT/webrt"
if [[ ! -d "$WEBRT_DIR/build" && -d "$WEBRT_OUT/build" ]]; then
  WEBRT_DIR="$WEBRT_OUT"
fi

BUNDLE_ARGS=(
  --contract "$(_hermetic_to_native_path "$HERMETIC_ROOT/packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json")"
  --version "$VERSION_ARG"
  --target "$TARGET"
  --out-dir "$(_hermetic_to_native_path "$STAGE_OUT")"
  --stage-dir "$(_hermetic_to_native_path "$STAGE_DIR/staging")"
  --sdk-source-dir "$(_hermetic_to_native_path "$HERMETIC_ROOT")"
  --work-dir "$(_hermetic_to_native_path "$WORK")"
  --closure-dir "$(_hermetic_to_native_path "$CLOSURE_OUT/closure")"
  --std-archive "$(_hermetic_to_native_path "$STD_ARCHIVE")"
  --webrt-dir "$(_hermetic_to_native_path "$WEBRT_DIR")"
  --em-cache-dir "$(_hermetic_to_native_path "$EM_OUT/em-cache")"
  --source-date-epoch "${SOURCE_DATE_EPOCH:-1767225600}"
)

if [[ -f "$LOCK_FILE" ]]; then
  BUNDLE_ARGS+=(--input-lock "$(_hermetic_to_native_path "$LOCK_FILE")")
fi
SDKC_OUT=""
if SDKC_TRY="$(stage_out_of 65-sdk-cache 2>/dev/null)"; then
  SDKC_OUT="$SDKC_TRY"
fi
if [[ -n "$SDKC_OUT" && -d "$SDKC_OUT/sdk-cache" ]]; then
  BUNDLE_ARGS+=(--sdk-cache-dir "$SDKC_OUT/sdk-cache")
fi
if [[ "$RUNTIME_ONLY" == "1" ]]; then
  BUNDLE_ARGS+=(--runtime-only)
else
  BUNDLE_ARGS+=(--cli-bin-dir "$(_hermetic_to_native_path "$CLI_OUT/bin")")
  if [[ -d "$CLI_OUT/lib" ]]; then
    BUNDLE_ARGS+=(--cli-lib-dir "$(_hermetic_to_native_path "$CLI_OUT/lib")")
  fi
fi
if [[ -n "$ANDROID_OUT" && -d "$ANDROID_OUT/android" ]]; then
  BUNDLE_ARGS+=(--android-runtime-dir "$(_hermetic_to_native_path "$ANDROID_OUT/android")")
fi
if [[ -d "$CLOSURE_OUT/android" ]]; then
  BUNDLE_ARGS+=(--android-framework-dir "$(_hermetic_to_native_path "$CLOSURE_OUT/android")")
fi
if [[ -n "$APPLE_OUT" && -d "$APPLE_OUT/apple" ]]; then
  BUNDLE_ARGS+=(--apple-runtime-dir "$(_hermetic_to_native_path "$APPLE_OUT/apple")")
fi
if [[ -d "$CLOSURE_OUT/apple" ]]; then
  BUNDLE_ARGS+=(--apple-framework-dir "$(_hermetic_to_native_path "$CLOSURE_OUT/apple")")
fi
if [[ -d "$CLOSURE_OUT/windows" ]]; then
  BUNDLE_ARGS+=(--windows-closure-dir "$(_hermetic_to_native_path "$CLOSURE_OUT/windows")")
fi
if [[ "$EMIT_LATEST_ALIAS" == "1" ]]; then
  BUNDLE_ARGS+=(--emit-latest-alias)
fi
if [[ "$NON_HERMETIC" == "1" ]]; then
  BUNDLE_ARGS+=(--non-hermetic)
  if [[ -n "$NON_HERMETIC_REASON" ]]; then
    BUNDLE_ARGS+=(--non-hermetic-reason "$NON_HERMETIC_REASON")
  fi
fi

if ! run_clean "$HERMETIC_PYTHON" -I "$(_hermetic_to_native_path "$HERMETIC_ROOT/scripts/release/hermetic/bundle.py")" "${BUNDLE_ARGS[@]}"; then
  stage_end failed "bundle.py packaging failed"
  exit 1
fi

# Clean staging scratch directory after archives are written
rm -rf "$STAGE_DIR/staging"

# Copy final release artifacts to --out if provided
if [[ -n "$OUT_DIR_ARG" ]]; then
  mkdir -p "$OUT_DIR_ARG"
  cp -f "$STAGE_OUT"/* "$OUT_DIR_ARG/"
fi

stage_end passed "packaged deterministic runtime bundle v3 and self-contained CLI archive for $TARGET ($VERSION_ARG)"
