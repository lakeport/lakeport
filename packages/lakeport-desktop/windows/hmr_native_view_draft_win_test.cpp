/* Live multi-generation Windows Win32 HWND + DirectWrite + PE64 DLL HMR test:
 *   1. Keyed <native-view> child HWND survives multi-gen HMR across numeric
 *      node_id shifts (14 -> 34 -> 64 -> 84) with zero DestroyWindow/recreate,
 *      live NativeValue props updates, CSS geometry sync, and stylesheet HMR.
 *   2. Half-typed UTF-8/CJK/astral-emoji single-line, multiline (CRLF<->LF),
 *      and password Win32 EDIT drafts + EM_GETSEL UTF-16 surrogate-safe
 *      selections survive both noCommit and committing replacements.
 *   3. Subclassed Win32 EDIT WM_IME_STARTCOMPOSITION defers HMR (both direct
 *      host_admit_module_styled and manifest host_dev_poll) and
 *      WM_IME_ENDCOMPOSITION auto-flushes the deferred generation.
 *   4. All 11 incompatible <native-view> and draft candidate cases fail closed,
 *      retaining the live generation, live HWNDs, and user drafts/selections,
 *      while FreeLibrary immediately unlocks every rejected & superseded DLL
 *      (verified via DeleteFileA + GetModuleHandleA == NULL). */
#ifndef _WIN32
#error "Windows-only test"
#endif

#define LP_NATIVE_DEV 1
#define LAKEPORT_MSVC_STL_RUNTIME 1
#define LAKEPORT_HOST_NO_BUILTIN_RUNTIME 1
#define LAKEPORT_HOST_NO_MAIN 1

#include "lakeport_windows_host.cpp"

#include <cassert>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

struct WinTestNativeViewState {
    int create_count = 0;
    int update_count = 0;
    HWND first_hwnd = nullptr;
    HWND last_hwnd = nullptr;
    std::string last_tag;
    std::string last_zoom;
};

static WinTestNativeViewState g_nv;

static void extract_nv_props(const LpElementValue *props) {
    if (!props || props->kind != LP_ELEMENT_VECTOR) return;
    for (size_t i = 0; i < props->as.vector.count; i++) {
        const LpElementValue *pair = lp_element_value_at(props, i);
        if (!pair || pair->kind != LP_ELEMENT_VECTOR || pair->as.vector.count != 2) continue;
        LpElementString k = {}, v = {};
        if (!lp_element_value_string(lp_element_value_at(pair, 0), &k) || !k.data) continue;
        const LpElementValue *val_box = lp_element_value_at(pair, 1);
        uint32_t tag = 99;
        if (!val_box || !lp_element_value_tag(lp_element_value_at(val_box, 0), &tag) || tag != 3u) continue;
        if (!lp_element_value_string(lp_element_value_at(val_box, 1), &v) || !v.data) continue;
        std::string key((const char *)k.data, k.length);
        std::string val((const char *)v.data, v.length);
        if (key == "tag") g_nv.last_tag = val;
        else if (key == "zoom") g_nv.last_zoom = val;
    }
}

static HWND test_nv_create_hwnd(HWND parent_hwnd, const LpElementValue *props, void * /*user_data*/) {
    g_nv.create_count++;
    extract_nv_props(props);
    HWND child = CreateWindowExW(
        0, L"STATIC", L"NV", WS_CHILD | WS_VISIBLE,
        0, 0, 120, 80, parent_hwnd, nullptr, GetModuleHandleW(nullptr), nullptr);
    if (!g_nv.first_hwnd) g_nv.first_hwnd = child;
    g_nv.last_hwnd = child;
    return child;
}

static void test_nv_update_hwnd(HWND child_hwnd, const LpElementValue *props, void * /*user_data*/) {
    g_nv.update_count++;
    g_nv.last_hwnd = child_hwnd;
    extract_nv_props(props);
}

static LRESULT CALLBACK test_host_wndproc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    HostApp *app = reinterpret_cast<HostApp *>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (msg == WM_COMMAND && app) {
        lpw_native_edit_handle_command(app, wp, lp);
        return 0;
    }
    if (msg == WM_CTLCOLOREDIT || msg == WM_CTLCOLORSTATIC) {
        if (app) {
            LRESULT brush = lpw_native_edit_handle_ctlcolor(app, (HDC)wp, (HWND)lp);
            if (brush) return brush;
        }
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static void pump_messages() {
    MSG msg;
    while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
}

static void fail_test(const char *expr, int line, const char *detail = "") {
    fprintf(stderr, "FAIL [%d] %s %s (gle=%lu)\n", line, expr, detail ? detail : "", (unsigned long)GetLastError());
    fflush(stderr);
    ExitProcess(1);
}

#define CHECK(cond) do { if (!(cond)) fail_test(#cond, __LINE__, ""); } while (0)
#define CHECK_MSG(cond, msg) do { if (!(cond)) fail_test(#cond, __LINE__, (msg)); } while (0)

static bool mirror_has_text_substr(const LpViewMirror *mirror, const char *needle) {
    for (size_t i = 0; i < mirror->bucket_cap; i++) {
        const LpMirrorNode *n = mirror->buckets[i];
        if (n && n->kind == LP_NODE_TEXT && n->value && strstr(n->value, needle)) {
            return true;
        }
    }
    return false;
}

static void type_into_win_edit(HostApp *app, MountedNativeEdit *slot, const char *utf8_text) {
    CHECK(slot && slot->hwnd && IsWindow(slot->hwnd));
    char *win_str = slot->multiline ? lpw_lf_to_crlf(utf8_text) : _strdup(utf8_text);
    CHECK(win_str != nullptr);
    wchar_t *wstr = lpw_utf8_to_wide(win_str);
    free(win_str);
    CHECK(wstr != nullptr);
    SetWindowTextW(slot->hwnd, wstr);
    free(wstr);
    int id = GetDlgCtrlID(slot->hwnd);
    SendMessageW(app->hwnd, WM_COMMAND, MAKEWPARAM((WORD)id, EN_CHANGE), (LPARAM)slot->hwnd);
    pump_messages();
}

static bool write_bytes_file(const std::string &path, const void *data, size_t len) {
    FILE *f = fopen(path.c_str(), "wb");
    if (!f) return false;
    bool ok = (len == 0) || (fwrite(data, 1, len, f) == len);
    fclose(f);
    return ok;
}

int main(int argc, char **argv) {
    // Args:
    //  1: gen1.dll (base=10, noCommit, zoom="10", tag="gen1")
    //  2: gen2_shift20.dll (base=30, noCommit, zoom="20", tag="gen2")
    //  3: gen3_shift50_commit.dll (base=60, commit, zoom="35", tag="gen3")
    //  4: gen4_two_nv.dll (base=80, commit, NV_MODE=5, zoom="50", tag="gen4")
    //  5: bad_rm_nv.dll
    //  6: bad_vt_nv.dll
    //  7: bad_dup_nv.dll
    //  8: bad_unkey_nv.dll
    //  9: bad_rm_draft.dll
    // 10: bad_type_draft.dll
    // 11: bad_multi_draft.dll
    // 12: bad_dis_draft.dll
    // 13: bad_ro_draft.dll
    // 14: bad_wipe_draft.dll
    // 15: unkey_draft_live.dll
    // 16: styleA.lpcss
    // 17: styleB.lpcss
    // 18: staging_dir
    if (argc != 19) {
        fprintf(stderr, "usage: hmr_native_view_draft_win_test.exe <15 dlls> <styleA.lpcss> <styleB.lpcss> <staging_dir>\n");
        return 2;
    }

    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

    const std::string gen1_src = argv[1];
    const std::string gen2_src = argv[2];
    const std::string gen3_src = argv[3];
    const std::string gen4_src = argv[4];
    const std::string bad_rm_nv_src = argv[5];
    const std::string bad_vt_nv_src = argv[6];
    const std::string bad_dup_nv_src = argv[7];
    const std::string bad_unkey_nv_src = argv[8];
    const std::string bad_rm_draft_src = argv[9];
    const std::string bad_type_draft_src = argv[10];
    const std::string bad_multi_draft_src = argv[11];
    const std::string bad_dis_draft_src = argv[12];
    const std::string bad_ro_draft_src = argv[13];
    const std::string bad_wipe_draft_src = argv[14];
    const std::string unkey_draft_src = argv[15];
    const std::string style_a_path = argv[16];
    const std::string style_b_path = argv[17];
    const std::string stage_dir = argv[18];

    CreateDirectoryA(stage_dir.c_str(), nullptr);

    // Register Win32 <native-view> factory ("win.test.map")
    CHECK(lakeport_register_native_view("win.test.map", test_nv_create_hwnd, test_nv_update_hwnd, nullptr, nullptr));

    // Register host window class
    WNDCLASSEXW wc = {};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = test_host_wndproc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = L"LakeportWinHmrTestWnd";
    CHECK(RegisterClassExW(&wc) != 0);

    size_t style_a_len = 0, style_b_len = 0;
    uint8_t *style_a_bytes = lpw_read_file(style_a_path.c_str(), &style_a_len);
    uint8_t *style_b_bytes = lpw_read_file(style_b_path.c_str(), &style_b_len);
    CHECK(style_a_bytes != nullptr && style_b_bytes != nullptr);

    LpNativeStylesheet *styles_a = nullptr, *styles_b = nullptr;
    LpNativeError css_err = {};
    CHECK(lp_native_stylesheet_parse(style_a_bytes, style_a_len, &styles_a, &css_err) == LP_NATIVE_READY);
    CHECK(lp_native_stylesheet_parse(style_b_bytes, style_b_len, &styles_b, &css_err) == LP_NATIVE_READY);

    char style_b_sha[65] = {};
    CHECK(dev_digest(style_b_bytes, style_b_len, style_b_sha));
    std::string staged_style_b = stage_dir + "\\bundle.lpcss";
    CHECK(write_bytes_file(staged_style_b, style_b_bytes, style_b_len));
    free(style_a_bytes);
    free(style_b_bytes);

    LpTextMeasurer *measurer = lp_measurer_create(1.0f, 1.0f);
    CHECK(measurer != nullptr);
    LpNativeHostCallbacks callbacks = lp_measurer_dwrite_callbacks(measurer);
    LpNativeEngine *engine = nullptr;
    CHECK(lp_native_engine_create(&callbacks, &engine, &css_err) == LP_NATIVE_READY);

    // Copy & load initial Gen 1 DLL into worker slot 0
    std::string active_gen1 = stage_dir + "\\live_gen1.dll";
    CHECK(CopyFileA(gen1_src.c_str(), active_gen1.c_str(), FALSE) != 0);

    char err[512] = {};
    LpDevLockedModule locked1 = {};
    CHECK_MSG(lpw_dev_inspect_and_lock_candidate(active_gen1.c_str(), &locked1, err, sizeof(err)), err);
    LpDevModule mod1 = {};
    CHECK_MSG(lpw_dev_load_locked_module(&locked1, &mod1, err, sizeof(err)), err);
    lpw_dev_release_locked_module(&locked1);
    CHECK(lpw_dev_worker_start(0, mod1, active_gen1.c_str()));
    dev_active_slot = 0;
    dev_active_module = mod1;
    dev_active_module_loaded = true;

    HostApp app = {};
    app.cfg.headless = false;
    app.cfg.width = 900;
    app.cfg.height = 700;
    std::string manifest_path = stage_dir + "\\current.json";
    app.cfg.dev_manifest = _strdup(manifest_path.c_str());
    app.scale = 1.0f;
    app.vp = lp_viewport_make(900.0f, 700.0f, 1.0f, 1.0f, false);
    app.engine = engine;
    lp_native_engine_retain(engine);
    app.measurer = measurer;
    lp_native_stylesheet_retain(styles_a);
    app.styles = styles_a;
    app.epoch = {1u, 1u, 1u};
    app.pub_cap = 262144u;
    app.held_cap = 262144u;
    app.inter = {-1, -1, -1, -1, -1, nullptr, 0, 0};
    lp_mirror_init(&app.mirror);

    app.hwnd = CreateWindowExW(
        0, L"LakeportWinHmrTestWnd", L"Lakeport HMR Test",
        WS_OVERLAPPEDWINDOW, 0, 0, 900, 700,
        nullptr, nullptr, GetModuleHandleW(nullptr), nullptr);
    CHECK(app.hwnd != nullptr);
    SetWindowLongPtrW(app.hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(&app));

    app.runtime = lpw_dev_worker_api_for(0);
    app.runtime_handle = app.runtime->open();
    CHECK(app.runtime_handle != 0);
    CHECK(app.runtime->reserve(app.runtime_handle, 65536u, app.pub_cap, app.held_cap) == LP_OK);
    CHECK(app.runtime->init(app.runtime_handle) == LP_OK);
    CHECK(host_send_initialize(&app) && !app.terminal);
    host_relayout(&app);
    CHECK(!app.terminal && app.frame != nullptr);
    pump_messages();

    // Verify Gen 1 mounted <native-view> (#main-map at node 14) and 3 Win32 EDIT controls (#draft=13, #notes=15, #secret=17)
    CHECK(app.native_hwnd_count == 1);
    HWND initial_nv_hwnd = app.native_hwnds[0].child_hwnd;
    CHECK(initial_nv_hwnd != nullptr && IsWindow(initial_nv_hwnd));
    CHECK(app.native_hwnds[0].node_id == 14);
    CHECK(g_nv.create_count == 1 && g_nv.last_tag == "gen1" && g_nv.last_zoom == "10");
    const LpLayoutNode *nv_ln1 = lp_native_frame_find(app.frame, 14);
    CHECK(nv_ln1 != nullptr && nv_ln1->native_mounted);

    CHECK(app.native_edit_count == 3);
    MountedNativeEdit *draft_slot1 = lpw_native_edit_find(&app, 13);
    MountedNativeEdit *notes_slot1 = lpw_native_edit_find(&app, 15);
    MountedNativeEdit *secret_slot1 = lpw_native_edit_find(&app, 17);
    CHECK(draft_slot1 && notes_slot1 && secret_slot1);
    HWND draft_hwnd = draft_slot1->hwnd;
    HWND notes_hwnd = notes_slot1->hwnd;
    HWND secret_hwnd = secret_slot1->hwnd;
    CHECK(IsWindow(draft_hwnd) && IsWindow(notes_hwnd) && IsWindow(secret_hwnd));

    // Click #inc-btn (node 18) twice so committed counter == 2
    CHECK(host_send_press(&app, 18u));
    host_relayout(&app);
    CHECK(host_send_press(&app, 18u));
    host_relayout(&app);
    CHECK(mirror_has_text_substr(&app.mirror, "STATUS:gen1|C=2|D=|N=|SL=0"));

    // Type half-typed noCommit drafts + set non-collapsed UTF-16 surrogate-pair selections!
    const char *draft_text = "H\xC3\xA9llo \xE6\x9D\xB1\xE4\xBA\xAC \xF0\x9F\x9A\x80 draft"; // "Héllo 東京 🚀 draft"
    // UTF-16 code units in "Héllo 東京 🚀 draft":
    // "Héllo " = 6 wchars; "東京 " = 3 wchars; "🚀" = 2 wchars (surrogate pair) -> [6, 11) selects "東京 🚀"!
    const DWORD draft_sel_s = 6, draft_sel_e = 11;

    const char *notes_text = "Line 1 \xCE\xB1\xCE\xB2\xCE\xB3\nLine 2 \xF0\x9F\x9A\x80\nLine 3 win";
    // In Win32 multiline EDIT (CRLF): "Line 1 αβγ\r\n" = 10 + 2 = 12 wchars; "Line 2 🚀" = 7 + 2 = 9 wchars -> [12, 21)!
    const DWORD notes_sel_s = 12, notes_sel_e = 21;

    const char *secret_text = "w1n\xF0\x9F\x94\x91sec"; // "w1n🔑sec"

    type_into_win_edit(&app, notes_slot1, notes_text);
    SendMessageW(notes_hwnd, EM_SETSEL, (WPARAM)notes_sel_s, (LPARAM)notes_sel_e);

    type_into_win_edit(&app, secret_slot1, secret_text);

    type_into_win_edit(&app, draft_slot1, draft_text);
    SendMessageW(draft_hwnd, EM_SETSEL, (WPARAM)draft_sel_s, (LPARAM)draft_sel_e);
    lpw_set_focus_node(&app, 13, false);

    // Confirm Gen 1 kept all 3 drafts uncommitted in Lean domain state
    CHECK(mirror_has_text_substr(&app.mirror, "STATUS:gen1|C=2|D=|N=|SL=0"));

    // === GATE 1 & 2A: Live HMR into Gen 2 (+20 node_id shift, noCommit) ===
    std::string active_gen2 = stage_dir + "\\live_gen2.dll";
    CHECK(CopyFileA(gen2_src.c_str(), active_gen2.c_str(), FALSE) != 0);
    err[0] = '\0';
    CHECK_MSG(host_admit_module_styled(&app, active_gen2.c_str(), styles_b, err, sizeof(err)), err);
    pump_messages();

    // Superseded Gen 1 DLL must be immediately unlocked by FreeLibrary!
    CHECK_MSG(DeleteFileA(active_gen1.c_str()) != 0, "FreeLibrary failed to unlock live_gen1.dll");
    CHECK(GetModuleHandleA(active_gen1.c_str()) == nullptr);
    CHECK(dev_pinned_module_count == 0 && dev_unloaded_module_count >= 1);

    CHECK(app.epoch.reload == 2u);
    CHECK(mirror_has_text_substr(&app.mirror, "STATUS:gen2|C=12|D=|N=|SL=0"));

    // <native-view> HWND preserved in-place and rebound 14 -> 34 with updated props!
    CHECK(app.native_hwnd_count == 1);
    CHECK(app.native_hwnds[0].child_hwnd == initial_nv_hwnd && IsWindow(initial_nv_hwnd));
    CHECK(app.native_hwnds[0].node_id == 34);
    CHECK(g_nv.create_count == 1 && g_nv.update_count >= 2);
    CHECK(g_nv.last_tag == "gen2" && g_nv.last_zoom == "20");
    const LpLayoutNode *nv_ln2 = lp_native_frame_find(app.frame, 34);
    CHECK(nv_ln2 != nullptr && nv_ln2->native_mounted);

    // All 3 Win32 EDIT HWNDs preserved in-place and rebound 13->33, 15->35, 17->37 with drafts & EM_GETSEL intact!
    MountedNativeEdit *draft_slot2 = lpw_native_edit_find(&app, 33);
    MountedNativeEdit *notes_slot2 = lpw_native_edit_find(&app, 35);
    MountedNativeEdit *secret_slot2 = lpw_native_edit_find(&app, 37);
    CHECK(draft_slot2 && draft_slot2->hwnd == draft_hwnd);
    CHECK(notes_slot2 && notes_slot2->hwnd == notes_hwnd);
    CHECK(secret_slot2 && secret_slot2->hwnd == secret_hwnd);

    char *got_draft2 = lpw_read_edit_utf8(draft_hwnd, false);
    char *got_notes2 = lpw_read_edit_utf8(notes_hwnd, true);
    char *got_secret2 = lpw_read_edit_utf8(secret_hwnd, false);
    CHECK(got_draft2 && strcmp(got_draft2, draft_text) == 0);
    CHECK(got_notes2 && strcmp(got_notes2, notes_text) == 0);
    CHECK(got_secret2 && strcmp(got_secret2, secret_text) == 0);
    free(got_draft2); free(got_notes2); free(got_secret2);

    DWORD gs = 0, ge = 0;
    SendMessageW(draft_hwnd, EM_GETSEL, (WPARAM)&gs, (LPARAM)&ge);
    CHECK(gs == draft_sel_s && ge == draft_sel_e);
    SendMessageW(notes_hwnd, EM_GETSEL, (WPARAM)&gs, (LPARAM)&ge);
    CHECK(gs == notes_sel_s && ge == notes_sel_e);
    CHECK(app.inter.focus_id == 33);

    // Verify stylesheet-only HMR also succeeds with live <native-view> + active drafts!
    CHECK_MSG(host_admit_stylesheet(&app, styles_a, err, sizeof(err)), err);
    CHECK(app.native_hwnds[0].child_hwnd == initial_nv_hwnd && g_nv.create_count == 1);

    // === GATE 3: Fail-Closed Refusal Matrix + FreeLibrary Reclamation on Rejected DLLs ===
    struct BadCase { const char *name; const std::string &src; };
    const BadCase bad_cases[] = {
        {"removed_nv", bad_rm_nv_src},
        {"changed_nv_viewType", bad_vt_nv_src},
        {"duplicate_nv_key", bad_dup_nv_src},
        {"unkeyed_nv", bad_unkey_nv_src},
        {"removed_draft_input", bad_rm_draft_src},
        {"changed_draft_type", bad_type_draft_src},
        {"changed_draft_multiline", bad_multi_draft_src},
        {"disabled_draft_input", bad_dis_draft_src},
        {"readonly_draft_input", bad_ro_draft_src},
        {"clobbered_draft_wiped", bad_wipe_draft_src},
    };
    for (size_t i = 0; i < sizeof(bad_cases) / sizeof(bad_cases[0]); i++) {
        std::string cand_path = stage_dir + "\\bad_cand_" + std::to_string(i) + ".dll";
        CHECK(CopyFileA(bad_cases[i].src.c_str(), cand_path.c_str(), FALSE) != 0);
        err[0] = '\0';
        bool admitted = host_admit_module_styled(&app, cand_path.c_str(), styles_b, err, sizeof(err));
        CHECK_MSG(!admitted, bad_cases[i].name);
        // Rejected candidate DLL must be immediately unlocked by FreeLibrary!
        CHECK_MSG(DeleteFileA(cand_path.c_str()) != 0, bad_cases[i].name);
        CHECK(GetModuleHandleA(cand_path.c_str()) == nullptr);
        // Live generation, HWNDs, drafts, and selections must remain completely intact!
        CHECK(app.epoch.reload == 2u && !app.terminal);
        CHECK(app.native_hwnd_count == 1 && app.native_hwnds[0].child_hwnd == initial_nv_hwnd && g_nv.create_count == 1);
        char *chk_d = lpw_read_edit_utf8(draft_hwnd, false);
        CHECK(chk_d && strcmp(chk_d, draft_text) == 0);
        free(chk_d);
        SendMessageW(draft_hwnd, EM_GETSEL, (WPARAM)&gs, (LPARAM)&ge);
        CHECK(gs == draft_sel_s && ge == draft_sel_e);
    }

    // === GATE 2B: Active Win32 IME Composition Deferral & Auto-Flush ===
    std::string active_gen3 = stage_dir + "\\live_gen3.dll";
    CHECK(CopyFileA(gen3_src.c_str(), active_gen3.c_str(), FALSE) != 0);
    size_t gen3_len = 0;
    uint8_t *gen3_bytes = lpw_read_file(active_gen3.c_str(), &gen3_len);
    CHECK(gen3_bytes != nullptr);
    char gen3_sha[65] = {};
    CHECK(dev_digest(gen3_bytes, gen3_len, gen3_sha));
    free(gen3_bytes);

    // Begin IME composition on subclassed multiline EDIT
    SendMessageW(notes_hwnd, WM_IME_STARTCOMPOSITION, 0, 0);
    CHECK(host_hmr_ime_active(&app));

    // Direct host_admit_module_styled must refuse while IME is composing!
    err[0] = '\0';
    CHECK(!host_admit_module_styled(&app, active_gen3.c_str(), styles_b, err, sizeof(err)));
    CHECK(strstr(err, "IME") != nullptr);
    CHECK(app.epoch.reload == 2u);

    // Write dev manifest for Gen 3 and poll while IME is active -> must defer!
    std::string gen3_json_path;
    for (char c : active_gen3) { gen3_json_path += (c == '\\') ? "/" : std::string(1, c); }
    std::string style_json_path;
    for (char c : staged_style_b) { style_json_path += (c == '\\') ? "/" : std::string(1, c); }
    std::string manifest_json =
        "{\"schema\":\"lakeport.dev-native-generation/1\","
        "\"platform\":\"windows\","
        "\"kind\":\"module\","
        "\"sequence\":1,"
        "\"module\":\"" + gen3_json_path + "\","
        "\"moduleSha256\":\"" + std::string(gen3_sha) + "\","
        "\"styles\":\"" + style_json_path + "\","
        "\"stylesSha256\":\"" + std::string(style_b_sha) + "\"}";
    CHECK(write_bytes_file(manifest_path, manifest_json.data(), manifest_json.size()));

    host_dev_poll(&app);
    CHECK(app.dev_hmr_deferred && app.epoch.reload == 2u);

    // End IME composition -> subclass proc must auto-flush host_dev_poll and admit Gen 3!
    SendMessageW(notes_hwnd, WM_IME_ENDCOMPOSITION, 0, 0);
    pump_messages();
    CHECK(!host_hmr_ime_active(&app) && !app.dev_hmr_deferred);
    CHECK(app.epoch.reload == 3u);

    // Gen 2 DLL must now be FreeLibrary'd & unlocked!
    CHECK_MSG(DeleteFileA(active_gen2.c_str()) != 0, "FreeLibrary failed to unlock live_gen2.dll");
    CHECK(GetModuleHandleA(active_gen2.c_str()) == nullptr);

    // Gen 3 committed all 3 migrated drafts into Lean state AND rebound <native-view> to node 64!
    std::string expected_st3 = std::string("STATUS:gen3|C=22|D=") + draft_text + "|N=" + notes_text + "|SL=" + std::to_string(strlen(secret_text));
    CHECK_MSG(mirror_has_text_substr(&app.mirror, expected_st3.c_str()), expected_st3.c_str());
    CHECK(app.native_hwnd_count == 1 && app.native_hwnds[0].child_hwnd == initial_nv_hwnd && app.native_hwnds[0].node_id == 64);
    CHECK(g_nv.create_count == 1 && g_nv.last_tag == "gen3" && g_nv.last_zoom == "35");
    SendMessageW(draft_hwnd, EM_GETSEL, (WPARAM)&gs, (LPARAM)&ge);
    CHECK(gs == draft_sel_s && ge == draft_sel_e);
    SendMessageW(notes_hwnd, EM_GETSEL, (WPARAM)&gs, (LPARAM)&ge);
    CHECK(gs == notes_sel_s && ge == notes_sel_e);

    // === GATE 2C: Reload into Gen 4 adding a second keyed <native-view> (#aux-map) + post-rebind typing ===
    std::string active_gen4 = stage_dir + "\\live_gen4.dll";
    CHECK(CopyFileA(gen4_src.c_str(), active_gen4.c_str(), FALSE) != 0);
    CHECK_MSG(host_admit_module_styled(&app, active_gen4.c_str(), styles_a, err, sizeof(err)), err);
    CHECK_MSG(DeleteFileA(active_gen3.c_str()) != 0, "FreeLibrary failed to unlock live_gen3.dll");
    CHECK(app.epoch.reload == 4u);
    CHECK(app.native_hwnd_count == 2 && g_nv.create_count == 2);
    CHECK(app.native_hwnds[0].child_hwnd == initial_nv_hwnd && app.native_hwnds[0].node_id == 84);

    // Post-rebind live Win32 EDIT typing on #draft-input (now node 83)
    MountedNativeEdit *draft_slot4 = lpw_native_edit_find(&app, 83);
    CHECK(draft_slot4 && draft_slot4->hwnd == draft_hwnd);
    const char *updated_draft = "H\xC3\xA9llo \xE6\x9D\xB1\xE4\xBA\xAC \xF0\x9F\x9A\x80 win-updated";
    type_into_win_edit(&app, draft_slot4, updated_draft);
    std::string expected_post = std::string("D=") + updated_draft + "|";
    CHECK(mirror_has_text_substr(&app.mirror, expected_post.c_str()));

    // === GATE 3B: Unkeyed live input draft refusal ===
    {
        std::string unkey_live = stage_dir + "\\unkey_live.dll";
        CHECK(CopyFileA(unkey_draft_src.c_str(), unkey_live.c_str(), FALSE) != 0);
        // Clean primary app first so worker slots are free for isolated unkeyed live draft check
        app.measurer = nullptr;
        host_cleanup(&app);
        if (app.hwnd) {
            DestroyWindow(app.hwnd);
            app.hwnd = nullptr;
        }
        CHECK_MSG(DeleteFileA(active_gen4.c_str()) != 0, "FreeLibrary failed to unlock live_gen4.dll");

        LpDevLockedModule lk_u = {};
        CHECK_MSG(lpw_dev_inspect_and_lock_candidate(unkey_live.c_str(), &lk_u, err, sizeof(err)), err);
        LpDevModule mod_u = {};
        CHECK_MSG(lpw_dev_load_locked_module(&lk_u, &mod_u, err, sizeof(err)), err);
        lpw_dev_release_locked_module(&lk_u);
        CHECK(lpw_dev_worker_start(0, mod_u, unkey_live.c_str()));
        dev_active_slot = 0;
        dev_active_module = mod_u;
        dev_active_module_loaded = true;

        HostApp uapp = {};
        uapp.cfg.headless = true;
        uapp.cfg.width = 800;
        uapp.cfg.height = 600;
        uapp.vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
        uapp.engine = engine;
        lp_native_engine_retain(engine);
        uapp.measurer = measurer;
        lp_native_stylesheet_retain(styles_a);
        uapp.styles = styles_a;
        uapp.epoch = {1u, 1u, 1u};
        uapp.pub_cap = 262144u;
        uapp.held_cap = 262144u;
        uapp.inter = {-1, -1, -1, -1, -1, nullptr, 0, 0};
        lp_mirror_init(&uapp.mirror);
        uapp.runtime = lpw_dev_worker_api_for(0);
        uapp.runtime_handle = uapp.runtime->open();
        CHECK(uapp.runtime->reserve(uapp.runtime_handle, 65536u, uapp.pub_cap, uapp.held_cap) == LP_OK);
        CHECK(uapp.runtime->init(uapp.runtime_handle) == LP_OK);
        CHECK(host_send_initialize(&uapp) && !uapp.terminal);
        host_relayout(&uapp);
        CHECK(!uapp.terminal && uapp.frame != nullptr);
        // Send noCommit draft to unkeyed #draft-input (node 13)
        CHECK(host_send_input(&uapp, 13u, "unkeyed-draft"));
        std::string cand_ok = stage_dir + "\\unkey_cand.dll";
        CHECK(CopyFileA(gen2_src.c_str(), cand_ok.c_str(), FALSE) != 0);
        err[0] = '\0';
        CHECK(!host_admit_module_styled(&uapp, cand_ok.c_str(), styles_a, err, sizeof(err)));
        CHECK(strstr(err, "unique key") != nullptr);
        DeleteFileA(cand_ok.c_str());

        uapp.measurer = nullptr;
        host_cleanup(&uapp);
        CHECK_MSG(DeleteFileA(unkey_live.c_str()) != 0, "FreeLibrary failed to unlock unkey_live.dll");
    }

    lp_native_stylesheet_release(styles_a);
    lp_native_stylesheet_release(styles_b);
    lp_native_engine_release(engine);
    lp_measurer_destroy(measurer);
    CoUninitialize();

    printf("PASS windows-hmr-native-view-draft: reload=1->2->3->4; nv_hwnd_preserved=true (create=%d, update=%d, nodeId=14->34->64->84); "
           "drafts_and_utf16_surrogate_sel_preserved=true; ime_deferred_and_auto_flushed=true; "
           "fail_closed_refusals=11; freelibrary_deleted_all_dlls=true; pinned=%zu; unloaded=%zu\n",
           g_nv.create_count, g_nv.update_count, dev_pinned_module_count, dev_unloaded_module_count);
    return 0;
}
