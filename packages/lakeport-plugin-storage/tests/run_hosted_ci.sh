#!/usr/bin/env bash
# Isolated GitHub-hosted component validation. Local/shared hosts use run_all.sh.
set -euo pipefail
if [ "$(printenv GITHUB_ACTIONS || true)" != true ]; then
  echo "REFUSED: run_hosted_ci.sh is workflow-only; use resource-guarded run_all.sh locally" >&2
  exit 2
fi
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(cd "$HERE/.." && pwd)
ROOT=$(cd "$PKG/../.." && pwd)
TASK="$RUNNER_TEMP/lakeport-storage-ci"
python3 - "$TASK" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]).resolve()
if p == pathlib.Path('/dev/shm') or pathlib.Path('/dev/shm') in p.parents:
    raise SystemExit('Refusing shared-memory CI artifacts')
if p.exists():
    raise SystemExit('Refusing existing CI artifact directory')
PY
mkdir -p "$TASK/tmp" "$TASK/olean" "$TASK/provider"
export TMPDIR="$TASK/tmp" PYTHONDONTWRITEBYTECODE=1
unset LAKEPORT_STORAGE_TEST_ONLY_CONTRACT LAKEPORT_STORAGE_TEST_REQUIRE_REAL LAKEPORT_SQLITE_WASM_MODULE LAKEPORT_LEAN_FIXTURES_FILE
cd "$ROOT"
lean --version | tee "$TASK/lean-version.txt"
lean --version | grep -Eq 'version 4\.35\.0([^0-9]|$)'
cc --version > "$TASK/cc-version.txt"
node --version > "$TASK/node-version.txt"
TC=$(lean --print-prefix)
export LEAN_PATH="$TASK/olean:$TC/lib/lean"
run_logged() {
  local log="$1"
  shift
  if "$@" > "$log" 2>&1; then
    return 0
  else
    local status=$?
    cat "$log" >&2
    return "$status"
  fi
}

# Compile this package and its repository dependency closure serially.
while read -r module source; do
  rel=$(printf '%s' "$module" | tr . /)
  mkdir -p "$(dirname "$TASK/olean/$rel.olean")"
  timeout 120 lean -j1 -DwarningAsError=true -o "$TASK/olean/$rel.olean" "$source"
done <<'MODULES'
LakeportEffects.Types packages/lakeport-effects/src/LakeportEffects/Types.lean
LakeportEffects.Plugin packages/lakeport-effects/src/LakeportEffects/Plugin.lean
LakeportJson.Types packages/lakeport-json/src/LakeportJson/Types.lean
LakeportJson.Swar packages/lakeport-json/src/LakeportJson/Swar.lean
LakeportJson.Serializer packages/lakeport-json/src/LakeportJson/Serializer.lean
LakeportJson.Parser packages/lakeport-json/src/LakeportJson/Parser.lean
LakeportJson.Codec packages/lakeport-json/src/LakeportJson/Codec.lean
LakeportJson.Monoid packages/lakeport-json/src/LakeportJson/Monoid.lean
LakeportJson.Tape packages/lakeport-json/src/LakeportJson/Tape.lean
LakeportJson.Stream packages/lakeport-json/src/LakeportJson/Stream.lean
LakeportJson.Laws packages/lakeport-json/src/LakeportJson/Laws.lean
LakeportJson packages/lakeport-json/src/LakeportJson.lean
LakeportStorage.SecureKV packages/lakeport-plugin-storage/src/LakeportStorage/SecureKV.lean
LakeportStorage.Sqlite packages/lakeport-plugin-storage/src/LakeportStorage/Sqlite.lean
LakeportStorage packages/lakeport-plugin-storage/src/LakeportStorage.lean
MODULES
timeout 120 "$TC/bin/leanchecker" LakeportStorage.Sqlite LakeportStorage
run_logged "$TASK/lean-audit.log" timeout 120 lean -j1 --run "$HERE/lean_audit_and_fixtures.lean" --emit-fixtures
python3 -B "$HERE/verify_axiom_log.py" "$TASK/lean-audit.log"
grep '^FIXTURE_' "$TASK/lean-audit.log" > "$TASK/lean-wire-fixtures.txt"

# Real Linux SQLite; leak checking is not claimed for GLib globals.
read -r -a GLIB_CFLAGS <<< "$(pkg-config --cflags gio-2.0)"
read -r -a GLIB_LIBS <<< "$(pkg-config --libs gio-2.0)"
timeout 120 cc -std=c11 -O1 -g -Wall -Wextra -Werror \
  -fsanitize=address,undefined -fno-omit-frame-pointer -DLAKEPORT_PLUGIN_NO_GTK=1 \
  -I"$ROOT/packages/lakeport-desktop/linux" \
  "$PKG/native/linux/storage_linux.c" "$HERE/test_linux_storage.c" \
  "${GLIB_CFLAGS[@]}" "${GLIB_LIBS[@]}" -ldl -lm -lpthread -o "$TASK/test-linux-storage"
ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
  timeout 120 "$TASK/test-linux-storage" | tee "$TASK/linux-real-sqlite.out"
grep -qx 'LINUX_REAL_SQLITE_TESTS_ALL_PASSED' "$TASK/linux-real-sqlite.out"

# Fetch the previously exercised official provider without running npm scripts.
npm pack --ignore-scripts --json --registry=https://registry.npmjs.org \
  --pack-destination "$TASK/provider" '@sqlite.org/sqlite-wasm@3.54.1-build1' > "$TASK/npm-pack.json"
python3 - "$TASK" <<'PY'
import base64, hashlib, json, pathlib, tarfile, sys
root = pathlib.Path(sys.argv[1])
items = json.loads((root/'npm-pack.json').read_text())
assert len(items) == 1 and items[0]['version'] == '3.54.1-build1'
name = items[0]['filename']
assert pathlib.Path(name).name == name
archive = root/'provider'/name
expected = 'foW427VBLJ3G87bsnvQTZCc9zYe0Fq1wH0pz1I6BlKLKXcArIAyTkHtq0iT2llmhcMQt9T/p6l5PpQQh+6O8uQ=='
actual = base64.b64encode(hashlib.sha512(archive.read_bytes()).digest()).decode()
assert actual == expected, 'Official SQLite-Wasm archive integrity mismatch'
with tarfile.open(archive) as tf:
    members = tf.getmembers()
    assert members
    for m in members:
        parts = pathlib.PurePosixPath(m.name).parts
        assert parts and parts[0] == 'package' and '..' not in parts
        assert m.isfile() or m.isdir(), 'Non-regular provider archive member'
    tf.extractall(root/'provider', filter='data')
(root/'provider-integrity.json').write_text(json.dumps({
    'package':'@sqlite.org/sqlite-wasm', 'version':'3.54.1-build1',
    'sha512_base64':actual, 'publisher_authentication':'npm registry/TLS trust; unsigned local receipt'
}, indent=2)+'\n')
PY
LAKEPORT_STORAGE_TEST_REQUIRE_REAL=1 \
LAKEPORT_SQLITE_WASM_MODULE="$TASK/provider/package/dist/node.mjs" \
LAKEPORT_LEAN_FIXTURES_FILE="$TASK/lean-wire-fixtures.txt" \
LAKEPORT_WASM_OUTPUTS_FILE="$TASK/web-real-sqlite.out" \
  timeout 120 node "$HERE/test_web_storage.mjs" > "$TASK/web-tests.json"
python3 - "$TASK/web-tests.json" <<'PY'
import json, sys
d=json.load(open(sys.argv[1]))
assert d['wasmRealExecuted'] is True and d['leanFixtureInputsProvided'] is True
assert d['skipped']==0 and d['passed']==d['total'] and d['passed']>=12
PY
for host in linux web; do
  run_logged "$TASK/$host-lean-decode.log" timeout 120 lean -j1 --run "$HERE/lean_audit_and_fixtures.lean" \
    --verify-outputs "$TASK/$host-real-sqlite.out"
  grep -q '^LEAN_HOST_DECODE_SUMMARY count=' "$TASK/$host-lean-decode.log"
done
run_logged "$TASK/official-driver-capability.log" node --test "$HERE/test_official_driver_capability.mjs"
node --test "$HERE/test_web_test_provider.mjs"
python3 -B -m unittest discover -s "$HERE" -p 'test_*.py' -v
python3 - "$TASK" "$TC" <<'RECEIPT'
import hashlib, json, pathlib, subprocess, sys
task, tc = map(pathlib.Path, sys.argv[1:])
def sha(p):
    h=hashlib.sha256()
    with p.open('rb') as f:
        for c in iter(lambda:f.read(1<<20), b''): h.update(c)
    return h.hexdigest()
prefixes=['packages/lakeport-plugin-storage', 'packages/lakeport-effects/src',
          'packages/lakeport-json/src', '.github/workflows/ci.yml']
names=subprocess.check_output(['git','ls-files','-z','--',*prefixes]).decode().split('\0')
files={n:sha(pathlib.Path(n)) for n in sorted(set(names)-{''})}
outputs={str(p.relative_to(task)):sha(p) for p in sorted(task.rglob('*'))
         if p.is_file() and 'provider' not in p.relative_to(task).parts}
receipt={
 'schema':'lakeport.storage-hosted-component/1',
 'source_head':subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
 'source_files_sha256':files, 'outputs_sha256':outputs,
 'lean_executable_sha256':sha(tc/'bin/lean'),
 'leanchecker_executable_sha256':sha(tc/'bin/leanchecker'),
 'web_results':json.loads((task/'web-tests.json').read_text()),
 'scope':'Lean kernel/axiom plus real Linux SQLite and SQLite-Wasm in Node; no browser OPFS/worker, Android-device, Apple or Windows rerun',
 'trust_boundary':'Unsigned hosted build/test receipt; compilers, runtime, native glue and CI platform trusted'
}
(task/'receipt.json').write_text(json.dumps(receipt,indent=2)+'\n')
RECEIPT
git diff --exit-code
echo STORAGE_HOSTED_COMPONENT_CHECKS_PASSED
