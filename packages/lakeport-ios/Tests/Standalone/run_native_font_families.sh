#!/usr/bin/env bash
# Portable executed decoding/selection checks; Apple branch parsing is syntax
# only and must never be presented as Core Text API validation.
set -euo pipefail
: "${SWIFTC:?set SWIFTC to the intended compiler}"
repo="$(cd "$(dirname "$0")/../../../.." && pwd)"
parent="${LAKEPORT_BRIDGE_TASK_ROOT:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks}"
[[ "$parent" != /dev/shm* ]] || { echo 'disk-backed task storage required' >&2; exit 2; }
mkdir -p "$parent"
available="$(df --output=avail -B1 "$parent" | tail -1 | tr -d ' ')"
(( available > 256*1024*1024 )) || { echo 'insufficient disk space' >&2; exit 2; }
task="$(mktemp -d "$parent/native-font-families-XXXXXXXX")"
export TMPDIR="$task/tmp"
mkdir -p "$TMPDIR" "$task/module-cache"
python3 - "$repo" "$task" <<'PY'
from pathlib import Path
import hashlib,json,sys
repo,task=map(Path,sys.argv[1:]); pins={}
for name in ['NativeFontFamilies','NativeCoreTextBackend','NativeCoreTextFonts']:
 p=repo/'packages/lakeport-ios/Sources/LakeportIOS/Session'/f'{name}.swift'
 data=p.read_bytes();pins[str(p.relative_to(repo))]=hashlib.sha256(data).hexdigest();(task/p.name).write_bytes(data)
 if name.startswith('NativeCoreText'):
  lines=data.decode().splitlines();assert lines[0].startswith('#if ') and lines[-1]=='#endif'
  (task/f'parse-{name}.swift').write_text('\n'.join(lines[1:-1])+'\n')
p=repo/'packages/lakeport-ios/Tests/Standalone/NativeFontFamiliesMain.swift'
data=p.read_bytes();pins[str(p.relative_to(repo))]=hashlib.sha256(data).hexdigest();(task/p.name).write_bytes(data)
(task/'source-sha256.json').write_text(json.dumps(pins,indent=2)+'\n')
PY
"$SWIFTC" --version > "$task/compiler.txt"
"$SWIFTC" -swift-version 6 -strict-concurrency=complete -warnings-as-errors -parse-as-library \
 -module-cache-path "$task/module-cache" "$task/NativeFontFamilies.swift" "$task/NativeFontFamiliesMain.swift" -o "$task/test"
"$task/test" | tee "$task/run.log"
"$SWIFTC" -frontend -parse "$task/parse-NativeCoreTextBackend.swift" "$task/parse-NativeCoreTextFonts.swift" > "$task/syntax.log" 2>&1
python3 - "$repo" "$task" <<'PY'
from pathlib import Path
import hashlib,json,sys
repo,task=map(Path,sys.argv[1:]);pins=json.loads((task/'source-sha256.json').read_text())
drift=[p for p,h in pins.items() if hashlib.sha256((repo/p).read_bytes()).hexdigest()!=h]
assert not drift,drift
(task/'receipt.json').write_text(json.dumps({'result':'PASS portable 23 decoding + 14 weight cases',
 'sourceSHA256':pins,'liveDrift':drift,'coreTextSyntax':'PASS parser only; conditional guard stripped in captured syntax copies',
 'unrun':['Apple API typecheck','Core Text font/glyph execution','paragraph/pixel parity','UIKit/AppKit adoption','Mach-O/signing/device']},indent=2)+'\n')
print('Evidence:',task)
PY
