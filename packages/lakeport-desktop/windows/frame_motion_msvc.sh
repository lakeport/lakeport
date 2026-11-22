#!/usr/bin/env bash
set -eu
cd "${1:?remote source directory}"
export PATH="/c/BuildTools/VC/Tools/MSVC/14.44.35207/bin/Hostx64/x64:$PATH"
export INCLUDE='C:/BuildTools/VC/Tools/MSVC/14.44.35207/include;C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0/ucrt;C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0/um;C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0/shared'
mkdir -p obj tmp
TASK_TEMP=$(cygpath -m "$PWD/tmp");export TMP="$TASK_TEMP" TEMP="$TASK_TEMP" TMPDIR="$TASK_TEMP"
printf '#include <string.h>\n#define strcasecmp _stricmp\n#define strncasecmp _strnicmp\n' > obj/strings.h
EXTRA=();if [[ "${2:-}" == asan ]];then EXTRA=(-fsanitize=address -Zi -MD);fi
F=(-nologo -c "${EXTRA[@]}" -D_CRT_SECURE_NO_WARNINGS -D_CRT_NONSTDC_NO_DEPRECATE -Dssize_t=ptrdiff_t -Iobj -Ipackages/lakeport-desktop/linux -Ipackages/lakeport-desktop/windows -Ipackages/lakeport-web/host -Ipackages/lakeport-host)
for f in packages/lakeport-desktop/linux/{layout_native,lpcss_native,lp_native_pure,lp2_wire_native}.c packages/lakeport-host/native/{native_style_engine,native_text,json_mini}.c; do
 cl.exe "${F[@]}" -std:c11 -experimental:c11atomics "$f" -Fo"obj/$(basename "$f" .c).obj"
done
for f in text_dwrite render_d2d svg_d2d lakeport_windows_host;do cl.exe "${F[@]}" -std:c++17 -EHsc packages/lakeport-desktop/windows/$f.cpp -Foobj/$f.obj;done
export LIB='C:/BuildTools/VC/Tools/MSVC/14.44.35207/lib/x64;C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/ucrt/x64;C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/um/x64'
cl.exe "${F[@]}" -std:c11 packages/lakeport-desktop/windows/effects_win.c -Foobj/effects_win.obj
cl.exe "${F[@]}" -std:c11 packages/lakeport-desktop/windows/runtime_fixture.c -Foobj/runtime_fixture.obj
cl.exe "${F[@]}" -std:c11 packages/lakeport-desktop/windows/frame_motion_fixture.c -Foobj/motion_fixture.obj
cl.exe "${F[@]}" -std:c++20 -EHsc packages/lakeport-desktop/windows/frame_motion_paint_test.cpp -Foobj/paint_test.obj
cl.exe -nologo "${EXTRA[@]}" obj/{paint_test,effects_win,runtime_fixture,motion_fixture,text_dwrite,svg_d2d,native_text,native_style_engine,layout_native,lpcss_native,lp_native_pure,lp2_wire_native,json_mini}.obj d2d1.lib dwrite.lib windowscodecs.lib ole32.lib user32.lib winhttp.lib shlwapi.lib bcrypt.lib -Feframe_motion_paint_test.exe
./frame_motion_paint_test.exe style.lpcss
