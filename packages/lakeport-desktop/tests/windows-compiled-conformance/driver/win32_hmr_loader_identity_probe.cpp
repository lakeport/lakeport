/*
 * Lakeport Windows Dev-HMR Fresh-Process Loader Identity Probe
 *
 * Runs in a fresh process BEFORE any libInit_shared.dll is mapped so both:
 *   --mode wrong-preloaded:
 *     Preloads an owned wrong-identity libInit_shared.dll from another path while
 *     the real pinned da779e21... libInit_shared.dll sits beside the candidate.
 *     Verifies host_admit_module_styled and lpw_dev_load_module_checked REFUSE
 *     BEFORE hmr_save (hmr_save_calls == 0), BEFORE LoadLibraryExW, and BEFORE
 *     effect cancellation (armed Win32 timer, focus, cursor/selection, scroll
 *     100% preserved; wrong runtime never bound/called; candidate never mapped
 *     and immediately deletable). Then unloads the wrong runtime and confirms
 *     clean admission succeeds once the wrong mapping is gone.
 *
 *   --mode fresh-unicode-and-reuse:
 *     Starts with NO libInit_shared.dll loaded. Loads compiled-Lean Gen1 from a
 *     Unicode + spaces + mixed-slash path (verifying post-load file-identity
 *     match on the newly mapped app-local libInit_shared.dll), boots live state,
 *     then swaps to compiled-Lean Gen2 in a SECOND Unicode + spaces + mixed-slash
 *     directory while reusing the existing verified pinned libInit_shared.dll
 *     mapping (verifying productive reuse + clean Gen1 unload + delete, pinned=0).
 */
#ifndef _WIN32
#error "Windows-only loader identity probe"
#endif

#define LAKEPORT_HOST_NO_MAIN 1
#define LAKEPORT_HOST_NO_BUILTIN_RUNTIME 1
#define LP_NATIVE_DEV 1
#define LAKEPORT_MSVC_STL_RUNTIME 1

#include "lakeport_windows_host.cpp"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

static int g_checks = 0;

static void check_true(bool cond, const char *group, const char *detail) {
    if (!cond) {
        fprintf(stderr, "FAIL [%s] %s (lastErr=%lu)\n", group, detail, (unsigned long)GetLastError());
        fflush(stderr);
        fflush(stdout);
        _exit(1);
    }
    g_checks++;
    fprintf(stdout, "PASS [%s] %s\n", group, detail);
    fflush(stdout);
}

static bool copy_file_utf8(const std::string &src, const std::string &dst) {
    wchar_t *wsrc = config_wide(src.c_str());
    wchar_t *wdst = config_wide(dst.c_str());
    bool ok = (wsrc && wdst && CopyFileW(wsrc, wdst, FALSE) != 0);
    free(wsrc);
    free(wdst);
    return ok;
}

static bool delete_file_utf8(const std::string &path) {
    wchar_t *wp = config_wide(path.c_str());
    bool ok = (wp && DeleteFileW(wp) != 0);
    free(wp);
    return ok;
}

static bool create_dir_utf8(const std::string &path) {
    wchar_t *wp = config_wide(path.c_str());
    bool ok = (wp && (CreateDirectoryW(wp, nullptr) != 0 || GetLastError() == ERROR_ALREADY_EXISTS));
    free(wp);
    return ok;
}

static bool is_module_mapped_utf8(const std::string &path) {
    wchar_t *wp = config_wide(path.c_str());
    bool mapped = (wp && GetModuleHandleW(wp) != nullptr);
    free(wp);
    return mapped;
}

static bool env_marker_set(const char *name) {
    char buf[32] = {};
    return GetEnvironmentVariableA(name, buf, sizeof(buf)) > 0;
}

/* Minimal zero-TLS live stub runtime to observe whether hmr_save was called before refusal */
static volatile LONG g_stub_hmr_save_calls = 0;
static uint8_t g_stub_in_buf[64] = {};
static uint32_t stub_open(void) { return 1u; }
static int32_t stub_reserve(uint32_t, uint32_t, uint32_t, uint32_t) { return LP_OK; }
static int32_t stub_release(uint32_t) { return LP_OK; }
static uint32_t stub_glue_abi(void) { return LP_GLUE_ABI; }
static uint32_t stub_wire_schema(void) { return LP_WIRE_SCHEMA; }
static uint32_t stub_ptr_bytes(void) { return (uint32_t)sizeof(uintptr_t); }
static uint32_t stub_in_cap(uint32_t) { return (uint32_t)sizeof(g_stub_in_buf); }
static uint32_t stub_public_cap(uint32_t) { return 64u; }
static uint32_t stub_held_cap(uint32_t) { return 64u; }
static uintptr_t stub_in_buf(uint32_t) { return (uintptr_t)g_stub_in_buf; }
static uint32_t stub_lifecycle(uint32_t) { return 1u; }
static int32_t stub_init(uint32_t) { return LP_OK; }
static int32_t stub_dispose(uint32_t) { return LP_OK; }
static int32_t stub_dispatch(uint32_t, uint32_t, uint32_t, uint32_t) { return LP_OK; }
static uint32_t stub_call_token(uint32_t) { return 1u; }
static uint32_t stub_public_len(uint32_t, uint32_t) { return 0u; }
static uint32_t stub_held_len(uint32_t, uint32_t) { return 0u; }
static uintptr_t stub_public_buf(uint32_t, uint32_t) { return 0u; }
static uintptr_t stub_held_buf(uint32_t, uint32_t) { return 0u; }
static int32_t stub_hmr_save(uint32_t) {
    InterlockedIncrement(&g_stub_hmr_save_calls);
    return 0;
}
static int32_t stub_hmr_restore(uint32_t, uint32_t, uint32_t) { return LP_OK; }
static int32_t stub_output_status(uint32_t, uint32_t) { return LP_OK; }
static uint32_t stub_min_public_cap(void) { return 64u; }

static const LpDevRuntimeApi g_stub_api = {
    LP_DEV_MODULE_ABI, (uint32_t)sizeof(LpDevRuntimeApi),
    stub_open, stub_reserve, stub_release, stub_glue_abi, stub_wire_schema, stub_ptr_bytes,
    stub_in_cap, stub_public_cap, stub_held_cap, stub_in_buf, stub_lifecycle, stub_init,
    stub_dispose, stub_dispatch, stub_call_token, stub_public_len, stub_held_len,
    stub_public_buf, stub_held_buf, stub_hmr_save, stub_hmr_restore, stub_output_status,
    stub_min_public_cap
};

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
    MSG msg;
    for (int n = 0; n < 64 && PeekMessageW(&msg, app->hwnd, 0, 0, PM_REMOVE); n++) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    return true;
}

static HWND probe_nv_create(HWND parent, const LpElementValue *, void *) {
    return CreateWindowExW(0, L"STATIC", L"nv", WS_CHILD | WS_VISIBLE, 0, 0, 40, 20, parent, nullptr, GetModuleHandleW(nullptr), nullptr);
}

static int run_wrong_preloaded_mode(
    const std::string &css_src,
    const std::string &gen2_src,
    const std::string &neg_dir,
    const std::string &staging_dir) {
    check_true(GetModuleHandleW(L"libInit_shared.dll") == nullptr,
               "WRONG_PRELOADED", "fresh process starts with no libInit_shared.dll mapped");

    std::string init_shared_src = gen2_src;
    size_t sl = init_shared_src.find_last_of("/\\");
    if (sl != std::string::npos) {
        init_shared_src.resize(sl + 1);
        init_shared_src += "libInit_shared.dll";
    } else {
        init_shared_src = "libInit_shared.dll";
    }

    std::string wrong_dir = staging_dir + "\\wrong_rt_dir";
    std::string good_dir = staging_dir + "\\good_pinned_dir";
    check_true(create_dir_utf8(staging_dir) && create_dir_utf8(wrong_dir) && create_dir_utf8(good_dir),
               "WRONG_PRELOADED", "create staging directories");

    std::string wrong_rt_path = wrong_dir + "\\libInit_shared.dll";
    std::string good_rt_path = good_dir + "\\libInit_shared.dll";
    std::string staged_gen2 = good_dir + "\\gen2_cand.lpdev.dll";
    std::string staged_consumer = good_dir + "\\neg_wrong_rt_consumer.dll";
    std::string staged_css = good_dir + "\\bundle.lpcss";
    check_true(copy_file_utf8(neg_dir + "\\neg_wrong_init_shared.dll", wrong_rt_path),
               "WRONG_PRELOADED", "stage wrong-identity libInit_shared.dll in separate directory");
    check_true(copy_file_utf8(init_shared_src, good_rt_path),
               "WRONG_PRELOADED", "stage real pinned libInit_shared.dll beside candidate");
    check_true(copy_file_utf8(gen2_src, staged_gen2),
               "WRONG_PRELOADED", "stage compiled-Lean Gen2 beside real pinned libInit_shared.dll");
    check_true(copy_file_utf8(neg_dir + "\\neg_wrong_rt_consumer.dll", staged_consumer),
               "WRONG_PRELOADED", "stage wrong-runtime consumer DLL beside real pinned libInit_shared.dll");
    check_true(copy_file_utf8(css_src, staged_css),
               "WRONG_PRELOADED", "stage bundle.lpcss");

    /* Preload wrong-identity libInit_shared.dll from wrong_rt_dir */
    SetEnvironmentVariableA("LPW_WRONG_INIT_SHARED_CALLED", nullptr);
    wchar_t *w_wrong = config_wide(wrong_rt_path.c_str());
    HMODULE h_wrong = w_wrong ? LoadLibraryExW(w_wrong, nullptr, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32) : nullptr;
    free(w_wrong);
    check_true(h_wrong != nullptr && GetModuleHandleW(L"libInit_shared.dll") == h_wrong,
               "WRONG_PRELOADED", "preloaded owned wrong-identity libInit_shared.dll from separate directory");

    /* Construct live HostApp with real Win32 HWND, armed timer, focus/cursor/selection, scroll, and stub hmr_save counter */
    HostApp *app = (HostApp *)calloc(1, sizeof(HostApp));
    check_true(app != nullptr, "WRONG_PRELOADED", "allocate HostApp");
    app->runtime = &g_stub_api;
    app->runtime_handle = 1u;
    app->phase = LP_PHASE_IDLE;
    app->readiness = LP_READY_ACCEPT_EXTERNAL;
    app->epoch = {42u, 1u, 1u};
    app->pub_cap = 262144u;
    app->held_cap = 262144u;
    lp_mirror_init(&app->mirror);
    {
        size_t css_len = 0;
        uint8_t *css_bytes = lpw_read_file(staged_css.c_str(), &css_len);
        LpNativeError serr = {};
        bool ok = css_bytes && lp_native_stylesheet_parse(css_bytes, css_len, &app->styles, &serr) == LP_NATIVE_READY;
        free(css_bytes);
        check_true(ok, "WRONG_PRELOADED", "parse bundle.lpcss");
        app->has_sheet = true;
    }
    HINSTANCE hinst = GetModuleHandleW(nullptr);
    WNDCLASSEXW wc = {};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = DefWindowProcW;
    wc.hInstance = hinst;
    wc.lpszClassName = L"LakeportWrongPreloadedProbeWindow";
    RegisterClassExW(&wc);
    app->hwnd = CreateWindowExW(0, wc.lpszClassName, L"WrongPreloadedProbe", WS_OVERLAPPEDWINDOW,
                                CW_USEDEFAULT, CW_USEDEFAULT, 320, 240, nullptr, nullptr, hinst, nullptr);
    check_true(app->hwnd != nullptr, "WRONG_PRELOADED", "create Win32 HWND");
    app->next_timer_id = FIRST_DYNAMIC_TIMER_ID;
    add_win_timer(app, 77u, 60000u);
    app->inter = {-1, -1, -1, -1, -1, nullptr, 0, 0};
    app->inter.focus_id = 7;
    app->edit_node_id = 7;
    app->edit_cursor = 3;
    app->edit_anchor = 1;
    app->edit_cursor_init = true;
    app->input_scrolls = (LpScrollState *)calloc(1, sizeof(LpScrollState));
    app->input_scrolls[0] = {9, 0.0f, 42.0f};
    app->input_scroll_count = 1;
    const UINT_PTR armed_tid = app->win_timers[0].timer_id;

    /* 1. host_admit_module_styled on real compiled-Lean Gen2 MUST refuse BEFORE hmr_save/load/effect-cancel */
    g_stub_hmr_save_calls = 0;
    char err[512] = {};
    bool adm_gen2 = host_admit_module_styled(app, staged_gen2.c_str(), app->styles, err, sizeof(err));
    fprintf(stdout, "INFO [WRONG_PRELOADED] gen2 admit=%d hmr_save_calls=%ld err='%s'\n",
            (int)adm_gen2, (long)g_stub_hmr_save_calls, err);
    fflush(stdout);
    check_true(!adm_gen2 && strstr(err, "already-loaded libInit_shared.dll identity mismatch") != nullptr,
               "WRONG_PRELOADED", "host_admit_module_styled refused compiled-Lean Gen2 when wrong libInit_shared.dll is preloaded");
    check_true(g_stub_hmr_save_calls == 0 &&
                   app->win_timer_count == 1 && app->win_timers[0].timer_id == armed_tid &&
                   app->inter.focus_id == 7 && app->edit_cursor == 3 && app->edit_anchor == 1 &&
                   app->input_scroll_count == 1 && app->input_scrolls[0].scroll_y == 42.0f &&
                   app->epoch.reload == 1u,
               "WRONG_PRELOADED", "refusal occurred BEFORE hmr_save and BEFORE effect cancellation; live state preserved");
    check_true(!is_module_mapped_utf8(staged_gen2) && delete_file_utf8(staged_gen2),
               "WRONG_PRELOADED", "refused Gen2 candidate never mapped and immediately deletable");

    /* 2. host_admit_module_styled on neg_wrong_rt_consumer.dll MUST refuse BEFORE LoadLibraryExW; wrong RT never called */
    memset(err, 0, sizeof(err));
    bool adm_cons = host_admit_module_styled(app, staged_consumer.c_str(), app->styles, err, sizeof(err));
    fprintf(stdout, "INFO [WRONG_PRELOADED] consumer admit=%d hmr_save_calls=%ld wrong_called=%d err='%s'\n",
            (int)adm_cons, (long)g_stub_hmr_save_calls, (int)env_marker_set("LPW_WRONG_INIT_SHARED_CALLED"), err);
    fflush(stdout);
    check_true(!adm_cons && g_stub_hmr_save_calls == 0 && !env_marker_set("LPW_WRONG_INIT_SHARED_CALLED") &&
                   strstr(err, "already-loaded libInit_shared.dll identity mismatch") != nullptr,
               "WRONG_PRELOADED", "wrong-runtime consumer refused BEFORE hmr_save and LoadLibraryExW; wrong runtime never called");
    check_true(!is_module_mapped_utf8(staged_consumer) && delete_file_utf8(staged_consumer),
               "WRONG_PRELOADED", "refused consumer DLL never mapped and immediately deletable");

    /* 3. lpw_dev_load_module_checked also refuses directly */
    std::string staged_gen2_direct = good_dir + "\\gen2_direct.lpdev.dll";
    check_true(copy_file_utf8(gen2_src, staged_gen2_direct), "WRONG_PRELOADED", "stage direct Gen2 candidate");
    LpDevModule direct_mod = {};
    memset(err, 0, sizeof(err));
    bool direct_ok = lpw_dev_load_module_checked(staged_gen2_direct.c_str(), &direct_mod, err, sizeof(err));
    check_true(!direct_ok && !is_module_mapped_utf8(staged_gen2_direct) &&
                   strstr(err, "already-loaded libInit_shared.dll identity mismatch") != nullptr,
               "WRONG_PRELOADED", "lpw_dev_load_module_checked also refused when wrong libInit_shared.dll is preloaded");

    /* 4. Unload wrong-identity libInit_shared.dll and confirm clean load now succeeds */
    check_true(FreeLibrary(h_wrong) != 0 && GetModuleHandleW(L"libInit_shared.dll") == nullptr,
               "WRONG_PRELOADED", "unloaded wrong-identity libInit_shared.dll");
    memset(err, 0, sizeof(err));
    bool clean_ok = lpw_dev_load_module_checked(staged_gen2_direct.c_str(), &direct_mod, err, sizeof(err));
    if (!clean_ok) fprintf(stderr, "DIAG [WRONG_PRELOADED] clean load err='%s'\n", err);
    check_true(clean_ok && GetModuleHandleW(L"libInit_shared.dll") != nullptr,
               "WRONG_PRELOADED", "after unloading wrong runtime, compiled-Lean Gen2 loads cleanly against pinned libInit_shared.dll");
    lp_dev_module_unload(&direct_mod);
    check_true(!is_module_mapped_utf8(staged_gen2_direct) && delete_file_utf8(staged_gen2_direct),
               "WRONG_PRELOADED", "cleanly unloaded and deleted Gen2 after verified load");

    KillTimer(app->hwnd, armed_tid);
    DestroyWindow(app->hwnd);
    lp_native_stylesheet_release(app->styles);
    lp_mirror_free(&app->mirror);
    free(app->input_scrolls);
    free(app);

    fprintf(stdout, "PASS [LOADER_IDENTITY_WRONG_PRELOADED] checks=%d pid=%lu\n",
            g_checks, (unsigned long)GetCurrentProcessId());
    fflush(stdout);
    return 0;
}

static int run_fresh_unicode_and_reuse_mode(
    const std::string &css_src,
    const std::string &gen1_src,
    const std::string &gen2_src,
    const std::string &staging_dir) {
    check_true(GetModuleHandleW(L"libInit_shared.dll") == nullptr,
               "FRESH_UNICODE_REUSE", "fresh process starts with no libInit_shared.dll mapped");

    std::string init_shared_src = gen1_src;
    size_t sl = init_shared_src.find_last_of("/\\");
    if (sl != std::string::npos) {
        init_shared_src.resize(sl + 1);
        init_shared_src += "libInit_shared.dll";
    } else {
        init_shared_src = "libInit_shared.dll";
    }

    std::string dir1 = staging_dir + "\\stage caf\xC3\xA9 \xCE\xBB 1";
    std::string dir2 = staging_dir + "\\stage caf\xC3\xA9 \xCE\xBB 2";
    check_true(create_dir_utf8(staging_dir) && create_dir_utf8(dir1) && create_dir_utf8(dir2),
               "FRESH_UNICODE_REUSE", "create two Unicode + spaces staging directories");

    std::string staged_css = dir1 + "\\bundle.lpcss";
    std::string gen1_canon = dir1 + "\\gen1.lpdev.dll";
    std::string gen2_canon = dir2 + "\\gen2.lpdev.dll";
    check_true(copy_file_utf8(css_src, staged_css) &&
                   copy_file_utf8(init_shared_src, dir1 + "\\libInit_shared.dll") &&
                   copy_file_utf8(gen1_src, gen1_canon) &&
                   copy_file_utf8(init_shared_src, dir2 + "\\libInit_shared.dll") &&
                   copy_file_utf8(gen2_src, gen2_canon),
               "FRESH_UNICODE_REUSE", "stage Gen1, Gen2, and pinned libInit_shared.dll in both Unicode + spaces directories");

    /* Fresh load via mixed forward/backslash + dot-dot + Unicode + spaces path */
    std::string gen1_mixed = staging_dir + "/stage caf\xC3\xA9 \xCE\xBB 1/../stage caf\xC3\xA9 \xCE\xBB 1\\gen1.lpdev.dll";
    HRESULT hr_com = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    bool com_inited = SUCCEEDED(hr_com);
    check_true(lakeport_register_native_view("win32-probe", probe_nv_create, nullptr, nullptr, nullptr),
               "FRESH_UNICODE_REUSE", "register win32-probe native view");

    char err[512] = {};
    LpDevModule init_mod = {};
    bool loaded1 = lpw_dev_load_module_checked(gen1_mixed.c_str(), &init_mod, err, sizeof(err));
    if (!loaded1) fprintf(stderr, "DIAG [FRESH_UNICODE_REUSE] gen1 load err='%s'\n", err);
    HMODULE rt1 = GetModuleHandleW(L"libInit_shared.dll");
    check_true(loaded1 && rt1 != nullptr,
               "FRESH_UNICODE_REUSE", "fresh checked load of compiled-Lean Gen1 from Unicode/spaces/mixed-slash path mapped pinned libInit_shared.dll");

    HostApp *app = (HostApp *)calloc(1, sizeof(HostApp));
    check_true(app != nullptr && host_dev_attach_initial_module(app, &init_mod, gen1_canon.c_str()),
               "FRESH_UNICODE_REUSE", "attach Gen1 to isolated worker slot 0");
    app->cfg.width = 900;
    app->cfg.height = 700;
    app->cfg.title = exact_copy("Lakeport Fresh Unicode Reuse");
    app->cfg.app_name = exact_copy("lakeport-win-unicode-reuse");
    app->cfg.css_path = exact_copy(staged_css.c_str());
    app->cfg.public_cap = 262144u;
    app->cfg.held_cap = 262144u;
    app->cfg.epoch = {42u, 1u, 1u};
    app->epoch = app->cfg.epoch;
    app->pub_cap = app->cfg.public_cap;
    app->held_cap = app->cfg.held_cap;
    app->inter = {-1, -1, -1, -1, -1, nullptr, 0, 0};

    const LpDevRuntimeApi *api = host_api(app);
    app->runtime_handle = api->open();
    check_true(app->runtime_handle != 0 &&
                   api->reserve(app->runtime_handle, 65536u, app->pub_cap, app->held_cap) == LP_OK &&
                   api->init(app->runtime_handle) == LP_OK,
               "FRESH_UNICODE_REUSE", "open/reserve/init Gen1");
    check_true(SUCCEEDED(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, &app->d2d)) && app->d2d != nullptr,
               "FRESH_UNICODE_REUSE", "D2D1CreateFactory");
    lp_mirror_init(&app->mirror);
    app->measurer = lp_measurer_create(1.0f, 1.0f);
    {
        size_t css_len = 0;
        uint8_t *css_bytes = lpw_read_file(staged_css.c_str(), &css_len);
        LpNativeError serr = {};
        bool ok = css_bytes && lp_native_stylesheet_parse(css_bytes, css_len, &app->styles, &serr) == LP_NATIVE_READY;
        free(css_bytes);
        check_true(ok, "FRESH_UNICODE_REUSE", "parse bundle.lpcss");
        app->has_sheet = true;
    }
    {
        LpNativeHostCallbacks cbs = lp_measurer_dwrite_callbacks(app->measurer);
        LpNativeError eerr = {};
        check_true(lp_native_engine_create(&cbs, &app->engine, &eerr) == LP_NATIVE_READY,
                   "FRESH_UNICODE_REUSE", "lp_native_engine_create");
    }
    app->vp = {900.0f, 700.0f, 1.0f, 1.0f};
    update_media_environment(app);
    check_true(host_send_initialize(app) && !app->terminal, "FRESH_UNICODE_REUSE", "Gen1 initialize");
    host_process_queued_work(app, false);
    host_relayout(app);

    HINSTANCE hinst = GetModuleHandleW(nullptr);
    WNDCLASSEXW wc = {};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = wnd_proc;
    wc.hInstance = hinst;
    wc.lpszClassName = L"LakeportFreshUnicodeReuseWindow";
    RegisterClassExW(&wc);
    app->dpi = 96;
    app->scale = 1.0f;
    app->next_timer_id = FIRST_DYNAMIC_TIMER_ID;
    HWND hwnd = CreateWindowExW(0, wc.lpszClassName, L"FreshUnicodeReuse", WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN,
                                CW_USEDEFAULT, CW_USEDEFAULT, 900, 700, nullptr, nullptr, hinst, app);
    check_true(hwnd != nullptr && app->hwnd == hwnd, "FRESH_UNICODE_REUSE", "create Win32 HWND");

    check_true(click_element_by_id(app, "btn-toggle-nv") && click_element_by_id(app, "btn-inc"),
               "FRESH_UNICODE_REUSE", "unmount native-view and increment Gen1 counter 0->1");
    check_true(current_banner_text(app).find("GEN1 c=1 ") != std::string::npos,
               "FRESH_UNICODE_REUSE", "verify Gen1 banner GEN1 c=1");

    /* Swap to Gen2 in SECOND Unicode + spaces + mixed-slash directory while reusing verified pinned libInit_shared.dll from dir1 */
    std::string gen2_mixed = staging_dir + "/stage caf\xC3\xA9 \xCE\xBB 2/../stage caf\xC3\xA9 \xCE\xBB 2\\gen2.lpdev.dll";
    memset(err, 0, sizeof(err));
    bool swapped = host_admit_module_styled(app, gen2_mixed.c_str(), app->styles, err, sizeof(err));
    if (!swapped) fprintf(stderr, "DIAG [FRESH_UNICODE_REUSE] gen2 swap err='%s'\n", err);
    HMODULE rt2 = GetModuleHandleW(L"libInit_shared.dll");
    check_true(swapped && rt2 == rt1 && app->epoch.reload == 2u,
               "FRESH_UNICODE_REUSE", "swapped to Gen2 in second Unicode/spaces/mixed-slash dir reusing verified pinned libInit_shared.dll");
    check_true(!is_module_mapped_utf8(gen1_canon) && delete_file_utf8(gen1_canon) && dev_pinned_module_count == 0,
               "FRESH_UNICODE_REUSE", "retired Gen1 unmapped by FreeLibrary and immediately deleted (pinned=0)");
    check_true(click_element_by_id(app, "btn-inc") && current_banner_text(app).find("GEN2 c=3 ") != std::string::npos,
               "FRESH_UNICODE_REUSE", "live Gen2 executes compiled-Lean +2 transition (GEN2 c=3)");

    DestroyWindow(hwnd);
    host_cleanup(app);
    free(app);
    lakeport_clear_registered_plugins();
    if (com_inited) CoUninitialize();

    fprintf(stdout, "PASS [LOADER_IDENTITY_FRESH_UNICODE_REUSE] checks=%d pid=%lu\n",
            g_checks, (unsigned long)GetCurrentProcessId());
    fflush(stdout);
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 7) {
        fprintf(stderr,
                "usage: win32_hmr_loader_identity_probe.exe <wrong-preloaded|fresh-unicode-and-reuse> "
                "<bundle.lpcss> <gen1.lpdev.dll> <gen2.lpdev.dll> <neg_dir> <staging_dir>\n");
        return 2;
    }
    const std::string mode = argv[1];
    if (mode == "wrong-preloaded") {
        return run_wrong_preloaded_mode(argv[2], argv[4], argv[5], argv[6]);
    }
    if (mode == "fresh-unicode-and-reuse") {
        return run_fresh_unicode_and_reuse_mode(argv[2], argv[3], argv[4], argv[6]);
    }
    fprintf(stderr, "unknown mode: %s\n", mode.c_str());
    return 2;
}
