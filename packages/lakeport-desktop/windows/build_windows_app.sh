#!/usr/bin/env bash
#
# Lakeport Desktop (Windows x64) — native Win32 + Direct2D + DirectWrite application builder.
#
# Runs on Linux (bash and Python 3.11+), builds on an explicitly configured Windows SSH target:
#   1. verifies the actual ABI5 runtime source hashes (lakeport.h / lakeport_runtime.c);
#   2. collects the app's generated Lean C exactly like the Linux path
#      (<project>/.lakeport/build/web/c/*.c minus *.w32.c, stage-building with `lakeport check` if absent)
#      plus <project>/.lakeport/build/web/css/bundle.lpcss and lakefile.toml metadata;
#   3. ships app C + per-instance runtime + linux/{lp2_wire_native,lpcss_native,lp_native_pure}.c (unmodified) +
#      windows/{host,render,svg,effects,layout_win,text_dwrite}.* + public runtime + bundle.lpcss + fonts;
#   4. compiles (LINK.md: Lean-ABI TUs with the gnu target, host TUs with the MSVC target against the
#      Windows SDK) and links <app>.exe (GUI subsystem, -static) against the cached Windows Lean
#      closure (windows/build_windows_runtime.sh, owned by the runtime builder; reused, never rebuilt here
#      unless the cache check misses);
#   5. audits DLL imports recursively (OS/API sets or versioned app-local VC runtime DLLs),
#      copies dist/windows/{<app>.exe,*.dll,bundle.lpcss,lakeport-app.json,fonts/} back
#      and writes <out-dir>/<app>.exe.receipt.json (schema lakeport.windows-desktop-receipt/1).
#
# Usage:
#   packages/lakeport-desktop/windows/build_windows_app.sh <project-dir> [--out-dir <dir>] [--release]
#       [--host <configured-alias>] [--remote-dir <LAKEPORT_WIN_REMOTE_BASE>/<app>]
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DESKTOP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"

WORK_TMP="${LAKEPORT_WIN_APP_TMP:-${LAKEPORT_TASK_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/windows-app}}"
case "$(realpath -m "${WORK_TMP}")/" in /dev/shm/*) echo "[build_windows_app] FATAL: refusing /dev/shm scratch" >&2; exit 1 ;; esac
export TMPDIR="${WORK_TMP}/tmp"
mkdir -p "${TMPDIR}"

usage() {
  sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed -e '$d' -e 's/^# \{0,1\}//' >&2
  exit 2
}
log() { printf '[build_windows_app] %s\n' "$*" >&2; }
die() { printf '[build_windows_app] FATAL: %s\n' "$*" >&2; exit 1; }

PROJECT_DIR=""
OUT_DIR=""
RELEASE=0
DEV_MODULE=0
ROOT_INIT=initialize_LakeportAppRoot
REMOTE_HOST="${LAKEPORT_WIN_HOST:-}"
REMOTE_BASE="${LAKEPORT_WIN_REMOTE_BASE:-}"
REMOTE_DIR=""
REMOTE_TC="${LAKEPORT_WIN_LEAN_TC:-}"
REMOTE_CACHE="${LAKEPORT_WIN_RUNTIME_CACHE:-}"
WIN_JOBS="${LAKEPORT_WIN_JOBS:-1}"
WIN_MIN_FREE_MIB="${LAKEPORT_WIN_MIN_FREE_MIB:-3072}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out-dir) [[ $# -ge 2 ]] || usage; OUT_DIR="$2"; shift 2 ;;
    --root-init) ROOT_INIT="$2"; shift 2 ;;
    --release) RELEASE=1; shift ;;
    --debug) RELEASE=0; shift ;;
    --dev-module) DEV_MODULE=1; shift ;;
    --jobs) [[ $# -ge 2 ]] || usage; WIN_JOBS="$2"; shift 2 ;;
    --host) [[ $# -ge 2 ]] || usage; REMOTE_HOST="$2"; shift 2 ;;
    --remote-dir) [[ $# -ge 2 ]] || usage; REMOTE_DIR="$2"; shift 2 ;;
    -h|--help) usage ;;
    -*) echo "[build_windows_app] unknown option: $1" >&2; usage ;;
    *) if [[ -z "${PROJECT_DIR}" ]]; then PROJECT_DIR="$1"; else echo "unexpected argument: $1" >&2; usage; fi; shift ;;
  esac
done
[[ -n "${PROJECT_DIR}" ]] || usage
[[ "${WIN_JOBS}" =~ ^[1-9][0-9]*$ ]] || die "--jobs / LAKEPORT_WIN_JOBS must be a positive integer"
[[ "${WIN_MIN_FREE_MIB}" =~ ^[0-9]+$ ]] || die "LAKEPORT_WIN_MIN_FREE_MIB must be a non-negative integer"
[[ "${DEV_MODULE}" != 1 || "${RELEASE}" != 1 ]] || die "native development modules cannot be enabled in a release host"
[[ -n "${REMOTE_HOST}" ]] || die "LAKEPORT_WIN_HOST or --host must explicitly select the Windows SSH target"
[[ -n "${REMOTE_BASE}" && -n "${REMOTE_TC}" && -n "${REMOTE_CACHE}" ]] || die "LAKEPORT_WIN_REMOTE_BASE, LAKEPORT_WIN_LEAN_TC and LAKEPORT_WIN_RUNTIME_CACHE are required"
[[ "${REMOTE_HOST}" != -* && "${REMOTE_HOST}" != *$'\n'* ]] || die "invalid SSH target"
[[ "${REMOTE_BASE}" =~ ^[A-Za-z0-9_:/.-]+$ && "${REMOTE_TC}" =~ ^[A-Za-z0-9_:/.-]+$ && "${REMOTE_CACHE}" =~ ^[A-Za-z0-9_:/.-]+$ ]] || die "remote paths contain unsupported shell characters"
export LAKEPORT_WIN_HOST="${REMOTE_HOST}" LAKEPORT_WIN_LEAN_TC="${REMOTE_TC}" LAKEPORT_WIN_RUNTIME_CACHE="${REMOTE_CACHE}" LAKEPORT_WIN_JOBS="${WIN_JOBS}" LAKEPORT_WIN_MIN_FREE_MIB="${WIN_MIN_FREE_MIB}"
PROJECT_DIR="$(cd "${PROJECT_DIR}" && pwd)"
[[ -n "${OUT_DIR}" ]] || OUT_DIR="${PROJECT_DIR}/dist/windows"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=20 "${REMOTE_HOST}")
T_START=$(date +%s)

# ---- 1. ABI5 runtime input identity ------------------------------------------------------------------
LP2_H="${REPO_ROOT}/packages/lakeport-web/host/lakeport.h"
LP2_SHIM_C="${REPO_ROOT}/packages/lakeport-web/host/lakeport_runtime.c"
EXPECTED_LP2_H_SHA="$(sha256sum "${LP2_H}" | cut -d' ' -f1)"
EXPECTED_LP2_SHIM_SHA="$(sha256sum "${LP2_SHIM_C}" | cut -d' ' -f1)"

# ---- 2. Generated C + stylesheet (same discovery as build_linux_app.sh) ------------------------
STAGE_BUILD=""
STAGE=""
cleanup() {
  [[ -n "${STAGE_BUILD}" && -d "${STAGE_BUILD}" ]] && rm -rf "${STAGE_BUILD}"
  [[ -n "${STAGE}" && -d "${STAGE}" ]] && rm -rf "${STAGE}"
  return 0
}
trap cleanup EXIT

BUILD_WEB_DIR="${PROJECT_DIR}/.lakeport/native/windows"
if [[ ! -d "${BUILD_WEB_DIR}/c" || -z "$(ls -A "${BUILD_WEB_DIR}/c"/*.c 2>/dev/null || true)" ]]; then
  STAGE_BUILD="$(mktemp -d "${WORK_TMP}/lakeport-win-stage.XXXXXX")"
  cp -a "${PROJECT_DIR}/." "${STAGE_BUILD}/"
  log "compiling Lean + CSS in isolated staging copy ${STAGE_BUILD} ..."
  # The CLI owns both existing compile locks; an outer flock self-deadlocks it.
  "${REPO_ROOT}/packages/lakeport-cli/bin/lakeport" prepare-native "${STAGE_BUILD}" --target windows
  BUILD_WEB_DIR="${STAGE_BUILD}/.lakeport/native/windows"
fi
C_SRC_DIR="${BUILD_WEB_DIR}/c"
CSS_BIN="${BUILD_WEB_DIR}/bundle.lpcss"
[[ -n "$(find "${C_SRC_DIR}" -maxdepth 1 -name '*.c' -print -quit)" ]] || die "generated C missing"
[[ -f "${CSS_BIN}" ]] || die "${CSS_BIN} missing"
# DesktopPackager prefixes emitted filenames; normalize only the filename in
# our owned snapshot, preserving the compiler bytes and exported root contract.
ROOT_C="${C_SRC_DIR}/LakeportAppRoot.c"
if [[ ! -f "$ROOT_C" ]]; then
  mapfile -t roots < <(find "$C_SRC_DIR" -maxdepth 1 -name '*_LakeportAppRoot.c')
  [[ ${#roots[@]} -eq 1 ]] || die "exactly one compiler-emitted LakeportAppRoot.c required (no synthetic root)"
  ROOT_C="${roots[0]}"
fi

# ---- 3. Validated project metadata ----------------------------------------------------------
LAKEFILE="${PROJECT_DIR}/lakefile.toml"
METADATA_JSON="$(mktemp "${WORK_TMP}/windows-metadata.XXXXXX.json")"
python3 "${SCRIPT_DIR}/windows_metadata.py" "${PROJECT_DIR}" "${METADATA_JSON}"
APP_NAME="$(jq -r .name "$METADATA_JSON")"
APP_TITLE="$(jq -r .title "$METADATA_JSON")"
BUNDLE_ID="$(jq -r .bundleId "$METADATA_JSON")"
EPOCH_O="$(jq -r '.hostEpoch[0]' "$METADATA_JSON")"; EPOCH_L="$(jq -r '.hostEpoch[1]' "$METADATA_JSON")"; EPOCH_R="$(jq -r '.hostEpoch[2]' "$METADATA_JSON")"
PUB_CAP="$(jq -r .publicCap "$METADATA_JSON")"; HELD_CAP="$(jq -r .heldCap "$METADATA_JSON")"
WIN_W="$(jq -r .width "$METADATA_JSON")"; WIN_H="$(jq -r .height "$METADATA_JSON")"
json_quote() { jq -cn --arg v "$1" '$v'; }
EXE_NAME="$(printf '%s' "${APP_NAME}" | tr -cd 'A-Za-z0-9_-')"
[[ -n "${EXE_NAME}" ]] || EXE_NAME="lakeport-app"
[[ -n "${REMOTE_DIR}" ]] || REMOTE_DIR="${REMOTE_BASE}/${EXE_NAME}-$([[ ${RELEASE} -eq 1 ]] && echo release || echo debug)-${T_START}-$$"
[[ "${REMOTE_DIR}" =~ ^[A-Za-z0-9_:/.-]+$ ]] || die "remote dir contains unsafe shell characters"
[[ "${ROOT_INIT}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || die "invalid initializer symbol"
[[ "${REMOTE_BASE}" == /* || "${REMOTE_BASE}" =~ ^[A-Za-z]:/ ]] || die "LAKEPORT_WIN_REMOTE_BASE must be absolute"
[[ "${REMOTE_DIR}" == "${REMOTE_BASE%/}/"* && "${REMOTE_DIR%/}" != "${REMOTE_BASE%/}" && "${REMOTE_DIR}" != / && "/${REMOTE_DIR}/" != */../* ]] || die "remote dir must remain under LAKEPORT_WIN_REMOTE_BASE"

# ---- 4. Stage sources (hash-stable snapshot of the generated C) ---------------------------------
STAGE="$(mktemp -d "${WORK_TMP}/win-app-stage.XXXXXX")"
mkdir -p "${STAGE}/app-c" "${STAGE}/host" "${STAGE}/linux" "${STAGE}/windows" "${STAGE}/runtime" "${STAGE}/fonts"
listing() { (cd "${C_SRC_DIR}" && find . -maxdepth 1 -name '*.c' ! -name '*.w32.c' -printf '%f\n' | LC_ALL=C sort | xargs -d '\n' sha256sum); }
for try in 1 2 3 4 5 6; do
  a="$(listing)"; sleep 2; b="$(listing)"
  if [[ -n "${a}" && "${a}" == "${b}" ]]; then
    (cd "${C_SRC_DIR}" && awk '{print $2}' <<<"${a}" | xargs -d '\n' cp -p -t "${STAGE}/app-c/")
    [[ "$(cd "${STAGE}/app-c" && awk '{print $2}' <<<"${a}" | xargs -d '\n' sha256sum)" == "${a}" ]] && break
  fi
  log "generated C is changing (another build is writing it); retry ${try}"
  rm -f "${STAGE}/app-c/"*.c
  [[ ${try} -lt 6 ]] || die "generated C never stabilised"
done
# Normalize DesktopPackager's numeric transport prefix for every emitted module.
for emitted in "${STAGE}/app-c/"*.c; do
  name="$(basename "$emitted")"
  if [[ "$name" =~ ^[0-9]+_(.+\.c)$ && "$name" != 9999_lp_app_root_bridge.c ]]; then
    target="${STAGE}/app-c/${BASH_REMATCH[1]}"
    [[ ! -e "$target" ]] || die "duplicate emitted module $target"
    mv "$emitted" "$target"
  fi
done
# Framework C is supplied exclusively by the validated current archive. Generated
# web output can contain copies from an earlier runtime; never link those first.
CURRENT_C="$(python3 "${SCRIPT_DIR}/validate_current_closure.py")" || die "current closure invalid"
python3 "${SCRIPT_DIR}/select_app_c.py" "${STAGE}/app-c" "${CURRENT_C}"
while IFS= read -r framework; do
  rm -f -- "${STAGE}/app-c/${framework}"
done < <(find "${CURRENT_C}" -maxdepth 1 -name '*.c' -printf '%f\n')
[[ -f "${STAGE}/app-c/LakeportAppRoot.c" ]] || die "missing application root after framework separation"
# A present module alone is insufficient: the compiler must emit the runtime root exports.
for root_export in lakeport_create lakeport_step; do
  rg -q "LEAN_EXPORT.*\b${root_export}\(" "${STAGE}/app-c/LakeportAppRoot.c" ||
    die "compiler-emitted LakeportAppRoot.c missing ${root_export}; regenerate the application C against the current framework (no synthetic root)"
done
APP_C_SHA="$(cd "${STAGE}/app-c" && sha256sum -- *.c | sha256sum | awk '{print $1}')"
APP_C_COUNT="$(ls "${STAGE}/app-c" | wc -l)"
cp -p "${LP2_H}" "${LP2_SHIM_C}" "${STAGE}/host/"
mkdir -p "${STAGE}/lakeport-host/native"
cp -p "${REPO_ROOT}/packages/lakeport-host/native/"*.h "${REPO_ROOT}/packages/lakeport-host/native/"*.c "${STAGE}/lakeport-host/native/"
mkdir -p "${STAGE}/lakeport-host/native/dev" "${STAGE}/lakeport-web/host"
cp -p "${REPO_ROOT}/packages/lakeport-host/native/dev/"*.[ch] "${STAGE}/lakeport-host/native/dev/"
cp -p "${LP2_H}" "${STAGE}/lakeport-web/host/"
mkdir -p "${STAGE}/lakeport-desktop"
mv "${STAGE}/linux" "${STAGE}/lakeport-desktop/linux"
ln -s lakeport-desktop/linux "${STAGE}/linux"
mv "${STAGE}/windows" "${STAGE}/lakeport-desktop/windows"
ln -s lakeport-desktop/windows "${STAGE}/windows"
cp -p "${DESKTOP_DIR}/linux/"*.h "${STAGE}/linux/"
for f in lp2_wire_native.c lpcss_native.c lp_native_pure.c layout_native.c; do
  cp -p "${DESKTOP_DIR}/linux/${f}" "${STAGE}/linux/"
done
for f in lakeport_windows_host.cpp dev_hmr.inc dev_watch.inc lakeport_plugin_win.h render_d2d.cpp render_d2d.h svg_d2d.cpp svg_d2d.h effects_win.c effects_win.h native_http_buffered_win.h \
         layout_win.h strings.h text_dwrite.cpp text_dwrite.h; do
  [[ -f "${LAKEPORT_WIN_SOURCE_DIR:-${SCRIPT_DIR}}/${f}" ]] || die "missing windows/${f}"
  cp -p "${LAKEPORT_WIN_SOURCE_DIR:-${SCRIPT_DIR}}/${f}" "${STAGE}/windows/"
done
mkdir -p "${STAGE}/windows/host"
for f in host_state.h host_cli_headless.inc host_native_inputs.inc host_uia.inc host_events.inc host_frame_pipeline.inc; do
  [[ -f "${LAKEPORT_WIN_SOURCE_DIR:-${SCRIPT_DIR}}/host/${f}" ]] || die "missing windows/host/${f}"
  cp -p "${LAKEPORT_WIN_SOURCE_DIR:-${SCRIPT_DIR}}/host/${f}" "${STAGE}/windows/host/"
done
HAS_AUTOLINK_PLUGINS=0
if [[ -n "${LAKEPORT_WIN_PLUGIN_DIR:-}" && -d "${LAKEPORT_WIN_PLUGIN_DIR}" ]]; then
  mkdir -p "${STAGE}/plugins-win"
  cp -pr "${LAKEPORT_WIN_PLUGIN_DIR}/." "${STAGE}/plugins-win/"
  if [[ -f "${STAGE}/plugins-win/9999_lakeport_plugin_autolink.cpp" || -f "${STAGE}/plugins-win/9999_lakeport_plugin_autolink.c" ]]; then
    HAS_AUTOLINK_PLUGINS=1
  fi
fi
EXTRA_PLUGIN_LIBS="${LAKEPORT_WIN_PLUGIN_LIBS:-}"
cp -pr "${SCRIPT_DIR}/runtime/crt-min" \
       "${SCRIPT_DIR}/runtime/lp2_win_msvc_compat.c" "${STAGE}/runtime/"
cp -p "${SCRIPT_DIR}/runtime/stage_msvc_runtime.sh" "${STAGE}/runtime/"
cp -p "${CSS_BIN}" "${STAGE}/bundle.lpcss"
# Fonts: the SDK sans faces (packages/lakeport-style/fonts) + the project's assets/fonts, flattened into fonts/
for d in "${REPO_ROOT}/packages/lakeport-style/fonts" "${PROJECT_DIR}/assets/fonts"; do
  [[ -d "${d}" ]] || continue
  find "${d}" -maxdepth 1 -type f \( -iname '*.ttf' -o -iname '*.otf' \) -print0 | xargs -0 -r cp -p -t "${STAGE}/fonts/"
done
if [[ -d "${PROJECT_DIR}/assets" ]]; then
  cp -pr "${PROJECT_DIR}/assets" "${STAGE}/assets"
fi
cp -p "$METADATA_JSON" "${STAGE}/lakeport-app.json"
HOST_DEFS=""
if [[ "${DEV_MODULE}" == 1 ]]; then HOST_DEFS="-DLP_NATIVE_DEV=1"; fi
if [[ "${HAS_AUTOLINK_PLUGINS}" == 1 ]]; then
  HOST_DEFS="${HOST_DEFS} -DLAKEPORT_HAS_AUTOLINK_PLUGINS=1"
fi
{
  printf 'TC=%q\nCACHE=%q\nEXE_NAME=%q\nRELEASE=%q\nDEV_MODULE=%q\nROOT_INIT=%q\nLP2_H_SHA=%q\nLP2_SHIM_SHA=%q\nHOST_DEFS=%q\nEXTRA_PLUGIN_LIBS=%q\nWIN_JOBS=%q\nWIN_MIN_FREE_MIB=%q\n' \
    "${REMOTE_TC}" "${REMOTE_CACHE}" "${EXE_NAME}" "${RELEASE}" "${DEV_MODULE}" "${ROOT_INIT}" \
    "${EXPECTED_LP2_H_SHA}" "${EXPECTED_LP2_SHIM_SHA}" "${HOST_DEFS}" "${EXTRA_PLUGIN_LIBS}" "${WIN_JOBS}" "${WIN_MIN_FREE_MIB}"
} > "${STAGE}/vars.env"

# ---- 5. Runtime cache (owned by build_windows_runtime.sh; check, build only on miss) ------------
if ! "${SCRIPT_DIR}/build_windows_runtime.sh" --check >/dev/null 2>&1; then
  log "Windows runtime cache miss/stale -> build_windows_runtime.sh"
  "${SCRIPT_DIR}/build_windows_runtime.sh" >/dev/null
fi

if [[ "${DEV_MODULE}" == 1 ]]; then
  # Windows dev modules link against the unmodified pinned Lean 4.35.0
  # libInit_shared.dll.a (proper Windows _tls_index TLS, zero local-exec TLS,
  # zero static libc++ FlsAlloc pinning). Stage the runtime cache manifest for receipts.
  "${SSH[@]}" "cat '${REMOTE_CACHE}/manifest.json'" > "${STAGE}/runtime/windows-runtime-manifest.json"
fi
python3 "${SCRIPT_DIR}/host_source_pins.py" "${STAGE}" "${REPO_ROOT}" \
  "${LAKEPORT_WIN_SOURCE_DIR:-${SCRIPT_DIR}}" "${LAKEPORT_WIN_PLUGIN_DIR:-}" > "${STAGE}/host-source-pins.json"
(cd "${STAGE}" && find . -type f ! -name inputs.sha256 -printf '%P\n' | LC_ALL=C sort | xargs -d '\n' sha256sum) > "${STAGE}/inputs.sha256"
INPUTS_DIGEST="$(sha256sum "${STAGE}/inputs.sha256" | awk '{print $1}')"
# Native hosts retain their compiled engine/bridge. Fingerprint those exact
# snapshot bytes separately from hot Lean app C and stylesheet data.
HOST_SDK_DIGEST="$(cd "${STAGE}" && find host lakeport-host lakeport-desktop lakeport-web runtime -type f \( -name '*.c' -o -name '*.h' -o -name '*.cpp' -o -name '*.inc' \) -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | awk '{print $1}')"
T_STAGE=$(date +%s)

# ---- 6. Ship + remote compile/link/audit ------------------------------------------------------
if [[ "${WIN_MIN_FREE_MIB}" -gt 0 ]]; then
  PRE_MEM_KB="$("${SSH[@]}" "awk '/^MemFree:/ {print \$2; exit}' /proc/meminfo 2>/dev/null" | tr -d '\r' || true)"
  PRE_MEM_MIB="$(( ${PRE_MEM_KB:-0} / 1024 ))"
  if [[ "${PRE_MEM_MIB}" -lt "${WIN_MIN_FREE_MIB}" ]]; then
    printf '[build_windows_app] FATAL: remote MemFree=%s MiB < required %s MiB (refusing to ship or launch Windows compiler)\n' \
      "${PRE_MEM_MIB}" "${WIN_MIN_FREE_MIB}" >&2
    exit 75
  fi
fi
"${SSH[@]}" "mkdir -p '${REMOTE_BASE}' && mkdir '${REMOTE_DIR}'"
tar -C "${STAGE}" --owner=0 --group=0 --numeric-owner -cf - . | "${SSH[@]}" "tar -C '${REMOTE_DIR}' -xmf -"
T_SYNC=$(date +%s)
LOG_DIR="${WORK_TMP}/logs"
mkdir -p "${LOG_DIR}"
REMOTE_LOG="${LOG_DIR}/${EXE_NAME}-$([[ ${RELEASE} -eq 1 ]] && echo release || echo debug).remote.log"
set +e
"${SSH[@]}" "W='${REMOTE_DIR}' bash -s" <<'EOS' 2>&1 | tr -d '\r' > "${REMOTE_LOG}"
set -euo pipefail
cd "${W}"
source ./vars.env
sha256sum -c --quiet inputs.sha256 || { echo "FATAL remote input hash mismatch"; exit 1; }
[[ "$(sha256sum host/lakeport.h | awk '{print $1}')" == "${LP2_H_SHA}" ]] || { echo "FATAL remote lakeport.h hash"; exit 1; }
[[ "$(sha256sum host/lakeport_runtime.c | awk '{print $1}')" == "${LP2_SHIM_SHA}" ]] || { echo "FATAL remote lakeport_runtime.c hash"; exit 1; }
if [[ "${WIN_MIN_FREE_MIB:-3072}" -gt 0 && -r /proc/meminfo ]]; then
  mem_free_kb="$(awk '/^MemFree:/ {print $2; exit}' /proc/meminfo)"
  mem_free_mib="$(( ${mem_free_kb:-0} / 1024 ))"
  if [[ "${mem_free_mib}" -lt "${WIN_MIN_FREE_MIB}" ]]; then
    echo "FATAL remote MemFree=${mem_free_mib} MiB < required ${WIN_MIN_FREE_MIB} MiB (refusing to launch Windows compiler)"
    exit 1
  fi
fi
TCW="$(cygpath -m "${TC}")"; CACHEW="$(cygpath -m "${CACHE}")"; WW="$(cygpath -m "${W}")"
CC="${TC}/bin/clang.exe"
K="C:/Program Files (x86)/Windows Kits/10"; KI="${K}/Include/10.0.26100.0"; KL="${K}/Lib/10.0.26100.0/um/x64"
MSVC="C:/BuildTools/VC/Tools/MSVC/14.44.35207"
MSVC_LIB="${MSVC}/lib/x64"
REDIST="/c/BuildTools/VC/Redist/MSVC/14.44.35112/x64/Microsoft.VC143.CRT"
DUMPBIN="/c/BuildTools/VC/Tools/MSVC/14.44.35207/bin/Hostx64/x64/dumpbin.exe"
export TMP="${WW}/tmp" TEMP="${WW}/tmp"; mkdir -p tmp obj/app obj/plugins dist/windows

if [[ "${RELEASE}" == 1 ]]; then
  OPT=(-O3 -ffunction-sections -fdata-sections); LINK_OPT=(-Wl,--gc-sections -s); MODE=release
else
  OPT=(-O2); LINK_OPT=(-Wl,--gc-sections); MODE=debug
fi
LEAN_CFLAGS=(--target=x86_64-w64-windows-gnu -O3 -DNDEBUG -w -nostdinc "--sysroot=${TCW}"
  -isystem "${TCW}/include/clang" -I "${TCW}/include" -pthread -fstack-clash-protection
  -ffp-contract=off -mno-incremental-linker-compatible -fdata-sections -ffunction-sections)
MSVC_INC=(-isystem "${MSVC}/include" -isystem "${KI}/ucrt" -isystem "${KI}/um" -isystem "${KI}/shared")
HOST_CFLAGS=(--target=x86_64-pc-windows-msvc "${OPT[@]}" -fms-runtime-lib=dll -DLAKEPORT_MSVC_STL_RUNTIME=1 -D_CRT_SECURE_NO_WARNINGS -Dssize_t=ptrdiff_t "${MSVC_INC[@]}"
  -I host -I runtime -I lakeport-desktop/linux -I lakeport-desktop/windows)
if [[ -d plugins-win ]]; then
  HOST_CFLAGS+=(-I plugins-win)
fi
eval "HOST_DEFS_ARR=(${HOST_DEFS})"
eval "EXTRA_LIBS_ARR=(${EXTRA_PLUGIN_LIBS:-})"

t0=$(date +%s)
export CC; printf '%s\0' "${LEAN_CFLAGS[@]}" > lean_cflags.nul
ls app-c/*.c | xargs -d '\n' -P "${WIN_JOBS:-1}" -I{} bash -c '
  mapfile -d "" F < lean_cflags.nul
  "${CC}" "${F[@]}" -c "$1" -o "obj/app/$(basename "$1" .c).o"' _ {}
[[ $(ls obj/app/*.o | wc -l) -eq $(ls app-c/*.c | wc -l) ]] || { echo "FATAL app compile"; exit 1; }
"${CC}" "${HOST_CFLAGS[@]}" -I "${TCW}/include" "-DLP_ROOT_INIT=${ROOT_INIT}" \
  -c host/lakeport_runtime.c -o obj/lakeport_runtime.o
"${CC}" "${HOST_CFLAGS[@]}" -c runtime/lp2_win_msvc_compat.c -o obj/lp2_win_msvc_compat.o
run_host_job() {
  if [[ "${WIN_JOBS:-1}" -le 1 ]]; then
    "$@"
  else
    while [[ "$(jobs -pr | wc -l)" -ge "${WIN_JOBS}" ]]; do
      wait -n || return 1
    done
    "$@" &
  fi
}
for f in lakeport-host/native/json_mini.c lakeport-desktop/linux/lp2_wire_native.c lakeport-desktop/linux/lpcss_native.c lakeport-desktop/linux/lp_native_pure.c lakeport-desktop/linux/layout_native.c lakeport-host/native/native_text.c lakeport-host/native/native_style_engine.c; do
  run_host_job "${CC}" "${HOST_CFLAGS[@]}" -std=c11 -w -c "$f" -o "obj/$(basename "$f" .c).o"
done
run_host_job "${CC}" "${HOST_CFLAGS[@]}" -std=c11 -Wall -Wno-unused-parameter -c windows/effects_win.c -o obj/effects_win.o
# The dynamic DirectWrite provider uses checked C++ exceptions and the current
# MSVC STL; compile it with the installed matching MSVC toolchain.
run_host_job env INCLUDE="${MSVC}/include;${KI}/ucrt;${KI}/um;${KI}/shared" \
  /c/BuildTools/VC/Tools/MSVC/14.44.35207/bin/Hostx64/x64/cl.exe -nologo -c -std:c++17 -EHsc -MD -O2 \
  -DLAKEPORT_MSVC_STL_RUNTIME=1 -D_CRT_SECURE_NO_WARNINGS -I lakeport-desktop/linux -I lakeport-desktop/windows \
  windows/text_dwrite.cpp -Foobj/text_dwrite.o
for f in lakeport-desktop/windows/render_d2d.cpp lakeport-desktop/windows/svg_d2d.cpp lakeport-desktop/windows/lakeport_windows_host.cpp; do
  run_host_job "${CC}" "${HOST_CFLAGS[@]}" "${HOST_DEFS_ARR[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wall -Wno-unused-parameter \
    -Wno-missing-field-initializers -c "$f" -o "obj/$(basename "$f" .cpp).o"
done
PLUGIN_OBJS=()
if [[ -d plugins-win ]]; then
  pidx=0
  while IFS= read -r -d '' pf; do
    po="obj/plugins/p_${pidx}_$(basename "${pf}" | sed 's/\.[^.]*$//').o"
    PLUGIN_OBJS+=("${po}")
    case "${pf}" in
      *.c)
        run_host_job "${CC}" "${HOST_CFLAGS[@]}" "${HOST_DEFS_ARR[@]}" -std=c11 -Wall -Wno-unused-parameter -c "${pf}" -o "${po}"
        ;;
      *.cpp|*.cc|*.cxx)
        run_host_job "${CC}" "${HOST_CFLAGS[@]}" "${HOST_DEFS_ARR[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wall -Wno-unused-parameter \
          -Wno-missing-field-initializers -c "${pf}" -o "${po}"
        ;;
    esac
    pidx=$((pidx + 1))
  done < <(find plugins-win -type f \( -name '*.c' -o -name '*.cpp' -o -name '*.cc' -o -name '*.cxx' \) -print0 | LC_ALL=C sort -z)
fi
fail=0; for j in $(jobs -p); do wait "$j" || fail=1; done
[[ ${fail} -eq 0 ]] || { echo "FATAL host compile"; exit 1; }
t_compile=$(( $(date +%s) - t0 ))

DEV_HOST_OBJS=()
if [[ "${DEV_MODULE}" == 1 ]]; then
  "${CC}" "${HOST_CFLAGS[@]}" -I "${TCW}/include" -c lakeport-host/native/dev/module_loader.c -o obj/module_loader.o
  "${CC}" "${HOST_CFLAGS[@]}" -I "${TCW}/include" -DLP_DEV_MODULE_BUILD=1 -c lakeport-host/native/dev/runtime_module.c -o obj/runtime_module.o
  DEV_HOST_OBJS+=(obj/module_loader.o)
  "${CC}" --target=x86_64-w64-windows-gnu -fuse-ld=lld -shared -Wl,--gc-sections,--exclude-all-symbols -s \
    -o "dist/windows/${EXE_NAME}.lpdev.dll" obj/runtime_module.o obj/lakeport_runtime.o obj/lp2_win_msvc_compat.o obj/app/*.o \
    "${CACHEW}/libComponentEntry2Closure.a" "${CACHEW}/libStd.a" \
    "${TCW}/lib/lean/libInit_shared.dll.a" \
    -L "${MSVC_LIB}" -L "${K}/Lib/10.0.26100.0/ucrt/x64" -lvcruntime \
    "${TCW}/lib/libmsvcrt.a" "${TCW}/lib/libucrtbase.a" "${TCW}/lib/libmingwex.a"
  "${DUMPBIN}" //exports "dist/windows/${EXE_NAME}.lpdev.dll" > module-exports.txt
  mapfile -t DEV_EXPORTS < <(awk '$1 ~ /^[0-9]+$/ && $2 ~ /^[0-9A-F]+$/ && $3 ~ /^[0-9A-F]+$/ {print $4}' module-exports.txt)
  [[ "${#DEV_EXPORTS[@]}" == 1 && "${DEV_EXPORTS[0]}" == lp_dev_module_api ]] || { cat module-exports.txt;echo "FATAL native module export isolation";exit 1; }
  echo "DEV_MODULE bytes=$(stat -c %s "dist/windows/${EXE_NAME}.lpdev.dll") sha256=$(sha256sum "dist/windows/${EXE_NAME}.lpdev.dll" | awk '{print $1}')"
  cat > dist/windows/module-runtime-link.json <<MJSON
{
  "schema": "lakeport.windows-dev-module-runtime/1",
  "runtime_link": "pinned_libInit_shared",
  "tls_model": "windows_pe_tls_index",
  "libinit_shared_dll_sha256": "$(sha256sum "${TC}/bin/libInit_shared.dll" | awk '{print $1}')",
  "libinit_shared_dll_bytes": $(stat -c %s "${TC}/bin/libInit_shared.dll"),
  "libinit_shared_import_lib_sha256": "$(sha256sum "${TC}/lib/lean/libInit_shared.dll.a" | awk '{print $1}')"
}
MJSON
fi

t1=$(date +%s)
"${CC}" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread -mwindows \
  "${LINK_OPT[@]}" -Wl,--stack,104857600 \
  -o "dist/windows/${EXE_NAME}.exe" \
  obj/lakeport_windows_host.o obj/render_d2d.o obj/svg_d2d.o obj/effects_win.o obj/text_dwrite.o obj/layout_native.o obj/native_text.o obj/native_style_engine.o \
  obj/json_mini.o obj/lpcss_native.o obj/lp2_wire_native.o obj/lp_native_pure.o obj/lp2_win_msvc_compat.o obj/lakeport_runtime.o \
  "${DEV_HOST_OBJS[@]}" "${PLUGIN_OBJS[@]}" obj/app/*.o \
  "${CACHEW}/libComponentEntry2Closure.a" "${CACHEW}/libStd.a" \
  -Wl,--start-group "${TCW}/lib/lean/libInit.a" "${TCW}/lib/lean/libleanrt.a" -Wl,--end-group \
  -L "${TCW}/lib" -lc++ -lc++abi -lunwind -luv -lgmp \
  -lpsapi -luser32 -ladvapi32 -liphlpapi -luserenv -lws2_32 -ldbghelp -lole32 -lshell32 -lgdi32 -lbcrypt -licu -lm \
  -Wl,--whole-archive -L "${TCW}/lib/lean" -lleanmanifest -Wl,--no-whole-archive \
  -L "${MSVC_LIB}" -L "${K}/Lib/10.0.26100.0/ucrt/x64" -lvcruntime \
  "${TCW}/lib/libmsvcrt.a" "${TCW}/lib/libucrtbase.a" "${TCW}/lib/libmingwex.a" \
  -L "${KL}" -ld2d1 -ldwrite -lwindowscodecs -ldwmapi -lwinhttp "${EXTRA_LIBS_ARR[@]}"
t_link=$(( $(date +%s) - t1 ))

EXE="dist/windows/${EXE_NAME}.exe"
cp bundle.lpcss lakeport-app.json dist/windows/
mkdir -p dist/windows/fonts && cp fonts/* dist/windows/fonts/ 2>/dev/null || true
if [[ -d assets ]]; then
  cp -pr assets dist/windows/
fi
echo "MODE ${MODE}"
echo "TIMING compile_s=${t_compile} link_s=${t_link}"
echo "EXE bytes=$(stat -c %s "${EXE}") sha256=$(sha256sum "${EXE}" | awk '{print $1}')"
echo "CLANG $("${CC}" --version | head -n1)"
echo "SUBSYSTEM $("${DUMPBIN}" //headers "${EXE}" | grep -i 'subsystem (' | head -n1 | sed 's/^ *//')"
bash runtime/stage_msvc_runtime.sh "${EXE}" dist/windows "${REDIST}" "${DUMPBIN}"
cp dist/windows/runtime-dependencies.tsv dist/windows/executable-runtime-dependencies.tsv
if [[ "${DEV_MODULE}" == 1 ]]; then
  # Audit transitive imports and stage pinned app-local libInit_shared.dll + VC redistributables.
  bash runtime/stage_msvc_runtime.sh "dist/windows/${EXE_NAME}.lpdev.dll" dist/windows "${REDIST}" "${DUMPBIN}" "${TC}/bin" > module-imports.txt
  sed 's/^/MODULE_/' module-imports.txt
  cp dist/windows/runtime-dependencies.tsv dist/windows/module-runtime-dependencies.tsv
  cat dist/windows/executable-runtime-dependencies.tsv dist/windows/module-runtime-dependencies.tsv | LC_ALL=C sort -u > dist/windows/runtime-dependencies.tsv
fi
: > dist/windows/runtime-link-inputs.tsv
for lib in "${MSVC_LIB}/msvcprt.lib" "${MSVC_LIB}/msvcrt.lib" "${MSVC_LIB}/vcruntime.lib" \
           "${MSVC_LIB}/oldnames.lib" "${TCW}/lib/libmsvcrt.a" "${TCW}/lib/libucrtbase.a" "${TCW}/lib/libmingwex.a"; do
  printf '%s\t%s\t%s\n' "$(basename "${lib}")" "$(sha256sum "${lib}" | awk '{print $1}')" "${lib}" >> dist/windows/runtime-link-inputs.tsv
done
echo "BUILD_OK"
EOS
RC=${PIPESTATUS[0]}
set -e
cat "${REMOTE_LOG}" >&2
[[ ${RC} -eq 0 ]] && grep -q '^BUILD_OK' "${REMOTE_LOG}" || die "remote build failed (log: ${REMOTE_LOG})"
T_BUILD=$(date +%s)

# ---- 7. Copy back -----------------------------------------------------------------------------
mkdir -p "${OUT_DIR}"
OUT_DIR="$(cd "${OUT_DIR}" && pwd)"
rm -rf "${OUT_DIR}/fonts"
"${SSH[@]}" "tar -C '${REMOTE_DIR}/dist/windows' -cf - ." | tar -C "${OUT_DIR}" -xmf -
EXE_OUT="${OUT_DIR}/${EXE_NAME}.exe"
[[ -f "${EXE_OUT}" ]] || die "copy-back missing ${EXE_OUT}"
REMOTE_EXE_SHA="$(sed -n 's/^EXE bytes=[0-9]* sha256=\([0-9a-f]*\)$/\1/p' "${REMOTE_LOG}")"
LOCAL_EXE_SHA="$(sha256sum "${EXE_OUT}" | awk '{print $1}')"
[[ "${REMOTE_EXE_SHA}" == "${LOCAL_EXE_SHA}" ]] || die "copy-back hash mismatch"
if [[ "${DEV_MODULE}" == 1 ]]; then
  REMOTE_MODULE_SHA="$(sed -n 's/^DEV_MODULE bytes=[0-9]* sha256=\([0-9a-f]*\)$/\1/p' "${REMOTE_LOG}")"
  [[ "$(sha256sum "${OUT_DIR}/${EXE_NAME}.lpdev.dll" | awk '{print $1}')" == "${REMOTE_MODULE_SHA}" ]] || die "module copy-back hash mismatch"
fi
T_END=$(date +%s)

# ---- 8. Receipt -------------------------------------------------------------------------------
json_list() { local first=1; printf '['; while IFS= read -r l; do [[ -n "$l" ]] || continue; [[ $first -eq 1 ]] || printf ', '; printf '"%s"' "$l"; first=0; done; printf ']'; }
IMPORTS_JSON="$(sed -n 's/^IMPORT \([^ ]*\) .*/\1/p' "${REMOTE_LOG}" | json_list)"
RUNTIME_DLLS_JSON="$(jq -Rn '[inputs | split("\t") | {file:.[0],sha256:.[1],source:.[2]}]' "${OUT_DIR}/runtime-dependencies.tsv")"
RUNTIME_LIBS_JSON="$(jq -Rn '[inputs | split("\t") | {file:.[0],sha256:.[1],source:.[2]}]' "${OUT_DIR}/runtime-link-inputs.tsv")"
FONTS_JSON="$(cd "${OUT_DIR}/fonts" && for f in *; do [[ -f "$f" ]] || continue; jq -cn --arg file "$f" --arg sha "$(sha256sum "$f" | cut -d' ' -f1)" '{file:$file,sha256:$sha}'; done | jq -sc '.[]' | paste -sd, -)"
CACHE_KEY="$("${SSH[@]}" "sed -n 's/.*\"cache_key\": *\"\\([0-9a-f]*\\)\".*/\\1/p' '${REMOTE_CACHE}/manifest.json'" | tr -d '\r' | head -n1)"
CLOSURE_SHA="$("${SSH[@]}" "sha256sum '${REMOTE_CACHE}/libComponentEntry2Closure.a'" | awk '{print $1}')"
cat > "${EXE_OUT}.receipt.json" <<EOF
{
  "schema": "lakeport.windows-desktop-receipt/1",
  "builder": "packages/lakeport-desktop/windows/build_windows_app.sh",
  "app_name": $(json_quote "${APP_NAME}"),
  "title": $(json_quote "${APP_TITLE}"),
  "bundle_id": $(json_quote "${BUNDLE_ID}"),
  "mode": $(json_quote "$([[ ${RELEASE} -eq 1 ]] && echo release || echo debug)"),
  "host_mode": "lakeport_windows_host_d2d",
  "out_path": $(json_quote "${EXE_OUT}"),
  "executable_sha256": $(json_quote "${LOCAL_EXE_SHA}"),
  "executable_bytes": $(stat -c %s "${EXE_OUT}"),
  "subsystem": $(json_quote "$(sed -n 's/^SUBSYSTEM //p' "${REMOTE_LOG}")"),
  "dll_imports": ${IMPORTS_JSON},
  "nonsystem_imports": $(sed -n 's/^NONSYSTEM_IMPORTS //p' "${REMOTE_LOG}"),
  "unresolved_imports": $(sed -n 's/^UNRESOLVED_IMPORTS //p' "${REMOTE_LOG}"),
  "dev_module_enabled": $([[ "${DEV_MODULE}" == 1 ]] && echo true || echo false),
  "runtime_abi": "Lean GNU/libc++ and MSVC STL share dynamic UCRT; plugin boundary is C only",
  "runtime_dlls": ${RUNTIME_DLLS_JSON},
  "runtime_link_inputs": ${RUNTIME_LIBS_JSON},
  "inputs": {
    "host_sdk_identity": $(json_quote "${HOST_SDK_DIGEST}"),
    "host_source_pins": $(cat "${STAGE}/host-source-pins.json"),
    "public_header_sha256": $(json_quote "${EXPECTED_LP2_H_SHA}"),
    "runtime_source_sha256": $(json_quote "${EXPECTED_LP2_SHIM_SHA}"),
    "generated_c_dir": $(json_quote "${C_SRC_DIR}"),
    "generated_c_count": ${APP_C_COUNT},
    "generated_c_digest": $(json_quote "${APP_C_SHA}"),
    "lpcss_sha256": $(json_quote "$(sha256sum "${CSS_BIN}" | awk '{print $1}')"),
    "staged_inputs_digest": $(json_quote "${INPUTS_DIGEST}")
  },
  "outputs": {
    "bundle_lpcss_sha256": $(json_quote "$(sha256sum "${OUT_DIR}/bundle.lpcss" | awk '{print $1}')"),
    "lakeport_app_json_sha256": $(json_quote "$(sha256sum "${OUT_DIR}/lakeport-app.json" | awk '{print $1}')"),
    "fonts": [${FONTS_JSON}]
  },
  "toolchain": {
    "remote_lean_toolchain": $(json_quote "${REMOTE_TC}"),
    "clang": $(json_quote "$(sed -n 's/^CLANG //p' "${REMOTE_LOG}")"),
    "msvc_headers": "C:/BuildTools/VC/Tools/MSVC/14.44.35207",
    "windows_sdk": "10.0.26100.0",
    "runtime_cache": $(json_quote "${REMOTE_CACHE}"),
    "runtime_cache_key": $(json_quote "${CACHE_KEY}"),
    "closure_archive_sha256": $(json_quote "${CLOSURE_SHA}")
  },
  "flags": {
    "host": $(json_quote "--target=x86_64-pc-windows-msvc -fms-runtime-lib=dll $([[ ${RELEASE} -eq 1 ]] && echo '-O3 -ffunction-sections -fdata-sections' || echo '-O2') -fno-exceptions -fno-rtti (C++; text_dwrite uses MSVC /EHsc /MD /O2)"),
    "lean": "--target=x86_64-w64-windows-gnu -O3 -DNDEBUG (== leanc -c)",
    "link": $(json_quote "--target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread -mwindows $([[ ${RELEASE} -eq 1 ]] && echo '-Wl,--gc-sections -s' || echo '-Wl,--gc-sections') -Wl,--stack,104857600")
  },
  "remote_host": $(json_quote "${REMOTE_HOST}"),
  "remote_dir": $(json_quote "${REMOTE_DIR}"),
  "timings_seconds": {
    "stage": $((T_STAGE - T_START)),
    "sync": $((T_SYNC - T_STAGE)),
    "remote_build": $((T_BUILD - T_SYNC)),
    "compile": $(sed -n 's/^TIMING compile_s=\([0-9]*\).*/\1/p' "${REMOTE_LOG}"),
    "link": $(sed -n 's/^TIMING .*link_s=\([0-9]*\).*/\1/p' "${REMOTE_LOG}"),
    "copy_back": $((T_END - T_BUILD)),
    "total": $((T_END - T_START))
  }
}
EOF
log "Built ${EXE_OUT} ($(stat -c %s "${EXE_OUT}") bytes) + receipt"
echo "${EXE_OUT}"

if [[ "${DEV_MODULE}" == 1 ]]; then
  MODULE_OUT="${OUT_DIR}/${EXE_NAME}.lpdev.dll"
  python3 - "${MODULE_OUT}" "${EXE_OUT}.receipt.json" <<'PY_MODULE'
import json,hashlib,sys
from pathlib import Path
module=Path(sys.argv[1]);receipt=Path(sys.argv[2]);data=json.loads(receipt.read_text())
data['dev_module']={'schema':'lakeport.dev-native-module/1','platform':'windows','moduleAbi':2,
 'path':str(module),'sha256':hashlib.sha256(module.read_bytes()).hexdigest(),'bytes':module.stat().st_size,
 'exports':['lp_dev_module_api'],
 'isolation':'private app/Std/Entry2Closure/instance registry; shared pinned Lean 4.35.0 libInit_shared.dll (_tls_index TLS); byte-only C API',
 'reclamation':'genuine FreeLibrary unload (zero local-exec TLS, zero static libc++ FlsAlloc); bounded pinned-generation cap=16 if OS pins',
 'runtime_link':json.loads((module.parent/'module-runtime-link.json').read_text())}
receipt.write_text(json.dumps(data,indent=2)+'\n')
PY_MODULE
fi
