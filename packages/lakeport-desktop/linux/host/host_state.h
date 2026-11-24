/*
 * Lakeport Desktop (Linux C11) — Host State, Native Controls, A11y & Frame Pipeline Types
 *
 * Included by lakeport_linux_host.c (single-TU compatible).
 */
#ifndef LAKEPORT_LINUX_HOST_STATE_H
#define LAKEPORT_LINUX_HOST_STATE_H

typedef enum {
    ACT_STALE_EPOCH = 8,
    ACT_RELOAD_MODULE = 6,
    ACT_EXPECT_TEXT = 7,
    ACT_CLICK_SERIAL = 1,
    ACT_CLICK_TEXT   = 2,
    ACT_INPUT_SERIAL = 3,
    ACT_DRAG_DROP    = 4, /* --drag-drop <payloadNode> <dropZoneNode>: pointer-drag simulation */
    ACT_POINTER     = 5  /* --pointer <x> <y>: the production motion/hit-test path */
} CliActionKind;

typedef struct {
    CliActionKind kind;
    uint32_t      serial;
    uint32_t      serial2;
    char         *text;
    float         pointer_x;
    float         pointer_y;
} CliAction;

typedef struct {
    char      *app_name;
    char      *title;
    char      *bundle_id;
    char      *exe_dir;
    char      *css_path;
    LpEpoch   epoch;
    uint32_t  public_cap;
    uint32_t  held_cap;

    char     *dev_module_sha;
    char     *dev_manifest;
    uint32_t  dev_sequence;
    bool      dev_session;
    bool      headless;
    bool      smoke_only;
    char     *headless_png;
    int       width;
    int       height;
    bool      dark;
    bool      media_environment_set;
    uint32_t  media_environment;
    bool      flush_effects;
    char     *initial_url;
    double    anim_time_ms;   /* headless: sample live @keyframes at this elapsed time (< 0: at rest) */
    bool      print_stats;    /* headless: print text-cache + culling statistics to stderr */
    bool      has_scroll;
    int64_t   scroll_node;    /* -1 == document root */
    float     scroll_x;
    float     scroll_y;

    CliAction *actions;
    size_t     action_count;
    size_t     action_cap;
} HostConfig;

typedef struct {
    uint64_t req_id;
    uint64_t delay_ms;
} PendingTimer;

typedef struct HostApp HostApp;

typedef struct {
    int64_t    node_id;
    char      *view_type;
    uint32_t   props_generation;
    GtkWidget *widget;
    bool       seen;
} HostNativeViewInst;

/* Reconciled native GTK4 text input (GtkText for single-line, GtkScrolledWindow+GtkTextView for multiline) */
typedef struct {
    uint32_t        node_id;
    bool            multiline;
    bool            is_password;
    bool            read_only;
    bool            enabled;
    bool            syncing;          /* echo-suppression guard during programmatic Lean -> GTK updates */
    bool            seen;
    uint32_t        last_synced_gen;
    GtkWidget      *container;        /* GtkText (single-line), LpPasswordSurface (password), or GtkScrolledWindow (multiline) */
    GtkWidget      *editor;           /* GtkText or GtkTextView */
    GtkWidget      *accessible;       /* Exposed AT-SPI2 surface: LpPasswordSurface (password) or editor (non-password) */
    GtkCssProvider *css_provider;
    uint64_t        style_hash;
    char           *last_placeholder;
    int             last_x;
    int             last_y;
    int             last_w;
    int             last_h;
    bool            placed;
    HostApp        *app;
} HostNativeInputInst;

/* Reconciled AT-SPI2 / GTK4 child accessible proxy */
typedef struct {
    uint32_t          node_id;
    GtkAccessibleRole role;
    GtkWidget        *widget;
    bool              seen;
    int               last_x;
    int               last_y;
    int               last_w;
    int               last_h;
    bool              placed;
    char              last_live_text[256];
} HostA11yProxy;

typedef struct {
    char                *key;
    int                  state; /* 0 = loading, 1 = ready, -1 = failed */
    bool                 animated;
    cairo_surface_t     *surf;
    GdkPixbufAnimation  *anim;
    GdkPixbufAnimationIter *iter;
    int                  w;
    int                  h;
    bool                 no_exif;
    pthread_t            thread;
    bool                 thread_started;
} HostImgEntry;

/* Dirty flags separating layout/cascade rebuild from scroll/compositing/paint */
#define HOST_DIRTY_NONE   0u
#define HOST_DIRTY_LAYOUT (1u << 0)
#define HOST_DIRTY_SCROLL (1u << 1)
#define HOST_DIRTY_ANIM   (1u << 2)
#define HOST_DIRTY_PAINT  (1u << 3)

typedef struct {
    bool               valid;
    uint32_t           mirror_generation;
    size_t             mirror_count;
    LpNativeStylesheet *styles;
    uint64_t           ff_match_hash;
    uint64_t           native_mounts_hash;
    float              vp_width;
    float              vp_height;
    float              vp_density;
    float              vp_font_scale;
    bool               vp_dark;
    uint32_t           vp_media_env;
    int64_t            inter_hover;
    int64_t            inter_active;
    int64_t            inter_focus;
    int64_t            inter_dragging;
    int64_t            inter_drop_over;
} HostLayoutCacheKey;

/* Standalone builds retain the built-in table; each candidate owns a distinct
 * table whose functions all resolve inside its localized module. */
#pragma weak lp_hmr_save
#pragma weak lp_hmr_restore
static const LpDevRuntimeApi builtin_runtime={LP_DEV_MODULE_ABI,sizeof(LpDevRuntimeApi),
#define LP_BIND_HOST(ret,name,args) .name=lp_##name,
 LP_DEV_RUNTIME_FUNCTIONS(LP_BIND_HOST)
#undef LP_BIND_HOST
};

struct NativeWsManager;
struct NativeHttpManager;

struct HostApp {
    const LpDevRuntimeApi *runtime;
    bool dev_staging;
    bool dev_hmr_deferred;
    guint dev_watch_source,dev_input_source;
    uint32_t dev_sequence;
    GMainLoop *dev_loop;
    char dev_style_sha[65],dev_module_sha[65],dev_rejected_manifest_sha[65];
    bool dev_pixel_valid;
    uint8_t dev_pixel[4];
    struct NativeWsManager   *ws;
    struct NativeHttpManager *http;
    HostConfig         cfg;
    LpNativeStylesheet *styles;
    const LpCssStylesheet *ff_sheet;
    uint64_t ff_match_hash;
    LpNativeEngine *engine;
    LpNativeFrame *frame, *read_frame;
    LpScrollState *input_scrolls;
    size_t input_scroll_count;
    double clock_origin_ms;
    LpTextMeasurer    *measurer;
    LpViewMirror       mirror;

    LpInteractionState inter;
    LpViewport         vp;

    /* Instance runtime and protocol state */
    uint32_t           runtime_handle;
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

    /* Clipboard & KV state */
    char              *clipboard_buf;
    char               kv_file_path[PATH_MAX + 256];
    LpKeyVal          *kv_entries;
    size_t             kv_count;
    size_t             kv_cap;
    bool               kv_loaded;

    /* Queued effects */
    LpEffectReq       *queued_effects;
    size_t             queued_effect_count;
    size_t             queued_effect_cap;

    struct HostWorkTimer *work_timers; /* owning GLib sources, cancelled before teardown */
    PendingTimer      *pending_timers;
    size_t             pending_timer_count;
    size_t             pending_timer_cap;

    /* Interactive GTK4 widgets (NULL in headless mode) */
    GtkApplication    *gtk_app;
    GtkWidget         *window;
    GtkWidget         *overlay;
    GtkWidget         *drawing_area;
    GtkWidget         *native_fixed;
    GtkWidget         *a11y_fixed;

    HostNativeViewInst *native_views;
    size_t              native_view_count;
    size_t              native_view_cap;

    /* Hybrid native GTK4 text controls reconciled by canonical NodeId */
    HostNativeInputInst *native_inputs;
    size_t               native_input_count;
    size_t               native_input_cap;
    bool                 native_inputs_syncing_focus;
    bool                 syncing_layout;

    /* Real AT-SPI2 / GTK4 child accessible proxies reconciled by canonical NodeId */
    HostA11yProxy      *a11y_proxies;
    size_t              a11y_proxy_count;
    size_t              a11y_proxy_cap;
    uint32_t            a11y_focus_cmd_gen;
    bool                focus_visible;

    /* Pointer drag-and-drop & gesture arena state */
    LpDragTracker      drag;
    bool               suppress_click;
    bool               has_pointer;
    bool               pointer_inside;
    GHashTable        *native_keys;
    GHashTable        *native_touches;
    double             native_gesture_x, native_gesture_y;
    double             rotate_angle_rad;
    double             rotate_delta_rad;
    uint64_t           rotate_event_count;
    uint64_t           context_menu_count;
    uint64_t           dblclick_count;
    GtkGesture        *gesture_primary_click;
    GtkGesture        *gesture_secondary_click;
    GtkGesture        *gesture_drag;
    GtkGesture        *gesture_pan;
    GtkGesture        *gesture_swipe;
    GtkGesture        *gesture_zoom;
    GtkGesture        *gesture_rotate;
    float              pointer_x;
    float              pointer_y;

    guint              anim_tick_id;

    /* Frame pipeline separation & layout cache telemetry */
    uint32_t           dirty_flags;
    HostLayoutCacheKey layout_cache;
    uint64_t           layout_build_count;
    uint64_t           scroll_fast_path_count;
    uint64_t           paint_only_count;

    /* Paint statistics of the last render_scene (viewport culling evidence) */
    size_t             paint_painted;
    size_t             paint_culled;

    /* Memory + disk-backed async raster & animated image cache (`lp-img` / `<img>`) */
    GMutex             img_lock;
    bool               img_lock_inited;
    HostImgEntry      *img_cache;
    size_t             img_cache_count;
    size_t             img_cache_cap;
    guint              img_anim_timer_id;

    /* Headless / fallback input caret, selection range, and GTK4 IME composition state */
    int64_t            edit_node_id;
    size_t             edit_cursor;        /* UTF-8 byte offset */
    size_t             edit_anchor;        /* UTF-8 byte offset (selection when != edit_cursor) */
    size_t             edit_last_len;      /* last observed value length for external SetValue detection */
    bool               edit_cursor_init;
    GtkIMContext      *im_context;         /* GtkIMMulticontext (NULL in headless mode) */
    char              *ime_preedit;        /* active IME composition UTF-8 text */
    int                ime_preedit_cursor; /* cursor position in Unicode chars within ime_preedit */
    bool               ime_composing;

    /* Smooth / kinetic wheel & touchpad scrolling */
    int64_t            smooth_scroll_node;
    float              smooth_scroll_vx;
    float              smooth_scroll_vy;
    float              smooth_scroll_target_x;
    float              smooth_scroll_target_y;
    bool               smooth_scroll_use_target;
    guint              smooth_scroll_timer_id;

    /* AT-SPI2 / GtkAccessible focus state summary */
    int64_t            a11y_last_focus_id;
    char               a11y_last_label[512];
};

static const LpDevRuntimeApi *host_api(HostApp *app){return app->runtime?app->runtime:&builtin_runtime;}

#endif /* LAKEPORT_LINUX_HOST_STATE_H */
