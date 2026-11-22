/* This include is extracted from the production host by run_media_gtk_tests.sh. */
#include <gtk/gtk.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "../lpcss_native.h"
#include "media_environment.inc"
int main(void) {
    if(!gtk_init_check()){fprintf(stderr,"GTK display backend unavailable\n");return 77;}
    GtkSettings *settings=gtk_settings_get_default();assert(settings);
    GParamSpec *pref=g_object_class_find_property(G_OBJECT_GET_CLASS(settings),"gtk-interface-reduced-motion");
    if(pref && G_IS_PARAM_SPEC_ENUM(pref)) {
        gint original=0;g_object_get(settings,"gtk-interface-reduced-motion",&original,NULL);
        GEnumClass *values=(GEnumClass *)g_type_class_ref(G_PARAM_SPEC_VALUE_TYPE(pref));
        GEnumValue *reduce=g_enum_get_value_by_nick(values,"reduce"),*normal=g_enum_get_value_by_nick(values,"no-preference");
        assert(reduce && normal);
        g_object_set(settings,"gtk-interface-reduced-motion",reduce->value,NULL);
        assert(gtk_media_environment()&LP_MEDIA_REQ_MOTION_REDUCE);
        g_object_set(settings,"gtk-interface-reduced-motion",normal->value,NULL);
        assert(gtk_media_environment()&LP_MEDIA_REQ_MOTION_NO_PREF);
        g_object_set(settings,"gtk-interface-reduced-motion",original,NULL);g_type_class_unref(values);
    } else {
        gboolean original=TRUE;g_object_get(settings,"gtk-enable-animations",&original,NULL);
        g_object_set(settings,"gtk-enable-animations",FALSE,NULL);
        assert((gtk_media_environment()&(LP_MEDIA_REQ_MOTION_REDUCE|LP_MEDIA_REQ_MOTION_NO_PREF))==LP_MEDIA_REQ_MOTION_REDUCE);
        g_object_set(settings,"gtk-enable-animations",TRUE,NULL);
        assert((gtk_media_environment()&(LP_MEDIA_REQ_MOTION_REDUCE|LP_MEDIA_REQ_MOTION_NO_PREF))==LP_MEDIA_REQ_MOTION_NO_PREF);
        g_object_set(settings,"gtk-enable-animations",original,NULL);
    }
    uint32_t env=gtk_media_environment();assert(env&LP_MEDIA_REQ_SCREEN);assert(!(env&LP_MEDIA_REQ_PRINT));
    printf("GTK production media detector: preference changes PASS; backend facts=0x%04x (virtual test backend, not physical device conformance)\n",env);
    return 0;
}
