/*
 * Lakeport Desktop (Windows) — Shared Host State, Native Control & Frame Pipeline Types
 *
 * Modularized from packages/lakeport-desktop/windows/lakeport_windows_host.cpp.
 * Note: HostApp is intentionally a POD-compatible aggregate so `HostApp next = {};`
 * in dev_hmr.inc and `calloc(1, sizeof(HostApp))` heap allocation stay valid under
 * `-fno-exceptions -fno-rtti` and MSVC `/W4 /WX`.
 */
#ifndef LAKEPORT_WIN_HOST_STATE_H
#define LAKEPORT_WIN_HOST_STATE_H

#define LPW_LOG_PREFIX "[lakeport-windows] "

/* Custom window messages */
#define LPW_MSG_WS_EVENT    (WM_APP + 7)
#define LPW_MSG_ASYNC_EVENT (WM_APP + 8)
#define LPW_MSG_ASYNC_WAKE  (WM_APP + 9)  /* Coalesced event-driven wakeup (replaces 40 Hz idle poll) */

/* Timer IDs (on-demand only — zero timers active when idle in production!) */
#define FRAME_TIMER_ID         1u
#define SMOKE_TIMER_ID         2u
#define DEV_WATCH_TIMER_ID     3u  /* Only armed under LP_NATIVE_DEV when --dev-watch is configured */
#define FIRST_DYNAMIC_TIMER_ID 1000u

/* Dirty pipeline bitmask separating layout from scroll-only and paint-only work */
#define LPW_DIRTY_NONE   0u
#define LPW_DIRTY_LAYOUT 1u
#define LPW_DIRTY_SCROLL 2u
#define LPW_DIRTY_PAINT  4u

typedef enum {
    ACT_CLICK_SERIAL = 1,
    ACT_CLICK_TEXT   = 2,
    ACT_INPUT_SERIAL = 3,
    ACT_DEV_MODULE   = 4,
    ACT_EXPECT_TEXT  = 5,
    ACT_EXPECT_STALE = 6
} CliActionKind;

typedef struct {
    CliActionKind kind;
    uint32_t      serial;
    char         *text;
} CliAction;

typedef struct {
    char     *app_name;
    char     *title;
    char     *bundle_id;
    char     *exe_dir;
    char     *css_path;
    LpEpoch   epoch;
    uint32_t  public_cap;
    uint32_t  held_cap;

    bool      headless;
    char     *dev_manifest;
    char     *dev_initial_module_sha;
    uint32_t  dev_initial_sequence;
    bool      dev_session;
    char     *headless_png;
    char     *receipt_path;
    int       width;
    int       height;
    bool      dark;
    bool      flush_effects;
    char     *initial_url;
    double    anim_ms;        /* headless animation sample time; < 0 => static style */
    double    smoke_seconds;  /* interactive: auto-close after N seconds (0 = never) */

    CliAction *actions;
    size_t     action_count;
    size_t     action_cap;
} HostConfig;

typedef struct {
    UINT_PTR timer_id;
    uint64_t value;
} WinTimer;

typedef struct {
    uint64_t req_id;
    uint32_t delay_ms;
} PendingTimer;

typedef struct {
    int64_t  node_id;
    char    *view_type;
    uint32_t props_generation;
    HWND     child_hwnd;
    bool     seen;
    bool     clip_rgn_active;
} MountedNativeHwnd;

struct HostApp;

/* Hybrid native Win32 child EDIT control reconciled by canonical NodeId */
typedef struct MountedNativeEdit {
    struct HostApp *app;
    int64_t         node_id;
    HWND            hwnd;
    WNDPROC         orig_proc;
    HFONT           font;
    HBRUSH          bg_brush;
    COLORREF        fg_color;
    COLORREF        bg_color;
    bool            multiline;
    bool            password;
    bool            read_only;
    bool            enabled;
    bool            seen;
    bool            syncing;   /* Echo-suppression guard during programmatic SetWindowTextW */
    bool            placed;
    bool            ime_composing;
    bool            clip_rgn_active;
    int             last_x;
    int             last_y;
    int             last_w;
    int             last_h;
    int             last_font_px;
    int             last_font_weight;
    bool            last_font_italic;
    char           *last_font_family;
    char           *last_value;
    char           *last_placeholder;
    uint32_t        last_synced_gen;
} MountedNativeEdit;

typedef struct HostApp {
    LpwPluginOwner plugin_owner;
    LpwAsyncManager async_manager;
    uint32_t runtime_handle;
    const LpDevRuntimeApi *runtime;
    bool dev_staging;
    bool dev_hmr_deferred;
    bool dev_stop_requested;
    uint32_t dev_sequence;
    char dev_module_sha[65], dev_style_sha[65], dev_bad_manifest_sha[65];
    LpwWs *ws;
    HostConfig         cfg;
    bool               has_sheet;
    LpTextMeasurer    *measurer;
    size_t             font_files;
    LpViewMirror       mirror;
    LpNativeEngine    *engine;
    LpNativeStylesheet *styles;
    const LpCssStylesheet *ff_sheet;
    uint64_t           ff_match_hash;
    LpNativeFrame     *frame, *read_frame;
    LpScrollState     *input_scrolls;
    size_t             input_scroll_count;
    LpInteractionState inter;
    LpViewport         vp;

    /* LP2 protocol state */
    LpEpoch            epoch;
    uint32_t           next_seq;
    uint32_t           generation;
    uint32_t           delivery_commit;
    LpPhase            phase;
    LpReadiness        readiness;
    uint32_t           pub_cap;
    uint32_t           held_cap;
    bool               terminal;
    char               terminal_msg[256];
    uint64_t           dispatch_count;
    uint64_t           effects_executed;

    /* Clipboard & KV */
    char              *clipboard_buf;
    LpwKvStore         kv;

    LpEffectReq       *queued_effects;
    size_t             queued_effect_count;
    size_t             queued_effect_cap;
    PendingTimer      *pending_timers;
    size_t             pending_timer_count;
    size_t             pending_timer_cap;

    /* Direct2D */
    ID2D1Factory          *d2d;
    ID2D1HwndRenderTarget *hwnd_rt;
    ID2D1DCRenderTarget   *dc_rt;
    IWICImagingFactory    *wic;

    /* Win32 window */
    HWND               hwnd;
    UINT               dpi;
    float              scale;
    WinTimer          *win_timers;
    size_t             win_timer_count;
    size_t             win_timer_cap;
    UINT_PTR           next_timer_id;
    bool               frame_timer_on;
    bool               dev_watch_timer_on;
    bool               has_anim_imgs;
    bool               tracking_leave;
    bool               mouse_down;
    bool               drag_candidate;
    int64_t            drag_source_id;
    uint32_t           drag_payload_id;
    float              drag_start_x, drag_start_y;
    float              drag_grab_dx, drag_grab_dy;
    float              pointer_x, pointer_y;
    wchar_t            pending_high_surrogate;

    /* Coalesced event-driven wakeup (zero permanent 40 Hz idle timer!) */
    volatile LONG      wake_pending;
    volatile LONG      fault_watcher_stop;
    HANDLE             fault_watcher_thread;

    /* Mounted <native-view> child HWNDs */
    MountedNativeHwnd *native_hwnds;
    size_t             native_hwnd_count;
    size_t             native_hwnd_cap;

    /* Hybrid native Win32 child EDIT controls */
    MountedNativeEdit *native_edits;
    size_t             native_edit_count;
    size_t             native_edit_cap;
    int64_t           *native_edit_id_scratch;
    size_t             native_edit_id_scratch_cap;
    bool               native_edits_syncing_focus;

    /* Smooth wheel scrolling */
    bool               smooth_on;
    int64_t            smooth_id;
    float              smooth_tx, smooth_ty;
    uint64_t           frames_painted;

    /* Frame pipeline separation & telemetry */
    uint32_t           dirty_flags;
    uint64_t           layout_build_count;
    uint64_t           scroll_fast_path_count;
    uint64_t           paint_only_count;
    uint64_t           idle_timer_wakeups;
    uint64_t           pointer_event_count;
    uint64_t           context_menu_count;
    uint64_t           dblclick_count;
    uint64_t           css_diagnostic_count;
    uint64_t           css_unsupported_count;
    uint32_t           css_diag_logged_gen;
    const LpCssStylesheet *css_diag_logged_sheet;

    /* Fallback input caret, selection, Win32 IMM32 IME, focus-visible & UI Automation provider */
    int64_t            edit_node_id;
    size_t             edit_cursor;
    size_t             edit_anchor;
    size_t             edit_last_len;
    bool               edit_cursor_init;
    bool               focus_visible;
    uint32_t           a11y_focus_cmd_gen;
    char              *ime_preedit;
    int                ime_preedit_cursor;
    bool               ime_composing;
    bool               win_caret_created;
    void              *uia_provider;
    char              *last_window_title;
} HostApp;

/* Multi-window live counter: PostQuitMessage(0) only fires when last host window closes */
static volatile LONG g_lpw_live_windows = 0;

/* Forward declarations shared across modular .inc units */
static bool host_dispatch_raw(HostApp *app, const uint8_t *req_bytes, size_t req_len, bool is_plumbing);
static void host_process_queued_work(HostApp *app, bool immediate_timers);
static bool host_poll_completion_fault(HostApp *app);
static bool drain_async_effects(HostApp *app, bool *out_redraw);
static bool host_send_press(HostApp *app, uint32_t serial);
static bool host_send_input(HostApp *app, uint32_t serial, const char *text);
static bool host_send_named(HostApp *app, uint32_t msg_id, const uint8_t *payload, size_t len);
static bool host_send_element_event(HostApp *app, uint32_t id, uint32_t generation, const LpElementEvent *event);
static void host_relayout(HostApp *app);
static void host_relayout_and_redraw(HostApp *app);
static void host_mark_layout_dirty(HostApp *app);
static void host_mark_paint_dirty(HostApp *app);
static bool host_apply_scroll_fast_path(HostApp *app, int64_t node_id, float nx, float ny);
static void ensure_frame_timer(HostApp *app);
static void lpw_request_async_wake(HostApp *app);
static void lpw_handle_async_wake(HostApp *app);
static void lpw_reconcile_native_edits(HostApp *app);
static void lpw_reposition_native_edits(HostApp *app);
static void lpw_native_edits_destroy(HostApp *app);
static MountedNativeEdit *lpw_native_edit_find(HostApp *app, int64_t node_id);
static MountedNativeEdit *lpw_native_edit_find_hwnd(HostApp *app, HWND child);
static bool lpw_native_edit_is_mounted(const HostApp *app, int64_t node_id);
static bool lpw_native_edit_focus_node(HostApp *app, int64_t node_id);
static bool lpw_focus_step(HostApp *app, bool backwards);
static bool lpw_set_focus_node(HostApp *app, int64_t next_focus, bool keyboard_focus);
static void lpw_uia_notify_focus(HostApp *app);
static void lpw_a11y_apply_focus_commands(HostApp *app);
static void lpw_ime_clear_preedit(HostApp *app);
static void lpw_ime_sync_caret(HostApp *app);
static void lpw_edit_click_position(HostApp *app, const LpLayoutNode *hit, float x, bool select_all);
static bool lpw_mirror_is_link(const LpMirrorNode *mn);
static const LpLayoutNode *lpw_enclosing_link(HostApp *app, const LpLayoutNode *hit);
static bool lpw_href_is_safe_external(const char *href);
static void lpw_open_external_uri(HostApp *app, const char *href);
static void lpw_sync_window_title(HostApp *app);

#endif /* LAKEPORT_WIN_HOST_STATE_H */
