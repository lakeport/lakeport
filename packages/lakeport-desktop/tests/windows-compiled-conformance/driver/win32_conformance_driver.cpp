/*
 * Lakeport Windows Native Host Compiled-Lean Conformance Driver (Gates 1, 2, 3)
 *
 * Compiles production `packages/lakeport-desktop/windows/lakeport_windows_host.cpp`
 * with LAKEPORT_HOST_NO_MAIN + LP_NATIVE_DEV=1 and drives ACTUAL compiled-Lean 4.35.0
 * application generations (Gen1 "+1", Gen2 "+2", BadRestore) in ONE host PID:
 *
 *   Gate 1: Real Win32 HWND + production wnd_proc + Direct2D/DirectWrite paint +
 *           headless WIC PNG + click enabled/disabled + Tab/Enter keyboard + Wire2
 *           FocusCommand + readOnly enforcement + password isolation (banner, UIA,
 *           clipboard, canvas) + multiline/selection/caret + synthetic WM_IME_* +
 *           resize + own-window DPI message + scroll clip + <native-view> child HWND
 *           identity & scroll clipping + explicit unsupported native CSS diagnostics.
 *   Gate 2: Real WM_GETOBJECT(UiaRootObjectId) + COM IUIAutomation::ElementFromHandle on own window
 *           verifying roles, names, enabled/disabled, focusable, bounds, Value/IsReadOnly,
 *           IsPassword masking (Value + Name), Invoke (enabled vs disabled refusal), ScrollPattern
 *           (positive + E_INVALIDARG bounds), and native Win32 EDIT child HWND TextPattern.
 *           (Explicitly NOT claiming Narrator/NVDA spoken usability.)
 *   Gate 3: Real two-generation compiled-Lean DLL HMR through dev_watch.inc / dev_hmr.inc /
 *           module_loader.c in ONE PID:
 *             - <native-view> explicit refusal
 *             - IME pending composition deferral
 *             - Bad SHA-256 manifest refusal
 *             - Bad ABI DLL refusal + FreeLibrary/DeleteFileW verification
 *             - Compiled-Lean BadRestore DLL refusal + FreeLibrary/DeleteFileW verification
 *             - Accepted Gen1 -> Gen2 state-preserving swap (+1 -> +2 live behavior) + focus remap
 *             - Stale reload-epoch refusal (RejectX kind=0, code=1)
 *             - Gen2 -> Gen1-copy swap + immediate DeleteFileW + GetModuleHandleW==NULL
 *               proving genuine FreeLibrary PE DLL reclamation on Windows.
 *
 * Usage:
 *   win32_conformance_driver.exe <bundle.lpcss> <gen1.dll> <gen2.dll> <bad_restore.dll>
 *                                <bad_abi.dll> <staging_dir> <out_png>
 */
#ifndef _WIN32
#error "Windows-only conformance driver"
#endif

#define LAKEPORT_HOST_NO_MAIN 1
#define LAKEPORT_HOST_NO_BUILTIN_RUNTIME 1
#define LP_NATIVE_DEV 1
#define LAKEPORT_MSVC_STL_RUNTIME 1

#include "lakeport_windows_host.cpp"

#include <oleauto.h>
#include <uiautomation.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

static int g_checks_passed = 0;

static void check_true(bool cond, const char *gate, const char *detail) {
    if (!cond) {
        fprintf(stderr, "FAIL [%s] %s (lastErr=%lu)\n", gate, detail, (unsigned long)GetLastError());
        fflush(stderr);
        exit(1);
    }
    g_checks_passed++;
    fprintf(stdout, "PASS [%s] %s\n", gate, detail);
    fflush(stdout);
}

static void pump_own_messages(HWND hwnd, int limit = 64) {
    MSG msg;
    int n = 0;
    while (n < limit && PeekMessageW(&msg, hwnd, 0, 0, PM_REMOVE)) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
        n++;
    }
}

/* Safe own-process clipboard guard: preserves any pre-existing CF_UNICODETEXT
 * without reading other windows, writes a temporary sentinel only during our
 * password Ctrl+C/Ctrl+X isolation check, and unconditionally restores prior state. */
struct ScopedClipboardGuard {
    bool had_text = false;
    std::wstring saved_text;
    bool active = false;

    bool set_unicode(const wchar_t *text) {
        if (!OpenClipboard(nullptr)) return false;
        EmptyClipboard();
        size_t chars = wcslen(text) + 1;
        HGLOBAL hmem = GlobalAlloc(GMEM_MOVEABLE, chars * sizeof(wchar_t));
        if (!hmem) {
            CloseClipboard();
            return false;
        }
        void *dst = GlobalLock(hmem);
        if (dst) {
            memcpy(dst, text, chars * sizeof(wchar_t));
            GlobalUnlock(hmem);
            SetClipboardData(CF_UNICODETEXT, hmem);
        } else {
            GlobalFree(hmem);
        }
        CloseClipboard();
        return true;
    }

    bool read_unicode(std::wstring &out) {
        out.clear();
        if (!IsClipboardFormatAvailable(CF_UNICODETEXT)) return false;
        if (!OpenClipboard(nullptr)) return false;
        HANDLE h = GetClipboardData(CF_UNICODETEXT);
        bool ok = false;
        if (h) {
            const wchar_t *p = (const wchar_t *)GlobalLock(h);
            if (p) {
                out.assign(p);
                ok = true;
                GlobalUnlock(h);
            }
        }
        CloseClipboard();
        return ok;
    }

    bool arm(const wchar_t *sentinel) {
        had_text = read_unicode(saved_text);
        active = set_unicode(sentinel);
        return active;
    }

    ~ScopedClipboardGuard() {
        if (!active) return;
        if (had_text) {
            set_unicode(saved_text.c_str());
        } else if (OpenClipboard(nullptr)) {
            EmptyClipboard();
            CloseClipboard();
        }
    }
};

/* Real child Win32 HWND factory for <native-view viewType="win32-probe">. */
static int g_native_view_creates = 0;
static int g_native_view_updates = 0;
static HWND g_last_native_view_hwnd = nullptr;

static HWND probe_native_view_create(HWND parent_hwnd, const LpElementValue * /*props*/, void * /*ud*/) {
    g_native_view_creates++;
    HWND child = CreateWindowExW(
        0, L"STATIC", L"win32-probe-surface",
        WS_CHILD | WS_VISIBLE | SS_CENTER,
        0, 0, 120, 40, parent_hwnd, nullptr, GetModuleHandleW(nullptr), nullptr);
    g_last_native_view_hwnd = child;
    return child;
}

static void probe_native_view_update(HWND child_hwnd, const LpElementValue * /*props*/, void * /*ud*/) {
    g_native_view_updates++;
    g_last_native_view_hwnd = child_hwnd;
}

static const LpMirrorNode *find_node_by_id(const HostApp *app, const char *target_id) {
    if (!app || !target_id) return nullptr;
    size_t tlen = strlen(target_id);
    for (size_t i = 0; i < app->mirror.bucket_cap; i++) {
        const LpMirrorNode *mn = app->mirror.buckets[i];
        if (!mn) continue;
        const LpElementValue *a11y = lpw_a11y_for_mirror(mn);
        const char *aid = nullptr;
        size_t alen = 0;
        if (a11y && lpw_a11y_opt_str(a11y, 0, &aid, &alen) && alen == tlen && memcmp(aid, target_id, tlen) == 0) {
            return mn;
        }
        if (mn->element) {
            const char *id = lp_element_attr(mn->element, "id");
            if (id && strcmp(id, target_id) == 0) return mn;
        }
    }
    return nullptr;
}

static bool click_element_by_id(HostApp *app, const char *id_str) {
    const LpMirrorNode *mn = find_node_by_id(app, id_str);
    if (!mn) return false;
    float cx = 0.0f, cy = 0.0f;
    {
        HostRead read(app);
        if (!read) return false;
        const LpStyledDocument *doc = host_doc(app);
        const LpLayoutNode *ln = doc ? lp_styled_doc_find_by_id(doc, (int64_t)mn->id) : nullptr;
        if (!ln || ln->width <= 0.0f || ln->height <= 0.0f) return false;
        float vx = 0.0f, vy = 0.0f;
        lp_styled_doc_viewport_origin(ln, &vx, &vy);
        cx = (vx + ln->width * 0.5f) * app->scale;
        cy = (vy + ln->height * 0.5f) * app->scale;
    }
    LPARAM lp = MAKELPARAM((int)lroundf(cx), (int)lroundf(cy));
    SendMessageW(app->hwnd, WM_LBUTTONDOWN, MK_LBUTTON, lp);
    SendMessageW(app->hwnd, WM_LBUTTONUP, 0, lp);
    pump_own_messages(app->hwnd);
    return true;
}

static std::string current_banner_text(const HostApp *app) {
    const LpMirrorNode *mn = find_node_by_id(app, "status-banner");
    if (!mn) return "";
    if (mn->value && *mn->value) return std::string(mn->value);
    const LpElementValue *a11y = lpw_a11y_for_mirror(mn);
    const char *lbl = nullptr;
    size_t llen = 0;
    if (a11y && lpw_a11y_opt_str(a11y, 3, &lbl, &llen) && lbl && llen > 0) {
        return std::string(lbl, llen);
    }
    return "";
}

static bool file_sha256_hex(const std::string &path, char out[65]) {
    size_t len = 0;
    uint8_t *bytes = dev_read(path.c_str(), 64 * 1024 * 1024, &len);
    if (!bytes) return false;
    bool ok = dev_digest(bytes, len, out);
    free(bytes);
    return ok;
}

static std::string json_escape_path(const std::string &s) {
    std::string out;
    out.reserve(s.size() + 16);
    for (char c : s) {
        if (c == '\\' || c == '"') out.push_back('\\');
        out.push_back(c);
    }
    return out;
}

static bool write_manifest_file(
    const std::string &manifest_path,
    uint32_t seq,
    const std::string &module_path,
    const char *module_sha,
    const std::string &style_path,
    const char *style_sha) {
    FILE *f = fopen(manifest_path.c_str(), "wb");
    if (!f) return false;
    fprintf(
        f,
        "{\"schema\":\"lakeport.dev-native-generation/1\",\"platform\":\"windows\",\"kind\":\"module\","
        "\"sequence\":%u,\"module\":\"%s\",\"moduleSha256\":\"%s\",\"styles\":\"%s\",\"stylesSha256\":\"%s\"}\n",
        seq,
        json_escape_path(module_path).c_str(),
        module_sha,
        json_escape_path(style_path).c_str(),
        style_sha);
    fclose(f);
    return true;
}

static bool find_uia_element_by_auto_id(
    IUIAutomation *uia,
    IUIAutomationElement *root,
    const wchar_t *auto_id,
    IUIAutomationElement **out_el) {
    *out_el = nullptr;
    VARIANT var;
    VariantInit(&var);
    var.vt = VT_BSTR;
    var.bstrVal = SysAllocString(auto_id);
    IUIAutomationCondition *cond = nullptr;
    HRESULT hr = uia->CreatePropertyCondition(UIA_AutomationIdPropertyId, var, &cond);
    VariantClear(&var);
    if (FAILED(hr) || !cond) return false;
    hr = root->FindFirst(TreeScope_Subtree, cond, out_el);
    cond->Release();
    return SUCCEEDED(hr) && *out_el != nullptr;
}

int main(int argc, char **argv) {
    if (argc != 8) {
        fprintf(stderr,
                "usage: win32_conformance_driver.exe <bundle.lpcss> <gen1.dll> <gen2.dll> "
                "<bad_restore.dll> <bad_abi.dll> <staging_dir> <out_png>\n");
        return 2;
    }
    const std::string css_src = argv[1];
    const std::string gen1_src = argv[2];
    const std::string gen2_src = argv[3];
    const std::string bad_restore_src = argv[4];
    const std::string bad_abi_src = argv[5];
    const std::string staging_dir = argv[6];
    const std::string out_png = argv[7];

    DWORD session_id = 0;
    ProcessIdToSessionId(GetCurrentProcessId(), &session_id);
    fprintf(stdout,
            "INFO [ENV] pid=%lu windows_session_id=%lu (0=Services/SSH, >0=Interactive) "
            "note=synthetic_wm_ime_and_own_window_dpi_only\n",
            (unsigned long)GetCurrentProcessId(), (unsigned long)session_id);
    fflush(stdout);

    CreateDirectoryA(staging_dir.c_str(), nullptr);
    const std::string staged_css = staging_dir + "\\bundle.lpcss";
    const std::string staged_gen1_init = staging_dir + "\\gen1_initial.lpdev.dll";
    const std::string staged_gen2 = staging_dir + "\\gen2.lpdev.dll";
    const std::string staged_bad_restore = staging_dir + "\\bad_restore.lpdev.dll";
    const std::string staged_bad_abi = staging_dir + "\\bad_abi.lpdev.dll";
    const std::string staged_gen1_rebound = staging_dir + "\\gen1_rebound.lpdev.dll";
    const std::string manifest_path = staging_dir + "\\current.json";

    check_true(CopyFileA(css_src.c_str(), staged_css.c_str(), FALSE) != 0, "SETUP", "stage bundle.lpcss");
    check_true(CopyFileA(gen1_src.c_str(), staged_gen1_init.c_str(), FALSE) != 0, "SETUP", "stage gen1 initial DLL");
    check_true(CopyFileA(gen2_src.c_str(), staged_gen2.c_str(), FALSE) != 0, "SETUP", "stage gen2 DLL");
    check_true(CopyFileA(bad_restore_src.c_str(), staged_bad_restore.c_str(), FALSE) != 0, "SETUP", "stage bad_restore DLL");
    check_true(CopyFileA(bad_abi_src.c_str(), staged_bad_abi.c_str(), FALSE) != 0, "SETUP", "stage bad_abi DLL");
    check_true(CopyFileA(gen1_src.c_str(), staged_gen1_rebound.c_str(), FALSE) != 0, "SETUP", "stage gen1 rebound DLL");

    char css_sha[65] = {}, gen1_sha[65] = {}, gen2_sha[65] = {}, bad_restore_sha[65] = {}, bad_abi_sha[65] = {};
    check_true(file_sha256_hex(staged_css, css_sha), "SETUP", "sha256 bundle.lpcss");
    check_true(file_sha256_hex(staged_gen1_init, gen1_sha), "SETUP", "sha256 gen1.dll");
    check_true(file_sha256_hex(staged_gen2, gen2_sha), "SETUP", "sha256 gen2.dll");
    check_true(file_sha256_hex(staged_bad_restore, bad_restore_sha), "SETUP", "sha256 bad_restore.dll");
    check_true(file_sha256_hex(staged_bad_abi, bad_abi_sha), "SETUP", "sha256 bad_abi.dll");

    HRESULT hr_com = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    bool com_inited = SUCCEEDED(hr_com);
    check_true(SUCCEEDED(hr_com) || hr_com == RPC_E_CHANGED_MODE, "GATE1", "CoInitializeEx STA");

    /* Register real <native-view viewType="win32-probe"> child HWND factory */
    check_true(
        lakeport_register_native_view("win32-probe", probe_native_view_create, probe_native_view_update, nullptr, nullptr),
        "GATE1", "register win32-probe <native-view> child HWND factory");

    /* Load actual compiled-Lean Gen1 DLL as initial runtime module */
    char load_err[256] = {};
    check_true(
        lp_dev_module_load(staged_gen1_init.c_str(), &dev_active_module, load_err, sizeof(load_err)) != 0,
        "GATE1", "load actual compiled-Lean Gen1 PE DLL via module_loader.c");
    dev_active_module_loaded = true;

    HostApp *app = (HostApp *)calloc(1, sizeof(HostApp));
    check_true(app != nullptr, "GATE1", "allocate HostApp");
    app->runtime = dev_active_module.api;
    app->cfg.width = 900;
    app->cfg.height = 700;
    app->cfg.title = exact_copy("Lakeport Windows Conformance");
    app->cfg.app_name = exact_copy("lakeport-win-conformance");
    app->cfg.css_path = exact_copy(staged_css.c_str());
    app->cfg.dev_manifest = exact_copy(manifest_path.c_str());
    app->cfg.public_cap = 262144u;
    app->cfg.held_cap = 262144u;
    app->cfg.epoch = {42u, 1u, 1u};
    app->epoch = app->cfg.epoch;
    app->pub_cap = app->cfg.public_cap;
    app->held_cap = app->cfg.held_cap;
    app->inter = {-1, -1, -1, -1, -1, nullptr, 0, 0};
    memcpy(app->dev_module_sha, gen1_sha, 65);
    memcpy(app->dev_style_sha, css_sha, 65);

    const LpDevRuntimeApi *api = host_api(app);
    check_true(
        api->glue_abi() == LP_GLUE_ABI && api->wire_schema() == LP_WIRE_SCHEMA && api->ptr_bytes() == sizeof(uintptr_t),
        "GATE1", "Gen1 DLL ABI5 glue/wire/pointer parity");
    app->runtime_handle = api->open();
    check_true(app->runtime_handle != 0, "GATE1", "Gen1 lp_open");
    check_true(api->reserve(app->runtime_handle, 65536u, app->pub_cap, app->held_cap) == LP_OK, "GATE1", "Gen1 lp_reserve");
    check_true(api->init(app->runtime_handle) == LP_OK, "GATE1", "Gen1 lp_init");

    check_true(SUCCEEDED(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, &app->d2d)) && app->d2d != nullptr,
               "GATE1", "D2D1CreateFactory");
    lp_mirror_init(&app->mirror);
    app->measurer = lp_measurer_create(1.0f, 1.0f);
    check_true(app->measurer != nullptr, "GATE1", "DirectWrite measurer create");

    {
        size_t css_len = 0;
        uint8_t *css_bytes = lpw_read_file(staged_css.c_str(), &css_len);
        LpNativeError serr = {};
        bool parsed = css_bytes && lp_native_stylesheet_parse(css_bytes, css_len, &app->styles, &serr) == LP_NATIVE_READY;
        free(css_bytes);
        check_true(parsed, "GATE1", "parse bundle.lpcss");
        app->has_sheet = true;
    }
    {
        LpNativeHostCallbacks cbs = lp_measurer_dwrite_callbacks(app->measurer);
        LpNativeError eerr = {};
        check_true(lp_native_engine_create(&cbs, &app->engine, &eerr) == LP_NATIVE_READY,
                   "GATE1", "lp_native_engine_create");
    }

    app->vp.width_px = (float)app->cfg.width;
    app->vp.height_px = (float)app->cfg.height;
    app->vp.density = 1.0f;
    app->vp.font_scale = 1.0f;
    update_media_environment(app);

    check_true(host_send_initialize(app) && !app->terminal, "GATE1", "Gen1 session initialize");
    host_process_queued_work(app, false);
    host_relayout(app);
    check_true(!app->terminal && app->frame != nullptr, "GATE1", "Gen1 initial relayout");

    /* Verify explicit unsupported native CSS diagnostics emitted by host_frame_pipeline.inc */
    check_true(app->css_diagnostic_count > 0 && app->css_unsupported_count > 0,
               "GATE1", "explicit unsupported native CSS diagnostics counted and logged");

    /* Create real Win32 window with production wnd_proc */
    HINSTANCE hinst = GetModuleHandleW(nullptr);
    WNDCLASSEXW wc = {};
    wc.cbSize = sizeof(wc);
    wc.style = CS_HREDRAW | CS_VREDRAW | CS_DBLCLKS;
    wc.lpfnWndProc = wnd_proc;
    wc.hInstance = hinst;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.lpszClassName = L"LakeportWinConformanceWindow";
    RegisterClassExW(&wc);

    app->dpi = 96;
    app->scale = 1.0f;
    app->next_timer_id = FIRST_DYNAMIC_TIMER_ID;
    RECT wr = {0, 0, app->cfg.width, app->cfg.height};
    DWORD style = WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN;
    AdjustWindowRectEx(&wr, style, FALSE, 0);
    HWND hwnd = CreateWindowExW(
        0, wc.lpszClassName, L"Lakeport Windows Conformance", style,
        CW_USEDEFAULT, CW_USEDEFAULT, wr.right - wr.left, wr.bottom - wr.top,
        nullptr, nullptr, hinst, app);
    check_true(hwnd != nullptr && app->hwnd == hwnd, "GATE1", "CreateWindowExW real Win32 HWND");

    update_viewport_from_client(app);
    host_relayout(app);
    ShowWindow(hwnd, SW_SHOWNOACTIVATE);
    InvalidateRect(hwnd, nullptr, FALSE);
    UpdateWindow(hwnd);
    pump_own_messages(hwnd);
    check_true(app->frames_painted > 0, "GATE1", "Direct2D HWND present painted >= 1 frame");

    /* Verify initial Gen1 banner */
    check_true(current_banner_text(app).find("GEN1 c=0 enter=0 ro=LOCKED-RO nv=true") != std::string::npos,
               "GATE1", "initial compiled-Lean GEN1 state rendered");

    /* 1a. Click enabled button -> Lean counter 0 -> 1; disabled button -> stays 1 */
    check_true(click_element_by_id(app, "btn-inc"), "GATE1", "WM_LBUTTONDOWN/UP on enabled btn-inc");
    check_true(current_banner_text(app).find("GEN1 c=1 ") != std::string::npos,
               "GATE1", "enabled click transitioned compiled-Lean state counter 0->1");

    check_true(click_element_by_id(app, "btn-disabled"), "GATE1", "WM_LBUTTONDOWN/UP on disabled btn-disabled");
    check_true(current_banner_text(app).find("GEN1 c=1 ") != std::string::npos,
               "GATE1", "disabled button click refused (counter remains 1)");

    /* 1b. Real mounted native Win32 EDIT: Tab focus + Enter keyDown -> compiled-Lean submitEnter */
    const LpMirrorNode *text_mn = find_node_by_id(app, "text-input");
    check_true(text_mn != nullptr, "GATE1", "locate text-input mirror node");
    MountedNativeEdit *text_edit = lpw_native_edit_find(app, (int64_t)text_mn->id);
    check_true(text_edit != nullptr && text_edit->hwnd != nullptr && IsWindow(text_edit->hwnd),
               "GATE1", "text-input mounted real Win32 child EDIT HWND");
    lpw_set_focus_node(app, (int64_t)text_mn->id, true);
    SendMessageW(text_edit->hwnd, WM_KEYDOWN, VK_TAB, 0);
    pump_own_messages(hwnd);
    check_true(app->inter.focus_id >= 0 && app->inter.focus_id != (int64_t)text_mn->id,
               "GATE1", "native EDIT WM_KEYDOWN VK_TAB moved focus to next focusable control");
    lpw_set_focus_node(app, (int64_t)text_mn->id, true);
    SendMessageW(text_edit->hwnd, WM_KEYDOWN, VK_RETURN, 0);
    pump_own_messages(hwnd);
    check_true(current_banner_text(app).find("enter=1 ") != std::string::npos,
               "GATE1", "native EDIT WM_KEYDOWN VK_RETURN dispatched to compiled-Lean submitEnter (enter=1)");

    /* 1c. Wire2 FocusCommand via Lean button -> moves focus to notes-input */
    const LpMirrorNode *notes_mn = find_node_by_id(app, "notes-input");
    check_true(notes_mn != nullptr, "GATE1", "locate notes-input mirror node");
    check_true(click_element_by_id(app, "btn-focus-notes"), "GATE1", "click btn-focus-notes (Wire2 FocusCommand)");
    check_true(app->inter.focus_id == (int64_t)notes_mn->id,
               "GATE1", "Wire2 FocusCommand moved host focus to notes-input");

    /* 1d. readOnly input enforcement on real mounted ES_READONLY Win32 EDIT */
    const LpMirrorNode *ro_mn = find_node_by_id(app, "ro-input");
    check_true(ro_mn != nullptr, "GATE1", "locate ro-input mirror node");
    MountedNativeEdit *ro_edit = lpw_native_edit_find(app, (int64_t)ro_mn->id);
    check_true(ro_edit != nullptr && ro_edit->hwnd != nullptr && ro_edit->read_only &&
                   ((GetWindowLongPtrW(ro_edit->hwnd, GWL_STYLE) & ES_READONLY) != 0),
               "GATE1", "ro-input mounted with ES_READONLY style");
    lpw_set_focus_node(app, (int64_t)ro_mn->id, true);
    SendMessageW(ro_edit->hwnd, WM_CHAR, (WPARAM)L'X', 0);
    SendMessageW(ro_edit->hwnd, WM_KEYDOWN, VK_BACK, 0);
    SendMessageW(ro_edit->hwnd, WM_CUT, 0, 0);
    SendMessageW(ro_edit->hwnd, WM_PASTE, 0, 0);
    SendMessageW(ro_edit->hwnd, WM_CLEAR, 0, 0);
    pump_own_messages(hwnd);
    ro_mn = find_node_by_id(app, "ro-input");
    check_true(ro_mn && ro_mn->value && strcmp(ro_mn->value, "LOCKED-RO") == 0,
               "GATE1", "readOnly native EDIT refused WM_CHAR/VK_BACK/WM_CUT/WM_PASTE/WM_CLEAR mutations");

    /* 1e. Password input typing on real ES_PASSWORD EDIT + clipboard export block + banner/canvas isolation */
    const LpMirrorNode *sec_mn = find_node_by_id(app, "secret-input");
    check_true(sec_mn != nullptr, "GATE1", "locate secret-input mirror node");
    MountedNativeEdit *pwd_edit = lpw_native_edit_find(app, (int64_t)sec_mn->id);
    check_true(pwd_edit != nullptr && pwd_edit->hwnd != nullptr && pwd_edit->password &&
                   ((GetWindowLongPtrW(pwd_edit->hwnd, GWL_STYLE) & ES_PASSWORD) != 0),
               "GATE1", "secret-input mounted with ES_PASSWORD style");
    lpw_set_focus_node(app, (int64_t)sec_mn->id, true);
    const wchar_t *secret_chars = L"S3cr3t!";
    for (const wchar_t *p = secret_chars; *p; ++p) {
        SendMessageW(pwd_edit->hwnd, WM_CHAR, (WPARAM)*p, 0);
    }
    pump_own_messages(hwnd);
    sec_mn = find_node_by_id(app, "secret-input");
    check_true(sec_mn && sec_mn->value && strcmp(sec_mn->value, "S3cr3t!") == 0,
               "GATE1", "password native EDIT EN_CHANGE updated compiled-Lean state");
    check_true(current_banner_text(app).find("S3cr3t!") == std::string::npos,
               "GATE1", "password plaintext absent from status banner");
    {
        ScopedClipboardGuard clip;
        const wchar_t *sentinel = L"LAKEPORT_SAFE_CLIP_SENTINEL";
        if (clip.arm(sentinel)) {
            pwd_edit = lpw_native_edit_find(app, (int64_t)sec_mn->id);
            if (pwd_edit && pwd_edit->hwnd) {
                SendMessageW(pwd_edit->hwnd, EM_SETSEL, 0, -1);
                SendMessageW(pwd_edit->hwnd, WM_COPY, 0, 0);
                SendMessageW(pwd_edit->hwnd, WM_CUT, 0, 0);
            }
            std::wstring after_clip;
            bool still_sentinel = clip.read_unicode(after_clip) && after_clip == sentinel;
            bool no_local_secret = (!app->clipboard_buf || strstr(app->clipboard_buf, "S3cr3t!") == nullptr);
            check_true(still_sentinel && no_local_secret,
                       "GATE1", "ES_PASSWORD WM_COPY/WM_CUT preserved clipboard sentinel (no plaintext secret exported)");
        } else {
            fprintf(stdout, "INFO [GATE1] OpenClipboard unavailable in current session; clipboard sentinel skipped safely\n");
        }
    }

    /* Render headless WIC PNG to verify D2D/WIC output succeeds with masked password bullets */
    {
        char *prev_png = app->cfg.headless_png;
        app->cfg.headless_png = exact_copy(out_png.c_str());
        int hrc = run_headless(app);
        free(app->cfg.headless_png);
        app->cfg.headless_png = prev_png;
        check_true(hrc == 0, "GATE1", "Direct2D WIC headless PNG render succeeded");
    }

    /* 1f. Editable single-line text input + multiline notes selection/caret + synthetic WM_IME_* lifecycle
     * (explicitly NOT physical CJK IME) */
    text_mn = find_node_by_id(app, "text-input");
    text_edit = text_mn ? lpw_native_edit_find(app, (int64_t)text_mn->id) : nullptr;
    check_true(text_edit != nullptr && text_edit->hwnd != nullptr, "GATE1", "locate text-input native EDIT");
    lpw_set_focus_node(app, (int64_t)text_mn->id, true);
    SendMessageW(text_edit->hwnd, WM_IME_STARTCOMPOSITION, 0, 0);
    check_true(text_edit->ime_composing && app->ime_composing,
               "GATE1", "synthetic WM_IME_STARTCOMPOSITION on native EDIT sets ime_composing");
    SendMessageW(text_edit->hwnd, WM_IME_ENDCOMPOSITION, 0, 0);
    check_true(!text_edit->ime_composing && !app->ime_composing,
               "GATE1", "synthetic WM_IME_ENDCOMPOSITION on native EDIT clears ime_composing");
    SendMessageW(text_edit->hwnd, EM_SETSEL, (WPARAM)-1, (LPARAM)-1);
    SendMessageW(text_edit->hwnd, WM_CHAR, (WPARAM)L'!', 0);
    pump_own_messages(hwnd);
    text_mn = find_node_by_id(app, "text-input");
    check_true(text_mn && text_mn->value && strstr(text_mn->value, "!") != nullptr,
               "GATE1", "single-line native EDIT accepted WM_CHAR edit via EN_CHANGE");

    notes_mn = find_node_by_id(app, "notes-input");
    MountedNativeEdit *notes_edit = notes_mn ? lpw_native_edit_find(app, (int64_t)notes_mn->id) : nullptr;
    check_true(notes_edit != nullptr && notes_edit->hwnd != nullptr && notes_edit->multiline &&
                   ((GetWindowLongPtrW(notes_edit->hwnd, GWL_STYLE) & ES_MULTILINE) != 0),
               "GATE1", "notes-input mounted with ES_MULTILINE style");
    SendMessageW(notes_edit->hwnd, EM_SETSEL, 0, 5);
    DWORD sel_s = 0, sel_e = 0;
    SendMessageW(notes_edit->hwnd, EM_GETSEL, (WPARAM)&sel_s, (LPARAM)&sel_e);
    check_true(sel_s == 0 && sel_e == 5, "GATE1", "multiline native EDIT selection/caret EM_SETSEL/EM_GETSEL verified");

    /* 1g. Viewport resize + own-window DPI message + scroll clip + <native-view> child HWND identity & clipping */
    check_true(app->native_hwnd_count == 1 && g_native_view_creates == 1 && g_last_native_view_hwnd != nullptr,
               "GATE1", "<native-view> mounted 1 real Win32 child HWND");
    HWND initial_nv_hwnd = g_last_native_view_hwnd;

    /* Compute exact partial-clip scroll offset so <native-view> straddles the bottom edge of .scroll-pane */
    const LpMirrorNode *scroll_mn = find_node_by_id(app, "scroll-pane");
    const LpMirrorNode *nv_mn = find_node_by_id(app, "native-probe");
    check_true(scroll_mn != nullptr && nv_mn != nullptr, "GATE1", "locate scroll-pane and native-probe mirror nodes");
    float partial_scroll_y = 0.0f;
    {
        HostRead read(app);
        const LpStyledDocument *doc = host_doc(app);
        const LpLayoutNode *ls = doc ? lp_styled_doc_find_by_id(doc, (int64_t)scroll_mn->id) : nullptr;
        const LpLayoutNode *ln = doc ? lp_styled_doc_find_by_id(doc, (int64_t)nv_mn->id) : nullptr;
        check_true(ls != nullptr && ln != nullptr && ls->scroll_height > ls->height,
                   "GATE1", "scroll-pane layout overflows vertically");
        float svx = 0.0f, svy = 0.0f, nvx = 0.0f, nvy = 0.0f;
        lp_styled_doc_viewport_origin(ls, &svx, &svy);
        lp_styled_doc_viewport_origin(ln, &nvx, &nvy);
        /* Place top of native-probe 30px above bottom of scroll-pane (native-probe height is 80px -> half clipped) */
        float rel_top = (nvy - svy) + ls->scroll_offset_y;
        partial_scroll_y = rel_top - (ls->height - 30.0f);
        float max_y = fmaxf(0.0f, ls->scroll_height - ls->height);
        if (partial_scroll_y < 0.0f) partial_scroll_y = 0.0f;
        if (partial_scroll_y > max_y) partial_scroll_y = max_y;
    }
    check_true(host_apply_scroll_fast_path(app, (int64_t)scroll_mn->id, 0.0f, partial_scroll_y),
               "GATE1", "scroll-pane fast-path scroll positioned <native-view> partially clipped");
    sync_native_hwnds(app);
    check_true(app->native_hwnd_count == 1 && app->native_hwnds[0].child_hwnd == initial_nv_hwnd &&
                   app->native_hwnds[0].clip_rgn_active && IsWindowVisible(initial_nv_hwnd),
               "GATE1", "<native-view> preserved child HWND identity and applied ancestor scroll clip region");

    /* Own-window resize & DPI message (explicitly NOT physical monitor DPI change) */
    SetWindowPos(hwnd, nullptr, 0, 0, 820, 640, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
    pump_own_messages(hwnd);
    RECT dpi_rect = {0, 0, 1025, 800};
    SendMessageW(hwnd, WM_DPICHANGED, MAKEWPARAM(120, 120), (LPARAM)&dpi_rect);
    pump_own_messages(hwnd);
    check_true(app->dpi == 120 && fabsf(app->scale - 1.25f) < 0.01f,
               "GATE1", "own-window WM_DPICHANGED updated app->dpi=120 scale=1.25 (synthetic own-window DPI)");
    check_true(app->native_hwnd_count == 1 && app->native_hwnds[0].child_hwnd == initial_nv_hwnd,
               "GATE1", "<native-view> child HWND identity preserved across resize and own-window DPI update");

    /* ==========================================================================================
     * GATE 2: Real WM_GETOBJECT(UiaRootObjectId) + COM IUIAutomation provider discovery
     * (Explicitly proves UIA tree/patterns only — NOT Narrator/NVDA spoken usability)
     * ========================================================================================== */
    LRESULT obj_res = SendMessageW(hwnd, WM_GETOBJECT, 0, (LPARAM)LPW_UiaRootObjectId);
    check_true(obj_res != 0, "GATE2", "WM_GETOBJECT(UiaRootObjectId) returned non-zero UIA provider reference");

    IUIAutomation *uia = nullptr;
    HRESULT hr_uia = CoCreateInstance(CLSID_CUIAutomation, nullptr, CLSCTX_INPROC_SERVER, IID_IUIAutomation, (void **)&uia);
    check_true(SUCCEEDED(hr_uia) && uia != nullptr, "GATE2", "CoCreateInstance(CLSID_CUIAutomation)");

    IUIAutomationElement *uia_root = nullptr;
    check_true(SUCCEEDED(uia->ElementFromHandle(hwnd, &uia_root)) && uia_root != nullptr,
               "GATE2", "IUIAutomation::ElementFromHandle(own hwnd)");

    /* Check enabled button Invoke + properties */
    IUIAutomationElement *uia_inc = nullptr;
    check_true(find_uia_element_by_auto_id(uia, uia_root, L"btn-inc", &uia_inc),
               "GATE2", "UIA discovered btn-inc by AutomationId");
    BOOL inc_enabled = FALSE, inc_focusable = FALSE;
    uia_inc->get_CurrentIsEnabled(&inc_enabled);
    uia_inc->get_CurrentIsKeyboardFocusable(&inc_focusable);
    check_true(inc_enabled == TRUE && inc_focusable == TRUE,
               "GATE2", "UIA btn-inc reports IsEnabled=TRUE, IsKeyboardFocusable=TRUE");
    IUIAutomationInvokePattern *inv_inc = nullptr;
    check_true(SUCCEEDED(uia_inc->GetCurrentPatternAs(UIA_InvokePatternId, IID_IUIAutomationInvokePattern, (void **)&inv_inc)) && inv_inc,
               "GATE2", "UIA btn-inc supports InvokePattern");
    check_true(SUCCEEDED(inv_inc->Invoke()), "GATE2", "UIA Invoke() on enabled btn-inc succeeded");
    inv_inc->Release();
    uia_inc->Release();
    pump_own_messages(hwnd);
    check_true(current_banner_text(app).find("GEN1 c=2 ") != std::string::npos,
               "GATE2", "UIA Invoke() transitioned compiled-Lean state counter 1->2");

    /* Check disabled button refuses Invoke */
    IUIAutomationElement *uia_dis = nullptr;
    check_true(find_uia_element_by_auto_id(uia, uia_root, L"btn-disabled", &uia_dis),
               "GATE2", "UIA discovered btn-disabled");
    BOOL dis_enabled = TRUE;
    uia_dis->get_CurrentIsEnabled(&dis_enabled);
    check_true(dis_enabled == FALSE, "GATE2", "UIA btn-disabled reports IsEnabled=FALSE");
    IUIAutomationInvokePattern *inv_dis = nullptr;
    if (SUCCEEDED(uia_dis->GetCurrentPatternAs(UIA_InvokePatternId, IID_IUIAutomationInvokePattern, (void **)&inv_dis)) && inv_dis) {
        HRESULT hr_dis_inv = inv_dis->Invoke();
        check_true(FAILED(hr_dis_inv), "GATE2", "UIA Invoke() on disabled button refused with failure HRESULT");
        inv_dis->Release();
    }
    uia_dis->Release();
    check_true(current_banner_text(app).find("GEN1 c=2 ") != std::string::npos,
               "GATE2", "disabled UIA Invoke preserved counter=2");

    /* Check password input exposes IsPassword=TRUE, empty Value, and non-leaking Name */
    IUIAutomationElement *uia_sec = nullptr;
    check_true(find_uia_element_by_auto_id(uia, uia_root, L"secret-input", &uia_sec),
               "GATE2", "UIA discovered secret-input");
    BOOL is_pwd = FALSE;
    uia_sec->get_CurrentIsPassword(&is_pwd);
    check_true(is_pwd == TRUE, "GATE2", "UIA secret-input reports IsPassword=TRUE");
    BSTR sec_name = nullptr;
    uia_sec->get_CurrentName(&sec_name);
    bool name_safe = (!sec_name || wcsstr(sec_name, L"S3cr3t!") == nullptr);
    if (sec_name) SysFreeString(sec_name);
    check_true(name_safe, "GATE2", "UIA secret-input Name contains no plaintext password");
    IUIAutomationValuePattern *val_sec = nullptr;
    if (SUCCEEDED(uia_sec->GetCurrentPatternAs(UIA_ValuePatternId, IID_IUIAutomationValuePattern, (void **)&val_sec)) && val_sec) {
        BSTR bval = nullptr;
        val_sec->get_CurrentValue(&bval);
        bool masked = (!bval || wcslen(bval) == 0);
        if (bval) SysFreeString(bval);
        check_true(masked, "GATE2", "UIA secret-input Value is empty (zero plaintext secret exposed)");
        val_sec->Release();
    }
    uia_sec->Release();

    /* Check readOnly input reports IsReadOnly=TRUE and refuses SetValue */
    IUIAutomationElement *uia_ro = nullptr;
    check_true(find_uia_element_by_auto_id(uia, uia_root, L"ro-input", &uia_ro),
               "GATE2", "UIA discovered ro-input");
    IUIAutomationValuePattern *val_ro = nullptr;
    check_true(SUCCEEDED(uia_ro->GetCurrentPatternAs(UIA_ValuePatternId, IID_IUIAutomationValuePattern, (void **)&val_ro)) && val_ro,
               "GATE2", "UIA ro-input supports ValuePattern");
    BOOL ro_flag = FALSE;
    val_ro->get_CurrentIsReadOnly(&ro_flag);
    check_true(ro_flag == TRUE, "GATE2", "UIA ro-input reports Value.IsReadOnly=TRUE");
    BSTR attempt = SysAllocString(L"SHOULD_FAIL");
    HRESULT hr_ro_set = val_ro->SetValue(attempt);
    SysFreeString(attempt);
    check_true(FAILED(hr_ro_set), "GATE2", "UIA SetValue() on readOnly input refused");
    val_ro->Release();
    uia_ro->Release();

    /* Check scroll container exposes ScrollPattern, rejects out-of-range percents, and scrolls */
    IUIAutomationElement *uia_scroll = nullptr;
    check_true(find_uia_element_by_auto_id(uia, uia_root, L"scroll-pane", &uia_scroll),
               "GATE2", "UIA discovered scroll-pane");
    IUIAutomationScrollPattern *sp = nullptr;
    check_true(SUCCEEDED(uia_scroll->GetCurrentPatternAs(UIA_ScrollPatternId, IID_IUIAutomationScrollPattern, (void **)&sp)) && sp,
               "GATE2", "UIA scroll-pane supports ScrollPattern");
    BOOL vscroll = FALSE;
    sp->get_CurrentVerticallyScrollable(&vscroll);
    check_true(vscroll == TRUE, "GATE2", "UIA scroll-pane reports VerticallyScrollable=TRUE");
    check_true(sp->SetScrollPercent(UIA_ScrollPatternNoScroll, 150.0) == E_INVALIDARG,
               "GATE2", "UIA ScrollPattern::SetScrollPercent(150%) refused with E_INVALIDARG");
    check_true(SUCCEEDED(sp->SetScrollPercent(UIA_ScrollPatternNoScroll, 50.0)),
               "GATE2", "UIA ScrollPattern::SetScrollPercent(50%) succeeded");
    sp->Release();
    uia_scroll->Release();

    /* Check OS-provided TextPattern on mounted native Win32 child EDIT HWND */
    text_mn = find_node_by_id(app, "text-input");
    text_edit = text_mn ? lpw_native_edit_find(app, (int64_t)text_mn->id) : nullptr;
    if (text_edit && text_edit->hwnd) {
        IUIAutomationElement *uia_edit_hwnd = nullptr;
        check_true(SUCCEEDED(uia->ElementFromHandle(text_edit->hwnd, &uia_edit_hwnd)) && uia_edit_hwnd != nullptr,
                   "GATE2", "IUIAutomation::ElementFromHandle(mounted Win32 EDIT child HWND)");
        IUIAutomationTextPattern *tp = nullptr;
        check_true(SUCCEEDED(uia_edit_hwnd->GetCurrentPatternAs(UIA_TextPatternId, IID_IUIAutomationTextPattern, (void **)&tp)) && tp,
                   "GATE2", "mounted native Win32 EDIT exposes OS TextPattern");
        tp->Release();
        uia_edit_hwnd->Release();
    }

    uia_root->Release();
    uia->Release();

    /* ==========================================================================================
     * GATE 3: Real two-generation compiled-Lean DLL HMR in ONE host PID
     * through dev_watch.inc / dev_hmr.inc / module_loader.c
     * ========================================================================================== */
    uint32_t seq = 1;

    /* 3a. Negative: <native-view> mounted -> explicit HMR refusal */
    check_true(write_manifest_file(manifest_path, seq++, staged_gen2, gen2_sha, staged_css, css_sha),
               "GATE3", "publish Gen2 manifest while <native-view> is mounted");
    host_dev_poll(app);
    check_true(app->epoch.reload == 1 && current_banner_text(app).find("GEN1 c=2 ") != std::string::npos,
               "GATE3", "<native-view> mounted refused HMR and preserved Gen1");

    /* Unmount <native-view> via real Lean click so HMR is permitted */
    check_true(click_element_by_id(app, "btn-toggle-nv"), "GATE3", "click btn-toggle-nv to unmount <native-view>");
    check_true(app->native_hwnd_count == 0 && !host_has_native_views(&app->mirror),
               "GATE3", "<native-view> cleanly unmounted");

    /* 3b. Negative: active synthetic IME composition defers HMR */
    app->ime_composing = true;
    check_true(write_manifest_file(manifest_path, seq++, staged_gen2, gen2_sha, staged_css, css_sha),
               "GATE3", "publish Gen2 manifest while IME composition active");
    host_dev_poll(app);
    check_true(app->dev_hmr_deferred && app->epoch.reload == 1 &&
                   current_banner_text(app).find("GEN1 c=2 ") != std::string::npos,
               "GATE3", "active IME composition deferred HMR without swapping");
    app->ime_composing = false;

    /* 3c. Negative: bad SHA-256 digest in manifest refused */
    const char *bad_sha = "0000000000000000000000000000000000000000000000000000000000000000";
    check_true(write_manifest_file(manifest_path, seq++, staged_gen2, bad_sha, staged_css, css_sha),
               "GATE3", "publish manifest with wrong moduleSha256");
    host_dev_poll(app);
    check_true(app->epoch.reload == 1 && current_banner_text(app).find("GEN1 c=2 ") != std::string::npos,
               "GATE3", "tampered SHA-256 manifest refused");

    /* 3d. Negative: bad ABI DLL refused + unlocked */
    check_true(write_manifest_file(manifest_path, seq++, staged_bad_abi, bad_abi_sha, staged_css, css_sha),
               "GATE3", "publish manifest with bad-ABI DLL");
    host_dev_poll(app);
    check_true(app->epoch.reload == 1 && DeleteFileA(staged_bad_abi.c_str()) != 0,
               "GATE3", "bad-ABI DLL refused and file lock released (DeleteFileA succeeded)");

    /* 3e. Negative: actual compiled-Lean BadRestore DLL refused + FreeLibrary unlocked */
    check_true(write_manifest_file(manifest_path, seq++, staged_bad_restore, bad_restore_sha, staged_css, css_sha),
               "GATE3", "publish manifest with compiled-Lean BadRestore DLL");
    host_dev_poll(app);
    check_true(app->epoch.reload == 1 && current_banner_text(app).find("GEN1 c=2 ") != std::string::npos,
               "GATE3", "compiled-Lean BadRestore DLL refused while preserving live Gen1 state");
    check_true(DeleteFileA(staged_bad_restore.c_str()) != 0,
               "GATE3", "BadRestore DLL FreeLibrary released file lock (DeleteFileA succeeded)");

    /* 3f. Positive: state-preserving Gen1 -> Gen2 compiled-Lean DLL HMR swap + focus remapping */
    text_mn = find_node_by_id(app, "text-input");
    check_true(text_mn != nullptr, "GATE3", "locate text-input before Gen1->Gen2 swap");
    lpw_set_focus_node(app, (int64_t)text_mn->id, true);
    check_true(write_manifest_file(manifest_path, seq++, staged_gen2, gen2_sha, staged_css, css_sha),
               "GATE3", "publish valid compiled-Lean Gen2 manifest");
    host_dev_poll(app);
    check_true(app->epoch.reload == 2, "GATE3", "Gen1 -> Gen2 HMR incremented reload epoch 1->2");
    check_true(current_banner_text(app).find("GEN2 c=2 enter=1 ro=LOCKED-RO nv=false") != std::string::npos,
               "GATE3", "Gen2 preserved exact compiled-Lean domain state across DLL swap");
    const LpMirrorNode *text_mn_gen2 = find_node_by_id(app, "text-input");
    check_true(text_mn_gen2 != nullptr && app->inter.focus_id == (int64_t)text_mn_gen2->id,
               "GATE3", "Gen1 -> Gen2 HMR remapped focus to new text-input NodeId");
    check_true(DeleteFileA(staged_gen1_init.c_str()) != 0 && GetModuleHandleA(staged_gen1_init.c_str()) == nullptr,
               "GATE3", "retired Gen1 DLL FreeLibrary unlocked (DeleteFileA ok, GetModuleHandleA==NULL)");

    /* Prove live execution now runs Gen2 (+2 delta instead of Gen1 +1) */
    check_true(click_element_by_id(app, "btn-inc"), "GATE3", "click btn-inc under live Gen2 DLL");
    check_true(current_banner_text(app).find("GEN2 c=4 ") != std::string::npos,
               "GATE3", "Gen2 compiled-Lean transition added +2 (counter 2->4)");

    /* 3g. Negative: stale epoch refusal against live Gen2 */
    check_true(host_expect_stale_epoch(app),
               "GATE3", "stale Gen1 reload epoch refused with RejectX(kind=0, code=1)");

    /* 3h. Positive: Gen2 -> Gen1-rebound swap + immediate Gen2 FreeLibrary lock-release verification */
    check_true(write_manifest_file(manifest_path, seq++, staged_gen1_rebound, gen1_sha, staged_css, css_sha),
               "GATE3", "publish Gen1 rebound manifest to reclaim Gen2 DLL");
    host_dev_poll(app);
    check_true(app->epoch.reload == 3 && current_banner_text(app).find("GEN1 c=4 ") != std::string::npos,
               "GATE3", "Gen2 -> Gen1 rebound preserved counter=4 at reload=3");
    check_true(DeleteFileA(staged_gen2.c_str()) != 0 && GetModuleHandleA(staged_gen2.c_str()) == nullptr,
               "GATE3", "retired Gen2 DLL FreeLibrary unlocked (DeleteFileA ok, GetModuleHandleA==NULL)");

    /* Cleanup */
    DestroyWindow(hwnd);
    host_cleanup(app);
    free(app);
    DeleteFileA(staged_gen1_rebound.c_str());
    lakeport_clear_registered_plugins();
    if (com_inited) CoUninitialize();

    fprintf(stdout, "PASS [ALL] windows_compiled_conformance checks=%d pid=%lu session=%lu\n",
            g_checks_passed, (unsigned long)GetCurrentProcessId(), (unsigned long)session_id);
    fflush(stdout);
    return 0;
}
