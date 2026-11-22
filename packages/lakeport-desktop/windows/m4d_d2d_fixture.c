#include <stdio.h>
#include "../linux/tests/layout_canonical_fixture.h"

void m4d_d2d_populate_mirror(LpViewMirror *mirror) {
    const char *fox = "The quick brown fox jumps over the lazy dog and keeps running through the forest all afternoon.";
    lc_add(mirror, LC_CONTAINER, 1, -1, NULL, "stage");

    /* Left column (x=16, w=220) */
    lc_add(mirror, LC_TEXT, 10, 1, fox, "card c1 lc2");
    lc_add(mirror, LC_TEXT, 11, 1, fox, "card c2 lc1");
    lc_add(mirror, LC_TEXT, 12, 1, fox, "card c3 lc-nobox");
    lc_add(mirror, LC_TEXT, 13, 1, fox, "card c4 lc-horiz");
    lc_add(mirror, LC_CONTAINER, 14, 1, NULL, "card c5 lc2");
    lc_add(mirror, LC_TEXT, 15, 14, "First paragraph with several words here.", "p-item");
    lc_add(mirror, LC_TEXT, 16, 14, "Second paragraph with more words here.", "p-item");

    /* Right column (x=264, w=220) */
    lc_add(mirror, LC_TEXT, 20, 1, "Build fast native apps with Lakeport CSS engine", "card c6 bal");
    lc_add(mirror, LC_TEXT, 21, 1, "Build fast native apps with Lakeport CSS engine", "card c7 bal-center");
    lc_add(mirror, LC_TEXT, 22, 1, "Build fast native apps with Lakeport CSS engine", "card c8 bal-right");
    lc_add(mirror, LC_TEXT, 23, 1, "Modern cross-platform interfaces rendered natively with full standards compliance across six targets", "card c9 bal");
    lc_add(mirror, LC_TEXT, 24, 1, "Building fast native user interfaces with modern standards is really fun today.", "card c10 pretty");
}
