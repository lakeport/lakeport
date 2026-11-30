#!/usr/bin/env bash
# On-device Android uiautomator regression check for data-testid -> resource-id mapping.
#
# Installs the given probe APK onto an online Android device/emulator after uninstalling
# any existing installation (preventing silent INSTALL_FAILED_UPDATE_INCOMPATIBLE masking
# from mismatched debug/canary signing keys), launches the activity, captures
# `uiautomator dump`, and asserts:
#   - resource-id == <pkg>:id/<testid> for mobile-home-title, mobile-capability-1..3, mobile-tab-bar
#   - content-desc != <testid> on every node (TalkBack must never speak test IDs)
#   - content-desc == "" on unlabelled containers (mobile-home-title, mobile-capability-1..3)
#   - content-desc == "Main tabs" on the footer (mobile-tab-bar)
#
# Usage:
#   verify-testid-uiautomator.sh <apk-path> [serial] [pkg] [out-xml]
set -euo pipefail

APK="${1:?usage: verify-testid-uiautomator.sh <apk-path> [serial] [pkg] [out-xml]}"
SERIAL="${2:-emulator-5554}"
PKG="${3:-dev.lakeport.probe}"
OUT_XML="${4:-}"

if [ ! -f "$APK" ]; then
  echo "FAIL: APK not found: $APK" >&2
  exit 2
fi

ADB="${ADB:-$(command -v adb || true)}"
if [ -z "$ADB" ] && [ -x "${ANDROID_HOME:-$HOME/Android/Sdk}/platform-tools/adb" ]; then
  ADB="${ANDROID_HOME:-$HOME/Android/Sdk}/platform-tools/adb"
fi
if [ -z "$ADB" ]; then
  echo "FAIL: adb not found" >&2
  exit 2
fi

if ! "$ADB" -s "$SERIAL" get-state >/dev/null 2>&1; then
  echo "FAIL: Android device $SERIAL is not online" >&2
  exit 2
fi

# Always uninstall any prior build first so signing-key changes never trigger
# INSTALL_FAILED_UPDATE_INCOMPATIBLE and leave a stale APK running.
"$ADB" -s "$SERIAL" uninstall "$PKG" >/dev/null 2>&1 || true

echo "[verify-testid] Installing $APK onto $SERIAL..."
"$ADB" -s "$SERIAL" install "$APK"

# Verify the installed package actually exists and launch the Lakeport activity.
"$ADB" -s "$SERIAL" shell am force-stop "$PKG" >/dev/null 2>&1 || true
"$ADB" -s "$SERIAL" shell am start -W -n "$PKG/dev.lakeport.runtime.ui.LakeportActivity"

TMP_XML=""
if [ -z "$OUT_XML" ]; then
  TMP_XML="$(mktemp "${TMPDIR:-/tmp}/lakeport-testid-dump.XXXXXX.xml")"
  OUT_XML="$TMP_XML"
  trap 'rm -f "$TMP_XML"' EXIT
fi

REMOTE_XML="/sdcard/lakeport_testid_verify.xml"
dumped=0
for attempt in 1 2 3 4 5; do
  sleep 2
  "$ADB" -s "$SERIAL" shell rm -f "$REMOTE_XML" >/dev/null 2>&1 || true
  if "$ADB" -s "$SERIAL" shell uiautomator dump "$REMOTE_XML" >/dev/null 2>&1; then
    if "$ADB" -s "$SERIAL" exec-out cat "$REMOTE_XML" > "$OUT_XML" 2>/dev/null && grep -q "package=\"$PKG\"" "$OUT_XML"; then
      dumped=1
      break
    fi
  fi
done
"$ADB" -s "$SERIAL" shell rm -f "$REMOTE_XML" >/dev/null 2>&1 || true

if [ "$dumped" -ne 1 ]; then
  echo "FAIL: could not capture uiautomator dump for $PKG on $SERIAL" >&2
  exit 1
fi

python3 - "$OUT_XML" "$PKG" <<'PY'
import sys
import xml.etree.ElementTree as ET

xml_path, pkg = sys.argv[1], sys.argv[2]
root = ET.parse(xml_path).getroot()
nodes = [el for el in root.iter("node") if el.attrib.get("package") == pkg]

if not nodes:
    print(f"FAIL: no uiautomator nodes found for package={pkg}", file=sys.stderr)
    sys.exit(1)

expected_unlabelled = [
    "mobile-home-title",
    "mobile-capability-1",
    "mobile-capability-2",
    "mobile-capability-3",
]
expected_all = expected_unlabelled + ["mobile-tab-bar"]
errors = []

for tid in expected_all:
    rid = f"{pkg}:id/{tid}"
    rid_matches = [n for n in nodes if n.attrib.get("resource-id") == rid]
    cd_leaks = [n for n in nodes if n.attrib.get("content-desc") == tid]
    if len(rid_matches) != 1:
        errors.append(f"{tid}: expected exactly 1 node with resource-id='{rid}', found {len(rid_matches)}")
    if cd_leaks:
        errors.append(f"{tid}: leaked into content-desc on {len(cd_leaks)} node(s)")
    if len(rid_matches) == 1:
        cd = rid_matches[0].attrib.get("content-desc", "")
        if tid == "mobile-tab-bar":
            if cd != "Main tabs":
                errors.append(f"{tid}: expected footer content-desc='Main tabs', got '{cd}'")
        else:
            if cd != "":
                errors.append(f"{tid}: expected unlabelled container content-desc='', got '{cd}'")

for n in nodes:
    rid = n.attrib.get("resource-id", "")
    cd = n.attrib.get("content-desc", "")
    if rid.startswith(f"{pkg}:id/") or cd in expected_all or cd == "Main tabs":
        print(
            f"  node class={n.attrib.get('class')} resource-id='{rid}' "
            f"content-desc='{cd}' bounds={n.attrib.get('bounds')}"
        )

if errors:
    print("FAIL [android-device] data-testid uiautomator assertions failed:", file=sys.stderr)
    for err in errors:
        print(f"  - {err}", file=sys.stderr)
    sys.exit(1)

print(
    f"PASS [android-device] verified {len(expected_all)} test IDs as resource-id "
    f"with zero content-desc leaks and footer content-desc='Main tabs'"
)
PY
