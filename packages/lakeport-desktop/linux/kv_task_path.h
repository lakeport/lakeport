#ifndef LAKEPORT_KV_TASK_PATH_H
#define LAKEPORT_KV_TASK_PATH_H
#include <errno.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
/* Explicit development/test isolation only. Caller precreates a private directory
 * below its task tree. Default application storage does not use this helper. */
static bool lp_kv_task_store_path(const char *directory, const char *home,
                                  const char *app_name, char *out, size_t capacity) {
    if (!out || !capacity) return false;
    out[0] = 0;
    if (!directory || directory[0] != '/' || strlen(directory) >= PATH_MAX ||
        !home || home[0] != '/' || !app_name || !*app_name ||
        strchr(app_name, '/') || !strcmp(app_name, ".") || !strcmp(app_name, "..")) return false;
    for (const char *p = directory; *p;) {
        if (*p == '/') { p++; continue; }
        const char *end = strchr(p, '/'); size_t n = end ? (size_t)(end-p) : strlen(p);
        if ((n == 1 && p[0] == '.') || (n == 2 && p[0] == '.' && p[1] == '.')) return false;
        p += n;
    }
    char root_path[PATH_MAX], root[PATH_MAX], resolved[PATH_MAX];
    int n = snprintf(root_path, sizeof(root_path), "%s/.cache/lakeport/tasks", home);
    if (n < 0 || (size_t)n >= sizeof(root_path) || !realpath(root_path, root) ||
        !realpath(directory, resolved)) return false;
    size_t root_len = strlen(root);
    if (strncmp(resolved, root, root_len) || resolved[root_len] != '/') return false;
    struct stat st;
    if (stat(resolved, &st) || !S_ISDIR(st.st_mode) || st.st_uid != geteuid() ||
        (st.st_mode & 077) != 0) return false;
    n = snprintf(out, capacity, "%s/%s.kv", resolved, app_name);
    if (n < 0 || (size_t)n >= capacity) { out[0] = 0; return false; }
    int status = lstat(out, &st);
    if ((status < 0 && errno != ENOENT) ||
        (status == 0 && (!S_ISREG(st.st_mode) || st.st_uid != geteuid()))) {
        out[0] = 0; return false;
    }
    return true;
}
#endif
