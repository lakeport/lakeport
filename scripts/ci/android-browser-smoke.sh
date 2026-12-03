#!/usr/bin/env bash
set -euo pipefail

mkdir -p browser-evidence
adb shell pm path com.android.chrome
appium --address 127.0.0.1 --port 4723 \
  --allow-insecure uiautomator2:chromedriver_autodownload \
  > browser-evidence/appium.log 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT

for ((attempt=0; attempt<30; attempt++)); do
  if curl --fail --silent --max-time 2 http://127.0.0.1:4723/status >/dev/null; then
    python scripts/ci/browser-smoke.py --browser chrome --device-type android --evidence browser-evidence
    exit 0
  fi
  kill -0 "$server" 2>/dev/null || break
  sleep 1
done
cat browser-evidence/appium.log >&2
exit 1
