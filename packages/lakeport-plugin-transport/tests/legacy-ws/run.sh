#!/usr/bin/env bash
# Real TCP tests, no Lean compile/device interaction. Storage is disk-backed only.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
HERE="$ROOT/packages/lakeport-plugin-transport/tests/legacy-ws"
export LAKEPORT_WS_TEST_DIR="${LAKEPORT_WS_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/transport-websocket-integrity}"
case "$LAKEPORT_WS_TEST_DIR/" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Task directory must be under ~/.cache/lakeport/tasks' >&2; exit 2;; esac
export TMPDIR="$LAKEPORT_WS_TEST_DIR/tmp" PYTHONDONTWRITEBYTECODE=1
export LAKEPORT_WS_ANDROID_JAR="${LAKEPORT_WS_ANDROID_JAR:-/home/ubuntu/Android/Sdk/platforms/android-35/android.jar}"
mkdir -p "$TMPDIR" "$LAKEPORT_WS_TEST_DIR/classes"
df -h "$LAKEPORT_WS_TEST_DIR"
cc -std=c11 -O2 -Wall -Wextra -Werror -I "$ROOT/packages/lakeport-desktop/linux" "$HERE/ws-probe.c" "$ROOT/packages/lakeport-desktop/linux/lp2_wire_native.c" \
  $(pkg-config --cflags --libs gtk4) -pthread -o "$LAKEPORT_WS_TEST_DIR/linux-probe"
cc -std=c11 -O2 -Wall -Wextra -Werror -I "$ROOT/packages/lakeport-desktop/linux" "$HERE/send-probe.c" "$ROOT/packages/lakeport-desktop/linux/lp2_wire_native.c" \
  $(pkg-config --cflags --libs gtk4) -pthread -o "$LAKEPORT_WS_TEST_DIR/linux-send-probe"
python3 -B - "$ROOT" "$HERE" <<'PY'
from pathlib import Path
import os,subprocess,sys
root=Path(sys.argv[1]);test=Path(sys.argv[2]);task=Path(os.environ['LAKEPORT_WS_TEST_DIR'])
sources=list((root/'packages/lakeport-android/java').rglob('*.java'))+[test/'SocketIntegrityProbe.java',test/'SocketSendProbe.java',root/'packages/lakeport-android/test/dev/lakeport/runtime/NativeWebSocketTest.java']
subprocess.run(['javac','-Xlint:all,-serial,-options','-Werror','--release','11','-cp',os.environ['LAKEPORT_WS_ANDROID_JAR'],'-d',str(task/'classes')]+list(map(str,sources)),check=True)
PY
for platform in linux java; do
  python3 -B "$HERE/corpus.py" "$platform"
  python3 -B "$HERE/lifecycle-tls.py" "$platform"
  python3 -B "$HERE/send.py" "$platform"
  python3 -B "$HERE/send-pressure.py" "$platform"
done
java -cp "$LAKEPORT_WS_TEST_DIR/classes:$LAKEPORT_WS_ANDROID_JAR" dev.lakeport.runtime.NativeWebSocketTest
