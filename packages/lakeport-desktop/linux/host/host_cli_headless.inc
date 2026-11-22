/*
 * Lakeport Desktop (Linux C11) — CLI Option Parsing, App Manifest & Disk KV Store
 * Included by lakeport_linux_host.c (single-TU compatible).
 */

static char *resolve_exe_dir(const char *argv0) {
    size_t cap = 256;
    char *path = NULL;
    for (;;) {
        path = malloc(cap + 1);
        if (!path) return NULL;
        ssize_t n = readlink("/proc/self/exe", path, cap);
        if (n < 0) { free(path); path = argv0 ? realpath(argv0, NULL) : NULL; break; }
        if ((size_t)n < cap) { path[n] = 0; break; }
        free(path);
        if (cap > SIZE_MAX / 2 - 1) return NULL;
        cap *= 2;
    }
    if (!path) return NULL;
    char *slash = strrchr(path, '/');
    if (!slash) { free(path); return NULL; }
    slash[slash == path ? 1 : 0] = 0;
    /* Async platform tasks have PATH_MAX storage: refuse, never shorten. */
    if (strlen(path) >= PATH_MAX) { free(path); return NULL; }
    return path;
}
static char *config_path(const char *dir, const char *leaf) {
    size_t a = strlen(dir), b = strlen(leaf);
    if (a > SIZE_MAX - b - 2) return NULL;
    char *p = malloc(a + b + 2);
    if (p) { memcpy(p, dir, a); p[a]='/'; memcpy(p+a+1,leaf,b+1); }
    return p;
}
static bool config_string(char **dst, const char *src) {
    char *copy = strdup(src);
    if (!copy) return false;
    free(*dst); *dst = copy; return true;
}
static void config_free(HostConfig *cfg) {
    free(cfg->app_name); free(cfg->title); free(cfg->bundle_id);
    free(cfg->exe_dir); free(cfg->css_path);
    free(cfg->headless_png); free(cfg->initial_url); free(cfg->dev_manifest); free(cfg->dev_module_sha);
    for (size_t i=0;i<cfg->action_count;i++) free(cfg->actions[i].text);
    free(cfg->actions); memset(cfg,0,sizeof(*cfg));
}
static bool config_uint(const char *s, uint32_t *out) {
    if (!s || !*s || (s[0]=='0' && s[1])) return false;
    uint32_t n=0;
    for (;*s;s++) { if (*s<'0'||*s>'9'||n>(UINT32_MAX-(unsigned)(*s-'0'))/10) return false; n=n*10+(unsigned)(*s-'0'); }
    *out=n; return true;
}
static bool config_float(const char *s, double *out) {
    if (!s || !*s || isspace((unsigned char)*s) || *s=='+') return false;
    const char *q=s; if(*q=='-') q++;
    if(!isdigit((unsigned char)*q) || (*q=='0' && isdigit((unsigned char)q[1]))) return false;
    while(isdigit((unsigned char)*q)) q++;
    if(*q=='.'){q++;if(!isdigit((unsigned char)*q))return false;while(isdigit((unsigned char)*q))q++;}
    if(*q=='e'||*q=='E'){q++;if(*q=='+'||*q=='-')q++;if(!isdigit((unsigned char)*q))return false;while(isdigit((unsigned char)*q))q++;}
    if(*q) return false;
    char *end; errno=0; double n=strtod(s,&end);
    if (errno || *end || !isfinite(n) || fabs(n)>FLT_MAX) return false;
    *out=n; return true;
}
static uint8_t *read_entire_file(const char *path, size_t *out_len) {
    *out_len = 0;
    FILE *fp = fopen(path, "rb");
    if (!fp) return NULL;
    if (fseek(fp, 0, SEEK_END) != 0) {
        fclose(fp);
        return NULL;
    }
    long sz = ftell(fp);
    if (sz < 0 || (uintmax_t)sz >= SIZE_MAX) {
        fclose(fp);
        return NULL;
    }
    if (fseek(fp, 0, SEEK_SET) != 0) {
        fclose(fp);
        return NULL;
    }
    uint8_t *buf = malloc((size_t)sz + 1);
    if (!buf) {
        fclose(fp);
        return NULL;
    }
    size_t rd = sz > 0 ? fread(buf, 1, (size_t)sz, fp) : 0;
    bool failed = rd != (size_t)sz || ferror(fp);
    if (fclose(fp) != 0) failed = true;
    if (failed) { free(buf); return NULL; }
    buf[rd] = '\0';
    *out_len = rd;
    return buf;
}

static bool config_json_uint(const JmVal *v, uint32_t *out) {
    return v && v->type==JM_NUMBER && config_uint(v->str,out);
}
static bool load_app_json(HostConfig *cfg) {
    char *path=config_path(cfg->exe_dir,"lakeport-app.json");
    size_t len=0; uint8_t *raw=path?read_entire_file(path,&len):NULL; free(path);
    if (!raw) return false;
    char error[256]; JmVal *root=jm_parse((char *)raw,len,error,sizeof(error)); free(raw);
    const JmVal *schema=jm_get(root,"schema");
    bool ok=root && root->type==JM_OBJECT && schema && schema->type==JM_STRING &&
        schema->str_len==strlen("lakeport.linux-app/2") && !memcmp(schema->str,"lakeport.linux-app/2",schema->str_len);
    const char *keys[]={"name","title","bundleId"};
    char **dest[]={&cfg->app_name,&cfg->title,&cfg->bundle_id};
    for(size_t i=0;ok && i<3;i++) {
        const JmVal *v=jm_get(root,keys[i]);
        ok=v && v->type==JM_STRING && !memchr(v->str,0,v->str_len) && config_string(dest[i],v->str);
    }
    const JmVal *ep=jm_get(root,"hostEpoch");
    ok=ok && ep && ep->type==JM_ARRAY && ep->count==3;
    if(ok) ok=config_json_uint(ep->items[0],&cfg->epoch.owner) && config_json_uint(ep->items[1],&cfg->epoch.lifetime) && config_json_uint(ep->items[2],&cfg->epoch.reload);
    if(ok) ok=config_json_uint(jm_get(root,"publicCap"),&cfg->public_cap) && config_json_uint(jm_get(root,"heldCap"),&cfg->held_cap);
    uint32_t width=0,height=0;
    if(ok) ok=config_json_uint(jm_get(root,"width"),&width) && width>=64 && width<=INT_MAX &&
        config_json_uint(jm_get(root,"height"),&height) && height>=64 && height<=INT_MAX;
    const JmVal *css=jm_get(root,"stylesheet");
    if(ok) ok=css && css->type==JM_STRING && css->str_len && !memchr(css->str,0,css->str_len);
    if(ok) {
        char *path=config_path(cfg->exe_dir,css->str);
        if(!path) ok=false;
        else {free(cfg->css_path);cfg->css_path=path;cfg->width=(int)width;cfg->height=(int)height;}
    }
    jm_free(root); return ok;
}

static bool push_cli_action(HostConfig *cfg, CliActionKind kind, uint32_t serial, const char *text) {
    char *copy = text ? strdup(text) : NULL;
    if (text && !copy) return false;
    if (cfg->action_count == cfg->action_cap) {
        if (cfg->action_cap > SIZE_MAX / 2 / sizeof(CliAction)) { free(copy); return false; }
        size_t nc = cfg->action_cap ? cfg->action_cap * 2 : 8;
        CliAction *arr = realloc(cfg->actions, nc * sizeof(CliAction));
        if (!arr) { free(copy); return false; }
        cfg->actions = arr;
        cfg->action_cap = nc;
    }
    cfg->actions[cfg->action_count++] = (CliAction){
        .kind = kind,
        .serial = serial,
        .text = copy
    };
    return true;
}

static bool parse_cli(int argc, char **argv, HostConfig *cfg) {
    memset(cfg, 0, sizeof(*cfg));
    cfg->width = 1280;
    cfg->height = 800;
    cfg->dark = false;
    cfg->flush_effects = true;
    cfg->anim_time_ms = -1.0;
    cfg->scroll_node = -1;

    cfg->exe_dir=resolve_exe_dir(argc>0?argv[0]:NULL);
    if (!cfg->exe_dir || !(cfg->css_path=config_path(cfg->exe_dir,"bundle.lpcss")) ||
        !((argc==2 && (!strcmp(argv[1],"--help") || !strcmp(argv[1],"-h"))) || load_app_json(cfg))) {
        fprintf(stderr,"[lakeport-linux] required lakeport-app.json is missing, malformed, or unavailable\n"); return false;
    }

    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        if (strcmp(a, "--headless-png") == 0 && i + 1 < argc) {
            cfg->headless = true;
            free(cfg->headless_png);
            cfg->headless_png = strdup(argv[++i]); if(!cfg->headless_png) return false;
        } else if (strcmp(a,"--dev-session")==0) {
#ifdef LP_NATIVE_DEV
            cfg->headless=true;cfg->dev_session=true;
#else
            return false;
#endif
        } else if (strcmp(a,"--dev-watch")==0 && i+1<argc) {
#ifdef LP_NATIVE_DEV
            if(!config_string(&cfg->dev_manifest,argv[++i]))return false;
#else
            return false;
#endif
        } else if (strcmp(a,"--dev-module-sha")==0 && i+1<argc) {
#ifdef LP_NATIVE_DEV
            if(!config_string(&cfg->dev_module_sha,argv[++i]))return false;
#else
            return false;
#endif
        } else if (strcmp(a,"--dev-sequence")==0 && i+1<argc) {
#ifdef LP_NATIVE_DEV
            if(!config_uint(argv[++i],&cfg->dev_sequence))return false;
#else
            return false;
#endif
        } else if (strcmp(a, "--smoke") == 0 || strcmp(a, "--headless-smoke") == 0) {
            cfg->headless = true;
            cfg->smoke_only = true;
        } else if (strcmp(a, "--width") == 0 && i + 1 < argc) {
            uint32_t n; if (!config_uint(argv[++i],&n) || n<64 || n>INT_MAX) return false; cfg->width=(int)n;
        } else if (strcmp(a, "--height") == 0 && i + 1 < argc) {
            uint32_t n; if (!config_uint(argv[++i],&n) || n<64 || n>INT_MAX) return false; cfg->height=(int)n;
        } else if (strcmp(a, "--dark") == 0) {
            cfg->dark = true;
        } else if (strcmp(a, "--light") == 0) {
            cfg->dark = false;
        } else if (strcmp(a, "--flush-effects") == 0) {
            cfg->flush_effects = true;
        } else if (strcmp(a, "--no-flush-effects") == 0) {
            cfg->flush_effects = false;
        } else if (strcmp(a, "--url") == 0 && i + 1 < argc) {
            free(cfg->initial_url);
            cfg->initial_url = strdup(argv[++i]); if(!cfg->initial_url) return false;
        } else if (strncmp(a, "lakeport://", 11) == 0) {
            free(cfg->initial_url);
            const char *path = a + 10; /* keep leading '/' if present */
            cfg->initial_url = strdup(*path ? path : "/"); if(!cfg->initial_url) return false;
        } else if (strcmp(a, "--css") == 0 && i + 1 < argc) {
            if (!config_string(&cfg->css_path,argv[++i])) return false;
        } else if (strcmp(a, "--epoch") == 0 && i + 1 < argc) {
            char *ep=strdup(argv[++i]); if(!ep) return false;
            char *l=strchr(ep,','), *r=l?strchr(l+1,','):NULL;
            bool ok=false;
            if(l && r) { *l++=0; *r++=0; ok=config_uint(ep,&cfg->epoch.owner)&&config_uint(l,&cfg->epoch.lifetime)&&config_uint(r,&cfg->epoch.reload); }
            free(ep); if(!ok) return false;
        } else if (strcmp(a, "--click-serial") == 0 && i + 1 < argc) {
            uint32_t s; if (!config_uint(argv[++i],&s)) return false;
            if (!push_cli_action(cfg, ACT_CLICK_SERIAL, s, NULL)) return false;
        } else if (strcmp(a, "--dev-module") == 0 && i + 1 < argc) {
#ifdef LP_NATIVE_DEV
            if (!push_cli_action(cfg, ACT_RELOAD_MODULE, 0, argv[++i])) return false;
#else
            return false;
#endif
        } else if (strcmp(a, "--expect-stale-epoch") == 0) {
#ifdef LP_NATIVE_DEV
            if (!push_cli_action(cfg, ACT_STALE_EPOCH, 0, NULL)) return false;
#else
            return false;
#endif
        } else if (strcmp(a, "--expect-text") == 0 && i + 1 < argc) {
            if (!push_cli_action(cfg, ACT_EXPECT_TEXT, 0, argv[++i])) return false;
        } else if (strcmp(a, "--click-text") == 0 && i + 1 < argc) {
            if (!push_cli_action(cfg, ACT_CLICK_TEXT, 0, argv[++i])) return false;
        } else if (strcmp(a, "--pointer") == 0 && i + 2 < argc) {
            double x,y;
            const char *x_arg = argv[++i], *y_arg = argv[++i];
            if (!config_float(x_arg,&x) || !config_float(y_arg,&y)) {
                fprintf(stderr, "[lakeport-linux] --pointer requires finite CSS pixel coordinates\n");
                return false;
            }
            size_t before = cfg->action_count;
            if (!push_cli_action(cfg, ACT_POINTER, 0, NULL)) return false;
            if (cfg->action_count == before) return false;
            cfg->actions[before].pointer_x = x;
            cfg->actions[before].pointer_y = y;
        } else if (strcmp(a, "--media-environment") == 0 && i + 1 < argc) {
            char *end;
            const char *arg = argv[++i];
            errno = 0;
            unsigned long mask = strtoul(arg, &end, 0);
            uint32_t v = (uint32_t)mask;
            uint32_t output = v & (LP_MEDIA_REQ_SCREEN | LP_MEDIA_REQ_PRINT);
            uint32_t motion = v & (LP_MEDIA_REQ_MOTION_REDUCE | LP_MEDIA_REQ_MOTION_NO_PREF);
            uint32_t hover = v & (LP_MEDIA_REQ_HOVER | LP_MEDIA_REQ_HOVER_NONE);
            uint32_t pointer = v & (LP_MEDIA_REQ_POINTER_NONE | LP_MEDIA_REQ_POINTER_COARSE | LP_MEDIA_REQ_POINTER_FINE);
            uint32_t any_hover = v & (LP_MEDIA_REQ_ANY_HOVER | LP_MEDIA_REQ_ANY_HOVER_NONE);
            if (*arg=='-' || *arg=='+' || isspace((unsigned char)*arg) || (arg[0]=='0' && arg[1] && arg[1]!='x') || errno || end == arg || *end || mask > UINT32_MAX || (v & ~LP_MEDIA_REQUIREMENTS_KNOWN) ||
                (output & (output - 1)) || (motion & (motion - 1)) || (hover & (hover - 1)) ||
                (pointer & (pointer - 1)) || (any_hover & (any_hover - 1)) ||
                ((v & LP_MEDIA_REQ_ANY_POINTER_NONE) && (v & (LP_MEDIA_REQ_ANY_POINTER_COARSE | LP_MEDIA_REQ_ANY_POINTER_FINE)))) {
                fprintf(stderr, "[lakeport-linux] --media-environment requires a valid noncontradictory requirement mask\n");
                return false;
            }
            cfg->media_environment_set = true;
            cfg->media_environment = v;
        } else if (strcmp(a, "--input-serial") == 0 && i + 2 < argc) {
            uint32_t s; if (!config_uint(argv[++i],&s)) return false;
            const char *txt = argv[++i];
            if (!push_cli_action(cfg, ACT_INPUT_SERIAL, s, txt)) return false;
        } else if (strcmp(a, "--drag-drop") == 0 && i + 2 < argc) {
            uint32_t s1; if (!config_uint(argv[++i],&s1)) return false;
            uint32_t s2; if (!config_uint(argv[++i],&s2)) return false;
            if (!push_cli_action(cfg, ACT_DRAG_DROP, s1, NULL)) return false;
            if (cfg->action_count > 0) cfg->actions[cfg->action_count - 1].serial2 = s2;
        } else if (strcmp(a, "--scroll") == 0 && i + 3 < argc) {
            cfg->has_scroll = true;
            uint32_t node; const char *id=argv[++i];
            if (!strcmp(id,"-1")) cfg->scroll_node=-1;
            else { if(!config_uint(id,&node)) return false; cfg->scroll_node=node; }
            double x,y; if(!config_float(argv[++i],&x)||!config_float(argv[++i],&y)) return false;
            cfg->scroll_x=(float)x; cfg->scroll_y=(float)y;
        } else if (strcmp(a, "--anim-time-ms") == 0 && i + 1 < argc) {
            if(!config_float(argv[++i],&cfg->anim_time_ms)) return false;
        } else if (strcmp(a, "--stats") == 0) {
            cfg->print_stats = true;
        } else if (strcmp(a, "--help") == 0 || strcmp(a, "-h") == 0) {
            fprintf(stdout,
                "Usage: %s [options]\n"
                "  --headless-png <out.png>   Render deterministic PNG without X11/Wayland/GTK init\n"
                "  --width <px>               Integer CSS px, 64..2147483647 (default: 1280)\n"
                "  --height <px>              Integer CSS px, 64..2147483647 (default: 800)\n"
                "  --epoch <o,l,r>            Three decimal uint32 values (0..4294967295)\n"
                "  --smoke | --headless-smoke Headless startup check\n"
                "  --flush-effects | --no-flush-effects  Control headless effect draining\n"
                "  --dark | --light           Color scheme media preference\n"
                "  --url <path>               Initial router deep-link path\n"
                "  --click-serial <id>        Simulate button click on ViewMirror node id\n"
                "  --click-text <label>       Click subscribed element matching label/text\n"
                "  --pointer <x> <y>          Move pointer through production hit testing (ordered with clicks)\n"
                "  --media-environment <mask> Override media capabilities (decimal or hex; LPCS requirement bits)\n"
                "  --input-serial <id> <txt>  Simulate text edit on input node id\n"
                "  --css <bundle.lpcss>       Override binary stylesheet path\n"
                "  --drag-drop <src> <zone>   Simulate pointer drag of payload node <src> onto drop zone node <zone>\n"
                "  --scroll <id> <x> <y>      Set scroll offset of node <id> (-1 = document root) before render\n"
                "  --anim-time-ms <ms>        Headless: sample @keyframes at <ms> after start (default: at rest)\n"
                "  --stats                    Headless: print text-cache and viewport-culling statistics\n",
                argv[0]);
            config_free(cfg); exit(0);
        } else { fprintf(stderr,"[lakeport-linux] unknown or incomplete argument: %s\n",a); return false; }
    }
    return cfg->public_cap >= LP_MIN_PUBLIC_CAP && cfg->public_cap <= LP_MAX_FRAME_BYTES && cfg->held_cap <= LP_MAX_FRAME_BYTES;
}

/* ---- Disk-Backed Escaped TSV KV Store (~/.cache/lakeport/kv/<app>.kv) ------------------------ */

static void ensure_dir_tree(const char *dir_path) {
    char tmp[PATH_MAX];
    snprintf(tmp, sizeof(tmp), "%s", dir_path);
    for (char *p = tmp + 1; *p; p++) {
        if (*p == '/') {
            *p = '\0';
            mkdir(tmp, 0755);
            *p = '/';
        }
    }
    mkdir(tmp, 0755);
}

static LpKvResult kv_effect(HostApp *app, unsigned op, const char *key, size_t kn, const char *value, size_t vn) {
    if (!app->kv_loaded) {
        app->kv_loaded = true;
        if(!*app->cfg.app_name || strpbrk(app->cfg.app_name,"/\\") || !strcmp(app->cfg.app_name,".") || !strcmp(app->cfg.app_name,"..")) {LpKvResult r={4,0,NULL,0};return r;}
        const char *home = getenv("HOME"), *dir = getenv("LAKEPORT_KV_DIR");
        if (dir) {
            if (!lp_kv_task_store_path(dir, home, app->cfg.app_name, app->kv_file_path, sizeof(app->kv_file_path))) app->kv_file_path[0]=0;
        } else if (home && *home) {
            char folder[PATH_MAX];
            int n=snprintf(folder,sizeof(folder),"%s/.cache/lakeport/kv",home);
            if(n>0 && (size_t)n<sizeof(folder)) {
                ensure_dir_tree(folder);
                n=snprintf(app->kv_file_path,sizeof(app->kv_file_path),"%s/%s.kv",folder,app->cfg.app_name);
                if(n<0 || (size_t)n>=sizeof(app->kv_file_path)) app->kv_file_path[0]=0;
            }
        }
    }
    return lp_kv_operate(app->kv_file_path,op,key,kn,value,vn);
}


/* ==============================================================================================
 * 2. LP2 Session Engine, Plumbing & Typed Host Effects
 * ============================================================================================== */

