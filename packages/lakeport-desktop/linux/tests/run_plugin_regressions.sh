#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../../.."
TASK=${LAKEPORT_LINUX_PLUGIN_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/linux-final-regressions/plugin}
mkdir -p "$TASK/tmp"
export TMPDIR="$TASK/tmp"
df -h "$TASK"
L=packages/lakeport-desktop/linux
flags=(-std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function -I"$L" -Ipackages/lakeport-web/host)
if [[ ${LAKEPORT_LINUX_SANITIZE:-0} == 1 ]]; then flags+=(-O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer); fi
read -ra gtk <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
src=("$L/lp_native_pure.c" "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" "packages/lakeport-host/native/native_text.c" "packages/lakeport-host/native/native_style_engine.c" "$L/lp2_wire_native.c")
gcc "${flags[@]}" "$L/tests/plugin_instances_test.c" "${src[@]}" "${gtk[@]}" -lm -pthread -o "$TASK/instances"
"$TASK/instances"
gcc "${flags[@]}" -DLAKEPORT_TRANSPORT_TEST "$L/tests/registered_transport_test.c" "${src[@]}" packages/lakeport-plugin-transport/native/linux/{transport_http,transport_pull}.c "${gtk[@]}" -lm -pthread -ldl -o "$TASK/transport"
python3 packages/lakeport-plugin-transport/tests/linux-http.test.py "$TASK/transport" Linux-host-registry http-pull.v1 http-pull-owned.v2

python3 packages/lakeport-plugin-transport/tests/linux-pull-observed.py "$TASK/transport"
python3 packages/lakeport-plugin-transport/tests/desktop-pull-policy.py "$TASK/transport" Linux-host-registry

python3 packages/lakeport-plugin-transport/tests/linux-host-isolation.py "$TASK/transport"

python3 packages/lakeport-plugin-transport/tests/linux-host-fail-closed.py "$TASK/transport"
