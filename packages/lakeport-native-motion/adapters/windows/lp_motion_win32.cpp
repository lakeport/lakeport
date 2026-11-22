/*
 * Lakeport Native Motion — Windows Win32 / DirectComposition Frame Clock & Native Chrome Adapter
 *
 * Bridges `lp_gesture_spring.h` to Win32:
 *   - 60/120Hz VSync tick via DWM (`DwmGetCompositionTimingInfo` / `DwmFlush`)
 *   - Native Win32 `HMENU` menu bar builder (`CreateMenu` / `AppendMenuW` / `SetMenu`)
 *   - Dark titlebar (`DWMWA_USE_IMMERSIVE_DARK_MODE`)
 *   - Reduced motion query (`SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION)`)
 */
#include "lp_gesture_spring.h"

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <dwmapi.h>
#include <string>
#include <vector>

struct LpWin32MenuItemSpec {
    UINT        command_id;
    std::wstring label;
    bool        enabled;
    bool        is_separator;
};

struct LpWin32MenuSpec {
    std::wstring title;
    std::vector<LpWin32MenuItemSpec> items;
};

extern "C" bool lp_win32_query_reduced_motion(void) {
    BOOL client_anim = TRUE;
    if (SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &client_anim, 0)) {
        return !client_anim;
    }
    return false;
}

extern "C" void lp_win32_set_dark_titlebar(HWND hwnd, bool dark) {
    if (!hwnd) return;
    BOOL value = dark ? TRUE : FALSE;
    const DWORD kImmersiveDarkMode = 20;
    DwmSetWindowAttribute(hwnd, kImmersiveDarkMode, &value, sizeof(value));
}

HMENU lp_win32_build_menu_bar(HWND hwnd, const std::vector<LpWin32MenuSpec> &menus) {
    HMENU bar = CreateMenu();
    if (!bar) return nullptr;
    for (const auto &m : menus) {
        HMENU sub = CreatePopupMenu();
        if (!sub) continue;
        for (const auto &it : m.items) {
            if (it.is_separator) {
                AppendMenuW(sub, MF_SEPARATOR, 0, nullptr);
            } else {
                UINT flags = MF_STRING | (it.enabled ? MF_ENABLED : MF_GRAYED);
                AppendMenuW(sub, flags, it.command_id, it.label.c_str());
            }
        }
        AppendMenuW(bar, MF_POPUP, reinterpret_cast<UINT_PTR>(sub), m.title.c_str());
    }
    if (hwnd) {
        SetMenu(hwnd, bar);
        DrawMenuBar(hwnd);
    }
    return bar;
}
#endif /* _WIN32 */
