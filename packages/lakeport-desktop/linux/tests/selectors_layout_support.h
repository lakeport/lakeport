#ifndef LAKEPORT_SELECTORS_LAYOUT_SUPPORT_H
#define LAKEPORT_SELECTORS_LAYOUT_SUPPORT_H
#include "placeholder_test_support.h"
static inline bool sel_controls(LpViewMirror *mirror) {
 lp_mirror_init(mirror);if(!ph_add(mirror,LC_CONTAINER,1,-1,NULL)||!ph_add(mirror,LC_BUTTON,2,1,NULL)||!ph_add(mirror,LC_BUTTON,3,1,NULL))return false;
 ph_style(mirror,1,LP_TAG_KIND_DIV,"outer","",NULL,0);ph_style(mirror,2,LP_TAG_KIND_BUTTON,"probe enabled","",NULL,0);ph_style(mirror,3,LP_TAG_KIND_BUTTON,"probe disabled","",NULL,0);
 LpMirrorNode *n=lp_mirror_get(mirror,3);return ph_install(mirror,3,LC_BUTTON,LP_TAG_KIND_BUTTON,n->style->class_name,"","",NULL,0,false,true,false);
}
static inline const LpLayoutNode *sel_before(const LpStyledDocument *doc,const LpLayoutNode *owner) {
 for(size_t i=0;i<doc->node_count;i++){const LpLayoutNode *n=doc->all_nodes[i];if(n&&n->is_pseudo&&n->dom_parent==owner)return n;}return NULL;
}
static inline const char *sel_custom(const LpComputedStyle *s,const char *name) {
 for(size_t i=0;i<s->custom.count;i++)if(!strcmp(s->custom.entries[i].key,name))return s->custom.entries[i].val;
 return NULL;
}
#endif
