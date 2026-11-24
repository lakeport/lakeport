#ifndef LAKEPORT_LINUX_CONFORMANCE_BADGE_PLUGIN_H
#define LAKEPORT_LINUX_CONFORMANCE_BADGE_PLUGIN_H

#include <stdbool.h>
#include <stdint.h>

typedef struct LinuxConformanceBadgeStats {
    uint32_t mount_count;
    uint32_t update_count;
    uint32_t draw_count;
    bool     last_ready;
    char     last_status[256];
    char     last_name[256];
    char     last_label[512];
} LinuxConformanceBadgeStats;

const LinuxConformanceBadgeStats *linux_conformance_badge_stats(void);
void linux_conformance_badge_reset_stats(void);
bool linux_conformance_badge_register(void);

#endif /* LAKEPORT_LINUX_CONFORMANCE_BADGE_PLUGIN_H */
