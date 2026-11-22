#include <stdio.h>
#include "../linux/tests/layout_canonical_fixture.h"

void filter_d2d_populate_mirror(LpViewMirror *mirror) {
    lc_add(mirror, LC_CONTAINER, 1, -1, NULL, "stage");
    const char *boxes[10] = {
        "tile f-bright", "tile f-contrast", "tile f-gray", "tile f-sepia", "tile f-hue",
        "tile f-sat", "tile f-inv", "tile f-op", "tile f-blur", "tile f-shadow"
    };
    for (int i = 0; i < 10; i++) lc_add(mirror, LC_CONTAINER, 10 + i, 1, NULL, boxes[i]);
    lc_add(mirror, LC_CONTAINER, 30, 1, NULL, "bd-left");
    lc_add(mirror, LC_CONTAINER, 31, 1, NULL, "bd-right");
    lc_add(mirror, LC_CONTAINER, 32, 1, NULL, "bd-glass");
}
