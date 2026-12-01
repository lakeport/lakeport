#!/usr/bin/env bash
set -euo pipefail

# Capture original HOME before hermetic_init overrides HOME=$WORK/home
ORIG_HOME="${LAKEPORT_ORIG_HOME:-${HOME:-}}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERMETIC_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib.sh
source "${LAKEPORT_HERMETIC_LIB:-$HERMETIC_DIR/lib.sh}"

WORK_ARG="${WORK:-}"
TARGET_ARG="${TARGET:-}"
VERSION_ARG="${VERSION:-0.0.0-dev}"
NON_HERMETIC="${LAKEPORT_NON_HERMETIC:-0}"
NON_HERMETIC_REASON="${LAKEPORT_NON_HERMETIC_REASON:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --work) WORK_ARG="${2:?missing --work}"; shift 2 ;;
    --work=*) WORK_ARG="${1#*=}"; shift ;;
    --target) TARGET_ARG="${2:?missing --target}"; shift 2 ;;
    --target=*) TARGET_ARG="${1#*=}"; shift ;;
    --version) VERSION_ARG="${2:?missing --version}"; shift 2 ;;
    --version=*) VERSION_ARG="${1#*=}"; shift ;;
    --help|-h)
      echo "Usage: stages/80-audit.sh --work <dir> --target <target> --version <ver>"
      exit 0
      ;;
    *) echo "80-audit.sh: unknown option '$1'" >&2; exit 2 ;;
  esac
done

if [[ -z "$WORK_ARG" || -z "$TARGET_ARG" ]]; then
  echo "80-audit.sh: --work and --target (or WORK/TARGET env) are required" >&2
  exit 2
fi

hermetic_init "$WORK_ARG" "$TARGET_ARG"

BUNDLE_OUT="$(stage_out_of 70-bundle)"

STAGE_INPUTS=(
  "$WORK/stages/50-closure/receipt.json"
  "$WORK/stages/60-em-cache/receipt.json"
  "$WORK/stages/70-bundle/receipt.json"
  "$HERMETIC_ROOT/scripts/release/hermetic/stages/50-closure.sh"
  "$HERMETIC_ROOT/scripts/release/hermetic/stages/60-em-cache.sh"
  "$HERMETIC_ROOT/scripts/release/hermetic/stages/70-bundle.sh"
  "$HERMETIC_ROOT/scripts/release/hermetic/stages/80-audit.sh"
  "$HERMETIC_ROOT/scripts/release/hermetic/bundle.py"
)
stage_input "${STAGE_INPUTS[@]}"

rc=0
stage_begin 80-audit || rc=$?
if [[ "$rc" -eq 10 ]]; then
  exit 0
elif [[ "$rc" -ne 0 ]]; then
  exit "$rc"
fi

HOST_OS="$(uname -s)"
CONTRACT_PATH="$HERMETIC_ROOT/packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json"
RT_ARCHIVE="$BUNDLE_OUT/lakeport-runtime-${VERSION_ARG}-${TARGET}.tar.gz"
CLI_ARCHIVE="$BUNDLE_OUT/lakeport-${VERSION_ARG}-${TARGET}.tar.gz"
[[ "$TARGET" == win32-* ]] && CLI_ARCHIVE="$BUNDLE_OUT/lakeport-${VERSION_ARG}-${TARGET}.zip"

# 1. Always verify the produced bundle & CLI archive via bundle.py --verify + scratch prefix extraction
VERIFY_JSON="$STAGE_DIR/verify-bundle.json"
SCRATCH_PREFIX="$STAGE_DIR/scratch-prefix"
rm -rf "$SCRATCH_PREFIX"
mkdir -p "$SCRATCH_PREFIX"

if [[ -f "$CLI_ARCHIVE" && ( "$CLI_ARCHIVE" == *.tar.gz || "$CLI_ARCHIVE" == *.zip ) ]]; then
  if ! run_clean "$HERMETIC_PYTHON" -I "$(_hermetic_to_native_path "$HERMETIC_ROOT/scripts/release/hermetic/bundle.py")" \
      --contract "$(_hermetic_to_native_path "$CONTRACT_PATH")" \
      --verify "$(_hermetic_to_native_path "$CLI_ARCHIVE")" > "$VERIFY_JSON"; then
    stage_end failed "bundle.py --verify failed on $CLI_ARCHIVE"
    exit 1
  fi
  if [[ "$CLI_ARCHIVE" == *.zip ]]; then
    "$HERMETIC_PYTHON" -I -c 'import sys,zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' \
      "$(_hermetic_to_native_path "$CLI_ARCHIVE")" "$(_hermetic_to_native_path "$SCRATCH_PREFIX")"
  else
    tar -xzf "$CLI_ARCHIVE" -C "$SCRATCH_PREFIX"
  fi
elif [[ -f "$RT_ARCHIVE" ]]; then
  if ! run_clean "$HERMETIC_PYTHON" -I "$(_hermetic_to_native_path "$HERMETIC_ROOT/scripts/release/hermetic/bundle.py")" \
      --contract "$(_hermetic_to_native_path "$CONTRACT_PATH")" \
      --verify "$(_hermetic_to_native_path "$RT_ARCHIVE")" > "$VERIFY_JSON"; then
    stage_end failed "bundle.py --verify failed on $RT_ARCHIVE"
    exit 1
  fi
else
  stage_end failed "no release archive found under $BUNDLE_OUT"
  exit 1
fi

# Smoke check extracted CLI binary (and `lakeport setup --check --offline` when supported)
EXE_EXT=""
[[ "$TARGET" == win32-* ]] && EXE_EXT=".exe"
CLI_SMOKE_STATUS="skipped"
CLI_SETUP_CHECK_STATUS="skipped"
CLI_SETUP_CHECK_DETAIL=""
if [[ -f "$SCRATCH_PREFIX/bin/lakeport${EXE_EXT}" ]]; then
  if run_clean env "LAKEPORT_HOME=$(_hermetic_to_native_path "$STAGE_DIR/smoke-lp-home")" "$SCRATCH_PREFIX/bin/lakeport${EXE_EXT}" --version >/dev/null 2>&1; then
    CLI_SMOKE_STATUS="passed"
  else
    CLI_SMOKE_STATUS="failed"
  fi
  set +e
  SETUP_OUT="$(run_clean env \
    "LAKEPORT_HOME=$(_hermetic_to_native_path "$STAGE_DIR/smoke-lp-home")" \
    "LAKEPORT_RUNTIME_TARBALL=$(_hermetic_to_native_path "$SCRATCH_PREFIX/share/lakeport/runtime/lakeport-runtime-${VERSION_ARG}-${TARGET}.tar.gz")" \
    "$SCRATCH_PREFIX/bin/lakeport${EXE_EXT}" setup --web --check --offline --json 2>&1)"
  SETUP_RC=$?
  set -e
  if [[ "$SETUP_RC" -eq 0 ]]; then
    CLI_SETUP_CHECK_STATUS="passed"
  else
    CLI_SETUP_CHECK_STATUS="informational_nonzero"
    CLI_SETUP_CHECK_DETAIL="$(printf '%s' "$SETUP_OUT" | tail -n 5)"
  fi
fi
rm -rf "$SCRATCH_PREFIX" "$STAGE_DIR/smoke-lp-home"

# 2. On macOS/Windows (non-Linux), strace is unavailable -> record explicit unsupported cell
if [[ "$HOST_OS" != "Linux" ]]; then
  "$HERMETIC_PYTHON" -I - "$(_hermetic_to_native_path "$STAGE_OUT/audit-report.json")" "$HOST_OS" "$(_hermetic_to_native_path "$VERIFY_JSON")" "$CLI_SMOKE_STATUS" "$CLI_SETUP_CHECK_STATUS" "$CLI_SETUP_CHECK_DETAIL" <<'PY'
import json, pathlib, sys
report = {
    "schema": "lakeport.hermeticity-audit/1",
    "host_os": sys.argv[2],
    "strace_audit": {
        "status": "unsupported",
        "reason": f"strace is unavailable on {sys.argv[2]}",
    },
    "bundle_verify": json.loads(pathlib.Path(sys.argv[3]).read_text(encoding="utf-8")),
    "cli_version_smoke": sys.argv[4],
    "cli_setup_check": {"status": sys.argv[5], "detail": sys.argv[6]},
}
pathlib.Path(sys.argv[1]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
PY
  rm -rf "$SCRATCH_PREFIX" "$STAGE_DIR/smoke-lp-home"
  stage_end unsupported "strace unavailable on $HOST_OS (bundle.py --verify passed)"
  exit 0
fi

if ! command -v strace >/dev/null 2>&1; then
  python3 -I - "$STAGE_OUT/audit-report.json" "$HOST_OS" "$VERIFY_JSON" "$CLI_SMOKE_STATUS" <<'PY'
import json, pathlib, sys
report = {
    "schema": "lakeport.hermeticity-audit/1",
    "host_os": sys.argv[2],
    "strace_audit": {
        "status": "blocked",
        "reason": "strace binary not installed on Linux host",
    },
    "bundle_verify": json.loads(pathlib.Path(sys.argv[3]).read_text(encoding="utf-8")),
    "cli_version_smoke": sys.argv[4],
}
pathlib.Path(sys.argv[1]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
PY
  rm -rf "$SCRATCH_PREFIX" "$STAGE_DIR/smoke-lp-home"
  stage_end blocked "strace binary not installed on Linux host"
  exit 1
fi

# 3. Linux strace hermeticity audit: replay stages 50, 60, 70 under `strace -f -e trace=%file`
# Parse each stage's strace log immediately and remove passing raw logs to stay within disk budgets.
REPLAY_WORK="$STAGE_DIR/replay-work"
rm -rf "$REPLAY_WORK"
mkdir -p "$REPLAY_WORK/stages" "$REPLAY_WORK/home/.cache" "$REPLAY_WORK/tmp"

REPLAY_STAGES_LIST="${LAKEPORT_AUDIT_STAGES:-50-closure 60-em-cache 65-sdk-cache 70-bundle}"

# Link upstream stage directories from WORK into REPLAY_WORK (all inside WORK),
# excluding any stage that will be replayed fresh under strace.
for up_stage in 00-fetch 10-toolchains 20-webrt 30-android-runtime 40-cli 50-closure 60-em-cache 65-sdk-cache; do
  if [[ " $REPLAY_STAGES_LIST " == *" $up_stage "* ]]; then
    continue
  fi
  if [[ -d "$WORK/stages/$up_stage" ]]; then
    ln -s "$WORK/stages/$up_stage" "$REPLAY_WORK/stages/$up_stage"
  fi
done
STAGE_SUMMARY_FILES=()
AUDIT_FAILED=0

for replay_stage in $REPLAY_STAGES_LIST; do
  STRACE_FIFO="$STAGE_DIR/strace-${replay_stage}.fifo"
  SUMMARY_FILE="$STAGE_DIR/strace-${replay_stage}.summary.json"
  rm -f "$STRACE_FIFO" "$SUMMARY_FILE"
  mkfifo "$STRACE_FIFO"
  STAGE_SCRIPT="$HERMETIC_ROOT/scripts/release/hermetic/stages/${replay_stage}.sh"
  STAGE_ARGS=(--work "$REPLAY_WORK" --target "$TARGET")
  if [[ "$replay_stage" == "70-bundle" ]]; then
    STAGE_ARGS+=(--version "$VERSION_ARG" --out "$REPLAY_WORK/replay-out")
  fi
  echo "80-audit: replaying $replay_stage under strace -f -e trace=%file (streaming analyzer)..." >&2

  # Stream strace output directly into Python analyzer via FIFO (zero multi-GB log bloat on disk)
  python3 -I - "$WORK" "$ORIG_HOME" "$replay_stage" "$STRACE_FIFO" "$SUMMARY_FILE" "$HERMETIC_ROOT" <<'PY' &
import json, os, pathlib, pwd, re, sys

work_real = os.path.realpath(os.path.abspath(sys.argv[1]))
orig_home_arg = sys.argv[2]
stage_name = sys.argv[3]
fifo_path = pathlib.Path(sys.argv[4])
summary_path = pathlib.Path(sys.argv[5])
# The source checkout is a declared pipeline input even when it lives under the tasks
# prefix (e.g. a clean clone in a task dir). .lakeport/toolchain.json stays forbidden.
repo_real = os.path.realpath(os.path.abspath(sys.argv[6])) if len(sys.argv) > 6 and sys.argv[6] else ""

homes = set()
try:
    pw_home = pwd.getpwuid(os.getuid()).pw_dir
    if pw_home:
        homes.add(os.path.realpath(pw_home))
except KeyError:
    pass
if orig_home_arg and os.path.isabs(orig_home_arg):
    oh_real = os.path.realpath(orig_home_arg)
    if not (oh_real == work_real or oh_real.startswith(work_real + "/")):
        homes.add(oh_real)

forbidden_prefixes = []
tasks_prefixes = []
for h in sorted(homes):
    tasks_prefixes.append(os.path.normpath(os.path.join(h, ".cache/lakeport/tasks")))
    for rel in (
        ".cache/lakeport/shared",
        ".cache/lakeport-web-runtime",
        "Android",
        "shm-offload-20261110",
        ".elan",
    ):
        forbidden_prefixes.append(os.path.normpath(os.path.join(h, rel)))

def is_under(path: str, prefix: str) -> bool:
    return path == prefix or path.startswith(prefix + "/")

def check_forbidden(raw_path: str) -> str | None:
    if not raw_path or not raw_path.startswith("/"):
        return None
    norm = os.path.normpath(raw_path)
    candidates = [norm]
    try:
        rp = os.path.realpath(norm)
        if rp != norm:
            candidates.append(rp)
    except OSError:
        pass
    for p in candidates:
        if p.endswith("/.lakeport/toolchain.json"):
            return "forbidden:.lakeport/toolchain.json"
        for tp in tasks_prefixes:
            if is_under(p, tp) and not is_under(p, work_real) and not (repo_real and is_under(p, repo_real)):
                return f"forbidden:tasks-outside-WORK ({tp})"
        for fp in forbidden_prefixes:
            if is_under(p, fp):
                return f"forbidden:{fp}"
    return None

OPEN_RE = re.compile(r"^\s*\d+\s+(openat2?|open|creat|execve)\(([^)]*)\)\s*=\s*(.*)$")
DIRFD_RE = re.compile(r"^\s*\d+<([^>]+)>\s*,\s*\"([^\"]+)\"")
QUOTED_RE = re.compile(r"\"([^\"]+)\"")
RET_FD_RE = re.compile(r"^\d+<([^>]+)>")

traced_opens = 0
total_violations = 0
violations_sample = []
with fifo_path.open("r", encoding="utf-8", errors="replace") as f:
    for lineno, line in enumerate(f, 1):
        m = OPEN_RE.match(line)
        if not m:
            continue
        traced_opens += 1
        syscall, args_str, ret_str = m.group(1), m.group(2), m.group(3)
        paths_to_check = []
        rm = RET_FD_RE.match(ret_str.strip())
        if rm:
            paths_to_check.append(rm.group(1))
        if syscall in ("openat", "openat2"):
            dm = DIRFD_RE.match(args_str)
            if dm:
                dir_p, rel_p = dm.group(1), dm.group(2)
                paths_to_check.append(rel_p if rel_p.startswith("/") else os.path.join(dir_p, rel_p))
            else:
                qm = QUOTED_RE.search(args_str)
                if qm:
                    paths_to_check.append(qm.group(1))
        else:
            qm = QUOTED_RE.search(args_str)
            if qm:
                paths_to_check.append(qm.group(1))
        for p in paths_to_check:
            reason = check_forbidden(p)
            if reason:
                total_violations += 1
                if len(violations_sample) < 50:
                    violations_sample.append({
                        "stage": stage_name,
                        "line": lineno,
                        "syscall": syscall,
                        "path": p,
                        "reason": reason,
                        "raw": line.strip()[:300],
                    })
                break

summary = {
    "stage": stage_name,
    "traced_open_exec_calls": traced_opens,
    "violation_count": total_violations,
    "violations_sample": violations_sample,
    "detected_homes": sorted(homes),
    "forbidden_prefixes": forbidden_prefixes,
    "tasks_prefixes_except_work": tasks_prefixes,
}
summary_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
if total_violations or traced_opens == 0:
    sys.stderr.write(f"80-audit: {stage_name} FAILED (traced={traced_opens}, violations={total_violations})\n")
    for v in violations_sample[:10]:
        sys.stderr.write(f"  [{v['stage']}:{v['line']}] {v['reason']}: {v['path']}\n")
    raise SystemExit(1)
print(f"80-audit: {stage_name} clean ({traced_opens} open/exec calls, 0 forbidden hits)", flush=True)
PY
  ANALYZER_PID=$!

  STRACE_EXTRA_FLAGS=()
  if strace --seccomp-bpf -f -e trace=%file -o /dev/null /bin/true >/dev/null 2>&1; then
    STRACE_EXTRA_FLAGS+=(--seccomp-bpf)
  fi

  STRACE_RC=0
  strace "${STRACE_EXTRA_FLAGS[@]}" -f -y -e trace=%file -s 1024 -o "$STRACE_FIFO" \
      env -i \
      "PATH=/usr/local/bin:/usr/bin:/bin" \
      "HOME=$REPLAY_WORK/home" \
      "XDG_CACHE_HOME=$REPLAY_WORK/home/.cache" \
      "TMPDIR=$REPLAY_WORK/tmp" \
      "LANG=C" \
      "LC_ALL=C" \
      "SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-1767225600}" \
      "INPUTS=$REPLAY_WORK/inputs" \
      "OFFLINE=1" \
      "HERMETIC_HOST_LOCK_DIR=${HERMETIC_HOST_LOCK_DIR:-}" \
      "HERMETIC_LOCK_YIELD_S=${HERMETIC_LOCK_YIELD_S:-30}" \
      "LAKEPORT_ORIG_HOME=$ORIG_HOME" \
      "LAKEPORT_NON_HERMETIC=$NON_HERMETIC" \
      "LAKEPORT_NON_HERMETIC_REASON=$NON_HERMETIC_REASON" \
      "LAKEPORT_EMIT_LATEST_ALIAS=${LAKEPORT_EMIT_LATEST_ALIAS:-0}" \
      "LAKEPORT_INPUT_LOCK=${LAKEPORT_INPUT_LOCK:-$HERMETIC_ROOT/packages/lakeport-cli/release-inputs.lock.json}" \
      bash "$STAGE_SCRIPT" "${STAGE_ARGS[@]}" || STRACE_RC=$?

  STAGE_PARSE_RC=0
  wait "$ANALYZER_PID" || STAGE_PARSE_RC=$?
  rm -f "$STRACE_FIFO"

  if [[ "$STRACE_RC" -ne 0 ]]; then
    stage_end failed "strace replay of $replay_stage failed (exit $STRACE_RC)"
    exit 1
  fi
  STAGE_SUMMARY_FILES+=("$SUMMARY_FILE")
  if [[ "$STAGE_PARSE_RC" -ne 0 ]]; then
    AUDIT_FAILED=1
  fi
done

AUDIT_RC="$AUDIT_FAILED"
python3 -I - "$WORK" "$VERIFY_JSON" "$CLI_SMOKE_STATUS" "$CLI_SETUP_CHECK_STATUS" "$CLI_SETUP_CHECK_DETAIL" "$STAGE_OUT/audit-report.json" "$AUDIT_FAILED" "${STAGE_SUMMARY_FILES[@]}" <<'PY'
import json, os, pathlib, sys

work_real = os.path.realpath(os.path.abspath(sys.argv[1]))
verify_json_path = pathlib.Path(sys.argv[2])
cli_smoke_status = sys.argv[3]
cli_setup_status = sys.argv[4]
cli_setup_detail = sys.argv[5]
report_path = pathlib.Path(sys.argv[6])
audit_failed = int(sys.argv[7]) != 0
summary_files = [pathlib.Path(p) for p in sys.argv[8:]]

stages = {}
total_violations = 0
detected_homes = []
forbidden_prefixes = []
tasks_prefixes = []
for sf in summary_files:
    d = json.loads(sf.read_text(encoding="utf-8"))
    stages[d["stage"]] = {
        "traced_open_exec_calls": d["traced_open_exec_calls"],
        "violation_count": d["violation_count"],
        "violations_sample": d["violations_sample"],
    }
    total_violations += d["violation_count"]
    detected_homes = d["detected_homes"]
    forbidden_prefixes = d["forbidden_prefixes"]
    tasks_prefixes = d["tasks_prefixes_except_work"]

status = "passed" if (not audit_failed and total_violations == 0 and stages and all(r["traced_open_exec_calls"] > 0 for r in stages.values())) else "failed"
report = {
    "schema": "lakeport.hermeticity-audit/1",
    "host_os": "Linux",
    "work_real": work_real,
    "detected_homes": detected_homes,
    "forbidden_prefixes": forbidden_prefixes,
    "tasks_prefixes_except_work": tasks_prefixes,
    "strace_audit": {
        "status": status,
        "total_violations": total_violations,
        "stages": stages,
    },
    "bundle_verify": json.loads(verify_json_path.read_text(encoding="utf-8")),
    "cli_version_smoke": cli_smoke_status,
    "cli_setup_check": {"status": cli_setup_status, "detail": cli_setup_detail},
}
report_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print("80-audit report written:", report_path, "status=", status, flush=True)
PY

# Clean bulky replay artifacts (keep audit-report.json)
rm -rf "$REPLAY_WORK" "$SCRATCH_PREFIX" "$STAGE_DIR/smoke-lp-home"

if [[ "$AUDIT_RC" -ne 0 ]]; then
  stage_end failed "strace hermeticity audit detected forbidden path opens (see $STAGE_OUT/audit-report.json)"
  exit 1
fi

stage_end passed "strace audit of stages ($REPLAY_STAGES_LIST) passed with 0 forbidden opens and bundle.py --verify passed"
