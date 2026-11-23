/* Negative fixture: benign owned wrong-identity DLL built with basename
 * libInit_shared.dll from another path to test already-loaded dependency identity
 * checks before checkpoint/LoadLibraryExW/effect cancellation. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

__declspec(dllexport) void lean_initialize_runtime_module(void) {
    SetEnvironmentVariableW(L"LPW_WRONG_INIT_SHARED_CALLED", L"1");
}

BOOL WINAPI DllMain(HINSTANCE hinst, DWORD reason, LPVOID reserved) {
    (void)hinst;
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        SetEnvironmentVariableW(L"LPW_WRONG_INIT_SHARED_LOADED", L"1");
    }
    return TRUE;
}
