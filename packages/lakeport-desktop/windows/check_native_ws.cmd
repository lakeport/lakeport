@echo off
call C:\BuildTools\VC\Auxiliary\Build\vcvars64.bat >nul
cd /d %TEMP%\lakeport-ws-check
cl /nologo /I ..\linux /TC /W4 /WX /c effects_win.c lp_native_pure.c lp2_wire_native.c
if errorlevel 1 exit /b 1
cl /nologo /D_CRT_SECURE_NO_WARNINGS /TP /W4 /WX /c lakeport_windows_host.cpp
if errorlevel 1 exit /b 1
cl /nologo /W4 /WX /Tc native_ws_test.c effects_win.obj lp_native_pure.obj lp2_wire_native.obj /Fe:native_ws_test.exe /link winhttp.lib user32.lib
if errorlevel 1 exit /b 1
node native_ws_loopback.js
