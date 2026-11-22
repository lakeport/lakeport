/* Upstream-only control: no Lakeport provider, Pango map, or private config.
 * Deliberately do not finalize process-global Fontconfig state. */
#include <fontconfig/fontconfig.h>
int main(void) { return FcInit() ? 0 : 2; }
