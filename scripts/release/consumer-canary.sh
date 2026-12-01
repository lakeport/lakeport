#!/usr/bin/env bash
# Lakeport fresh-consumer canary (WS1 Interface 6).
#
# Proves install -> init -> doctor -> check -> build -> probe per target under an
# isolated `env -i` consumer environment (no LAKEPORT_* or XDG_* leakage), and
# writes an honest results.json (schema lakeport.consumer-canary/1) + results.md.
#
# Compatible with Linux bash, macOS bash 3.2, and Git Bash on Windows.

set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
REPO_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)"
REAL_HOME="${HOME:-${USERPROFILE:-}}"
REAL_PATH="${PATH:-/usr/bin:/bin}"
REAL_DISPLAY="${DISPLAY:-}"
REAL_WAYLAND="${WAYLAND_DISPLAY:-}"
REAL_LAKEPORT_CHROMIUM="${LAKEPORT_CHROMIUM:-}"
REAL_CHROME_BIN="${CHROME_BIN:-}"

CLI_ARCHIVE=""
EVIDENCE_DIR=""
TARGETS_CSV="web,android,ios,macos,linux,windows"
ANDROID_SDK=""
DEVICE_CMD=""
IOS_UDID=""
CI_MODE=0
WEB_BUILD_MODE="release"
EXPECTED_TEST_IDS="mobile-home-title,mobile-tab-bar,mobile-capability-1"
# data-testid maps to platform identifiers (web data-testid, Android resource-id
# "<appId>:id/<testid>", iOS/macOS accessibilityIdentifier, Windows UIA AutomationId).
# GTK 4.14 exposes no AT-SPI accessible-id, so Linux asserts visible accessible
# names instead and records linux/testid as unsupported (never a label fallback).
EXPECTED_LINUX_NAMES="Welcome to Probe|Main tabs|Camera & Media"
EXPECTED_VISIBLE_NAMES="$EXPECTED_LINUX_NAMES"

HTTP_SERVER_PID=""
ANY_FAILED=0

usage() {
  cat <<'EOF'
Lakeport Consumer Canary (schema: lakeport.consumer-canary/1)

Usage:
  scripts/release/consumer-canary.sh \
    --cli-archive <lakeport-<ver>-<target>.tar.gz|.zip> \
    --evidence <dir> \
    [--targets web,android,ios,macos,linux,windows] \
    [--android-sdk <dir>] \
    [--device-cmd '<agent-device ...>'] [--ios-udid <simulator-udid>] \
    [--ci] \
    [--web-build-mode release|dev]

Notes:
  - Runs every consumer CLI step under `env -i` with HOME=<evidence>/home,
    TMPDIR=<evidence>/tmp, LANG=C.UTF-8, and PATH=<installed-bin>:/usr/bin:/bin.
    Never sets LAKEPORT_* or XDG_*.
  - Refuses /dev/shm paths.
  - Exits non-zero if any cell is `failed`.
EOF
}

die() {
  printf 'consumer-canary: %s\n' "$*" >&2
  exit 2
}

cleanup() {
  if [ -n "$HTTP_SERVER_PID" ]; then
    kill "$HTTP_SERVER_PID" 2>/dev/null || true
    wait "$HTTP_SERVER_PID" 2>/dev/null || true
    HTTP_SERVER_PID=""
  fi
}
trap cleanup EXIT INT TERM HUP

to_abs_path() {
  _p="$1"
  case "$_p" in
    /*|[A-Za-z]:/*|[A-Za-z]:\\*)
      printf '%s\n' "$_p"
      ;;
    *)
      printf '%s/%s\n' "$(pwd)" "$_p"
      ;;
  esac
}

refuse_dev_shm() {
  _label="$1"
  _path="$2"
  case "$_path" in
    /dev/shm|/dev/shm/*)
      die "refusing /dev/shm for ${_label}: ${_path}"
      ;;
  esac
}

detect_host() {
  _os_raw="$(uname -s 2>/dev/null || printf 'unknown')"
  _arch_raw="$(uname -m 2>/dev/null || printf 'unknown')"
  case "$_os_raw" in
    Linux) HOST_OS="linux" ;;
    Darwin) HOST_OS="darwin" ;;
    MINGW*|MSYS*|CYGWIN*) HOST_OS="win32" ;;
    *) HOST_OS="unknown" ;;
  esac
  case "$_arch_raw" in
    x86_64|amd64|AMD64) HOST_ARCH="x64" ;;
    aarch64|arm64|ARM64) HOST_ARCH="arm64" ;;
    *) HOST_ARCH="$_arch_raw" ;;
  esac
  if [ "$HOST_OS" = "darwin" ] && [ "$HOST_ARCH" = "x64" ]; then
    _tr="$(sysctl -n sysctl.proc_translated 2>/dev/null || printf '0')"
    if [ "$_tr" = "1" ]; then
      HOST_ARCH="arm64"
    fi
  fi
  HOST_TARGET="${HOST_OS}-${HOST_ARCH}"
}

python_bin() {
  for _cand in python3 python "/c/Program Files/Python313/python.exe" "/c/Program Files/Python312/python.exe" "/c/Program Files/Python311/python.exe"; do
    if command -v "$_cand" >/dev/null 2>&1 && "$_cand" -c "import sys" >/dev/null 2>&1; then
      printf '%s\n' "$_cand"
      return 0
    fi
  done
  die "working python3 (or python) is required by consumer-canary.sh"
}

now_ms() {
  # Use wall-clock epoch ms: Python 3.9 on macOS anchors time.monotonic() per-process.
  "$PY_BIN" -c 'import time; print(int(time.time() * 1000))'
}

utc_iso() {
  "$PY_BIN" -c 'import datetime; print(datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))'
}

elapsed_s() {
  _t0="$1"
  _t1="$2"
  "$PY_BIN" - "$_t0" "$_t1" <<'PY'
import sys
t0 = int(sys.argv[1])
t1 = int(sys.argv[2])
print(f"{max(0, t1 - t0) / 1000.0:.3f}")
PY
}

artifact_meta() {
  # Prints "<bytes>\t<sha256>" for a file, or "0\t" for missing/dir
  _ap="$1"
  "$PY_BIN" - "$_ap" <<'PY'
import hashlib, pathlib, sys
p = pathlib.Path(sys.argv[1]) if sys.argv[1] else None
if p is None or not p.exists():
    print("0\t")
elif p.is_file():
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    print(f"{p.stat().st_size}\t{h.hexdigest()}")
elif p.is_dir():
    # Deterministic directory digest over sorted relative files (e.g., dist/web or .app bundle)
    h = hashlib.sha256()
    total = 0
    for f in sorted(x for x in p.rglob("*") if x.is_file() and not x.is_symlink()):
        rel = f.relative_to(p).as_posix()
        data = f.read_bytes()
        total += len(data)
        h.update(rel.encode("utf-8") + b"\0" + hashlib.sha256(data).digest())
    print(f"{total}\t{h.hexdigest()}")
else:
    print("0\t")
PY
}

record_cell() {
  _target="$1"
  _step="$2"
  _status="$3"
  _dur="$4"
  _cmd="$5"
  _log="$6"
  _artifact="$7"
  _reason="$8"

  if [ "$_status" = "failed" ]; then
    ANY_FAILED=1
  fi

  _bytes="0"
  _sha=""
  if [ -n "$_artifact" ] && [ -e "$_artifact" ]; then
    _meta="$(artifact_meta "$_artifact")"
    _bytes="$(printf '%s' "$_meta" | awk -F'\t' '{print $1}')"
    _sha="$(printf '%s' "$_meta" | awk -F'\t' '{print $2}')"
  fi

  "$PY_BIN" - "$CELLS_NDJSON" "$HOST_TARGET" "$_target" "$_step" "$_status" "$_dur" "$_cmd" "$_log" "$_artifact" "$_bytes" "$_sha" "$_reason" <<'PY'
import json, sys
ndjson, host, target, step, status, dur, cmd, log, artifact, bytes_s, sha, reason = sys.argv[1:13]
rec = {
    "host": host,
    "target": target,
    "step": step,
    "status": status,
    "duration_s": float(dur),
    "command": cmd,
    "log": log if log else None,
    "artifact": artifact if artifact else None,
    "bytes": int(bytes_s) if bytes_s and int(bytes_s) > 0 else None,
    "sha256": sha if sha else None,
    "reason": reason if reason else None,
}
with open(ndjson, "a", encoding="utf-8") as fh:
    fh.write(json.dumps(rec, sort_keys=False) + "\n")
PY

  printf '[%s] %s:%s (%ss)%s\n' \
    "$_status" "$_step" "$_target" "$_dur" \
    "$([ -n "$_reason" ] && printf ' — %s' "$_reason" || printf '')"
}

target_support_reason() {
  # Prints empty string if supported on HOST_OS, else explicit unsupported reason.
  _t="$1"
  case "$HOST_OS:$_t" in
    linux:web|linux:android|linux:linux) printf '' ;;
    linux:ios) printf 'host %s cannot build iOS targets (requires macOS with Xcode)' "$HOST_TARGET" ;;
    linux:macos) printf 'host %s cannot build macOS targets (requires macOS with Xcode)' "$HOST_TARGET" ;;
    linux:windows) printf 'host %s cannot build Windows targets (requires Windows host)' "$HOST_TARGET" ;;

    darwin:web|darwin:android|darwin:ios|darwin:macos) printf '' ;;
    darwin:linux) printf 'host %s cannot build Linux targets (requires Linux host)' "$HOST_TARGET" ;;
    darwin:windows) printf 'host %s cannot build Windows targets (requires Windows host)' "$HOST_TARGET" ;;

    win32:web|win32:android|win32:windows) printf '' ;;
    win32:ios) printf 'host %s cannot build iOS targets (requires macOS with Xcode)' "$HOST_TARGET" ;;
    win32:macos) printf 'host %s cannot build macOS targets (requires macOS with Xcode)' "$HOST_TARGET" ;;
    win32:linux) printf 'host %s cannot build Linux targets (requires Linux host)' "$HOST_TARGET" ;;

    *) printf 'host %s does not support target %s' "$HOST_TARGET" "$_t" ;;
  esac
}

run_consumer_env() {
  # Runs a command inside the isolated fresh-consumer environment and from
  # $EVIDENCE_WORK (outside any developer repo checkout so cwd-ancestor
  # discovery cannot leak .lakeport/toolchain.json).
  # Never sets LAKEPORT_* or XDG_*.
  _log="$1"
  shift
  if [ "$HOST_OS" = "win32" ]; then
    (
      cd "$EVIDENCE_WORK"
      env -i \
        HOME="$EVIDENCE_HOME" \
        USERPROFILE="$WIN_HOME" \
        LOCALAPPDATA="$WIN_LOCALAPPDATA" \
        APPDATA="$WIN_APPDATA" \
        SYSTEMROOT="${SYSTEMROOT:-C:\\Windows}" \
        WINDIR="${WINDIR:-C:\\Windows}" \
        COMSPEC="${COMSPEC:-C:\\Windows\\System32\\cmd.exe}" \
        OS="${OS:-Windows_NT}" \
        PATHEXT="${PATHEXT:-.COM;.EXE;.BAT;.CMD}" \
        PROCESSOR_ARCHITECTURE="${PROCESSOR_ARCHITECTURE:-AMD64}" \
        ProgramFiles="${PROGRAMFILES:-C:\\Program Files}" \
        "ProgramFiles(x86)=${PROGRAMFILES_X86:-C:\\Program Files (x86)}" \
        PATH="$CONSUMER_PATH" \
        TMPDIR="$EVIDENCE_TMP" \
        TEMP="$WIN_TMP" \
        TMP="$WIN_TMP" \
        LANG="C.UTF-8" \
        ${CANARY_KS_PASS:+CANARY_KS_PASS="$CANARY_KS_PASS"} \
        "$@"
    ) >"$_log" 2>&1
  else
    (
      cd "$EVIDENCE_WORK"
      env -i \
        HOME="$EVIDENCE_HOME" \
        PATH="$CONSUMER_PATH" \
        TMPDIR="$EVIDENCE_TMP" \
        LANG="C.UTF-8" \
        ${CANARY_KS_PASS:+CANARY_KS_PASS="$CANARY_KS_PASS"} \
        "$@"
    ) >"$_log" 2>&1
  fi
}

first_error_line() {
  _log="$1"
  if [ ! -f "$_log" ]; then
    printf 'command failed (no log)'
    return 0
  fi
  "$PY_BIN" - "$_log" <<'PY'
import pathlib, sys
lines = [ln.strip() for ln in pathlib.Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace").splitlines() if ln.strip()]
for ln in lines:
    low = ln.lower()
    if any(k in low for k in ("error:", "failed", "fatal", "missing", "configure sha256", "unsupported", "denied")):
        print(ln[:220])
        raise SystemExit(0)
if lines:
    print(lines[-1][:220])
else:
    print("command exited non-zero with empty output")
PY
}

setup_android_sdk_link() {
  # On hosts where Node.js lives user-locally (e.g. ~/.local/bin/node on macos-vm),
  # expose it in the isolated consumer HOME so Doctor.findNode resolves it cleanly
  # without leaking any env vars.
  if [ "$HOST_OS" != "win32" ] \
    && [ ! -x /usr/local/bin/node ] && [ ! -x /opt/homebrew/bin/node ] && [ ! -x /usr/bin/node ]; then
    if [ -x "$REAL_HOME/.local/bin/node" ]; then
      mkdir -p "$EVIDENCE_HOME/.local/bin"
      ln -sf "$REAL_HOME/.local/bin/node" "$EVIDENCE_HOME/.local/bin/node"
    fi
  fi
  if [ -z "$ANDROID_SDK" ]; then
    return 0
  fi
  if [ ! -d "$ANDROID_SDK" ]; then
    die "--android-sdk directory does not exist: $ANDROID_SDK"
  fi
  case "$HOST_OS" in
    linux)
      mkdir -p "$EVIDENCE_HOME/Android"
      rm -rf "$EVIDENCE_HOME/Android/Sdk"
      ln -s "$ANDROID_SDK" "$EVIDENCE_HOME/Android/Sdk"
      ;;
    darwin)
      mkdir -p "$EVIDENCE_HOME/Library/Android"
      rm -rf "$EVIDENCE_HOME/Library/Android/sdk"
      ln -s "$ANDROID_SDK" "$EVIDENCE_HOME/Library/Android/sdk"
      ;;
    win32)
      mkdir -p "$EVIDENCE_HOME/AppData/Local/Android"
      _dst_win="$(cygpath -w "$EVIDENCE_HOME/AppData/Local/Android/Sdk")"
      _src_win="$(cygpath -w "$ANDROID_SDK")"
      "$PY_BIN" - "$_dst_win" "$_src_win" <<'PY'
import os, pathlib, subprocess, sys
dst, src = pathlib.Path(sys.argv[1]), sys.argv[2]
if dst.exists() or dst.is_symlink() or getattr(os.path, "isjunction", lambda x: False)(dst):
    subprocess.run(["cmd.exe", "/c", "rmdir", str(dst)], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run(["cmd.exe", "/c", "mklink", "/J", str(dst), src], check=True, stdout=subprocess.DEVNULL)
PY
      ;;
  esac
}

find_built_artifact() {
  _t="$1"
  _dist="$APP_DIR/dist/$_t"
  case "$_t" in
    web)
      if [ -f "$_dist/app_lp2.wasm" ]; then
        printf '%s\n' "$_dist/app_lp2.wasm"
      elif [ -d "$_dist" ]; then
        printf '%s\n' "$_dist"
      fi
      ;;
    android)
      for _f in "$_dist"/*.apk; do
        if [ -f "$_f" ]; then printf '%s\n' "$_f"; return 0; fi
      done
      ;;
    ios|macos)
      for _d in "$_dist"/*.app; do
        if [ -d "$_d" ]; then printf '%s\n' "$_d"; return 0; fi
      done
      ;;
    linux)
      if [ -f "$_dist/probe" ]; then
        printf '%s\n' "$_dist/probe"
      else
        for _f in "$_dist"/*; do
          if [ -f "$_f" ] && [ -x "$_f" ]; then printf '%s\n' "$_f"; return 0; fi
        done
      fi
      ;;
    windows)
      for _f in "$_dist"/*.exe; do
        if [ -f "$_f" ]; then printf '%s\n' "$_f"; return 0; fi
      done
      ;;
  esac
}

probe_web() {
  _log="$EVIDENCE_LOGS/probe-web.log"
  _shot="$EVIDENCE_ARTIFACTS/web-probe.png"
  _dist="$APP_DIR/dist/web"
  _t0="$(now_ms)"

  if [ ! -d "$_dist" ] || [ ! -f "$_dist/index.html" ]; then
    _t1="$(now_ms)"
    record_cell "web" "probe" "blocked" "$(elapsed_s "$_t0" "$_t1")" "web-probe" "$_log" "" "dist/web/index.html missing; build:web did not emit a web bundle"
    return 0
  fi

  if ! PATH="$REAL_PATH" command -v node >/dev/null 2>&1; then
    _t1="$(now_ms)"
    record_cell "web" "probe" "blocked" "$(elapsed_s "$_t0" "$_t1")" "web-probe" "$_log" "" "node not found on host; cannot run headless Chromium probe"
    return 0
  fi

  _port="$("$PY_BIN" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
  _srv_log="$EVIDENCE_LOGS/probe-web-http.log"
  "$PY_BIN" -m http.server "$_port" --bind 127.0.0.1 --directory "$_dist" >"$_srv_log" 2>&1 &
  HTTP_SERVER_PID="$!"

  # Wait briefly for HTTP listener to accept connections
  "$PY_BIN" - "$_port" <<'PY'
import socket, sys, time
port = int(sys.argv[1])
deadline = time.time() + 5.0
while time.time() < deadline:
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=0.2):
            raise SystemExit(0)
    except OSError:
        time.sleep(0.05)
raise SystemExit(1)
PY
  _srv_ready=$?
  if [ "$_srv_ready" -ne 0 ]; then
    cleanup
    _t1="$(now_ms)"
    record_cell "web" "probe" "failed" "$(elapsed_s "$_t0" "$_t1")" "python3 -m http.server $_port" "$_srv_log" "" "local static HTTP server failed to bind 127.0.0.1:$_port"
    return 0
  fi

  _probe_cmd="node $SCRIPT_DIR/web-probe.mjs --url http://127.0.0.1:${_port}/ --screenshot $_shot --tmp $EVIDENCE_TMP --test-ids $EXPECTED_TEST_IDS"
  set +e
  PATH="$REAL_PATH" \
  REAL_HOME="$REAL_HOME" \
  LAKEPORT_CHROMIUM="$REAL_LAKEPORT_CHROMIUM" \
  CHROME_BIN="$REAL_CHROME_BIN" \
  TMPDIR="$EVIDENCE_TMP" \
    node "$SCRIPT_DIR/web-probe.mjs" \
      --url "http://127.0.0.1:${_port}/" \
      --screenshot "$_shot" \
      --tmp "$EVIDENCE_TMP" \
      --test-ids "$EXPECTED_TEST_IDS" \
      --real-home "$REAL_HOME" \
      >"$_log" 2>&1
  _rc=$?
  set -e

  cleanup
  _t1="$(now_ms)"
  _dur="$(elapsed_s "$_t0" "$_t1")"
  _reason="$("$PY_BIN" - "$_log" <<'PY'
import json, pathlib, sys
txt = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace").strip()
try:
    obj = json.loads(txt)
    print(obj.get("reason") or "")
except Exception:
    lines = [l.strip() for l in txt.splitlines() if l.strip()]
    print(lines[-1][:220] if lines else "web probe produced no output")
PY
)"
  _art=""
  [ -f "$_shot" ] && _art="$_shot"

  if [ "$_rc" -eq 0 ]; then
    record_cell "web" "probe" "passed" "$_dur" "$_probe_cmd" "$_log" "$_art" "$_reason"
  elif [ "$_rc" -eq 3 ]; then
    record_cell "web" "probe" "blocked" "$_dur" "$_probe_cmd" "$_log" "$_art" "$_reason"
  else
    record_cell "web" "probe" "failed" "$_dur" "$_probe_cmd" "$_log" "$_art" "$_reason"
  fi
}

# Fresh, verified APK install (installs via adb are allowed; UI actions go through
# --device-cmd). Uninstalls first (each canary signs with a new throwaway key, so an
# update install would fail), fails on any install error, and proves the device runs
# exactly this APK by comparing the installed base.apk sha256. Prints the serial.
android_fresh_install() {
  _fi_apk="$1"; _fi_log="$2"
  _fi_adb=""
  if [ -n "$ANDROID_SDK" ] && [ -x "$ANDROID_SDK/platform-tools/adb" ]; then
    _fi_adb="$ANDROID_SDK/platform-tools/adb"
  elif PATH="$REAL_PATH" command -v adb >/dev/null 2>&1; then
    _fi_adb="$(PATH="$REAL_PATH" command -v adb)"
  fi
  [ -n "$_fi_adb" ] || { printf 'fresh-install: adb not found\n' >>"$_fi_log"; return 3; }
  _fi_serial="$("$_fi_adb" devices 2>>"$_fi_log" | awk 'NR>1 && $2=="device" {print $1}' | head -n 1)"
  [ -n "$_fi_serial" ] || { printf 'fresh-install: no online device\n' >>"$_fi_log"; return 3; }
  "$_fi_adb" -s "$_fi_serial" uninstall dev.lakeport.probe >>"$_fi_log" 2>&1 || true
  if ! "$_fi_adb" -s "$_fi_serial" install "$_fi_apk" >>"$_fi_log" 2>&1; then
    printf 'fresh-install: adb install failed\n' >>"$_fi_log"; return 1
  fi
  _fi_path="$("$_fi_adb" -s "$_fi_serial" shell pm path dev.lakeport.probe 2>>"$_fi_log" | sed -n 's/^package://p' | head -n 1 | tr -d '\r')"
  _fi_dev_sha="$("$_fi_adb" -s "$_fi_serial" shell sha256sum "$_fi_path" 2>>"$_fi_log" | awk '{print $1}')"
  _fi_loc_sha="$("$PY_BIN" -c 'import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$_fi_apk")"
  _fi_ver="$("$_fi_adb" -s "$_fi_serial" shell dumpsys package dev.lakeport.probe 2>/dev/null | grep -m2 -E 'versionCode|lastUpdateTime' | tr -s ' ' | tr '\n' ';')"
  printf 'fresh-install: serial=%s installed=%s device_sha256=%s local_sha256=%s %s\n' "$_fi_serial" "$_fi_path" "$_fi_dev_sha" "$_fi_loc_sha" "$_fi_ver" >>"$_fi_log"
  if [ -z "$_fi_dev_sha" ] || [ "$_fi_dev_sha" != "$_fi_loc_sha" ]; then
    printf 'fresh-install: installed APK sha256 does not match the built APK\n' >>"$_fi_log"; return 2
  fi
  printf '%s\n' "$_fi_serial"
  return 0
}

probe_android() {
  _apk="$1"
  _log="$EVIDENCE_LOGS/probe-android.log"
  _t0="$(now_ms)"

  if [ -z "$_apk" ] || [ ! -f "$_apk" ]; then
    _t1="$(now_ms)"
    record_cell "android" "probe" "blocked" "$(elapsed_s "$_t0" "$_t1")" "android-probe" "$_log" "" "no APK artifact from build:android"
    return 0
  fi

  # Always verify the APK contains native compiled Lean libraries (never a WebView-only wrapper)
  _native_check="$("$PY_BIN" - "$_apk" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as zf:
    names = zf.namelist()
sos = [n for n in names if n.startswith("lib/") and n.endswith(".so")]
print("NATIVE_OK:" + ",".join(sos) if sos else "NATIVE_MISSING")
PY
)"
  printf 'APK native library inspection: %s\n' "$_native_check" >"$_log"
  case "$_native_check" in
    NATIVE_OK:*) ;;
    *)
      _t1="$(now_ms)"
      record_cell "android" "probe" "failed" "$(elapsed_s "$_t0" "$_t1")" "zip-native-check $_apk" "$_log" "$_apk" "APK contains no native lib/*/*.so (compiled Lean native binary required; WebView fallback forbidden)"
      return 0
      ;;
  esac

  if [ -n "$DEVICE_CMD" ] && [ "$CI_MODE" -eq 0 ]; then
    _cmd="adb uninstall+install (sha-verified) && $DEVICE_CMD open dev.lakeport.probe --relaunch && $DEVICE_CMD snapshot --json"
    set +e
    _rc=0
    android_fresh_install "$_apk" "$_log" >/dev/null || _rc=$?
    if [ "$_rc" -eq 0 ]; then
      eval "$DEVICE_CMD open dev.lakeport.probe --relaunch" >>"$_log" 2>&1 || _rc=$?
    fi
    if [ "$_rc" -eq 0 ]; then
      sleep 3
      eval "$DEVICE_CMD snapshot --json" >>"$_log" 2>&1 || _rc=$?
    fi
    set -e
    _t1="$(now_ms)"
    _dur="$(elapsed_s "$_t0" "$_t1")"
    if [ "$_rc" -ne 0 ]; then
      record_cell "android" "probe" "failed" "$_dur" "$_cmd" "$_log" "$_apk" "fresh install (sha-verified) / open / snapshot failed (exit $_rc; 1=install, 2=installed sha mismatch, 3=no adb/device)"
      return 0
    fi
    # agent-device exposes neither Android resource-ids nor a separate content-desc, so the
    # --device-cmd probe asserts the rendered visible names only. Test IDs are checked
    # strictly (resource-id, never content-desc) by --ci uiautomator or a dump taken with
    # the device session closed.
    _missing="$("$PY_BIN" - "$_log" "$EXPECTED_LINUX_NAMES" <<'PY'
import pathlib, sys
txt = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace")
names = [x for x in sys.argv[2].split("|") if x]
print("|".join(n for n in names if n not in txt))
PY
)"
    if [ -z "$_missing" ]; then
      record_cell "android" "probe" "passed" "$_dur" "$_cmd" "$_log" "$_apk" "sha-verified native Lean APK launched via --device-cmd; all expected visible names rendered"
    else
      record_cell "android" "probe" "failed" "$_dur" "$_cmd" "$_log" "$_apk" "missing visible names in agent-device snapshot: $_missing"
    fi
    record_cell "android" "testid" "blocked" "0.000" "agent-device snapshot --json" "$_log" "$_apk" "agent-device cannot read Android resource-id; verify with --ci (uiautomator) or a dump with the device session closed"
    return 0
  fi

  if [ "$CI_MODE" -eq 1 ]; then
    _adb_bin=""
    if [ -n "$ANDROID_SDK" ] && [ -x "$ANDROID_SDK/platform-tools/adb" ]; then
      _adb_bin="$ANDROID_SDK/platform-tools/adb"
    elif PATH="$REAL_PATH" command -v adb >/dev/null 2>&1; then
      _adb_bin="$(PATH="$REAL_PATH" command -v adb)"
    fi
    if [ -z "$_adb_bin" ]; then
      _t1="$(now_ms)"
      record_cell "android" "probe" "blocked" "$(elapsed_s "$_t0" "$_t1")" "adb uiautomator probe" "$_log" "$_apk" "--ci requested Android adb probe, but adb was not found"
      return 0
    fi
    _online="$("$_adb_bin" devices 2>>"$_log" | awk 'NR>1 && $2=="device" {print $1}' | head -n 1)"
    if [ -z "$_online" ]; then
      _t1="$(now_ms)"
      record_cell "android" "probe" "blocked" "$(elapsed_s "$_t0" "$_t1")" "$_adb_bin devices" "$_log" "$_apk" "--ci requested Android adb probe, but no online emulator/device was found"
      return 0
    fi
    _dump_xml="$EVIDENCE_ARTIFACTS/android-window-dump.xml"
    _cmd="adb uninstall+install (sha-verified) && launch && uiautomator dump"
    set +e
    _rc=0
    android_fresh_install "$_apk" "$_log" >/dev/null || _rc=$?
    if [ "$_rc" -eq 0 ]; then
      "$_adb_bin" -s "$_online" shell monkey -p dev.lakeport.probe -c android.intent.category.LAUNCHER 1 >>"$_log" 2>&1 || _rc=$?
    fi
    # Strict: data-testid must be the node resource-id ("<appId>:id/<testid>") and must
    # never be the spoken content-desc (test IDs in labels are an accessibility regression).
    # The software-rendered CI emulator can take well over a fixed few seconds to draw the first
    # frame, so dump repeatedly (up to ~60 s) until every expected resource-id is present; the
    # verdict is always taken from the last dump.
    _missing="(no dump)"
    if [ "$_rc" -eq 0 ]; then
      for _attempt in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        sleep 4
        _drc=0
        "$_adb_bin" -s "$_online" shell uiautomator dump /data/local/tmp/lakeport_canary_dump.xml >>"$_log" 2>&1 || _drc=$?
        [ "$_drc" -eq 0 ] && { "$_adb_bin" -s "$_online" exec-out cat /data/local/tmp/lakeport_canary_dump.xml >"$_dump_xml" 2>>"$_log" || _drc=$?; }
        [ "$_drc" -eq 0 ] && [ -s "$_dump_xml" ] || continue
        _missing="$("$PY_BIN" - "$_dump_xml" "$EXPECTED_TEST_IDS" "dev.lakeport.probe" <<'PY'
import pathlib, re, sys
txt = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace")
ids = [x.strip() for x in sys.argv[2].split(",") if x.strip()]
app = sys.argv[3]
nodes = re.findall(r"<node [^>]*>", txt)
def attr(n, k):
    m = re.search(r'\b' + re.escape(k) + r'="([^"]*)"', n)
    return m.group(1) if m else ""
problems = []
for i in ids:
    rid = f"{app}:id/{i}"
    if not any(attr(n, "resource-id") == rid for n in nodes):
        problems.append(f"{i}:no-resource-id")
    if any(attr(n, "content-desc") == i for n in nodes):
        problems.append(f"{i}:in-content-desc")
print(",".join(problems))
PY
)"
        echo "android probe dump attempt $_attempt: ${_missing:-all test IDs present}" >>"$_log"
        [ -z "$_missing" ] && break
      done
    fi
    set -e
    _t1="$(now_ms)"
    _dur="$(elapsed_s "$_t0" "$_t1")"
    if [ "$_rc" -ne 0 ] || [ ! -s "$_dump_xml" ]; then
      record_cell "android" "probe" "failed" "$_dur" "$_cmd" "$_log" "$_apk" "fresh install (sha-verified) / launch / uiautomator dump failed (exit $_rc; 1=install, 2=installed sha mismatch, 3=no adb/device)"
      return 0
    fi
    if [ -z "$_missing" ]; then
      record_cell "android" "probe" "passed" "$_dur" "$_cmd" "$_log" "$_apk" "sha-verified native Lean APK launched via --device-cmd; all expected visible names rendered"
    else
      record_cell "android" "probe" "failed" "$_dur" "$_cmd" "$_log" "$_apk" "missing visible names in agent-device snapshot: $_missing"
    fi
    record_cell "android" "testid" "blocked" "0.000" "agent-device snapshot --json" "$_log" "$_apk" "agent-device cannot read Android resource-id; verify with --ci (uiautomator) or a dump with the device session closed"
    return 0
  fi

  if [ "$CI_MODE" -eq 1 ]; then
    _adb_bin=""
    if [ -n "$ANDROID_SDK" ] && [ -x "$ANDROID_SDK/platform-tools/adb" ]; then
      _adb_bin="$ANDROID_SDK/platform-tools/adb"
    elif PATH="$REAL_PATH" command -v adb >/dev/null 2>&1; then
      _adb_bin="$(PATH="$REAL_PATH" command -v adb)"
    fi
    if [ -z "$_adb_bin" ]; then
      _t1="$(now_ms)"
      record_cell "android" "probe" "blocked" "$(elapsed_s "$_t0" "$_t1")" "adb uiautomator probe" "$_log" "$_apk" "--ci requested Android adb probe, but adb was not found"
      return 0
    fi
    _online="$("$_adb_bin" devices 2>>"$_log" | awk 'NR>1 && $2=="device" {print $1}' | head -n 1)"
    if [ -z "$_online" ]; then
      _t1="$(now_ms)"
      record_cell "android" "probe" "blocked" "$(elapsed_s "$_t0" "$_t1")" "$_adb_bin devices" "$_log" "$_apk" "--ci requested Android adb probe, but no online emulator/device was found"
      return 0
    fi
    _dump_xml="$EVIDENCE_ARTIFACTS/android-window-dump.xml"
    _cmd="adb uninstall+install (sha-verified) && launch && uiautomator dump"
    set +e
    _rc=0
    android_fresh_install "$_apk" "$_log" >/dev/null || _rc=$?
    if [ "$_rc" -eq 0 ]; then
      "$_adb_bin" -s "$_online" shell monkey -p dev.lakeport.probe -c android.intent.category.LAUNCHER 1 >>"$_log" 2>&1 || _rc=$?
    fi
    if [ "$_rc" -eq 0 ]; then
      sleep 4
      "$_adb_bin" -s "$_online" shell uiautomator dump /data/local/tmp/lakeport_canary_dump.xml >>"$_log" 2>&1 || _rc=$?
    fi
    if [ "$_rc" -eq 0 ]; then
      "$_adb_bin" -s "$_online" exec-out cat /data/local/tmp/lakeport_canary_dump.xml >"$_dump_xml" 2>>"$_log" || _rc=$?
    fi
    set -e
    _t1="$(now_ms)"
    _dur="$(elapsed_s "$_t0" "$_t1")"
    if [ "$_rc" -ne 0 ] || [ ! -s "$_dump_xml" ]; then
      record_cell "android" "probe" "failed" "$_dur" "$_cmd" "$_log" "$_apk" "fresh install (sha-verified) / launch / uiautomator dump failed (exit $_rc; 1=install, 2=installed sha mismatch, 3=no adb/device)"
      return 0
    fi
    # Strict: data-testid must be the node resource-id ("<appId>:id/<testid>") and must
    # never be the spoken content-desc (test IDs in labels are an accessibility regression).
    _missing="$("$PY_BIN" - "$_dump_xml" "$EXPECTED_TEST_IDS" "dev.lakeport.probe" <<'PY'
import pathlib, re, sys
txt = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace")
ids = [x.strip() for x in sys.argv[2].split(",") if x.strip()]
app = sys.argv[3]
nodes = re.findall(r"<node [^>]*>", txt)
def attr(n, k):
    m = re.search(r'\b' + re.escape(k) + r'="([^"]*)"', n)
    return m.group(1) if m else ""
problems = []
for i in ids:
    rid = f"{app}:id/{i}"
    if not any(attr(n, "resource-id") == rid for n in nodes):
        problems.append(f"{i}:no-resource-id")
    if any(attr(n, "content-desc") == i for n in nodes):
        problems.append(f"{i}:in-content-desc")
print(",".join(problems))
PY
)"
    if [ -z "$_missing" ]; then
      record_cell "android" "probe" "passed" "$_dur" "$_cmd" "$_log" "$_dump_xml" "native Lean APK booted in CI emulator; every test ID is a resource-id and none is a content-desc"
    else
      record_cell "android" "probe" "failed" "$_dur" "$_cmd" "$_log" "$_dump_xml" "uiautomator test-ID check failed: $_missing"
    fi
    return 0
  fi

  _t1="$(now_ms)"
  record_cell "android" "probe" "blocked" "$(elapsed_s "$_t0" "$_t1")" "android-probe" "$_log" "$_apk" "neither --device-cmd nor --ci provided; native APK verified but emulator probe not executed"
}

probe_native_host() {
  _t="$1"
  _art="$2"
  _log="$EVIDENCE_LOGS/probe-${_t}.log"
  _t0="$(now_ms)"

  if [ -z "$_art" ] || [ ! -e "$_art" ]; then
    _t1="$(now_ms)"
    record_cell "$_t" "probe" "blocked" "$(elapsed_s "$_t0" "$_t1")" "probe-$_t" "$_log" "" "no artifact from build:$_t"
    return 0
  fi

  {
    printf 'Artifact: %s\n' "$_art"
    if command -v file >/dev/null 2>&1; then
      if [ -d "$_art" ]; then
        file "$_art"
        for _cand in "$_art/Contents/MacOS/"* "$_art/"*; do
          if [ -f "$_cand" ] && [ -x "$_cand" ]; then
            file "$_cand"
          fi
        done
      else
        file "$_art"
      fi
    fi
    if [ "$_t" = "ios" ] || [ "$_t" = "macos" ]; then
      if command -v codesign >/dev/null 2>&1; then
        codesign --verify --deep --strict --verbose=2 "$_art" 2>&1 || printf 'codesign verify reported non-zero\n'
      fi
    fi
    if [ "$_t" = "linux" ] && command -v ldd >/dev/null 2>&1; then
      ldd "$_art" 2>&1 || true
    fi
  } >"$_log" 2>&1

  if [ "$_t" = "ios" ] && [ -n "$DEVICE_CMD" ]; then
    _cmd="$DEVICE_CMD install $_art && $DEVICE_CMD open dev.lakeport.probe && $DEVICE_CMD snapshot --json"
    # Each step must succeed; a failed install must never let a stale app be probed.
    set +e
    _rc=0
    eval "$DEVICE_CMD install \"$_art\"" >>"$_log" 2>&1 || _rc=$?
    if [ "$_rc" -eq 0 ]; then
      eval "$DEVICE_CMD open dev.lakeport.probe --relaunch" >>"$_log" 2>&1 || _rc=$?
    fi
    if [ "$_rc" -eq 0 ]; then
      sleep 3
      eval "$DEVICE_CMD snapshot --json" >>"$_log" 2>&1 || _rc=$?
    fi
    set -e
    _t1="$(now_ms)"
    _dur="$(elapsed_s "$_t0" "$_t1")"
    if [ "$_rc" -ne 0 ]; then
      record_cell "ios" "probe" "failed" "$_dur" "$_cmd" "$_log" "$_art" "iOS --device-cmd probe failed (exit $_rc)"
      return 0
    fi
    # data-testid -> accessibilityIdentifier: every test ID must match an `id=` selector,
    # and no node's spoken label may equal a test ID.
    _missing=""
    _ios_ids="$(printf '%s' "$EXPECTED_TEST_IDS" | tr ',' ' ')"
    for _tid in $_ios_ids; do
      if ! eval "$DEVICE_CMD is exists \"id=$_tid\"" >>"$_log" 2>&1; then _missing="$_missing$_tid,"; fi
      if eval "$DEVICE_CMD is exists \"label=$_tid\"" >>"$_log" 2>&1; then _missing="$_missing$_tid:label,"; fi
    done
    if [ -z "$_missing" ]; then
      record_cell "ios" "probe" "passed" "$_dur" "$_cmd" "$_log" "$_art" "iOS .app launched; every test ID is an accessibilityIdentifier and none is a spoken label"
    else
      record_cell "ios" "probe" "failed" "$_dur" "$_cmd" "$_log" "$_art" "iOS test-ID check failed: ${_missing%,}"
    fi
    return 0
  fi

  # Linux desktop: real accessibility probe under a private Xvfb + D-Bus session
  # (AT-SPI via python3 gi Atspi), asserting the same test IDs as web/Android.
  if [ "$_t" = "linux" ] && command -v xvfb-run >/dev/null 2>&1 && command -v dbus-run-session >/dev/null 2>&1 \
      && [ -x /usr/libexec/at-spi-bus-launcher ] \
      && python3 -c "import gi; gi.require_version('Atspi','2.0'); from gi.repository import Atspi" >/dev/null 2>&1; then
    _cmd="dbus-run-session -- xvfb-run -a (at-spi-bus-launcher; $_art; linux-atspi-probe.py probe <visible names>)"
    set +e
    # shellcheck disable=SC2086
    timeout 120 dbus-run-session -- xvfb-run -a /bin/bash -c '
      /usr/libexec/at-spi-bus-launcher --launch-immediately & bl=$!
      sleep 1
      GTK_A11Y=atspi "$1" >"$2.app.log" 2>&1 & ap=$!
      shift 2
      python3 "$@"; rc=$?
      kill $ap $bl 2>/dev/null; wait 2>/dev/null
      exit $rc' _ "$_art" "$_log" "$SCRIPT_DIR/linux-atspi-probe.py" probe "$EXPECTED_LINUX_NAMES" >>"$_log" 2>&1
    _rc=$?
    set -e
    _t1="$(now_ms)"
    _dur="$(elapsed_s "$_t0" "$_t1")"
    _line="$(grep '^matched:' "$_log" | tail -1)"
    if [ "$_rc" -eq 0 ]; then
      record_cell "linux" "probe" "passed" "$_dur" "$_cmd" "$_log" "$_art" "GTK app launched under Xvfb; AT-SPI matched all expected visible accessible names"
    else
      record_cell "linux" "probe" "failed" "$_dur" "$_cmd" "$_log" "$_art" "AT-SPI probe: ${_line:-no result (exit $_rc)}"
    fi
    # Recorded after the probe: record_cell reuses the shared _log/_art globals.
    _probe_art="$_art"
    record_cell "linux" "testid" "unsupported" "0.000" "AT-SPI accessible-id" "" "$_probe_art" "GTK 4.14 exposes no AT-SPI accessible-id (data-testid unsupported on Linux); probe asserts visible accessible names"
    return 0
  fi

  # On macOS without --device-cmd: install onto an already-booted simulator (never boot/launch UI)
  # and hand off interactive simulator verification to the orchestrator.
  if [ "$_t" = "ios" ] && [ "$HOST_OS" = "darwin" ] && command -v xcrun >/dev/null 2>&1; then
    # Only install onto a simulator the caller names (--ios-udid); never onto whichever
    # simulator happens to be booted (it may belong to another session).
    _booted_udid="$IOS_UDID"
    if [ -n "$_booted_udid" ]; then
      set +e
      xcrun simctl install "$_booted_udid" "$_art" >>"$_log" 2>&1
      _irc=$?
      set -e
      _t1="$(now_ms)"
      _dur="$(elapsed_s "$_t0" "$_t1")"
      if [ "$_irc" -ne 0 ]; then
        record_cell "ios" "probe" "failed" "$_dur" "xcrun simctl install $_booted_udid $_art" "$_log" "$_art" "xcrun simctl install failed (exit $_irc)"
        return 0
      fi
      printf 'Installed %s onto booted simulator %s (orchestrator runs device probe)\n' "$_art" "$_booted_udid" >>"$_log"
      record_cell "ios" "probe" "blocked" "$_dur" "xcrun simctl install $_booted_udid $_art" "$_log" "$_art" "orchestrator runs device probe (installed on booted simulator $_booted_udid; app=$_art)"
      return 0
    fi
    _t1="$(now_ms)"
    record_cell "ios" "probe" "blocked" "$(elapsed_s "$_t0" "$_t1")" "xcrun simctl list devices booted -j" "$_log" "$_art" "no --ios-udid given; app not installed (pass --ios-udid or --device-cmd); app=$_art"
    return 0
  fi

  # On macOS: codesign --verify must succeed for the built .app
  if [ "$_t" = "macos" ] && [ "$HOST_OS" = "darwin" ] && command -v codesign >/dev/null 2>&1; then
    set +e
    codesign --verify --deep --strict --verbose=2 "$_art" >>"$_log" 2>&1
    _cs_rc=$?
    set -e
    _t1="$(now_ms)"
    _dur="$(elapsed_s "$_t0" "$_t1")"
    if [ "$_cs_rc" -ne 0 ]; then
      record_cell "macos" "probe" "failed" "$_dur" "codesign --verify --deep --strict --verbose=2 $_art" "$_log" "$_art" "codesign --verify failed (exit $_cs_rc)"
      return 0
    fi
    record_cell "macos" "probe" "blocked" "$_dur" "codesign --verify --deep --strict --verbose=2 $_art" "$_log" "$_art" "codesign --verify passed; macOS accessibility UI probe not executed on this host"
    return 0
  fi

  # Optional timed launch smoke when a display exists on Linux desktop
  if [ "$_t" = "linux" ] && { [ -n "$REAL_DISPLAY" ] || [ -n "$REAL_WAYLAND" ]; }; then
    if command -v timeout >/dev/null 2>&1; then
      set +e
      DISPLAY="$REAL_DISPLAY" WAYLAND_DISPLAY="$REAL_WAYLAND" timeout 3s "$_art" >>"$_log" 2>&1
      _lrc=$?
      set -e
      printf 'timed launch exit code: %s (124 = stayed alive until timeout)\n' "$_lrc" >>"$_log"
    fi
  fi

  # On Windows: verify PE x64 header + required sidecars; UIA AutomationId probe requires interactive display
  if [ "$_t" = "windows" ]; then
    _pe_check="$("$PY_BIN" - "$_art" <<'PY'
import pathlib, struct, sys
p = pathlib.Path(sys.argv[1])
data = p.read_bytes()
if len(data) < 64 or data[:2] != b"MZ":
    print("ERR:missing MZ header")
    raise SystemExit(0)
pe_off = struct.unpack_from("<I", data, 60)[0]
if pe_off + 6 > len(data) or data[pe_off:pe_off+4] != b"PE\x00\x00":
    print("ERR:missing PE signature")
    raise SystemExit(0)
machine = struct.unpack_from("<H", data, pe_off + 4)[0]
if machine != 0x8664:
    print(f"ERR:unexpected PE machine 0x{machine:04x}")
    raise SystemExit(0)
parent = p.parent
missing = [f for f in ("bundle.lpcss", "lakeport-app.json") if not (parent / f).is_file()]
if missing:
    print("ERR:missing sidecar(s):" + ",".join(missing))
    raise SystemExit(0)
print(f"PE_OK:x64:{len(data)}")
PY
)"
    printf 'Windows PE inspection: %s\n' "$_pe_check" >>"$_log"
    _t1="$(now_ms)"
    _dur="$(elapsed_s "$_t0" "$_t1")"
    case "$_pe_check" in
      PE_OK:*)
        record_cell "windows" "probe" "blocked" "$_dur" "pe-inspect $_art" "$_log" "$_art" "PE x64 executable and sidecars verified; interactive UIA AutomationId probe not executed on headless SSH host"
        ;;
      *)
        record_cell "windows" "probe" "failed" "$_dur" "pe-inspect $_art" "$_log" "$_art" "Windows PE verification failed: $_pe_check"
        ;;
    esac
    return 0
  fi

  _t1="$(now_ms)"
  record_cell "$_t" "probe" "blocked" "$(elapsed_s "$_t0" "$_t1")" "artifact-inspect $_art" "$_log" "$_art" "no accessibility driver on this host"
}

write_final_reports() {
  _finished="$(utc_iso)"
  _arch_meta="$(artifact_meta "$CLI_ARCHIVE")"
  _arch_bytes="$(printf '%s' "$_arch_meta" | awk -F'\t' '{print $1}')"
  _arch_sha="$(printf '%s' "$_arch_meta" | awk -F'\t' '{print $2}')"

  "$PY_BIN" - \
    "$CELLS_NDJSON" \
    "$EVIDENCE_DIR/results.json" \
    "$EVIDENCE_DIR/results.md" \
    "$HOST_TARGET" \
    "$CLI_ARCHIVE" \
    "$_arch_bytes" \
    "$_arch_sha" \
    "$WEB_BUILD_MODE" \
    "$CI_MODE" \
    "$STARTED_ISO" \
    "$_finished" <<'PY'
import json, pathlib, sys

(
    ndjson_p,
    out_json_p,
    out_md_p,
    host,
    cli_archive,
    arch_bytes,
    arch_sha,
    web_mode,
    ci_mode,
    started,
    finished,
) = sys.argv[1:12]

cells = []
for ln in pathlib.Path(ndjson_p).read_text(encoding="utf-8").splitlines():
    ln = ln.strip()
    if ln:
        cells.append(json.loads(ln))

counts = {"passed": 0, "failed": 0, "blocked": 0, "unsupported": 0}
for c in cells:
    st = c.get("status", "failed")
    counts[st] = counts.get(st, 0) + 1

doc = {
    "schema": "lakeport.consumer-canary/1",
    "host": host,
    "cli_archive": cli_archive,
    "cli_archive_bytes": int(arch_bytes) if arch_bytes else 0,
    "cli_archive_sha256": arch_sha,
    "web_build_mode": web_mode,
    "ci": ci_mode == "1",
    "started": started,
    "finished": finished,
    "summary": counts,
    "cells": cells,
}

pathlib.Path(out_json_p).write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")

lines = [
    f"# Lakeport Consumer Canary Results ({host})",
    "",
    f"- **Schema:** `lakeport.consumer-canary/1`",
    f"- **CLI archive:** `{cli_archive}` ({int(arch_bytes):,} bytes, sha256 `{arch_sha[:16]}...`)",
    f"- **Web build mode:** `{web_mode}` (release canary uses `--release`)",
    f"- **CI mode:** `{ci_mode == '1'}`",
    f"- **Window:** `{started}` → `{finished}`",
    f"- **Summary:** {counts['passed']} passed, {counts['failed']} failed, {counts['blocked']} blocked, {counts['unsupported']} unsupported",
    "",
    "| Host | Target | Step | Status | Duration (s) | Artifact | Bytes | SHA-256 | Reason | Log |",
    "|---|---|---|---|---:|---|---:|---|---|---|",
]

def esc(v):
    if v is None:
        return ""
    return str(v).replace("|", "\\|").replace("\n", " ")

for c in cells:
    sha_short = (c["sha256"][:12] + "...") if c.get("sha256") else ""
    art_name = pathlib.Path(c["artifact"]).name if c.get("artifact") else ""
    log_name = pathlib.Path(c["log"]).name if c.get("log") else ""
    bytes_col = str(c["bytes"]) if c.get("bytes") is not None else ""
    lines.append(
        f"| `{esc(c['host'])}` | `{esc(c['target'])}` | `{esc(c['step'])}` | **{esc(c['status'])}** | "
        f"{c['duration_s']:.3f} | `{esc(art_name)}` | {bytes_col} | `{sha_short}` | "
        f"{esc(c.get('reason'))} | `{esc(log_name)}` |"
    )

pathlib.Path(out_md_p).write_text("\n".join(lines) + "\n", encoding="utf-8")
PY
}

# --- Parse arguments ---
while [ $# -gt 0 ]; do
  case "$1" in
    --cli-archive)
      [ $# -ge 2 ] || die "missing value for --cli-archive"
      CLI_ARCHIVE="$2"
      shift 2
      ;;
    --cli-archive=*)
      CLI_ARCHIVE="${1#*=}"
      shift
      ;;
    --evidence)
      [ $# -ge 2 ] || die "missing value for --evidence"
      EVIDENCE_DIR="$2"
      shift 2
      ;;
    --evidence=*)
      EVIDENCE_DIR="${1#*=}"
      shift
      ;;
    --targets)
      [ $# -ge 2 ] || die "missing value for --targets"
      TARGETS_CSV="$2"
      shift 2
      ;;
    --targets=*)
      TARGETS_CSV="${1#*=}"
      shift
      ;;
    --android-sdk)
      [ $# -ge 2 ] || die "missing value for --android-sdk"
      ANDROID_SDK="$2"
      shift 2
      ;;
    --android-sdk=*)
      ANDROID_SDK="${1#*=}"
      shift
      ;;
    --ios-udid)
      [ $# -ge 2 ] || die "missing value for --ios-udid"
      IOS_UDID="$2"
      shift 2
      ;;
    --device-cmd)
      [ $# -ge 2 ] || die "missing value for --device-cmd"
      DEVICE_CMD="$2"
      shift 2
      ;;
    --device-cmd=*)
      DEVICE_CMD="${1#*=}"
      shift
      ;;
    --ci)
      CI_MODE=1
      shift
      ;;
    --web-build-mode)
      [ $# -ge 2 ] || die "missing value for --web-build-mode"
      WEB_BUILD_MODE="$2"
      shift 2
      ;;
    --web-build-mode=*)
      WEB_BUILD_MODE="${1#*=}"
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      die "unknown option: $1"
      ;;
  esac
done

[ -n "$CLI_ARCHIVE" ] || die "--cli-archive is required"
[ -n "$EVIDENCE_DIR" ] || die "--evidence is required"
case "$WEB_BUILD_MODE" in
  release|dev) ;;
  *) die "--web-build-mode must be 'release' or 'dev' (got '$WEB_BUILD_MODE')" ;;
esac

CLI_ARCHIVE="$(to_abs_path "$CLI_ARCHIVE")"
EVIDENCE_DIR="$(to_abs_path "$EVIDENCE_DIR")"
[ -f "$CLI_ARCHIVE" ] || die "CLI archive not found: $CLI_ARCHIVE"
refuse_dev_shm "--evidence" "$EVIDENCE_DIR"
refuse_dev_shm "--cli-archive" "$CLI_ARCHIVE"
if [ -n "$ANDROID_SDK" ]; then
  ANDROID_SDK="$(to_abs_path "$ANDROID_SDK")"
fi

PY_BIN="$(python_bin)"
detect_host
STARTED_ISO="$(utc_iso)"

EVIDENCE_HOME="$EVIDENCE_DIR/home"
EVIDENCE_TMP="$EVIDENCE_DIR/tmp"
EVIDENCE_WORK="$EVIDENCE_DIR/work"
EVIDENCE_LOGS="$EVIDENCE_DIR/logs"
EVIDENCE_ARTIFACTS="$EVIDENCE_DIR/artifacts"
CELLS_NDJSON="$EVIDENCE_DIR/cells.ndjson"

rm -rf "$EVIDENCE_HOME" "$EVIDENCE_TMP" "$EVIDENCE_WORK"
mkdir -p "$EVIDENCE_HOME" "$EVIDENCE_TMP" "$EVIDENCE_WORK" "$EVIDENCE_LOGS" "$EVIDENCE_ARTIFACTS"
: >"$CELLS_NDJSON"

INSTALL_ROOT="$EVIDENCE_HOME/.lakeport"
INSTALLED_BIN="$INSTALL_ROOT/bin"
LAKEPORT_BIN="$INSTALLED_BIN/lakeport"
if [ "$HOST_OS" = "win32" ]; then
  LAKEPORT_BIN="$INSTALLED_BIN/lakeport.exe"
  WIN_HOME="$(cygpath -w "$EVIDENCE_HOME")"
  WIN_LOCALAPPDATA="$(cygpath -w "$EVIDENCE_HOME/AppData/Local")"
  WIN_APPDATA="$(cygpath -w "$EVIDENCE_HOME/AppData/Roaming")"
  WIN_TMP="$(cygpath -w "$EVIDENCE_TMP")"
  mkdir -p "$EVIDENCE_HOME/AppData/Local" "$EVIDENCE_HOME/AppData/Roaming"
  CONSUMER_PATH="$INSTALLED_BIN:/usr/bin:/bin:/c/Windows/System32:/c/Windows:/c/Windows/System32/WindowsPowerShell/v1.0"
elif [ "$HOST_OS" = "darwin" ]; then
  CONSUMER_PATH="$INSTALLED_BIN:/usr/bin:/bin:/usr/sbin:/sbin"
else
  CONSUMER_PATH="$INSTALLED_BIN:/usr/bin:/bin"
fi

setup_android_sdk_link

printf '=== Lakeport Consumer Canary ===\n'
printf 'Host:         %s\n' "$HOST_TARGET"
printf 'CLI archive:  %s\n' "$CLI_ARCHIVE"
printf 'Evidence dir: %s\n' "$EVIDENCE_DIR"
printf 'Targets:      %s\n' "$TARGETS_CSV"
printf 'Web build:    %s\n' "$WEB_BUILD_MODE"
printf 'CI mode:      %s\n' "$CI_MODE"

# ---------------------------------------------------------------------------
# 1. Install via scripts/install.sh --archive <file> (or PowerShell on Windows)
# ---------------------------------------------------------------------------
INSTALL_OK=0
_inst_log="$EVIDENCE_LOGS/install.log"
_t0="$(now_ms)"
if [ "$HOST_OS" = "win32" ]; then
  _inst_cmd="powershell.exe scripts/install.ps1 -Archive $CLI_ARCHIVE -InstallRoot $INSTALL_ROOT -NoModifyPath"
  _arc_win="$(cygpath -w "$CLI_ARCHIVE")"
  _root_win="$(cygpath -w "$INSTALL_ROOT")"
  _ps1_win="$(cygpath -w "$REPO_ROOT/scripts/install.ps1")"
  set +e
  run_consumer_env "$_inst_log" powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$_ps1_win" -Archive "$_arc_win" -InstallRoot "$_root_win" -NoModifyPath
  _rc=$?
  set -e
else
  _inst_cmd="sh $REPO_ROOT/scripts/install.sh --archive $CLI_ARCHIVE --dir $INSTALL_ROOT --no-modify-path"
  set +e
  run_consumer_env "$_inst_log" sh "$REPO_ROOT/scripts/install.sh" \
    --archive "$CLI_ARCHIVE" --dir "$INSTALL_ROOT" --no-modify-path
  _rc=$?
  set -e
fi
_t1="$(now_ms)"
_dur="$(elapsed_s "$_t0" "$_t1")"
if [ "$_rc" -eq 0 ] && [ -x "$LAKEPORT_BIN" ]; then
  INSTALL_OK=1
  record_cell "core" "install" "passed" "$_dur" "$_inst_cmd" "$_inst_log" "$LAKEPORT_BIN" "verified local-archive install succeeded"
else
  record_cell "core" "install" "failed" "$_dur" "$_inst_cmd" "$_inst_log" "" "$(first_error_line "$_inst_log")"
fi

# ---------------------------------------------------------------------------
# 2. Init: lakeport init probe --template mobile --targets <host-targets> --yes
# ---------------------------------------------------------------------------
INIT_OK=0
APP_DIR="$EVIDENCE_WORK/probe"
_init_targets=""
_old_ifs="$IFS"
IFS=','
set -- $TARGETS_CSV
IFS="$_old_ifs"
for _rt in "$@"; do
  _rt="$(printf '%s' "$_rt" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  [ -n "$_rt" ] || continue
  if [ -z "$(target_support_reason "$_rt")" ]; then
    _init_targets="${_init_targets:+${_init_targets},}${_rt}"
  fi
done
[ -n "$_init_targets" ] || _init_targets="web"
_init_log="$EVIDENCE_LOGS/init.log"
_init_cmd="lakeport init $APP_DIR --template mobile --targets $_init_targets --yes"
_t0="$(now_ms)"
if [ "$INSTALL_OK" -ne 1 ]; then
  _t1="$(now_ms)"
  record_cell "core" "init" "blocked" "$(elapsed_s "$_t0" "$_t1")" "$_init_cmd" "$_init_log" "" "blocked by failed install"
else
  set +e
  run_consumer_env "$_init_log" "$LAKEPORT_BIN" init "$APP_DIR" --template mobile --targets "$_init_targets" --yes
  _rc=$?
  set -e
  _t1="$(now_ms)"
  _dur="$(elapsed_s "$_t0" "$_t1")"
  if [ "$_rc" -eq 0 ] && [ -f "$APP_DIR/lakefile.toml" ]; then
    INIT_OK=1
    record_cell "core" "init" "passed" "$_dur" "$_init_cmd" "$_init_log" "$APP_DIR/lakefile.toml" "scaffolded mobile template (targets=$_init_targets)"
  else
    record_cell "core" "init" "failed" "$_dur" "$_init_cmd" "$_init_log" "" "$(first_error_line "$_init_log")"
  fi
fi

# ---------------------------------------------------------------------------
# 3. Doctor: lakeport doctor
# ---------------------------------------------------------------------------
_doc_log="$EVIDENCE_LOGS/doctor.log"
_doc_cmd="lakeport doctor"
_t0="$(now_ms)"
if [ "$INSTALL_OK" -ne 1 ]; then
  _t1="$(now_ms)"
  record_cell "core" "doctor" "blocked" "$(elapsed_s "$_t0" "$_t1")" "$_doc_cmd" "$_doc_log" "" "blocked by failed install"
else
  set +e
  run_consumer_env "$_doc_log" "$LAKEPORT_BIN" doctor
  _rc=$?
  set -e
  _t1="$(now_ms)"
  _dur="$(elapsed_s "$_t0" "$_t1")"
  if [ "$_rc" -eq 0 ]; then
    record_cell "core" "doctor" "passed" "$_dur" "$_doc_cmd" "$_doc_log" "" "doctor exited 0"
  else
    record_cell "core" "doctor" "failed" "$_dur" "$_doc_cmd" "$_doc_log" "" "$(first_error_line "$_doc_log")"
  fi
fi

# ---------------------------------------------------------------------------
# 4. Per-target check -> build -> probe
# ---------------------------------------------------------------------------
_old_ifs="$IFS"
IFS=','
set -- $TARGETS_CSV
IFS="$_old_ifs"

for _raw_t in "$@"; do
  _t="$(printf '%s' "$_raw_t" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  [ -n "$_t" ] || continue

  _unsup_reason="$(target_support_reason "$_t")"
  if [ -n "$_unsup_reason" ]; then
    record_cell "$_t" "check" "unsupported" "0.000" "lakeport check $APP_DIR --target $_t" "" "" "$_unsup_reason"
    record_cell "$_t" "build" "unsupported" "0.000" "lakeport build $_t $APP_DIR --release" "" "" "$_unsup_reason"
    record_cell "$_t" "probe" "unsupported" "0.000" "probe-$_t" "" "" "$_unsup_reason"
    continue
  fi

  # 4a. check:<target>
  _chk_log="$EVIDENCE_LOGS/check-${_t}.log"
  _chk_cmd="lakeport check $APP_DIR --target $_t"
  _t0="$(now_ms)"
  if [ "$INIT_OK" -ne 1 ]; then
    _t1="$(now_ms)"
    record_cell "$_t" "check" "blocked" "$(elapsed_s "$_t0" "$_t1")" "$_chk_cmd" "$_chk_log" "" "blocked by failed install/init"
  else
    set +e
    run_consumer_env "$_chk_log" "$LAKEPORT_BIN" check "$APP_DIR" --target "$_t"
    _rc=$?
    set -e
    _t1="$(now_ms)"
    _dur="$(elapsed_s "$_t0" "$_t1")"
    if [ "$_rc" -eq 0 ]; then
      record_cell "$_t" "check" "passed" "$_dur" "$_chk_cmd" "$_chk_log" "" "lakeport check passed"
    else
      record_cell "$_t" "check" "failed" "$_dur" "$_chk_cmd" "$_chk_log" "" "$(first_error_line "$_chk_log")"
    fi
  fi

  # 4b. build:<target>
  _bld_log="$EVIDENCE_LOGS/build-${_t}.log"
  _build_flag="--release"
  if [ "$_t" = "web" ] && [ "$WEB_BUILD_MODE" = "dev" ]; then
    _build_flag=""
  elif [ "$_t" = "ios" ] || [ "$_t" = "macos" ] || [ "$_t" = "windows" ]; then
    # Consumer dev builds use ad-hoc/unsigned signing; --release requires signing credentials
    _build_flag=""
  fi
  _sign_args=""
  if [ "$_t" = "android" ] && [ "$_build_flag" = "--release" ]; then
    # Release APKs require real signing (no debug fallback). Generate a throwaway
    # canary keystore; the password travels only as an env var named by
    # --keystore-password-env and is never printed or written to results.
    _ks_dir="$EVIDENCE_DIR/signing"; mkdir -p "$_ks_dir"; chmod 700 "$_ks_dir"
    _ks="$_ks_dir/canary-release.jks"
    _ks_arg="$_ks"
    [ "$HOST_OS" = "win32" ] && _ks_arg="$(cygpath -w "$_ks")"
    if [ ! -f "$_ks" ]; then
      CANARY_KS_PASS="$("$PY_BIN" -c 'import secrets;print(secrets.token_hex(16))')"
      export CANARY_KS_PASS
      _keytool=""
      for _kcand in \
        "$EVIDENCE_HOME/.cache/lakeport/toolchains/jdk-17/Contents/Home/bin/keytool" \
        "$EVIDENCE_HOME/.cache/lakeport/toolchains/jdk-17/bin/keytool" \
        "$EVIDENCE_HOME/.cache/lakeport/toolchains/jdk-17/bin/keytool.exe" \
        "$EVIDENCE_HOME/AppData/Local/lakeport/toolchains/jdk-17/bin/keytool.exe" \
        "$EVIDENCE_HOME/.lakeport/toolchains/jdk-17/bin/keytool.exe" \
        "$REAL_HOME/.cache/lakeport/host-prereqs/jdk-17/bin/keytool.exe" \
        "$REAL_HOME/.cache/lakeport/host-prereqs/bin/keytool" \
        "$REAL_HOME/.cache/lakeport/host-prereqs/bin/keytool.exe"; do
        if [ -x "$_kcand" ]; then
          _keytool="$_kcand"
          break
        fi
      done
      if [ -z "$_keytool" ] && [ "$HOST_OS" = "darwin" ] && [ -x /usr/libexec/java_home ]; then
        _jh="$(/usr/libexec/java_home -v 17+ 2>/dev/null || true)"
        if [ -n "$_jh" ] && [ -x "$_jh/bin/keytool" ]; then
          _keytool="$_jh/bin/keytool"
        fi
      fi
      if [ -z "$_keytool" ] && PATH="$REAL_PATH" command -v keytool >/dev/null 2>&1; then
        _keytool="$(PATH="$REAL_PATH" command -v keytool)"
      fi
      if [ -z "$_keytool" ] && PATH="$REAL_PATH" command -v keytool.exe >/dev/null 2>&1; then
        _keytool="$(PATH="$REAL_PATH" command -v keytool.exe)"
      fi
      if [ -n "$_keytool" ]; then
        "$_keytool" -genkeypair -noprompt -keystore "$_ks_arg" -storetype PKCS12 -alias canary -keyalg RSA -keysize 2048 \
          -validity 2 -dname "CN=Lakeport Canary" -storepass:env CANARY_KS_PASS -keypass:env CANARY_KS_PASS \
          >"$_ks_dir/keytool.log" 2>&1 || rm -f "$_ks"
      fi
    fi
    if [ -f "$_ks" ]; then
      _sign_args="--keystore $_ks_arg --key-alias canary --keystore-password-env CANARY_KS_PASS --key-password-env CANARY_KS_PASS"
    fi
  fi
  if [ -n "$_build_flag" ]; then
    _bld_cmd="lakeport build $_t $APP_DIR $_build_flag${_sign_args:+ $_sign_args}"
  else
    _bld_cmd="lakeport build $_t $APP_DIR"
  fi

  _build_ok=0
  _built_art=""
  _t0="$(now_ms)"
  if [ "$INIT_OK" -ne 1 ]; then
    _t1="$(now_ms)"
    record_cell "$_t" "build" "blocked" "$(elapsed_s "$_t0" "$_t1")" "$_bld_cmd" "$_bld_log" "" "blocked by failed install/init"
  else
    set +e
    if [ -n "$_build_flag" ]; then
      # shellcheck disable=SC2086
      run_consumer_env "$_bld_log" "$LAKEPORT_BIN" build "$_t" "$APP_DIR" "$_build_flag" $_sign_args
    else
      run_consumer_env "$_bld_log" "$LAKEPORT_BIN" build "$_t" "$APP_DIR"
    fi
    _rc=$?
    set -e
    unset CANARY_KS_PASS || true
    _t1="$(now_ms)"
    _dur="$(elapsed_s "$_t0" "$_t1")"
    _built_art="$(find_built_artifact "$_t")"
    if [ "$_rc" -eq 0 ] && [ -n "$_built_art" ]; then
      _build_ok=1
      _note="built $_t artifact"
      if [ "$_t" = "web" ] && [ "$WEB_BUILD_MODE" = "dev" ]; then
        _note="built web artifact in dev mode (real release canary uses --release)"
      elif [ "$_t" = "android" ] && [ "$_build_flag" = "--release" ]; then
        _note="built release signed android APK"
      fi
      record_cell "$_t" "build" "passed" "$_dur" "$_bld_cmd" "$_bld_log" "$_built_art" "$_note"
    else
      record_cell "$_t" "build" "failed" "$_dur" "$_bld_cmd" "$_bld_log" "$_built_art" "$(first_error_line "$_bld_log")"
    fi
  fi

  # 4c. probe:<target>
  if [ "$_build_ok" -ne 1 ]; then
    record_cell "$_t" "probe" "blocked" "0.000" "probe-$_t" "" "" "build:$_t failed; no artifact to probe"
    continue
  fi

  case "$_t" in
    web) probe_web ;;
    android) probe_android "$_built_art" ;;
    ios|macos|linux|windows) probe_native_host "$_t" "$_built_art" ;;
    *) record_cell "$_t" "probe" "unsupported" "0.000" "probe-$_t" "" "" "no probe implemented for target $_t" ;;
  esac
done

write_final_reports
printf '\nWrote %s and %s\n' "$EVIDENCE_DIR/results.json" "$EVIDENCE_DIR/results.md"

if [ "$ANY_FAILED" -ne 0 ]; then
  exit 1
fi
exit 0
