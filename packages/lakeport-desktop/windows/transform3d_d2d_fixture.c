#include <stdio.h>
#include "../linux/tests/layout_canonical_fixture.h"

void transform3d_d2d_populate_mirror(LpViewMirror *mirror) {
    lc_add(mirror, LC_CONTAINER, 1, -1, NULL, "stage");
    /* Row 1: 2D affine extensions & backface-visibility */
    lc_add(mirror, LC_CONTAINER, 10, 1, NULL, "tile t-skew");
    lc_add(mirror, LC_CONTAINER, 11, 1, NULL, "tile t-matrix");
    lc_add(mirror, LC_CONTAINER, 12, 1, NULL, "tile t-noncomm");
    lc_add(mirror, LC_CONTAINER, 13, 1, NULL, "tile t-bf-flip");
    lc_add(mirror, LC_CONTAINER, 14, 1, NULL, "tile t-bf-hidden");

    /* Row 2: Projective 3D + parent perspective */
    lc_add(mirror, LC_CONTAINER, 20, 1, NULL, "tile t-persp-roty");
    lc_add(mirror, LC_CONTAINER, 21, 1, NULL, "persp-host p-rotx-host");
    lc_add(mirror, LC_CONTAINER, 22, 21, NULL, "tile t-rotx");
    lc_add(mirror, LC_CONTAINER, 23, 1, NULL, "persp-host p-tz-host");
    lc_add(mirror, LC_CONTAINER, 24, 23, NULL, "tile t-tz");
    lc_add(mirror, LC_CONTAINER, 25, 1, NULL, "tile t-originz");

    /* Row 3: preserve-3d Z-order + matrix3d */
    lc_add(mirror, LC_CONTAINER, 30, 1, NULL, "p3d-host");
    lc_add(mirror, LC_CONTAINER, 31, 30, NULL, "p3d-front");
    lc_add(mirror, LC_CONTAINER, 32, 30, NULL, "p3d-back");
    lc_add(mirror, LC_CONTAINER, 33, 1, NULL, "tile t-matrix3d");
}
