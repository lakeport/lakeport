#!/usr/bin/env bash
# Reproducible Windows Compiled-Lean Native Host Conformance Runner (Gates 1–4)
#
# Runs locally on Linux (bash + Python 3.11+ only; ZERO local Linux compilers) and
# builds/executes strictly sequentially (--jobs 1) on the configured Windows SSH
# target once remote MemFree >= LAKEPORT_WIN_MIN_FREE_MIB (default 3072 MiB).
#
# Fail-closed provenance & safety invariants:
#   - Disk-backed scratch only (refuses /dev/shm for scratch and receipts)
#   - Dynamic local closure verification via verify_windows_provenance.py (no frozen
#     module count): verifies schema, LakeportWeb.Entry2.Root, every repo source SHA-256,
#     every .olean SHA-256, receipted tools & upstream .oleans, emitted-C digest list,
#     and current HEAD lakeport.h / lakeport_runtime.c hashes
#   - Live remote Windows COFF cache & toolchain verification via verify_windows_provenance.py:
#     never trusts manifest.json alone and never treats shared `!<arch>\n` ar container magic/hash
#     as proof of object target or compiler execution; inspects actual on-disk
#     libComponentEntry2Closure.a bytes/SHA-256, ar container magic, exact llvm-ar t member set,
#     and actual per-member COFF / COFF-bigobj AMD64 (0x8664) object headers bound to archive
#     SHA-256 and inspector SHA-256, plus libStd.a, inputs.sha256, live toolchain binaries/includes/
#     archives, compile_flags, leanc_equivalence, public_header_sha256, runtime_source_sha256, and
#     recomputed cache_key
#   - Strict #print axioms allowlist audit ({propext, Classical.choice, Quot.sound} only
#     across all 11 required conformance theorems)
#   - Single-export PE DLL isolation (dumpbin //exports == lp_dev_module_api)
#   - Real Win32/D2D/DirectWrite/UIA/two-generation DLL HMR execution in ONE host PID
#   - Automatic local & remote scratch cleanup on exit
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../../.." && pwd)"
WIN_DIR="${REPO_ROOT}/packages/lakeport-desktop/windows"
VERIFIER="${SCRIPT_DIR}/verify_windows_provenance.py"

REMOTE_HOST="${LAKEPORT_WIN_HOST:-windows-dev}"
REMOTE_BASE="${LAKEPORT_WIN_REMOTE_BASE:-/c/Users/russell/Lakeport/win-conformance}"
REMOTE_TC="${LAKEPORT_WIN_TOOLCHAIN:-/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows}"
REMOTE_CACHE="${LAKEPORT_WIN_CACHE:-/c/Users/russell/Lakeport/windows-runtime-435-cache}"
CLOSURE_DIR="${LAKEPORT_CLOSURE_DIR:-/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/closure}"
CLOSURE_SOURCE_ROOT="${LAKEPORT_CLOSURE_SOURCE_ROOT:-${REPO_ROOT}}"
MIN_FREE_MIB="${LAKEPORT_WIN_MIN_FREE_MIB:-3072}"
LOCAL_TMP_ROOT="${LAKEPORT_WIN_CONFORMANCE_TMP:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/windows-conformance}"
OUT_DIR="${LAKEPORT_WIN_CONFORMANCE_OUT:-${LOCAL_TMP_ROOT}/receipts}"
KEEP_REMOTE=0
PREFLIGHT_ONLY=0
SKIP_CLOSURE_TOOLS=0
SKIP_UPSTREAM_OLEANS=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) REMOTE_HOST="$2"; shift 2 ;;
    --out-dir) OUT_DIR="$2"; shift 2 ;;
    --closure-dir) CLOSURE_DIR="$2"; shift 2 ;;
    --closure-source-root) CLOSURE_SOURCE_ROOT="$2"; shift 2 ;;
    --min-free-mib) MIN_FREE_MIB="$2"; shift 2 ;;
    --keep-remote) KEEP_REMOTE=1; shift ;;
    --preflight-only) PREFLIGHT_ONLY=1; shift ;;
    -h|--help)
      echo "Usage: $0 [--host windows-dev] [--out-dir <dir>] [--closure-dir <dir>] [--closure-source-root <dir>] [--min-free-mib 3072] [--preflight-only] [--keep-remote]"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

log() { printf '[win-compiled-conformance] %s\n' "$*"; }
die() { printf '[win-compiled-conformance] FATAL: %s\n' "$*" >&2; exit 1; }

[[ -f "${VERIFIER}" ]] || die "missing provenance verifier: ${VERIFIER}"
[[ "${MIN_FREE_MIB}" =~ ^[0-9]+$ ]] || die "--min-free-mib must be a non-negative integer"
[[ "${REMOTE_HOST}" != -* && "${REMOTE_HOST}" != *$'\n'* ]] || die "invalid SSH target"
[[ "${REMOTE_TC}" =~ ^[A-Za-z0-9_:/.-]+$ && "${REMOTE_CACHE}" =~ ^[A-Za-z0-9_:/.-]+$ && "${REMOTE_BASE}" =~ ^[A-Za-z0-9_:/.-]+$ ]] \
  || die "remote paths contain unsupported characters"

python3 "${VERIFIER}" check-scratch-dir --path "${LOCAL_TMP_ROOT}" >/dev/null \
  || die "refusing /dev/shm for LOCAL_TMP_ROOT (${LOCAL_TMP_ROOT})"
python3 "${VERIFIER}" check-scratch-dir --path "${OUT_DIR}" >/dev/null \
  || die "refusing /dev/shm for OUT_DIR (${OUT_DIR})"
mkdir -p "${LOCAL_TMP_ROOT}" "${OUT_DIR}"
LOCAL_TMP_ROOT="$(cd "${LOCAL_TMP_ROOT}" && pwd -P)"
OUT_DIR="$(cd "${OUT_DIR}" && pwd -P)"
python3 "${VERIFIER}" check-scratch-dir --path "${LOCAL_TMP_ROOT}" >/dev/null || die "LOCAL_TMP_ROOT resolves into /dev/shm"
python3 "${VERIFIER}" check-scratch-dir --path "${OUT_DIR}" >/dev/null || die "OUT_DIR resolves into /dev/shm"

# 1. Local source, runtime, and dynamic closure provenance verification (zero local compilers)
HEAD_SHA="$(git -C "${REPO_ROOT}" rev-parse HEAD)"
LP_H="${REPO_ROOT}/packages/lakeport-web/host/lakeport.h"
LP_C="${REPO_ROOT}/packages/lakeport-web/host/lakeport_runtime.c"
[[ -f "${LP_H}" && -f "${LP_C}" ]] || die "missing lakeport.h / lakeport_runtime.c"
LP_H_SHA="$(sha256sum "${LP_H}" | awk '{print $1}')"
LP_C_SHA="$(sha256sum "${LP_C}" | awk '{print $1}')"
LAYOUT_C="${REPO_ROOT}/packages/lakeport-desktop/linux/layout_native.c"
RENDER_D2D="${WIN_DIR}/render_d2d.cpp"
LAYOUT_C_SHA="$(sha256sum "${LAYOUT_C}" | awk '{print $1}')"
RENDER_D2D_SHA="$(sha256sum "${RENDER_D2D}" | awk '{print $1}')"
log "HEAD=${HEAD_SHA}"
log "lakeport.h sha256=${LP_H_SHA}"
log "lakeport_runtime.c sha256=${LP_C_SHA}"
log "layout_native.c sha256=${LAYOUT_C_SHA}"
log "render_d2d.cpp sha256=${RENDER_D2D_SHA}"

RUN_ID="run-$(date -u +%Y%m%dT%H%M%SZ)-$$"
STAGE="$(mktemp -d "${LOCAL_TMP_ROOT}/stage.${RUN_ID}.XXXXXX")"
REMOTE_DIR="${REMOTE_BASE}/${RUN_ID}"
REMOTE_CREATED=0
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=15 "${REMOTE_HOST}")
cleanup() {
  rm -rf "${STAGE}"
  if [[ "${REMOTE_CREATED}" == 1 && "${KEEP_REMOTE}" != 1 ]]; then
    "${SSH[@]}" "rm -rf '${REMOTE_DIR}'" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

CLOSURE_RECEIPT="${CLOSURE_DIR}/receipt.json"
[[ -f "${CLOSURE_RECEIPT}" ]] || die "missing closure receipt: ${CLOSURE_RECEIPT}"
LOCAL_PROV_JSON="${STAGE}/local-provenance.json"
VERIFIER_FLAGS=()
[[ "${SKIP_CLOSURE_TOOLS}" == 1 ]] && VERIFIER_FLAGS+=(--skip-tools)
[[ "${SKIP_UPSTREAM_OLEANS}" == 1 ]] && VERIFIER_FLAGS+=(--skip-upstream-oleans)
python3 "${VERIFIER}" verify-local-closure \
  --receipt "${CLOSURE_RECEIPT}" \
  --repo-root "${CLOSURE_SOURCE_ROOT}" \
  --closure-dir "${CLOSURE_DIR}" \
  --out-json "${LOCAL_PROV_JSON}" \
  "${VERIFIER_FLAGS[@]}"

BUNDLE_LPCSS="${OUT_DIR}/bundle.lpcss"
python3 "${SCRIPT_DIR}/styles/generate_conformance_lpcss.py" "${BUNDLE_LPCSS}" --verify

# 2. Remote RAM + live Windows COFF closure-cache & toolchain provenance probe (read-only)
REMOTE_PROBE_RAW="${STAGE}/remote-probe.raw"
REMOTE_PROBE_JSON="${STAGE}/remote-probe.json"
"${SSH[@]}" "CACHE='${REMOTE_CACHE}' TC='${REMOTE_TC}' bash -s" <<'EOS' > "${REMOTE_PROBE_RAW}"
set -uo pipefail
echo "===MEMINFO==="
head -n 4 /proc/meminfo 2>/dev/null || true
echo "===MANIFEST==="
if [[ -f "${CACHE}/manifest.json" ]]; then
  cat "${CACHE}/manifest.json"
fi
echo ""
echo "===INPUTS_SHA256==="
if [[ -f "${CACHE}/inputs.sha256" ]]; then
  cat "${CACHE}/inputs.sha256"
fi
echo ""
echo "===CLOSURE_ARCHIVE==="
A="${CACHE}/libComponentEntry2Closure.a"
if [[ -f "${A}" ]]; then
  echo "EXISTS=1"
  echo "BYTES=$(stat -c %s "${A}")"
  echo "SHA256=$(sha256sum "${A}" | awk '{print $1}')"
  echo "AR_MAGIC_HEX=$(head -c 8 "${A}" | od -An -tx1 -v | tr -d ' \n\r')"
else
  echo "EXISTS=0"
fi
echo "===ARCHIVE_MEMBERS==="
if [[ -f "${A}" && -x "${TC}/bin/llvm-ar.exe" ]]; then
  "${TC}/bin/llvm-ar.exe" t "${A}" 2>/dev/null || true
fi
echo "===LIBSTD==="
S="${CACHE}/libStd.a"
if [[ -f "${S}" ]]; then
  echo "EXISTS=1"
  echo "BYTES=$(stat -c %s "${S}")"
  echo "SHA256=$(sha256sum "${S}" | awk '{print $1}')"
else
  echo "EXISTS=0"
fi
echo "===TOOLCHAIN==="
if [[ -x "${TC}/bin/clang.exe" && -x "${TC}/bin/llvm-ar.exe" && -x "${TC}/bin/lean.exe" && -d "${TC}/include" ]]; then
  echo "PRESENT=1"
  echo "TCW=$(cygpath -m "${TC}")"
  echo "LEAN_VERSION=$("${TC}/bin/lean.exe" --version 2>/dev/null | head -n1 | tr -d '\r')"
  echo "CLANG_VERSION=$("${TC}/bin/clang.exe" --version 2>/dev/null | head -n1 | tr -d '\r')"
  echo "CLANG_TARGET=$("${TC}/bin/clang.exe" -print-target-triple 2>/dev/null | tr -d '\r')"
  echo "CLANG_SHA=$(sha256sum "${TC}/bin/clang.exe" | awk '{print $1}')"
  echo "LLVM_AR_SHA=$(sha256sum "${TC}/bin/llvm-ar.exe" | awk '{print $1}')"
  echo "INCLUDE_DIGEST=$(cd "${TC}/include" && find lean clang -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | awk '{print $1}')"
  for a in lib/lean/libStd.a lib/lean/libInit.a lib/lean/libleanrt.a lib/libuv.a lib/libgmp.a lib/libc++.a lib/libc++abi.a lib/libunwind.a lib/libpthread.a; do
    k="$(basename "${a}" .a | tr -c 'A-Za-z0-9\n' '_' | tr 'a-z' 'A-Z')"
    if [[ -f "${TC}/${a}" ]]; then
      echo "SHA_${k}=$(sha256sum "${TC}/${a}" | awk '{print $1}')"
    else
      echo "SHA_${k}=missing"
    fi
  done
else
  echo "PRESENT=0"
fi
EOS

REMOTE_ARCHIVE_COPY="${STAGE}/remote-closure-archive.a"
MEMBER_INSP_JSON="${STAGE}/member-inspection.json"
if grep -q '^EXISTS=1$' "${REMOTE_PROBE_RAW}"; then
  if "${SSH[@]}" "cat '${REMOTE_CACHE}/libComponentEntry2Closure.a'" > "${REMOTE_ARCHIVE_COPY}" 2>/dev/null && [[ -s "${REMOTE_ARCHIVE_COPY}" ]]; then
    python3 "${VERIFIER}" inspect-coff-archive \
      --archive "${REMOTE_ARCHIVE_COPY}" \
      --out-json "${MEMBER_INSP_JSON}" >/dev/null || true
  fi
  rm -f "${REMOTE_ARCHIVE_COPY}"
fi

MEM_SUMMARY="$(python3 - "${REMOTE_PROBE_RAW}" "${REMOTE_PROBE_JSON}" "${MEMBER_INSP_JSON}" <<'PY'
import json, sys
from pathlib import Path

raw_path, out_path, insp_path = map(Path, sys.argv[1:4])
raw = raw_path.read_text(encoding="utf-8", errors="replace").replace("\r\n", "\n")

sections: dict[str, list[str]] = {}
cur = None
for line in raw.splitlines():
    if line.startswith("===") and line.endswith("==="):
        cur = line.strip("=")
        sections[cur] = []
    elif cur is not None:
        sections[cur].append(line)

def parse_kv(lines: list[str]) -> dict[str, str]:
    out = {}
    for l in lines:
        if "=" in l:
            k, v = l.split("=", 1)
            out[k.strip()] = v.strip()
    return out

mem_total_kb = 0
mem_free_kb = 0
for l in sections.get("MEMINFO", []):
    parts = l.split()
    if len(parts) >= 2 and parts[0] == "MemTotal:":
        mem_total_kb = int(parts[1])
    elif len(parts) >= 2 and parts[0] == "MemFree:":
        mem_free_kb = int(parts[1])

manifest_text = "\n".join(sections.get("MANIFEST", [])).strip()
manifest = None
if manifest_text:
    try:
        manifest = json.loads(manifest_text)
    except json.JSONDecodeError:
        manifest = None

inputs_lines = [l for l in sections.get("INPUTS_SHA256", []) if l.strip()]
inputs_text = ("\n".join(inputs_lines) + "\n") if inputs_lines else ""

member_inspection = None
if insp_path.is_file():
    try:
        member_inspection = json.loads(insp_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError:
        member_inspection = None

arch_kv = parse_kv(sections.get("CLOSURE_ARCHIVE", []))
members = [l.strip() for l in sections.get("ARCHIVE_MEMBERS", []) if l.strip()]
arch_obj = {
    "exists": arch_kv.get("EXISTS") == "1",
    "bytes": int(arch_kv["BYTES"]) if arch_kv.get("BYTES", "").isdigit() else None,
    "sha256": arch_kv.get("SHA256"),
    "ar_magic_hex": arch_kv.get("AR_MAGIC_HEX"),
    "members": members if arch_kv.get("EXISTS") == "1" else None,
    "member_inspection": member_inspection,
}

libstd_kv = parse_kv(sections.get("LIBSTD", []))
libstd_obj = {
    "exists": libstd_kv.get("EXISTS") == "1",
    "bytes": int(libstd_kv["BYTES"]) if libstd_kv.get("BYTES", "").isdigit() else None,
    "sha256": libstd_kv.get("SHA256"),
}

tc_kv = parse_kv(sections.get("TOOLCHAIN", []))
tc_obj = None
if tc_kv.get("PRESENT") == "1":
    tc_libs = {k[4:]: v for k, v in tc_kv.items() if k.startswith("SHA_")}
    tc_obj = {
        "toolchain_path": tc_kv.get("TCW", ""),
        "lean_version": tc_kv.get("LEAN_VERSION", ""),
        "clang_version": tc_kv.get("CLANG_VERSION", ""),
        "clang_target": tc_kv.get("CLANG_TARGET", ""),
        "clang_sha256": tc_kv.get("CLANG_SHA", ""),
        "llvm_ar_sha256": tc_kv.get("LLVM_AR_SHA", ""),
        "toolchain_include_digest": tc_kv.get("INCLUDE_DIGEST", ""),
        "toolchain_archive_sha256": tc_libs,
    }

probe = {
    "mem_total_kb": mem_total_kb,
    "mem_free_kb": mem_free_kb,
    "manifest": manifest,
    "inputs_sha256_text": inputs_text,
    "closure_archive": arch_obj,
    "libstd": libstd_obj,
    "toolchain": tc_obj,
}
out_path.write_text(json.dumps(probe, indent=2, sort_keys=True) + "\n", encoding="utf-8")
print(f"{mem_total_kb // 1024} {mem_free_kb // 1024}")
PY
)" || die "failed to parse remote probe output"

read -r MEM_TOTAL_MIB MEM_FREE_MIB <<< "${MEM_SUMMARY}"
log "remote=${REMOTE_HOST} MemTotal=${MEM_TOTAL_MIB}MiB MemFree=${MEM_FREE_MIB}MiB RequiredMinFree=${MIN_FREE_MIB}MiB"

CACHE_OK=0
cp -f "${LOCAL_PROV_JSON}" "${OUT_DIR}/${RUN_ID}.local-provenance.json"
cp -f "${REMOTE_PROBE_JSON}" "${OUT_DIR}/${RUN_ID}.remote-probe.json"
if [[ -f "${MEMBER_INSP_JSON}" ]]; then
  cp -f "${MEMBER_INSP_JSON}" "${OUT_DIR}/${RUN_ID}.member-inspection.json"
fi
if CACHE_VERDICT="$(python3 "${VERIFIER}" verify-remote-cache \
      --local-prov "${LOCAL_PROV_JSON}" \
      --remote-probe "${REMOTE_PROBE_JSON}" 2>&1)"; then
  CACHE_OK=1
  log "windows-runtime-cache=${CACHE_VERDICT}"
else
  log "windows-runtime-cache=REJECTED (${CACHE_VERDICT})"
fi

if [[ "${PREFLIGHT_ONLY}" == 1 ]]; then
  log "preflight-only complete"
  exit 0
fi

if [[ "${MIN_FREE_MIB}" -gt 0 && "${MEM_FREE_MIB}" -lt "${MIN_FREE_MIB}" ]]; then
  printf '[win-compiled-conformance] UNRUN_RAM_GUARD: remote MemFree=%s MiB < required %s MiB; refusing to launch Windows compiler.\n' \
    "${MEM_FREE_MIB}" "${MIN_FREE_MIB}" >&2
  exit 75
fi

if [[ "${CACHE_OK}" != 1 ]]; then
  die "remote Windows COFF closure cache failed provenance verification (${CACHE_VERDICT}); regenerate emitted closure C and rebuild ${REMOTE_CACHE}/libComponentEntry2Closure.a via build_windows_runtime.sh --jobs 1 before linking"
fi

# 3. Stage bounded source snapshot (Windows host + shared C + conformance Lean + driver + closure oleans)
mkdir -p "${STAGE}/host" "${STAGE}/lakeport-web/host" "${STAGE}/lakeport-host/native/dev" \
         "${STAGE}/lakeport-desktop/linux" "${STAGE}/lakeport-desktop/windows/host" \
         "${STAGE}/lakeport-desktop/windows/runtime" "${STAGE}/lean" "${STAGE}/driver" "${STAGE}/closure-lib"

cp -p "${LP_H}" "${LP_C}" "${STAGE}/host/"
# runtime_module.c includes "../../../lakeport-web/host/lakeport.h" relative to lakeport-host/native/dev/
cp -p "${LP_H}" "${STAGE}/lakeport-web/host/lakeport.h"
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
cp -p "${SCRIPT_DIR}/driver/win32_conformance_driver.cpp" \
      "${SCRIPT_DIR}/driver/win32_hmr_negative_acceptance.cpp" \
      "${SCRIPT_DIR}/driver/win32_hmr_loader_identity_probe.cpp" \
      "${SCRIPT_DIR}/driver/win32_host_tls_mismatch_probe.cpp" \
      "${SCRIPT_DIR}/driver/bad_abi_module.c" "${STAGE}/driver/"
cp -pr "${SCRIPT_DIR}/driver/neg_fixtures" "${STAGE}/driver/"
cp -p "${BUNDLE_LPCSS}" "${STAGE}/bundle.lpcss"
if [[ -d "${CLOSURE_DIR}/lib" ]]; then
  cp -pr "${CLOSURE_DIR}/lib/." "${STAGE}/closure-lib/"
fi

# Rewrite libleanrt.a export symbols locally into an owned module archive copy (same as build_windows_app.sh)
"${SSH[@]}" "cat '${REMOTE_CACHE}/manifest.json'" > "${STAGE}/windows-runtime-manifest.json"
"${SSH[@]}" "cat '${REMOTE_TC}/lib/lean/libleanrt.a'" > "${STAGE}/libleanrt-input.a"
python3 "${WIN_DIR}/private_module_archive.py" "${STAGE}/libleanrt-input.a" \
  "${STAGE}/libleanrt-module.a" "${STAGE}/windows-runtime-manifest.json"
rm -f "${STAGE}/libleanrt-input.a" "${STAGE}/remote-probe.raw"

cat <<'EOS' > "${STAGE}/run_remote.sh"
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
  "${LEAN}" --root="${WW}/lean" -o "${WW}/olean/${mod}.olean" -c "${WW}/c-gen/${mod}.c" "${WW}/lean/${mod}.lean"
done

check_ram "lean WindowsConformanceProofAudit"
"${LEAN}" --root="${WW}/lean" "${WW}/lean/WindowsConformanceProofAudit.lean" > axioms-audit.txt 2>&1
cat axioms-audit.txt
# Fast remote fail-closed allowlist guard (authoritative verification also runs locally via verify_windows_provenance.py)
if grep -E "sorryAx|ofReduceBool|trustCompiler|error:|warning:" axioms-audit.txt; then
  echo "FATAL axiom audit failed (forbidden axiom, warning, or error detected)" >&2
  exit 1
fi
awk '
  NF == 0 { next }
  /^\x27[^\x27]+\x27 does not depend on any axioms$/ { count++; next }
  /^\x27[^\x27]+\x27 depends on axioms: \[.*\]$/ {
    s = $0
    sub(/^.*\[/, "", s); sub(/\].*$/, "", s)
    n = split(s, arr, ",")
    for (i = 1; i <= n; i++) {
      gsub(/^[ \t]+|[ \t]+$/, "", arr[i])
      if (arr[i] != "" && arr[i] != "propext" && arr[i] != "Classical.choice" && arr[i] != "Quot.sound") {
        print "FATAL disallowed axiom: " arr[i] > "/dev/stderr"
        exit 1
      }
    }
    count++; next
  }
  { print "FATAL unexpected axiom-audit line: " $0 > "/dev/stderr"; exit 1 }
  END { if (count < 11) { print "FATAL expected >= 11 audited theorems, got " count > "/dev/stderr"; exit 1 } }
' axioms-audit.txt
echo "INFO [GATE4] remote #print axioms pre-check clean (authoritative local allowlist check runs after remote step)"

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

# Build the 3 real compiled-Lean PE DLL generations (Gen1, Gen2, BadRestore) against pinned Lean 4.35.0 libInit_shared.dll.a
echo "INFO [RUNTIME] libInit_shared.dll bytes=$(stat -c %s "${TC}/bin/libInit_shared.dll") sha256=$(sha256sum "${TC}/bin/libInit_shared.dll" | awk '{print $1}')"
echo "INFO [RUNTIME] libInit_shared.dll.a bytes=$(stat -c %s "${TC}/lib/lean/libInit_shared.dll.a") sha256=$(sha256sum "${TC}/lib/lean/libInit_shared.dll.a" | awk '{print $1}')"

link_lean_dll() {
  local name="$1" root_init="$2" mod_obj="$3"
  check_ram "link ${name}.lpdev.dll"
  "${CC}" "${HOST_CFLAGS[@]}" -I "${TCW}/include" "-DLP_ROOT_INIT=${root_init}" \
    -c host/lakeport_runtime.c -o "obj/host/rt_${name}.o"
  "${CC}" --target=x86_64-w64-windows-gnu -fuse-ld=lld -shared -pthread -Wl,--gc-sections,--exclude-all-symbols \
    -o "dist/${name}.lpdev.dll" obj/host/runtime_module.o "obj/host/rt_${name}.o" obj/host/lp2_win_msvc_compat.o \
    obj/lean/WindowsConformanceShared.o "${mod_obj}" \
    "${CACHEW}/libComponentEntry2Closure.a" "${CACHEW}/libStd.a" \
    "${TCW}/lib/lean/libInit_shared.dll.a" \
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
bash lakeport-desktop/windows/runtime/stage_msvc_runtime.sh dist/gen1.lpdev.dll dist "${REDIST}" "${DUMPBIN}" "${TC}/bin"
bash lakeport-desktop/windows/runtime/stage_msvc_runtime.sh dist/gen2.lpdev.dll dist "${REDIST}" "${DUMPBIN}" "${TC}/bin"
bash lakeport-desktop/windows/runtime/stage_msvc_runtime.sh dist/bad_restore.lpdev.dll dist "${REDIST}" "${DUMPBIN}" "${TC}/bin"

# Build negative bad-ABI DLL (MSVC zero-TLS so Gate 3d exercises module_loader.c ABI check directly)
MSVC_ENV_INC="${MSVC}/include;${KI}/ucrt;${KI}/um;${KI}/shared"
MSVC_ENV_LIB="${MSVC_LIB};${K}/Lib/10.0.26100.0/ucrt/x64;${KL}"
check_ram "bad_abi_module.dll"
env INCLUDE="${MSVC_ENV_INC}" LIB="${MSVC_ENV_LIB}" \
  "${CL}" -nologo -LD -MD -O2 -DLP_DEV_MODULE_BUILD=1 -D_CRT_SECURE_NO_WARNINGS -I lakeport-host \
  driver/bad_abi_module.c -Foobj/host/bad_abi_module.obj -Fedist/bad_abi_module.dll

# Build negative acceptance fixture DLLs (including legacy static-libleanrt.a local-exec gs:[58h][0] DLL)
mkdir -p dist/neg staging_neg
check_ram "neg_local_exec_static.lpdev.dll"
"${CC}" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -shared -pthread -Wl,--gc-sections,--exclude-all-symbols \
  -o dist/neg/neg_local_exec_static.lpdev.dll obj/host/runtime_module.o obj/host/rt_gen2.o obj/host/lp2_win_msvc_compat.o \
  obj/lean/WindowsConformanceShared.o obj/lean/WindowsConformanceGen2.o \
  "${CACHEW}/libComponentEntry2Closure.a" "${CACHEW}/libStd.a" \
  -Wl,--start-group "${TCW}/lib/lean/libInit.a" libleanrt-module.a -Wl,--end-group \
  -L "${TCW}/lib" -lc++ -lc++abi -lunwind -luv -lgmp \
  -lpsapi -luser32 -ladvapi32 -liphlpapi -luserenv -lws2_32 -ldbghelp -lole32 -lshell32 -lgdi32 -lbcrypt -licu -lm \
  -L "${MSVC_LIB}" -L "${K}/Lib/10.0.26100.0/ucrt/x64" -lvcruntime \
  "${TCW}/lib/libmsvcrt.a" "${TCW}/lib/libucrtbase.a" "${TCW}/lib/libmingwex.a"
echo "INFO [NEG_DLL] neg_local_exec_static.lpdev.dll bytes=$(stat -c %s dist/neg/neg_local_exec_static.lpdev.dll)"

for nf in neg_oversized_tls neg_nonzero_tls neg_reloc_tls neg_tls_callback neg_dying_worker neg_hanging_worker neg_api_audit; do
  check_ram "cl ${nf}.dll"
  env INCLUDE="${MSVC_ENV_INC}" LIB="${MSVC_ENV_LIB}" \
    "${CL}" -nologo -LD -MD -O2 -D_CRT_SECURE_NO_WARNINGS -I lakeport-host \
    "driver/neg_fixtures/${nf}.c" "-Foobj/host/${nf}.obj" "-Fedist/neg/${nf}.dll"
done
check_ram "cl neg_dyn_tls_ctor.dll"
env INCLUDE="${MSVC_ENV_INC}" LIB="${MSVC_ENV_LIB}" \
  "${CL}" -nologo -LD -MD -O2 -std:c++17 -EHsc -D_CRT_SECURE_NO_WARNINGS -I lakeport-host \
  driver/neg_fixtures/neg_dyn_tls_ctor.cpp -Foobj/host/neg_dyn_tls_ctor.obj -Fedist/neg/neg_dyn_tls_ctor.dll
check_ram "cl neg_unknown_rt_dep.dll + neg_unknown_rt_client.dll"
env INCLUDE="${MSVC_ENV_INC}" LIB="${MSVC_ENV_LIB}" \
  "${CL}" -nologo -LD -MD -O2 -D_CRT_SECURE_NO_WARNINGS \
  driver/neg_fixtures/neg_unknown_rt_dep.c -Foobj/host/neg_unknown_rt_dep.obj -Fedist/neg/neg_unknown_rt_dep.dll \
  -link -implib:obj/host/neg_unknown_rt_dep.lib
env INCLUDE="${MSVC_ENV_INC}" LIB="${MSVC_ENV_LIB}" \
  "${CL}" -nologo -LD -MD -O2 -D_CRT_SECURE_NO_WARNINGS -I lakeport-host \
  driver/neg_fixtures/neg_unknown_rt_client.c obj/host/neg_unknown_rt_dep.lib \
  -Foobj/host/neg_unknown_rt_client.obj -Fedist/neg/neg_unknown_rt_client.dll

# Build loader-identity negative fixtures: wrong-identity libInit_shared.dll (with matching import name),
# matching-shape user TLS callback DLL, wrong-runtime consumer DLL, TOCTOU replacement marker DLL, and
# real MinGW tlssup.o .CRT$XDB dynamic TLS constructor DLL.
check_ram "cl loader-identity fixtures"
mkdir -p obj/host/wrong_rt_tmp
env INCLUDE="${MSVC_ENV_INC}" LIB="${MSVC_ENV_LIB}" \
  "${CL}" -nologo -LD -MD -O2 -D_CRT_SECURE_NO_WARNINGS \
  driver/neg_fixtures/neg_wrong_init_shared.c -Foobj/host/neg_wrong_init_shared.obj \
  -Feobj/host/wrong_rt_tmp/libInit_shared.dll -link -implib:obj/host/libInit_shared_stub.lib
cp -f obj/host/wrong_rt_tmp/libInit_shared.dll dist/neg/neg_wrong_init_shared.dll
env INCLUDE="${MSVC_ENV_INC}" LIB="${MSVC_ENV_LIB}" \
  "${CL}" -nologo -LD -MD -O2 -D_CRT_SECURE_NO_WARNINGS -I lakeport-host \
  driver/neg_fixtures/neg_tls_callback_matching_shape.c obj/host/libInit_shared_stub.lib \
  -Foobj/host/neg_tls_callback_matching_shape.obj -Fedist/neg/neg_tls_callback_matching_shape.dll
env INCLUDE="${MSVC_ENV_INC}" LIB="${MSVC_ENV_LIB}" \
  "${CL}" -nologo -LD -MD -O2 -D_CRT_SECURE_NO_WARNINGS -I lakeport-host \
  driver/neg_fixtures/neg_wrong_rt_consumer.c obj/host/libInit_shared_stub.lib \
  -Foobj/host/neg_wrong_rt_consumer.obj -Fedist/neg/neg_wrong_rt_consumer.dll
env INCLUDE="${MSVC_ENV_INC}" LIB="${MSVC_ENV_LIB}" \
  "${CL}" -nologo -LD -MD -O2 -D_CRT_SECURE_NO_WARNINGS -I lakeport-host \
  driver/neg_fixtures/neg_toctou_marker.c \
  -Foobj/host/neg_toctou_marker.obj -Fedist/neg/neg_toctou_marker.dll
check_ram "clang neg_mingw_xd_ctor.dll"
"${CC}" --target=x86_64-w64-windows-gnu --sysroot="${TCW}" -isystem "${TCW}/include/clang" -I lakeport-host -fuse-ld=lld -shared -O2 \
  -o dist/neg/neg_mingw_xd_ctor.dll driver/neg_fixtures/neg_mingw_xd_ctor.c \
  "${TCW}/lib/lean/libInit_shared.dll.a" -lkernel32
for f in neg_wrong_init_shared neg_tls_callback_matching_shape neg_wrong_rt_consumer neg_toctou_marker neg_mingw_xd_ctor; do
  echo "INFO [NEG_DLL] ${f}.dll bytes=$(stat -c %s "dist/neg/${f}.dll") sha256=$(sha256sum "dist/neg/${f}.dll" | awk '{print $1}')"
done

# Build Windows host objects & conformance / negative acceptance drivers sequentially
for f in lakeport-host/native/json_mini.c lakeport-desktop/linux/lp2_wire_native.c lakeport-desktop/linux/lpcss_native.c \
         lakeport-desktop/linux/lp_native_pure.c lakeport-desktop/linux/layout_native.c \
         lakeport-host/native/native_text.c lakeport-host/native/native_style_engine.c; do
  check_ram "clang $(basename "$f")"
  "${CC}" "${HOST_CFLAGS[@]}" -std=c11 -w -c "$f" -o "obj/host/$(basename "$f" .c).o"
done
check_ram "clang effects_win.c"
"${CC}" "${HOST_CFLAGS[@]}" -std=c11 -Wall -Wno-unused-parameter -c lakeport-desktop/windows/effects_win.c -o obj/host/effects_win.o
check_ram "cl text_dwrite.cpp"
env INCLUDE="${MSVC_ENV_INC}" \
  "${CL}" -nologo -c -std:c++17 -EHsc -MD -O2 -DLAKEPORT_MSVC_STL_RUNTIME=1 -D_CRT_SECURE_NO_WARNINGS \
  -I lakeport-desktop/linux -I lakeport-desktop/windows lakeport-desktop/windows/text_dwrite.cpp -Foobj/host/text_dwrite.o
for f in lakeport-desktop/windows/render_d2d.cpp lakeport-desktop/windows/svg_d2d.cpp; do
  check_ram "clang $(basename "$f")"
  "${CC}" "${HOST_CFLAGS[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wall -Wno-unused-parameter -Wno-missing-field-initializers \
    -c "$f" -o "obj/host/$(basename "$f" .cpp).o"
done

HOST_COMMON_OBJS=(obj/host/render_d2d.o obj/host/svg_d2d.o obj/host/effects_win.o \
  obj/host/text_dwrite.o obj/host/layout_native.o obj/host/native_text.o obj/host/native_style_engine.o \
  obj/host/json_mini.o obj/host/lpcss_native.o obj/host/lp2_wire_native.o obj/host/lp_native_pure.o \
  obj/host/lp2_win_msvc_compat.o obj/host/module_loader.o)

link_host_driver() {
  local name="$1" src="$2"
  check_ram "cl ${name}.cpp"
  env INCLUDE="${MSVC_ENV_INC}" \
    "${CL}" -nologo -c -std:c++17 -EHsc -MD -O2 -DLAKEPORT_MSVC_STL_RUNTIME=1 -D_CRT_SECURE_NO_WARNINGS -Dssize_t=ptrdiff_t \
    -I host -I lakeport-host -I lakeport-desktop/windows/runtime -I lakeport-desktop/linux -I lakeport-desktop/windows \
    "${src}" "-Foobj/host/${name}.o"
  check_ram "link ${name}.exe"
  "${CC}" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread -Wl,--gc-sections \
    -o "dist/${name}.exe" "obj/host/${name}.o" "${HOST_COMMON_OBJS[@]}" \
    -L "${TCW}/lib" -lc++ -lc++abi -lunwind \
    -lpsapi -luser32 -ladvapi32 -lws2_32 -lole32 -loleaut32 -luuid -lshell32 -lgdi32 -lbcrypt -lm \
    -L "${MSVC_LIB}" -L "${K}/Lib/10.0.26100.0/ucrt/x64" -lmsvcprt -lvcruntime \
    "${TCW}/lib/libmsvcrt.a" "${TCW}/lib/libucrtbase.a" "${TCW}/lib/libmingwex.a" \
    -L "${KL}" -ld2d1 -ldwrite -lwindowscodecs -ldwmapi -lwinhttp
  bash lakeport-desktop/windows/runtime/stage_msvc_runtime.sh "dist/${name}.exe" dist "${REDIST}" "${DUMPBIN}"
  echo "INFO [EXE] ${name}.exe bytes=$(stat -c %s "dist/${name}.exe") sha256=$(sha256sum "dist/${name}.exe" | awk '{print $1}')"
}

link_host_driver win32_conformance_driver driver/win32_conformance_driver.cpp
link_host_driver win32_host_tls_mismatch_probe driver/win32_host_tls_mismatch_probe.cpp
link_host_driver win32_hmr_negative_acceptance driver/win32_hmr_negative_acceptance.cpp
link_host_driver win32_hmr_loader_identity_probe driver/win32_hmr_loader_identity_probe.cpp

# Step C: Execute Gates 1, 2, 3 in ONE host PID, then host TLS mismatch probe, then fresh-process loader identity probes, then negative acceptance + cap-16 suite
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

./dist/win32_host_tls_mismatch_probe.exe "${WIN_W}\\dist\\gen1.lpdev.dll"

./dist/win32_hmr_loader_identity_probe.exe wrong-preloaded \
  "${WIN_W}\\bundle.lpcss" \
  "${WIN_W}\\dist\\gen1.lpdev.dll" \
  "${WIN_W}\\dist\\gen2.lpdev.dll" \
  "${WIN_W}\\dist\\neg" \
  "${WIN_W}\\staging_probe_wrong"

./dist/win32_hmr_loader_identity_probe.exe fresh-unicode-and-reuse \
  "${WIN_W}\\bundle.lpcss" \
  "${WIN_W}\\dist\\gen1.lpdev.dll" \
  "${WIN_W}\\dist\\gen2.lpdev.dll" \
  "${WIN_W}\\dist\\neg" \
  "${WIN_W}\\staging_probe_unicode"

./dist/win32_hmr_negative_acceptance.exe \
  "${WIN_W}\\bundle.lpcss" \
  "${WIN_W}\\dist\\gen1.lpdev.dll" \
  "${WIN_W}\\dist\\gen2.lpdev.dll" \
  "${WIN_W}\\dist\\neg" \
  "${WIN_W}\\staging_neg"
EOS

(cd "${STAGE}" && find . -type f ! -name inputs.sha256 -printf '%P\n' | LC_ALL=C sort | xargs -d '\n' sha256sum) > "${STAGE}/inputs.sha256"

# 4. Ship snapshot & execute strictly sequential (--jobs 1) compile/audit/run on windows-dev
"${SSH[@]}" -n "mkdir -p '${REMOTE_DIR}'"
REMOTE_CREATED=1
tar -C "${STAGE}" --owner=0 --group=0 --numeric-owner -cf - . | "${SSH[@]}" "tar -C '${REMOTE_DIR}' -xmf -"

REMOTE_LOG="${OUT_DIR}/${RUN_ID}.log"
AXIOMS_LOCAL="${OUT_DIR}/${RUN_ID}.axioms-audit.txt"
"${SSH[@]}" -n "W='${REMOTE_DIR}' TC='${REMOTE_TC}' CACHE='${REMOTE_CACHE}' MIN_FREE_MIB='${MIN_FREE_MIB}' bash '${REMOTE_DIR}/run_remote.sh'" 2>&1 | sed -u 's/\r$//' | tee "${REMOTE_LOG}"

# Authoritative local allowlist verification of the remote #print axioms transcript
"${SSH[@]}" -n "cat '${REMOTE_DIR}/axioms-audit.txt'" | tr -d '\r' > "${AXIOMS_LOCAL}"
"${SSH[@]}" -n "cat '${REMOTE_DIR}/dist/conformance_frame.png'" > "${OUT_DIR}/${RUN_ID}.conformance_frame.png"
python3 "${VERIFIER}" verify-axiom-audit --audit-file "${AXIOMS_LOCAL}"

log "conformance run finished; receipt log: ${REMOTE_LOG}"
