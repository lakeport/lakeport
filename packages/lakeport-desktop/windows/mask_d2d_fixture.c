#include <stdio.h>
#include "../linux/tests/layout_canonical_fixture.h"

void mask_d2d_populate_mirror(LpViewMirror *mirror) {
    lc_add(mirror, LC_CONTAINER, 1, -1, NULL, "stage");
    /* Row 1: Gradient masks + luminance mode */
    lc_add(mirror, LC_CONTAINER, 10, 1, NULL, "tile m-linear");
    lc_add(mirror, LC_CONTAINER, 11, 1, NULL, "tile m-radial");
    lc_add(mirror, LC_CONTAINER, 12, 1, NULL, "tile m-conic");
    lc_add(mirror, LC_CONTAINER, 13, 1, NULL, "tile m-rep-lin");
    lc_add(mirror, LC_CONTAINER, 14, 1, NULL, "tile m-luma");

    /* Row 2: Composite + repeat + size + position */
    lc_add(mirror, LC_CONTAINER, 20, 1, NULL, "tile m-intersect");
    lc_add(mirror, LC_CONTAINER, 21, 1, NULL, "tile m-subtract");
    lc_add(mirror, LC_CONTAINER, 22, 1, NULL, "tile m-exclude");
    lc_add(mirror, LC_CONTAINER, 23, 1, NULL, "tile m-repeat");
    lc_add(mirror, LC_CONTAINER, 24, 1, NULL, "tile m-round");

    /* Row 3: Origin/Clip/Rounded + Rotated + 3D + No-clip overflow */
    lc_add(mirror, LC_CONTAINER, 30, 1, NULL, "tile m-boxclip");
    lc_add(mirror, LC_CONTAINER, 31, 1, NULL, "tile m-rotated");
    lc_add(mirror, LC_CONTAINER, 32, 1, NULL, "tile m-noclip");
    lc_add(mirror, LC_CONTAINER, 33, 32, NULL, "m-noclip-child");
    lc_add(mirror, LC_CONTAINER, 34, 1, NULL, "tile m-3d");
}
