#!/usr/bin/env bash
# Real host Swift/C/Pango/Lean receipt. Does not contact or verify Apple hosts.
set -euo pipefail
ulimit -c 0
if [[ $# != 6 ]]; then
  echo 'usage: SWIFTC=/path/to/swiftc run_native_runtime_session.sh <v1.so> <v2.so> <incompatible.so> <white.lpcss> <blue.lpcss> <font-dir>' >&2
  exit 2
fi
: "${SWIFTC:?set SWIFTC explicitly to the local compiler}"
repo="$(cd "$(dirname "$0")/../../../.." && pwd)"
parent="${LAKEPORT_BRIDGE_TASK_ROOT:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks}"
[[ "$parent" != /dev/shm* ]] || { echo 'disk-backed task storage required' >&2; exit 2; }
mkdir -p "$parent"
available="$(df --output=avail -B1 "$parent" | tail -1 | tr -d ' ')"
(( available > 1024*1024*1024 )) || { echo 'insufficient disk space' >&2; exit 2; }
task="$(mktemp -d "$parent/swift-native-session-XXXXXXXX")"
export TMPDIR="$task/tmp"
mkdir -p "$TMPDIR" "$task/obj" "$task/module" "$task/inputs/fonts"
echo "Evidence: $task (Apple UI/loader/signing unrun)"
python3 - "$repo" "$task" "$@" <<'PY'
from pathlib import Path
import hashlib,json,shutil,sys
repo,task=map(Path,sys.argv[1:3]); inputs=list(map(Path,sys.argv[3:]))
hashes={}
roots=['packages/lakeport-ios/Sources/CLakeportLP2','packages/lakeport-ios/Sources/LakeportIOS/Session',
       'packages/lakeport-ios/Tests/Standalone','packages/lakeport-host/native',
       'packages/lakeport-desktop/linux','packages/lakeport-web/host']
for root in roots:
 for source in (repo/root).rglob('*'):
  if source.is_file() and source.suffix in ('.c','.h','.inc','.map','.exports','.swift'):
   rel=source.relative_to(repo); data=source.read_bytes(); hashes[str(rel)]=hashlib.sha256(data).hexdigest()
   target=task/'source'/rel;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(data)
for source,name in zip(inputs[:5],['v1.so','v2.so','incompatible.so','white.lpcss','blue.lpcss']):
 data=source.read_bytes();target=task/'inputs'/name;target.write_bytes(data);target.chmod(0o444)
 hashes['input:'+str(source.resolve())]=hashlib.sha256(data).hexdigest()
shutil.copytree(inputs[5],task/'inputs/fonts',dirs_exist_ok=True)
for source in inputs[5].rglob('*'):
 if source.is_file():hashes['input:'+str(source.resolve())]=hashlib.sha256(source.read_bytes()).hexdigest()
for rel,digest in hashes.items():
 if not rel.startswith('input:'):assert hashlib.sha256((repo/rel).read_bytes()).hexdigest()==digest,rel+' changed during snapshot'
(task/'source-sha256.json').write_text(json.dumps(hashes,indent=2)+'\n')
headers=['packages/lakeport-ios/Sources/CLakeportLP2/include/lp2_native_instance.h',
         'packages/lakeport-ios/Sources/CLakeportLP2/include/lp2_native_model.h',
         'packages/lakeport-ios/Tests/Standalone/native_session_fixture.h',
         'packages/lakeport-ios/Tests/Standalone/native_text_provider_fixture.h']
(task/'module/module.modulemap').write_text('module CLakeportLP2 {\n'+''.join('  header '+json.dumps(str(task/'source'/p))+'\n' for p in headers)+'  export *\n}\n')
PY
cd "$task/source"
N=packages/lakeport-host/native
L=packages/lakeport-desktop/linux
A=packages/lakeport-ios
sources=("$A/Sources/CLakeportLP2/native_instance.c" "$A/Sources/CLakeportLP2/native_model.c"
 "$A/Tests/Standalone/native_session_fixture.c" "$A/Tests/Standalone/native_text_provider_fixture.c" "$N/dev/module_loader.c"
 "$N/web_host.c" "$N/web_projection.c" "$N/native_style_engine.c" "$N/native_text.c"
 "$L/lp2_wire_native.c" "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/text_pango_native.c")
read -r -a pkg_cflags <<< "$(pkg-config --cflags pangocairo pangoft2 fontconfig)"
read -r -a pkg_libs <<< "$(pkg-config --libs pangocairo pangoft2 fontconfig)"
objects=()
for source in "${sources[@]}"; do
 object="$task/obj/$(basename "$source").o"
 "${CC:-cc}" -std=c11 -D_POSIX_C_SOURCE=200809L -DLP_APPLE_NATIVE_DEV=1 -fPIC -O1 -g -Wall -Wextra -Werror \
   "${pkg_cflags[@]}" -c "$source" -o "$object"
 objects+=("$object")
done
swift=()
for name in NativeRuntimeClient NativeElementEvent NativeFrame NativeRuntimeSession NativeTextProvider; do
 swift+=("$A/Sources/LakeportIOS/Session/$name.swift")
done
"$SWIFTC" --version > "$task/compiler.txt"
link=();for flag in "${pkg_libs[@]}"; do link+=(-Xlinker "$flag");done
"$SWIFTC" -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
 -module-cache-path "$task/module/cache" -I "$task/module" "${swift[@]}" \
 "$A/Tests/Standalone/${LAKEPORT_SESSION_TEST_MAIN:-NativeRuntimeSessionMain.swift}" "${objects[@]}" "$task/inputs/v1.so" \
 "${link[@]}" -Xlinker -ldl -Xlinker -lpthread -Xlinker -lm -o "$task/test"
"$task/test" "$task/inputs/v2.so" "$task/inputs/incompatible.so" "$task/inputs/white.lpcss" \
 "$task/inputs/blue.lpcss" "$task/inputs/fonts" | tee "$task/run.log"
python3 - "$repo" "$task" <<'PY'
import hashlib,json,sys
from pathlib import Path
repo,task=map(Path,sys.argv[1:]);hashes=json.loads((task/'source-sha256.json').read_text())
changed=[rel for rel,h in hashes.items() if not rel.startswith('input:') and hashlib.sha256((repo/rel).read_bytes()).hexdigest()!=h]
(task/'live-drift.json').write_text(json.dumps(changed,indent=2)+'\n')
print('Captured-source execution complete; live source drift:',len(changed))
PY
