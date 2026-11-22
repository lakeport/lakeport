#!/usr/bin/env bash
# Reproducible Windows Compiled-Lean Native Host Conformance Runner (Gates 1–4)
#
# Runs locally on Linux (bash + Python 3.11+ only; ZERO local Linux compilers) and
# builds/executes strictly sequentially (--jobs 1) on the configured Windows SSH
# target once remote MemFree >= LAKEPORT_WIN_MIN_FREE_MIB (default 3072 MiB).
#
# Enforces:
#   - Current HEAD runtime source hashes (lakeport.h / lakeport_runtime.c, including 29c96834)
#   - Verified 177-module Lean 4.35.0 closure receipt (0 mismatched, 0 missing)
#   - Zero sorry / native_decide / custom axioms (#print axioms audit)
#   - Single-export PE DLL isolation (dumpbin //exports == lp_dev_module_api)
#   - Real Win32/D2D/DirectWrite/UIA/two-generation DLL HMR execution in ONE host PID
#   - Automatic remote scratch cleanup on exit
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../../.." && pwd)"
WIN_DIR="${REPO_ROOT}/packages/lakeport-desktop/windows"

REMOTE_HOST="${LAKEPORT_WIN_HOST:-windows-dev}"
REMOTE_BASE="${LAKEPORT_WIN_REMOTE_BASE:-/c/Users/russell/Lakeport/win-conformance}"
REMOTE_TC="${LAKEPORT_WIN_TOOLCHAIN:-/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows}"
REMOTE_CACHE="${LAKEPORT_WIN_CACHE:-/c/Users/russell/Lakeport/windows-runtime-435-cache}"
CLOSURE_DIR="${LAKEPORT_CLOSURE_DIR:-/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/closure}"
MIN_FREE_MIB="${LAKEPORT_WIN_MIN_FREE_MIB:-3072}"
OUT_DIR="${SCRIPT_DIR}/.out-receipts"
KEEP_REMOTE=0
PREFLIGHT_ONLY=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) REMOTE_HOST="$2"; shift 2 ;;
    --out-dir) OUT_DIR="$2"; shift 2 ;;
    --closure-dir) CLOSURE_DIR="$2"; shift 2 ;;
    --min-free-mib) MIN_FREE_MIB="$2"; shift 2 ;;
    --keep-remote) KEEP_REMOTE=1; shift ;;
    --preflight-only) PREFLIGHT_ONLY=1; shift ;;
    -h|--help)
      echo "Usage: $0 [--host windows-dev] [--out-dir <dir>] [--closure-dir <dir>] [--min-free-mib 3072] [--preflight-only] [--keep-remote]"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

log() { printf '[win-compiled-conformance] %s\n' "$*"; }
die() { printf '[win-compiled-conformance] FATAL: %s\n' "$*" >&2; exit 1; }

# 1. Local source, runtime, and closure verification (zero local compilers)
HEAD_SHA="$(git -C "${REPO_ROOT}" rev-parse HEAD)"
LP_H="${REPO_ROOT}/packages/lakeport-web/host/lakeport.h"
LP_C="${REPO_ROOT}/packages/lakeport-web/host/lakeport_runtime.c"
[[ -f "${LP_H}" && -f "${LP_C}" ]] || die "missing lakeport.h / lakeport_runtime.c"
LP_H_SHA="$(sha256sum "${LP_H}" | awk '{print $1}')"
LP_C_SHA="$(sha256sum "${LP_C}" | awk '{print $1}')"
log "HEAD=${HEAD_SHA}"
log "lakeport.h sha256=${LP_H_SHA}"
log "lakeport_runtime.c sha256=${LP_C_SHA}"

CLOSURE_RECEIPT="${CLOSURE_DIR}/receipt.json"
[[ -f "${CLOSURE_RECEIPT}" ]] || die "missing closure receipt: ${CLOSURE_RECEIPT}"
python3 - "${CLOSURE_RECEIPT}" "${REPO_ROOT}" "${CLOSURE_DIR}" <<'PY'
import hashlib, json, sys
from pathlib import Path

receipt_path, repo_root, closure_dir = map(Path, sys.argv[1:4])
data = json.loads(receipt_path.read_text(encoding="utf-8"))
assert data.get("schema") == "lakeport.current-runtime-closure/1", f"unexpected schema: {data.get('schema')}"
modules = data["modules"]
assert len(modules) == 177, f"expected 177 modules, got {len(modules)}"
mismatched = 0
missing = 0
olean_checked = 0
c_present = 0
for m in modules:
    src_str = m["source"]
    marker = "/packages/"
    idx = src_str.find(marker)
    assert idx >= 0, f"unexpected source path: {src_str}"
    rel = src_str[idx + 1:]
    local_src = repo_root / rel
    if not local_src.is_file():
        missing += 1
        continue
    actual = hashlib.sha256(local_src.read_bytes()).hexdigest()
    if actual != m["source_sha256"]:
        mismatched += 1
    for art_path, art_sha in m.get("artifacts", {}).items():
        p = Path(art_path)
        if p.suffix == ".olean":
            assert p.is_file() and hashlib.sha256(p.read_bytes()).hexdigest() == art_sha, f"olean drift: {p}"
            olean_checked += 1
        elif p.suffix == ".c" and "/c/" in art_path and p.is_file():
            assert hashlib.sha256(p.read_bytes()).hexdigest() == art_sha, f"C artifact drift: {p}"
            c_present += 1
assert missing == 0 and mismatched == 0, f"closure drift: missing={missing} mismatched={mismatched}"
assert olean_checked == len(modules), f"incomplete olean closure: {olean_checked}/{len(modules)}"
print(
    f"PASS closure-receipt: modules={len(modules)} matched={len(modules)} "
    f"olean_checked={olean_checked} emitted_c_present={c_present} "
    f"receipt_sha256={hashlib.sha256(receipt_path.read_bytes()).hexdigest()}"
)
PY

mkdir -p "${OUT_DIR}"
BUNDLE_LPCSS="${OUT_DIR}/bundle.lpcss"
python3 "${SCRIPT_DIR}/styles/generate_conformance_lpcss.py" "${BUNDLE_LPCSS}" --verify

# 2. Remote RAM, session & Windows closure-cache preflight (fail closed if MemFree < MIN_FREE_MIB)
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=15 "${REMOTE_HOST}")
MEM_INFO="$("${SSH[@]}" "cat /proc/meminfo | head -n 4" 2>&1)" || die "SSH preflight failed: ${MEM_INFO}"
MEM_TOTAL_KB="$(printf '%s\n' "${MEM_INFO}" | awk '/^MemTotal:/ {print $2; exit}')"
MEM_FREE_KB="$(printf '%s\n' "${MEM_INFO}" | awk '/^MemFree:/ {print $2; exit}')"
MEM_FREE_MIB="$(( ${MEM_FREE_KB:-0} / 1024 ))"
MEM_TOTAL_MIB="$(( ${MEM_TOTAL_KB:-0} / 1024 ))"
log "remote=${REMOTE_HOST} MemTotal=${MEM_TOTAL_MIB}MiB MemFree=${MEM_FREE_MIB}MiB RequiredMinFree=${MIN_FREE_MIB}MiB"

REMOTE_CACHE_MANIFEST="$("${SSH[@]}" "cat '${REMOTE_CACHE}/manifest.json' 2>/dev/null" || true)"
CACHE_STATUS="$(python3 - "${REMOTE_CACHE_MANIFEST}" "${LP_H_SHA}" "${LP_C_SHA}" <<'PY'
import json, sys
raw, lp_h, lp_c = sys.argv[1:4]
if not raw.strip():
    print("MISSING")
    sys.exit(0)
m = json.loads(raw)
cnt = m.get("inputs_count")
ph = m.get("public_header_sha256")
rs = m.get("runtime_source_sha256")
arch = m.get("closure_archive_sha256")
if cnt == 177 and ph == lp_h and rs == lp_c:
    print(f"CURRENT modules={cnt} archive_sha256={arch}")
else:
    print(f"STALE modules={cnt} created={m.get('created_utc')} archive_sha256={arch}")
PY
)"
log "windows-runtime-cache=${CACHE_STATUS}"

if [[ "${PREFLIGHT_ONLY}" == 1 ]]; then
  log "preflight-only complete"
  exit 0
fi

if [[ "${MIN_FREE_MIB}" -gt 0 && "${MEM_FREE_MIB}" -lt "${MIN_FREE_MIB}" ]]; then
  printf '[win-compiled-conformance] UNRUN_RAM_GUARD: remote MemFree=%s MiB < required %s MiB; refusing to launch Windows compiler.\n' \
    "${MEM_FREE_MIB}" "${MIN_FREE_MIB}" >&2
  exit 75
fi

if [[ "${CACHE_STATUS}" != CURRENT* ]]; then
  die "remote Windows closure archive is ${CACHE_STATUS}; rebuild ${REMOTE_CACHE}/libComponentEntry2Closure.a for the 177-module HEAD closure (build_windows_runtime.sh --jobs 1) before linking"
fi

# 3. Stage bounded source snapshot (Windows host + shared C + conformance Lean + driver + closure oleans)
RUN_ID="run-$(date -u +%Y%m%dT%H%M%SZ)-$$"
STAGE="$(mktemp -d)"
REMOTE_DIR="${REMOTE_BASE}/${RUN_ID}"
cleanup() {
  rm -rf "${STAGE}"
  if [[ "${KEEP_REMOTE}" != 1 ]]; then
    "${SSH[@]}" "rm -rf '${REMOTE_DIR}'" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

mkdir -p "${STAGE}/host" "${STAGE}/lakeport-host/native/dev" "${STAGE}/lakeport-desktop/linux" \
         "${STAGE}/lakeport-desktop/windows/host" "${STAGE}/lakeport-desktop/windows/runtime" \
         "${STAGE}/lean" "${STAGE}/driver" "${STAGE}/closure-lib"

cp -p "${LP_H}" "${LP_C}" "${STAGE}/host/"
cp -p "${REPO_ROOT}/packages/lakeport-host/native/"*.c "${REPO_ROOT}/packages/lakeport-host/native/"*.h "${STAGE}/lakeport-host/native/"
cp -p "${REPO_ROOT}/packages/lakeport-host/native/dev/"*.c "${REPO_ROOT}/packages/lakeport-host/native/dev/"*.h "${STAGE}/lakeport-host/native/dev/"
cp -p "${REPO_ROOT}/packages/lakeport-desktop/linux/"*.h "${STAGE}/lakeport-desktop/linux/"
for f in lp2_wire_native.c lpcss_native.c lp_native_pure.c layout_native.c; do
  cp -p "${REPO_ROOT}/packages/lakeport-desktop/linux/${f}" "${STAGE}/lakeport-desktop/linux/"
done
for f in lakeport_windows_host.cpp dev_hmr.inc dev_watch.inc lakeport_plugin_win.h render_d2d.cpp render_d2d.h \
         svg_d2d.cpp svg_d2d.h effects_win.c effects_win.h native_http_buffered_win.h layout_win.h strings.h \
         text_dwrite.cpp text_dwrite.h; do
  cp -p "${WIN_DIR}/${f}" "${STAGE}/lakeport-desktop/windows/"
done
cp -p "${WIN_DIR}/host/"* "${STAGE}/lakeport-desktop/windows/host/"
cp -pr "${WIN_DIR}/runtime/crt-min" "${WIN_DIR}/runtime/lp2_win_msvc_compat.c" "${WIN_DIR}/runtime/stage_msvc_runtime.sh" \
       "${STAGE}/lakeport-desktop/windows/runtime/"
cp -p "${SCRIPT_DIR}/lean/"*.lean "${STAGE}/lean/"
cp -p "${SCRIPT_DIR}/driver/win32_conformance_driver.cpp" "${SCRIPT_DIR}/driver/bad_abi_module.c" "${STAGE}/driver/"
cp -p "${BUNDLE_LPCSS}" "${STAGE}/bundle.lpcss"
if [[ -d "${CLOSURE_DIR}/lib" ]]; then
  cp -pr "${CLOSURE_DIR}/lib/." "${STAGE}/closure-lib/"
fi

# Rewrite libleanrt.a export symbols locally into an owned module archive copy (same as build_windows_app.sh)
"${SSH[@]}" "cat '${REMOTE_CACHE}/manifest.json'" > "${STAGE}/windows-runtime-manifest.json"
"${SSH[@]}" "cat '${REMOTE_TC}/lib/lean/libleanrt.a'" > "${STAGE}/libleanrt-input.a"
python3 "${WIN_DIR}/private_module_archive.py" "${STAGE}/libleanrt-input.a" \
  "${STAGE}/libleanrt-module.a" "${STAGE}/windows-runtime-manifest.json"
rm -f "${STAGE}/libleanrt-input.a"

(cd "${STAGE}" && find . -type f ! -name inputs.sha256 -printf '%P\n' | LC_ALL=C sort | xargs -d '\n' sha256sum) > "${STAGE}/inputs.sha256"

# 4. Ship snapshot & execute strictly sequential (--jobs 1) compile/audit/run on windows-dev
"${SSH[@]}" "mkdir -p '${REMOTE_DIR}'"
tar -C "${STAGE}" --owner=0 --group=0 --numeric-owner -cf - . | "${SSH[@]}" "tar -C '${REMOTE_DIR}' -xmf -"

REMOTE_LOG="${OUT_DIR}/${RUN_ID}.log"
"${SSH[@]}" "W='${REMOTE_DIR}' TC='${REMOTE_TC}' CACHE='${REMOTE_CACHE}' MIN_FREE_MIB='${MIN_FREE_MIB}' bash -s" <<'EOS' 2>&1 | tr -d '\r' | tee "${REMOTE_LOG}"
set -euo pipefail
cd "${W}"
sha256sum -c --quiet inputs.sha256

check_ram() {
  local kb mib
  kb="$(awk '/^MemFree:/ {print $2; exit}' /proc/meminfo)"
  mib="$(( ${kb:-0} / 1024 ))"
  if [[ "${mib}" -lt "${MIN_FREE_MIB}" ]]; then
    echo "FATAL remote MemFree=${mib} MiB < ${MIN_FREE_MIB} MiB before $1" >&2
    exit 75
  fi
}

TCW="$(cygpath -m "${TC}")"
CACHEW="$(cygpath -m "${CACHE}")"
WW="$(cygpath -m "${W}")"
LEAN="${TC}/bin/lean.exe"
CC="${TC}/bin/clang.exe"
CL="/c/BuildTools/VC/Tools/MSVC/14.44.35207/bin/Hostx64/x64/cl.exe"
DUMPBIN="/c/BuildTools/VC/Tools/MSVC/14.44.35207/bin/Hostx64/x64/dumpbin.exe"
K="C:/Program Files (x86)/Windows Kits/10"
KI="${K}/Include/10.0.26100.0"
KL="${K}/Lib/10.0.26100.0/um/x64"
MSVC="C:/BuildTools/VC/Tools/MSVC/14.44.35207"
MSVC_LIB="${MSVC}/lib/x64"
REDIST="/c/BuildTools/VC/Redist/MSVC/14.44.35112/x64/Microsoft.VC143.CRT"

export TMP="${WW}/tmp" TEMP="${WW}/tmp"
mkdir -p tmp olean c-gen obj/lean obj/host dist staging

echo "INFO [TOOLCHAIN] lean=$("${LEAN}" --version | head -n1)"
echo "INFO [TOOLCHAIN] clang=$("${CC}" --version | head -n1)"

# Step A: Compile Lean 4.35.0 modules sequentially + run #print axioms audit
export LEAN_PATH="${WW}/olean;${WW}/closure-lib;${TCW}/lib/lean"
for mod in WindowsConformanceShared WindowsConformanceGen1 WindowsConformanceGen2 WindowsConformanceBadRestore; do
  check_ram "lean ${mod}"
  "${LEAN}" -o "${WW}/olean/${mod}.olean" -c "${WW}/c-gen/${mod}.c" "${WW}/lean/${mod}.lean"
done

check_ram "lean WindowsConformanceProofAudit"
"${LEAN}" "${WW}/lean/WindowsConformanceProofAudit.lean" > axioms-audit.txt 2>&1
cat axioms-audit.txt
if grep -E "sorryAx|ofReduceBool|trustCompiler|error:" axioms-audit.txt; then
  echo "FATAL axiom audit failed (forbidden axiom or error detected)" >&2
  exit 1
fi
echo "PASS [GATE4] Lean 4.35.0 proof & #print axioms audit clean (0 sorry, 0 native_decide, 0 custom axioms)"

# Step B: Compile generated Lean C & host objects sequentially (--jobs 1)
LEAN_CFLAGS=(--target=x86_64-w64-windows-gnu -O2 -DNDEBUG -w -nostdinc "--sysroot=${TCW}"
  -isystem "${TCW}/include/clang" -I "${TCW}/include" -pthread -fstack-clash-protection
  -ffp-contract=off -mno-incremental-linker-compatible -fdata-sections -ffunction-sections)
MSVC_INC=(-isystem "${MSVC}/include" -isystem "${KI}/ucrt" -isystem "${KI}/um" -isystem "${KI}/shared")
HOST_CFLAGS=(--target=x86_64-pc-windows-msvc -O2 -fms-runtime-lib=dll -DLAKEPORT_MSVC_STL_RUNTIME=1
  -D_CRT_SECURE_NO_WARNINGS -Dssize_t=ptrdiff_t "${MSVC_INC[@]}"
  -I host -I lakeport-host -I lakeport-desktop/windows/runtime -I lakeport-desktop/linux -I lakeport-desktop/windows)

for mod in WindowsConformanceShared WindowsConformanceGen1 WindowsConformanceGen2 WindowsConformanceBadRestore; do
  check_ram "clang ${mod}.c"
  "${CC}" "${LEAN_CFLAGS[@]}" -c "c-gen/${mod}.c" -o "obj/lean/${mod}.o"
done

check_ram "host runtime/compat"
"${CC}" "${HOST_CFLAGS[@]}" -c lakeport-desktop/windows/runtime/lp2_win_msvc_compat.c -o obj/host/lp2_win_msvc_compat.o
"${CC}" "${HOST_CFLAGS[@]}" -I "${TCW}/include" -c lakeport-host/native/dev/module_loader.c -o obj/host/module_loader.o
"${CC}" "${HOST_CFLAGS[@]}" -I "${TCW}/include" -DLP_DEV_MODULE_BUILD=1 -c lakeport-host/native/dev/runtime_module.c -o obj/host/runtime_module.o

# Build the 3 real compiled-Lean PE DLL generations (Gen1, Gen2, BadRestore)
link_lean_dll() {
  local name="$1" root_init="$2" mod_obj="$3"
  check_ram "link ${name}.lpdev.dll"
  "${CC}" "${HOST_CFLAGS[@]}" -I "${TCW}/include" "-DLP_ROOT_INIT=${root_init}" \
    -c host/lakeport_runtime.c -o "obj/host/rt_${name}.o"
  "${CC}" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -shared -pthread -Wl,--gc-sections,--exclude-all-symbols \
    -o "dist/${name}.lpdev.dll" obj/host/runtime_module.o "obj/host/rt_${name}.o" obj/host/lp2_win_msvc_compat.o \
    obj/lean/WindowsConformanceShared.o "${mod_obj}" \
    "${CACHEW}/libComponentEntry2Closure.a" "${CACHEW}/libStd.a" \
    -Wl,--start-group "${TCW}/lib/lean/libInit.a" libleanrt-module.a -Wl,--end-group \
    -L "${TCW}/lib" -lc++ -lc++abi -lunwind -luv -lgmp \
    -lpsapi -luser32 -ladvapi32 -liphlpapi -luserenv -lws2_32 -ldbghelp -lole32 -lshell32 -lgdi32 -lbcrypt -licu -lm \
    -L "${MSVC_LIB}" -L "${K}/Lib/10.0.26100.0/ucrt/x64" -lvcruntime \
    "${TCW}/lib/libmsvcrt.a" "${TCW}/lib/libucrtbase.a" "${TCW}/lib/libmingwex.a"
  "${DUMPBIN}" //exports "dist/${name}.lpdev.dll" > "dist/${name}.exports.txt"
  mapfile -t EXPS < <(awk '$1 ~ /^[0-9]+$/ && $2 ~ /^[0-9A-F]+$/ && $3 ~ /^[0-9A-F]+$/ {print $4}' "dist/${name}.exports.txt")
  [[ "${#EXPS[@]}" == 1 && "${EXPS[0]}" == lp_dev_module_api ]] || { cat "dist/${name}.exports.txt"; echo "FATAL export isolation ${name}"; exit 1; }
  echo "INFO [DLL] ${name}.lpdev.dll bytes=$(stat -c %s "dist/${name}.lpdev.dll") sha256=$(sha256sum "dist/${name}.lpdev.dll" | awk '{print $1}')"
}

link_lean_dll gen1 initialize_WindowsConformanceGen1 obj/lean/WindowsConformanceGen1.o
link_lean_dll gen2 initialize_WindowsConformanceGen2 obj/lean/WindowsConformanceGen2.o
link_lean_dll bad_restore initialize_WindowsConformanceBadRestore obj/lean/WindowsConformanceBadRestore.o

# Build negative bad-ABI DLL
check_ram "bad_abi_module.dll"
"${CC}" "${HOST_CFLAGS[@]}" -DLP_DEV_MODULE_BUILD=1 -c driver/bad_abi_module.c -o obj/host/bad_abi_module.o
"${CC}" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -shared -Wl,--exclude-all-symbols \
  -o dist/bad_abi_module.dll obj/host/bad_abi_module.o \
  -L "${MSVC_LIB}" -L "${K}/Lib/10.0.26100.0/ucrt/x64" -lvcruntime "${TCW}/lib/libmsvcrt.a" "${TCW}/lib/libucrtbase.a"

# Build Windows host objects & conformance driver sequentially
for f in lakeport-host/native/json_mini.c lakeport-desktop/linux/lp2_wire_native.c lakeport-desktop/linux/lpcss_native.c \
         lakeport-desktop/linux/lp_native_pure.c lakeport-desktop/linux/layout_native.c \
         lakeport-host/native/native_text.c lakeport-host/native/native_style_engine.c; do
  check_ram "clang $(basename "$f")"
  "${CC}" "${HOST_CFLAGS[@]}" -std=c11 -w -c "$f" -o "obj/host/$(basename "$f" .c).o"
done
check_ram "clang effects_win.c"
"${CC}" "${HOST_CFLAGS[@]}" -std=c11 -Wall -Wno-unused-parameter -c lakeport-desktop/windows/effects_win.c -o obj/host/effects_win.o
check_ram "cl text_dwrite.cpp"
env INCLUDE="${MSVC}/include;${KI}/ucrt;${KI}/um;${KI}/shared" \
  "${CL}" -nologo -c -std:c++17 -EHsc -MD -O2 -DLAKEPORT_MSVC_STL_RUNTIME=1 -D_CRT_SECURE_NO_WARNINGS \
  -I lakeport-desktop/linux -I lakeport-desktop/windows lakeport-desktop/windows/text_dwrite.cpp -Foobj/host/text_dwrite.o
for f in lakeport-desktop/windows/render_d2d.cpp lakeport-desktop/windows/svg_d2d.cpp; do
  check_ram "clang $(basename "$f")"
  "${CC}" "${HOST_CFLAGS[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wall -Wno-unused-parameter -Wno-missing-field-initializers \
    -c "$f" -o "obj/host/$(basename "$f" .cpp).o"
done
check_ram "clang win32_conformance_driver.cpp"
"${CC}" "${HOST_CFLAGS[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wall -Wno-unused-parameter -Wno-missing-field-initializers \
  -c driver/win32_conformance_driver.cpp -o obj/host/win32_conformance_driver.o

check_ram "link win32_conformance_driver.exe"
"${CC}" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread -Wl,--gc-sections \
  -o dist/win32_conformance_driver.exe \
  obj/host/win32_conformance_driver.o obj/host/render_d2d.o obj/host/svg_d2d.o obj/host/effects_win.o \
  obj/host/text_dwrite.o obj/host/layout_native.o obj/host/native_text.o obj/host/native_style_engine.o \
  obj/host/json_mini.o obj/host/lpcss_native.o obj/host/lp2_wire_native.o obj/host/lp_native_pure.o \
  obj/host/lp2_win_msvc_compat.o obj/host/module_loader.o \
  -L "${TCW}/lib" -lc++ -lc++abi -lunwind \
  -lpsapi -luser32 -ladvapi32 -lws2_32 -lole32 -loleaut32 -luuid -lshell32 -lgdi32 -lbcrypt -lm \
  -L "${MSVC_LIB}" -L "${K}/Lib/10.0.26100.0/ucrt/x64" -lvcruntime \
  "${TCW}/lib/libmsvcrt.a" "${TCW}/lib/libucrtbase.a" "${TCW}/lib/libmingwex.a" \
  -L "${KL}" -ld2d1 -ldwrite -lwindowscodecs -ldwmapi -lwinhttp

bash lakeport-desktop/windows/runtime/stage_msvc_runtime.sh dist/win32_conformance_driver.exe dist "${REDIST}" "${DUMPBIN}"
echo "INFO [EXE] win32_conformance_driver.exe bytes=$(stat -c %s dist/win32_conformance_driver.exe) sha256=$(sha256sum dist/win32_conformance_driver.exe | awk '{print $1}')"

# Step C: Execute Gates 1, 2, 3 in ONE host PID
WIN_W="$(cygpath -w "${W}")"
./dist/win32_conformance_driver.exe \
  "${WIN_W}\\bundle.lpcss" \
  "${WIN_W}\\dist\\gen1.lpdev.dll" \
  "${WIN_W}\\dist\\gen2.lpdev.dll" \
  "${WIN_W}\\dist\\bad_restore.lpdev.dll" \
  "${WIN_W}\\dist\\bad_abi_module.dll" \
  "${WIN_W}\\staging" \
  "${WIN_W}\\dist\\conformance_frame.png"

echo "INFO [PNG] conformance_frame.png bytes=$(stat -c %s dist/conformance_frame.png) sha256=$(sha256sum dist/conformance_frame.png | awk '{print $1}')"
EOS

log "conformance run finished; receipt log: ${REMOTE_LOG}"
