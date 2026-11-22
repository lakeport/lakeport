#!/usr/bin/env bash
# Real Linux SwiftPM/C/Pango/Lean resource tests. No Apple API execution.
set -euo pipefail
[[ $# == 5 ]] || { echo 'usage: SWIFT=/path/to/swift run_native_paint_assets.sh <v1.so> <v2.so> <incompatible.so> <plain.lpcss> <fonts>' >&2; exit 2; }
: "${SWIFT:?set SWIFT to the intended compiler driver}"
repo="$(cd "$(dirname "$0")/../../../.." && pwd)"
parent="${LAKEPORT_BRIDGE_TASK_ROOT:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks}"
[[ "$parent" != /dev/shm* ]] || { echo 'disk-backed task storage required' >&2; exit 2; }
mkdir -p "$parent"
available="$(df --output=avail -B1 "$parent" | tail -1 | tr -d ' ')"
(( available > 1024*1024*1024 )) || { echo 'insufficient disk space' >&2; exit 2; }
task="$(mktemp -d "$parent/native-paint-assets-XXXXXXXX")"
export TMPDIR="$task/tmp" XDG_CACHE_HOME="$task/cache" LAKEPORT_TASK_DIR="$task/cli"
mkdir -p "$TMPDIR" "$XDG_CACHE_HOME"
cli="${LAKEPORT_CLI:-$repo/packages/lakeport-cli/bin/lakeport}"
fixture="$repo/packages/lakeport-ios/Tests/Standalone/paint_assets_fixture.css"
cp "$fixture" "$task/painted.css"
python3 - "$cli" "$fixture" "$repo" "$task" <<'PY'
from pathlib import Path
import hashlib,json,sys
cli,fixture,repo,task=map(Path,sys.argv[1:]);paths=[cli,fixture,
 repo/'packages/lakeport-ios/Tests/Standalone/run_native_paint_assets.sh',
 repo/'packages/lakeport-ios/Tests/Standalone/run_native_package.sh']
(task/'before.json').write_text(json.dumps({str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in paths},indent=2)+'\n')
PY
"$cli" compile-lpcss "$task/painted.css" "$task/painted.lpcss" > "$task/css.log" 2>&1
if rg -q 'skipped|warning:' "$task/css.log"; then cat "$task/css.log" >&2; exit 1; fi
LAKEPORT_BRIDGE_TASK_ROOT="$task" LAKEPORT_PACKAGE_PRODUCTION_MAIN=NativePaintAssetsMain LAKEPORT_PACKAGE_DEVELOPMENT_MAIN=NativePaintAssetsMain \
 bash "$repo/packages/lakeport-ios/Tests/Standalone/run_native_package.sh" "$1" "$2" "$3" "$4" "$task/painted.lpcss" "$5" > "$task/package.log" 2>&1
python3 - "$task" <<'PY'
from pathlib import Path
import hashlib,json,sys
task=Path(sys.argv[1]);pins=json.loads((task/'before.json').read_text())
assert all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==h for p,h in pins.items())
children=list(task.glob('native-package-*/receipt.json'));assert len(children)==1,children
child=children[0];receipt=json.loads(child.read_text());assert receipt['liveDrift']==[]
(task/'receipt.json').write_text(json.dumps({'result':'PASS real CSS compiler + production/development SwiftPM resources and retained-state HMR/refusal',
 'driverInputs':pins,'driverDrift':[], 'lpcssSHA256':hashlib.sha256((task/'painted.lpcss').read_bytes()).hexdigest(),
 'packageReceipt':str(child),'packageReceiptSHA256':hashlib.sha256(child.read_bytes()).hexdigest(),
 'unrun':['CoreGraphics/CoreText/UIKit/AppKit API typecheck and execution','Apple pixels/OS input','Apple app packaging/Mach-O/signing/device']},indent=2)+'\n')
print((task/'css.log').read_text(),end='');print((task/'package.log').read_text(),end='');print('Paint receipt:',task/'receipt.json')
PY
