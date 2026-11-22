set -euo pipefail
cd /c/Users/russell/.cache/lakeport/tasks/windows-fail-closed
CC=/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows/bin/clang.exe
export PATH="/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows/bin:$PATH"
KI='C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0'
F=(--target=x86_64-pc-windows-msvc -O1 -D_CRT_SECURE_NO_WARNINGS -Dssize_t=ptrdiff_t -isystem C:/BuildTools/VC/Tools/MSVC/14.44.35207/include -isystem "$KI/ucrt" -isystem "$KI/um" -isystem "$KI/shared" -I packages/lakeport-desktop/linux -I packages/lakeport-desktop/windows -I packages/lakeport-web/host)
"$CC" "${F[@]}" -DLP_TEST_TRANSPORT -ffunction-sections -fdata-sections -c packages/lakeport-desktop/windows/plugin_instances_test.c -o obj/transport_test.o
LIBS=(-Xlinker /libpath:C:/BuildTools/VC/Tools/MSVC/14.44.35207/lib/x64 -Xlinker '/libpath:C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/ucrt/x64' -Xlinker '/libpath:C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/um/x64')
"$CC" --target=x86_64-pc-windows-msvc -nostdlib --ld-path=C:/Users/russell/.cache/lakeport/tasks/windows-fail-closed/lld-link.exe obj/transport_test.o obj/transport.o obj/lp2_wire_native.o obj/lp_native_pure.o obj/lpcss_native.o "${LIBS[@]}" -Xlinker /opt:ref -lwinhttp -luser32 -lole32 -lshell32 -lgdi32 -llibcmt -llibvcruntime -llibucrt -llibcpmt -loldnames -lkernel32 -lruntimeobject -lcrypt32 -ladvapi32 -o transport_registry.exe
./transport_registry.exe
for source in lp2_wire_native lp_native_pure lpcss_native;do
 "$CC" "${F[@]}" -fno-sanitize-link-runtime -fsanitize=address -c "packages/lakeport-desktop/linux/$source.c" -o "obj/$source-asan.o"
done
"$CC" "${F[@]}" -fno-sanitize-link-runtime -fsanitize=address -std=c++17 -c packages/lakeport-plugin-transport/native/windows/transport_http.cpp -o obj/transport-asan.o
"$CC" "${F[@]}" -fno-sanitize-link-runtime -fsanitize=address -DLP_TEST_TRANSPORT -c packages/lakeport-desktop/windows/plugin_instances_test.c -o obj/asan-msvc.o
"$CC" --target=x86_64-pc-windows-msvc -nostdlib --ld-path=C:/Users/russell/.cache/lakeport/tasks/windows-fail-closed/lld-link.exe obj/asan-msvc.o obj/transport-asan.o obj/lp2_wire_native-asan.o obj/lp_native_pure-asan.o obj/lpcss_native-asan.o "${LIBS[@]}" -Xlinker /opt:ref -lwinhttp -luser32 -lole32 -lshell32 -lgdi32 -llibcmt -llibvcruntime -llibucrt -loldnames -lkernel32 -llibcpmt -lruntimeobject -lcrypt32 -ladvapi32 -lclang_rt.asan_dynamic-x86_64 -lclang_rt.asan_dynamic_runtime_thunk-x86_64 -o asan_msvc.exe
PATH="/c/BuildTools/VC/Tools/MSVC/14.44.35207/bin/Hostx64/x64:$PATH" ./asan_msvc.exe
"$CC" "${F[@]}" -c packages/lakeport-desktop/windows/wave2_effects_test.c -o obj/wave2-client.o
"$CC" "${F[@]}" -std=c++17 -I packages/lakeport-plugin-transport/native/windows -c packages/lakeport-plugin-transport/tests/windows-http-probe.cpp -o obj/probe-client.o

sha256sum obj/*.o *.exe
