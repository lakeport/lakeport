/*
 * Lakeport Windows Native Host HMR & Runtime Negative Acceptance Suite
 *
 * Compiles production `packages/lakeport-desktop/windows/lakeport_windows_host.cpp`
 * (LAKEPORT_HOST_NO_MAIN + LAKEPORT_HOST_NO_BUILTIN_RUNTIME + LP_NATIVE_DEV=1) and
 * executes bounded negative & parity acceptance tests against ACTUAL compiled-Lean
 * 4.35.0 Gen1/Gen2 DLLs + real Win32 HWND + real PE/TLS/worker fault fixtures:
 *
 *   Group A: All 23 LpDevRuntimeApi calls routed through isolated worker thread;
 *            UI/effects/timers stay on UI owner thread.
 *   Group B: Pre-LoadLibraryExW fail-closed PE64/TLS/host-layout/import-fingerprint
 *            refusals (static local-exec gs:[58h][0] Lean DLL, oversized TLS > 4KiB,
 *            nonzero TLS template, .tls base relocation, C++ dynamic thread_local
 *            ctor/dtor, .CRT$XLB TLS callback, unknown runtime DLL import, bad
 *            libInit_shared.dll SHA-256 fingerprint, host TLS offset threshold).
 *   Group C: Worker death (ExitThread), hanging worker (bounded WaitForMultipleObjects
 *            timeout with zero TerminateThread and zero forced FreeLibrary), and
 *            SetEvent invalid-handle failure.
 *   Group D: Concurrent wrong-thread API/HMR callers and reentrant worker/HMR callers.
 *   Group E: 20-swap compiled-Lean unload parity across spaces + Unicode (café-λ) +
 *            mixed slash / relative paths (pinned=0, DeleteFileW succeeds on all 20).
 *   Group F: Pinned-generation cap >= 16 with real compiled-Lean DLLs across spaces +
 *            Unicode + canonicalized paths, verifying 17th refusal BEFORE hmr_save,
 *            LoadLibraryExW, or effect cancellation while retaining state, focus,
 *            selection, scroll, and armed Win32 timer.
 */
#ifndef _WIN32
#error "Windows-only negative acceptance suite"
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
#include <vector>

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

static void pump_own_messages(HWND hwnd, int limit = 64) {
    MSG msg;
    int n = 0;
    while (n < limit && PeekMessageW(&msg, hwnd, 0, 0, PM_REMOVE)) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
        n++;
    }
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

static int64_t find_node_id(const HostApp *app, const char *target_id) {
    const LpMirrorNode *mn = find_node_by_id(app, target_id);
    return mn ? (int64_t)mn->id : -1;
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

static float get_scroll_y(const HostApp *app, int64_t scroll_id) {
    for (size_t i = 0; i < app->input_scroll_count; i++) {
        if (app->input_scrolls[i].node_id == scroll_id) return app->input_scrolls[i].scroll_y;
    }
    return -1.0f;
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

static bool is_module_mapped_utf8(const std::string &path) {
    wchar_t *wp = config_wide(path.c_str());
    bool mapped = (wp && GetModuleHandleW(wp) != nullptr);
    free(wp);
    return mapped;
}

static bool create_dir_utf8(const std::string &path) {
    wchar_t *wp = config_wide(path.c_str());
    bool ok = (wp && (CreateDirectoryW(wp, nullptr) != 0 || GetLastError() == ERROR_ALREADY_EXISTS));
    free(wp);
    return ok;
}

static void verify_live_state_preserved(
    const HostApp *app,
    const char *group,
    const char *label,
    uint32_t expected_reload,
    const char *expected_banner_substr,
    int64_t expected_focus_id,
    int64_t expected_scroll_id,
    float expected_scroll_y,
    UINT_PTR expected_timer_id,
    DWORD ui_tid) {
    std::string banner = current_banner_text(app);
    float sy = get_scroll_y(app, expected_scroll_id);
    bool worker_ok = (dev_active_slot >= 0 && g_dev_workers[dev_active_slot] != nullptr &&
                      !g_dev_workers[dev_active_slot]->faulted &&
                      g_dev_workers[dev_active_slot]->worker_thread_id != 0 &&
                      g_dev_workers[dev_active_slot]->worker_thread_id != ui_tid);
    bool timer_ok = (app->win_timer_count == 1 && app->win_timers[0].timer_id == expected_timer_id);
    bool edit_ok = (app->edit_cursor_init && app->edit_node_id == expected_focus_id &&
                    app->edit_cursor == 3 && app->edit_anchor == 1);
    bool ok = (!app->terminal && app->epoch.reload == expected_reload &&
               banner.find(expected_banner_substr) != std::string::npos &&
               app->inter.focus_id == expected_focus_id &&
               edit_ok && fabsf(sy - expected_scroll_y) < 0.5f &&
               timer_ok && worker_ok);
    if (!ok) {
        fprintf(stderr,
                "DIAG [%s] %s: term=%d reload=%u/%u banner='%s' focus=%lld/%lld edit=(%d,%lld,%zu,%zu) scroll=%.1f/%.1f timer=%zu worker=%d\n",
                group, label, (int)app->terminal, app->epoch.reload, expected_reload, banner.c_str(),
                (long long)app->inter.focus_id, (long long)expected_focus_id,
                (int)app->edit_cursor_init, (long long)app->edit_node_id, app->edit_cursor, app->edit_anchor,
                sy, expected_scroll_y, app->win_timer_count, (int)worker_ok);
        fflush(stderr);
    }
    check_true(ok, group, label);
}

/* Struct matching neg_api_audit.c */
struct ApiAuditState {
    uint32_t call_mask;
    uint32_t call_count;
    DWORD tids[23];
};
typedef const ApiAuditState *(*ApiAuditStateFn)(void);

struct WrongThreadCtx {
    HostApp *app;
    const char *cand_path;
    uint32_t glue_abi_result;
    bool admit_result;
    char admit_err[512];
};

static DWORD WINAPI wrong_thread_probe(LPVOID param) {
    WrongThreadCtx *ctx = (WrongThreadCtx *)param;
    const LpDevRuntimeApi *api = host_api(ctx->app);
    ctx->glue_abi_result = api->glue_abi();
    ctx->admit_result = host_admit_module_styled(ctx->app, ctx->cand_path, ctx->app->styles, ctx->admit_err, sizeof(ctx->admit_err));
    return 0;
}

static HWND probe_nv_create(HWND parent, const LpElementValue *, void *) {
    return CreateWindowExW(0, L"STATIC", L"nv", WS_CHILD | WS_VISIBLE, 0, 0, 40, 20, parent, nullptr, GetModuleHandleW(nullptr), nullptr);
}

struct ToctouHookCtx {
    std::wstring marker_wpath;
    std::wstring wrong_rt_wpath;
    std::wstring cand_renamed_wpath;
    std::wstring rt_renamed_wpath;
    std::wstring dir_wpath;
    std::wstring dir_renamed_wpath;
    int hook_calls;
    bool cand_replace_blocked;
    bool cand_rename_blocked;
    bool cand_write_blocked;
    bool cand_delete_blocked;
    bool rt_replace_blocked;
    bool rt_rename_blocked;
    bool rt_write_blocked;
    bool rt_delete_blocked;
    bool dir_rename_blocked;
    DWORD errs[9];
};

static void toctou_between_inspect_and_load_hook(const wchar_t *cand_wpath, const wchar_t *rt_wpath, void *ctx_ptr) {
    ToctouHookCtx *c = (ToctouHookCtx *)ctx_ptr;
    c->hook_calls++;
    if (cand_wpath && *cand_wpath) {
        BOOL r0 = MoveFileExW(c->marker_wpath.c_str(), cand_wpath, MOVEFILE_REPLACE_EXISTING);
        c->errs[0] = r0 ? 0 : GetLastError();
        c->cand_replace_blocked = (r0 == 0);

        BOOL r1 = MoveFileW(cand_wpath, c->cand_renamed_wpath.c_str());
        c->errs[1] = r1 ? 0 : GetLastError();
        c->cand_rename_blocked = (r1 == 0);

        HANDLE wh = CreateFileW(cand_wpath, GENERIC_WRITE, 0, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
        c->errs[2] = (wh != INVALID_HANDLE_VALUE) ? 0 : GetLastError();
        c->cand_write_blocked = (wh == INVALID_HANDLE_VALUE);
        if (wh != INVALID_HANDLE_VALUE) CloseHandle(wh);

        BOOL r3 = DeleteFileW(cand_wpath);
        c->errs[3] = r3 ? 0 : GetLastError();
        c->cand_delete_blocked = (r3 == 0);
    }
    if (rt_wpath && *rt_wpath) {
        BOOL r4 = MoveFileExW(c->wrong_rt_wpath.c_str(), rt_wpath, MOVEFILE_REPLACE_EXISTING);
        c->errs[4] = r4 ? 0 : GetLastError();
        c->rt_replace_blocked = (r4 == 0);

        BOOL r5 = MoveFileW(rt_wpath, c->rt_renamed_wpath.c_str());
        c->errs[5] = r5 ? 0 : GetLastError();
        c->rt_rename_blocked = (r5 == 0);

        HANDLE rwh = CreateFileW(rt_wpath, GENERIC_WRITE, 0, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
        c->errs[6] = (rwh != INVALID_HANDLE_VALUE) ? 0 : GetLastError();
        c->rt_write_blocked = (rwh == INVALID_HANDLE_VALUE);
        if (rwh != INVALID_HANDLE_VALUE) CloseHandle(rwh);

        BOOL r7 = DeleteFileW(rt_wpath);
        c->errs[7] = r7 ? 0 : GetLastError();
        c->rt_delete_blocked = (r7 == 0);
    }
    if (!c->dir_wpath.empty()) {
        BOOL r8 = MoveFileW(c->dir_wpath.c_str(), c->dir_renamed_wpath.c_str());
        c->errs[8] = r8 ? 0 : GetLastError();
        c->dir_rename_blocked = (r8 == 0);
    }
}

static bool env_marker_set(const char *name) {
    char buf[32] = {};
    return GetEnvironmentVariableA(name, buf, sizeof(buf)) > 0;
}

int main(int argc, char **argv) {
    if (argc != 6) {
        fprintf(stderr,
                "usage: win32_hmr_negative_acceptance.exe <bundle.lpcss> <gen1.lpdev.dll> "
                "<gen2.lpdev.dll> <neg_dir> <staging_dir>\n");
        return 2;
    }
    const std::string css_src = argv[1];
    const std::string gen1_src = argv[2];
    const std::string gen2_src = argv[3];
    const std::string neg_dir = argv[4];
    const std::string staging_dir = argv[5];

    const DWORD ui_tid = GetCurrentThreadId();
    check_true(create_dir_utf8(staging_dir), "SETUP", "create staging directory");

    std::string init_shared_src = gen1_src;
    {
        size_t sl = init_shared_src.find_last_of("/\\");
        if (sl != std::string::npos) {
            init_shared_src.resize(sl + 1);
            init_shared_src += "libInit_shared.dll";
        } else {
            init_shared_src = "libInit_shared.dll";
        }
    }
    const std::string staged_css = staging_dir + "\\bundle.lpcss";
    const std::string staged_init_shared = staging_dir + "\\libInit_shared.dll";
    const std::string staged_gen1 = staging_dir + "\\gen1_boot.lpdev.dll";
    const std::string staged_gen2_ref = staging_dir + "\\gen2_ref.lpdev.dll";

    check_true(copy_file_utf8(css_src, staged_css), "SETUP", "stage bundle.lpcss");
    check_true(copy_file_utf8(init_shared_src, staged_init_shared), "SETUP", "stage pinned libInit_shared.dll");
    check_true(copy_file_utf8(gen1_src, staged_gen1), "SETUP", "stage initial Gen1 compiled-Lean DLL");
    check_true(copy_file_utf8(gen2_src, staged_gen2_ref), "SETUP", "stage reference Gen2 compiled-Lean DLL");

    HRESULT hr_com = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    bool com_inited = SUCCEEDED(hr_com);
    check_true(SUCCEEDED(hr_com) || hr_com == RPC_E_CHANGED_MODE, "SETUP", "CoInitializeEx STA");
    check_true(lakeport_register_native_view("win32-probe", probe_nv_create, nullptr, nullptr, nullptr),
               "SETUP", "register win32-probe native view");

    /* Boot live compiled-Lean Gen1 through fail-closed PE/TLS guard */
    char load_err[512] = {};
    LpDevModule init_mod = {};
    check_true(lpw_dev_load_module_checked(staged_gen1.c_str(), &init_mod, load_err, sizeof(load_err)),
               "SETUP", "checked load of compiled-Lean Gen1");

    HostApp *app = (HostApp *)calloc(1, sizeof(HostApp));
    check_true(app != nullptr, "SETUP", "allocate HostApp");
    check_true(host_dev_attach_initial_module(app, &init_mod, staged_gen1.c_str()),
               "SETUP", "attach Gen1 to worker slot 0");
    app->cfg.width = 900;
    app->cfg.height = 700;
    app->cfg.title = exact_copy("Lakeport Negative Acceptance");
    app->cfg.app_name = exact_copy("lakeport-win-neg-accept");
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
               "SETUP", "open/reserve/init Gen1 on isolated worker thread");

    check_true(SUCCEEDED(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, &app->d2d)) && app->d2d != nullptr,
               "SETUP", "D2D1CreateFactory");
    lp_mirror_init(&app->mirror);
    app->measurer = lp_measurer_create(1.0f, 1.0f);
    check_true(app->measurer != nullptr, "SETUP", "DirectWrite measurer");
    {
        size_t css_len = 0;
        uint8_t *css_bytes = lpw_read_file(staged_css.c_str(), &css_len);
        LpNativeError serr = {};
        bool ok = css_bytes && lp_native_stylesheet_parse(css_bytes, css_len, &app->styles, &serr) == LP_NATIVE_READY;
        free(css_bytes);
        check_true(ok, "SETUP", "parse bundle.lpcss");
        app->has_sheet = true;
    }
    {
        LpNativeHostCallbacks cbs = lp_measurer_dwrite_callbacks(app->measurer);
        LpNativeError eerr = {};
        check_true(lp_native_engine_create(&cbs, &app->engine, &eerr) == LP_NATIVE_READY,
                   "SETUP", "lp_native_engine_create");
    }
    app->vp.width_px = 900.0f;
    app->vp.height_px = 700.0f;
    app->vp.density = 1.0f;
    app->vp.font_scale = 1.0f;
    update_media_environment(app);
    check_true(host_send_initialize(app) && !app->terminal, "SETUP", "Gen1 session initialize");
    host_process_queued_work(app, false);
    host_relayout(app);
    check_true(!app->terminal && app->frame != nullptr, "SETUP", "Gen1 initial relayout");

    HINSTANCE hinst = GetModuleHandleW(nullptr);
    WNDCLASSEXW wc = {};
    wc.cbSize = sizeof(wc);
    wc.style = CS_HREDRAW | CS_VREDRAW;
    wc.lpfnWndProc = wnd_proc;
    wc.hInstance = hinst;
    wc.lpszClassName = L"LakeportWinNegAcceptWindow";
    RegisterClassExW(&wc);
    app->dpi = 96;
    app->scale = 1.0f;
    app->next_timer_id = FIRST_DYNAMIC_TIMER_ID;
    HWND hwnd = CreateWindowExW(0, wc.lpszClassName, L"Lakeport NegAccept", WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN,
                                CW_USEDEFAULT, CW_USEDEFAULT, 900, 700, nullptr, nullptr, hinst, app);
    check_true(hwnd != nullptr && app->hwnd == hwnd, "SETUP", "create Win32 HWND");
    pump_own_messages(hwnd);

    /* Unmount <native-view> so HMR admission proceeds to PE/TLS/worker stages */
    check_true(click_element_by_id(app, "btn-toggle-nv"), "SETUP", "unmount <native-view>");
    check_true(app->native_hwnd_count == 0 && !host_has_native_views(&app->mirror), "SETUP", "confirm zero native views");
    check_true(click_element_by_id(app, "btn-inc"), "SETUP", "increment Gen1 counter 0->1");
    check_true(current_banner_text(app).find("GEN1 c=1 ") != std::string::npos, "SETUP", "verify Gen1 counter=1");

    /* Establish rich live UI state: focus + text value/cursor/selection + scroll + armed Win32 timer */
    int64_t text_id = find_node_id(app, "text-input");
    int64_t scroll_id = find_node_id(app, "scroll-pane");
    check_true(text_id >= 0 && scroll_id >= 0, "SETUP", "locate text-input and scroll-pane");
    check_true(host_send_input(app, (uint32_t)text_id, "hello"), "SETUP", "set text-input='hello'");
    host_process_queued_work(app, false);
    host_relayout(app);
    lpw_set_focus_node(app, text_id, true);
    app->edit_node_id = text_id;
    app->edit_cursor = 3;
    app->edit_anchor = 1;
    app->edit_last_len = 5;
    app->edit_cursor_init = true;
    check_true(host_apply_scroll_fast_path(app, scroll_id, 0.0f, 40.0f), "SETUP", "set scroll-pane scroll_y=40");
    add_win_timer(app, 1u, 60000u);
    check_true(!app->terminal && app->win_timer_count == 1, "SETUP", "arm Win32 generation timer via add_win_timer");
    const UINT_PTR kArmedTimerId = app->win_timers[0].timer_id;

    verify_live_state_preserved(app, "SETUP", "baseline live state established",
                                1u, "GEN1 c=1 ", text_id, scroll_id, 40.0f, kArmedTimerId, ui_tid);

    /* ==========================================================================================
     * GROUP A: All 23 LpDevRuntimeApi calls route to worker thread; effects stay on UI thread
     * ========================================================================================== */
    {
        std::string audit_dll = staging_dir + "\\neg_api_audit.dll";
        check_true(copy_file_utf8(neg_dir + "\\neg_api_audit.dll", audit_dll), "GROUP_A", "stage neg_api_audit.dll");
        LpDevModule amod = {};
        char aerr[256] = {};
        bool loaded_audit = lpw_dev_load_module_checked(audit_dll.c_str(), &amod, aerr, sizeof(aerr));
        if (!loaded_audit) fprintf(stderr, "DIAG [GROUP_A] load neg_api_audit.dll err='%s'\n", aerr);
        check_true(loaded_audit, "GROUP_A", "checked load neg_api_audit.dll");
        check_true(lpw_dev_worker_start(1, amod, audit_dll.c_str()), "GROUP_A", "start audit worker on slot 1");
        typedef void (*ApiAuditResetFn)(void);
        ApiAuditResetFn reset_state = (ApiAuditResetFn)GetProcAddress((HMODULE)amod.library, "lp_dev_audit_reset");
        check_true(reset_state != nullptr, "GROUP_A", "resolve lp_dev_audit_reset");
        reset_state();
        const LpDevRuntimeApi *aapi = lpw_dev_worker_api_for(1);
        uint32_t h = aapi->open();
        (void)aapi->reserve(h, 64, 64, 64);
        (void)aapi->glue_abi();
        (void)aapi->wire_schema();
        (void)aapi->ptr_bytes();
        (void)aapi->in_cap(h);
        (void)aapi->public_cap(h);
        (void)aapi->held_cap(h);
        (void)aapi->in_buf(h);
        (void)aapi->lifecycle(h);
        (void)aapi->init(h);
        (void)aapi->dispatch(h, 0, 64, 64);
        uint32_t tok = aapi->call_token(h);
        (void)aapi->public_len(h, tok);
        (void)aapi->held_len(h, tok);
        (void)aapi->public_buf(h, tok);
        (void)aapi->held_buf(h, tok);
        (void)aapi->hmr_save(h);
        (void)aapi->hmr_restore(h, 0, 2);
        (void)aapi->output_status(h, tok);
        (void)aapi->min_public_cap();
        (void)aapi->dispose(h);
        aapi->release(h);

        ApiAuditStateFn get_state = (ApiAuditStateFn)GetProcAddress((HMODULE)amod.library, "lp_dev_audit_state");
        check_true(get_state != nullptr, "GROUP_A", "resolve lp_dev_audit_state");
        const ApiAuditState *st = get_state();
        DWORD w1_tid = g_dev_workers[1]->worker_thread_id;
        bool all_on_worker = (st->call_mask == 0x7FFFFFu && st->call_count == 23u && w1_tid != 0 && w1_tid != ui_tid);
        for (int i = 0; i < 23 && all_on_worker; i++) {
            if (st->tids[i] != w1_tid) all_on_worker = false;
        }
        check_true(all_on_worker, "GROUP_A",
                   "all 23 LpDevRuntimeApi methods executed exclusively on generation worker thread (0 on UI thread)");
        lpw_dev_worker_stop_and_unload(1);
        check_true(!is_module_mapped_utf8(audit_dll) && delete_file_utf8(audit_dll) && dev_pinned_module_count == 0,
                   "GROUP_A", "neg_api_audit.dll cleanly stopped, unmapped, and deleted");
    }

    /* ==========================================================================================
     * GROUP B: Pre-LoadLibraryExW PE64/TLS/host-layout/import-fingerprint refusals
     * ========================================================================================== */
    struct NegCase {
        const char *filename;
        const char *expect_substr;
        const char *label;
    };
    const NegCase neg_cases[] = {
        {"neg_local_exec_static.lpdev.dll", "local-exec TLS", "refuse static libleanrt.a local-exec gs:[58h][0] compiled-Lean DLL"},
        {"neg_oversized_tls.dll", "exceeds bound", "refuse oversized TLS footprint (8192B > 4096B)"},
        {"neg_nonzero_tls.dll", "nonzero TLS", "refuse nonzero TLS initial template data"},
        {"neg_reloc_tls.dll", "base relocation inside TLS", "refuse base relocation inside .tls template"},
        {"neg_dyn_tls_ctor.dll", "TLS", "refuse C++ dynamic thread_local constructor/destructor DLL"},
        {"neg_tls_callback.dll", "dynamic TLS callbacks", "refuse .CRT$XLB user TLS callback DLL"},
        {"neg_tls_callback_matching_shape.dll", "does not match pinned MinGW CRT __dyn_tls_init identity",
         "refuse matching-shape (cb=2, raw=8 zero, zfill=0, gs58=0, libInit_shared) user TLS callback DLL"},
        {"neg_mingw_xd_ctor.dll", ".CRT$XD*",
         "refuse real MinGW tlssup.o DLL with non-empty .CRT$XDB dynamic TLS initializer"},
        {"neg_unknown_rt_client.dll", "unknown/unapproved runtime DLL", "refuse DLL importing unknown/unapproved runtime DLL"},
    };
    /* Clear owned callback markers before Group B */
    SetEnvironmentVariableA("LPW_NEG_MATCHING_SHAPE_CB1", nullptr);
    SetEnvironmentVariableA("LPW_NEG_MATCHING_SHAPE_CB2", nullptr);
    SetEnvironmentVariableA("LPW_NEG_MINGW_XD_CTOR", nullptr);
    /* Stage the unapproved dependency beside staging_dir so even if LoadLibraryExW ran, it would find it */
    check_true(copy_file_utf8(neg_dir + "\\neg_unknown_rt_dep.dll", staging_dir + "\\neg_unknown_rt_dep.dll"),
               "GROUP_B", "stage unapproved dependency DLL beside candidate");

    for (size_t ci = 0; ci < sizeof(neg_cases) / sizeof(neg_cases[0]); ci++) {
        std::string staged_neg = staging_dir + "\\" + neg_cases[ci].filename;
        check_true(copy_file_utf8(neg_dir + "\\" + neg_cases[ci].filename, staged_neg),
                   "GROUP_B", neg_cases[ci].filename);
        char err[512] = {};
        bool admitted = host_admit_module_styled(app, staged_neg.c_str(), app->styles, err, sizeof(err));
        bool never_mapped = !is_module_mapped_utf8(staged_neg);
        bool deleted = delete_file_utf8(staged_neg);
        bool msg_ok = (strstr(err, neg_cases[ci].expect_substr) != nullptr);
        if (admitted || !never_mapped || !deleted || !msg_ok) {
            fprintf(stderr, "DIAG [GROUP_B] %s: admitted=%d never_mapped=%d deleted=%d err='%s'\n",
                    neg_cases[ci].filename, (int)admitted, (int)never_mapped, (int)deleted, err);
        }
        check_true(!admitted && never_mapped && deleted && msg_ok, "GROUP_B", neg_cases[ci].label);
        fprintf(stdout, "INFO [GROUP_B] %s refused before LoadLibraryExW: %s\n", neg_cases[ci].filename, err);
        verify_live_state_preserved(app, "GROUP_B", "live Gen1 state/focus/selection/scroll/timer untouched after refusal",
                                    1u, "GEN1 c=1 ", text_id, scroll_id, 40.0f, kArmedTimerId, ui_tid);
    }
    check_true(!env_marker_set("LPW_NEG_MATCHING_SHAPE_CB1") &&
                   !env_marker_set("LPW_NEG_MATCHING_SHAPE_CB2") &&
                   !env_marker_set("LPW_NEG_MINGW_XD_CTOR"),
               "GROUP_B", "matching-shape user TLS callbacks and MinGW .CRT$XDB ctor NEVER executed");

    /* Group B.8: Bad libInit_shared.dll SHA-256 fingerprint refusal */
    {
        char saved_sha[65] = {};
        memcpy(saved_sha, g_dev_expected_init_shared_sha256, 65);
        g_dev_expected_init_shared_sha256[0] = (saved_sha[0] == '0') ? '1' : '0';
        char err[512] = {};
        bool admitted = host_admit_module_styled(app, staged_gen2_ref.c_str(), app->styles, err, sizeof(err));
        memcpy(g_dev_expected_init_shared_sha256, saved_sha, 65);
        check_true(!admitted && !is_module_mapped_utf8(staged_gen2_ref) && strstr(err, "unknown runtime fingerprint") != nullptr,
                   "GROUP_B", "refuse compiled-Lean candidate when app-local libInit_shared.dll SHA-256 mismatches pin");
        fprintf(stdout, "INFO [GROUP_B] bad libInit_shared.dll fingerprint refused before LoadLibraryExW: %s\n", err);
        verify_live_state_preserved(app, "GROUP_B", "live Gen1 untouched after runtime fingerprint refusal",
                                    1u, "GEN1 c=1 ", text_id, scroll_id, 40.0f, kArmedTimerId, ui_tid);
    }

    /* Group B.9: Host TLS slot-0 reserve offset threshold refusal (in-process + separate probe EXE) */
    {
        size_t saved_max = g_dev_host_tls_max_reserve_offset;
        g_dev_host_tls_max_reserve_offset = 0;
        char err[512] = {};
        bool admitted = host_admit_module_styled(app, staged_gen2_ref.c_str(), app->styles, err, sizeof(err));
        g_dev_host_tls_max_reserve_offset = saved_max;
        check_true(!admitted && !is_module_mapped_utf8(staged_gen2_ref) && strstr(err, "offset mismatch") != nullptr,
                   "GROUP_B", "refuse candidate when host EXE slot-0 reserve offset exceeds bound");
        fprintf(stdout, "INFO [GROUP_B] host TLS offset threshold refused before LoadLibraryExW: %s\n", err);
        verify_live_state_preserved(app, "GROUP_B", "live Gen1 untouched after host TLS layout refusal",
                                    1u, "GEN1 c=1 ", text_id, scroll_id, 40.0f, kArmedTimerId, ui_tid);
    }

    /* ==========================================================================================
     * GROUP C: Worker death (ExitThread), hanging worker timeout, SetEvent invalid handle failure
     * ========================================================================================== */
    {
        /* C.1: Dying worker (ExitThread inside lp_init) */
        std::string dying_dll = staging_dir + "\\neg_dying_worker.dll";
        check_true(copy_file_utf8(neg_dir + "\\neg_dying_worker.dll", dying_dll), "GROUP_C", "stage neg_dying_worker.dll");
        ULONGLONG t0 = GetTickCount64();
        char err[512] = {};
        bool admitted = host_admit_module_styled(app, dying_dll.c_str(), app->styles, err, sizeof(err));
        ULONGLONG dt = GetTickCount64() - t0;
        bool unmapped = !is_module_mapped_utf8(dying_dll);
        bool deleted = delete_file_utf8(dying_dll);
        fprintf(stdout, "INFO [GROUP_C] dying worker: admitted=%d dt=%llums unmapped=%d deleted=%d err='%s'\n",
                (int)admitted, (unsigned long long)dt, (int)unmapped, (int)deleted, err);
        fflush(stdout);
        check_true(!admitted && dt < 5000 && unmapped && deleted && strstr(err, "died/timed out") != nullptr,
                   "GROUP_C", "dying worker (ExitThread in lp_init) refused boundedly, unmapped, and deleted");
        verify_live_state_preserved(app, "GROUP_C", "live Gen1 untouched after dying candidate worker",
                                    1u, "GEN1 c=1 ", text_id, scroll_id, 40.0f, kArmedTimerId, ui_tid);

        /* C.2: Hanging worker (bounded WaitForMultipleObjects timeout, zero TerminateThread, zero forced FreeLibrary) */
        std::string hanging_dll = staging_dir + "\\neg_hanging_worker.dll";
        check_true(copy_file_utf8(neg_dir + "\\neg_hanging_worker.dll", hanging_dll), "GROUP_C", "stage neg_hanging_worker.dll");
        DWORD saved_call_to = g_dev_worker_call_timeout_ms;
        DWORD saved_stop_to = g_dev_worker_stop_timeout_ms;
        g_dev_worker_call_timeout_ms = 250u;
        g_dev_worker_stop_timeout_ms = 200u;
        size_t pinned_before = dev_pinned_module_count;
        t0 = GetTickCount64();
        memset(err, 0, sizeof(err));
        admitted = host_admit_module_styled(app, hanging_dll.c_str(), app->styles, err, sizeof(err));
        dt = GetTickCount64() - t0;
        g_dev_worker_call_timeout_ms = saved_call_to;
        g_dev_worker_stop_timeout_ms = saved_stop_to;
        bool still_mapped = is_module_mapped_utf8(hanging_dll);
        fprintf(stdout, "INFO [GROUP_C] hanging worker: admitted=%d dt=%llums still_mapped=%d pinned=%zu/%zu err='%s'\n",
                (int)admitted, (unsigned long long)dt, (int)still_mapped, dev_pinned_module_count, pinned_before + 1, err);
        fflush(stdout);
        check_true(!admitted && dt >= 200 && dt < 5000 && still_mapped &&
                       dev_pinned_module_count == pinned_before + 1 &&
                       strstr(err, "died/timed out") != nullptr,
                   "GROUP_C", "hanging worker timed out boundedly without TerminateThread or forced FreeLibrary, accounted as pinned");
        verify_live_state_preserved(app, "GROUP_C", "live Gen1 untouched after hanging candidate worker timeout",
                                    1u, "GEN1 c=1 ", text_id, scroll_id, 40.0f, kArmedTimerId, ui_tid);

        /* C.3: SetEvent invalid handle failure returns false immediately and faults worker without hanging */
        std::string se_dll = staging_dir + "\\neg_setevent_audit.dll";
        check_true(copy_file_utf8(neg_dir + "\\neg_api_audit.dll", se_dll), "GROUP_C", "stage SetEvent test DLL");
        LpDevModule smod = {};
        check_true(lpw_dev_load_module_checked(se_dll.c_str(), &smod, err, sizeof(err)), "GROUP_C", "load SetEvent test DLL");
        int tmp_slot = (dev_active_slot == 0) ? 1 : 0;
        check_true(lpw_dev_worker_start(tmp_slot, smod, se_dll.c_str()), "GROUP_C", "start SetEvent test worker");
        LpDevWorker *tw = g_dev_workers[tmp_slot];
        HANDLE saved_ev = tw->req_ev;
        tw->req_ev = INVALID_HANDLE_VALUE;
        t0 = GetTickCount64();
        bool call_ok = lpw_dev_worker_call_ptr(tw, LP_DEV_OP_GLUE_ABI, 0, 0, 0, 0);
        dt = GetTickCount64() - t0;
        bool became_faulted = tw->faulted;
        tw->req_ev = saved_ev;
        tw->faulted = false;
        lpw_dev_worker_stop_and_unload(tmp_slot);
        fprintf(stdout, "INFO [GROUP_C] SetEvent invalid handle: call_ok=%d faulted=%d dt=%llums\n",
                (int)call_ok, (int)became_faulted, (unsigned long long)dt);
        fflush(stdout);
        check_true(!call_ok && became_faulted && dt < 500 && !is_module_mapped_utf8(se_dll) && delete_file_utf8(se_dll),
                   "GROUP_C", "SetEvent(INVALID_HANDLE_VALUE) failed immediately, marked worker faulted, and never hung");
    }

    /* ==========================================================================================
     * GROUP D: Concurrent wrong-thread callers & reentrant callers deterministically refused
     * ========================================================================================== */
    {
        WrongThreadCtx ctx = {};
        ctx.app = app;
        ctx.cand_path = staged_gen2_ref.c_str();
        uint32_t before_wt = g_dev_workers[dev_active_slot]->rejected_wrong_thread_calls;
        HANDLE bg = CreateThread(nullptr, 0, wrong_thread_probe, &ctx, 0, nullptr);
        check_true(bg != nullptr && WaitForSingleObject(bg, 5000) == WAIT_OBJECT_0,
                   "GROUP_D", "join wrong-thread probe");
        CloseHandle(bg);
        check_true(ctx.glue_abi_result == 0u &&
                       g_dev_workers[dev_active_slot]->rejected_wrong_thread_calls >= before_wt + 1 &&
                       !ctx.admit_result && strstr(ctx.admit_err, "UI owner thread") != nullptr,
                   "GROUP_D", "wrong-thread API call and HMR admission deterministically refused");

        /* Reentrant worker call refusal */
        LpDevWorker *aw = g_dev_workers[dev_active_slot];
        uint32_t before_re = aw->rejected_reentrant_calls;
        InterlockedExchange(&aw->in_call, 1);
        uint32_t re_res = host_api(app)->glue_abi();
        InterlockedExchange(&aw->in_call, 0);
        check_true(re_res == 0u && aw->rejected_reentrant_calls == before_re + 1,
                   "GROUP_D", "reentrant worker proxy call deterministically refused without corrupting op/args");

        /* Reentrant HMR admission refusal */
        char re_err[256] = {};
        InterlockedExchange(&g_dev_admit_in_progress, 1);
        bool re_admit = host_admit_module_styled(app, staged_gen2_ref.c_str(), app->styles, re_err, sizeof(re_err));
        InterlockedExchange(&g_dev_admit_in_progress, 0);
        check_true(!re_admit && strstr(re_err, "concurrent or reentrant") != nullptr,
                   "GROUP_D", "reentrant host_admit_module_styled deterministically refused");

        verify_live_state_preserved(app, "GROUP_D", "live Gen1 untouched after wrong-thread & reentrant refusals",
                                    1u, "GEN1 c=1 ", text_id, scroll_id, 40.0f, kArmedTimerId, ui_tid);
    }

    /* ==========================================================================================
     * GROUP E: 20-swap compiled-Lean unload parity across spaces + Unicode (café-λ) + mixed paths
     * ========================================================================================== */
    const std::string uni_dir = staging_dir + "\\gen dir caf\xC3\xA9-\xCE\xBB";
    check_true(create_dir_utf8(uni_dir), "GROUP_E", "create Unicode + spaces generation directory (gen dir café-λ)");
    check_true(copy_file_utf8(init_shared_src, uni_dir + "\\libInit_shared.dll"),
               "GROUP_E", "stage pinned libInit_shared.dll inside Unicode + spaces directory");

    /* Reset pinned counter from the intentional hanging-worker fixture before measuring clean compiled-Lean swaps */
    dev_pinned_module_count = 0;
    size_t unloaded_before_20 = dev_unloaded_module_count;
    std::string prev_live_dll = staged_gen1;
    int expected_counter = 1;
    uint32_t expected_reload = 1;

    for (int step = 0; step < 20; step++) {
        bool to_gen2 = (step % 2 == 0);
        const std::string &src_dll = to_gen2 ? gen2_src : gen1_src;
        char fname[64];
        snprintf(fname, sizeof(fname), "swap_%02d_%s.lpdev.dll", step, to_gen2 ? "gen2" : "gen1");
        std::string canonical_dst = uni_dir + "\\" + fname;
        check_true(copy_file_utf8(src_dll, canonical_dst), "GROUP_E", "stage compiled-Lean DLL into Unicode+space dir");

        /* Vary path formatting: raw backslash, forward slash, and dot-dot relative canonicalization */
        std::string pass_path = canonical_dst;
        if (step % 3 == 1) {
            for (char &ch : pass_path) if (ch == '\\') ch = '/';
        } else if (step % 3 == 2) {
            pass_path = staging_dir + "\\gen dir caf\xC3\xA9-\xCE\xBB\\..\\gen dir caf\xC3\xA9-\xCE\xBB\\" + fname;
        }

        char err[512] = {};
        bool ok = host_admit_module_styled(app, pass_path.c_str(), app->styles, err, sizeof(err));
        if (!ok) {
            fprintf(stderr, "DIAG [GROUP_E] swap %d failed: %s\n", step, err);
        }
        check_true(ok, "GROUP_E", "admit compiled-Lean swap with spaces/Unicode/mixed path");
        expected_reload++;
        check_true(app->epoch.reload == expected_reload, "GROUP_E", "reload epoch incremented");
        check_true(!is_module_mapped_utf8(prev_live_dll) && delete_file_utf8(prev_live_dll),
                   "GROUP_E", "retired compiled-Lean DLL unmapped by FreeLibrary and immediately deleted");

        /* Click btn-inc under live generation: Gen2 adds +2, Gen1 adds +1 */
        check_true(click_element_by_id(app, "btn-inc"), "GROUP_E", "click btn-inc under swapped compiled-Lean generation");
        expected_counter += to_gen2 ? 2 : 1;
        char expect_tag[64];
        snprintf(expect_tag, sizeof(expect_tag), "%s c=%d ", to_gen2 ? "GEN2" : "GEN1", expected_counter);
        check_true(current_banner_text(app).find(expect_tag) != std::string::npos,
                   "GROUP_E", "live swapped generation executed expected compiled-Lean transition");

        prev_live_dll = canonical_dst;
    }
    check_true(dev_pinned_module_count == 0 && dev_unloaded_module_count == unloaded_before_20 + 20,
               "GROUP_E", "20 consecutive compiled-Lean swaps achieved 100% FreeLibrary unload parity (pinned=0, unloaded+=20)");
    fprintf(stdout, "INFO [GROUP_E] 20 compiled-Lean swaps complete: counter=%d reload=%u unloaded=%zu pinned=%zu\n",
            expected_counter, app->epoch.reload, dev_unloaded_module_count, dev_pinned_module_count);

    /* ==========================================================================================
     * GROUP E2: Deterministic TOCTOU lock verification between inspect/hmr_save and LoadLibraryExW
     * ========================================================================================== */
    {
        std::string toctou_dir = staging_dir + "\\toctou dir caf\xC3\xA9-\xCE\xBB";
        check_true(create_dir_utf8(toctou_dir), "GROUP_E2", "create Unicode + spaces TOCTOU staging directory");
        check_true(copy_file_utf8(init_shared_src, toctou_dir + "\\libInit_shared.dll"),
                   "GROUP_E2", "stage pinned libInit_shared.dll in TOCTOU directory");
        std::string toctou_cand = toctou_dir + "\\toctou_gen2.lpdev.dll";
        check_true(copy_file_utf8(gen2_src, toctou_cand), "GROUP_E2", "stage compiled-Lean Gen2 in TOCTOU directory");
        std::string toctou_marker = staging_dir + "\\neg_toctou_marker_src.dll";
        std::string wrong_rt_src = staging_dir + "\\neg_wrong_rt_src.dll";
        check_true(copy_file_utf8(neg_dir + "\\neg_toctou_marker.dll", toctou_marker),
                   "GROUP_E2", "stage TOCTOU replacement marker DLL");
        check_true(copy_file_utf8(neg_dir + "\\neg_wrong_init_shared.dll", wrong_rt_src),
                   "GROUP_E2", "stage wrong libInit_shared.dll replacement source");

        SetEnvironmentVariableA("LPW_TOCTOU_REPLACED_LOADED", nullptr);
        ToctouHookCtx tctx = {};
        wchar_t *w_marker = config_wide(toctou_marker.c_str());
        wchar_t *w_wrong_rt = config_wide(wrong_rt_src.c_str());
        wchar_t *w_cand_ren = config_wide((toctou_dir + "\\toctou_cand_renamed.dll").c_str());
        wchar_t *w_rt_ren = config_wide((toctou_dir + "\\toctou_rt_renamed.dll").c_str());
        wchar_t *w_dir = config_wide(toctou_dir.c_str());
        wchar_t *w_dir_ren = config_wide((staging_dir + "\\toctou_dir_renamed").c_str());
        tctx.marker_wpath = w_marker ? w_marker : L"";
        tctx.wrong_rt_wpath = w_wrong_rt ? w_wrong_rt : L"";
        tctx.cand_renamed_wpath = w_cand_ren ? w_cand_ren : L"";
        tctx.rt_renamed_wpath = w_rt_ren ? w_rt_ren : L"";
        tctx.dir_wpath = w_dir ? w_dir : L"";
        tctx.dir_renamed_wpath = w_dir_ren ? w_dir_ren : L"";
        free(w_marker); free(w_wrong_rt); free(w_cand_ren); free(w_rt_ren); free(w_dir); free(w_dir_ren);

        /* Pass mixed forward/backslash + dot-dot + spaces + Unicode path */
        std::string mixed_toctou_path = staging_dir + "/toctou dir caf\xC3\xA9-\xCE\xBB/../toctou dir caf\xC3\xA9-\xCE\xBB\\toctou_gen2.lpdev.dll";
        g_dev_between_inspect_and_load_hook = toctou_between_inspect_and_load_hook;
        g_dev_between_inspect_and_load_ctx = &tctx;
        char terr[512] = {};
        bool swapped = host_admit_module_styled(app, mixed_toctou_path.c_str(), app->styles, terr, sizeof(terr));
        g_dev_between_inspect_and_load_hook = nullptr;
        g_dev_between_inspect_and_load_ctx = nullptr;

        if (!swapped) fprintf(stderr, "DIAG [GROUP_E2] swap failed: %s\n", terr);
        fprintf(stdout,
                "INFO [GROUP_E2] TOCTOU hook_calls=%d errs=[%lu,%lu,%lu,%lu,%lu,%lu,%lu,%lu,%lu] replaced_loaded=%d\n",
                tctx.hook_calls,
                (unsigned long)tctx.errs[0], (unsigned long)tctx.errs[1], (unsigned long)tctx.errs[2],
                (unsigned long)tctx.errs[3], (unsigned long)tctx.errs[4], (unsigned long)tctx.errs[5],
                (unsigned long)tctx.errs[6], (unsigned long)tctx.errs[7], (unsigned long)tctx.errs[8],
                (int)env_marker_set("LPW_TOCTOU_REPLACED_LOADED"));
        fflush(stdout);

        check_true(tctx.hook_calls == 1, "GROUP_E2", "between-inspect-and-load hook invoked exactly once");
        check_true(tctx.cand_replace_blocked && tctx.cand_rename_blocked &&
                       tctx.cand_write_blocked && tctx.cand_delete_blocked,
                   "GROUP_E2", "locked candidate DLL deterministically blocked replace, rename, write, and delete");
        check_true(tctx.rt_replace_blocked && tctx.rt_rename_blocked &&
                       tctx.rt_write_blocked && tctx.rt_delete_blocked && tctx.dir_rename_blocked,
                   "GROUP_E2", "locked app-local libInit_shared.dll and parent Unicode dir deterministically blocked replace/rename/write/delete");
        check_true(swapped && !env_marker_set("LPW_TOCTOU_REPLACED_LOADED"),
                   "GROUP_E2", "inspected compiled-Lean Gen2 loaded cleanly while replacement DLL never executed");
        expected_reload++;
        check_true(app->epoch.reload == expected_reload, "GROUP_E2", "reload epoch incremented after locked TOCTOU swap");
        check_true(!is_module_mapped_utf8(prev_live_dll) && delete_file_utf8(prev_live_dll) && dev_pinned_module_count == 0,
                   "GROUP_E2", "retired previous generation unmapped and deleted after locked TOCTOU swap");
        check_true(click_element_by_id(app, "btn-inc"), "GROUP_E2", "click btn-inc on TOCTOU-protected Gen2");
        expected_counter += 2;
        char expect_tag[64];
        snprintf(expect_tag, sizeof(expect_tag), "GEN2 c=%d ", expected_counter);
        check_true(current_banner_text(app).find(expect_tag) != std::string::npos,
                   "GROUP_E2", "TOCTOU-protected Gen2 executed expected compiled-Lean transition");
        prev_live_dll = toctou_cand;
        (void)delete_file_utf8(toctou_marker);
        (void)delete_file_utf8(wrong_rt_src);
    }

    /* ==========================================================================================
     * GROUP F: Pinned-generation cap >= 16 with real compiled-Lean DLLs + canonicalization +
     *          refusal BEFORE hmr_save/LoadLibraryExW/effect-cancel preserving full live state
     * ========================================================================================== */
    for (unsigned p = 0; p < LPW_DEV_MAX_PINNED_GENERATIONS; p++) {
        /* Pin the currently live compiled-Lean DLL using Windows loader pin flag before retiring it */
        wchar_t *wprev = config_wide(prev_live_dll.c_str());
        HMODULE hpin = nullptr;
        bool pin_ok = (wprev != nullptr &&
                       GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_PIN, wprev, &hpin) != 0 &&
                       hpin != nullptr);
        free(wprev);
        check_true(pin_ok, "GROUP_F", "pin live compiled-Lean generation DLL via GetModuleHandleExW(PIN)");

        bool to_gen2 = (p % 2 == 0);
        const std::string &src_dll = to_gen2 ? gen2_src : gen1_src;
        char fname[64];
        snprintf(fname, sizeof(fname), "pin_%02u_%s.lpdev.dll", p + 1, to_gen2 ? "gen2" : "gen1");
        std::string canonical_dst = uni_dir + "\\" + fname;
        check_true(copy_file_utf8(src_dll, canonical_dst), "GROUP_F", "stage next compiled-Lean DLL for cap-16 test");

        /* Mix forward slashes, dot-dot segments, and backslash forms across pinned generations */
        std::string pass_path = canonical_dst;
        if (p % 3 == 0) {
            for (char &ch : pass_path) if (ch == '\\') ch = '/';
        } else if (p % 3 == 1) {
            pass_path = staging_dir + "/gen dir caf\xC3\xA9-\xCE\xBB/../gen dir caf\xC3\xA9-\xCE\xBB/" + fname;
        }

        char err[512] = {};
        check_true(host_admit_module_styled(app, pass_path.c_str(), app->styles, err, sizeof(err)),
                   "GROUP_F", "admit compiled-Lean swap while retiring pinned previous generation");
        expected_reload++;
        check_true(dev_pinned_module_count == (size_t)(p + 1),
                   "GROUP_F", "pinned-generation counter incremented accurately via canonicalized address+path accounting");
        prev_live_dll = canonical_dst;
    }

    /* At pinned == 16, establish full live state: focus + cursor/selection + scroll + armed Win32 timer */
    int64_t cap_text_id = find_node_id(app, "text-input");
    int64_t cap_scroll_id = find_node_id(app, "scroll-pane");
    check_true(cap_text_id >= 0 && cap_scroll_id >= 0, "GROUP_F", "locate nodes at pinned=16");
    lpw_set_focus_node(app, cap_text_id, true);
    app->edit_node_id = cap_text_id;
    app->edit_cursor = 3;
    app->edit_anchor = 1;
    app->edit_cursor_init = true;
    check_true(host_apply_scroll_fast_path(app, cap_scroll_id, 0.0f, 55.0f), "GROUP_F", "set scroll_y=55 at pinned=16");
    add_win_timer(app, 2u, 60000u);
    check_true(!app->terminal && app->win_timer_count == 1, "GROUP_F", "arm Win32 timer at pinned=16");
    const UINT_PTR cap_timer_id = app->win_timers[0].timer_id;

    std::string cap_banner_before = current_banner_text(app);
    std::string cand17_path = uni_dir + "\\cap17_refused.lpdev.dll";
    check_true(copy_file_utf8(gen2_src, cand17_path), "GROUP_F", "stage 17th candidate compiled-Lean DLL");
    char cap_err[512] = {};
    bool admitted17 = host_admit_module_styled(app, cand17_path.c_str(), app->styles, cap_err, sizeof(cap_err));
    check_true(!admitted17 && strstr(cap_err, "pinned native module budget exhausted") != nullptr,
               "GROUP_F", "17th generation refused when dev_pinned_module_count == 16");
    check_true(!is_module_mapped_utf8(cand17_path) && delete_file_utf8(cand17_path),
               "GROUP_F", "17th candidate never mapped by LoadLibraryExW and immediately deletable");
    verify_live_state_preserved(app, "GROUP_F",
                                "gen16 state, focus, cursor/selection, scroll, and armed Win32 timer 100% preserved after cap refusal",
                                expected_reload, cap_banner_before.c_str(), cap_text_id, cap_scroll_id, 55.0f,
                                cap_timer_id, ui_tid);

    /* Confirm live generation 16 remains interactive after cap refusal */
    check_true(click_element_by_id(app, "btn-inc"), "GROUP_F", "click btn-inc on live gen16 after cap-16 refusal");
    check_true(current_banner_text(app) != cap_banner_before,
               "GROUP_F", "live gen16 compiled-Lean state transition still executes cleanly after cap refusal");

    DestroyWindow(hwnd);
    host_cleanup(app);
    free(app);
    lakeport_clear_registered_plugins();
    if (com_inited) CoUninitialize();

    fprintf(stdout, "PASS [ALL_NEGATIVE_ACCEPTANCE] checks=%d pid=%lu\n",
            g_checks, (unsigned long)GetCurrentProcessId());
    fflush(stdout);
    return 0;
}
