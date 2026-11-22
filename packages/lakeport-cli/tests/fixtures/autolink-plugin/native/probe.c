#include <stdio.h>
#include <stdlib.h>
#include "lakeport_plugin.h"

static void invoke(uint64_t id, const char *method, const char *payload, size_t payload_len, void *data) {
    (void)method; (void)payload; (void)payload_len; (void)data;
    const char result[] = "{\"probe\":true}";
    lakeport_plugin_resolve(id, result, sizeof(result)-1);
}

void autolink_probe_register(void) {
    if (!lakeport_register_plugin("dev.test.autolink", invoke, NULL, NULL, NULL)) abort();
    const char *path = getenv("LAKEPORT_PLUGIN_PROBE_PATH");
    if (path) {
        FILE *file = fopen(path, "w");
        if (!file) abort();
        fputs("registered\n", file);
        fclose(file);
    }
}
