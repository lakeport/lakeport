#!/usr/bin/env bash
# Execute the actual SwiftPM framework objects with real Linux Lean modules.
# This validates package selection/linkage; it does not execute Apple APIs.
set -euo pipefail
ulimit -c 0
[[ $# == 6 ]] || { echo 'usage: SWIFT=/path/to/swift run_native_package.sh <v1.so> <v2.so> <incompatible.so> <white.lpcss> <blue.lpcss> <fonts>' >&2; exit 2; }
: "${SWIFT:?set SWIFT to the intended Swift compiler driver}"
SWIFTC="$(dirname "$SWIFT")/swiftc"
repo="$(cd "$(dirname "$0")/../../../.." && pwd)"
parent="${LAKEPORT_BRIDGE_TASK_ROOT:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks}"
[[ "$parent" != /dev/shm* ]] || { echo 'disk-backed task storage required' >&2; exit 2; }
mkdir -p "$parent"
available="$(df --output=avail -B1 "$parent" | tail -1 | tr -d ' ')"
(( available > 1024*1024*1024 )) || { echo 'insufficient disk space' >&2; exit 2; }
task="$(mktemp -d "$parent/native-package-XXXXXXXX")"
export TMPDIR="$task/tmp"
export XDG_CACHE_HOME="$task/cache"
export CLANG_MODULE_CACHE_PATH="$task/clang-module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$task/manifest-module-cache"
mkdir -p "$TMPDIR" "$task/inputs/fonts" "$task/fixture-module" "$task/obj" "$XDG_CACHE_HOME"
echo "Evidence: $task (Linux framework execution; Apple APIs unrun)"
python3 - "$repo" "$task" "$@" <<'PY'
from pathlib import Path
import hashlib,json,shutil,sys,os
repo,task=map(Path,sys.argv[1:3]);inputs=list(map(Path,sys.argv[3:]));pins={}
roots=['packages/lakeport-ios/Sources','packages/lakeport-ios/Tests/Standalone',
 'packages/lakeport-host/native','packages/lakeport-desktop/linux','packages/lakeport-web/host']
paths=[repo/'packages/lakeport-ios/Package.swift']
for root in roots:
 paths += [p for p in (repo/root).rglob('*') if p.is_file() and p.suffix in ('.c','.h','.inc','.map','.modulemap','.swift','.exports')]
for p in paths:
 data=p.read_bytes();rel=p.relative_to(repo);pins[str(rel)]=hashlib.sha256(data).hexdigest()
 target=task/'source'/rel;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(data)
for p,name in zip(inputs[:5],['v1.so','v2.so','incompatible.so','white.lpcss','blue.lpcss']):
 data=p.read_bytes();target=task/'inputs'/name;target.write_bytes(data);target.chmod(0o444);pins['input:'+str(p.resolve())]=hashlib.sha256(data).hexdigest()
shutil.copytree(inputs[5],task/'inputs/fonts',dirs_exist_ok=True)
for p in inputs[5].rglob('*'):
 if p.is_file():pins['input:'+str(p.resolve())]=hashlib.sha256(p.read_bytes()).hexdigest()
for rel,digest in pins.items():
 if not rel.startswith('input:'):assert hashlib.sha256((repo/rel).read_bytes()).hexdigest()==digest,rel
(task/'source-sha256.json').write_text(json.dumps(pins,indent=2)+'\n')
headers=[task/'source/packages/lakeport-ios/Tests/Standalone'/p for p in ['native_session_fixture.h','native_text_provider_fixture.h']]
(task/'fixture-module/module.modulemap').write_text('module NativeFixture {\n'+''.join('header '+json.dumps(str(p))+'\n' for p in headers)+'export *\n}\n')
for name in [os.environ.get('LAKEPORT_PACKAGE_PRODUCTION_MAIN','NativeTextProviderMain'),os.environ.get('LAKEPORT_PACKAGE_DEVELOPMENT_MAIN','NativeRuntimeSessionMain')]:
 assert name.isidentifier(),name
 p=task/'source/packages/lakeport-ios/Tests/Standalone'/f'{name}.swift'
 (task/f'{name}.swift').write_text('import LakeportIOS\nimport NativeFixture\n'+p.read_text())
PY
source="$task/source"
package="$source/packages/lakeport-ios"
read -r -a cflags <<< "$(pkg-config --cflags pangocairo pangoft2 fontconfig)"
read -r -a libs <<< "$(pkg-config --libs pangocairo pangoft2 fontconfig)"
objects=()
for path in "$package/Tests/Standalone/native_session_fixture.c" "$package/Tests/Standalone/native_text_provider_fixture.c" "$source/packages/lakeport-desktop/linux/text_pango_native.c"; do
 object="$task/obj/$(basename "$path").o"
 "${CC:-cc}" -std=c11 -D_POSIX_C_SOURCE=200809L -fPIC -O1 -g -Wall -Wextra -Werror "${cflags[@]}" -c "$path" -o "$object"
 objects+=("$object")
done
"$SWIFT" --version > "$task/compiler.txt"
link=(); for flag in "${libs[@]}"; do link+=(-Xlinker "$flag"); done
for mode in production development; do
 if [[ "$mode" == development ]]; then export LP_APPLE_NATIVE_DEV=1; main="${LAKEPORT_PACKAGE_DEVELOPMENT_MAIN:-NativeRuntimeSessionMain}"; else unset LP_APPLE_NATIVE_DEV; main="${LAKEPORT_PACKAGE_PRODUCTION_MAIN:-NativeTextProviderMain}"; fi
 # The runner supplies a real compiled module at link, not a manifest-injected archive.
 unset LP_APPLE_APPLICATION_ARCHIVE
 packageFlags=(--package-path "$package" --scratch-path "$task/$mode" --cache-path "$task/swiftpm-cache"
               --config-path "$task/swiftpm-config" --security-path "$task/swiftpm-security" --manifest-cache local)
 "$SWIFT" build "${packageFlags[@]}" --target LakeportIOS -j 2 > "$task/$mode-build.log" 2>&1
 bin="$("$SWIFT" build "${packageFlags[@]}" --show-bin-path)"
 "$SWIFTC" -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  -module-cache-path "$task/$mode/module-cache" -I "$bin/Modules" -I "$package/Sources/CLakeportLP2/include" -I "$task/fixture-module" \
  "$task/$main.swift" "$bin/LakeportIOS.build/"*.o "$bin/CLakeportLP2.build/"*.o "$bin/CLakeportLP2.build/shared/"*.o \
  "${objects[@]}" "$task/inputs/v1.so" "${link[@]}" -Xlinker -ldl -Xlinker -lpthread -Xlinker -lm -o "$task/$mode-test"
 "$task/$mode-test" "$task/inputs/v2.so" "$task/inputs/incompatible.so" "$task/inputs/white.lpcss" "$task/inputs/blue.lpcss" "$task/inputs/fonts" | tee "$task/$mode-run.log"
 nm "$bin/CLakeportLP2.build/native_instance.c.o" > "$task/$mode-symbols.txt"
 if [[ "$mode" == production ]]; then
  if rg -q 'lp_dev_module_load|dlopen|lean_mini|LpstIosDemoRoot|lp2i_' "$task/$mode-symbols.txt"; then echo 'retired adapter/dev loader in production bridge' >&2; exit 1; fi
 fi
done
python3 - "$repo" "$task" <<'PY'
from pathlib import Path
import hashlib,json,sys
repo,task=map(Path,sys.argv[1:]);pins=json.loads((task/'source-sha256.json').read_text())
drift=[p for p,h in pins.items() if not p.startswith('input:') and hashlib.sha256((repo/p).read_bytes()).hexdigest()!=h]
assert not drift,drift
(task/'receipt.json').write_text(json.dumps({'result':'PASS actual production/development SwiftPM framework objects + C/Pango/real Lean modules',
 'sourceManifestSHA256':hashlib.sha256((task/'source-sha256.json').read_bytes()).hexdigest(),'liveDrift':drift,
 'unrun':['Apple API typecheck','Core Text','UIKit/AppKit','Apple packager','Mach-O isolation/signing/device']},indent=2)+'\n')
print('Captured-source package execution complete; live drift:',len(drift))
PY
