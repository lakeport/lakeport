#!/usr/bin/env bash
#
# Lakeport Desktop (macOS AppKit + CoreAnimation + CoreText) — ABI5 Native .app Bundle Builder
#
# Pure Bash builder (zero Python). Supports BOTH:
#   1) Direct local execution on macOS (`uname -s == Darwin`), and
#   2) Remote compilation + codesigning from Linux via `--remote <host>`.
#
# Usage:
#   packages/lakeport-desktop/macos/build_macos_app.sh <project-dir> \
#       [--out-dir <dir>] [--remote <host>] [--remote-dir <dir>] \
#       [--arch <x86_64|arm64>] [--min-macos <ver>] \
#       [--lean-rt <dir>] [--plugin-swift-dir <dir>] [--plugin-framework-flags <flags>]
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"

HOST_OS="$(uname -s)"
if [[ "${HOST_OS}" != "Darwin" ]]; then
  WORK_TMP="${LAKEPORT_DESKTOP_TMP:-${XDG_CACHE_HOME:-${HOME}/.cache}/lakeport/macos-desktop/tmp}"
  export TMPDIR="${WORK_TMP}"
  mkdir -p "${WORK_TMP}"
fi

usage() {
  cat <<EOF >&2
Usage: $0 <project-dir> [--out-dir <dir>] [--remote <host>] [--remote-dir <dir>] [--arch <arch>] [--min-macos <ver>] [--lean-rt <dir>] [--plugin-swift-dir <dir>] [--plugin-framework-flags <flags>]
EOF
  exit 2
}

sha256_file() {
  local f="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$f" | awk '{print $1}'
  else
    shasum -a 256 "$f" | awk '{print $1}'
  fi
}

xml_escape() {
  printf '%s' "$1" \
    | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g' -e "s/'/\&apos;/g"
}

json_escape() {
  printf '%s' "$1" \
    | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

PROJECT_DIR=""
OUT_DIR=""
REMOTE_HOST=""
REMOTE_DIR="~/lakeport-macos-desktop-work"
TARGET_ARCH=""
MIN_MACOS="14.0"
LEAN_RT_OVERRIDE="${LAKEPORT_LEAN_DARWIN_TC:-}"
PLUGIN_SWIFT_DIR="${PLUGIN_SWIFT_DIR:-}"
PLUGIN_FRAMEWORK_FLAGS="${PLUGIN_FRAMEWORK_FLAGS:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out-dir)
      [[ $# -ge 2 ]] || usage
      OUT_DIR="$2"
      shift 2
      ;;
    --remote)
      [[ $# -ge 2 ]] || usage
      REMOTE_HOST="$2"
      shift 2
      ;;
    --remote-dir)
      [[ $# -ge 2 ]] || usage
      REMOTE_DIR="$2"
      shift 2
      ;;
    --arch)
      [[ $# -ge 2 ]] || usage
      TARGET_ARCH="$2"
      shift 2
      ;;
    --min-macos)
      [[ $# -ge 2 ]] || usage
      MIN_MACOS="$2"
      shift 2
      ;;
    --lean-rt)
      [[ $# -ge 2 ]] || usage
      LEAN_RT_OVERRIDE="$2"
      shift 2
      ;;
    --plugin-swift-dir)
      [[ $# -ge 2 ]] || usage
      PLUGIN_SWIFT_DIR="$2"
      shift 2
      ;;
    --plugin-framework-flags)
      [[ $# -ge 2 ]] || usage
      PLUGIN_FRAMEWORK_FLAGS="$2"
      shift 2
      ;;
    -h|--help)
      usage
      ;;
    -*)
      echo "[build_macos_app] unknown option: $1" >&2
      usage
      ;;
    *)
      if [[ -z "${PROJECT_DIR}" ]]; then
        PROJECT_DIR="$1"
      else
        echo "[build_macos_app] unexpected positional argument: $1" >&2
        usage
      fi
      shift
      ;;
  esac
done

[[ -n "${PROJECT_DIR}" ]] || usage
PROJECT_DIR="$(cd "${PROJECT_DIR}" && pwd)"
if [[ -z "${OUT_DIR}" ]]; then
  OUT_DIR="${PROJECT_DIR}/dist/macos"
fi

if [[ "${HOST_OS}" != "Darwin" && -z "${REMOTE_HOST}" ]]; then
  REMOTE_HOST="macos-vm"
fi

# ---- 1. Verify Canonical ABI5 Host Sources ----------------------------------------------------
IOS_PKG_DIR="${REPO_ROOT}/packages/lakeport-ios"
C_PKG_DIR="${IOS_PKG_DIR}/Sources/CLakeportLP2"
HOST_DIR="${REPO_ROOT}/packages/lakeport-web/host"
DEV_DIR="${REPO_ROOT}/packages/lakeport-host/native/dev"

for req_file in \
  "${C_PKG_DIR}/include/module.modulemap" \
  "${C_PKG_DIR}/native_instance.c" \
  "${C_PKG_DIR}/native_model.c" \
  "${HOST_DIR}/lakeport_runtime.c" \
  "${DEV_DIR}/runtime_module.c" \
  "${SCRIPT_DIR}/LakeportNativeMacAppMain.swift"; do
  if [[ ! -f "${req_file}" ]]; then
    echo "[build_macos_app] FATAL: required ABI5 host file missing: ${req_file}" >&2
    exit 1
  fi
done

# ---- 2. Locate or Stage-Build .lakeport/build/web/{c,css} ------------------------------------
STAGE_DIR=""
LOCAL_WORK=""
cleanup() {
  if [[ -n "${STAGE_DIR}" && -d "${STAGE_DIR}" ]]; then
    rm -rf "${STAGE_DIR}"
  fi
  if [[ -n "${LOCAL_WORK}" && -d "${LOCAL_WORK}" ]]; then
    rm -rf "${LOCAL_WORK}"
  fi
}
trap cleanup EXIT

BUILD_WEB_DIR="${PROJECT_DIR}/.lakeport/build/web"
if [[ ! -d "${BUILD_WEB_DIR}/c" || -z "$(ls -A "${BUILD_WEB_DIR}/c"/*.c 2>/dev/null || true)" ]]; then
  if [[ "${HOST_OS}" != "Darwin" ]]; then
    STAGE_DIR="$(mktemp -d "${WORK_TMP}/lakeport-macos-stage.XXXXXX")"
    cp -a "${PROJECT_DIR}/." "${STAGE_DIR}/"
    echo "[build_macos_app] compiling Lean + CSS in isolated staging copy ${STAGE_DIR} ..."
    "${REPO_ROOT}/packages/lakeport-cli/bin/lakeport" check "${STAGE_DIR}"
    BUILD_WEB_DIR="${STAGE_DIR}/.lakeport/build/web"
  else
    STAGE_DIR="$(mktemp -d -t lakeport-macos-stage)"
    cp -R "${PROJECT_DIR}/." "${STAGE_DIR}/"
    "${REPO_ROOT}/packages/lakeport-cli/bin/lakeport" check "${STAGE_DIR}"
    BUILD_WEB_DIR="${STAGE_DIR}/.lakeport/build/web"
  fi
fi

C_SRC_DIR="${BUILD_WEB_DIR}/c"
CSS_BIN="${BUILD_WEB_DIR}/css/bundle.lpcss"

if [[ ! -f "${C_SRC_DIR}/LakeportAppRoot.c" ]]; then
  echo "[build_macos_app] FATAL: ${C_SRC_DIR}/LakeportAppRoot.c missing" >&2
  exit 1
fi
if [[ ! -f "${CSS_BIN}" ]]; then
  echo "[build_macos_app] FATAL: ${CSS_BIN} missing (required by lakeport.apple-app/2)" >&2
  exit 1
fi

GEN_ROOT_INIT="$(sed -n 's/.*\(initialize_[A-Za-z0-9_]*LakeportAppRoot\)[[:space:]]*(.*/\1/p' "${C_SRC_DIR}/LakeportAppRoot.c" | head -n1)"
if [[ -z "${GEN_ROOT_INIT}" ]]; then
  GEN_ROOT_INIT="initialize_LakeportAppRoot"
fi
CSS_SHA256="$(sha256_file "${CSS_BIN}")"

# ---- 3. Extract Project Metadata from lakefile.toml ------------------------------------------
LAKEFILE="${PROJECT_DIR}/lakefile.toml"
APP_NAME="$(basename "${PROJECT_DIR}")"
BUNDLE_ID="dev.lakeport.${APP_NAME//[^a-zA-Z0-9]/}"
APP_TITLE="${APP_NAME}"
APP_WIDTH=1280
APP_HEIGHT=800
EPOCH_O=1
EPOCH_L=1
EPOCH_R=1
NODE_CAP=65536
INPUT_CAP=16777216
PUB_CAP=33554432
HELD_CAP=33554432

if [[ -f "${LAKEFILE}" ]]; then
  PARSED_NAME="$(awk -F'=' '/^[[:space:]]*name[[:space:]]*=/{gsub(/["[:space:]]/, "", $2); print $2; exit}' "${LAKEFILE}")"
  [[ -n "${PARSED_NAME}" ]] && APP_NAME="${PARSED_NAME}"

  PARSED_BUNDLE="$(awk -F'=' '/^[[:space:]]*bundleId[[:space:]]*=/{gsub(/["[:space:]]/, "", $2); print $2; exit}' "${LAKEFILE}")"
  [[ -n "${PARSED_BUNDLE}" ]] && BUNDLE_ID="${PARSED_BUNDLE}"

  PARSED_TITLE="$(sed -n 's/^[[:space:]]*title[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "${LAKEFILE}" | head -n1)"
  [[ -n "${PARSED_TITLE}" ]] && APP_TITLE="${PARSED_TITLE}"

  PARSED_EPOCH="$(sed -n 's/^[[:space:]]*hostEpoch[[:space:]]*=[[:space:]]*\[\([^]]*\)\].*/\1/p' "${LAKEFILE}" | head -n1)"
  if [[ -n "${PARSED_EPOCH}" ]]; then
    EPOCH_O="$(echo "${PARSED_EPOCH}" | awk -F',' '{gsub(/[^0-9]/,"",$1); print ($1==""?1:$1)}')"
    EPOCH_L="$(echo "${PARSED_EPOCH}" | awk -F',' '{gsub(/[^0-9]/,"",$2); print ($2==""?1:$2)}')"
    EPOCH_R="$(echo "${PARSED_EPOCH}" | awk -F',' '{gsub(/[^0-9]/,"",$3); print ($3==""?1:$3)}')"
  fi

  PARSED_WIDTH="$(sed -n 's/^[[:space:]]*width[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' "${LAKEFILE}" | head -n1)"
  [[ -n "${PARSED_WIDTH}" ]] && APP_WIDTH="${PARSED_WIDTH}"
  PARSED_HEIGHT="$(sed -n 's/^[[:space:]]*height[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' "${LAKEFILE}" | head -n1)"
  [[ -n "${PARSED_HEIGHT}" ]] && APP_HEIGHT="${PARSED_HEIGHT}"

  PARSED_NODE_CAP="$(sed -n 's/.*nodeCapacity[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' "${LAKEFILE}" | head -n1)"
  [[ -n "${PARSED_NODE_CAP}" ]] && NODE_CAP="${PARSED_NODE_CAP}"

  PARSED_INPUT="$(sed -n 's/.*inputCap[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' "${LAKEFILE}" | head -n1)"
  [[ -n "${PARSED_INPUT}" ]] && INPUT_CAP="${PARSED_INPUT}"

  PARSED_PUB="$(sed -n 's/.*publicCap[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' "${LAKEFILE}" | head -n1)"
  [[ -n "${PARSED_PUB}" ]] && PUB_CAP="${PARSED_PUB}"

  PARSED_HELD="$(sed -n 's/.*heldCap[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' "${LAKEFILE}" | head -n1)"
  [[ -n "${PARSED_HELD}" ]] && HELD_CAP="${PARSED_HELD}"
fi

# Derive PascalCase bundle/executable name (e.g. workspace-board -> WorkspaceBoard)
EXEC_NAME="$(printf '%s' "${APP_NAME}" | awk -F'[^a-zA-Z0-9]+' '{
  out="";
  for (i=1; i<=NF; i++) {
    if ($i != "") {
      out = out toupper(substr($i,1,1)) substr($i,2);
    }
  }
  print (out == "" ? "LakeportApp" : out);
}')"

mkdir -p "${OUT_DIR}"
OUT_DIR="$(cd "${OUT_DIR}" && pwd)"

TITLE_XML="$(xml_escape "${APP_TITLE}")"
NAME_JSON="$(json_escape "${APP_NAME}")"
TITLE_JSON="$(json_escape "${APP_TITLE}")"
BUNDLE_ID_JSON="$(json_escape "${BUNDLE_ID}")"

# ---- 4. Remote Sync & Build on macOS (when --remote is set) ----------------------------------
if [[ -n "${REMOTE_HOST}" ]]; then
  if [[ -z "${TARGET_ARCH}" ]]; then
    TARGET_ARCH="$(ssh -o BatchMode=yes "${REMOTE_HOST}" "uname -m")"
  fi

  RWORK="$(ssh -o BatchMode=yes "${REMOTE_HOST}" "eval echo ${REMOTE_DIR}")"

  ssh -o BatchMode=yes "${REMOTE_HOST}" "mkdir -p \
    '${RWORK}/cache' \
    '${RWORK}/packages/lakeport-web/host' \
    '${RWORK}/packages/lakeport-host/native' \
    '${RWORK}/packages/lakeport-desktop/linux' \
    '${RWORK}/packages/lakeport-desktop/macos' \
    '${RWORK}/packages/lakeport-ios/Sources/CLakeportLP2' \
    '${RWORK}/packages/lakeport-ios/Sources/LakeportIOS/Session' \
    '${RWORK}/app_build/c' \
    '${RWORK}/app_build/res' \
    '${RWORK}/dist'"

  # Sync canonical ABI5 C11 engine, headers, Swift 6 session host, and macOS entrypoint
  rsync -az "${HOST_DIR}/" "${REMOTE_HOST}:${RWORK}/packages/lakeport-web/host/"
  rsync -az "${REPO_ROOT}/packages/lakeport-host/native/" "${REMOTE_HOST}:${RWORK}/packages/lakeport-host/native/"
  rsync -az --include='*.h' --exclude='*' \
    "${REPO_ROOT}/packages/lakeport-desktop/linux/" \
    "${REMOTE_HOST}:${RWORK}/packages/lakeport-desktop/linux/"
  rsync -azL --delete \
    "${C_PKG_DIR}/" \
    "${REMOTE_HOST}:${RWORK}/packages/lakeport-ios/Sources/CLakeportLP2/"
  rsync -az --delete \
    "${IOS_PKG_DIR}/Sources/LakeportIOS/Session/" \
    "${REMOTE_HOST}:${RWORK}/packages/lakeport-ios/Sources/LakeportIOS/Session/"
  rsync -az --delete \
    "${SCRIPT_DIR}/" \
    "${REMOTE_HOST}:${RWORK}/packages/lakeport-desktop/macos/"
  rsync -az --delete "${C_SRC_DIR}/" "${REMOTE_HOST}:${RWORK}/app_build/c/"

  ssh -o BatchMode=yes "${REMOTE_HOST}" "rm -rf '${RWORK}/app_build/plugins-swift'"
  if [[ -n "${PLUGIN_SWIFT_DIR}" && -d "${PLUGIN_SWIFT_DIR}" ]]; then
    ssh -o BatchMode=yes "${REMOTE_HOST}" "mkdir -p '${RWORK}/app_build/plugins-swift'"
    rsync -az "${PLUGIN_SWIFT_DIR}/" "${REMOTE_HOST}:${RWORK}/app_build/plugins-swift/"
  fi

  ssh -o BatchMode=yes "${REMOTE_HOST}" "rm -rf '${RWORK}/app_build/res' && mkdir -p '${RWORK}/app_build/res'"
  rsync -az "${CSS_BIN}" "${REMOTE_HOST}:${RWORK}/app_build/res/bundle.lpcss"
  if [[ -d "${PROJECT_DIR}/assets" ]]; then
    rsync -az "${PROJECT_DIR}/assets/" "${REMOTE_HOST}:${RWORK}/app_build/res/assets/"
  fi

  ENV_FILE="$(mktemp "${WORK_TMP}/lakeport-macos-vars.XXXXXX")"
  {
    printf 'RWORK=%q\n' "${RWORK}"
    printf 'TARGET_ARCH=%q\n' "${TARGET_ARCH}"
    printf 'MIN_MACOS=%q\n' "${MIN_MACOS}"
    printf 'LEAN_RT_OVERRIDE=%q\n' "${LEAN_RT_OVERRIDE}"
    printf 'GEN_ROOT_INIT=%q\n' "${GEN_ROOT_INIT}"
    printf 'CSS_SHA256=%q\n' "${CSS_SHA256}"
    printf 'APP_WIDTH=%q\nAPP_HEIGHT=%q\n' "${APP_WIDTH}" "${APP_HEIGHT}"
    printf 'APP_NAME=%q\n' "${APP_NAME}"
    printf 'NAME_JSON=%q\n' "${NAME_JSON}"
    printf 'EXEC_NAME=%q\n' "${EXEC_NAME}"
    printf 'TITLE_XML=%q\n' "${TITLE_XML}"
    printf 'TITLE_JSON=%q\n' "${TITLE_JSON}"
    printf 'BUNDLE_ID=%q\n' "${BUNDLE_ID}"
    printf 'BUNDLE_ID_JSON=%q\n' "${BUNDLE_ID_JSON}"
    printf 'EPOCH_O=%q\n' "${EPOCH_O}"
    printf 'EPOCH_L=%q\n' "${EPOCH_L}"
    printf 'EPOCH_R=%q\n' "${EPOCH_R}"
    printf 'NODE_CAP=%q\n' "${NODE_CAP}"
    printf 'INPUT_CAP=%q\n' "${INPUT_CAP}"
    printf 'PUB_CAP=%q\n' "${PUB_CAP}"
    printf 'HELD_CAP=%q\n' "${HELD_CAP}"
    printf 'PLUGIN_FRAMEWORK_FLAGS=%q\n' "${PLUGIN_FRAMEWORK_FLAGS}"
  } > "${ENV_FILE}"
  rsync -az "${ENV_FILE}" "${REMOTE_HOST}:${RWORK}/app_build/build_vars.env"
  rm -f "${ENV_FILE}"

  # Execute remote macOS ABI5 compilation, symbol gate, bundle assembly, and ad-hoc codesigning
  ssh -o BatchMode=yes "${REMOTE_HOST}" "RWORK='${RWORK}' bash -s" <<'REMOTE_EOF'
set -euo pipefail
# shellcheck disable=SC1091
source "${RWORK}/app_build/build_vars.env"

LEAN_RT="${LEAN_RT_OVERRIDE:-}"
if [[ -z "${LEAN_RT}" ]]; then
  for cand in \
    "${HOME}"/lakeport-native-runtime/*/lean-*-darwin \
    "${HOME}"/lakeport-native-runtime/lean-*-darwin \
    "${HOME}"/.lakeport/toolchains/lean-*-darwin; do
    if [[ -d "${cand}/include" && ( -d "${cand}/lib/lean" || -d "${cand}/lib" ) ]]; then
      LEAN_RT="${cand}"
      break
    fi
  done
fi
if [[ -z "${LEAN_RT}" || ! -d "${LEAN_RT}/include" ]]; then
  echo "[build_macos_app:remote] FATAL: Lean Darwin runtime not found (pass --lean-rt or set LAKEPORT_LEAN_DARWIN_TC)" >&2
  exit 1
fi

SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
CLANG_BIN="$(xcrun --sdk macosx --find clang)"
SWIFTC_BIN="$(xcrun --sdk macosx --find swiftc)"
NM_BIN="$(xcrun --sdk macosx --find nm)"
TARGET_TRIPLE="${TARGET_ARCH}-apple-macos${MIN_MACOS}"

WORK_DIR="$(mktemp -d -t lakeport-macos-abi5)"
trap 'rm -rf "${WORK_DIR}"' EXIT
mkdir -p "${WORK_DIR}/core" "${WORK_DIR}/gen" "${WORK_DIR}/module-cache"

IOS_PKG="${RWORK}/packages/lakeport-ios"
C_DIR="${IOS_PKG}/Sources/CLakeportLP2"
HOST_DIR="${RWORK}/packages/lakeport-web/host"
DEV_DIR="${RWORK}/packages/lakeport-host/native/dev"
SESS_DIR="${IOS_PKG}/Sources/LakeportIOS/Session"
MAC_DIR="${RWORK}/packages/lakeport-desktop/macos"

LEAN_INC_FLAGS="-I${LEAN_RT}/include"

# 1. Compile ABI5 Lean instance runtime & module API table
CORE_OBJS=()
"${CLANG_BIN}" -target "${TARGET_TRIPLE}" -isysroot "${SDK_PATH}" \
  -O2 -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \
  -Wall -Wextra -Wno-unused-function -I"${HOST_DIR}" ${LEAN_INC_FLAGS} \
  "-DLP_ROOT_INIT=${GEN_ROOT_INIT}" \
  -c "${HOST_DIR}/lakeport_runtime.c" -o "${WORK_DIR}/core/000_lakeport_runtime.o"
CORE_OBJS+=("${WORK_DIR}/core/000_lakeport_runtime.o")

"${CLANG_BIN}" -target "${TARGET_TRIPLE}" -isysroot "${SDK_PATH}" \
  -O2 -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \
  -Wall -Wextra -Werror ${LEAN_INC_FLAGS} \
  -c "${DEV_DIR}/runtime_module.c" -o "${WORK_DIR}/core/001_runtime_module.o"
CORE_OBJS+=("${WORK_DIR}/core/001_runtime_module.o")

if [[ -f "${DEV_DIR}/module_loader.c" ]]; then
  "${CLANG_BIN}" -target "${TARGET_TRIPLE}" -isysroot "${SDK_PATH}" \
    -O2 -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \
    -Wall -Wextra -Werror ${LEAN_INC_FLAGS} \
    -c "${DEV_DIR}/module_loader.c" -o "${WORK_DIR}/core/002_module_loader.o"
  CORE_OBJS+=("${WORK_DIR}/core/002_module_loader.o")
fi

# 2. Compile canonical CLakeportLP2 shared C11 engine (-Werror)
cidx=3
for csrc in \
  "${C_DIR}/native_instance.c" \
  "${C_DIR}/native_model.c" \
  "${C_DIR}/shared/layout_native.c" \
  "${C_DIR}/shared/lp2_wire_native.c" \
  "${C_DIR}/shared/lpcss_native.c" \
  "${C_DIR}/shared/lp_native_pure.c" \
  "${C_DIR}/shared/native_style_engine.c" \
  "${C_DIR}/shared/native_text.c" \
  "${C_DIR}/shared/web_host.c" \
  "${C_DIR}/shared/web_projection.c"; do
  cobj="${WORK_DIR}/core/core_${cidx}.o"
  "${CLANG_BIN}" -target "${TARGET_TRIPLE}" -isysroot "${SDK_PATH}" \
    -O2 -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \
    -Wall -Wextra -Werror -I"${C_DIR}/include" -c "${csrc}" -o "${cobj}"
  CORE_OBJS+=("${cobj}")
  cidx=$((cidx + 1))
done

# 3. Compile generated application Lean C modules
APP_OBJS=()
idx=0
for cfile in "${RWORK}/app_build/c"/*.c; do
  obj="${WORK_DIR}/gen/app_${idx}_$(basename "${cfile}" .c).o"
  "${CLANG_BIN}" -target "${TARGET_TRIPLE}" -isysroot "${SDK_PATH}" \
    -O2 -ffunction-sections -fdata-sections -w -ffp-contract=off ${LEAN_INC_FLAGS} \
    -c "${cfile}" -o "${obj}"
  APP_OBJS+=("${obj}")
  idx=$((idx + 1))
done

# 4. Gather canonical ABI5 Swift 6 sources
SWIFT_SRCS=(
  "${SESS_DIR}/NativeAppConfiguration.swift"
  "${SESS_DIR}/NativeRuntimeClient.swift"
  "${SESS_DIR}/NativeElementEvent.swift"
  "${SESS_DIR}/NativeFrame.swift"
  "${SESS_DIR}/NativeRuntimeSession.swift"
  "${SESS_DIR}/NativeTextProvider.swift"
  "${SESS_DIR}/NativeFontFamilies.swift"
  "${SESS_DIR}/NativePaintAssets.swift"
  "${SESS_DIR}/NativeCoreGraphicsFrame.swift"
  "${SESS_DIR}/NativeSceneDescriptors.swift"
  "${SESS_DIR}/NativeDisplayClock.swift"
  "${SESS_DIR}/NativeBitmapRasterizer.swift"
  "${SESS_DIR}/NativeHybridOverlayHost.swift"
  "${SESS_DIR}/NativeGestureCoordinator.swift"
  "${SESS_DIR}/NativeAccessibilityBridge.swift"
  "${SESS_DIR}/NativeBitmapSurface.swift"
  "${SESS_DIR}/NativeAppKitSurface.swift"
  "${SESS_DIR}/NativeCoreTextBackend.swift"
  "${SESS_DIR}/NativeCoreTextFonts.swift"
)
if [[ -d "${RWORK}/app_build/plugins-swift" ]]; then
  while IFS= read -r psf; do
    SWIFT_SRCS+=("${psf}")
  done < <(find "${RWORK}/app_build/plugins-swift" -name '*.swift' | LC_ALL=C sort)
fi
APP_MAIN="${MAC_DIR}/LakeportNativeMacAppMain.swift"

PLUGIN_FW_ARGS=()
if [[ -n "${PLUGIN_FRAMEWORK_FLAGS:-}" ]]; then
  # shellcheck disable=SC2206
  PLUGIN_FW_ARGS=(${PLUGIN_FRAMEWORK_FLAGS})
fi

# Resolve Lean static runtime libraries
LEAN_LIB_DIR="${LEAN_RT}/lib/lean"
[[ -d "${LEAN_LIB_DIR}" ]] || LEAN_LIB_DIR="${LEAN_RT}/lib"
A_STD="${LEAN_LIB_DIR}/libStd_macos.a"
[[ -f "${A_STD}" ]] || A_STD="${LEAN_LIB_DIR}/libStd.a"
A_INIT="${LEAN_LIB_DIR}/libInit_macos.a"
[[ -f "${A_INIT}" ]] || A_INIT="${LEAN_LIB_DIR}/libInit.a"
A_LEANRT="${LEAN_LIB_DIR}/libleanrt_macos.a"
[[ -f "${A_LEANRT}" ]] || A_LEANRT="${LEAN_LIB_DIR}/libleanrt.a"
A_UV="${LEAN_RT}/lib/libuv.a"
[[ -f "${A_UV}" ]] || A_UV="${LEAN_LIB_DIR}/libuv.a"
[[ -f "${A_UV}" ]] || A_UV="${LEAN_RT}/lib/uv/libuv.a"

LEAN_LINK_LIBS=("${A_STD}" "${A_INIT}" "${A_LEANRT}" "${A_UV}")
if [[ -f "${LEAN_RT}/lib/libgmp.a" ]]; then
  LEAN_LINK_LIBS+=("${LEAN_RT}/lib/libgmp.a")
elif [[ -f "${LEAN_LIB_DIR}/libgmp.a" ]]; then
  LEAN_LINK_LIBS+=("${LEAN_LIB_DIR}/libgmp.a")
fi

APP_BUNDLE="${RWORK}/dist/${EXEC_NAME}.app"
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"
BIN_OUT="${APP_BUNDLE}/Contents/MacOS/${EXEC_NAME}"

"${SWIFTC_BIN}" \
  -target "${TARGET_TRIPLE}" \
  -sdk "${SDK_PATH}" \
  -module-cache-path "${WORK_DIR}/module-cache" \
  -swift-version 6 \
  -strict-concurrency=complete \
  -warnings-as-errors \
  -O \
  -Xlinker -dead_strip \
  -module-name "${EXEC_NAME}" \
  -I "${C_DIR}/include" \
  -framework AppKit \
  -framework QuartzCore \
  -framework CoreGraphics \
  -framework CoreText \
  -framework ImageIO \
  -framework Foundation \
  -framework CryptoKit \
  -framework UniformTypeIdentifiers \
  ${PLUGIN_FW_ARGS[@]+"${PLUGIN_FW_ARGS[@]}"} \
  "${SWIFT_SRCS[@]}" \
  "${APP_MAIN}" \
  "${CORE_OBJS[@]}" \
  "${APP_OBJS[@]}" \
  "${LEAN_LINK_LIBS[@]}" \
  -lc++ -lpthread -lm \
  -o "${BIN_OUT}"

chmod 0755 "${BIN_OUT}"

# 5. Post-link ABI5 symbol verification gate
SYMS="${WORK_DIR}/symbols.txt"
"${NM_BIN}" -gU "${BIN_OUT}" > "${SYMS}"
for req_sym in _lp_dev_module_api _lakeport_create _lakeport_step _lp_native_frame_build _lpam_create _lpai_open; do
  if ! grep -Fq "${req_sym}" "${SYMS}"; then
    echo "[build_macos_app:remote] FATAL: linked binary missing required ABI5 symbol: ${req_sym}" >&2
    exit 1
  fi
done
for forbid_sym in _lp2i_ LakeportMacRenderer; do
  if grep -Fq "${forbid_sym}" "${SYMS}"; then
    echo "[build_macos_app:remote] FATAL: linked binary contains retired ABI4 symbol: ${forbid_sym}" >&2
    exit 1
  fi
done

cp -f "${RWORK}/app_build/res/bundle.lpcss" "${APP_BUNDLE}/Contents/Resources/bundle.lpcss"
if [[ -d "${RWORK}/app_build/res/assets" ]]; then
  cp -R "${RWORK}/app_build/res/assets" "${APP_BUNDLE}/Contents/Resources/assets"
fi

cat > "${APP_BUNDLE}/Contents/Resources/lakeport-app.json" <<EOF
{
  "schema": "lakeport.apple-app/2",
  "platform": "macos",
  "name": "${NAME_JSON}",
  "title": "${TITLE_JSON}",
  "bundleId": "${BUNDLE_ID_JSON}",
  "runtimeAbi": 5,
  "wireSchema": 3,
  "moduleAbi": 2,
  "hostEpoch": [${EPOCH_O}, ${EPOCH_L}, ${EPOCH_R}],
  "nodeCapacity": ${NODE_CAP},
  "window": {
    "width": ${APP_WIDTH},
    "height": ${APP_HEIGHT}
  },
  "stylesheet": {
    "path": "bundle.lpcss",
    "sha256": "${CSS_SHA256}"
  },
  "fonts": [],
  "fallbackFamily": "system-ui",
  "systemFonts": true,
  "bufferLimits": {
    "input": ${INPUT_CAP},
    "public": ${PUB_CAP},
    "held": ${HELD_CAP}
  },
  "requirements": [
    "native-runtime/5",
    "wire/3",
    "native-frame/1"
  ]
}
EOF

cat > "${APP_BUNDLE}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>${TITLE_XML}</string>
  <key>CFBundleExecutable</key>
  <string>${EXEC_NAME}</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${TITLE_XML}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>${MIN_MACOS}</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>${BUNDLE_ID}</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>lakeport</string>
      </array>
    </dict>
  </array>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
  </dict>
</dict>
</plist>
EOF

codesign --force --deep --sign - "${APP_BUNDLE}"
REMOTE_EOF

  rm -rf "${OUT_DIR}/${EXEC_NAME}.app"
  rsync -az "${REMOTE_HOST}:${RWORK}/dist/${EXEC_NAME}.app/" "${OUT_DIR}/${EXEC_NAME}.app/"
  chmod 0755 "${OUT_DIR}/${EXEC_NAME}.app/Contents/MacOS/${EXEC_NAME}"
  echo "[build_macos_app] built signed ABI5 macOS app bundle: ${OUT_DIR}/${EXEC_NAME}.app"
  exit 0
fi

# ---- 5. Local Build Directly on macOS (`uname -s == Darwin`) ---------------------------------
if [[ -z "${TARGET_ARCH}" ]]; then
  TARGET_ARCH="$(uname -m)"
fi

LEAN_RT="${LEAN_RT_OVERRIDE:-}"
if [[ -z "${LEAN_RT}" ]]; then
  for cand in \
    "${HOME}"/lakeport-native-runtime/*/lean-*-darwin \
    "${HOME}"/lakeport-native-runtime/lean-*-darwin \
    "${HOME}"/.lakeport/toolchains/lean-*-darwin; do
    if [[ -d "${cand}/include" && ( -d "${cand}/lib/lean" || -d "${cand}/lib" ) ]]; then
      LEAN_RT="${cand}"
      break
    fi
  done
fi
if [[ -z "${LEAN_RT}" || ! -d "${LEAN_RT}/include" ]]; then
  echo "[build_macos_app] FATAL: Lean Darwin runtime not found (pass --lean-rt or set LAKEPORT_LEAN_DARWIN_TC)" >&2
  exit 1
fi

SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
CLANG_BIN="$(xcrun --sdk macosx --find clang)"
SWIFTC_BIN="$(xcrun --sdk macosx --find swiftc)"
NM_BIN="$(xcrun --sdk macosx --find nm)"
TARGET_TRIPLE="${TARGET_ARCH}-apple-macos${MIN_MACOS}"

LOCAL_WORK="$(mktemp -d -t lakeport-macos-abi5)"
mkdir -p "${LOCAL_WORK}/core" "${LOCAL_WORK}/gen" "${LOCAL_WORK}/module-cache"

SESS_DIR="${IOS_PKG_DIR}/Sources/LakeportIOS/Session"
LEAN_INC_FLAGS="-I${LEAN_RT}/include"

# 1. Compile ABI5 Lean instance runtime & module API table
CORE_OBJS=()
"${CLANG_BIN}" -target "${TARGET_TRIPLE}" -isysroot "${SDK_PATH}" \
  -O2 -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \
  -Wall -Wextra -Wno-unused-function -I"${HOST_DIR}" ${LEAN_INC_FLAGS} \
  "-DLP_ROOT_INIT=${GEN_ROOT_INIT}" \
  -c "${HOST_DIR}/lakeport_runtime.c" -o "${LOCAL_WORK}/core/000_lakeport_runtime.o"
CORE_OBJS+=("${LOCAL_WORK}/core/000_lakeport_runtime.o")

"${CLANG_BIN}" -target "${TARGET_TRIPLE}" -isysroot "${SDK_PATH}" \
  -O2 -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \
  -Wall -Wextra -Werror ${LEAN_INC_FLAGS} \
  -c "${DEV_DIR}/runtime_module.c" -o "${LOCAL_WORK}/core/001_runtime_module.o"
CORE_OBJS+=("${LOCAL_WORK}/core/001_runtime_module.o")

if [[ -f "${DEV_DIR}/module_loader.c" ]]; then
  "${CLANG_BIN}" -target "${TARGET_TRIPLE}" -isysroot "${SDK_PATH}" \
    -O2 -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \
    -Wall -Wextra -Werror ${LEAN_INC_FLAGS} \
    -c "${DEV_DIR}/module_loader.c" -o "${LOCAL_WORK}/core/002_module_loader.o"
  CORE_OBJS+=("${LOCAL_WORK}/core/002_module_loader.o")
fi

# 2. Compile canonical CLakeportLP2 shared C11 engine (-Werror)
cidx=3
for csrc in \
  "${C_PKG_DIR}/native_instance.c" \
  "${C_PKG_DIR}/native_model.c" \
  "${C_PKG_DIR}/shared/layout_native.c" \
  "${C_PKG_DIR}/shared/lp2_wire_native.c" \
  "${C_PKG_DIR}/shared/lpcss_native.c" \
  "${C_PKG_DIR}/shared/lp_native_pure.c" \
  "${C_PKG_DIR}/shared/native_style_engine.c" \
  "${C_PKG_DIR}/shared/native_text.c" \
  "${C_PKG_DIR}/shared/web_host.c" \
  "${C_PKG_DIR}/shared/web_projection.c"; do
  cobj="${LOCAL_WORK}/core/core_${cidx}.o"
  "${CLANG_BIN}" -target "${TARGET_TRIPLE}" -isysroot "${SDK_PATH}" \
    -O2 -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \
    -Wall -Wextra -Werror -I"${C_PKG_DIR}/include" -c "${csrc}" -o "${cobj}"
  CORE_OBJS+=("${cobj}")
  cidx=$((cidx + 1))
done

# 3. Compile generated application Lean C modules
APP_OBJS=()
idx=0
for cfile in "${C_SRC_DIR}"/*.c; do
  obj="${LOCAL_WORK}/gen/app_${idx}_$(basename "${cfile}" .c).o"
  "${CLANG_BIN}" -target "${TARGET_TRIPLE}" -isysroot "${SDK_PATH}" \
    -O2 -ffunction-sections -fdata-sections -w -ffp-contract=off ${LEAN_INC_FLAGS} \
    -c "${cfile}" -o "${obj}"
  APP_OBJS+=("${obj}")
  idx=$((idx + 1))
done

# 4. Gather canonical ABI5 Swift 6 sources
SWIFT_SRCS=(
  "${SESS_DIR}/NativeAppConfiguration.swift"
  "${SESS_DIR}/NativeRuntimeClient.swift"
  "${SESS_DIR}/NativeElementEvent.swift"
  "${SESS_DIR}/NativeFrame.swift"
  "${SESS_DIR}/NativeRuntimeSession.swift"
  "${SESS_DIR}/NativeTextProvider.swift"
  "${SESS_DIR}/NativeFontFamilies.swift"
  "${SESS_DIR}/NativePaintAssets.swift"
  "${SESS_DIR}/NativeCoreGraphicsFrame.swift"
  "${SESS_DIR}/NativeSceneDescriptors.swift"
  "${SESS_DIR}/NativeDisplayClock.swift"
  "${SESS_DIR}/NativeBitmapRasterizer.swift"
  "${SESS_DIR}/NativeHybridOverlayHost.swift"
  "${SESS_DIR}/NativeGestureCoordinator.swift"
  "${SESS_DIR}/NativeAccessibilityBridge.swift"
  "${SESS_DIR}/NativeBitmapSurface.swift"
  "${SESS_DIR}/NativeAppKitSurface.swift"
  "${SESS_DIR}/NativeCoreTextBackend.swift"
  "${SESS_DIR}/NativeCoreTextFonts.swift"
)
if [[ -n "${PLUGIN_SWIFT_DIR}" && -d "${PLUGIN_SWIFT_DIR}" ]]; then
  while IFS= read -r psf; do
    SWIFT_SRCS+=("${psf}")
  done < <(find "${PLUGIN_SWIFT_DIR}" -name '*.swift' | LC_ALL=C sort)
fi
APP_MAIN="${SCRIPT_DIR}/LakeportNativeMacAppMain.swift"

PLUGIN_FW_ARGS=()
if [[ -n "${PLUGIN_FRAMEWORK_FLAGS:-}" ]]; then
  # shellcheck disable=SC2206
  PLUGIN_FW_ARGS=(${PLUGIN_FRAMEWORK_FLAGS})
fi

LEAN_LIB_DIR="${LEAN_RT}/lib/lean"
[[ -d "${LEAN_LIB_DIR}" ]] || LEAN_LIB_DIR="${LEAN_RT}/lib"
A_STD="${LEAN_LIB_DIR}/libStd_macos.a"
[[ -f "${A_STD}" ]] || A_STD="${LEAN_LIB_DIR}/libStd.a"
A_INIT="${LEAN_LIB_DIR}/libInit_macos.a"
[[ -f "${A_INIT}" ]] || A_INIT="${LEAN_LIB_DIR}/libInit.a"
A_LEANRT="${LEAN_LIB_DIR}/libleanrt_macos.a"
[[ -f "${A_LEANRT}" ]] || A_LEANRT="${LEAN_LIB_DIR}/libleanrt.a"
A_UV="${LEAN_RT}/lib/libuv.a"
[[ -f "${A_UV}" ]] || A_UV="${LEAN_LIB_DIR}/libuv.a"
[[ -f "${A_UV}" ]] || A_UV="${LEAN_RT}/lib/uv/libuv.a"

LEAN_LINK_LIBS=("${A_STD}" "${A_INIT}" "${A_LEANRT}" "${A_UV}")
if [[ -f "${LEAN_RT}/lib/libgmp.a" ]]; then
  LEAN_LINK_LIBS+=("${LEAN_RT}/lib/libgmp.a")
elif [[ -f "${LEAN_LIB_DIR}/libgmp.a" ]]; then
  LEAN_LINK_LIBS+=("${LEAN_LIB_DIR}/libgmp.a")
fi

APP_BUNDLE="${OUT_DIR}/${EXEC_NAME}.app"
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"
BIN_OUT="${APP_BUNDLE}/Contents/MacOS/${EXEC_NAME}"

"${SWIFTC_BIN}" \
  -target "${TARGET_TRIPLE}" \
  -sdk "${SDK_PATH}" \
  -module-cache-path "${LOCAL_WORK}/module-cache" \
  -swift-version 6 \
  -strict-concurrency=complete \
  -warnings-as-errors \
  -O \
  -Xlinker -dead_strip \
  -module-name "${EXEC_NAME}" \
  -I "${C_PKG_DIR}/include" \
  -framework AppKit \
  -framework QuartzCore \
  -framework CoreGraphics \
  -framework CoreText \
  -framework ImageIO \
  -framework Foundation \
  -framework CryptoKit \
  -framework UniformTypeIdentifiers \
  ${PLUGIN_FW_ARGS[@]+"${PLUGIN_FW_ARGS[@]}"} \
  "${SWIFT_SRCS[@]}" \
  "${APP_MAIN}" \
  "${CORE_OBJS[@]}" \
  "${APP_OBJS[@]}" \
  "${LEAN_LINK_LIBS[@]}" \
  -lc++ -lpthread -lm \
  -o "${BIN_OUT}"

chmod 0755 "${BIN_OUT}"

# 5. Post-link ABI5 symbol verification gate
SYMS="${LOCAL_WORK}/symbols.txt"
"${NM_BIN}" -gU "${BIN_OUT}" > "${SYMS}"
for req_sym in _lp_dev_module_api _lakeport_create _lakeport_step _lp_native_frame_build _lpam_create _lpai_open; do
  if ! grep -Fq "${req_sym}" "${SYMS}"; then
    echo "[build_macos_app] FATAL: linked binary missing required ABI5 symbol: ${req_sym}" >&2
    exit 1
  fi
done
for forbid_sym in _lp2i_ LakeportMacRenderer; do
  if grep -Fq "${forbid_sym}" "${SYMS}"; then
    echo "[build_macos_app] FATAL: linked binary contains retired ABI4 symbol: ${forbid_sym}" >&2
    exit 1
  fi
done

cp -f "${CSS_BIN}" "${APP_BUNDLE}/Contents/Resources/bundle.lpcss"
if [[ -d "${PROJECT_DIR}/assets" ]]; then
  cp -R "${PROJECT_DIR}/assets" "${APP_BUNDLE}/Contents/Resources/assets"
fi

cat > "${APP_BUNDLE}/Contents/Resources/lakeport-app.json" <<EOF
{
  "schema": "lakeport.apple-app/2",
  "platform": "macos",
  "name": "${NAME_JSON}",
  "title": "${TITLE_JSON}",
  "bundleId": "${BUNDLE_ID_JSON}",
  "runtimeAbi": 5,
  "wireSchema": 3,
  "moduleAbi": 2,
  "hostEpoch": [${EPOCH_O}, ${EPOCH_L}, ${EPOCH_R}],
  "nodeCapacity": ${NODE_CAP},
  "window": {
    "width": ${APP_WIDTH},
    "height": ${APP_HEIGHT}
  },
  "stylesheet": {
    "path": "bundle.lpcss",
    "sha256": "${CSS_SHA256}"
  },
  "fonts": [],
  "fallbackFamily": "system-ui",
  "systemFonts": true,
  "bufferLimits": {
    "input": ${INPUT_CAP},
    "public": ${PUB_CAP},
    "held": ${HELD_CAP}
  },
  "requirements": [
    "native-runtime/5",
    "wire/3",
    "native-frame/1"
  ]
}
EOF

cat > "${APP_BUNDLE}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>${TITLE_XML}</string>
  <key>CFBundleExecutable</key>
  <string>${EXEC_NAME}</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${TITLE_XML}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>${MIN_MACOS}</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>${BUNDLE_ID}</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>lakeport</string>
      </array>
    </dict>
  </array>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
  </dict>
</dict>
</plist>
EOF

codesign --force --deep --sign - "${APP_BUNDLE}"
echo "[build_macos_app] built signed ABI5 macOS app bundle: ${APP_BUNDLE}"
