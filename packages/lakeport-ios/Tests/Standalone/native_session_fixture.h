#ifndef LAKEPORT_NATIVE_SESSION_FIXTURE_H
#define LAKEPORT_NATIVE_SESSION_FIXTURE_H
#include "../../Sources/CLakeportLP2/include/lp2_native_model.h"
typedef struct LpaiSessionTextProvider LpaiSessionTextProvider;
LpaiSessionTextProvider *lpai_session_text_provider(const char *font_directory,LpNativeHostCallbacks *out);
void lpai_session_text_release(LpaiSessionTextProvider *);
void lpai_session_text_fail(LpaiSessionTextProvider *,bool);
typedef void (*LpaiSessionTextHook)(void *);
void lpai_session_text_hook(LpaiSessionTextProvider *,LpaiSessionTextHook,void *);
#endif
