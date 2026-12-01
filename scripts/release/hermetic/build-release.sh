#!/usr/bin/env bash
# Hermetic release pipeline driver (Interface 2).
# Runs stages 00-fetch through 80-audit (or a requested --stages subset).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Preserve real user HOME before lib.sh hermetic_init overrides HOME=$WORK/home
export LAKEPORT_ORIG_HOME="${LAKEPORT_ORIG_HOME:-${HOME:-}}"
# shellcheck source=scripts/release/hermetic/lib.sh
source "$SCRIPT_DIR/lib.sh"

TARGET=""
VERSION="0.0.0-dev"
WORK=""
OUT=""
INPUTS=""
OFFLINE=0
STAGES="00-fetch,10-toolchains,20-webrt,30-android-runtime,35-apple-runtime,40-cli,50-closure,60-em-cache,65-sdk-cache,70-bundle,80-audit"
JOBS="${JOBS:-4}"

usage() {
  cat <<'EOF'
Usage: scripts/release/hermetic/build-release.sh [options]

Options:
  --target <triple>     Target host triple: linux-x64 | linux-arm64 | darwin-arm64 | darwin-x64 | win32-x64
  --version <ver>       Release version string (default: 0.0.0-dev)
  --work <dir>          Disk-backed work directory (required; never /dev/shm)
  --out <dir>           Output directory (default: <work>/out; never /dev/shm)
  --inputs <dir>        Content-addressed input cache (default: ${XDG_CACHE_HOME:-~/.cache}/lakeport/release-inputs)
  --offline             Refuse network downloads; require verified inputs already in --inputs
  --stages <csv>        Comma-separated stages to run (default: 00-fetch..80-audit)
  --jobs <N>            Parallel build jobs (default: 4)
  -h, --help            Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target) TARGET="${2:?missing --target}"; shift 2 ;;
    --target=*) TARGET="${1#*=}"; shift ;;
    --version) VERSION="${2:?missing --version}"; shift 2 ;;
    --version=*) VERSION="${1#*=}"; shift ;;
    --work) WORK="${2:?missing --work}"; shift 2 ;;
    --work=*) WORK="${1#*=}"; shift ;;
    --out) OUT="${2:?missing --out}"; shift 2 ;;
    --out=*) OUT="${1#*=}"; shift ;;
    --inputs) INPUTS="${2:?missing --inputs}"; shift 2 ;;
    --inputs=*) INPUTS="${1#*=}"; shift ;;
    --offline) OFFLINE=1; shift ;;
    --stages) STAGES="${2:?missing --stages}"; shift 2 ;;
    --stages=*) STAGES="${1#*=}"; shift ;;
    --jobs) JOBS="${2:?missing --jobs}"; shift 2 ;;
    --jobs=*) JOBS="${1#*=}"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "build-release.sh: unknown option '$1'" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$TARGET" ]]; then
  RAW_OS="$(uname -s)"
  RAW_ARCH="$(uname -m)"
  case "$RAW_OS" in
    Linux) OS="linux" ;;
    Darwin) OS="darwin" ;;
    MINGW*|MSYS*|CYGWIN*) OS="win32" ;;
    *) echo "build-release.sh: unsupported host OS '$RAW_OS'" >&2; exit 2 ;;
  esac
  case "$RAW_ARCH" in
    x86_64|amd64) ARCH="x64" ;;
    aarch64|arm64) ARCH="arm64" ;;
    *) echo "build-release.sh: unsupported host arch '$RAW_ARCH'" >&2; exit 2 ;;
  esac
  TARGET="${OS}-${ARCH}"
fi

if [[ -z "$WORK" ]]; then
  echo "build-release.sh: --work is required" >&2
  exit 2
fi

if [[ -z "$OUT" ]]; then
  OUT="$WORK/out"
fi
_hermetic_assert_not_dev_shm "--out" "$OUT"
mkdir -p "$OUT"
OUT="$(_hermetic_canonicalize "$OUT")"
_hermetic_assert_not_dev_shm "--out(resolved)" "$OUT"

export OFFLINE JOBS VERSION OUT
export OUT_DIR="$OUT"
if [[ -n "$INPUTS" ]]; then
  export INPUTS
fi
hermetic_init "$WORK" "$TARGET"
# Sanitize PATH so developer tool paths (~/Android/Sdk, ~/.elan/bin, etc.) never leak into stage scripts.
export PATH="/usr/local/bin:/usr/bin:/bin"

IFS=',' read -r -a STAGE_LIST <<< "$STAGES"
for stage in ${STAGE_LIST[@]+"${STAGE_LIST[@]}"}; do
  stage="${stage//[[:space:]]/}"
  [[ -z "$stage" ]] && continue
  stage_script="$HERMETIC_ROOT/scripts/release/hermetic/stages/${stage}.sh"
  if [[ ! -f "$stage_script" ]]; then
    echo "build-release.sh: unknown stage '$stage' (missing $stage_script)" >&2
    exit 2
  fi
  echo "=== stage $stage (target=$TARGET offline=$OFFLINE jobs=$JOBS) ===" >&2
  bash "$stage_script"
done
