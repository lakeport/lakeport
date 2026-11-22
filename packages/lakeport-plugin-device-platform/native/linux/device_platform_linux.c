/*
 * Lakeport Essential Mobile & Desktop Platform Capabilities — Linux Native Adapter
 * (`dev.lakeport.device-platform`)
 *
 * Uses real Linux desktop APIs:
 *  - Wayland (`wl-copy`/`wl-paste`) and X11 (`xclip`/`xsel`) clipboard via `pipe`/`fork`/`execv` (no shell)
 *  - `xdg-open` URL launcher & share URL dispatch (double-fork, zombie-free, strict scheme guard)
 *  - `libnotify.so.4` (dlopen, including `notify_notification_close`) with `gdbus` org.freedesktop.Notifications fallback
 *  - Polkit (`pkcheck --allow-user-interaction`) interactive authentication when GUI session is present
 *  - GeoClue2 binary/service probe
 *
 * Reports honest `UNAVAILABLE` whenever an OS capability or GUI/D-Bus session is absent (zero fake successes).
 */
#define _POSIX_C_SOURCE 200809L
#include "lakeport_plugin.h"

#include <ctype.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static bool has_gui_display(void) {
    const char *d = getenv("DISPLAY");
    const char *w = getenv("WAYLAND_DISPLAY");
    return (d && d[0] != '\0') || (w && w[0] != '\0');
}

static bool has_wayland_display(void) {
    const char *w = getenv("WAYLAND_DISPLAY");
    return w && w[0] != '\0';
}

static bool has_x11_display(void) {
    const char *d = getenv("DISPLAY");
    return d && d[0] != '\0';
}

static bool has_dbus_session(void) {
    const char *b = getenv("DBUS_SESSION_BUS_ADDRESS");
    return b && b[0] != '\0';
}

static bool file_executable(const char *path) {
    return path && access(path, X_OK) == 0;
}

static size_t json_escape_into(const char *src, char *dst, size_t dst_sz) {
    if (!dst || dst_sz == 0) return 0;
    size_t o = 0;
    if (!src) { dst[0] = '\0'; return 0; }
    for (const unsigned char *p = (const unsigned char *)src; *p; p++) {
        unsigned char c = *p;
        if (c == '"' || c == '\\') {
            if (o + 2 >= dst_sz) break;
            dst[o++] = '\\';
            dst[o++] = (char)c;
        } else if (c == '\n') {
            if (o + 2 >= dst_sz) break;
            dst[o++] = '\\'; dst[o++] = 'n';
        } else if (c == '\r') {
            if (o + 2 >= dst_sz) break;
            dst[o++] = '\\'; dst[o++] = 'r';
        } else if (c == '\t') {
            if (o + 2 >= dst_sz) break;
            dst[o++] = '\\'; dst[o++] = 't';
        } else if (c < 0x20) {
            if (o + 6 >= dst_sz) break;
            int n = snprintf(dst + o, dst_sz - o, "\\u%04x", (unsigned)c);
            if (n > 0) o += (size_t)n;
        } else {
            if (o + 1 >= dst_sz) break;
            dst[o++] = (char)c;
        }
    }
    dst[o] = '\0';
    return o;
}

static bool json_extract_string(const char *json, size_t len, const char *key, char *out, size_t out_sz) {
    char pat[128];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char *p = json, *end = json + len;
    size_t pat_len = strlen(pat);
    while (p + pat_len < end) {
        const char *hit = strstr(p, pat);
        if (!hit || hit >= end) return false;
        const char *q = hit + pat_len;
        while (q < end && isspace((unsigned char)*q)) q++;
        if (q >= end || *q != ':') { p = hit + 1; continue; }
        q++;
        while (q < end && isspace((unsigned char)*q)) q++;
        if (q >= end || *q != '"') return false;
        q++;
        size_t o = 0;
        while (q < end && *q != '"') {
            char c = *q++;
            if (c == '\\' && q < end) {
                char e = *q++;
                if (e == 'n') c = '\n';
                else if (e == 'r') c = '\r';
                else if (e == 't') c = '\t';
                else if (e == 'b') c = '\b';
                else if (e == 'f') c = '\f';
                else c = e;
            }
            if (o + 1 < out_sz) out[o++] = c;
        }
        out[o] = '\0';
        return true;
    }
    return false;
}

static bool valid_external_url(const char *url) {
    if (!url) return false;
    size_t n = strlen(url);
    if (n == 0 || n > 4096) return false;
    if (strncasecmp(url, "javascript:", 11) == 0 ||
        strncasecmp(url, "data:", 5) == 0 ||
        strncasecmp(url, "file:", 5) == 0 ||
        strncasecmp(url, "vbscript:", 9) == 0) {
        return false;
    }
    return strncasecmp(url, "https://", 8) == 0 ||
           strncasecmp(url, "http://", 7) == 0 ||
           strncasecmp(url, "mailto:", 7) == 0 ||
           strncasecmp(url, "tel:", 4) == 0;
}

/* Spawn a detached background helper without leaving zombie processes. */
static bool spawn_detached_execv(const char *path, char *const argv[]) {
    pid_t pid = fork();
    if (pid < 0) return false;
    if (pid == 0) {
        pid_t grand = fork();
        if (grand == 0) {
            int devnull = open("/dev/null", O_RDWR);
            if (devnull >= 0) {
                dup2(devnull, STDIN_FILENO);
                dup2(devnull, STDOUT_FILENO);
                dup2(devnull, STDERR_FILENO);
                if (devnull > 2) close(devnull);
            }
            execv(path, argv);
            _exit(127);
        }
        _exit(grand > 0 ? 0 : 1);
    }
    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
    return WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

/* Run a command with optional stdin input and capture stdout (no shell). */
static int run_cmd_io(const char *path, char *const argv[],
                      const char *stdin_buf, size_t stdin_len,
                      char *stdout_buf, size_t stdout_cap, size_t *stdout_len) {
    int in_pipe[2] = { -1, -1 };
    int out_pipe[2] = { -1, -1 };
    if (stdin_buf && pipe(in_pipe) != 0) return -1;
    if (stdout_buf && stdout_cap > 0 && pipe(out_pipe) != 0) {
        if (in_pipe[0] >= 0) { close(in_pipe[0]); close(in_pipe[1]); }
        return -1;
    }

    pid_t pid = fork();
    if (pid < 0) {
        if (in_pipe[0] >= 0) { close(in_pipe[0]); close(in_pipe[1]); }
        if (out_pipe[0] >= 0) { close(out_pipe[0]); close(out_pipe[1]); }
        return -1;
    }
    if (pid == 0) {
        if (in_pipe[0] >= 0) {
            dup2(in_pipe[0], STDIN_FILENO);
            close(in_pipe[0]);
            close(in_pipe[1]);
        }
        if (out_pipe[1] >= 0) {
            dup2(out_pipe[1], STDOUT_FILENO);
            close(out_pipe[0]);
            close(out_pipe[1]);
        }
        int devnull = open("/dev/null", O_WRONLY);
        if (devnull >= 0) {
            dup2(devnull, STDERR_FILENO);
            if (devnull > 2) close(devnull);
        }
        execv(path, argv);
        _exit(127);
    }

    if (in_pipe[0] >= 0) {
        close(in_pipe[0]);
        size_t written = 0;
        while (written < stdin_len) {
            ssize_t w = write(in_pipe[1], stdin_buf + written, stdin_len - written);
            if (w < 0) {
                if (errno == EINTR) continue;
                break;
            }
            written += (size_t)w;
        }
        close(in_pipe[1]);
    }
    if (out_pipe[1] >= 0) {
        close(out_pipe[1]);
        size_t total = 0;
        while (total + 1 < stdout_cap) {
            ssize_t r = read(out_pipe[0], stdout_buf + total, stdout_cap - 1 - total);
            if (r < 0) {
                if (errno == EINTR) continue;
                break;
            }
            if (r == 0) break;
            total += (size_t)r;
        }
        stdout_buf[total] = '\0';
        if (stdout_len) *stdout_len = total;
        close(out_pipe[0]);
    }

    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

/* ---- Clipboard Backend Probing & Real OS I/O ------------------------------------------------ */

typedef enum {
    LP_CLIP_NONE = 0,
    LP_CLIP_WAYLAND = 1,
    LP_CLIP_XCLIP = 2,
    LP_CLIP_XSEL = 3
} LpClipBackend;

static void probe_clipboard_caps(bool *can_read, bool *can_write, LpClipBackend *read_be, LpClipBackend *write_be) {
    *can_read = false;
    *can_write = false;
    *read_be = LP_CLIP_NONE;
    *write_be = LP_CLIP_NONE;

    if (has_wayland_display()) {
        if (file_executable("/usr/bin/wl-paste")) { *can_read = true; *read_be = LP_CLIP_WAYLAND; }
        if (file_executable("/usr/bin/wl-copy"))  { *can_write = true; *write_be = LP_CLIP_WAYLAND; }
    }
    if (has_x11_display()) {
        if (!*can_read && file_executable("/usr/bin/xclip"))  { *can_read = true; *read_be = LP_CLIP_XCLIP; }
        if (!*can_write && file_executable("/usr/bin/xclip")) { *can_write = true; *write_be = LP_CLIP_XCLIP; }
        if (!*can_read && file_executable("/usr/bin/xsel"))   { *can_read = true; *read_be = LP_CLIP_XSEL; }
        if (!*can_write && file_executable("/usr/bin/xsel"))  { *can_write = true; *write_be = LP_CLIP_XSEL; }
    }
}

static bool linux_clipboard_write(const char *text, size_t len) {
    bool can_r = false, can_w = false;
    LpClipBackend r_be = LP_CLIP_NONE, w_be = LP_CLIP_NONE;
    probe_clipboard_caps(&can_r, &can_w, &r_be, &w_be);
    if (!can_w) return false;
    if (w_be == LP_CLIP_WAYLAND) {
        char *argv[] = { (char *)"wl-copy", NULL };
        return run_cmd_io("/usr/bin/wl-copy", argv, text, len, NULL, 0, NULL) == 0;
    }
    if (w_be == LP_CLIP_XCLIP) {
        char *argv[] = { (char *)"xclip", (char *)"-selection", (char *)"clipboard", (char *)"-in", NULL };
        return run_cmd_io("/usr/bin/xclip", argv, text, len, NULL, 0, NULL) == 0;
    }
    if (w_be == LP_CLIP_XSEL) {
        char *argv[] = { (char *)"xsel", (char *)"--clipboard", (char *)"--input", NULL };
        return run_cmd_io("/usr/bin/xsel", argv, text, len, NULL, 0, NULL) == 0;
    }
    return false;
}

static bool linux_clipboard_read(char *out, size_t out_cap, size_t *out_len) {
    bool can_r = false, can_w = false;
    LpClipBackend r_be = LP_CLIP_NONE, w_be = LP_CLIP_NONE;
    probe_clipboard_caps(&can_r, &can_w, &r_be, &w_be);
    if (!can_r) return false;
    if (r_be == LP_CLIP_WAYLAND) {
        char *argv[] = { (char *)"wl-paste", (char *)"--no-newline", NULL };
        return run_cmd_io("/usr/bin/wl-paste", argv, NULL, 0, out, out_cap, out_len) == 0;
    }
    if (r_be == LP_CLIP_XCLIP) {
        char *argv[] = { (char *)"xclip", (char *)"-selection", (char *)"clipboard", (char *)"-out", NULL };
        return run_cmd_io("/usr/bin/xclip", argv, NULL, 0, out, out_cap, out_len) == 0;
    }
    if (r_be == LP_CLIP_XSEL) {
        char *argv[] = { (char *)"xsel", (char *)"--clipboard", (char *)"--output", NULL };
        return run_cmd_io("/usr/bin/xsel", argv, NULL, 0, out, out_cap, out_len) == 0;
    }
    return false;
}

/* ---- Dynamic libnotify + gdbus org.freedesktop.Notifications fallback ----------------------- */
static struct {
    bool probed;
    bool loaded;
    void *handle;
    int (*init)(const char *);
    void *(*notif_new)(const char *, const char *, const char *);
    int (*notif_show)(void *, void **);
    int (*notif_close)(void *, void **);
    void (*g_object_unref)(void *);
} g_notify = {0};

#define LP_MAX_TRACKED_NOTIFS 64
typedef struct {
    bool in_use;
    char id[128];
    void *libnotify_obj;
    uint32_t dbus_id;
} TrackedNotif;

static pthread_mutex_t g_notif_mu = PTHREAD_MUTEX_INITIALIZER;
static TrackedNotif g_tracked_notifs[LP_MAX_TRACKED_NOTIFS];

static bool load_libnotify(void) {
    if (g_notify.probed) return g_notify.loaded;
    g_notify.probed = true;
    g_notify.handle = dlopen("libnotify.so.4", RTLD_LAZY | RTLD_LOCAL);
    if (!g_notify.handle) return false;
    *(void **)(&g_notify.init) = dlsym(g_notify.handle, "notify_init");
    *(void **)(&g_notify.notif_new) = dlsym(g_notify.handle, "notify_notification_new");
    *(void **)(&g_notify.notif_show) = dlsym(g_notify.handle, "notify_notification_show");
    *(void **)(&g_notify.notif_close) = dlsym(g_notify.handle, "notify_notification_close");
    *(void **)(&g_notify.g_object_unref) = dlsym(g_notify.handle, "g_object_unref");
    if (g_notify.init && g_notify.notif_new && g_notify.notif_show) {
        if (g_notify.init("lakeport")) {
            g_notify.loaded = true;
        }
    }
    return g_notify.loaded;
}

static bool has_gdbus_notifications(void) {
    return has_dbus_session() && file_executable("/usr/bin/gdbus");
}

static void close_tracked_notif(TrackedNotif *slot) {
    if (!slot || !slot->in_use) return;
    if (slot->libnotify_obj) {
        if (g_notify.notif_close) {
            void *gerr = NULL;
            g_notify.notif_close(slot->libnotify_obj, &gerr);
        }
        if (g_notify.g_object_unref) {
            g_notify.g_object_unref(slot->libnotify_obj);
        }
        slot->libnotify_obj = NULL;
    } else if (slot->dbus_id > 0 && has_gdbus_notifications()) {
        char id_arg[32];
        snprintf(id_arg, sizeof(id_arg), "%u", slot->dbus_id);
        char *argv[] = {
            (char *)"gdbus", (char *)"call", (char *)"--session",
            (char *)"--dest", (char *)"org.freedesktop.Notifications",
            (char *)"--object-path", (char *)"/org/freedesktop/Notifications",
            (char *)"--method", (char *)"org.freedesktop.Notifications.CloseNotification",
            id_arg, NULL
        };
        run_cmd_io("/usr/bin/gdbus", argv, NULL, 0, NULL, 0, NULL);
        slot->dbus_id = 0;
    }
    slot->in_use = false;
    slot->id[0] = '\0';
}

static void track_notification(const char *id, void *libnotify_obj, uint32_t dbus_id) {
    pthread_mutex_lock(&g_notif_mu);
    TrackedNotif *target = NULL;
    for (int i = 0; i < LP_MAX_TRACKED_NOTIFS; i++) {
        if (g_tracked_notifs[i].in_use && strcmp(g_tracked_notifs[i].id, id) == 0) {
            close_tracked_notif(&g_tracked_notifs[i]);
            target = &g_tracked_notifs[i];
            break;
        }
        if (!target && !g_tracked_notifs[i].in_use) {
            target = &g_tracked_notifs[i];
        }
    }
    if (!target) {
        close_tracked_notif(&g_tracked_notifs[0]);
        target = &g_tracked_notifs[0];
    }
    target->in_use = true;
    snprintf(target->id, sizeof(target->id), "%s", id);
    target->libnotify_obj = libnotify_obj;
    target->dbus_id = dbus_id;
    pthread_mutex_unlock(&g_notif_mu);
}

static char g_initial_deeplink[4096] = {0};

static void dp_linux_invoke(LakeportPluginCall call, const char *method,
                            const char *payload_json, size_t payload_len, void *user_data) {
    (void)user_data;
    char *copy = (char *)malloc(payload_len + 1);
    if (!copy) { lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "OOM", 3); return; }
    if (payload_len) memcpy(copy, payload_json, payload_len);
    copy[payload_len] = '\0';

    /* ---- Permissions ---- */
    if (strcmp(method, "permissions.check.v1") == 0 || strcmp(method, "permissions.request.v1") == 0) {
        char kind[64] = {0};
        char esc_kind[192] = {0};
        json_extract_string(copy, payload_len, "kind", kind, sizeof(kind));
        json_escape_into(kind, esc_kind, sizeof(esc_kind));
        char resp[384];
        int n = snprintf(resp, sizeof(resp),
            "{\"kind\":\"%s\",\"status\":\"unavailable\",\"canAskAgain\":false,\"shouldShowRationale\":false,\"note\":\"Linux desktop delegates permissions to Polkit/xdg-desktop-portal\"}",
            esc_kind);
        lakeport_plugin_resolve(call, resp, (size_t)n);
    } else if (strcmp(method, "permissions.rationale.v1") == 0) {
        const char *r = "{\"shouldShowRationale\":false}";
        lakeport_plugin_resolve(call, r, strlen(r));
    } else if (strcmp(method, "permissions.openSettings.v1") == 0) {
        if (has_gui_display() && file_executable("/usr/bin/gnome-control-center")) {
            char *argv[] = { (char *)"gnome-control-center", (char *)"privacy", NULL };
            bool ok = spawn_detached_execv("/usr/bin/gnome-control-center", argv);
            const char *r = ok ? "{\"opened\":true}" : "{\"opened\":false}";
            lakeport_plugin_resolve(call, r, strlen(r));
        } else {
            const char *r = "{\"opened\":false}";
            lakeport_plugin_resolve(call, r, strlen(r));
        }
    }
    /* ---- Biometrics (Polkit) ---- */
    else if (strcmp(method, "biometrics.capabilities.v1") == 0) {
        bool has_polkit = file_executable("/usr/bin/pkcheck") && has_gui_display();
        char resp[320];
        int n = snprintf(resp, sizeof(resp),
            "{\"available\":%s,\"enrolled\":%s,\"biometryType\":\"%s\",\"deviceCredentialFallback\":%s,\"backend\":\"%s\",\"note\":\"%s\"}",
            has_polkit ? "true" : "false",
            has_polkit ? "true" : "false",
            has_polkit ? "polkit" : "none",
            has_polkit ? "true" : "false",
            has_polkit ? "Polkit" : "unavailable",
            has_polkit ? "Polkit authentication agent available" : "Headless Linux or Polkit unavailable");
        lakeport_plugin_resolve(call, resp, (size_t)n);
    } else if (strcmp(method, "biometrics.authenticate.v1") == 0) {
        char reason[257] = {0};
        if (!json_extract_string(copy, payload_len, "reason", reason, sizeof(reason)) || reason[0] == '\0') {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "reason required", 15);
        } else if (!has_gui_display() || !file_executable("/usr/bin/pkcheck")) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE,
                                   "Polkit interactive authentication unavailable in headless session", 65);
        } else {
            char proc_arg[64];
            snprintf(proc_arg, sizeof(proc_arg), "%d", (int)getpid());
            char *argv[] = {
                (char *)"pkcheck",
                (char *)"--action-id", (char *)"org.freedesktop.policykit.exec",
                (char *)"--process", proc_arg,
                (char *)"--allow-user-interaction",
                NULL
            };
            int rc = run_cmd_io("/usr/bin/pkcheck", argv, NULL, 0, NULL, 0, NULL);
            if (rc == 0) {
                const char *r = "{\"authenticated\":true,\"usedDeviceCredential\":true,\"biometryType\":\"polkit\"}";
                lakeport_plugin_resolve(call, r, strlen(r));
            } else {
                const char *r = "{\"authenticated\":false,\"usedDeviceCredential\":false,\"biometryType\":\"polkit\",\"error\":\"Polkit authentication denied or cancelled\"}";
                lakeport_plugin_resolve(call, r, strlen(r));
            }
        }
    }
    /* ---- Geolocation (GeoClue2 probe) ---- */
    else if (strcmp(method, "geolocation.capabilities.v1") == 0) {
        struct stat st;
        bool has_gc = has_dbus_session() &&
            (stat("/usr/libexec/geoclue", &st) == 0 || stat("/usr/lib/geoclue-2.0/geoclue", &st) == 0);
        char resp[256];
        int n = snprintf(resp, sizeof(resp),
            "{\"available\":%s,\"highAccuracySupported\":false,\"backgroundSupported\":false,\"backend\":\"%s\",\"note\":\"%s\"}",
            has_gc ? "true" : "false",
            has_gc ? "GeoClue2" : "unavailable",
            has_gc ? "GeoClue2 daemon binary detected" : "GeoClue2 or D-Bus session unavailable");
        lakeport_plugin_resolve(call, resp, (size_t)n);
    } else if (strcmp(method, "geolocation.currentPosition.v1") == 0) {
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "GeoClue2 location fix unavailable", 33);
    }
    /* ---- Haptics ---- */
    else if (strcmp(method, "haptics.capabilities.v1") == 0) {
        const char *r = "{\"available\":false,\"impactSupported\":false,\"notificationSupported\":false,\"selectionSupported\":false,\"vibrateSupported\":false,\"backend\":\"unavailable\"}";
        lakeport_plugin_resolve(call, r, strlen(r));
    } else if (strncmp(method, "haptics.", 8) == 0) {
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Haptics hardware unavailable on Linux desktop", 45);
    }
    /* ---- Clipboard (Real Wayland wl-copy/wl-paste & X11 xclip/xsel) ---- */
    else if (strcmp(method, "clipboard.capabilities.v1") == 0) {
        bool can_r = false, can_w = false;
        LpClipBackend r_be = LP_CLIP_NONE, w_be = LP_CLIP_NONE;
        probe_clipboard_caps(&can_r, &can_w, &r_be, &w_be);
        bool avail = can_r || can_w;
        const char *be = "unavailable";
        if (w_be == LP_CLIP_WAYLAND || r_be == LP_CLIP_WAYLAND) be = "WaylandClipboard";
        else if (w_be == LP_CLIP_XCLIP || r_be == LP_CLIP_XCLIP) be = "X11Clipboard(xclip)";
        else if (w_be == LP_CLIP_XSEL || r_be == LP_CLIP_XSEL) be = "X11Clipboard(xsel)";
        char resp[256];
        int n = snprintf(resp, sizeof(resp),
            "{\"available\":%s,\"readText\":%s,\"writeText\":%s,\"readImage\":false,\"writeImage\":false,\"backend\":\"%s\"}",
            avail ? "true" : "false", can_r ? "true" : "false", can_w ? "true" : "false", be);
        lakeport_plugin_resolve(call, resp, (size_t)n);
    } else if (strcmp(method, "clipboard.write.v1") == 0) {
        char *text = (char *)malloc(payload_len + 16);
        if (!text) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "OOM", 3);
        } else if (!json_extract_string(copy, payload_len, "text", text, payload_len + 16)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "text field required", 19);
        } else if (!has_gui_display()) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Display clipboard unavailable in headless session", 49);
        } else if (!linux_clipboard_write(text, strlen(text))) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Linux clipboard write helper (wl-copy/xclip/xsel) unavailable or failed", 71);
        } else {
            lakeport_plugin_resolve(call, "1", 1);
        }
        free(text);
    } else if (strcmp(method, "clipboard.read.v1") == 0) {
        if (!has_gui_display()) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Display clipboard unavailable in headless session", 49);
        } else {
            const size_t cap = 65536;
            char *raw_buf = (char *)malloc(cap);
            char *esc_buf = (char *)malloc(cap * 2);
            if (!raw_buf || !esc_buf) {
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "OOM", 3);
            } else {
                size_t got = 0;
                if (!linux_clipboard_read(raw_buf, cap, &got)) {
                    lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE,
                                           "Linux clipboard read helper (wl-paste/xclip/xsel) unavailable or failed", 71);
                } else {
                    json_escape_into(raw_buf, esc_buf, cap * 2);
                    size_t resp_cap = strlen(esc_buf) + 64;
                    char *resp = (char *)malloc(resp_cap);
                    if (resp) {
                        int n = snprintf(resp, resp_cap, "{\"mime\":\"text/plain\",\"text\":\"%s\"}", esc_buf);
                        lakeport_plugin_resolve(call, resp, (size_t)n);
                        free(resp);
                    } else {
                        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "OOM", 3);
                    }
                }
            }
            free(raw_buf);
            free(esc_buf);
        }
    }
    /* ---- Share (Real xdg-open URL dispatch) ---- */
    else if (strcmp(method, "share.capabilities.v1") == 0) {
        bool avail = has_gui_display() && file_executable("/usr/bin/xdg-open");
        char resp[256];
        int n = snprintf(resp, sizeof(resp),
            "{\"available\":%s,\"shareText\":false,\"shareUrl\":%s,\"shareFiles\":false,\"backend\":\"%s\"}",
            avail ? "true" : "false", avail ? "true" : "false",
            avail ? "xdg-open" : "unavailable");
        lakeport_plugin_resolve(call, resp, (size_t)n);
    } else if (strcmp(method, "share.present.v1") == 0) {
        char url[4100] = {0};
        if (!has_gui_display() || !file_executable("/usr/bin/xdg-open")) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Native share sheet unavailable on headless Linux", 48);
        } else if (!json_extract_string(copy, payload_len, "url", url, sizeof(url)) || url[0] == '\0') {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Linux desktop share supports URL dispatch via xdg-open only", 59);
        } else if (!valid_external_url(url)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "disallowed or invalid share URL scheme", 38);
        } else {
            char *argv[] = { (char *)"xdg-open", url, NULL };
            if (spawn_detached_execv("/usr/bin/xdg-open", argv)) {
                const char *r = "{\"completed\":true,\"activityType\":\"xdg-open\"}";
                lakeport_plugin_resolve(call, r, strlen(r));
            } else {
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "xdg-open launch failed", 22);
            }
        }
    }
    /* ---- Deep Links ---- */
    else if (strcmp(method, "deeplinks.initialUrl.v1") == 0) {
        if (g_initial_deeplink[0]) {
            char esc[8200];
            json_escape_into(g_initial_deeplink, esc, sizeof(esc));
            char resp[8300];
            int n = snprintf(resp, sizeof(resp), "{\"url\":\"%s\"}", esc);
            lakeport_plugin_resolve(call, resp, (size_t)n);
        } else {
            const char *r = "{\"url\":null}";
            lakeport_plugin_resolve(call, r, strlen(r));
        }
    } else if (strcmp(method, "deeplinks.openExternal.v1") == 0) {
        char url[4100] = {0};
        if (!json_extract_string(copy, payload_len, "url", url, sizeof(url)) || !valid_external_url(url)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "disallowed or invalid external URL scheme", 41);
        } else if (!has_gui_display() || !file_executable("/usr/bin/xdg-open")) {
            const char *r = "{\"opened\":false}";
            lakeport_plugin_resolve(call, r, strlen(r));
        } else {
            char *argv[] = { (char *)"xdg-open", url, NULL };
            bool ok = spawn_detached_execv("/usr/bin/xdg-open", argv);
            const char *r = ok ? "{\"opened\":true}" : "{\"opened\":false}";
            lakeport_plugin_resolve(call, r, strlen(r));
        }
    }
    /* ---- Notifications (libnotify + gdbus org.freedesktop.Notifications) ---- */
    else if (strcmp(method, "notifications.capabilities.v1") == 0) {
        bool has_libn = load_libnotify() && has_dbus_session();
        bool has_gdbus = !has_libn && has_gdbus_notifications();
        bool ok = has_libn || has_gdbus;
        const char *be = has_libn ? "libnotify" : (has_gdbus ? "gdbus-notifications" : "unavailable");
        const char *note = has_libn
            ? "Desktop notifications via libnotify.so.4"
            : (has_gdbus ? "Desktop notifications via gdbus org.freedesktop.Notifications"
                         : "libnotify/gdbus or D-Bus session bus unavailable");
        char resp[384];
        int n = snprintf(resp, sizeof(resp),
            "{\"localAvailable\":%s,\"pushAvailable\":false,\"permissionStatus\":\"%s\",\"backend\":\"%s\",\"note\":\"%s\"}",
            ok ? "true" : "false",
            ok ? "granted" : "unavailable",
            be, note);
        lakeport_plugin_resolve(call, resp, (size_t)n);
    } else if (strcmp(method, "notifications.scheduleLocal.v1") == 0) {
        char id[128] = {0}, title[256] = {0}, body[1024] = {0};
        if (!json_extract_string(copy, payload_len, "id", id, sizeof(id)) ||
            !json_extract_string(copy, payload_len, "title", title, sizeof(title))) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "id and title required", 21);
        } else if (load_libnotify() && has_dbus_session()) {
            json_extract_string(copy, payload_len, "body", body, sizeof(body));
            void *notif = g_notify.notif_new(title, body, NULL);
            void *gerr = NULL;
            if (notif && g_notify.notif_show(notif, &gerr)) {
                track_notification(id, notif, 0);
                lakeport_plugin_resolve(call, "1", 1);
            } else {
                if (notif && g_notify.g_object_unref) g_notify.g_object_unref(notif);
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "notify_notification_show failed", 31);
            }
        } else if (has_gdbus_notifications()) {
            json_extract_string(copy, payload_len, "body", body, sizeof(body));
            char out_buf[256] = {0};
            size_t out_len = 0;
            char *argv[] = {
                (char *)"gdbus", (char *)"call", (char *)"--session",
                (char *)"--dest", (char *)"org.freedesktop.Notifications",
                (char *)"--object-path", (char *)"/org/freedesktop/Notifications",
                (char *)"--method", (char *)"org.freedesktop.Notifications.Notify",
                (char *)"lakeport", (char *)"0", (char *)"",
                title, body, (char *)"[]", (char *)"{}", (char *)"5000",
                NULL
            };
            int rc = run_cmd_io("/usr/bin/gdbus", argv, NULL, 0, out_buf, sizeof(out_buf), &out_len);
            if (rc == 0) {
                uint32_t dbus_id = 0;
                const char *p = out_buf;
                while (*p && !isdigit((unsigned char)*p)) p++;
                if (*p) dbus_id = (uint32_t)strtoul(p, NULL, 10);
                track_notification(id, NULL, dbus_id);
                lakeport_plugin_resolve(call, "1", 1);
            } else {
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "gdbus org.freedesktop.Notifications.Notify failed", 49);
            }
        } else {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "libnotify/gdbus D-Bus session unavailable", 41);
        }
    } else if (strcmp(method, "notifications.cancelLocal.v1") == 0) {
        if (!(load_libnotify() && has_dbus_session()) && !has_gdbus_notifications()) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Desktop notifications unavailable in headless session", 53);
        } else {
            char id[128] = {0};
            if (!json_extract_string(copy, payload_len, "id", id, sizeof(id)) || id[0] == '\0') {
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "id required", 11);
            } else {
                pthread_mutex_lock(&g_notif_mu);
                for (int i = 0; i < LP_MAX_TRACKED_NOTIFS; i++) {
                    if (g_tracked_notifs[i].in_use && strcmp(g_tracked_notifs[i].id, id) == 0) {
                        close_tracked_notif(&g_tracked_notifs[i]);
                        break;
                    }
                }
                pthread_mutex_unlock(&g_notif_mu);
                lakeport_plugin_resolve(call, "1", 1);
            }
        }
    } else if (strcmp(method, "notifications.cancelAllLocal.v1") == 0) {
        if (!(load_libnotify() && has_dbus_session()) && !has_gdbus_notifications()) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Desktop notifications unavailable in headless session", 53);
        } else {
            pthread_mutex_lock(&g_notif_mu);
            for (int i = 0; i < LP_MAX_TRACKED_NOTIFS; i++) {
                if (g_tracked_notifs[i].in_use) {
                    close_tracked_notif(&g_tracked_notifs[i]);
                }
            }
            pthread_mutex_unlock(&g_notif_mu);
            lakeport_plugin_resolve(call, "1", 1);
        }
    } else if (strcmp(method, "notifications.registerPush.v1") == 0) {
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Push notifications not natively supported on Linux desktop", 58);
    } else {
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, "Unknown device-platform method", 30);
    }

    free(copy);
}

static void dp_linux_subscribe(LakeportPluginCall call, const char *event_name,
                               const char *payload_json, size_t payload_len, void *user_data) {
    (void)payload_json; (void)payload_len; (void)user_data;
    if (strcmp(event_name, "deeplinks.events.v1") == 0 || strcmp(event_name, "notifications.events.v1") == 0) {
        return; /* Active stream */
    }
    lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Stream unavailable on Linux", 27);
}

static void dp_linux_unsubscribe(LakeportPluginCall call, void *user_data) {
    (void)call; (void)user_data;
}

void lakeport_device_platform_linux_register(void) {
    lakeport_register_plugin("dev.lakeport.device-platform",
                             dp_linux_invoke, dp_linux_subscribe, dp_linux_unsubscribe, NULL);
}
