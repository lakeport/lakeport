#!/usr/bin/env bash
#
# Lakeport Desktop (Windows x64) — Lean 4.35 Entry2 runtime-closure cache builder
#
# Runs on Linux. Syncs the Lean-emitted Entry2 closure C sources to the Windows build host
# (default: `windows-dev`, MSYS2 bash over Tailscale), compiles them there with the OFFICIAL
# Lean 4.35.0 Windows toolchain's bundled clang using exactly the flags `leanc.exe` uses
# (x86_64-w64-windows-gnu, -O3 -DNDEBUG), archives them with the toolchain's llvm-ar into
#
#   <cache>/libComponentEntry2Closure.a
#
# and provides <cache>/libStd.a (a verified copy of the toolchain's own lib/lean/libStd.a).
# The cache is content-keyed: <cache>/manifest.json records the sha256 of every input C file
# (via <cache>/inputs.sha256), the compile flags, the toolchain identity (path, clang version,
# clang.exe / lean.h / runtime archive hashes) and the output hashes. A rerun whose computed key
# matches the manifest AND whose outputs still hash to the recorded values is a cache hit and
# skips the rebuild.
#
# The closure is the ordinary emitted C selected by .lakeport/toolchain.json.
# Its receipt must validate all module sources, C files and toolchain inputs.
# Application modules and roots are never admitted to this framework archive.
#
# Usage:
#   packages/lakeport-desktop/windows/build_windows_runtime.sh [options]
#
# Options:
#   --closure-c-dir <dir>   Lean-emitted closure C sources (default: repo entry2-root/closure-c)
#   --exclude-stem <stem>   additionally exclude <stem>.c (repeatable; e.g. app module stems)
#   --no-default-excludes   do not exclude ComponentEntry2Root
#   --jobs <n>              parallel compiles on the Windows host (default: remote nproc)
#   --force                 rebuild even on a cache hit
#   --check                 only report cache state (exit 0 = hit, 3 = miss/stale); no changes
#   --manifest-out <file>   local copy of the manifest
#                           (default: $LAKEPORT_WIN_RUNTIME_TMP/windows-runtime-cache-manifest.json)
#   -h, --help
#
# Environment:
#   LAKEPORT_WIN_HOST           required explicit SSH host alias
#   LAKEPORT_WIN_LEAN_TC        required remote toolchain path (MSYS)
#   LAKEPORT_WIN_RUNTIME_CACHE  required remote cache path (MSYS)
#   LAKEPORT_WIN_RUNTIME_TMP    disk scratch (default: LAKEPORT_TASK_DIR or user cache)
#
# Current receipt validation uses Python 3. Scratch is disk-backed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"

REMOTE_HOST="${LAKEPORT_WIN_HOST:-}"
REMOTE_TC="${LAKEPORT_WIN_LEAN_TC:-}"
REMOTE_CACHE="${LAKEPORT_WIN_RUNTIME_CACHE:-}"
LOCAL_TMP="${LAKEPORT_WIN_RUNTIME_TMP:-${LAKEPORT_TASK_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/windows-runtime}}"
CLOSURE_C_DIR=""
DEFAULT_EXCLUDES=(ComponentEntry2Root)
EXTRA_EXCLUDES=()
USE_DEFAULT_EXCLUDES=1
JOBS="${LAKEPORT_WIN_JOBS:-1}"
WIN_MIN_FREE_MIB="${LAKEPORT_WIN_MIN_FREE_MIB:-3072}"
FORCE=0
CHECK_ONLY=0
MANIFEST_OUT=""

usage() { sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed -e '$d' -e 's/^# \{0,1\}//' >&2; exit 2; }
log() { printf '[build_windows_runtime] %s\n' "$*" >&2; }
die() { printf '[build_windows_runtime] FATAL: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --closure-c-dir) [[ $# -ge 2 ]] || usage; CLOSURE_C_DIR="$2"; shift 2 ;;
    --exclude-stem)  [[ $# -ge 2 ]] || usage; EXTRA_EXCLUDES+=("$2"); shift 2 ;;
    --no-default-excludes) USE_DEFAULT_EXCLUDES=0; shift ;;
    --jobs)          [[ $# -ge 2 ]] || usage; JOBS="$2"; shift 2 ;;
    --force)         FORCE=1; shift ;;
    --check)         CHECK_ONLY=1; shift ;;
    --manifest-out)  [[ $# -ge 2 ]] || usage; MANIFEST_OUT="$2"; shift 2 ;;
    -h|--help)       usage ;;
    *) log "unknown argument: $1"; usage ;;
  esac
done

case "$(realpath -m "${LOCAL_TMP}")/" in /dev/shm/*) die "refusing to use /dev/shm for scratch (${LOCAL_TMP})" ;; esac
[[ -n "${REMOTE_HOST}" ]] || die "LAKEPORT_WIN_HOST must explicitly select the Windows SSH target"
[[ -n "${REMOTE_TC}" ]] || die "LAKEPORT_WIN_LEAN_TC must identify the remote Lean installation"
[[ -n "${REMOTE_CACHE}" ]] || die "LAKEPORT_WIN_RUNTIME_CACHE must identify the remote artifact cache"
[[ "${REMOTE_HOST}" != -* && "${REMOTE_HOST}" != *$'\n'* ]] || die "invalid SSH target"
[[ "${REMOTE_TC}" =~ ^[A-Za-z0-9_:/.-]+$ && "${REMOTE_CACHE}" =~ ^[A-Za-z0-9_:/.-]+$ ]] || die "remote paths contain unsupported shell characters"
mkdir -p "${LOCAL_TMP}"
LOCAL_TMP="$(cd "${LOCAL_TMP}" && pwd -P)"
case "${LOCAL_TMP}/" in /dev/shm/*) die "scratch resolves into /dev/shm" ;; esac
export TMPDIR="${LOCAL_TMP}"
df -h "${LOCAL_TMP}" >&2
mkdir -p "${LOCAL_TMP}"
export TMPDIR="${LOCAL_TMP}"
[[ -n "${MANIFEST_OUT}" ]] || MANIFEST_OUT="${LOCAL_TMP}/windows-runtime-cache-manifest.json"
SELECTED_C="$(python3 "${SCRIPT_DIR}/validate_current_closure.py")" || die "current closure validation failed"
[[ -z "${CLOSURE_C_DIR}" || "$(realpath "${CLOSURE_C_DIR}")" == "${SELECTED_C}" ]] || die "closure override differs from selected current receipt"
CLOSURE_C_DIR="${SELECTED_C}"
[[ -d "${CLOSURE_C_DIR}" ]] || die "closure C dir not found: ${CLOSURE_C_DIR}"
CLOSURE_C_DIR="$(cd "${CLOSURE_C_DIR}" && pwd)"
[[ -z "${JOBS}" || "${JOBS}" =~ ^[1-9][0-9]*$ ]] || die "--jobs must be a positive integer"
[[ "${WIN_MIN_FREE_MIB}" =~ ^[0-9]+$ ]] || die "LAKEPORT_WIN_MIN_FREE_MIB must be a non-negative integer"

SSH=(ssh -o BatchMode=yes -o ConnectTimeout=20 "${REMOTE_HOST}")
T0=$(date +%s)

# ---- 1. Actual public ABI/runtime input identity --------------------------------------------
LP2_H="${REPO_ROOT}/packages/lakeport-web/host/lakeport.h"
LP2_SHIM_C="${REPO_ROOT}/packages/lakeport-web/host/lakeport_runtime.c"
EXPECTED_LP2_H_SHA="$(sha256sum "${LP2_H}" | cut -d' ' -f1)"
EXPECTED_LP2_SHIM_SHA="$(sha256sum "${LP2_SHIM_C}" | cut -d' ' -f1)"

# ---- 2. Input set (byte-order sorted, exclusions applied) --------------------------------------
[[ ${#EXTRA_EXCLUDES[@]} -eq 0 ]] || die "selected framework inventory cannot be reduced by exclusions"
EXCLUDES=()
if [[ ${USE_DEFAULT_EXCLUDES} -eq 1 ]]; then EXCLUDES+=("${DEFAULT_EXCLUDES[@]}"); fi
if [[ ${#EXTRA_EXCLUDES[@]} -gt 0 ]]; then EXCLUDES+=("${EXTRA_EXCLUDES[@]}"); fi
EXCLUDES_SORTED="$(printf '%s\n' "${EXCLUDES[@]+"${EXCLUDES[@]}"}" | LC_ALL=C sort -u | sed '/^$/d')"

WORK="$(mktemp -d "${LOCAL_TMP}/winrt.XXXXXX")"
trap 'rm -rf "${WORK}"' EXIT

: > "${WORK}/files.txt"
while IFS= read -r f; do
  stem="${f%.c}"
  if [[ -n "${EXCLUDES_SORTED}" ]] && grep -qxF -- "${stem}" <<<"${EXCLUDES_SORTED}"; then continue; fi
  printf '%s\n' "${f}" >> "${WORK}/files.txt"
done < <(cd "${CLOSURE_C_DIR}" && find . -maxdepth 1 -type f -name '*.c' -printf '%f\n' | LC_ALL=C sort)
N_INPUTS=$(wc -l < "${WORK}/files.txt")
[[ ${N_INPUTS} -gt 0 ]] || die "no closure .c inputs after exclusions"
if [[ -n "${EXCLUDES_SORTED}" ]]; then
  while IFS= read -r ex; do
    [[ -f "${CLOSURE_C_DIR}/${ex}.c" ]] || log "note: excluded stem '${ex}' has no .c in the closure dir"
  done <<<"${EXCLUDES_SORTED}"
fi
(cd "${CLOSURE_C_DIR}" && xargs -d '\n' sha256sum -- < "${WORK}/files.txt") > "${WORK}/inputs.sha256"
INPUTS_DIGEST="$(sha256sum "${WORK}/inputs.sha256" | awk '{print $1}')"
log "inputs: ${N_INPUTS} C files from ${CLOSURE_C_DIR} (excluded: $(tr '\n' ' ' <<<"${EXCLUDES_SORTED}")) digest=${INPUTS_DIGEST}"

# ---- 3. Compile flags (== `leanc.exe -c -O3 -DNDEBUG`, expanded; see runtime/LINK.md) -----------
# leanc --print-cflags: -I <tc>/include -fstack-clash-protection -ffp-contract=off
#                       -mno-incremental-linker-compatible -fdata-sections -ffunction-sections
# leanc additionally (hidden, observed via `leanc -###`): -nostdsysteminc -nobuiltininc
#   -isystem <tc>/include/clang -isysroot <tc> -pthread  (driver spelling: -nostdinc --sysroot)
# The toolchain ships NO libc headers; Lean-emitted C only needs the freestanding set.
LEAN_CFLAGS_TEMPLATE='--target=x86_64-w64-windows-gnu -O3 -DNDEBUG -w -nostdinc --sysroot=@TC@ -isystem @TC@/include/clang -I @TC@/include -pthread -fstack-clash-protection -ffp-contract=off -mno-incremental-linker-compatible -fdata-sections -ffunction-sections'

# ---- 4. Remote toolchain identity ---------------------------------------------------------------
REMOTE_ID="$("${SSH[@]}" "TC='${REMOTE_TC}' bash -s" <<'EOS'
set -euo pipefail
[[ -x "${TC}/bin/clang.exe" && -f "${TC}/include/lean/lean.h" && -f "${TC}/lib/lean/libStd.a" ]] || { echo "ERR=toolchain-missing"; exit 0; }
TCW="$(cygpath -m "${TC}")"
echo "TCW=${TCW}"
echo "CLANG_VERSION=$("${TC}/bin/clang.exe" --version | head -n1 | tr -d '\r')"
echo "CLANG_TARGET=$("${TC}/bin/clang.exe" -print-target-triple | tr -d '\r')"
echo "LEAN_VERSION=$("${TC}/bin/lean.exe" --version 2>/dev/null | head -n1 | tr -d '\r')"
echo "CLANG_SHA=$(sha256sum "${TC}/bin/clang.exe" | awk '{print $1}')"
echo "LLVM_AR_SHA=$(sha256sum "${TC}/bin/llvm-ar.exe" | awk '{print $1}')"
echo "INCLUDE_DIGEST=$(cd "${TC}/include" && find lean clang -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | awk '{print $1}')"
for a in lib/lean/libStd.a lib/lean/libInit.a lib/lean/libleanrt.a lib/libuv.a lib/libgmp.a lib/libc++.a lib/libc++abi.a lib/libunwind.a lib/libpthread.a; do
  k="$(basename "${a}" .a | tr -c 'A-Za-z0-9\n' '_' | tr 'a-z' 'A-Z')"
  if [[ -f "${TC}/${a}" ]]; then echo "SHA_${k}=$(sha256sum "${TC}/${a}" | awk '{print $1}')"; else echo "SHA_${k}=missing"; fi
done
echo "NPROC=$(nproc)"
EOS
)" || die "cannot query toolchain on ${REMOTE_HOST}"
REMOTE_ID="$(tr -d '\r' <<<"${REMOTE_ID}")"
grep -q '^ERR=' <<<"${REMOTE_ID}" && die "Lean Windows toolchain not found at ${REMOTE_HOST}:${REMOTE_TC}"
rid() { sed -n "s/^$1=//p" <<<"${REMOTE_ID}" | head -n1; }
TCW="$(rid TCW)"; CLANG_VERSION="$(rid CLANG_VERSION)"; CLANG_SHA="$(rid CLANG_SHA)"
INCLUDE_DIGEST="$(rid INCLUDE_DIGEST)"; NPROC="$(rid NPROC)"
[[ -n "${JOBS}" ]] || JOBS="1"
LEAN_CFLAGS="${LEAN_CFLAGS_TEMPLATE//@TC@/${TCW}}"
TC_IDENTITY="$(grep -E '^(TCW|CLANG_VERSION|CLANG_TARGET|LEAN_VERSION|CLANG_SHA|LLVM_AR_SHA|INCLUDE_DIGEST|SHA_[A-Z_]+)=' <<<"${REMOTE_ID}" | LC_ALL=C sort)"

CACHE_KEY="$({
  echo "schema=lakeport.windows-runtime-cache/1"
  echo "inputs_digest=${INPUTS_DIGEST}"
  echo "excluded=$(tr '\n' ',' <<<"${EXCLUDES_SORTED}")"
  echo "cflags=${LEAN_CFLAGS_TEMPLATE}"
  echo "${TC_IDENTITY}"
} | sha256sum | awk '{print $1}')"
log "toolchain: ${TCW} (${CLANG_VERSION}); remote nproc=${NPROC}; cache key=${CACHE_KEY}"

# ---- 5. Cache probe -----------------------------------------------------------------------------
probe_cache() {
  "${SSH[@]}" "CACHE='${REMOTE_CACHE}' KEY='${CACHE_KEY}' TC='${REMOTE_TC}' bash -s" <<'EOS'
set -uo pipefail
M="${CACHE}/manifest.json"
[[ -f "${M}" ]] || { echo "MISS no-manifest"; exit 0; }
jget() { sed -n "s/^ *\"$1\": *\"\([^\"]*\)\".*/\1/p" "${M}" | head -n1; }
[[ "$(jget cache_key)" == "${KEY}" ]] || { echo "MISS key-changed $(jget cache_key)"; exit 0; }
for pair in "libComponentEntry2Closure.a:closure_archive_sha256" "libStd.a:libstd_sha256" "inputs.sha256:inputs_list_sha256"; do
  f="${pair%%:*}"; k="${pair##*:}"
  [[ -f "${CACHE}/${f}" ]] || { echo "MISS missing-${f}"; exit 0; }
  [[ "$(sha256sum "${CACHE}/${f}" | awk '{print $1}')" == "$(jget "${k}")" ]] || { echo "MISS hash-${f}"; exit 0; }
done
[[ "$(sha256sum "${TC}/lib/lean/libStd.a" | awk '{print $1}')" == "$(jget libstd_sha256)" ]] || { echo "MISS libstd-source-changed"; exit 0; }
echo "HIT"
EOS
}

fetch_manifest() {
  mkdir -p "$(dirname "${MANIFEST_OUT}")"
  "${SSH[@]}" "cat '${REMOTE_CACHE}/manifest.json'" | tr -d '\r' > "${MANIFEST_OUT}.tmp"
  mv -f "${MANIFEST_OUT}.tmp" "${MANIFEST_OUT}"
  "${SSH[@]}" "cat '${REMOTE_CACHE}/inputs.sha256'" | tr -d '\r' > "$(dirname "${MANIFEST_OUT}")/windows-runtime-cache-inputs.sha256"
}

PROBE="$(probe_cache | tr -d '\r')"
if [[ "${PROBE}" == HIT && ${FORCE} -eq 0 ]]; then
  fetch_manifest
  log "cache HIT (${CACHE_KEY}); nothing rebuilt in $(( $(date +%s) - T0 ))s"
  log "manifest: ${MANIFEST_OUT}"
  printf '%s\n' "${REMOTE_CACHE}/libComponentEntry2Closure.a" "${REMOTE_CACHE}/libStd.a"
  exit 0
fi
if [[ ${CHECK_ONLY} -eq 1 ]]; then
  log "cache ${PROBE}"
  exit 3
fi
log "cache state: ${PROBE}$([[ ${FORCE} -eq 1 ]] && echo ' (--force)'); rebuilding"

if [[ "${WIN_MIN_FREE_MIB}" -gt 0 ]]; then
  PRE_MEM_KB="$("${SSH[@]}" "awk '/^MemFree:/ {print \$2; exit}' /proc/meminfo 2>/dev/null" | tr -d '\r' || true)"
  PRE_MEM_MIB="$(( ${PRE_MEM_KB:-0} / 1024 ))"
  if [[ "${PRE_MEM_MIB}" -lt "${WIN_MIN_FREE_MIB}" ]]; then
    printf '[build_windows_runtime] FATAL: remote MemFree=%s MiB < required %s MiB (refusing to sync or launch Windows compiler)\n' \
      "${PRE_MEM_MIB}" "${WIN_MIN_FREE_MIB}" >&2
    exit 75
  fi
fi

# ---- 6. Sync sources (tar over ssh; rsync is not available on the MSYS host) -------------------
T_SYNC0=$(date +%s)
"${SSH[@]}" "mkdir -p '${REMOTE_CACHE}' && rm -rf '${REMOTE_CACHE}/src.new' && mkdir -p '${REMOTE_CACHE}/src.new/closure-c'"
tar -C "${CLOSURE_C_DIR}" --owner=0 --group=0 --numeric-owner -cf - -T "${WORK}/files.txt" \
  | "${SSH[@]}" "tar -C '${REMOTE_CACHE}/src.new/closure-c' -xmf -"
tar -C "${WORK}" -cf - inputs.sha256 | "${SSH[@]}" "tar -C '${REMOTE_CACHE}/src.new' -xmf -"
"${SSH[@]}" "cd '${REMOTE_CACHE}/src.new/closure-c' && sha256sum --quiet -c ../inputs.sha256" \
  || die "remote source hash verification failed"
python3 "${SCRIPT_DIR}/validate_current_closure.py" >/dev/null || die "closure changed during sync"
T_SYNC=$(( $(date +%s) - T_SYNC0 ))
log "synced ${N_INPUTS} sources (verified sha256 on ${REMOTE_HOST}) in ${T_SYNC}s"

# ---- 7. Remote parallel compile, archive, libStd copy, manifest ---------------------------------
json_escape() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; printf '%s' "${s}"; }
VARS_FILE="${WORK}/vars.env"
{
  printf 'TC=%q\n' "${REMOTE_TC}"
  printf 'CACHE=%q\n' "${REMOTE_CACHE}"
  printf 'JOBS=%q\n' "${JOBS}"
  printf 'LEAN_CFLAGS=%q\n' "${LEAN_CFLAGS}"
  printf 'CACHE_KEY=%q\n' "${CACHE_KEY}"
  printf 'N_INPUTS=%q\n' "${N_INPUTS}"
  printf 'INPUTS_DIGEST=%q\n' "${INPUTS_DIGEST}"
  printf 'T_SYNC=%q\n' "${T_SYNC}"
  printf 'J_SOURCE_DIR=%q\n' "$(json_escape "${CLOSURE_C_DIR}")"
  printf 'J_EXCLUDED=%q\n' "$(sed 's/.*/"&"/' <<<"${EXCLUDES_SORTED}" | paste -sd, -)"
  printf 'J_CLANG_VERSION=%q\n' "$(json_escape "${CLANG_VERSION}")"
  printf 'J_LEAN_VERSION=%q\n' "$(json_escape "$(rid LEAN_VERSION)")"
  printf 'CLANG_TARGET=%q\n' "$(rid CLANG_TARGET)"
  printf 'CLANG_SHA=%q\n' "${CLANG_SHA}"
  printf 'LLVM_AR_SHA=%q\n' "$(rid LLVM_AR_SHA)"
  printf 'INCLUDE_DIGEST=%q\n' "${INCLUDE_DIGEST}"
  printf 'TC_LIB_SHAS=%q\n' "$(grep '^SHA_' <<<"${REMOTE_ID}" | LC_ALL=C sort | tr '\n' ' ')"
  printf 'LP2_H_SHA=%q\n' "${EXPECTED_LP2_H_SHA}"
  printf 'LP2_SHIM_SHA=%q\n' "${EXPECTED_LP2_SHIM_SHA}"
  printf 'BUILD_HOST=%q\n' "${REMOTE_HOST}"
  printf 'WIN_MIN_FREE_MIB=%q\n' "${WIN_MIN_FREE_MIB}"
} > "${VARS_FILE}"
tar -C "${WORK}" -cf - vars.env | "${SSH[@]}" "tar -C '${REMOTE_CACHE}/src.new' -xmf -"

"${SSH[@]}" "CACHE='${REMOTE_CACHE}' bash -s" <<'EOS'
set -euo pipefail
# shellcheck disable=SC1091
source "${CACHE}/src.new/vars.env"
if [[ "${WIN_MIN_FREE_MIB:-3072}" -gt 0 && -r /proc/meminfo ]]; then
  mem_free_kb="$(awk '/^MemFree:/ {print $2; exit}' /proc/meminfo)"
  mem_free_mib="$(( ${mem_free_kb:-0} / 1024 ))"
  if [[ "${mem_free_mib}" -lt "${WIN_MIN_FREE_MIB}" ]]; then
    echo "[remote] FATAL: MemFree=${mem_free_mib} MiB < required ${WIN_MIN_FREE_MIB} MiB (refusing to launch Windows compiler)" >&2
    exit 1
  fi
fi
export TC LEAN_CFLAGS
CC="${TC}/bin/clang.exe"
AR="${TC}/bin/llvm-ar.exe"
BUILD="${CACHE}/build.$$"
rm -rf "${CACHE}"/build.* "${CACHE}/src"
mv "${CACHE}/src.new" "${CACHE}/src"
SRC="${CACHE}/src/closure-c"
mkdir -p "${BUILD}/obj" "${BUILD}/log"
export BUILD CC
export TMP="$(cygpath -m "${BUILD}")" TEMP="$(cygpath -m "${BUILD}")"

# leanc equivalence check on one input: explicit clang flags vs `leanc.exe -c -O3 -DNDEBUG -w`
first="$(head -n1 "${CACHE}/src/inputs.sha256" | awk '{print $2}')"
( cd "${SRC}" && "${CC}" ${LEAN_CFLAGS} -c "${first}" -o "${BUILD}/eq_clang.o" \
  && "${TC}/bin/leanc.exe" -O3 -DNDEBUG -w -c "${first}" -o "${BUILD}/eq_leanc.o" ) \
  || { echo "[remote] FATAL: equivalence compile failed" >&2; exit 1; }
if cmp -s "${BUILD}/eq_clang.o" "${BUILD}/eq_leanc.o"; then LEANC_EQ="identical"; else LEANC_EQ="differs"; fi
echo "[remote] leanc equivalence on ${first}: ${LEANC_EQ}" >&2

t0=$(date +%s)
awk '{print $2}' "${CACHE}/src/inputs.sha256" | (cd "${SRC}" && xargs -d '\n' -P "${JOBS}" -I{} bash -c '
  src="$1"; o="${BUILD}/obj/${src%.c}.o"
  if ! "${CC}" ${LEAN_CFLAGS} -c "${src}" -o "${o}" > "${BUILD}/log/${src%.c}.log" 2>&1; then
    echo "FAILED ${src}" >> "${BUILD}/failures.txt"
  fi' _ {})
t_compile=$(( $(date +%s) - t0 ))
if [[ -s "${BUILD}/failures.txt" ]]; then
  echo "[remote] FATAL: $(wc -l < "${BUILD}/failures.txt") closure compiles failed:" >&2
  head -n 20 "${BUILD}/failures.txt" >&2
  f1="$(head -n1 "${BUILD}/failures.txt" | awk '{print $2}')"
  tail -n 30 "${BUILD}/log/${f1%.c}.log" >&2 || true
  exit 1
fi
n_obj=$(find "${BUILD}/obj" -maxdepth 1 -name '*.o' | wc -l)
[[ "${n_obj}" -eq "${N_INPUTS}" ]] || { echo "[remote] FATAL: ${n_obj} objects for ${N_INPUTS} inputs" >&2; exit 1; }
echo "[remote] compiled ${n_obj} objects with -P ${JOBS} in ${t_compile}s" >&2

t1=$(date +%s)
awk '{print $2}' "${CACHE}/src/inputs.sha256" | sed 's/\.c$/.o/' > "${BUILD}/members.txt"
( cd "${BUILD}/obj" && xargs -d '\n' "${AR}" --format=gnu rcsD "${BUILD}/libComponentEntry2Closure.a" < "${BUILD}/members.txt" )
n_members=$("${AR}" t "${BUILD}/libComponentEntry2Closure.a" | wc -l)
[[ "${n_members}" -eq "${N_INPUTS}" ]] || { echo "[remote] FATAL: archive has ${n_members} members" >&2; exit 1; }
cp -f "${TC}/lib/lean/libStd.a" "${BUILD}/libStd.a"
cmp -s "${TC}/lib/lean/libStd.a" "${BUILD}/libStd.a" || { echo "[remote] FATAL: libStd copy differs" >&2; exit 1; }
t_archive=$(( $(date +%s) - t1 ))

mv -f "${BUILD}/libComponentEntry2Closure.a" "${CACHE}/libComponentEntry2Closure.a"
mv -f "${BUILD}/libStd.a" "${CACHE}/libStd.a"
cp -f "${CACHE}/src/inputs.sha256" "${CACHE}/inputs.sha256"

A_SHA=$(sha256sum "${CACHE}/libComponentEntry2Closure.a" | awk '{print $1}')
A_BYTES=$(stat -c %s "${CACHE}/libComponentEntry2Closure.a")
S_SHA=$(sha256sum "${CACHE}/libStd.a" | awk '{print $1}')
S_BYTES=$(stat -c %s "${CACHE}/libStd.a")
I_SHA=$(sha256sum "${CACHE}/inputs.sha256" | awk '{print $1}')
OBJ_DIGEST=$(cd "${BUILD}/obj" && xargs -d '\n' sha256sum < "${BUILD}/members.txt" | sha256sum | awk '{print $1}')
CACHEW="$(cygpath -m "${CACHE}")"; TCW="$(cygpath -m "${TC}")"
flags_json="$(for f in ${LEAN_CFLAGS}; do printf '"%s",' "${f}"; done | sed 's/,$//')"
libs_json="$(for kv in ${TC_LIB_SHAS}; do k="${kv%%=*}"; v="${kv#*=}"; printf '"%s": "%s",' "${k#SHA_}" "${v}"; done | sed 's/,$//')"
cat > "${CACHE}/manifest.json.tmp" <<JSON
{
  "schema": "lakeport.windows-runtime-cache/1",
  "cache_key": "${CACHE_KEY}",
  "created_utc": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "build_host": "${BUILD_HOST}",
  "cache_dir": "${CACHEW}",
  "toolchain_path": "${TCW}",
  "lean_version": "${J_LEAN_VERSION}",
  "clang_version": "${J_CLANG_VERSION}",
  "clang_target": "${CLANG_TARGET}",
  "clang_sha256": "${CLANG_SHA}",
  "llvm_ar_sha256": "${LLVM_AR_SHA}",
  "toolchain_include_digest": "${INCLUDE_DIGEST}",
  "toolchain_archive_sha256": { ${libs_json} },
  "compile_flags": [ ${flags_json} ],
  "leanc_equivalence": "${LEANC_EQ}",
  "leanc_equivalence_probe": "${first}",
  "jobs": ${JOBS},
  "source_dir_local": "${J_SOURCE_DIR}",
  "excluded_stems": [ ${J_EXCLUDED} ],
  "inputs_count": ${N_INPUTS},
  "inputs_digest": "${INPUTS_DIGEST}",
  "inputs_list": "inputs.sha256",
  "inputs_list_sha256": "${I_SHA}",
  "objects_digest": "${OBJ_DIGEST}",
  "closure_archive": "${CACHEW}/libComponentEntry2Closure.a",
  "closure_archive_sha256": "${A_SHA}",
  "closure_archive_bytes": ${A_BYTES},
  "closure_archive_members": ${n_members},
  "libstd": "${CACHEW}/libStd.a",
  "libstd_source": "${TCW}/lib/lean/libStd.a",
  "libstd_sha256": "${S_SHA}",
  "libstd_bytes": ${S_BYTES},
  "public_header_sha256": "${LP2_H_SHA}",
  "runtime_source_sha256": "${LP2_SHIM_SHA}",
  "timings_seconds": { "sync": ${T_SYNC}, "compile": ${t_compile}, "archive": ${t_archive} }
}
JSON
mv -f "${CACHE}/manifest.json.tmp" "${CACHE}/manifest.json"
rm -rf "${BUILD}"
echo "[remote] wrote ${CACHE}/manifest.json" >&2
EOS

python3 "${SCRIPT_DIR}/validate_current_closure.py" >/dev/null || die "closure changed during compile"
PROBE2="$(probe_cache | tr -d '\r')"
[[ "${PROBE2}" == HIT ]] || die "post-build cache verification failed: ${PROBE2}"
fetch_manifest
log "built and verified cache ${CACHE_KEY} in $(( $(date +%s) - T0 ))s"
log "manifest: ${MANIFEST_OUT}"
printf '%s\n' "${REMOTE_CACHE}/libComponentEntry2Closure.a" "${REMOTE_CACHE}/libStd.a"
