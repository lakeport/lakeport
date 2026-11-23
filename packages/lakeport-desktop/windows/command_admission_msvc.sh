#!/usr/bin/env bash
set -eu
cd "${1:?remote source directory}"
export PATH="/c/BuildTools/VC/Tools/MSVC/14.44.35207/bin/Hostx64/x64:$PATH"
export INCLUDE='C:/BuildTools/VC/Tools/MSVC/14.44.35207/include;C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0/ucrt;C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0/um;C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0/shared'
mkdir -p obj tmp
TASK_TEMP=$(cygpath -m "$PWD/tmp");export TMP="$TASK_TEMP" TEMP="$TASK_TEMP" TMPDIR="$TASK_TEMP"
printf '#include <string.h>\n#define strcasecmp _stricmp\n#define strncasecmp _strnicmp\n' > obj/strings.h
EXTRA=();if [[ "${2:-}" == asan ]];then EXTRA=(-fsanitize=address -Zi -MD);fi
F=(-nologo -W4 -c "${EXTRA[@]}" -D_CRT_SECURE_NO_WARNINGS -D_CRT_NONSTDC_NO_DEPRECATE -Dssize_t=ptrdiff_t -Iobj -Ipackages/lakeport-desktop/linux -Ipackages/lakeport-desktop/windows -Ipackages/lakeport-web/host -Ipackages/lakeport-host)
for f in packages/lakeport-desktop/linux/{layout_native,lpcss_native,lp_native_pure,lp2_wire_native}.c packages/lakeport-host/native/{native_style_engine,native_text,json_mini}.c; do
 cl.exe "${F[@]}" -std:c11 -experimental:c11atomics "$f" -Fo"obj/$(basename "$f" .c).obj"
done
for f in text_dwrite render_d2d svg_d2d lakeport_windows_host;do cl.exe "${F[@]}" -std:c++17 -EHsc packages/lakeport-desktop/windows/$f.cpp -Foobj/$f.obj;done
cl.exe "${F[@]}" -std:c11 packages/lakeport-desktop/windows/owning_frame_dwrite_test.c -Foobj/test.obj
export LIB='C:/BuildTools/VC/Tools/MSVC/14.44.35207/lib/x64;C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/ucrt/x64;C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/um/x64'
cl.exe -nologo "${EXTRA[@]}" obj/{test,text_dwrite,native_text,native_style_engine,layout_native,lpcss_native,lp_native_pure,lp2_wire_native,json_mini}.obj dwrite.lib ole32.lib user32.lib -Feowning_frame_dwrite_test.exe
./owning_frame_dwrite_test.exe style.lpcss

cl.exe "${F[@]}" -std:c11 -O2 -Gy packages/lakeport-desktop/windows/effects_win.c -Foobj/effects_win.obj
cl.exe "${F[@]}" -std:c11 packages/lakeport-desktop/windows/runtime_fixture.c -Foobj/runtime_fixture.obj
cl.exe "${F[@]}" -std:c++17 -EHsc -O2 -Gy packages/lakeport-desktop/windows/owning_host_frame_test.cpp -Foobj/host_test.obj
cl.exe -nologo "${EXTRA[@]}" obj/{host_test,runtime_fixture,effects_win,text_dwrite,native_text,native_style_engine,layout_native,lpcss_native,lp_native_pure,lp2_wire_native,json_mini}.obj dwrite.lib ole32.lib user32.lib gdi32.lib winhttp.lib -Feowning_host_frame_test.exe -link -OPT:REF
./owning_host_frame_test.exe style.lpcss

cl.exe "${F[@]}" -std:c++17 -EHsc -O2 -Gy packages/lakeport-desktop/windows/released_command_transaction_test.cpp -Foobj/command_test.obj
cl.exe -nologo "${EXTRA[@]}" obj/{command_test,effects_win,text_dwrite,native_text,native_style_engine,layout_native,lpcss_native,lp_native_pure,lp2_wire_native,json_mini}.obj dwrite.lib ole32.lib user32.lib gdi32.lib winhttp.lib -Fereleased_command_transaction_test.exe -link -OPT:REF
./released_command_transaction_test.exe

cl.exe "${F[@]}" -std:c11 -O2 -Gy packages/lakeport-desktop/windows/plugin_instances_test.c -Foobj/plugin_test.obj
cl.exe -nologo "${EXTRA[@]}" obj/{plugin_test,lp2_wire_native,lp_native_pure,lpcss_native}.obj user32.lib ole32.lib winhttp.lib shell32.lib gdi32.lib -Feplugin_instances_test.exe -link -OPT:REF
./plugin_instances_test.exe
