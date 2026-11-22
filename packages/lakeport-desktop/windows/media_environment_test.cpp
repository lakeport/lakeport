/* The test script extracts the production Windows host detector into this include. */
#define NOMINMAX
#include <windows.h>
#include <assert.h>
#include <stdio.h>
#include "lpcss_native.h"
struct HostApp { LpViewport vp; };
#include "media_environment.inc"
int main(void) {
    HostApp app={};update_media_environment(&app);
    uint32_t env=lp_viewport_media_environment(app.vp);
    assert(app.vp.media_environment_set && (env&LP_MEDIA_REQ_SCREEN) && !(env&LP_MEDIA_REQ_PRINT));
    assert((env&(LP_MEDIA_REQ_MOTION_REDUCE|LP_MEDIA_REQ_MOTION_NO_PREF))!=(LP_MEDIA_REQ_MOTION_REDUCE|LP_MEDIA_REQ_MOTION_NO_PREF));
    printf("Windows production media detector: OS query PASS; facts=0x%04x (no setting mutation or physical-input conformance claim)\n",env);
    return 0;
}
