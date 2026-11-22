/*
 * Lakeport Desktop (Windows) — CLI Parsing, App Metadata, Receipt & Headless WIC PNG Renderer
 */

static double now_ms(void) {
    static LARGE_INTEGER freq = {};
    if (freq.QuadPart == 0) QueryPerformanceFrequency(&freq);
    LARGE_INTEGER c;
    QueryPerformanceCounter(&c);
    return (double)c.QuadPart * 1000.0 / (double)freq.QuadPart;
}

static bool config_error(const char *field) {
    fprintf(stderr, LPW_LOG_PREFIX "fatal: invalid, missing or unallocatable configuration: %s\n", field);
    return false;
}

static wchar_t *config_wide(const char *s) {
    if (!s) return NULL;
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, NULL, 0);
    if (!n) return NULL;
    wchar_t *w = (wchar_t *)malloc((size_t)n * sizeof(wchar_t));
    if (w && !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, w, n)) {
        free(w);
        w = NULL;
    }
    if (!w) config_error("UTF8 to UTF16 conversion/allocation");
    return w;
}

static char *exact_copy(const char *s) {
    if (!s) return NULL;
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, NULL, 0);
    if (!n) return NULL;
    return _strdup(s);
}

static char *join_path(const char *base, const char *leaf) {
    size_t a = strlen(base), b = strlen(leaf);
    if (a > SIZE_MAX - b - 2) return NULL;
    char *p = (char *)malloc(a + b + 2);
    if (p) {
        memcpy(p, base, a);
        p[a] = '\\';
        memcpy(p + a + 1, leaf, b + 1);
    }
    return p;
}

static char *resolve_exe_dir(void) {
    for (DWORD cap = 256; cap <= 32768; cap *= 2) {
        wchar_t *w = (wchar_t *)calloc(cap, sizeof(wchar_t));
        if (!w) return NULL;
        DWORD n = GetModuleFileNameW(NULL, w, cap);
        if (n && n < cap) {
            wchar_t *sl = wcsrchr(w, L'\\');
            if (!sl) {
                free(w);
                return NULL;
            }
            *sl = 0;
            int bytes = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, w, -1, NULL, 0, NULL, NULL);
            char *u = bytes ? (char *)malloc((size_t)bytes) : NULL;
            if (u && !WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, w, -1, u, bytes, NULL, NULL)) {
                free(u);
                u = NULL;
            }
            free(w);
            return u;
        }
        free(w);
        if (!n) return NULL;
    }
    return NULL;
}

static bool decimal_u32(const char *s, size_t n, uint32_t *out) {
    if (!n) return false;
    uint32_t x = 0;
    for (size_t i = 0; i < n; i++) {
        if (s[i] < '0' || s[i] > '9') return false;
        uint32_t d = (uint32_t)(s[i] - '0');
        if (x > (UINT32_MAX - d) / 10) return false;
        x = x * 10 + d;
    }
    *out = x;
    return true;
}

static bool meta_u32(const JmVal *v, uint32_t *out) {
    return v && v->type == JM_NUMBER && decimal_u32(v->str, v->str_len, out);
}

static bool meta_string(const JmVal *obj, const char *key, char **out) {
    const JmVal *v = jm_get(obj, key);
    if (!v || v->type != JM_STRING || !v->str_len || memchr(v->str, 0, v->str_len)) return false;
    *out = exact_copy(v->str);
    return *out != NULL;
}

static bool parse_app_metadata(HostConfig *cfg, const char *raw, size_t len) {
    char error[256];
    JmVal *v = jm_parse(raw, len, error, sizeof error);
    if (!v) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: package JSON: %s\n", error);
        return false;
    }
    const JmVal *schema = jm_get(v, "schema");
    bool ok = v->type == JM_OBJECT && schema && schema->type == JM_STRING &&
              schema->str_len == strlen("lakeport.windows-app/2") &&
              !memcmp(schema->str, "lakeport.windows-app/2", schema->str_len);
    /* Reject NUL-bearing keys, including unrecognized keys, before C API use. */
    for (size_t i = 0; i < v->count && ok; i++) {
        if (v->keys && memchr(v->keys[i], 0, v->key_lens[i])) ok = false;
    }
    ok = ok && meta_string(v, "name", &cfg->app_name) &&
         meta_string(v, "title", &cfg->title) &&
         meta_string(v, "bundleId", &cfg->bundle_id);
    char *sheet = NULL;
    ok = ok && meta_string(v, "stylesheet", &sheet);
    if (ok && cfg->exe_dir) {
        cfg->css_path = join_path(cfg->exe_dir, sheet);
        ok = cfg->css_path != NULL;
    }
    free(sheet);
    const JmVal *ep = jm_get(v, "hostEpoch");
    ok = ok && ep && ep->type == JM_ARRAY && ep->count == 3 &&
         meta_u32(ep->items[0], &cfg->epoch.owner) &&
         meta_u32(ep->items[1], &cfg->epoch.lifetime) &&
         meta_u32(ep->items[2], &cfg->epoch.reload);
    ok = ok && meta_u32(jm_get(v, "publicCap"), &cfg->public_cap) &&
         meta_u32(jm_get(v, "heldCap"), &cfg->held_cap);
    ok = ok && cfg->public_cap >= LP_MIN_PUBLIC_CAP &&
         cfg->public_cap <= LP_MAX_FRAME_BYTES &&
         cfg->held_cap <= LP_MAX_FRAME_BYTES;
    uint32_t w = 0, h = 0;
    ok = ok && meta_u32(jm_get(v, "width"), &w) &&
         meta_u32(jm_get(v, "height"), &h) &&
         w >= 64 && h >= 64 && w <= INT_MAX && h <= INT_MAX;
    if (ok) {
        cfg->width = (int)w;
        cfg->height = (int)h;
    }
    jm_free(v);
    return ok || config_error("package metadata");
}

static bool load_app_json(HostConfig *cfg) {
    char *path = join_path(cfg->exe_dir, "lakeport-app.json");
    if (!path) return config_error("metadata path");
    size_t len = 0;
    uint8_t *raw = lpw_read_file(path, &len);
    free(path);
    if (!raw) return config_error("required lakeport-app.json");
    bool ok = parse_app_metadata(cfg, (char *)raw, len);
    free(raw);
    return ok;
}

static bool push_cli_action(HostConfig *cfg, CliActionKind kind, uint32_t serial, const char *text) {
    char *owned = text ? exact_copy(text) : NULL;
    if (text && !owned) return config_error("action text");
    if (cfg->action_count == cfg->action_cap) {
        if (cfg->action_cap > SIZE_MAX / 2 / sizeof(CliAction)) {
            free(owned);
            return config_error("action capacity");
        }
        size_t nc = cfg->action_cap ? cfg->action_cap * 2 : 8;
        CliAction *arr = (CliAction *)realloc(cfg->actions, nc * sizeof(CliAction));
        if (!arr) {
            free(owned);
            return config_error("action allocation");
        }
        cfg->actions = arr;
        cfg->action_cap = nc;
    }
    CliAction a = {kind, serial, owned};
    cfg->actions[cfg->action_count++] = a;
    return true;
}

static bool cli_double(const char *s, double *out) {
    char *end = NULL;
    errno = 0;
    double x = strtod(s, &end);
    if (!*s || !end || *end || errno || !isfinite(x) || x < 0 || x > UINT_MAX) return false;
    *out = x;
    return true;
}

static void print_usage(const char *argv0) {
    fprintf(stdout,
            "Usage: %s [options]\n"
            "  --screenshot <out.png>     Headless deterministic PNG (alias: --headless-png); no window\n"
            "  --width <px> --height <px> Viewport in CSS px (required lakeport-app.json; maximum 16384 per axis)\n"
            "  --dark | --light           prefers-color-scheme\n"
            "  --url <path> | --route <path> | lakeport://<path>   Initial deep link (Named.navigate = 3)\n"
            "  --click-serial <id>        Scripted press on ViewMirror node id\n"
            "  --click-text <label>       Scripted press on the enabled button with this label\n"
            "  --input-serial <id> <txt>  Scripted edit of an input node\n"
            "  --anim-ms <t>              Headless: sample CSS animations at t ms (default: static style)\n"
            "  --receipt <file.json>      Headless: write render statistics JSON\n"
            "  --smoke-seconds <s>        Interactive: close the window after s seconds (smoke tests)\n"
            "  --no-flush-effects         Headless: do not flush sleepMs timers immediately\n"
            "  --css <bundle.lpcss>       Override the binary stylesheet path\n",
            argv0);
}

static bool parse_cli(int argc, char **argv, HostConfig *cfg) {
    memset(cfg, 0, sizeof(*cfg));
    cfg->flush_effects = true;
    cfg->anim_ms = -1;
    cfg->exe_dir = resolve_exe_dir();
    if (!cfg->exe_dir) return config_error("executable directory");
    if (!load_app_json(cfg)) return false;

    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        if ((strcmp(a, "--screenshot") == 0 || strcmp(a, "--headless-png") == 0) && i + 1 < argc) {
            cfg->headless = true;
            free(cfg->headless_png);
            cfg->headless_png = exact_copy(argv[++i]);
        } else if (strcmp(a, "--receipt") == 0 && i + 1 < argc) {
            free(cfg->receipt_path);
            cfg->receipt_path = exact_copy(argv[++i]);
        } else if (strcmp(a, "--width") == 0 && i + 1 < argc) {
            uint32_t n;
            const char *v = argv[++i];
            if (!decimal_u32(v, strlen(v), &n) || n < 64 || n > INT_MAX) return config_error("--width");
            cfg->width = (int)n;
        } else if (strcmp(a, "--height") == 0 && i + 1 < argc) {
            uint32_t n;
            const char *v = argv[++i];
            if (!decimal_u32(v, strlen(v), &n) || n < 64 || n > INT_MAX) return config_error("--height");
            cfg->height = (int)n;
        } else if (strcmp(a, "--expect-text") == 0 && i + 1 < argc) {
            if (!push_cli_action(cfg, ACT_EXPECT_TEXT, 0, argv[++i])) return false;
#ifdef LP_NATIVE_DEV
        } else if (strcmp(a, "--dev-watch") == 0 && i + 1 < argc) {
            free(cfg->dev_manifest);
            cfg->dev_manifest = exact_copy(argv[++i]);
        } else if (strcmp(a, "--dev-sequence") == 0 && i + 1 < argc) {
            const char *value = argv[++i];
            if (!decimal_u32(value, strlen(value), &cfg->dev_initial_sequence) || !cfg->dev_initial_sequence)
                return config_error("--dev-sequence");
        } else if (strcmp(a, "--dev-module-sha") == 0 && i + 1 < argc) {
            free(cfg->dev_initial_module_sha);
            cfg->dev_initial_module_sha = exact_copy(argv[++i]);
        } else if (strcmp(a, "--dev-session") == 0) {
            cfg->dev_session = true;
            cfg->headless = true;
        } else if (strcmp(a, "--dev-module") == 0 && i + 1 < argc) {
            if (!push_cli_action(cfg, ACT_DEV_MODULE, 0, argv[++i])) return false;
        } else if (strcmp(a, "--expect-stale-epoch") == 0) {
            if (!push_cli_action(cfg, ACT_EXPECT_STALE, 0, NULL)) return false;
#endif
        } else if (strcmp(a, "--dark") == 0) {
            cfg->dark = true;
        } else if (strcmp(a, "--light") == 0) {
            cfg->dark = false;
        } else if (strcmp(a, "--flush-effects") == 0) {
            cfg->flush_effects = true;
        } else if (strcmp(a, "--no-flush-effects") == 0) {
            cfg->flush_effects = false;
        } else if ((strcmp(a, "--url") == 0 || strcmp(a, "--route") == 0) && i + 1 < argc) {
            free(cfg->initial_url);
            cfg->initial_url = exact_copy(argv[++i]);
        } else if (strncmp(a, "lakeport://", 11) == 0) {
            free(cfg->initial_url);
            const char *path = a + 10;
            cfg->initial_url = exact_copy(*path ? path : "/");
        } else if (strcmp(a, "--css") == 0 && i + 1 < argc) {
            free(cfg->css_path);
            cfg->css_path = exact_copy(argv[++i]);
            if (!cfg->css_path) return config_error("--css");
        } else if (strcmp(a, "--epoch") == 0 && i + 1 < argc) {
            const char *p = argv[++i], *q = strchr(p, ','), *r = q ? strchr(q + 1, ',') : NULL;
            if (!q || !r ||
                !decimal_u32(p, (size_t)(q - p), &cfg->epoch.owner) ||
                !decimal_u32(q + 1, (size_t)(r - q - 1), &cfg->epoch.lifetime) ||
                !decimal_u32(r + 1, strlen(r + 1), &cfg->epoch.reload))
                return config_error("--epoch");
        } else if (strcmp(a, "--anim-ms") == 0 && i + 1 < argc) {
            if (!cli_double(argv[++i], &cfg->anim_ms)) return config_error("--anim-ms");
        } else if (strcmp(a, "--smoke-seconds") == 0 && i + 1 < argc) {
            if (!cli_double(argv[++i], &cfg->smoke_seconds) ||
                cfg->smoke_seconds > (double)USER_TIMER_MAXIMUM / 1000.0)
                return config_error("--smoke-seconds");
        } else if (strcmp(a, "--click-serial") == 0 && i + 1 < argc) {
            uint32_t n;
            const char *v = argv[++i];
            if (!decimal_u32(v, strlen(v), &n) || !push_cli_action(cfg, ACT_CLICK_SERIAL, n, NULL))
                return config_error("--click-serial");
        } else if (strcmp(a, "--click-text") == 0 && i + 1 < argc) {
            if (!push_cli_action(cfg, ACT_CLICK_TEXT, 0, argv[++i])) return false;
        } else if (strcmp(a, "--input-serial") == 0 && i + 2 < argc) {
            uint32_t s;
            const char *v = argv[++i];
            if (!decimal_u32(v, strlen(v), &s)) return config_error("--input-serial");
            const char *txt = argv[++i];
            if (!push_cli_action(cfg, ACT_INPUT_SERIAL, s, txt)) return false;
        } else if (strcmp(a, "--help") == 0 || strcmp(a, "-h") == 0) {
            print_usage(argv[0]);
            exit(0);
        } else {
            return config_error(a);
        }
        if ((cfg->headless && !cfg->headless_png && !cfg->dev_session) ||
            (strcmp(a, "--receipt") == 0 && !cfg->receipt_path) ||
            ((strcmp(a, "--url") == 0 || strcmp(a, "--route") == 0 || strncmp(a, "lakeport://", 11) == 0) &&
             !cfg->initial_url))
            return config_error(a);
    }
    if (cfg->width > 16384 || cfg->height > 16384)
        return config_error("viewport exceeds host graphics resource limit of 16384 per axis");
    return true;
}

static char *receipt_quote(const char *s) {
    size_t n = strlen(s);
    if (n > (SIZE_MAX - 3) / 6) return NULL;
    char *out = (char *)malloc(n * 6 + 3);
    if (!out) return NULL;
    char *p = out;
    *p++ = '"';
    static const char hex[] = "0123456789abcdef";
    for (size_t i = 0; i < n; i++) {
        unsigned char c = (unsigned char)s[i];
        if (c == '"' || c == '\\') {
            *p++ = '\\';
            *p++ = (char)c;
        } else if (c < 32) {
            *p++ = '\\';
            *p++ = 'u';
            *p++ = '0';
            *p++ = '0';
            *p++ = hex[c >> 4];
            *p++ = hex[c & 15];
        } else {
            *p++ = (char)c;
        }
    }
    *p++ = '"';
    *p = 0;
    return out;
}

static char *receipt_format(const char *fmt, ...) {
    va_list a, b;
    va_start(a, fmt);
    va_copy(b, a);
    int n = vsnprintf(NULL, 0, fmt, a);
    va_end(a);
    char *out = n >= 0 ? (char *)malloc((size_t)n + 1) : NULL;
    if (out && vsnprintf(out, (size_t)n + 1, fmt, b) != n) {
        free(out);
        out = NULL;
    }
    va_end(b);
    return out;
}

static bool dir_has_fonts(const char *dir) {
    std::string pat = std::string(dir) + "\\*.?tf";
    wchar_t *w = config_wide(pat.c_str());
    if (!w) return false;
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW(w, &fd);
    free(w);
    if (h == INVALID_HANDLE_VALUE) return false;
    FindClose(h);
    return true;
}
