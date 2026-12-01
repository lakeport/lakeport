#!/usr/bin/env bash
# Shared helper library for Lakeport hermetic release stages.
# Stage scripts `source` this file and use the Interface 2 helper API.
# See docs/implementation/release-lifecycle-ws1.md.

if [[ "${_LAKEPORT_HERMETIC_LIB_LOADED:-0}" == "1" ]]; then
  return 0
fi
_LAKEPORT_HERMETIC_LIB_LOADED=1

# --- Cross-platform (Git Bash / MSYS2 & non-Linux) helpers ---
_hermetic_is_win32() {
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) return 0 ;;
    *) return 1 ;;
  esac
}

_hermetic_to_native_path() {
  if _hermetic_is_win32 && command -v cygpath >/dev/null 2>&1; then
    cygpath -m "$1"
  else
    printf '%s\n' "$1"
  fi
}

_hermetic_to_posix_path() {
  if _hermetic_is_win32 && command -v cygpath >/dev/null 2>&1; then
    cygpath -u "$1"
  else
    printf '%s\n' "$1"
  fi
}

_hermetic_detect_python() {
  if [[ -n "${HERMETIC_PYTHON:-}" ]] && "$HERMETIC_PYTHON" -I -c 'import sys; assert sys.version_info >= (3, 8)' >/dev/null 2>&1; then
    return 0
  fi
  local cand
  for cand in /usr/bin/python3 "$(command -v python3 2>/dev/null || true)" "$(command -v python 2>/dev/null || true)" \
              "/c/Program Files/Python313/python.exe" "/c/Program Files/Python312/python.exe" "/c/Program Files/Python311/python.exe"; do
    [[ -n "$cand" && -x "$cand" ]] || continue
    if "$cand" -I -c 'import sys; assert sys.version_info >= (3, 8)' >/dev/null 2>&1; then
      HERMETIC_PYTHON="$cand"
      export HERMETIC_PYTHON
      return 0
    fi
  done
  echo "hermetic: python >= 3.8 not found" >&2
  return 1
}
_hermetic_detect_python

_hermetic_append_path_dir() {
  local cur="$1" dir="$2"
  [[ -n "$dir" && -d "$dir" ]] || { printf '%s\n' "$cur"; return 0; }
  case ":$cur:" in
    *":$dir:"*) printf '%s\n' "$cur" ;;
    *) printf '%s\n' "${cur:+$cur:}$dir" ;;
  esac
}
# --- End cross-platform helpers ---

_hermetic_canonicalize() {
  local resolved
  resolved="$("$HERMETIC_PYTHON" -I -c 'import os,sys; print(os.path.realpath(os.path.abspath(sys.argv[1])))' "$(_hermetic_to_native_path "$1")")"
  _hermetic_to_posix_path "$resolved"
}

_hermetic_assert_not_dev_shm() {
  local label="$1"
  local raw="$2"
  local resolved
  resolved="$(_hermetic_canonicalize "$raw")"
  if [[ "$raw" == "/dev/shm" || "$raw" == /dev/shm/* || "$resolved" == "/dev/shm" || "$resolved" == /dev/shm/* ]]; then
    echo "hermetic: refusing /dev/shm path for $label ($raw -> $resolved)" >&2
    return 2
  fi
}

_hermetic_find_host_tool() {
  local name="$1"
  local prereq_bin="$HERMETIC_HOST_CACHE_HOME/lakeport/host-prereqs/bin"
  local local_bin="$HERMETIC_HOST_HOME/.local/bin"
  local cand
  # macOS ships an executable /usr/bin/java stub that fails when no system JDK is installed;
  # prefer the verified user-local JDK in host-prereqs/bin when present.
  if [[ "$name" == "java" && -x "$prereq_bin/java" ]]; then
    printf '%s\n' "$prereq_bin/java"
    return 0
  fi
  for cand in \
    "/usr/bin/$name" \
    "/bin/$name" \
    "/usr/local/bin/$name" \
    "/opt/homebrew/bin/$name" \
    "$prereq_bin/$name" \
    "$local_bin/$name"; do
    if [[ -x "$cand" ]]; then
      printf '%s\n' "$cand"
      return 0
    fi
  done
  return 1
}

hermetic_init() {
  if [[ $# -lt 2 ]]; then
    echo "usage: hermetic_init <work> <target>" >&2
    return 2
  fi
  local raw_work="$1"
  local raw_target="$2"

  case "$raw_target" in
    linux-x64|linux-arm64|darwin-arm64|darwin-x64|win32-x64) ;;
    *)
      echo "hermetic_init: invalid target '$raw_target'" >&2
      return 2
      ;;
  esac

  local lib_dir
  lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  HERMETIC_ROOT="$(_hermetic_canonicalize "$lib_dir/../../..")"
  HERMETIC_LOCK_FILE="$HERMETIC_ROOT/packages/lakeport-cli/release-inputs.lock.json"

  # Capture host-scoped paths (shared input cache, compile locks, and user-local host tools)
  # BEFORE overriding HOME/XDG_CACHE_HOME.
  local host_home="${HERMETIC_HOST_HOME:-$HOME}"
  local host_cache_home="${HERMETIC_HOST_CACHE_HOME:-${XDG_CACHE_HOME:-$host_home/.cache}}"
  local raw_inputs="${INPUTS:-$host_cache_home/lakeport/release-inputs}"
  local raw_lock_dir="${LAKEPORT_LOCK_DIR:-${HERMETIC_HOST_LOCK_DIR:-$host_cache_home/lakeport/locks}}"

  # Discover host tool paths once (needed on Windows/Git Bash where tools live outside /usr/bin)
  HERMETIC_EXE_EXT=""
  HERMETIC_CURL="${HERMETIC_CURL:-$(if [[ -x /usr/bin/curl ]]; then echo /usr/bin/curl; else command -v curl 2>/dev/null || echo /usr/bin/curl; fi)}"
  HERMETIC_CMAKE="${HERMETIC_CMAKE:-$(if [[ -x /usr/bin/cmake ]]; then echo /usr/bin/cmake; else command -v cmake 2>/dev/null || true; fi)}"
  HERMETIC_NINJA="${HERMETIC_NINJA:-$(command -v ninja 2>/dev/null || true)}"
  HERMETIC_MAKE="${HERMETIC_MAKE:-$(if [[ -x /usr/bin/make ]]; then echo /usr/bin/make; else command -v make 2>/dev/null || true; fi)}"
  if [[ -z "${HERMETIC_NODE:-}" ]]; then
    local _ncand
    for _ncand in /usr/bin/node /usr/local/bin/node /opt/homebrew/bin/node "$(command -v node 2>/dev/null || true)" "/c/Program Files/nodejs/node.exe"; do
      if [[ -n "$_ncand" && -x "$_ncand" ]]; then HERMETIC_NODE="$_ncand"; break; fi
    done
  fi
  if _hermetic_is_win32; then
    HERMETIC_EXE_EXT=".exe"
    HERMETIC_WIN_SYSTEMROOT="${HERMETIC_WIN_SYSTEMROOT:-${SYSTEMROOT:-C:\\WINDOWS}}"
    HERMETIC_WIN_WINDIR="${HERMETIC_WIN_WINDIR:-${WINDIR:-C:\\WINDOWS}}"
    HERMETIC_WIN_COMSPEC="${HERMETIC_WIN_COMSPEC:-${COMSPEC:-C:\\WINDOWS\\system32\\cmd.exe}}"
    HERMETIC_WIN_OS="${HERMETIC_WIN_OS:-${OS:-Windows_NT}}"
    HERMETIC_WIN_PATHEXT="${HERMETIC_WIN_PATHEXT:-${PATHEXT:-.COM;.EXE;.BAT;.CMD}}"
    HERMETIC_WIN_PROC_ARCH="${HERMETIC_WIN_PROC_ARCH:-${PROCESSOR_ARCHITECTURE:-AMD64}}"
    HERMETIC_WIN_NUM_PROCS="${HERMETIC_WIN_NUM_PROCS:-${NUMBER_OF_PROCESSORS:-2}}"
    if [[ -z "${HERMETIC_BASE_PATH:-}" ]]; then
      local _bp="/ucrt64/bin:/usr/bin:/bin"
      local _tool
      # git: 65-sdk-cache and bundle.py snapshot shipped SDK sources with `git ls-files` from native
      # Python, which does not see Git for Windows' cmd/ or mingw64/bin unless they are on PATH.
      HERMETIC_GIT="${HERMETIC_GIT:-$(command -v git 2>/dev/null || true)}"
      for _tool in "$HERMETIC_PYTHON" "$HERMETIC_CURL" "$HERMETIC_CMAKE" "$HERMETIC_NINJA" "$HERMETIC_NODE" "$HERMETIC_GIT"; do
        [[ -n "$_tool" ]] && _bp="$(_hermetic_append_path_dir "$_bp" "$(dirname "$_tool")")"
      done
      if [[ -x "$host_cache_home/lakeport/host-prereqs/jdk-17/bin/java.exe" ]]; then
        _bp="$(_hermetic_append_path_dir "$_bp" "$host_cache_home/lakeport/host-prereqs/jdk-17/bin")"
      fi
      _bp="$(_hermetic_append_path_dir "$_bp" "/c/WINDOWS/system32")"
      _bp="$(_hermetic_append_path_dir "$_bp" "/c/WINDOWS")"
      HERMETIC_BASE_PATH="$_bp"
    fi
    HERMETIC_BASE_PATH_WIN="$(cygpath -wp "$HERMETIC_BASE_PATH")"
  else
    HERMETIC_BASE_PATH="${HERMETIC_BASE_PATH:-/usr/bin:/bin}"
    HERMETIC_BASE_PATH_WIN=""
  fi

  _hermetic_assert_not_dev_shm "work" "$raw_work" || return $?
  _hermetic_assert_not_dev_shm "inputs" "$raw_inputs" || return $?
  _hermetic_assert_not_dev_shm "lock_dir" "$raw_lock_dir" || return $?
  _hermetic_assert_not_dev_shm "repo_root" "$HERMETIC_ROOT" || return $?

  mkdir -p "$raw_work" "$raw_inputs/sha256" "$raw_lock_dir" || return $?
  WORK="$(_hermetic_canonicalize "$raw_work")" || return $?
  INPUTS="$(_hermetic_canonicalize "$raw_inputs")" || return $?
  HERMETIC_HOST_LOCK_DIR="$(_hermetic_canonicalize "$raw_lock_dir")" || return $?
  HERMETIC_HOST_HOME="$host_home"
  HERMETIC_HOST_CACHE_HOME="$host_cache_home"

  _hermetic_assert_not_dev_shm "work(resolved)" "$WORK" || return $?
  _hermetic_assert_not_dev_shm "inputs(resolved)" "$INPUTS" || return $?
  _hermetic_assert_not_dev_shm "lock_dir(resolved)" "$HERMETIC_HOST_LOCK_DIR" || return $?

  mkdir -p "$WORK/home/.cache" "$WORK/tmp" "$WORK/stages"

  HERMETIC_CMAKE="${HERMETIC_CMAKE:-$(_hermetic_find_host_tool cmake || true)}"
  HERMETIC_ZSTD="${HERMETIC_ZSTD:-$(_hermetic_find_host_tool zstd || true)}"
  HERMETIC_NODE="${HERMETIC_NODE:-$(_hermetic_find_host_tool node || true)}"
  HERMETIC_JAVA="${HERMETIC_JAVA:-$(_hermetic_find_host_tool java || true)}"
  if /usr/bin/tar --version 2>/dev/null | grep -qi 'gnu tar'; then
    HERMETIC_TAR_IS_GNU=1
  else
    HERMETIC_TAR_IS_GNU=0
  fi

  TARGET="$raw_target"
  HOME="$WORK/home"
  XDG_CACHE_HOME="$WORK/home/.cache"
  TMPDIR="$WORK/tmp"
  LANG="C"
  LC_ALL="C"
  SOURCE_DATE_EPOCH="1767225600"
  OFFLINE="${OFFLINE:-0}"
  JOBS="${JOBS:-4}"
  VERSION="${VERSION:-0.0.0-dev}"
  OUT="${OUT:-$WORK/out}"
  HERMETIC_PINNED_PATH="${HERMETIC_PINNED_PATH:-}"

  unset LEAN_SYSROOT LEAN_PATH EMSDK EM_CONFIG EM_CACHE EM_TMPDIR \
        ANDROID_HOME ANDROID_SDK_ROOT ANDROID_NDK_HOME ANDROID_NDK_ROOT \
        LAKEPORT_TOOLCHAIN_CONFIG LAKEPORT_LEAN_TC LAKEPORT_ANDROID_RUNTIME_DIR \
        LAKEPORT_ANDROID_CLOSURE_DIR LAKEPORT_RUNTIME_TARBALL \
        LD_PRELOAD LD_AUDIT PYTHONPATH PYTHONHOME NODE_PATH

  export WORK TARGET HERMETIC_ROOT HERMETIC_LOCK_FILE INPUTS HERMETIC_HOST_LOCK_DIR \
         HERMETIC_HOST_HOME HERMETIC_HOST_CACHE_HOME \
         HERMETIC_CMAKE HERMETIC_ZSTD HERMETIC_NODE HERMETIC_JAVA HERMETIC_TAR_IS_GNU \
         HOME XDG_CACHE_HOME TMPDIR LANG LC_ALL SOURCE_DATE_EPOCH \
         OFFLINE JOBS VERSION OUT HERMETIC_PINNED_PATH \
         HERMETIC_PYTHON HERMETIC_EXE_EXT HERMETIC_CURL HERMETIC_CMAKE HERMETIC_NINJA \
         HERMETIC_MAKE HERMETIC_NODE HERMETIC_BASE_PATH HERMETIC_BASE_PATH_WIN \
         HERMETIC_WIN_SYSTEMROOT HERMETIC_WIN_WINDIR HERMETIC_WIN_COMSPEC \
         HERMETIC_WIN_OS HERMETIC_WIN_PATHEXT HERMETIC_WIN_PROC_ARCH HERMETIC_WIN_NUM_PROCS

  _STAGE_PENDING_INPUTS=()
  STAGE_NAME=""
  STAGE_DIR=""
  STAGE_OUT=""
}

lock_get() {
  if [[ $# -ne 1 ]]; then
    echo "usage: lock_get <dotted.path>" >&2
    return 2
  fi
  local dotted="$1"
  local lock_file="${HERMETIC_LOCK_FILE:-$HERMETIC_ROOT/packages/lakeport-cli/release-inputs.lock.json}"
  "$HERMETIC_PYTHON" -I - "$lock_file" "$dotted" <<'PY'
import json, sys

lock_path, dotted = sys.argv[1], sys.argv[2]
with open(lock_path, "r", encoding="utf-8") as f:
    data = json.load(f)

if data.get("schema") != "lakeport.release-inputs/1":
    sys.stderr.write(f"lock_get: unsupported lock schema {data.get('schema')!r}\n")
    sys.exit(2)

cur = data
rest = dotted
while rest:
    if not isinstance(cur, dict):
        sys.stderr.write(f"lock_get: path '{dotted}' traverses non-object before '{rest}'\n")
        sys.exit(1)
    if rest in cur:
        cur = cur[rest]
        rest = ""
        break
    if "." not in rest:
        sys.stderr.write(f"lock_get: missing lock path '{dotted}'\n")
        sys.exit(1)
    head, tail = rest.split(".", 1)
    if head not in cur:
        sys.stderr.write(f"lock_get: missing key '{head}' in path '{dotted}'\n")
        sys.exit(1)
    cur = cur[head]
    rest = tail

if cur is None:
    sys.stderr.write(f"lock_get: null value at '{dotted}'\n")
    sys.exit(1)
if isinstance(cur, str):
    if cur == "unmeasured" or cur == "":
        sys.stderr.write(f"lock_get: refusing unmeasured/empty value at '{dotted}'\n")
        sys.exit(1)
    print(cur)
elif isinstance(cur, bool):
    print("true" if cur else "false")
elif isinstance(cur, (int, float)):
    print(cur)
else:
    # Refuse dicts/lists containing unmeasured leaf values when queried directly
    def check_unmeasured(obj, pfx):
        if isinstance(obj, str) and obj == "unmeasured":
            sys.stderr.write(f"lock_get: refusing unmeasured value at '{pfx}'\n")
            sys.exit(1)
        elif isinstance(obj, dict):
            for k, v in obj.items():
                check_unmeasured(v, f"{pfx}.{k}")
        elif isinstance(obj, list):
            for idx, v in enumerate(obj):
                check_unmeasured(v, f"{pfx}[{idx}]")
    check_unmeasured(cur, dotted)
    print(json.dumps(cur, sort_keys=True))
PY
}

fetch_input() {
  if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo "usage: fetch_input <input-id> [host]" >&2
    return 2
  fi
  local input_id="$1"
  local host="${2:-${TARGET:-}}"
  local lock_file="${HERMETIC_LOCK_FILE:-$HERMETIC_ROOT/packages/lakeport-cli/release-inputs.lock.json}"

  local meta
  meta="$("$HERMETIC_PYTHON" -I - "$lock_file" "$input_id" "$host" <<'PY'
import json, re, sys

lock_path, input_id, host = sys.argv[1], sys.argv[2], sys.argv[3]
with open(lock_path, "r", encoding="utf-8") as f:
    data = json.load(f)
if data.get("schema") != "lakeport.release-inputs/1":
    sys.stderr.write(f"fetch_input: unsupported lock schema {data.get('schema')!r}\n")
    sys.exit(2)

if input_id.startswith("host-prereqs."):
    cur = data.get("host-prereqs")
    rest = input_id[len("host-prereqs."):]
else:
    cur = data.get("inputs")
    rest = input_id
while rest:
    if not isinstance(cur, dict):
        sys.stderr.write(f"fetch_input: invalid input path '{input_id}'\n")
        sys.exit(1)
    if rest in cur:
        cur = cur[rest]
        rest = ""
        break
    if "." not in rest:
        sys.stderr.write(f"fetch_input: unknown input '{input_id}'\n")
        sys.exit(1)
    head, tail = rest.split(".", 1)
    if head not in cur:
        sys.stderr.write(f"fetch_input: unknown input segment '{head}' in '{input_id}'\n")
        sys.exit(1)
    cur = cur[head]
    rest = tail

if not isinstance(cur, dict):
    sys.stderr.write(f"fetch_input: '{input_id}' does not resolve to an input object\n")
    sys.exit(1)

if "hosts" in cur and isinstance(cur["hosts"], dict):
    if not host:
        sys.stderr.write(f"fetch_input: host required for per-host input '{input_id}'\n")
        sys.exit(2)
    if host not in cur["hosts"]:
        sys.stderr.write(f"fetch_input: input '{input_id}' has no entry for host '{host}'\n")
        sys.exit(1)
    entry = cur["hosts"][host]
else:
    entry = cur

url = entry.get("url", "")
sha = entry.get("sha256", "")
size = entry.get("bytes", -1)
if not isinstance(url, str) or not url:
    sys.stderr.write(f"fetch_input: missing url for '{input_id}' ({host})\n")
    sys.exit(1)
if not isinstance(sha, str) or sha == "unmeasured" or not re.fullmatch(r"[0-9a-f]{64}", sha):
    sys.stderr.write(f"fetch_input: refusing unmeasured/invalid sha256 '{sha}' for '{input_id}' ({host})\n")
    sys.exit(1)
print(url)
print(sha)
print(size if isinstance(size, int) else -1)
PY
)"
  local url sha expected_bytes
  url="$(printf '%s\n' "$meta" | sed -n '1p')"
  sha="$(printf '%s\n' "$meta" | sed -n '2p')"
  expected_bytes="$(printf '%s\n' "$meta" | sed -n '3p')"

  local cache_path="$INPUTS/sha256/$sha"
  mkdir -p "$INPUTS/sha256"

  if [[ -f "$cache_path" ]]; then
    local actual_sha actual_bytes
    actual_sha="$("$HERMETIC_PYTHON" -I -c '
import hashlib, os, sys
p = sys.argv[1]
h = hashlib.sha256()
with open(p, "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
        h.update(chunk)
print(h.hexdigest(), os.path.getsize(p))
' "$cache_path")"
    local got_sha="${actual_sha%% *}"
    local got_bytes="${actual_sha##* }"
    if [[ "$got_sha" == "$sha" ]] && [[ "$expected_bytes" -lt 0 || "$got_bytes" -eq "$expected_bytes" ]]; then
      printf '%s\n' "$cache_path"
      return 0
    fi
    if [[ "${OFFLINE:-0}" == "1" ]]; then
      echo "fetch_input: corrupted cached file $cache_path (got sha256=$got_sha bytes=$got_bytes, want sha256=$sha bytes=$expected_bytes) in --offline mode" >&2
      return 1
    fi
    rm -f "$cache_path"
  fi

  if [[ "${OFFLINE:-0}" == "1" ]]; then
    echo "fetch_input: offline mode cannot fetch missing input '$input_id' (host='${host:-none}', expected $cache_path)" >&2
    return 1
  fi

  local tmp_file
  tmp_file="$(/usr/bin/mktemp "$TMPDIR/fetch-${sha:0:12}.XXXXXX")"
  local curl_env=(
    HOME="$HOME" XDG_CACHE_HOME="$XDG_CACHE_HOME" TMPDIR="$TMPDIR"
    PATH="${HERMETIC_BASE_PATH:-/usr/bin:/bin}" LANG="C" LC_ALL="C"
  )
  if _hermetic_is_win32; then
    curl_env+=(
      SYSTEMROOT="$HERMETIC_WIN_SYSTEMROOT" WINDIR="$HERMETIC_WIN_WINDIR"
      COMSPEC="$HERMETIC_WIN_COMSPEC" OS="$HERMETIC_WIN_OS"
      TEMP="$(_hermetic_to_native_path "$TMPDIR")" TMP="$(_hermetic_to_native_path "$TMPDIR")"
    )
  fi
  # --retry alone does not retry DNS failures (curl exit 6), which hosted runners hit transiently;
  # --retry-all-errors is safe because every download is verified against its pinned sha256 below.
  if ! /usr/bin/env -i "${curl_env[@]}" \
      "${HERMETIC_CURL:-/usr/bin/curl}" -sSfL --retry 6 --retry-delay 5 --retry-all-errors \
      --connect-timeout 30 -o "$tmp_file" "$url"; then
    rm -f "$tmp_file"
    echo "fetch_input: download failed for '$input_id' ($url)" >&2
    return 1
  fi

  local dl_check
  dl_check="$("$HERMETIC_PYTHON" -I -c '
import hashlib, os, sys
p = sys.argv[1]
h = hashlib.sha256()
with open(p, "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
        h.update(chunk)
print(h.hexdigest(), os.path.getsize(p))
' "$tmp_file")"
  local got_sha="${dl_check%% *}"
  local got_bytes="${dl_check##* }"
  if [[ "$got_sha" != "$sha" ]]; then
    rm -f "$tmp_file"
    echo "fetch_input: sha256 mismatch for '$input_id' ($url): got $got_sha, expected $sha" >&2
    return 1
  fi
  if [[ "$expected_bytes" -ge 0 && "$got_bytes" -ne "$expected_bytes" ]]; then
    rm -f "$tmp_file"
    echo "fetch_input: byte-size mismatch for '$input_id' ($url): got $got_bytes, expected $expected_bytes" >&2
    return 1
  fi

  chmod 0644 "$tmp_file"
  mv -f "$tmp_file" "$cache_path"
  printf '%s\n' "$cache_path"
}

# Canonical receipt chain hashing for upstream `lakeport.release-stage/1` receipts.
# Excluded volatile / run-specific top-level fields:
#   - `started`    : UTC wall-clock start timestamp
#   - `duration_s` : wall-clock elapsed seconds
#   - `reason`     : free-form summary string (stages 60/65 embed wall-clock timings)
#   - `commands`   : raw executed argv log (embeds run-specific work/tmp paths)
# Retained deterministic fields: `schema`, `stage`, `target`, `status`, `inputs`,
# `outputs`, `host_tools`, and any structured stage metadata (e.g. `substeps`).
stage_receipt_chain_hash() {
  if [[ $# -ne 1 ]]; then
    echo "usage: stage_receipt_chain_hash <receipt.json>" >&2
    return 2
  fi
  "$HERMETIC_PYTHON" -I - "$1" <<'PY'
import hashlib, json, pathlib, sys

VOLATILE_RECEIPT_FIELDS = frozenset({"started", "duration_s", "reason", "commands"})
p = pathlib.Path(sys.argv[1])
doc = json.loads(p.read_text(encoding="utf-8"))
if not isinstance(doc, dict) or doc.get("schema") != "lakeport.release-stage/1":
    sys.stderr.write(f"stage_receipt_chain_hash: not a lakeport.release-stage/1 receipt: {p}\n")
    sys.exit(1)
canonical = {k: v for k, v in doc.items() if k not in VOLATILE_RECEIPT_FIELDS}
encoded = json.dumps(canonical, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
print(hashlib.sha256(encoded).hexdigest())
PY
}

_stage_hash_paths() {
  "$HERMETIC_PYTHON" -I - "$WORK" "$HERMETIC_ROOT" "$INPUTS" "$@" <<'PY'
import hashlib, json, os, pathlib, sys

work = pathlib.Path(sys.argv[1]).resolve()
repo = pathlib.Path(sys.argv[2]).resolve()
inputs = pathlib.Path(sys.argv[3]).resolve()
paths = sys.argv[4:]

# Keep in sync with stage_receipt_chain_hash and stage_begin.
VOLATILE_RECEIPT_FIELDS = frozenset({"started", "duration_s", "reason", "commands"})

def sha_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

def hash_input_file(p: pathlib.Path) -> str:
    if p.name == "receipt.json":
        try:
            doc = json.loads(p.read_text(encoding="utf-8"))
        except Exception:
            doc = None
        if isinstance(doc, dict) and doc.get("schema") == "lakeport.release-stage/1":
            canonical = {k: v for k, v in doc.items() if k not in VOLATILE_RECEIPT_FIELDS}
            encoded = json.dumps(canonical, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
            return hashlib.sha256(encoded).hexdigest()
    return sha_file(p)

def rel_key(p: pathlib.Path) -> str:
    rp = p.resolve()
    for prefix, root in (("work", work), ("repo", repo), ("inputs", inputs)):
        try:
            rel = rp.relative_to(root).as_posix()
            return f"{prefix}/{rel}"
        except ValueError:
            pass
    return rp.as_posix()

for raw in paths:
    p = pathlib.Path(raw)
    if not p.exists() and not p.is_symlink():
        sys.stderr.write(f"stage_input: missing path '{raw}'\n")
        sys.exit(1)
    if p.is_symlink():
        target = os.readlink(p)
        h = hashlib.sha256(f"symlink:{target}".encode("utf-8")).hexdigest()
        print(f"{rel_key(p)}\t{h}")
    elif p.is_file():
        print(f"{rel_key(p)}\t{hash_input_file(p)}")
    elif p.is_dir():
        base_key = rel_key(p)
        for root_dir, dirnames, filenames in os.walk(p, followlinks=False):
            dirnames.sort()
            filenames.sort()
            rp_root = pathlib.Path(root_dir)
            for fn in filenames:
                fp = rp_root / fn
                sub = fp.relative_to(p).as_posix()
                if fp.is_symlink():
                    target = os.readlink(fp)
                    h = hashlib.sha256(f"symlink:{target}".encode("utf-8")).hexdigest()
                else:
                    h = hash_input_file(fp)
                print(f"{base_key}/{sub}\t{h}")
    else:
        sys.stderr.write(f"stage_input: unsupported path type '{raw}'\n")
        sys.exit(1)
PY
}

stage_input() {
  if [[ $# -eq 0 ]]; then
    return 0
  fi
  if [[ -z "${STAGE_DIR:-}" ]]; then
    _STAGE_PENDING_INPUTS+=("$@")
    return 0
  fi
  _stage_hash_paths "$@" >> "$STAGE_DIR/.inputs.tsv"
}

stage_begin() {
  if [[ $# -ne 1 ]]; then
    echo "usage: stage_begin <NN-name>" >&2
    return 2
  fi
  STAGE_NAME="$1"
  STAGE_DIR="$WORK/stages/$STAGE_NAME"
  STAGE_OUT="$STAGE_DIR/out"
  export STAGE_NAME STAGE_DIR STAGE_OUT

  local auto_inputs=(
    "$HERMETIC_ROOT/scripts/release/hermetic/lib.sh"
    "$HERMETIC_ROOT/scripts/release/hermetic/stages/${STAGE_NAME}.sh"
    "$HERMETIC_LOCK_FILE"
  )

  local existing_receipt="$STAGE_DIR/receipt.json"
  if [[ -f "$existing_receipt" ]]; then
    local skip_rc=0
    "$HERMETIC_PYTHON" -I - "$existing_receipt" "$WORK" "$HERMETIC_ROOT" "$INPUTS" "$TARGET" "$STAGE_OUT" \
        "${#auto_inputs[@]}" "${auto_inputs[@]}" ${_STAGE_PENDING_INPUTS[@]+"${_STAGE_PENDING_INPUTS[@]}"} <<'PY' || skip_rc=$?
import hashlib, json, os, pathlib, sys

rec_path = pathlib.Path(sys.argv[1])
work = pathlib.Path(sys.argv[2]).resolve()
repo = pathlib.Path(sys.argv[3]).resolve()
inputs = pathlib.Path(sys.argv[4]).resolve()
target = sys.argv[5]
stage_out = pathlib.Path(sys.argv[6])
n_auto = int(sys.argv[7])
auto_paths = sys.argv[8 : 8 + n_auto]
pending_paths = sys.argv[8 + n_auto :]

try:
    rec = json.loads(rec_path.read_text(encoding="utf-8"))
except Exception:
    sys.exit(1)

if rec.get("schema") != "lakeport.release-stage/1":
    sys.exit(1)
if rec.get("status") != "passed":
    sys.exit(1)
if rec.get("target") != target:
    sys.exit(1)

rec_inputs = rec.get("inputs")
rec_outputs = rec.get("outputs")
if not isinstance(rec_inputs, dict) or not isinstance(rec_outputs, dict):
    sys.exit(1)

# Keep in sync with stage_receipt_chain_hash and _stage_hash_paths.
VOLATILE_RECEIPT_FIELDS = frozenset({"started", "duration_s", "reason", "commands"})

def sha_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

def hash_output_one(p: pathlib.Path) -> str:
    if p.is_symlink():
        return hashlib.sha256(f"symlink:{os.readlink(p)}".encode("utf-8")).hexdigest()
    return sha_file(p)

def hash_input_one(p: pathlib.Path) -> str:
    if p.is_symlink():
        return hashlib.sha256(f"symlink:{os.readlink(p)}".encode("utf-8")).hexdigest()
    if p.name == "receipt.json":
        try:
            doc = json.loads(p.read_text(encoding="utf-8"))
        except Exception:
            doc = None
        if isinstance(doc, dict) and doc.get("schema") == "lakeport.release-stage/1":
            canonical = {k: v for k, v in doc.items() if k not in VOLATILE_RECEIPT_FIELDS}
            encoded = json.dumps(canonical, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
            return hashlib.sha256(encoded).hexdigest()
    return sha_file(p)

def rel_key(p: pathlib.Path) -> str:
    rp = p.resolve()
    for prefix, root in (("work", work), ("repo", repo), ("inputs", inputs)):
        try:
            return f"{prefix}/{rp.relative_to(root).as_posix()}"
        except ValueError:
            pass
    return rp.as_posix()

def resolve_key(key: str) -> pathlib.Path:
    if key.startswith("work/"):
        return work / key[5:]
    if key.startswith("repo/"):
        return repo / key[5:]
    if key.startswith("inputs/"):
        return inputs / key[7:]
    return pathlib.Path(key)

def expand_paths(raw_list):
    out = {}
    for raw in raw_list:
        p = pathlib.Path(raw)
        if not p.exists() and not p.is_symlink():
            sys.exit(1)
        if p.is_dir() and not p.is_symlink():
            bk = rel_key(p)
            for root_dir, dirnames, filenames in os.walk(p, followlinks=False):
                dirnames.sort()
                filenames.sort()
                rp_root = pathlib.Path(root_dir)
                for fn in filenames:
                    fp = rp_root / fn
                    sub = fp.relative_to(p).as_posix()
                    out[f"{bk}/{sub}"] = hash_input_one(fp)
        else:
            out[rel_key(p)] = hash_input_one(p)
    return out

auto_map = expand_paths(auto_paths)

if pending_paths:
    want = dict(auto_map)
    want.update(expand_paths(pending_paths))
    if want != rec_inputs:
        sys.exit(1)
else:
    # Verify auto inputs are present & unchanged, and EVERY recorded input still matches its hash.
    for k, v in auto_map.items():
        if rec_inputs.get(k) != v:
            sys.exit(1)
    for k, want_sha in rec_inputs.items():
        p = resolve_key(k)
        if not p.exists() and not p.is_symlink():
            sys.exit(1)
        if hash_input_one(p) != want_sha:
            sys.exit(1)

# Verify every recorded output still exists and matches its hash.
if not stage_out.is_dir():
    sys.exit(1)
for rel, want_sha in rec_outputs.items():
    op = stage_out / rel
    if not op.exists() and not op.is_symlink():
        sys.exit(1)
    if hash_output_one(op) != want_sha:
        sys.exit(1)

sys.exit(0)
PY
    if [[ "$skip_rc" -eq 0 ]]; then
      _STAGE_PENDING_INPUTS=()
      echo "[$STAGE_NAME] skipped (unchanged inputs, verified passed receipt)" >&2
      return 10
    fi
  fi

  rm -rf "$STAGE_OUT" "$STAGE_DIR/tmp" "$STAGE_DIR/receipt.json"
  mkdir -p "$STAGE_OUT" "$STAGE_DIR/tmp"
  : > "$STAGE_DIR/.inputs.tsv"
  : > "$STAGE_DIR/.commands.jsonl"
  "$HERMETIC_PYTHON" -I - <<'PY' > "$STAGE_DIR/.started"
import time
print(f"{time.time():.6f} {time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())}")
PY

  _stage_hash_paths "${auto_inputs[@]}" >> "$STAGE_DIR/.inputs.tsv"
  if [[ ${#_STAGE_PENDING_INPUTS[@]} -gt 0 ]]; then
    _stage_hash_paths "${_STAGE_PENDING_INPUTS[@]}" >> "$STAGE_DIR/.inputs.tsv"
    _STAGE_PENDING_INPUTS=()
  fi
  return 0
}

stage_out_of() {
  if [[ $# -ne 1 ]]; then
    echo "usage: stage_out_of <NN-name>" >&2
    return 2
  fi
  local dep="$1"
  local rec="$WORK/stages/$dep/receipt.json"
  local out_dir="$WORK/stages/$dep/out"
  if [[ ! -f "$rec" ]]; then
    echo "stage_out_of: missing receipt for prerequisite stage '$dep' ($rec)" >&2
    return 1
  fi
  local st
  st="$("$HERMETIC_PYTHON" -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("status",""))' "$rec")"
  if [[ "$st" != "passed" ]]; then
    echo "stage_out_of: prerequisite stage '$dep' status is '$st' (expected 'passed')" >&2
    return 1
  fi
  if [[ ! -d "$out_dir" ]]; then
    echo "stage_out_of: missing output dir for '$dep' ($out_dir)" >&2
    return 1
  fi
  printf '%s\n' "$out_dir"
}

run_clean() {
  if [[ $# -lt 1 ]]; then
    echo "usage: run_clean [KEY=VAL ...] <cmd>..." >&2
    return 2
  fi
  local extra_env=()
  while [[ $# -gt 0 && "$1" == *=* && "$1" != /* ]]; do
    extra_env+=("$1")
    shift
  done
  if [[ $# -lt 1 ]]; then
    echo "run_clean: missing command" >&2
    return 2
  fi

  local clean_path="${HERMETIC_BASE_PATH:-/usr/bin:/bin}"
  if [[ -n "${HERMETIC_PINNED_PATH:-}" ]]; then
    clean_path="${HERMETIC_PINNED_PATH}:${clean_path}"
  fi

  if [[ -n "${STAGE_DIR:-}" && -f "$STAGE_DIR/.commands.jsonl" ]]; then
    "$HERMETIC_PYTHON" -I -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "$@" >> "$STAGE_DIR/.commands.jsonl"
  fi

  local win_env=()
  if _hermetic_is_win32; then
    local win_tmp win_home
    win_tmp="$(_hermetic_to_native_path "$TMPDIR")"
    win_home="$(_hermetic_to_native_path "$HOME")"
    win_env=(
      SYSTEMROOT="$HERMETIC_WIN_SYSTEMROOT"
      WINDIR="$HERMETIC_WIN_WINDIR"
      COMSPEC="$HERMETIC_WIN_COMSPEC"
      OS="$HERMETIC_WIN_OS"
      PATHEXT="$HERMETIC_WIN_PATHEXT"
      PROCESSOR_ARCHITECTURE="$HERMETIC_WIN_PROC_ARCH"
      NUMBER_OF_PROCESSORS="$HERMETIC_WIN_NUM_PROCS"
      USERPROFILE="$win_home"
      TEMP="$win_tmp"
      TMP="$win_tmp"
    )
  fi

  /usr/bin/env -i \
    HOME="$HOME" \
    XDG_CACHE_HOME="$XDG_CACHE_HOME" \
    TMPDIR="$TMPDIR" \
    PATH="$clean_path" \
    LANG="C" \
    LC_ALL="C" \
    SOURCE_DATE_EPOCH="$SOURCE_DATE_EPOCH" \
    ${win_env[@]+"${win_env[@]}"} \
    ${extra_env[@]+"${extra_env[@]}"} \
    "$@"
}

with_compile_locks() {
  # Compile-lock wait policy (docs/implementation/compile-lock-fairness-proposal.md, agreed 2026-11-30):
  # same two lock identities and order; one bounded acquisition deadline for both locks
  # (pipeline class: HERMETIC_LOCK_WAIT_S, default 3600 s); waits > 10 s are reported; a timeout
  # exits 75 and the stage receipt records `blocked: compile lock timeout` (never a silent skip);
  # a 30 s unlocked yield precedes every acquisition (stage-level holder).
  if [[ $# -lt 1 ]]; then
    echo "usage: with_compile_locks <cmd>..." >&2
    return 2
  fi
  local lock_dir="${HERMETIC_HOST_LOCK_DIR:?hermetic_init not called}"
  local yield_s="${HERMETIC_LOCK_YIELD_S:-30}"
  local wait_s="${HERMETIC_LOCK_WAIT_S:-3600}"
  mkdir -p "$lock_dir"
  if [[ "$yield_s" =~ ^[0-9]+$ && "$yield_s" -gt 0 ]]; then
    /bin/sleep "$yield_s"
  fi
  # Cooperative pause: while the hold file exists the driver waits here holding no lock, so
  # another owner can be given a guaranteed slot (`touch $WORK/.lock-hold`, then `rm` it).
  # Never pause a pipeline with SIGSTOP: a stopped background job's group is orphaned and killed.
  local hold="${HERMETIC_LOCK_HOLD_FILE:-${WORK:-}/.lock-hold}"
  if [[ -n "${WORK:-}" && -e "$hold" ]]; then
    echo "with_compile_locks: paused by $hold (no lock held)" >&2
    while [[ -e "$hold" ]]; do /bin/sleep 5; done
    echo "with_compile_locks: resumed" >&2
  fi
  local t0; t0="$(date +%s)"
  local rc=0
  local tmo="$lock_dir/.timeout.$$.$RANDOM"
  rm -f "$tmo"
  if command -v flock >/dev/null 2>&1; then
    (
      exec 200>>"$lock_dir/pure-compile.lock"
      flock -w "$wait_s" 200 || { : > "$tmo"; exit 75; }
      now="$(date +%s)"; left=$(( wait_s - (now - t0) )); [[ $left -lt 1 ]] && left=1
      exec 201>>"$lock_dir/lean-build.lock"
      flock -w "$left" 201 || { : > "$tmo"; exit 75; }
      waited=$(( $(date +%s) - t0 ))
      [[ $waited -gt 10 ]] && echo "with_compile_locks: waited ${waited}s for compile locks" >&2
      "$@"
    ) || rc=$?
  else
    (
      # Canonical lockdir owner, shared with build.sh, build.ps1, the CLI and
      # tools/build-runtime-closure.py (#32): key=value lines pid/start_time/token/cmd/pgids.
      # start_time kinds: digits (Linux /proc/<pid>/stat field 22; Windows FILETIME), sec_usec
      # (darwin C), lstart (`TZ=UTC LC_ALL=C ps -o lstart=`); anything else is unknown. A start
      # time proves PID reuse only when both kinds are known and equal and the values differ;
      # otherwise reclaim is death-only. On MSYS/Cygwin the pid is the Windows PID and liveness
      # is probed natively (never `kill -0` or /proc, which use MSYS PIDs).
      _lp_norm() { printf '%s' "$1" | tr '\t\r' '  ' | tr -s ' ' | sed 's/^ //;s/ $//'; }
      _lp_kind() {
        local v; v="$(_lp_norm "$1")"
        if [[ -z "$v" ]]; then echo unknown
        elif [[ "$v" =~ ^[0-9]+$ ]]; then echo digits
        elif [[ "$v" =~ ^[0-9]+\.[0-9]+$ ]]; then echo sec_usec
        elif [[ "$v" =~ ^[A-Za-z]{3}\ [A-Za-z]{3}\ [0-9]{1,2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}\ [0-9]{4}$ ]]; then echo lstart
        else echo unknown; fi
      }
      _lp_reuse() {
        local r p kr; r="$(_lp_norm "$1")"; p="$(_lp_norm "$2")"; kr="$(_lp_kind "$r")"
        [[ "$kr" != unknown && "$kr" == "$(_lp_kind "$p")" && "$r" != "$p" ]]
      }
      _lp_win_probe() {
        # Prints "ALIVE <filetime>", "ALIVE", "DEAD" or "UNKNOWN" for a Windows PID.
        local out
        out="$("${HERMETIC_PYTHON:-python3}" -I - "$1" 2>/dev/null <<'PYW' | tr -d '\r'
import ctypes, sys
pid = int(sys.argv[1])
k32 = ctypes.WinDLL("kernel32", use_last_error=True)
h = k32.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
if not h:
    print("DEAD" if ctypes.get_last_error() == 87 else "UNKNOWN")
    sys.exit(0)
try:
    code = ctypes.c_ulong(0)
    if not k32.GetExitCodeProcess(h, ctypes.byref(code)):
        print("UNKNOWN")
    elif code.value != 259:  # STILL_ACTIVE
        print("DEAD")
    else:
        c, e, k, u = (ctypes.c_ulonglong(0) for _ in range(4))
        ok = k32.GetProcessTimes(h, ctypes.byref(c), ctypes.byref(e), ctypes.byref(k), ctypes.byref(u))
        print(f"ALIVE {c.value}" if ok else "ALIVE")
finally:
    k32.CloseHandle(h)
PYW
)" || out=""
        case "$out" in ALIVE*|DEAD) echo "$out" ;; *) echo UNKNOWN ;; esac
      }
      _lp_posix_start() {
        if [[ -r "/proc/$1/stat" ]]; then
          awk -F') ' '{split($2, a, " "); print a[20]}' "/proc/$1/stat" 2>/dev/null
        else
          TZ=UTC LC_ALL=C ps -o lstart= -p "$1" 2>/dev/null | tr -s ' ' | sed 's/^ //;s/ $//'
        fi
      }
      _lp_probe() {
        # Prints "ALIVE [start]", "DEAD" or "UNKNOWN".
        if _hermetic_is_win32; then _lp_win_probe "$1"; return; fi
        local err
        if kill -0 "$1" 2>/dev/null; then echo "ALIVE $(_lp_posix_start "$1")"; return; fi
        err="$(kill -0 "$1" 2>&1)"
        case "$err" in *[Nn]o\ such\ process*|*ESRCH*) echo DEAD ;; *) echo UNKNOWN ;; esac
      }
      _lp_pgids_gone() {
        # Every recorded process group must be gone (ESRCH). Windows: any pgid means no reclaim.
        local pgs="$1" pg err
        [[ -z "$(_lp_norm "${pgs//,/ }")" ]] && return 0
        _hermetic_is_win32 && return 1
        for pg in ${pgs//,/ }; do
          [[ "$pg" =~ ^[0-9]+$ && "$pg" -gt 0 ]] || return 1
          kill -0 -- "-$pg" 2>/dev/null && return 1
          err="$(kill -0 -- "-$pg" 2>&1)"
          case "$err" in *[Nn]o\ such\ process*|*ESRCH*) ;; *) return 1 ;; esac
        done
        return 0
      }
      _lp_field() { sed -n "s/^$2=//p" "$1" 2>/dev/null | head -n 1 | tr -d '\r'; }
      # The owner is this subshell, which waits for the locked command, not the caller ($$):
      # killing the caller must not free the lock while the command still runs. bash 3.2
      # (macOS /bin/bash) has no BASHPID, so a direct child reports its parent instead.
      self_pid="${BASHPID:-}"
      if ! [[ "$self_pid" =~ ^[0-9]+$ ]]; then
        sh -c 'echo $PPID' > "$lock_dir/.self.$$.$RANDOM.pid" 2>/dev/null
        self_pid="$(cat "$lock_dir"/.self.$$.*.pid 2>/dev/null | head -n 1)"; rm -f "$lock_dir"/.self.$$.*.pid
      fi
      if ! [[ "$self_pid" =~ ^[0-9]+$ ]]; then
        echo "with_compile_locks: cannot determine the lock owner PID" >&2
        exit 1
      fi
      if _hermetic_is_win32; then
        my_pid="$(tr -d '\r' < "/proc/$self_pid/winpid" 2>/dev/null)"
        if ! [[ "$my_pid" =~ ^[0-9]+$ ]]; then
          echo "with_compile_locks: cannot read the Windows PID (/proc/$self_pid/winpid)" >&2
          exit 1
        fi
        my_probe="$(_lp_win_probe "$my_pid")"
        my_start="UNKNOWN"; [[ "$my_probe" == "ALIVE "* ]] && my_start="${my_probe#ALIVE }"
      else
        my_pid="$self_pid"
        my_start="$(_lp_posix_start "$self_pid")"; [[ -n "$my_start" ]] || my_start="UNKNOWN"
      fi
      token="$my_pid-$(date +%s)-$RANDOM$RANDOM"
      _lp_acquire_ld() {
        local ld="$1" deadline="$2"
        while true; do
          if mkdir "$ld" 2>/dev/null; then
            printf 'pid=%s\nstart_time=%s\ntoken=%s\ncmd=%s\npgids=\n' "$my_pid" "$my_start" "$token" \
              "hermetic ${STAGE_NAME:-lib.sh}" > "$ld/.owner.tmp.$$" && mv -f "$ld/.owner.tmp.$$" "$ld/owner"
            return 0
          fi
          # Reclaim only a verifiably stale owner. A missing, unreadable or non-canonical owner
          # file is unknown, never dead.
          if [[ -r "$ld/owner" ]]; then
            local opid ostart otok opg probe
            opid="$(_lp_field "$ld/owner" pid)"; ostart="$(_lp_field "$ld/owner" start_time)"
            otok="$(_lp_field "$ld/owner" token)"; opg="$(_lp_field "$ld/owner" pgids)"
            if [[ "$opid" =~ ^[0-9]+$ && "$opid" -gt 0 && -n "$otok" ]] && _lp_pgids_gone "$opg"; then
              probe="$(_lp_probe "$opid")"
              if [[ "$probe" == DEAD ]] || { [[ "$probe" == "ALIVE "* ]] && _lp_reuse "$ostart" "${probe#ALIVE }"; }; then
                local tomb="$ld.tomb.$token"
                if mv "$ld" "$tomb" 2>/dev/null; then
                  if [[ "$(_lp_field "$tomb/owner" token)" == "$otok" ]]; then
                    rm -rf "$tomb"
                  elif [[ ! -e "$ld" ]]; then
                    mv "$tomb" "$ld" 2>/dev/null || true   # raced with a fresh owner: put it back
                  fi
                fi
                continue
              fi
            fi
          fi
          [[ "$(date +%s)" -ge "$deadline" ]] && return 75
          /bin/sleep 0.5
        done
      }
      _lp_release_ld() {
        local ld="$1"
        [[ -d "$ld" ]] || return 0
        if [[ "$(_lp_field "$ld/owner" token)" == "$token" ]]; then
          local tomb="$ld.tomb.$token"
          mv "$ld" "$tomb" 2>/dev/null && rm -rf "$tomb"
        fi
      }
      l1="$lock_dir/pure-compile.lockdir"; l2="$lock_dir/lean-build.lockdir"
      deadline=$(( t0 + wait_s ))
      _lp_acquire_ld "$l1" "$deadline" || { : > "$tmo"; exit 75; }
      trap '_lp_release_ld "$l1"' EXIT INT TERM
      _lp_acquire_ld "$l2" "$deadline" || { : > "$tmo"; exit 75; }
      trap '_lp_release_ld "$l2"; _lp_release_ld "$l1"' EXIT INT TERM
      waited=$(( $(date +%s) - t0 ))
      [[ $waited -gt 10 ]] && echo "with_compile_locks: waited ${waited}s for compile locks" >&2
      "$@"
    ) || rc=$?
  fi
  if [[ -f "$tmo" ]]; then
    rm -f "$tmo"
    echo "with_compile_locks: blocked: compile lock timeout after ${wait_s}s ($lock_dir)" >&2
    [[ -n "${STAGE_DIR:-}" ]] && : > "$STAGE_DIR/.compile-lock-timeout"
  fi
  return $rc
}

stage_end() {
  if [[ $# -lt 1 ]]; then
    echo "usage: stage_end <passed|failed|blocked|unsupported> [reason]" >&2
    return 2
  fi
  local status="$1"
  local reason="${2:-}"
  case "$status" in
    passed|failed|blocked|unsupported) ;;
    *)
      echo "stage_end: invalid status '$status'" >&2
      return 2
      ;;
  esac
  if [[ -z "${STAGE_DIR:-}" ]]; then
    echo "stage_end: stage_begin was not called" >&2
    return 2
  fi
  if [[ "$status" == "failed" && -f "$STAGE_DIR/.compile-lock-timeout" ]]; then
    status="blocked"
    reason="compile lock timeout (${HERMETIC_LOCK_WAIT_S:-3600}s); ${reason}"
  fi
  rm -f "$STAGE_DIR/.compile-lock-timeout"

  "$HERMETIC_PYTHON" -I - "$STAGE_NAME" "$TARGET" "$STAGE_DIR" "$STAGE_OUT" "$status" "$reason" \
    "${HERMETIC_CMAKE:-cmake}" "${HERMETIC_ZSTD:-zstd}" "${HERMETIC_NODE:-node}" "${HERMETIC_JAVA:-java}" <<'PY'
import hashlib, json, os, pathlib, shutil, subprocess, sys, time

stage_name, target, stage_dir_s, stage_out_s, status, reason = sys.argv[1:7]
cmake_bin, zstd_bin, node_bin, java_bin = sys.argv[7:11]
stage_dir = pathlib.Path(stage_dir_s)
stage_out = pathlib.Path(stage_out_s)

started_epoch = time.time()
started_iso = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
started_file = stage_dir / ".started"
if started_file.is_file():
    parts = started_file.read_text(encoding="utf-8").strip().split(" ", 1)
    if len(parts) == 2:
        started_epoch = float(parts[0])
        started_iso = parts[1]
duration_s = round(max(0.0, time.time() - started_epoch), 3)

inputs_map = {}
inputs_tsv = stage_dir / ".inputs.tsv"
if inputs_tsv.is_file():
    for line in inputs_tsv.read_text(encoding="utf-8").splitlines():
        if "\t" in line:
            k, v = line.split("\t", 1)
            inputs_map[k] = v

commands = []
cmds_file = stage_dir / ".commands.jsonl"
if cmds_file.is_file():
    for line in cmds_file.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line:
            commands.append(json.loads(line))

def sha_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

outputs_map = {}
if stage_out.is_dir():
    for root_dir, dirnames, filenames in os.walk(stage_out, followlinks=False):
        dirnames.sort()
        filenames.sort()
        rp_root = pathlib.Path(root_dir)
        for fn in filenames:
            fp = rp_root / fn
            rel = fp.relative_to(stage_out).as_posix()
            if fp.is_symlink():
                outputs_map[rel] = hashlib.sha256(f"symlink:{os.readlink(fp)}".encode("utf-8")).hexdigest()
            else:
                outputs_map[rel] = sha_file(fp)

def tool_version(name: str, argv: list[str]) -> str:
    if os.name == "nt":
        env = {
            "PATH": os.environ.get("HERMETIC_BASE_PATH_WIN", os.environ.get("PATH", "")),
            "SYSTEMROOT": os.environ.get("HERMETIC_WIN_SYSTEMROOT", os.environ.get("SYSTEMROOT", r"C:\WINDOWS")),
            "LANG": "C",
            "LC_ALL": "C",
        }
        resolved = shutil.which(argv[0], path=env["PATH"])
        if not resolved:
            return "absent (FileNotFoundError)"
        argv = [resolved, *argv[1:]]
    else:
        env = {"PATH": "/usr/bin:/bin", "LANG": "C", "LC_ALL": "C"}
    try:
        r = subprocess.run(argv, capture_output=True, text=True, env=env, timeout=5)
        out = (r.stdout or r.stderr or "").strip()
        return out.splitlines()[0] if out else f"exit={r.returncode}"
    except Exception as e:
        return f"absent ({type(e).__name__})"

py_bin = sys.executable if os.name == "nt" else "python3"

host_tools = {
    "cc": tool_version("cc", ["cc", "--version"]),
    "cmake": tool_version("cmake", [cmake_bin, "--version"]),
    "make": tool_version("make", ["make", "--version"]),
    "ninja": tool_version("ninja", ["ninja", "--version"]),
    "python3": tool_version("python3", [py_bin, "--version"]),
    "git": tool_version("git", ["git", "--version"]),
    "curl": tool_version("curl", ["curl", "--version"]),
    "tar": tool_version("tar", ["tar", "--version"]),
    "zstd": tool_version("zstd", [zstd_bin, "--version"]),
    "unzip": tool_version("unzip", ["unzip", "-v"]),
    "node": tool_version("node", [node_bin, "--version"]),
    "java": tool_version("java", [java_bin, "-version"]),
}

receipt = {
    "schema": "lakeport.release-stage/1",
    "stage": stage_name,
    "target": target,
    "status": status,
    "reason": reason,
    "inputs": dict(sorted(inputs_map.items())),
    "outputs": dict(sorted(outputs_map.items())),
    "host_tools": host_tools,
    "commands": commands,
    "started": started_iso,
    "duration_s": duration_s,
}

tmp_rec = stage_dir / ".receipt.json.tmp"
tmp_rec.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
os.replace(tmp_rec, stage_dir / "receipt.json")
for aux in (started_file, inputs_tsv, cmds_file):
    if aux.exists():
        aux.unlink()
PY
  echo "[$STAGE_NAME] $status${reason:+: $reason}" >&2
}
