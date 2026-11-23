#!/usr/bin/env bash
# Lakeport Storage Plugin — Bounded, Resource-Guarded Durable Test Runner
#
# Runs sequentially (max 1 active compile/test process at a time, never /dev/shm):
#   1. Resource headroom gate (`MemAvailable >= 16 GiB`, `cgroup_headroom >= 16 GiB`, `disk >= 10 GiB`).
#   2. Lean 4 compile (`-DwarningAsError=true`) + `leanchecker` + `#print axioms` audit + fixture emission.
#   3. Linux C (`storage_linux.c`) compiled & executed WITH `-fsanitize=address,undefined` against real `libsqlite3.so.0`.
#   4. Web (`storage.mjs` + `sqlite-wasm-driver.mjs`) Node.js contract + real `@sqlite.org/sqlite-wasm` (when available).
#   5. Android (`StoragePlugin.java`) compiled via `javac` against real `dev.lakeport.runtime.plugin.*` + `android.jar` + JVM codec tests.
#   6. Lean cross-decoding of real SQLite JSON outputs emitted by Linux and Web-Wasm (and optional Apple/Windows files).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$PKG_DIR/../.." && pwd)"

CACHE_DIR="${LAKEPORT_STORAGE_TEST_CACHE:-/home/ubuntu/.cache/lakeport/tasks/storage-p0-review}"
LOCK_DIR="/home/ubuntu/.cache/lakeport/locks"
if [ "${LAKEPORT_LOCK_DIR:-$LOCK_DIR}" != "$LOCK_DIR" ]; then
  echo "REFUSED: LAKEPORT_LOCK_DIR cannot change shared compile lock identity" >&2
  exit 75
fi
python3 -B "$SCRIPT_DIR/runner_safety.py" paths "$CACHE_DIR"
RESOURCE_BASELINE=""
if [ "${1:-all}" = "resources" ]; then
  python3 -B "$SCRIPT_DIR/runner_safety.py" resources "$CACHE_DIR"
  exit $?
fi
OLEAN_DIR="$CACHE_DIR/oleans"
TMP_DIR="$CACHE_DIR/tmp"
LOG_DIR="$CACHE_DIR/logs"
FIXTURE_DIR="$CACHE_DIR/fixtures"
mkdir -p "$OLEAN_DIR" "$TMP_DIR" "$LOG_DIR" "$FIXTURE_DIR" "$LOCK_DIR"

export TMPDIR="$TMP_DIR"

check_resources() {
  local observed
  local baseline_args=()
  if [ -n "$RESOURCE_BASELINE" ]; then baseline_args=(--baseline "$RESOURCE_BASELINE"); fi
  observed=$(python3 -B "$SCRIPT_DIR/runner_safety.py" resources "$CACHE_DIR" "${baseline_args[@]}") || {
    echo "$observed" >&2
    return 75
  }
  echo "RESOURCE_CHECK $observed"
  if [ -z "$RESOURCE_BASELINE" ]; then RESOURCE_BASELINE="$observed"; fi
}

with_compile_locks() (
  # Exact shared lock identities and order; a busy lock refuses without waiting.
  exec 8>"$LOCK_DIR/pure-compile.lock"
  flock -E 75 -n 8 || return 75
  exec 9>"$LOCK_DIR/lean-build.lock"
  flock -E 75 -n 9 || return 75
  check_resources
  "$@"
)

find_lean_bin() {
  if [ -n "${LAKEPORT_LEAN_BIN:-}" ] && [ -x "${LAKEPORT_LEAN_BIN}/lean" ]; then
    echo "$LAKEPORT_LEAN_BIN"
    return 0
  fi
  for cand in \
    "/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin" \
    "$(dirname "$(command -v lean 2>/dev/null || echo /nonexistent)")"; do
    if [ -x "$cand/lean" ]; then
      echo "$cand"
      return 0
    fi
  done
  return 1
}

run_lean_gate() {
  check_resources
  local lean_bin
  lean_bin="$(find_lean_bin)" || { echo "FAIL: lean binary not found" >&2; exit 1; }
  echo "==> [1/5] Lean compile (-DwarningAsError=true) + leanchecker + axiom audit"
  local lean_exe="$lean_bin/lean"
  local checker_exe="$lean_bin/leanchecker"
  local dep_path=""
  for d in \
    "$OLEAN_DIR" \
    "/home/ubuntu/.cache/lakeport/tasks/storage-p0-t3-830ef53b/olean" \
    "/home/ubuntu/.cache/lakeport/tasks/proof-audit/olean"; do
    if [ -d "$d" ]; then
      dep_path="${dep_path:+$dep_path:}$d"
    fi
  done

  mkdir -p "$OLEAN_DIR/LakeportStorage"
  # Ensure no empty shadow dirs mask LakeportJson/LakeportEffects in later LEAN_PATH entries
  rmdir "$OLEAN_DIR/LakeportEffects" "$OLEAN_DIR/LakeportJson" 2>/dev/null || true

  if [ ! -x "$checker_exe" ]; then
    echo "FAIL: leanchecker is required for the Lean gate" >&2
    return 1
  fi
  with_compile_locks bash -euo pipefail -c '
    export PATH="$(dirname "$2"):$PATH"
    export LEAN_PATH="$1"
    "$2" -j1 -DwarningAsError=true -o "$3/LakeportStorage/SecureKV.olean" "$4/src/LakeportStorage/SecureKV.lean"
    "$2" -j1 -DwarningAsError=true -o "$3/LakeportStorage/Sqlite.olean"   "$4/src/LakeportStorage/Sqlite.lean"
    "$2" -j1 -DwarningAsError=true -o "$3/LakeportStorage.olean"          "$4/src/LakeportStorage.lean"
    "$5" LakeportStorage.Sqlite
    "$5" LakeportStorage
    "$2" -j1 --run "$6" --emit-fixtures > "$7/lean-audit.log" 2>&1
  ' _ "$dep_path" "$lean_exe" "$OLEAN_DIR" "$PKG_DIR" "$checker_exe" \
      "$SCRIPT_DIR/lean_audit_and_fixtures.lean" "$LOG_DIR"

  # Verify zero forbidden axioms in lean-audit.log
  if grep -E "depends on axioms:.*(sorryAx|Lean\.ofReduceBool|Lean\.trustCompiler|native_decide)" "$LOG_DIR/lean-audit.log"; then
    echo "FAIL: forbidden axiom detected in Lean audit!" >&2
    exit 1
  fi
  local axiom_lines
  axiom_lines=$(grep -c "depends on axioms:" "$LOG_DIR/lean-audit.log" || true)
  if [ "$axiom_lines" -lt 40 ]; then
    echo "FAIL: expected >=40 audited theorems, saw $axiom_lines" >&2
    cat "$LOG_DIR/lean-audit.log" >&2
    exit 1
  fi
  grep "^FIXTURE_" "$LOG_DIR/lean-audit.log" > "$FIXTURE_DIR/lean-wire-fixtures.txt"
  echo "PASS: Lean compile + leanchecker + $axiom_lines theorems audited (standard 3 axioms only)"
}

run_linux_gate() {
  check_resources
  echo "==> [2/5] Linux C (storage_linux.c) + ASan/UBSan + real libsqlite3"
  local bin="$TMP_DIR/test_linux_storage"
  local glib_cflags glib_libs
  glib_cflags=$(pkg-config --cflags gio-2.0)
  glib_libs=$(pkg-config --libs gio-2.0)
  # shellcheck disable=SC2086
  gcc -std=c11 -O1 -g -Wall -Wextra -Werror \
    -fsanitize=address,undefined -fno-omit-frame-pointer \
    -DLAKEPORT_PLUGIN_NO_GTK=1 \
    -I"$REPO_ROOT/packages/lakeport-desktop/linux" \
    $glib_cflags \
    "$PKG_DIR/native/linux/storage_linux.c" \
    "$SCRIPT_DIR/test_linux_storage.c" \
    $glib_libs -ldl -lm -lpthread \
    -o "$bin"
  ASAN_OPTIONS="detect_leaks=0:abort_on_error=1" UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1" \
    "$bin" | tee "$FIXTURE_DIR/linux-real-sqlite.out"
  grep -q "^LINUX_REAL_SQLITE_TESTS_ALL_PASSED$" "$FIXTURE_DIR/linux-real-sqlite.out"
  rm -f "$bin"
  echo "PASS: Linux ASan/UBSan + real libsqlite3"
}

run_web_gate() {
  check_resources
  echo "==> [3/5] Web adapter (storage.mjs + sqlite-wasm-driver.mjs) Node.js tests"
  local wasm_mod="${LAKEPORT_SQLITE_WASM_MODULE:-}"
  if [ -z "$wasm_mod" ] && [ -f "$CACHE_DIR/wasm-sqlite/node_modules/@sqlite.org/sqlite-wasm/dist/node.mjs" ]; then
    wasm_mod="$CACHE_DIR/wasm-sqlite/node_modules/@sqlite.org/sqlite-wasm/dist/node.mjs"
  fi
  LAKEPORT_SQLITE_WASM_MODULE="$wasm_mod" \
  LAKEPORT_LEAN_FIXTURES_FILE="$FIXTURE_DIR/lean-wire-fixtures.txt" \
  LAKEPORT_WASM_OUTPUTS_FILE="$FIXTURE_DIR/web-wasm-real-sqlite.out" \
    node "$SCRIPT_DIR/test_web_storage.mjs" | tee "$LOG_DIR/test-web-storage.log"
  if [ -f "$REPO_ROOT/packages/lakeport-plugin-device-platform/test/web_ecosystem_parity_test.mjs" ]; then
    node "$REPO_ROOT/packages/lakeport-plugin-device-platform/test/web_ecosystem_parity_test.mjs" > "$LOG_DIR/web-parity.log"
  fi
  if [ -z "$wasm_mod" ]; then
    echo "PASS: Web adapter tests; UNRUN: official SQLite-Wasm engine (module unavailable)"
  else
    echo "PASS: Web adapter tests with configured SQLite-Wasm module (see wasmRealExecuted in log)"
  fi
}

run_android_gate() {
  check_resources
  echo "==> [4/5] Android StoragePlugin.java javac compile + JVM codec tests"
  local android_jar="${ANDROID_JAR:-/home/ubuntu/Android/Sdk/platforms/android-36/android.jar}"
  if [ ! -f "$android_jar" ]; then
    echo "SKIP: android.jar not found at $android_jar"
    return 0
  fi
  local classes_dir="$TMP_DIR/android-classes"
  rm -rf "$classes_dir"
  mkdir -p "$classes_dir"
  javac -Xlint:deprecation -cp "$android_jar" \
    -sourcepath "$REPO_ROOT/packages/lakeport-android/java" \
    -d "$classes_dir" \
    "$PKG_DIR/native/android/StoragePlugin.java" \
    "$SCRIPT_DIR/TestAndroidStorageCodec.java"
  java -cp "$classes_dir:$android_jar" dev.lakeport.plugins.storage.TestAndroidStorageCodec \
    | tee "$LOG_DIR/test-android-jvm.log"
  grep -q "^ANDROID_JVM_CODEC_TESTS_ALL_PASSED" "$LOG_DIR/test-android-jvm.log"
  rm -rf "$classes_dir"
  echo "PASS: Android javac compile + JVM codec tests (device SQLite runtime unrun on Linux)"
}

run_lean_decode_gate() {
  check_resources
  local lean_bin
  lean_bin="$(find_lean_bin)" || { echo "FAIL: lean binary not found" >&2; exit 1; }
  echo "==> [5/5] Lean decoding of actual SQLite JSON outputs across hosts"
  local dep_path="$OLEAN_DIR:/home/ubuntu/.cache/lakeport/tasks/storage-p0-t3-830ef53b/olean:/home/ubuntu/.cache/lakeport/tasks/proof-audit/olean"
  local decoded=0
  for f in "$FIXTURE_DIR/linux-real-sqlite.out" "$FIXTURE_DIR/web-wasm-real-sqlite.out" \
           "$FIXTURE_DIR/apple-real-sqlite.out" "$FIXTURE_DIR/windows-real-sqlite.out"; do
    if [ -s "$f" ]; then
      echo "  Decoding $f ..."
      decoded=$((decoded + 1))
      with_compile_locks env LEAN_PATH="$dep_path" "$lean_bin/lean" -j1 --run "$SCRIPT_DIR/lean_audit_and_fixtures.lean" --verify-outputs "$f" \
        | grep -v "depends on axioms:" | tee -a "$LOG_DIR/lean-cross-decode.log"
    fi
  done
  if [ "$decoded" -eq 0 ]; then
    echo "FAIL: no real SQLite output files available for Lean decoding" >&2
    return 1
  fi
  echo "PASS: Lean real-SQLite decode verification complete (output files=$decoded)"
}

case "${1:-all}" in
  lean) run_lean_gate ;;
  linux) run_linux_gate ;;
  web) run_web_gate ;;
  android) run_android_gate ;;
  decode) run_lean_decode_gate ;;
  all)
    rm -f "$LOG_DIR/lean-cross-decode.log"
    run_lean_gate
    run_linux_gate
    run_web_gate
    run_android_gate
    run_lean_decode_gate
    ;;
  *)
    echo "Usage: $0 [all|lean|linux|web|android|decode|resources]" >&2
    exit 2
    ;;
esac
