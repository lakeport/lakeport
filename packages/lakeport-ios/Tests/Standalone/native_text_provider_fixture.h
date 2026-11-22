#ifndef LAKEPORT_NATIVE_TEXT_PROVIDER_FIXTURE_H
#define LAKEPORT_NATIVE_TEXT_PROVIDER_FIXTURE_H
#include "../../Sources/CLakeportLP2/include/lp2_native_model.h"
/* Exercises the supplied Swift callbacks from a foreign pthread, with valid
 * request spans. It neither initializes nor enters Lean on that thread. */
int lpai_text_provider_foreign_probe(const LpNativeHostCallbacks *);
#endif
