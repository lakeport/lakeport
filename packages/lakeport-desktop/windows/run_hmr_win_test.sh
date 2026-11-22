#!/usr/bin/env bash
set -euo pipefail
WORK="$HOME/lakeport-hmr-verify"
rm -rf "$WORK" && mkdir -p "$WORK/obj" "$WORK/tmp" "$WORK/dlls" "$WORK/staging"
tar xzf "$HOME/win-hmr.tar.gz" -C "$WORK"
cd "$WORK"

export PATH="/c/BuildTools/VC/Tools/MSVC/14.44.35207/bin/Hostx64/x64:$PATH"
export INCLUDE='C:/BuildTools/VC/Tools/MSVC/14.44.35207/include;C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0/ucrt;C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0/um;C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0/shared'
export LIB='C:/BuildTools/VC/Tools/MSVC/14.44.35207/lib/x64;C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/ucrt/x64;C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/um/x64'
TASK_TEMP=$(cygpath -m "$PWD/tmp")
export TMP="$TASK_TEMP" TEMP="$TASK_TEMP" TMPDIR="$TASK_TEMP"

printf '#include <string.h>\n#define strcasecmp _stricmp\n#define strncasecmp _strnicmp\n' > obj/strings.h

F=(-nologo -D_CRT_SECURE_NO_WARNINGS -D_CRT_NONSTDC_NO_DEPRECATE -Dssize_t=ptrdiff_t \
   -Iobj -Ipackages/lakeport-desktop/linux -Ipackages/lakeport-desktop/linux/tests \
   -Ipackages/lakeport-desktop/windows -Ipackages/lakeport-web/host -Ipackages/lakeport-host)

# 1. Compile lakeport_windows_host.cpp in BOTH production and LP_NATIVE_DEV modes!
cl.exe "${F[@]}" -c -std:c++17 -EHsc packages/lakeport-desktop/windows/lakeport_windows_host.cpp -Foobj/host_prod.obj
echo "PASS windows lakeport_windows_host.cpp production compile"
cl.exe "${F[@]}" -c -DLP_NATIVE_DEV=1 -std:c++17 -EHsc packages/lakeport-desktop/windows/lakeport_windows_host.cpp -Foobj/host_dev.obj
echo "PASS windows lakeport_windows_host.cpp LP_NATIVE_DEV=1 HMR compile"

# 2. Compile shared module_loader.c + lp2_wire_native.c
cl.exe "${F[@]}" -c -std:c11 -experimental:c11atomics packages/lakeport-host/native/dev/module_loader.c -Foobj/module_loader.obj
cl.exe "${F[@]}" -c -std:c11 -experimental:c11atomics packages/lakeport-desktop/linux/lp2_wire_native.c -Foobj/lp2_wire_native.obj

# 3. Compile 3 real Windows PE .dll generations (gen0, gen1, bad)
cl.exe "${F[@]}" -std:c11 -experimental:c11atomics -LD -DHMR_GEN_ID=0 -DHMR_EMIT_CMD=0 \
  packages/lakeport-desktop/linux/tests/hmr_mock_module.c obj/lp2_wire_native.obj -Fe"dlls/hmr_gen0.dll"
cl.exe "${F[@]}" -std:c11 -experimental:c11atomics -LD -DHMR_GEN_ID=1 -DHMR_EMIT_CMD=0 \
  packages/lakeport-desktop/linux/tests/hmr_mock_module.c obj/lp2_wire_native.obj -Fe"dlls/hmr_gen1.dll"
cl.exe "${F[@]}" -std:c11 -experimental:c11atomics -LD -DHMR_GEN_ID=1 -DHMR_GEN_FAIL=1 \
  packages/lakeport-desktop/linux/tests/hmr_mock_module.c obj/lp2_wire_native.obj -Fe"dlls/hmr_bad.dll"

# 4. Compile and run 120-reload Windows PE .dll FreeLibrary reclamation soak test!
cl.exe "${F[@]}" -std:c++17 -EHsc packages/lakeport-desktop/windows/hmr_reclamation_win_test.cpp \
  obj/module_loader.obj obj/lp2_wire_native.obj psapi.lib -Fe"hmr_reclamation_win_test.exe"

WIN_WORK=$(cygpath -w "$PWD")
./hmr_reclamation_win_test.exe "$WIN_WORK\\dlls\\hmr_gen0.dll" "$WIN_WORK\\dlls\\hmr_gen1.dll" "$WIN_WORK\\dlls\\hmr_bad.dll" "$WIN_WORK\\staging"
