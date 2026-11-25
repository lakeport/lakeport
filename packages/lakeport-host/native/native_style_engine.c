/* Candidate ownership and publication for the shared native engine. */
#include "native_style_engine.h"
#include "native_text_internal.h"
#include "../../lakeport-desktop/linux/layout_native.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <stdio.h>
#include <math.h>
#include <string.h>
#include <limits.h>
#include <time.h>

static uint64_t lp_now_ns(void) {
#if defined(CLOCK_MONOTONIC)
 struct timespec ts;
 if (clock_gettime(CLOCK_MONOTONIC, &ts) == 0) {
  return (uint64_t)ts.tv_sec * UINT64_C(1000000000) + (uint64_t)ts.tv_nsec;
 }
 return 0;
#elif defined(TIME_UTC)
 struct timespec ts;
 if (timespec_get(&ts, TIME_UTC) == TIME_UTC) {
  return (uint64_t)ts.tv_sec * UINT64_C(1000000000) + (uint64_t)ts.tv_nsec;
 }
 return 0;
#else
 return 0;
#endif
}

static bool float_bits_eq(float a, float b) {
 uint32_t ua = 0, ub = 0;
 memcpy(&ua, &a, sizeof(ua));
 memcpy(&ub, &b, sizeof(ub));
 return ua == ub;
}

static atomic_uint_fast64_t g_lp_sheet_id_seq = 1;
static atomic_uint_fast64_t g_lp_frame_id_seq = 1;

typedef struct {
 bool valid;
 uint64_t frame_id;
 LpEpoch epoch;
 uint64_t mirror_revision;
 uint32_t mirror_generation;
 size_t mirror_count;
 size_t mirror_root_count;
 size_t mirror_router_count;
 const void *mirror_buckets;
 const void *mirror_root_ids;
 const LpNativeStylesheet *sheet;
 uint64_t sheet_id;
 LpViewport viewport;
 uint32_t viewport_media_env;
 int64_t built_hover_id;
 int64_t last_hover_id;
 int64_t active_id;
 int64_t focus_id;
 int64_t dragging_id;
 int64_t drop_over_id;
 uint8_t root_directionality;
 int64_t *checked_ids;
 size_t checked_count;
 size_t checked_cap;
 LpScrollState *scrolls;
 size_t scroll_count;
 size_t scroll_cap;
 uint32_t *native_mounts;
 size_t native_mount_count;
 size_t native_mount_cap;
 LpSelectionRange *selections;
 size_t selection_count;
 size_t selection_cap;
 LpNativeMotionPolicy motion_policy;
 bool reject_unresolved_css;
 LpNativeFrameReport last_report;
} LpNativeFrameCache;

static void frame_cache_free(LpNativeFrameCache *c) {
 if (!c) return;
 free(c->checked_ids);
 free(c->scrolls);
 free(c->native_mounts);
 free(c->selections);
 memset(c, 0, sizeof(*c));
}

struct LpNativeEngine {
 atomic_uint refs;
 atomic_bool building;
 LpNativeHostCallbacks callbacks;
 bool fast_path_enabled;
 LpNativeFrameStats stats;
 LpNativeFrameCache cache;
};

struct LpNativeStylesheet {
 atomic_uint refs;
 uint64_t sheet_id;
 LpCssStylesheet sheet;
 bool has_hover_rules;
 bool has_scope_hover;
 bool has_scroll_state_queries;
 uint32_t *hover_rule_indices;
 size_t hover_rule_count;
};

static bool compound_has_hover(const LpCssCompound *c, unsigned depth) {
 if (!c) return false;
 if (depth > 64) return true; /* fail-closed */
 if ((c->pseudo_flags & LP_PSEUDO_HOVER) != 0u) return true;
 for (uint8_t pi = 0; pi < c->pred_count; pi++) {
  const LpCssFuncPred *p = &c->preds[pi];
  for (uint8_t bi = 0; bi < p->branch_count; bi++) {
   const LpCssSelectorBranch *br = &p->branches[bi];
   for (uint8_t ci = 0; ci < br->chain_len; ci++) {
    if (compound_has_hover(&br->chain[ci], depth + 1)) return true;
   }
  }
 }
 return false;
}

static bool branch_list_has_hover(const LpCssSelectorBranch *branches, uint8_t count) {
 for (uint8_t bi = 0; bi < count; bi++) {
  for (uint8_t ci = 0; ci < branches[bi].chain_len; ci++) {
   if (compound_has_hover(&branches[bi].chain[ci], 0)) return true;
  }
 }
 return false;
}

static bool rule_has_scroll_state_query(const LpCssRule *rule) {
 if (!rule) return false;
 for (uint8_t gi = 0; gi < rule->ext_container_count; gi++) {
  const LpCssContainerGroup *g = &rule->ext_containers[gi];
  for (uint8_t bi = 0; bi < g->branch_count; bi++) {
   const LpCssContainerBranch *b = &g->branches[bi];
   for (uint8_t oi = 0; oi < b->op_count; oi++) {
    if (b->ops[oi].opcode == LP_CQUERY_OP_SCROLL_STATE) return true;
   }
  }
 }
 return false;
}

static void sheet_index_fastpath_metadata(LpNativeStylesheet *ns) {
 const LpCssStylesheet *s = &ns->sheet;
 ns->has_hover_rules = false;
 ns->has_scope_hover = false;
 ns->has_scroll_state_queries = false;
 ns->hover_rule_indices = NULL;
 ns->hover_rule_count = 0;
 for (uint32_t si = 0; si < s->scope_count; si++) {
  if (branch_list_has_hover(s->scopes[si].root_branches, s->scopes[si].root_count) ||
      branch_list_has_hover(s->scopes[si].limit_branches, s->scopes[si].limit_count)) {
   ns->has_scope_hover = true;
   ns->has_hover_rules = true;
   break;
  }
 }
 size_t hover_cnt = 0;
 for (uint32_t ri = 0; ri < s->rule_count; ri++) {
  const LpCssRule *r = &s->rules[ri];
  if (!ns->has_scroll_state_queries && rule_has_scroll_state_query(r)) {
   ns->has_scroll_state_queries = true;
  }
  bool rh = false;
  for (uint8_t ci = 0; ci < r->chain_len; ci++) {
   if (compound_has_hover(&r->chain[ci], 0)) { rh = true; break; }
  }
  if (rh) hover_cnt++;
 }
 if (hover_cnt > 0) {
  ns->has_hover_rules = true;
  if (!ns->has_scope_hover) {
   uint32_t *idx = (uint32_t *)malloc(hover_cnt * sizeof(*idx));
   if (!idx) {
    /* Fail-closed: if index allocation fails, force full rebuild on hover changes. */
    ns->has_scope_hover = true;
    return;
   }
   size_t out_i = 0;
   for (uint32_t ri = 0; ri < s->rule_count; ri++) {
    const LpCssRule *r = &s->rules[ri];
    for (uint8_t ci = 0; ci < r->chain_len; ci++) {
     if (compound_has_hover(&r->chain[ci], 0)) {
      idx[out_i++] = ri;
      break;
     }
    }
   }
   ns->hover_rule_indices = idx;
   ns->hover_rule_count = out_i;
  }
 }
}

typedef struct {
 int64_t node_id;
 uint8_t layer_index;
 const char *name; /* borrows candidate-owned computed style */
 double start_ms;
} LpFrameAnimation;
typedef struct {
 int64_t node_id;uint32_t property;double start_ms,duration_ms,delay_ms;
 float reversing_factor;LpTimingFn timing;
 LpNativeVisual from,to,reversing_start;
} LpFrameTransition;
typedef struct {
 int64_t node_id;uint32_t property;double start_ms,duration_ms,delay_ms;
 float reversing_factor;LpTimingFn timing;
 bool allow_keywords,allow_discrete;
 LpCssLength from,to,reversing_start;
} LpFrameSizeTransition;
typedef struct {
 int64_t node_id;uint32_t property;double start_ms,duration_ms,delay_ms;
 float reversing_factor;LpTimingFn timing;
 LpCssLength from_dist,to_dist,rev_dist;
 LpOffsetRotateKind from_rot_kind,to_rot_kind,rev_rot_kind;
 float from_rot_deg,to_rot_deg,rev_rot_deg;
} LpFrameMotionTransition;
typedef struct {
 int64_t node_id;LpElementString identity;double duration_ms,start_ms;LpTimingFn timing;
 float origin_x,origin_y,dx,dy;
} LpFrameFlip;
typedef struct LpActiveViewTransition LpActiveViewTransition;
static void lp_vt_release(LpActiveViewTransition *vt);
struct LpNativeFrame {
 atomic_uint refs;
 uint64_t frame_id;
 LpNativeEngine *engine;
 LpNativeStylesheet *sheet;
 LpViewMirror mirror;
 LpStyledDocument doc;
 LpTextMeasurer *measurer;
 LpEpoch epoch;
 double sample_ms;
 LpFrameAnimation *animations;
 size_t animation_count;
 bool animations_running;
 LpNativeMotionPolicy motion_policy;
 LpFrameTransition *transitions;size_t transition_count;
 LpFrameSizeTransition *size_transitions;size_t size_transition_count;
 LpFrameMotionTransition *motion_transitions;size_t motion_transition_count;
 LpFrameFlip *flips;size_t flip_count;size_t *flip_buckets;size_t flip_bucket_cap;
 LpActiveViewTransition *vt;
 bool vt_skipped;
 /* Fast-path structural metadata (computed once at build time). */
 LpLayoutNode **scroll_nodes;
 size_t scroll_node_count;
 LpLayoutNode **sticky_nodes;
 size_t sticky_node_count;
 bool node_lists_valid;
 bool has_scroll_driven_anim;
 bool has_anchor_positioned_nodes;
};
static bool retain_refs(atomic_uint *refs) {
 unsigned int n=atomic_load_explicit(refs,memory_order_relaxed);
 while(n && n<UINT_MAX) {
  if(atomic_compare_exchange_weak_explicit(refs,&n,n+1,memory_order_relaxed,memory_order_relaxed))return true;
 }
 return false;
}
static LpNativeStatus fail(LpNativeError *e,LpNativeStatus s,const char *m){
 if(e){e->status=s;e->node_id=-1;snprintf(e->message,sizeof(e->message),"%s",m);}return s;
}
LpNativeStatus lp_native_engine_create(const LpNativeHostCallbacks *cb,LpNativeEngine **out,LpNativeError *e){
 if(!out||!cb||!cb->font_metrics||!cb->measure_text|| (!!cb->retain_context != !!cb->release_context))return fail(e,LP_NATIVE_INVALID_INPUT,"invalid callbacks");
 LpNativeEngine *n=calloc(1,sizeof(*n));if(!n)return fail(e,LP_NATIVE_RESOURCE_FAILURE,"engine allocation");
 atomic_init(&n->refs,1);atomic_init(&n->building,false);n->callbacks=*cb;n->fast_path_enabled=true;
 if(cb->retain_context&&!cb->retain_context(cb->context)){free(n);return fail(e,LP_NATIVE_RESOURCE_FAILURE,"provider reference exhaustion");}
 LpNativeEngine *old=*out;*out=n;lp_native_engine_release(old);return LP_NATIVE_READY;
}
bool lp_native_engine_retain(LpNativeEngine *n){return n&&retain_refs(&n->refs);}
void lp_native_engine_release(LpNativeEngine *n){if(n&&atomic_fetch_sub(&n->refs,1)==1){frame_cache_free(&n->cache);if(n->callbacks.release_context)n->callbacks.release_context(n->callbacks.context);free(n);}}
void lp_native_engine_stats(const LpNativeEngine *engine, LpNativeFrameStats *out) {
 if (!out) return;
 if (!engine) { *out = (LpNativeFrameStats){0}; return; }
 *out = engine->stats;
}
void lp_native_engine_stats_reset(LpNativeEngine *engine) {
 if (!engine) return;
 engine->stats = (LpNativeFrameStats){0};
}
void lp_native_engine_set_fast_path(LpNativeEngine *engine, bool enabled) {
 if (!engine) return;
 engine->fast_path_enabled = enabled;
 if (!enabled) engine->cache.valid = false;
}
bool lp_native_engine_fast_path_enabled(const LpNativeEngine *engine) {
 return engine && engine->fast_path_enabled;
}
LpNativeStatus lp_native_stylesheet_parse(const uint8_t *b,size_t len,LpNativeStylesheet **out,LpNativeError *e){
 if(!out||(!b&&len))return fail(e,LP_NATIVE_INVALID_INPUT,"invalid stylesheet span");
 LpNativeStylesheet *n=calloc(1,sizeof(*n));if(!n)return fail(e,LP_NATIVE_RESOURCE_FAILURE,"stylesheet allocation");
 char error[192]={0};if(!lpcss_parse(b,len,&n->sheet,error,sizeof(error))){lpcss_stylesheet_free(&n->sheet);free(n);return fail(e,LP_NATIVE_INVALID_INPUT,error);}
 n->sheet_id=(uint64_t)atomic_fetch_add_explicit(&g_lp_sheet_id_seq,1,memory_order_relaxed);
 sheet_index_fastpath_metadata(n);
 atomic_init(&n->refs,1);LpNativeStylesheet *old=*out;*out=n;lp_native_stylesheet_release(old);return LP_NATIVE_READY;
}
bool lp_native_stylesheet_retain(LpNativeStylesheet *n){return n&&retain_refs(&n->refs);}
void lp_native_stylesheet_release(LpNativeStylesheet *n){if(n&&atomic_fetch_sub(&n->refs,1)==1){free(n->hover_rule_indices);lpcss_stylesheet_free(&n->sheet);free(n);}}
const LpCssStylesheet *lp_native_stylesheet_css(const LpNativeStylesheet *n){return n?&n->sheet:NULL;}
uint32_t lp_native_stylesheet_font_face_count(const LpNativeStylesheet *n){return n?n->sheet.font_face_count:0u;}
const LpCssFontFace *lp_native_stylesheet_font_face_at(const LpNativeStylesheet *n,uint32_t idx){return (n&&idx<n->sheet.font_face_count)?&n->sheet.font_faces[idx]:NULL;}
bool lp_native_frame_retain(LpNativeFrame *n){return n&&retain_refs(&n->refs);}
void lp_native_frame_release(LpNativeFrame *n){if(n&&atomic_fetch_sub(&n->refs,1)==1){lp_vt_release(n->vt);free(n->scroll_nodes);free(n->sticky_nodes);free(n->animations);free(n->transitions);free(n->size_transitions);free(n->motion_transitions);free(n->flips);free(n->flip_buckets);lp_styled_doc_free(&n->doc);lp_measurer_destroy_callbacks(n->measurer);lp_mirror_free(&n->mirror);lp_native_stylesheet_release(n->sheet);lp_native_engine_release(n->engine);free(n);}}
/* Check exact canonical spans before clone/projection or any layout C-string
 * consumer. Native-view business properties deliberately stay opaque. */
static LpNativeStatus check_span(const void *p,size_t len,int64_t id,const char *field,LpNativeError *e){
 if(len&&!p)return fail(e,LP_NATIVE_INVALID_INPUT,"invalid semantic span");
 if(len&&memchr(p,0,len)){
  fail(e,LP_NATIVE_UNSUPPORTED_NUL,field);if(e)e->node_id=id;
  return LP_NATIVE_UNSUPPORTED_NUL;
 }
 return LP_NATIVE_READY;
}
static LpNativeStatus preflight(const LpViewMirror *m,LpNativeError *e){
 for(size_t i=0;i<m->bucket_cap;i++){
  const LpMirrorNode *n=m->buckets[i];if(!n)continue;
  LpNativeStatus s;
  if((s=check_span(n->label,n->label_len,n->id,"label",e)) ||
     (s=check_span(n->value,n->value_len,n->id,"value",e)) ||
     (s=check_span(n->error,n->error_len,n->id,"error",e)))return s;
  const char *field=NULL;
  if(n->element && !lp_props_require_c_strings(n->element,&field)){
   fail(e,LP_NATIVE_UNSUPPORTED_NUL,field);if(e)e->node_id=n->id;
   return LP_NATIVE_UNSUPPORTED_NUL;
  }
 }
 return LP_NATIVE_READY;
}
typedef struct {
 const LpCssDiagnosticOptions *forward;
 LpNativeFrameReport *report;
 bool reject;
 LpNativeStatus status;
} FrameDiagnostics;
static void animation_diagnostic(const LpCssDiagnostic *d,void *context) {
 FrameDiagnostics *ctx=context;
 if(ctx->report){
  ctx->report->diagnostic_count++;
  if(d->code!=LP_CSS_DIAG_RETAINED)ctx->report->unresolved_css_count++;
 }
 if(d->code==LP_CSS_DIAG_RESOURCE_FAILURE)ctx->status=LP_NATIVE_RESOURCE_FAILURE;
 else if(ctx->reject&&d->code!=LP_CSS_DIAG_RETAINED&&ctx->status==LP_NATIVE_READY)
  ctx->status=LP_NATIVE_CSS_POLICY_REJECTED;
 if(ctx->forward->sink)ctx->forward->sink(d,ctx->forward->context);
}
static bool sda_is_scroll_container(const LpLayoutNode *n) {
 return n && n->laid_out && (n->scroll_x || n->scroll_y);
}
static const LpLayoutNode *sda_find_nearest_scroller(const LpNativeFrame *frame, const LpLayoutNode *n) {
 for (const LpLayoutNode *cur = n ? n->dom_parent : NULL; cur; cur = cur->dom_parent) {
  if (sda_is_scroll_container(cur)) return cur;
 }
 return sda_is_scroll_container(frame->doc.root) ? frame->doc.root : NULL;
}
static bool sda_axis_is_x(LpTimelineAxis ax) {
 return ax == LP_TL_AXIS_INLINE || ax == LP_TL_AXIS_X;
}
static bool sda_node_has_scope(const LpLayoutNode *n, const char *name) {
 if (!n || !name || !n->style.scroll_anim_props) return false;
 const LpScrollAnimProps *sp = n->style.scroll_anim_props;
 for (uint8_t i = 0; i < sp->timeline_scope_count && i < LP_MAX_TIMELINE_DECLS; i++) {
  if (sp->timeline_scopes[i] && strcmp(sp->timeline_scopes[i], name) == 0) return true;
 }
 return false;
}
static bool sda_node_defines_timeline(const LpLayoutNode *n, const char *name,
 bool *out_is_view, LpTimelineAxis *out_axis, LpCssLength *out_ins_s, LpCssLength *out_ins_e) {
 if (!n || !name || !n->laid_out || lp_layout_used_display(n) == LP_DISP_NONE || !n->style.scroll_anim_props)
  return false;
 const LpScrollAnimProps *sp = n->style.scroll_anim_props;
 for (int i = (int)sp->scroll_tl_name_count - 1; i >= 0; i--) {
  if (i < LP_MAX_TIMELINE_DECLS && sp->scroll_tl_names[i] && strcmp(sp->scroll_tl_names[i], name) == 0) {
   *out_is_view = false;
   *out_axis = sp->scroll_tl_axis_count > 0 ? sp->scroll_tl_axes[(unsigned)i % sp->scroll_tl_axis_count] : LP_TL_AXIS_BLOCK;
   *out_ins_s = lp_len_auto();
   *out_ins_e = lp_len_auto();
   return true;
  }
 }
 for (int i = (int)sp->view_tl_name_count - 1; i >= 0; i--) {
  if (i < LP_MAX_TIMELINE_DECLS && sp->view_tl_names[i] && strcmp(sp->view_tl_names[i], name) == 0) {
   *out_is_view = true;
   *out_axis = sp->view_tl_axis_count > 0 ? sp->view_tl_axes[(unsigned)i % sp->view_tl_axis_count] : LP_TL_AXIS_BLOCK;
   if (sp->view_tl_inset_count > 0) {
    unsigned idx = (unsigned)i % sp->view_tl_inset_count;
    *out_ins_s = sp->view_tl_inset_start[idx];
    *out_ins_e = sp->view_tl_inset_end[idx];
   } else {
    *out_ins_s = lp_len_auto();
    *out_ins_e = lp_len_auto();
   }
   return true;
  }
 }
 return false;
}
static bool sda_find_scoped_descendant(const LpNativeFrame *frame, const LpLayoutNode *scope_root,
 const char *name, const LpLayoutNode **out_src, bool *out_is_view,
 LpTimelineAxis *out_axis, LpCssLength *out_ins_s, LpCssLength *out_ins_e) {
 size_t matches = 0;
 const LpLayoutNode *found_node = NULL;
 bool found_view = false;
 LpTimelineAxis found_axis = LP_TL_AXIS_BLOCK;
 LpCssLength found_ins_s = lp_len_auto(), found_ins_e = lp_len_auto();
 for (size_t i = 0; i < frame->doc.node_count; i++) {
  const LpLayoutNode *cand = frame->doc.all_nodes[i];
  if (!cand || cand == scope_root) continue;
  bool is_v = false;
  LpTimelineAxis ax = LP_TL_AXIS_BLOCK;
  LpCssLength ins_s = lp_len_auto(), ins_e = lp_len_auto();
  if (!sda_node_defines_timeline(cand, name, &is_v, &ax, &ins_s, &ins_e)) continue;
  bool in_scope = false;
  for (const LpLayoutNode *a = cand->dom_parent; a; a = a->dom_parent) {
   if (a == scope_root) { in_scope = true; break; }
   if (sda_node_has_scope(a, name)) break; /* inner timeline-scope shadows this name */
  }
  if (!in_scope) continue;
  matches++;
  if (matches > 1) return false; /* duplicate timelines in same scope become inactive */
  found_node = cand;
  found_view = is_v;
  found_axis = ax;
  found_ins_s = ins_s;
  found_ins_e = ins_e;
 }
 if (matches != 1) return false;
 *out_src = found_node;
 *out_is_view = found_view;
 *out_axis = found_axis;
 *out_ins_s = found_ins_s;
 *out_ins_e = found_ins_e;
 return true;
}
static bool sda_find_named_timeline(const LpNativeFrame *frame, const LpLayoutNode *target,
 const char *name, const LpLayoutNode **out_src, bool *out_is_view,
 LpTimelineAxis *out_axis, LpCssLength *out_ins_s, LpCssLength *out_ins_e,
 bool *out_has_scope) {
 if (out_has_scope) *out_has_scope = false;
 if (!name || !*name) return false;
 for (const LpLayoutNode *cur = target; cur; cur = cur->dom_parent) {
  if (sda_node_defines_timeline(cur, name, out_is_view, out_axis, out_ins_s, out_ins_e)) {
   *out_src = cur;
   return true;
  }
  if (sda_node_has_scope(cur, name)) {
   if (out_has_scope) *out_has_scope = true;
   return sda_find_scoped_descendant(frame, cur, name, out_src, out_is_view, out_axis, out_ins_s, out_ins_e);
  }
 }
 return false;
}
static void sda_scroller_metrics(const LpLayoutNode *sc, bool is_x,
 float *out_client, float *out_max_scroll, float *out_pos) {
 float client = is_x
  ? fmaxf(0.0f, sc->width - sc->style.border_left - sc->style.border_right - sc->scrollbar_gutter_left - sc->scrollbar_gutter_right)
  : fmaxf(0.0f, sc->height - sc->style.border_top - sc->style.border_bottom - sc->scrollbar_gutter_bottom);
 float total = is_x ? sc->scroll_width : sc->scroll_height;
 *out_client = client;
 *out_max_scroll = fmaxf(0.0f, total - client);
 *out_pos = is_x ? sc->scroll_offset_x : sc->scroll_offset_y;
}
static void sda_view_range_bounds(LpAnimRangeName rn,
 double o_enter_start, double o_enter_end, double o_exit_start, double o_exit_end,
 double *out_r0, double *out_r1) {
 switch (rn) {
 case LP_ANIM_RANGE_CONTAIN:
  *out_r0 = fmin(o_enter_end, o_exit_start);
  *out_r1 = fmax(o_enter_end, o_exit_start);
  break;
 case LP_ANIM_RANGE_ENTRY:
  *out_r0 = o_enter_start;
  *out_r1 = fmin(o_enter_end, o_exit_start);
  break;
 case LP_ANIM_RANGE_EXIT:
  *out_r0 = fmax(o_enter_end, o_exit_start);
  *out_r1 = o_exit_end;
  break;
 case LP_ANIM_RANGE_ENTRY_CROSSING:
  *out_r0 = o_enter_start;
  *out_r1 = o_enter_end;
  break;
 case LP_ANIM_RANGE_EXIT_CROSSING:
  *out_r0 = o_exit_start;
  *out_r1 = o_exit_end;
  break;
 default: /* COVER / NORMAL / OFFSET_ONLY */
  *out_r0 = o_enter_start;
  *out_r1 = o_exit_end;
  break;
 }
}
static void sda_resolve_scroll_timeline(const LpLayoutNode *sc, bool is_x,
 LpAnimRangeBound rs, LpAnimRangeBound re,
 bool *out_active, double *out_progress, bool *out_degenerate, bool *out_at_end) {
 *out_active = false; *out_progress = 0.0; *out_degenerate = false; *out_at_end = false;
 if (!sc || !sda_is_scroll_container(sc)) return;
 float client = 0.0f, max_scroll = 0.0f, scroll_pos = 0.0f;
 sda_scroller_metrics(sc, is_x, &client, &max_scroll, &scroll_pos);
 (void)client;
 if (max_scroll <= 1e-4f) return;
 double start_px = (rs.name == LP_ANIM_RANGE_OFFSET_ONLY && rs.has_offset)
  ? (double)lp_len_resolve_or(rs.offset, max_scroll, 0.0f) : 0.0;
 double end_px = (re.name == LP_ANIM_RANGE_OFFSET_ONLY && re.has_offset)
  ? (double)lp_len_resolve_or(re.offset, max_scroll, max_scroll) : (double)max_scroll;
 double span = end_px - start_px;
 *out_active = true;
 if (span <= 1e-5) {
  *out_degenerate = true;
  *out_progress = ((double)scroll_pos < start_px) ? -1.0 : 1.0;
 } else {
  *out_progress = ((double)scroll_pos - start_px) / span;
  *out_at_end = (fabs((double)scroll_pos - (double)max_scroll) <= 1e-3 && fabs(end_px - (double)max_scroll) <= 1e-3);
 }
}
static void sda_resolve_view_timeline(const LpNativeFrame *frame, const LpLayoutNode *subj,
 bool is_x, LpCssLength ins_s_len, LpCssLength ins_e_len,
 LpAnimRangeBound rs, LpAnimRangeBound re,
 bool *out_active, double *out_progress, bool *out_degenerate, bool *out_at_end) {
 *out_active = false; *out_progress = 0.0; *out_degenerate = false; *out_at_end = false;
 if (!subj || !subj->laid_out) return;
 const LpLayoutNode *sc = sda_find_nearest_scroller(frame, subj);
 if (!sc || !sda_is_scroll_container(sc)) return;
 float client = 0.0f, max_scroll = 0.0f, scroll_pos = 0.0f;
 sda_scroller_metrics(sc, is_x, &client, &max_scroll, &scroll_pos);
 if (max_scroll <= 1e-4f) return;
 LpCssLength sp_start = is_x ? sc->style.scroll_padding_left : sc->style.scroll_padding_top;
 LpCssLength sp_end   = is_x ? sc->style.scroll_padding_right : sc->style.scroll_padding_bottom;
 float ins_start = lp_len_is_auto(ins_s_len)
  ? (lp_len_is_auto(sp_start) ? 0.0f : lp_len_resolve_or(sp_start, client, 0.0f))
  : lp_len_resolve_or(ins_s_len, client, 0.0f);
 float ins_end = lp_len_is_auto(ins_e_len)
  ? (lp_len_is_auto(sp_end) ? 0.0f : lp_len_resolve_or(sp_end, client, 0.0f))
  : lp_len_resolve_or(ins_e_len, client, 0.0f);
 double vp = (double)client - (double)ins_start - (double)ins_end;
 double s_start = is_x
  ? ((double)subj->abs_x - ((double)sc->abs_x + (double)sc->style.border_left + (double)sc->scrollbar_gutter_left))
  : ((double)subj->abs_y - ((double)sc->abs_y + (double)sc->style.border_top));
 double s_size = is_x ? (double)subj->width : (double)subj->height;
 double s_end = s_start + s_size;
 double o_enter_start = s_start - (double)ins_start - vp;
 double o_enter_end   = s_end   - (double)ins_start - vp;
 double o_exit_start  = s_start - (double)ins_start;
 double o_exit_end    = s_end   - (double)ins_start;
 double r0 = 0.0, r1 = 0.0;
 sda_view_range_bounds(rs.name, o_enter_start, o_enter_end, o_exit_start, o_exit_end, &r0, &r1);
 double start_px = rs.has_offset ? (r0 + (double)lp_len_resolve_or(rs.offset, (float)(r1 - r0), 0.0f)) : r0;
 sda_view_range_bounds(re.name, o_enter_start, o_enter_end, o_exit_start, o_exit_end, &r0, &r1);
 double end_px = re.has_offset ? (r0 + (double)lp_len_resolve_or(re.offset, (float)(r1 - r0), (float)(r1 - r0))) : r1;
 double span = end_px - start_px;
 *out_active = true;
 if (span <= 1e-5) {
  *out_degenerate = true;
  *out_progress = ((double)scroll_pos < start_px) ? -1.0 : 1.0;
 } else {
  *out_progress = ((double)scroll_pos - start_px) / span;
  *out_at_end = (fabs((double)scroll_pos - (double)max_scroll) <= 1e-3 && fabs(end_px - (double)max_scroll) <= 1e-3);
 }
}
static void resolve_scroll_driven_timeline_params(const LpNativeFrame *frame, const LpLayoutNode *n,
 LpAnimTimelineKind tl_kind, LpScrollerKind scroller, LpTimelineAxis axis,
 LpCssLength ins_s_in, LpCssLength ins_e_in, const char *tl_name,
 LpAnimRangeBound range_start, LpAnimRangeBound range_end,
 bool *out_null_timeline, bool *out_active, double *out_progress, bool *out_degenerate, bool *out_at_end) {
 *out_null_timeline = false; *out_active = false; *out_progress = 0.0; *out_degenerate = false; *out_at_end = false;
 if (tl_kind == LP_ANIM_TIMELINE_NONE) { *out_null_timeline = true; return; }
 if (tl_kind == LP_ANIM_TIMELINE_SCROLL) {
  const LpLayoutNode *sc = NULL;
  if (scroller == LP_SCROLLER_SELF) sc = sda_is_scroll_container(n) ? n : NULL;
  else if (scroller == LP_SCROLLER_ROOT) sc = frame->doc.root;
  else sc = sda_find_nearest_scroller(frame, n);
  sda_resolve_scroll_timeline(sc, sda_axis_is_x(axis), range_start, range_end,
   out_active, out_progress, out_degenerate, out_at_end);
 } else if (tl_kind == LP_ANIM_TIMELINE_VIEW) {
  sda_resolve_view_timeline(frame, n, sda_axis_is_x(axis),
   ins_s_in, ins_e_in, range_start, range_end,
   out_active, out_progress, out_degenerate, out_at_end);
 } else if (tl_kind == LP_ANIM_TIMELINE_NAMED) {
  const LpLayoutNode *src = NULL;
  bool is_view = false, has_scope = false;
  LpTimelineAxis ax = LP_TL_AXIS_BLOCK;
  LpCssLength ins_s = lp_len_auto(), ins_e = lp_len_auto();
  if (!sda_find_named_timeline(frame, n, tl_name, &src, &is_view, &ax, &ins_s, &ins_e, &has_scope) || !src) {
   /* Scoped unresolved/duplicate timelines are inactive deferred progress timelines (ct=null);
    * unscoped unresolved names have timeline=null (Web Animations 2 holdTime=0). */
   *out_null_timeline = !has_scope;
   return;
  }
  if (is_view) {
   sda_resolve_view_timeline(frame, src, sda_axis_is_x(ax), ins_s, ins_e, range_start, range_end,
    out_active, out_progress, out_degenerate, out_at_end);
  } else {
   const LpLayoutNode *sc = src;
   if (!sda_is_scroll_container(sc) && sc->overflow_override &&
       (sc->style.tag_kind == LP_TAG_KIND_HTML || sc->style.tag_kind == LP_TAG_KIND_BODY)) {
    sc = frame->doc.root;
   }
   sda_resolve_scroll_timeline(sc, sda_axis_is_x(ax), range_start, range_end,
    out_active, out_progress, out_degenerate, out_at_end);
  }
 }
}
static size_t anim_node_layer_count(const LpComputedStyle *s) {
 if (s->anim_list && s->anim_list->count > 0) return s->anim_list->count;
 return s->anim_name ? 1u : 0u;
}
static const char *anim_node_layer_name(const LpComputedStyle *s, size_t li) {
 if (s->anim_list && s->anim_list->count > 0) return li < s->anim_list->count ? s->anim_list->layers[li].name : NULL;
 return li == 0 ? s->anim_name : NULL;
}
static LpAnimTimelineKind anim_node_layer_tl_kind(const LpComputedStyle *s, size_t li) {
 if (s->anim_list && s->anim_list->count > 0) return li < s->anim_list->count ? s->anim_list->layers[li].timeline_kind : LP_ANIM_TIMELINE_AUTO;
 return s->scroll_anim_props ? s->scroll_anim_props->timeline_kind : LP_ANIM_TIMELINE_AUTO;
}
static bool anim_node_has_work(const LpCssStylesheet *sheet, const LpLayoutNode *n, bool live,
 size_t *out_time_layers, size_t *out_scroll_layers) {
 *out_time_layers = 0; *out_scroll_layers = 0;
 if (!n->laid_out || lp_layout_used_display(n) == LP_DISP_NONE) return false;
 size_t lc = anim_node_layer_count(&n->style);
 for (size_t li = 0; li < lc; li++) {
  const char *name = anim_node_layer_name(&n->style, li);
  if (!name || !lpcss_find_keyframes(sheet, name)) continue;
  LpAnimTimelineKind tlk = anim_node_layer_tl_kind(&n->style, li);
  if (tlk == LP_ANIM_TIMELINE_AUTO) { if (live) (*out_time_layers)++; }
  else (*out_scroll_layers)++;
 }
 return (*out_time_layers > 0 || *out_scroll_layers > 0);
}
static size_t anim_build_node_inputs(const LpNativeFrame *candidate, const LpNativeFrame *prior,
 const LpLayoutNode *n, bool live, bool reuse, double sample_time_ms, LpNativeFrame *reg_out,
 LpAnimLayerInput inputs[LP_MAX_ANIM_LAYERS]) {
 const LpComputedStyle *s = &n->style;
 size_t lc = anim_node_layer_count(s);
 if (lc > LP_MAX_ANIM_LAYERS) lc = LP_MAX_ANIM_LAYERS;
 for (size_t li = 0; li < lc; li++) {
  inputs[li] = (LpAnimLayerInput){0};
  const char *name = anim_node_layer_name(s, li);
  if (!name || !lpcss_find_keyframes(&candidate->sheet->sheet, name)) {
   inputs[li].use_progress = true;
   inputs[li].timeline_active = false;
   continue;
  }
  LpAnimTimelineKind tlk = anim_node_layer_tl_kind(s, li);
  if (tlk == LP_ANIM_TIMELINE_AUTO) {
   if (live) {
    double start = sample_time_ms;
    if (reuse) {
     for (size_t j = 0; j < prior->animation_count; j++) {
      if (prior->animations[j].node_id == n->id &&
          prior->animations[j].layer_index == (uint8_t)li &&
          !strcmp(prior->animations[j].name, name)) {
       start = prior->animations[j].start_ms;
       break;
      }
     }
    }
    if (reg_out) {
     reg_out->animations[reg_out->animation_count++] =
      (LpFrameAnimation){ n->id, (uint8_t)li, name, start };
    }
    inputs[li].use_progress = false;
    inputs[li].elapsed_ms = sample_time_ms - start;
   } else {
    /* AT_REST mode on a mixed node (time-driven layer + scroll-driven layer):
     * reproduce the at-rest fill state of the time-driven layer. */
    bool paused = (s->anim_list && s->anim_list->count > 0) ? s->anim_list->layers[li].paused : s->anim_paused;
    LpAnimFill fill = (s->anim_list && s->anim_list->count > 0) ? s->anim_list->layers[li].fill : s->anim_fill;
    float dur = (s->anim_list && s->anim_list->count > 0) ? s->anim_list->layers[li].duration_ms : s->anim_duration_ms;
    float del = (s->anim_list && s->anim_list->count > 0) ? s->anim_list->layers[li].delay_ms : s->anim_delay_ms;
    float iters = (s->anim_list && s->anim_list->count > 0) ? s->anim_list->layers[li].iterations : s->anim_iterations;
    if (paused) {
     inputs[li].use_progress = false;
     inputs[li].elapsed_ms = 0.0;
    } else if (fill == LP_ANIM_FILL_FORWARDS || fill == LP_ANIM_FILL_BOTH) {
     inputs[li].use_progress = false;
     double total = (double)del + (double)dur * (isfinite(iters) ? (double)iters : 1.0) + 1.0;
     inputs[li].elapsed_ms = total > 0.0 ? total : 1.0;
    } else {
     inputs[li].use_progress = true;
     inputs[li].timeline_active = false;
    }
   }
  } else {
   bool tl_null = false, tl_active = false, range_deg = false, at_end = false;
   double progress = 0.0;
   if (s->anim_list && s->anim_list->count > 0) {
    const LpAnimLayer *L = &s->anim_list->layers[li];
    resolve_scroll_driven_timeline_params(candidate, n, L->timeline_kind, L->timeline_scroller,
     L->timeline_axis, L->timeline_inset_start, L->timeline_inset_end, L->timeline_name,
     L->range_start, L->range_end, &tl_null, &tl_active, &progress, &range_deg, &at_end);
   } else if (s->scroll_anim_props) {
    const LpScrollAnimProps *sp = s->scroll_anim_props;
    resolve_scroll_driven_timeline_params(candidate, n, sp->timeline_kind, sp->timeline_scroller,
     sp->timeline_axis, sp->timeline_inset_start, sp->timeline_inset_end, sp->timeline_name,
     sp->range_start, sp->range_end, &tl_null, &tl_active, &progress, &range_deg, &at_end);
   } else {
    tl_null = true;
   }
   if (tl_null) {
    inputs[li].use_progress = false;
    inputs[li].elapsed_ms = 0.0;
   } else {
    inputs[li].use_progress = true;
    inputs[li].timeline_active = tl_active;
    inputs[li].overall_progress = progress;
    inputs[li].range_degenerate = range_deg;
    inputs[li].at_timeline_end = at_end;
   }
  }
 }
 return lc;
}
static LpNativeStatus prepare_animations(LpNativeFrame *candidate,const LpNativeFrame *prior,
 const LpNativeFrameRequest *r,LpNativeFrameReport *report,LpNativeError *error) {
 bool live = (r->motion_policy == LP_NATIVE_MOTION_LIVE);
 size_t time_count=0, scroll_count=0;
 for(size_t i=0;i<candidate->doc.node_count;i++){
  size_t tc=0, sc=0;
  if(anim_node_has_work(&candidate->sheet->sheet,candidate->doc.all_nodes[i],live,&tc,&sc)){
   time_count+=tc; scroll_count+=sc;
  }
 }
 if(!time_count&&!scroll_count)return LP_NATIVE_READY;
 if(scroll_count>0)candidate->has_scroll_driven_anim=true;
 if(time_count){
  if(time_count>SIZE_MAX/sizeof(*candidate->animations))return fail(error,LP_NATIVE_RESOURCE_FAILURE,"animation registry overflow");
  candidate->animations=calloc(time_count,sizeof(*candidate->animations));
  if(!candidate->animations)return fail(error,LP_NATIVE_RESOURCE_FAILURE,"animation registry allocation");
 }
 FrameDiagnostics ctx={&r->diagnostics,report,r->reject_unresolved_css,LP_NATIVE_READY};
 LpCssDiagnosticOptions diagnostics={animation_diagnostic,&ctx,r->diagnostics.target};
 bool reuse=live&&prior&&prior->motion_policy==LP_NATIVE_MOTION_LIVE&&prior->engine==candidate->engine&&lp_epoch_eq(prior->epoch,candidate->epoch)&&
  candidate->mirror.generation>=prior->mirror.generation;
 for(size_t i=0;i<candidate->doc.node_count;i++){
  LpLayoutNode *n=candidate->doc.all_nodes[i];
  size_t tc=0, sc=0;
  if(!anim_node_has_work(&candidate->sheet->sheet,n,live,&tc,&sc))continue;
  LpAnimLayerInput inputs[LP_MAX_ANIM_LAYERS];
  size_t lc=anim_build_node_inputs(candidate,prior,n,live,reuse,r->sample_time_ms,candidate,inputs);
  LpAnimSample sample={0};bool resolved=false;
  float trx=0,try_=0,trw=n->width,trh=n->height;
  lp_layout_transform_ref_box(n,&trx,&try_,&trw,&trh);
  LpCssComputeStatus result=lpcss_animation_sample_layers_checked(&candidate->sheet->sheet,&n->style,r->viewport,
   trw,trh,inputs,lc,&sample,&resolved,&diagnostics);
  LpNativeStatus status=result==LP_CSS_COMPUTE_OK?ctx.status:
   result==LP_CSS_COMPUTE_RESOURCE_AUDIT_INCOMPLETE?LP_NATIVE_CSS_AUDIT_INCOMPLETE:
   result==LP_CSS_COMPUTE_RESOURCE_FAILURE?LP_NATIVE_RESOURCE_FAILURE:LP_NATIVE_INVALID_INPUT;
  if(status!=LP_NATIVE_READY){fail(error,status,"checked animation sample refused");if(error)error->node_id=n->id;return status;}
  if(!resolved){fail(error,LP_NATIVE_CSS_POLICY_REJECTED,"registered animation could not be sampled");if(error)error->node_id=n->id;return LP_NATIVE_CSS_POLICY_REJECTED;}
  n->anim=sample;n->anim_live=sample.has_opacity||sample.has_bg||sample.has_transform;
  if(tc>0&&!sample.finished)candidate->animations_running=true;
 }
 return LP_NATIVE_READY;
}
static LpNativeVisual static_visual_for_style(const LpLayoutNode *node,const LpComputedStyle *s) {
 LpNativeVisual result={.opacity=s->opacity,.background_color=s->background_color,.color=s->color,
  .border_colors={s->border_top_color,s->border_right_color,s->border_bottom_color,s->border_left_color},
  .visible=s->visible,.display=s->display,
  .border_styles={s->border_top_style,s->border_right_style,s->border_bottom_style,s->border_left_style}};
 float trx=0,try_=0,trw=node->width,trh=node->height;
 lp_layout_transform_ref_box(node,&trx,&try_,&trw,&trh);
 lp_transform_resolve(&s->transform,trw,trh,&result.tx,&result.ty,&result.sx,&result.sy,&result.deg);
 return result;
}
static LpNativeVisual static_visual(const LpLayoutNode *node) {
 return static_visual_for_style(node,&node->style);
}
static bool visual_finite(const LpNativeVisual *v) {
 return isfinite(v->opacity)&&isfinite(v->tx)&&isfinite(v->ty)&&isfinite(v->sx)&&isfinite(v->sy)&&isfinite(v->deg);
}
static bool transition_allows_bit(const LpCssTransitionItem *item,uint32_t bit) {
 if((bit&LP_CSS_TRANSITION_DISCRETE_MASK)&&item->behavior!=LP_TRANSITION_BEHAVIOR_ALLOW_DISCRETE)return false;
 return true;
}
static bool component_equal(const LpNativeVisual *a,const LpNativeVisual *b,uint32_t bit) {
 switch(bit) {
 case LP_CSS_TRANSITION_OPACITY:return a->opacity==b->opacity;
 case LP_CSS_TRANSITION_TRANSFORM:return a->tx==b->tx&&a->ty==b->ty&&a->sx==b->sx&&a->sy==b->sy&&a->deg==b->deg;
 case LP_CSS_TRANSITION_BACKGROUND_COLOR:return a->background_color==b->background_color;
 case LP_CSS_TRANSITION_COLOR:return a->color==b->color;
 case LP_CSS_TRANSITION_VISIBILITY:return a->visible==b->visible;
 case LP_CSS_TRANSITION_DISPLAY:return a->display==b->display;
 default:
  for(unsigned i=0;i<4;i++){
   if(bit==((uint32_t)LP_CSS_TRANSITION_BORDER_TOP_COLOR<<i))return a->border_colors[i]==b->border_colors[i];
   if(bit==((uint32_t)LP_CSS_TRANSITION_BORDER_TOP_STYLE<<i))return a->border_styles[i]==b->border_styles[i];
  }
  return false;
 }
}
static void component_copy(LpNativeVisual *to,const LpNativeVisual *from,uint32_t bit) {
 switch(bit) {
 case LP_CSS_TRANSITION_OPACITY:to->opacity=from->opacity;break;
 case LP_CSS_TRANSITION_TRANSFORM:to->tx=from->tx;to->ty=from->ty;to->sx=from->sx;to->sy=from->sy;to->deg=from->deg;break;
 case LP_CSS_TRANSITION_BACKGROUND_COLOR:to->background_color=from->background_color;break;
 case LP_CSS_TRANSITION_COLOR:to->color=from->color;break;
 case LP_CSS_TRANSITION_VISIBILITY:to->visible=from->visible;break;
 case LP_CSS_TRANSITION_DISPLAY:to->display=from->display;break;
 default:
  for(unsigned i=0;i<4;i++){
   if(bit==((uint32_t)LP_CSS_TRANSITION_BORDER_TOP_COLOR<<i))to->border_colors[i]=from->border_colors[i];
   if(bit==((uint32_t)LP_CSS_TRANSITION_BORDER_TOP_STYLE<<i))to->border_styles[i]=from->border_styles[i];
  }
  break;
 }
 to->mask|=bit;
}
static void component_lerp(LpNativeVisual *out,const LpNativeVisual *from,const LpNativeVisual *to,uint32_t bit,float t) {
 *out=*to;
 switch(bit) {
 case LP_CSS_TRANSITION_OPACITY:out->opacity=lp_lerpf(from->opacity,to->opacity,t);break;
 case LP_CSS_TRANSITION_TRANSFORM:
  out->tx=lp_lerpf(from->tx,to->tx,t);out->ty=lp_lerpf(from->ty,to->ty,t);
  out->sx=lp_lerpf(from->sx,to->sx,t);out->sy=lp_lerpf(from->sy,to->sy,t);out->deg=lp_lerpf(from->deg,to->deg,t);break;
 case LP_CSS_TRANSITION_BACKGROUND_COLOR:out->background_color=lp_color_lerp(from->background_color,to->background_color,t);break;
 case LP_CSS_TRANSITION_COLOR:out->color=lp_color_lerp(from->color,to->color,t);break;
 case LP_CSS_TRANSITION_VISIBILITY:
  if(from->visible==to->visible)out->visible=to->visible;
  else if(t<=0.0f)out->visible=from->visible;
  else if(t>=1.0f)out->visible=to->visible;
  else out->visible=true;
  break;
 case LP_CSS_TRANSITION_DISPLAY:
  if(from->display==to->display)out->display=to->display;
  else if(from->display==LP_DISP_NONE)out->display=to->display;
  else if(to->display==LP_DISP_NONE)out->display=(t>=1.0f)?LP_DISP_NONE:from->display;
  else out->display=(t<0.5f)?from->display:to->display;
  break;
 default:
  for(unsigned i=0;i<4;i++){
   if(bit==((uint32_t)LP_CSS_TRANSITION_BORDER_TOP_COLOR<<i))out->border_colors[i]=lp_color_lerp(from->border_colors[i],to->border_colors[i],t);
   if(bit==((uint32_t)LP_CSS_TRANSITION_BORDER_TOP_STYLE<<i))out->border_styles[i]=(t<0.5f)?from->border_styles[i]:to->border_styles[i];
  }
  break;
 }
}
static bool transition_sample(const LpFrameTransition *transition,double time,LpNativeVisual *value,float *progress) {
 double elapsed=time-transition->start_ms-transition->delay_ms;
 if(elapsed<0){*value=transition->from;*progress=0;return true;}
 if(transition->duration_ms<=0||elapsed>=transition->duration_ms){*value=transition->to;*progress=1;return false;}
 *progress=lp_timing_eval(&transition->timing,(float)(elapsed/transition->duration_ms));
 component_lerp(value,&transition->from,&transition->to,transition->property,*progress);
 return true;
}
static const LpFrameTransition *prior_transition(const LpNativeFrame *prior,int64_t id,uint32_t bit) {
 for(size_t i=0;i<prior->transition_count;i++)if(prior->transitions[i].node_id==id&&prior->transitions[i].property==bit)return &prior->transitions[i];
 return NULL;
}
static bool plan_node_transition(const LpNativeFrame *prior,const LpLayoutNode *old,const LpLayoutNode *node,
 const LpNativeVisual *before,const LpNativeVisual *after,uint32_t bit,const LpCssTransitionItem *item,
 double sample_time_ms,LpFrameTransition *out_next) {
 const LpFrameTransition *previous=prior_transition(prior,node->id,bit);
 LpNativeVisual current=old->visual;float previous_progress=1;
 bool active=previous&&transition_sample(previous,sample_time_ms,&current,&previous_progress);
 if(active&&component_equal(&previous->to,after,bit)){*out_next=*previous;return true;}
 if(!component_equal(before,after,bit)&&!component_equal(previous?&current:&old->visual,after,bit)) {
  if(bit==LP_CSS_TRANSITION_DISPLAY&&before->display==LP_DISP_NONE)return false;
  LpFrameTransition next=(LpFrameTransition){.node_id=node->id,.property=bit,.start_ms=sample_time_ms,
   .duration_ms=item->duration_ms,.delay_ms=item->delay_ms,.reversing_factor=1,.timing=item->timing,
   .from=previous?current:old->visual,.to=*after,.reversing_start=previous?current:old->visual};
  if(active&&component_equal(&previous->reversing_start,after,bit)) {
   next.reversing_factor=fminf(1,fabsf(previous_progress*previous->reversing_factor+(1-previous->reversing_factor)));
   next.duration_ms*=next.reversing_factor;if(next.delay_ms<0)next.delay_ms*=next.reversing_factor;
   next.reversing_start=previous->to;
  }
  *out_next=next;
  return true;
 }
 return false;
}
static LpCssLength size_prop_from_style(const LpComputedStyle *s,uint32_t bit) {
 switch(bit) {
 case LP_CSS_TRANSITION_WIDTH:      return s->width;
 case LP_CSS_TRANSITION_HEIGHT:     return s->height;
 case LP_CSS_TRANSITION_MIN_WIDTH:  return s->min_width;
 case LP_CSS_TRANSITION_MIN_HEIGHT: return s->min_height;
 case LP_CSS_TRANSITION_MAX_WIDTH:  return s->max_width;
 case LP_CSS_TRANSITION_MAX_HEIGHT: return s->max_height;
 case LP_CSS_TRANSITION_FLEX_BASIS: return s->flex_basis;
 default: return lp_len_auto();
 }
}
static uint32_t size_bit_to_ovr(uint32_t bit) {
 switch(bit) {
 case LP_CSS_TRANSITION_WIDTH:      return LP_OVR_WIDTH;
 case LP_CSS_TRANSITION_HEIGHT:     return LP_OVR_HEIGHT;
 case LP_CSS_TRANSITION_MIN_WIDTH:  return LP_OVR_MIN_WIDTH;
 case LP_CSS_TRANSITION_MIN_HEIGHT: return LP_OVR_MIN_HEIGHT;
 case LP_CSS_TRANSITION_MAX_WIDTH:  return LP_OVR_MAX_WIDTH;
 case LP_CSS_TRANSITION_MAX_HEIGHT: return LP_OVR_MAX_HEIGHT;
 case LP_CSS_TRANSITION_FLEX_BASIS: return LP_OVR_FLEX_BASIS;
 default: return 0u;
 }
}
static LpDisplayOverride *find_or_add_override(LpDisplayOverride **list,size_t *count,size_t *cap,int64_t node_id) {
 for(size_t i=0;i<*count;i++) if((*list)[i].node_id==node_id) return &(*list)[i];
 if(*count==*cap) {
  size_t ncap=*cap?(*cap)*2:8;
  if(ncap>SIZE_MAX/sizeof(**list))return NULL;
  LpDisplayOverride *grown=realloc(*list,ncap*sizeof(**list));
  if(!grown)return NULL;
  *list=grown;*cap=ncap;
 }
 LpDisplayOverride *ov=&(*list)[(*count)++];
 memset(ov,0,sizeof(*ov));
 ov->node_id=node_id;
 return ov;
}
static void apply_size_override_field(LpDisplayOverride *ov,uint32_t bit,LpCssLength val) {
 uint32_t om=size_bit_to_ovr(bit);
 if(!om)return;
 ov->mask|=om;
 switch(bit) {
 case LP_CSS_TRANSITION_WIDTH:      ov->width=val; break;
 case LP_CSS_TRANSITION_HEIGHT:     ov->height=val; break;
 case LP_CSS_TRANSITION_MIN_WIDTH:  ov->min_width=val; break;
 case LP_CSS_TRANSITION_MIN_HEIGHT: ov->min_height=val; break;
 case LP_CSS_TRANSITION_MAX_WIDTH:  ov->max_width=val; break;
 case LP_CSS_TRANSITION_MAX_HEIGHT: ov->max_height=val; break;
 case LP_CSS_TRANSITION_FLEX_BASIS: ov->flex_basis=val; break;
 default: break;
 }
}
static bool size_transition_sample(const LpFrameSizeTransition *tr,double time,LpCssLength *out_val,float *out_progress) {
 double elapsed=time-tr->start_ms-tr->delay_ms;
 if(elapsed<0){*out_val=tr->from;*out_progress=0.0f;return true;}
 if(tr->duration_ms<=0||elapsed>=tr->duration_ms){*out_val=tr->to;*out_progress=1.0f;return false;}
 float p=lp_timing_eval(&tr->timing,(float)(elapsed/tr->duration_ms));
 *out_progress=p;
 if(lp_len_can_interpolate(tr->from,tr->to,tr->allow_keywords)) {
  *out_val=lp_len_interpolate(tr->from,tr->to,p,tr->allow_keywords);
 } else {
  *out_val=(p<0.5f)?tr->from:tr->to;
 }
 return true;
}
static const LpFrameSizeTransition *prior_size_transition(const LpNativeFrame *prior,int64_t id,uint32_t bit) {
 if(!prior)return NULL;
 for(size_t i=0;i<prior->size_transition_count;i++)
  if(prior->size_transitions[i].node_id==id&&prior->size_transitions[i].property==bit)
   return &prior->size_transitions[i];
 return NULL;
}
static bool append_size_transition(LpFrameSizeTransition **list,size_t *count,size_t *cap,const LpFrameSizeTransition *item) {
 if(*count==*cap) {
  size_t ncap=*cap?(*cap)*2:8;
  if(ncap>SIZE_MAX/sizeof(**list))return false;
  LpFrameSizeTransition *grown=realloc(*list,ncap*sizeof(**list));
  if(!grown)return false;
  *list=grown;*cap=ncap;
 }
 (*list)[(*count)++]=*item;
 return true;
}
static bool plan_node_size_transition(const LpNativeFrame *prior,const LpLayoutNode *old,const LpLayoutNode *node,
 LpCssLength before,LpCssLength after,uint32_t bit,const LpCssTransitionItem *item,
 double sample_time_ms,LpFrameSizeTransition *out_next) {
 bool allow_kw=(node->style.interpolate_size==LP_INTERPOLATE_SIZE_ALLOW_KEYWORDS);
 bool allow_disc=(item->behavior==LP_TRANSITION_BEHAVIOR_ALLOW_DISCRETE);
 const LpFrameSizeTransition *previous=prior_size_transition(prior,node->id,bit);
 LpCssLength current=before;float previous_progress=1.0f;
 bool active=previous&&size_transition_sample(previous,sample_time_ms,&current,&previous_progress);
 if(active&&lp_len_equal(previous->to,after)){*out_next=*previous;return true;}
 LpCssLength start_val=previous?current:before;
 if(!lp_len_equal(before,after)&&!lp_len_equal(start_val,after)) {
  if(!lp_len_can_interpolate(start_val,after,allow_kw)&&!allow_disc)return false;
  LpFrameSizeTransition next=(LpFrameSizeTransition){
   .node_id=node->id,.property=bit,.start_ms=sample_time_ms,
   .duration_ms=item->duration_ms,.delay_ms=item->delay_ms,.reversing_factor=1.0f,
   .timing=item->timing,.allow_keywords=allow_kw,.allow_discrete=allow_disc,
   .from=start_val,.to=after,.reversing_start=start_val
  };
  if(active&&lp_len_equal(previous->reversing_start,after)) {
   next.reversing_factor=fminf(1.0f,fabsf(previous_progress*previous->reversing_factor+(1.0f-previous->reversing_factor)));
   next.duration_ms*=next.reversing_factor;
   if(next.delay_ms<0)next.delay_ms*=next.reversing_factor;
   next.reversing_start=previous->to;
  }
  *out_next=next;
  return true;
 }
 (void)old;
 return false;
}
static LpNativeStatus collect_layout_overrides(const LpNativeFrame *candidate,const LpNativeFrame *prior,
 const LpNativeFrameRequest *request,LpDisplayOverride **out_overrides,size_t *out_count,
 LpFrameSizeTransition **out_size_tr,size_t *out_size_tr_count,bool *out_size_motion,LpNativeError *error) {
 *out_overrides=NULL;*out_count=0;
 *out_size_tr=NULL;*out_size_tr_count=0;
 *out_size_motion=false;
 bool live=(request->motion_policy==LP_NATIVE_MOTION_LIVE);
 bool reuse=live&&prior&&prior->motion_policy==LP_NATIVE_MOTION_LIVE&&
  prior->engine==candidate->engine&&lp_epoch_eq(prior->epoch,candidate->epoch)&&candidate->mirror.generation>=prior->mirror.generation;
 bool use_starting=live&&candidate->sheet->sheet.has_starting_style_rules;
 LpDisplayOverride *list=NULL;size_t count=0,cap=0;
 LpFrameSizeTransition *str=NULL;size_t str_count=0,str_cap=0;
 LpComputedStyle *starting_styles=NULL;uint8_t *has_starting=NULL;
 LpNativeStatus status=LP_NATIVE_READY;
 /* 1. Sizing @keyframes (time-driven in LIVE mode; scroll-driven in both AT_REST and LIVE modes). */
 for(size_t i=0;i<candidate->doc.node_count;i++) {
  const LpLayoutNode *n=candidate->doc.all_nodes[i];
  size_t tc=0, sc=0;
  if(!anim_node_has_work(&candidate->sheet->sheet,n,live,&tc,&sc))continue;
  LpAnimLayerInput inputs[LP_MAX_ANIM_LAYERS];
  size_t lc=anim_build_node_inputs(candidate,prior,n,live,reuse,request->sample_time_ms,NULL,inputs);
  LpAnimSample sample={0};bool resolved=false;
  float trx=0,try_=0,trw=n->width,trh=n->height;
  lp_layout_transform_ref_box(n,&trx,&try_,&trw,&trh);
  if(lpcss_animation_sample_layers_checked(&candidate->sheet->sheet,&n->style,request->viewport,
      trw,trh,inputs,lc,&sample,&resolved,NULL)!=LP_CSS_COMPUTE_OK||!resolved)continue;
  if(sample.has_width||sample.has_height||sample.has_min_width||sample.has_min_height||
     sample.has_max_width||sample.has_max_height||sample.has_flex_basis) {
   LpDisplayOverride *ov=find_or_add_override(&list,&count,&cap,n->id);
   if(!ov){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"layout override allocation");goto done;}
   if(sample.has_width)      apply_size_override_field(ov,LP_CSS_TRANSITION_WIDTH,sample.width);
   if(sample.has_height)     apply_size_override_field(ov,LP_CSS_TRANSITION_HEIGHT,sample.height);
   if(sample.has_min_width)  apply_size_override_field(ov,LP_CSS_TRANSITION_MIN_WIDTH,sample.min_width);
   if(sample.has_min_height) apply_size_override_field(ov,LP_CSS_TRANSITION_MIN_HEIGHT,sample.min_height);
   if(sample.has_max_width)  apply_size_override_field(ov,LP_CSS_TRANSITION_MAX_WIDTH,sample.max_width);
   if(sample.has_max_height) apply_size_override_field(ov,LP_CSS_TRANSITION_MAX_HEIGHT,sample.max_height);
   if(sample.has_flex_basis) apply_size_override_field(ov,LP_CSS_TRANSITION_FLEX_BASIS,sample.flex_basis);
  }
 }
 /* 2. Display and sizing transitions (LIVE mode: prior-frame diffs + @starting-style). */
 if(live&&(reuse||use_starting)) {
  if(use_starting&&candidate->doc.node_count>0) {
   starting_styles=calloc(candidate->doc.node_count,sizeof(*starting_styles));
   has_starting=calloc(candidate->doc.node_count,sizeof(*has_starting));
   if(!starting_styles||!has_starting){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"starting-style allocation");goto done;}
  }
  for(size_t i=0;i<candidate->doc.node_count;i++) {
   const LpLayoutNode *node=candidate->doc.all_nodes[i];
   const LpLayoutNode *old=reuse?lp_native_frame_find(prior,node->id):NULL;
   if(old&&old->laid_out) {
    /* Display transition */
    LpCssTransitionItem ditem;
    if(lpcss_transition_for_property(&node->style,LP_CSS_TRANSITION_DISPLAY,&ditem)&&
       transition_allows_bit(&ditem,LP_CSS_TRANSITION_DISPLAY)&&
       ditem.duration_ms+(double)ditem.delay_ms>0) {
     LpNativeVisual before=static_visual(old),after=static_visual(node);
     LpFrameTransition next={0};
     if(plan_node_transition(prior,old,node,&before,&after,LP_CSS_TRANSITION_DISPLAY,&ditem,request->sample_time_ms,&next)) {
      LpNativeVisual sample;float progress;
      if(transition_sample(&next,request->sample_time_ms,&sample,&progress)&&sample.display!=node->style.display) {
       LpDisplayOverride *ov=find_or_add_override(&list,&count,&cap,node->id);
       if(!ov){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"display override allocation");goto done;}
       ov->display=sample.display;
       ov->mask|=LP_OVR_DISPLAY;
      }
     }
    }
    /* Sizing transitions */
    if(!node->laid_out)continue;
    for(uint32_t bit=LP_CSS_TRANSITION_WIDTH;bit<=LP_CSS_TRANSITION_FLEX_BASIS;bit<<=1) {
     LpCssTransitionItem sitem;
     if(!lpcss_transition_for_property(&node->style,bit,&sitem)||sitem.duration_ms+(double)sitem.delay_ms<=0)continue;
     LpCssLength before=size_prop_from_style(&old->style,bit);
     LpCssLength after=size_prop_from_style(&node->style,bit);
     LpFrameSizeTransition next={0};
     if(!plan_node_size_transition(prior,old,node,before,after,bit,&sitem,request->sample_time_ms,&next))continue;
     LpCssLength sample_len;float progress=0.0f;
     if(size_transition_sample(&next,request->sample_time_ms,&sample_len,&progress)) {
      if(!isfinite(progress)){status=fail(error,LP_NATIVE_INVALID_METRICS,"nonfinite size transition sample");goto done;}
      if(!append_size_transition(&str,&str_count,&str_cap,&next)){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"size transition allocation");goto done;}
      LpDisplayOverride *ov=find_or_add_override(&list,&count,&cap,node->id);
      if(!ov){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"size override allocation");goto done;}
      apply_size_override_field(ov,bit,sample_len);
      *out_size_motion=true;
     }
    }
   } else if(use_starting&&node->laid_out&&node->query_node) {
    const LpComputedStyle *parent_start=NULL;
    if(node->style.tag_kind!=LP_TAG_KIND_HTML&&node->dom_parent) {
     parent_start=&node->dom_parent->style;
     for(size_t j=i;j-->0;) {
      if(candidate->doc.all_nodes[j]==node->dom_parent) {
       if(has_starting[j])parent_start=&starting_styles[j];
       break;
      }
     }
    }
    LpCssComputeStatus cst=lpcss_cascade_compute_starting_style_checked(&candidate->sheet->sheet,
     node->query_node,parent_start,request->viewport,&starting_styles[i],NULL);
    if(cst==LP_CSS_COMPUTE_RESOURCE_FAILURE){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"starting-style cascade allocation");goto done;}
    if(cst!=LP_CSS_COMPUTE_OK)continue;
    has_starting[i]=1;
    bool allow_kw=(node->style.interpolate_size==LP_INTERPOLATE_SIZE_ALLOW_KEYWORDS);
    for(uint32_t bit=LP_CSS_TRANSITION_WIDTH;bit<=LP_CSS_TRANSITION_FLEX_BASIS;bit<<=1) {
     LpCssTransitionItem sitem;
     if(!lpcss_transition_for_property(&node->style,bit,&sitem)||sitem.duration_ms+(double)sitem.delay_ms<=0)continue;
     bool allow_disc=(sitem.behavior==LP_TRANSITION_BEHAVIOR_ALLOW_DISCRETE);
     LpCssLength before=size_prop_from_style(&starting_styles[i],bit);
     LpCssLength after=size_prop_from_style(&node->style,bit);
     if(lp_len_equal(before,after))continue;
     if(!lp_len_can_interpolate(before,after,allow_kw)&&!allow_disc)continue;
     LpFrameSizeTransition next=(LpFrameSizeTransition){
      .node_id=node->id,.property=bit,.start_ms=request->sample_time_ms,
      .duration_ms=sitem.duration_ms,.delay_ms=sitem.delay_ms,.reversing_factor=1.0f,
      .timing=sitem.timing,.allow_keywords=allow_kw,.allow_discrete=allow_disc,
      .from=before,.to=after,.reversing_start=before
     };
     LpCssLength sample_len;float progress=0.0f;
     if(size_transition_sample(&next,request->sample_time_ms,&sample_len,&progress)) {
      if(!isfinite(progress)){status=fail(error,LP_NATIVE_INVALID_METRICS,"nonfinite starting-style size sample");goto done;}
      if(!append_size_transition(&str,&str_count,&str_cap,&next)){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"size transition allocation");goto done;}
      LpDisplayOverride *ov=find_or_add_override(&list,&count,&cap,node->id);
      if(!ov){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"size override allocation");goto done;}
      apply_size_override_field(ov,bit,sample_len);
      *out_size_motion=true;
     }
    }
   }
  }
 }
 *out_overrides=list;*out_count=count;list=NULL;
 *out_size_tr=str;*out_size_tr_count=str_count;str=NULL;
done:
 free(list);
 free(str);
 if(starting_styles) {
  for(size_t i=0;i<candidate->doc.node_count;i++)if(has_starting[i])lp_computed_style_free(&starting_styles[i]);
  free(starting_styles);
  free(has_starting);
 }
 return status;
}
static bool append_transition(LpFrameTransition **list,size_t *count,size_t *cap,const LpFrameTransition *item) {
 if(*count==*cap) {
  size_t ncap=*cap?(*cap)*2:16;
  if(ncap>SIZE_MAX/sizeof(**list))return false;
  LpFrameTransition *grown=realloc(*list,ncap*sizeof(**list));
  if(!grown)return false;
  *list=grown;*cap=ncap;
 }
 (*list)[(*count)++]=*item;
 return true;
}
static LpNativeStatus prepare_visuals(LpNativeFrame *candidate,const LpNativeFrame *prior,
 const LpNativeFrameRequest *request,LpNativeError *error) {
 bool live=request->motion_policy==LP_NATIVE_MOTION_LIVE;
 bool reuse=live&&prior&&prior->motion_policy==LP_NATIVE_MOTION_LIVE&&
  prior->engine==candidate->engine&&lp_epoch_eq(prior->epoch,candidate->epoch)&&candidate->mirror.generation>=prior->mirror.generation;
 bool use_starting=live&&candidate->sheet->sheet.has_starting_style_rules;
 for(size_t i=0;i<candidate->doc.node_count;i++) {
  LpLayoutNode *node=candidate->doc.all_nodes[i];node->visual=static_visual(node);
  if(!visual_finite(&node->visual))return fail(error,LP_NATIVE_INVALID_METRICS,"nonfinite used visual");
  if(node->anim_live) {
   const LpAnimSample *a=&node->anim;
   if(a->has_opacity){node->visual.opacity=a->opacity;node->visual.mask|=LP_CSS_TRANSITION_OPACITY;}
   if(a->has_bg){node->visual.background_color=a->bg;node->visual.mask|=LP_CSS_TRANSITION_BACKGROUND_COLOR;}
   if(a->has_transform){node->visual.tx=a->tx;node->visual.ty=a->ty;node->visual.sx=a->sx;node->visual.sy=a->sy;node->visual.deg=a->deg;node->visual.mask|=LP_CSS_TRANSITION_TRANSFORM;}
  }
  if(!visual_finite(&node->visual))return fail(error,LP_NATIVE_INVALID_METRICS,"nonfinite animation visual");
 }
 if(!live||(!reuse&&!use_starting))return LP_NATIVE_READY;
 LpComputedStyle *starting_styles=NULL;
 uint8_t *has_starting=NULL;
 if(use_starting&&candidate->doc.node_count>0) {
  starting_styles=calloc(candidate->doc.node_count,sizeof(*starting_styles));
  has_starting=calloc(candidate->doc.node_count,sizeof(*has_starting));
  if(!starting_styles||!has_starting){free(starting_styles);free(has_starting);return fail(error,LP_NATIVE_RESOURCE_FAILURE,"starting-style allocation");}
 }
 LpFrameTransition *transitions=NULL;size_t transition_count=0,transition_cap=0;
 LpNativeStatus status=LP_NATIVE_READY;
 for(size_t i=0;i<candidate->doc.node_count;i++) {
  LpLayoutNode *node=candidate->doc.all_nodes[i];if(!node->laid_out)continue;
  const LpLayoutNode *old=reuse?lp_native_frame_find(prior,node->id):NULL;
  if(old&&old->laid_out) {
   LpNativeVisual before=static_visual(old),after=static_visual(node);
   for(uint32_t bit=1;bit<=LP_CSS_TRANSITION_BORDER_LEFT_STYLE;bit<<=1) {
    LpCssTransitionItem item;
    if(!lpcss_transition_for_property(&node->style,bit,&item)||!transition_allows_bit(&item,bit)||item.duration_ms+(double)item.delay_ms<=0)continue;
    LpFrameTransition next={0};
    if(!plan_node_transition(prior,old,node,&before,&after,bit,&item,request->sample_time_ms,&next))continue;
    LpNativeVisual sample;float progress;
    if(transition_sample(&next,request->sample_time_ms,&sample,&progress)) {
     if(!isfinite(progress)||!visual_finite(&sample)){status=fail(error,LP_NATIVE_INVALID_METRICS,"nonfinite transition sample");goto done;}
     if(!append_transition(&transitions,&transition_count,&transition_cap,&next)){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"transition allocation");goto done;}
     component_copy(&node->visual,&sample,bit);candidate->animations_running=true;
    }
   }
  } else if(use_starting&&node->query_node) {
   const LpComputedStyle *parent_start=NULL;
   if(node->style.tag_kind!=LP_TAG_KIND_HTML&&node->dom_parent) {
    parent_start=&node->dom_parent->style;
    for(size_t j=i;j-->0;) {
     if(candidate->doc.all_nodes[j]==node->dom_parent) {
      if(has_starting[j])parent_start=&starting_styles[j];
      break;
     }
    }
   }
   LpCssComputeStatus cst=lpcss_cascade_compute_starting_style_checked(&candidate->sheet->sheet,
    node->query_node,parent_start,request->viewport,&starting_styles[i],NULL);
   if(cst==LP_CSS_COMPUTE_RESOURCE_FAILURE){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"starting-style cascade allocation");goto done;}
   if(cst!=LP_CSS_COMPUTE_OK)continue;
   has_starting[i]=1;
   LpNativeVisual before=static_visual_for_style(node,&starting_styles[i]),after=static_visual(node);
   if(!visual_finite(&before)){status=fail(error,LP_NATIVE_INVALID_METRICS,"nonfinite starting-style visual");goto done;}
   for(uint32_t bit=1;bit<=LP_CSS_TRANSITION_BORDER_LEFT_STYLE;bit<<=1) {
    if(bit==LP_CSS_TRANSITION_DISPLAY&&before.display==LP_DISP_NONE)continue;
    LpCssTransitionItem item;
    if(!lpcss_transition_for_property(&node->style,bit,&item)||!transition_allows_bit(&item,bit)||item.duration_ms+(double)item.delay_ms<=0)continue;
    if(component_equal(&before,&after,bit))continue;
    LpFrameTransition next=(LpFrameTransition){.node_id=node->id,.property=bit,.start_ms=request->sample_time_ms,
     .duration_ms=item.duration_ms,.delay_ms=item.delay_ms,.reversing_factor=1,.timing=item.timing,
     .from=before,.to=after,.reversing_start=before};
    LpNativeVisual sample;float progress;
    if(transition_sample(&next,request->sample_time_ms,&sample,&progress)) {
     if(!isfinite(progress)||!visual_finite(&sample)){status=fail(error,LP_NATIVE_INVALID_METRICS,"nonfinite starting-style sample");goto done;}
     if(!append_transition(&transitions,&transition_count,&transition_cap,&next)){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"transition allocation");goto done;}
     component_copy(&node->visual,&sample,bit);candidate->animations_running=true;
    }
   }
  }
 }
 candidate->transitions=transitions;
 candidate->transition_count=transition_count;
 transitions=NULL;
done:
 free(transitions);
 if(starting_styles) {
  for(size_t i=0;i<candidate->doc.node_count;i++)if(has_starting[i])lp_computed_style_free(&starting_styles[i]);
  free(starting_styles);
  free(has_starting);
 }
 return status;
}

static bool motion_transition_sample(const LpFrameMotionTransition *tr,double time,
 LpCssLength *out_dist,LpOffsetRotateKind *out_rk,float *out_rd,float *out_progress) {
 double elapsed=time-tr->start_ms;
 if(elapsed>=tr->duration_ms+tr->delay_ms)return false;
 float p=elapsed<=tr->delay_ms?0.0f:
  (tr->duration_ms<=0?1.0f:lp_timing_eval(&tr->timing,(float)((elapsed-tr->delay_ms)/tr->duration_ms)));
 if(out_progress)*out_progress=p;
 if(tr->property==LP_CSS_TRANSITION_OFFSET_DISTANCE) {
  if(out_dist)*out_dist=lp_len_interpolate(tr->from_dist,tr->to_dist,p,false);
 } else if(tr->property==LP_CSS_TRANSITION_OFFSET_ROTATE) {
  if(tr->from_rot_kind==tr->to_rot_kind) {
   if(out_rk)*out_rk=tr->from_rot_kind;
   if(out_rd)*out_rd=lp_lerpf(tr->from_rot_deg,tr->to_rot_deg,p);
  } else {
   if(out_rk)*out_rk=(p<0.5f)?tr->from_rot_kind:tr->to_rot_kind;
   if(out_rd)*out_rd=(p<0.5f)?tr->from_rot_deg:tr->to_rot_deg;
  }
 }
 return true;
}
static const LpFrameMotionTransition *prior_motion_transition(const LpNativeFrame *prior,int64_t id,uint32_t bit) {
 if(!prior)return NULL;
 for(size_t i=0;i<prior->motion_transition_count;i++)
  if(prior->motion_transitions[i].node_id==id&&prior->motion_transitions[i].property==bit)
   return &prior->motion_transitions[i];
 return NULL;
}
static bool append_motion_transition(LpFrameMotionTransition **list,size_t *count,size_t *cap,const LpFrameMotionTransition *item) {
 if(*count==*cap) {
  size_t ncap=*cap?(*cap)*2:16;
  if(ncap>SIZE_MAX/sizeof(**list))return false;
  LpFrameMotionTransition *grown=realloc(*list,ncap*sizeof(**list));
  if(!grown)return false;
  *list=grown;*cap=ncap;
 }
 (*list)[(*count)++]=*item;
 return true;
}
static bool motion_rot_eq(LpOffsetRotateKind ak,float ad,LpOffsetRotateKind bk,float bd) {
 return ak==bk && fabsf(ad-bd)<1e-4f;
}
static bool plan_motion_transition(const LpNativeFrame *prior,const LpLayoutNode *node,
 const LpMotionPathProps *before_mp,const LpMotionPathProps *after_mp,uint32_t bit,
 const LpCssTransitionItem *item,double sample_time_ms,LpFrameMotionTransition *out_next) {
 const LpFrameMotionTransition *previous=prior_motion_transition(prior,node->id,bit);
 LpCssLength bdist=before_mp?before_mp->distance:lp_len_px(0.0f);
 LpCssLength adist=after_mp?after_mp->distance:lp_len_px(0.0f);
 LpOffsetRotateKind brk=before_mp?before_mp->rotate_kind:LP_OFFSET_ROT_AUTO;
 float brd=before_mp?before_mp->rotate_deg:0.0f;
 LpOffsetRotateKind ark=after_mp?after_mp->rotate_kind:LP_OFFSET_ROT_AUTO;
 float ard=after_mp?after_mp->rotate_deg:0.0f;

 if(previous) {
  bool target_same=(bit==LP_CSS_TRANSITION_OFFSET_DISTANCE)
   ? lp_len_equal(previous->to_dist,adist)
   : motion_rot_eq(previous->to_rot_kind,previous->to_rot_deg,ark,ard);
  if(target_same) {
   *out_next=*previous;
   return true;
  }
  LpCssLength cur_dist=bdist;
  LpOffsetRotateKind cur_rk=brk;
  float cur_rd=brd;
  float prev_p=0.0f;
  if(motion_transition_sample(previous,sample_time_ms,&cur_dist,&cur_rk,&cur_rd,&prev_p)) {
   bool reversing=(bit==LP_CSS_TRANSITION_OFFSET_DISTANCE)
    ? lp_len_equal(previous->rev_dist,adist)
    : motion_rot_eq(previous->rev_rot_kind,previous->rev_rot_deg,ark,ard);
   float rf=reversing?fminf(1.0f,fmaxf(0.0f,fabsf(prev_p)*previous->reversing_factor)):1.0f;
   *out_next=(LpFrameMotionTransition){
    .node_id=node->id,.property=bit,.start_ms=sample_time_ms,
    .duration_ms=item->duration_ms*(double)rf,
    .delay_ms=item->delay_ms<0?item->delay_ms*(double)rf:item->delay_ms,
    .reversing_factor=rf,.timing=item->timing,
    .from_dist=cur_dist,.to_dist=adist,.rev_dist=previous->to_dist,
    .from_rot_kind=cur_rk,.to_rot_kind=ark,.rev_rot_kind=previous->to_rot_kind,
    .from_rot_deg=cur_rd,.to_rot_deg=ard,.rev_rot_deg=previous->to_rot_deg
   };
   return true;
  }
 }
 bool eq=(bit==LP_CSS_TRANSITION_OFFSET_DISTANCE)
  ? lp_len_equal(bdist,adist)
  : motion_rot_eq(brk,brd,ark,ard);
 if(eq)return false;
 *out_next=(LpFrameMotionTransition){
  .node_id=node->id,.property=bit,.start_ms=sample_time_ms,
  .duration_ms=item->duration_ms,.delay_ms=item->delay_ms,
  .reversing_factor=1.0f,.timing=item->timing,
  .from_dist=bdist,.to_dist=adist,.rev_dist=bdist,
  .from_rot_kind=brk,.to_rot_kind=ark,.rev_rot_kind=brk,
  .from_rot_deg=brd,.to_rot_deg=ard,.rev_rot_deg=brd
 };
 return true;
}
static LpNativeStatus prepare_motion_paths(LpNativeFrame *candidate,const LpNativeFrame *prior,
 const LpNativeFrameRequest *request,LpNativeError *error) {
 bool live=request->motion_policy==LP_NATIVE_MOTION_LIVE;
 bool reuse=live&&prior&&prior->motion_policy==LP_NATIVE_MOTION_LIVE&&
  prior->engine==candidate->engine&&lp_epoch_eq(prior->epoch,candidate->epoch)&&
  candidate->mirror.generation>=prior->mirror.generation;
 bool use_starting=live&&candidate->sheet->sheet.has_starting_style_rules;

 LpComputedStyle *starting_styles=NULL;
 uint8_t *has_starting=NULL;
 if(use_starting&&candidate->doc.node_count>0) {
  starting_styles=calloc(candidate->doc.node_count,sizeof(*starting_styles));
  has_starting=calloc(candidate->doc.node_count,sizeof(*has_starting));
  if(!starting_styles||!has_starting){free(starting_styles);free(has_starting);return fail(error,LP_NATIVE_RESOURCE_FAILURE,"motion starting-style allocation");}
 }
 LpFrameMotionTransition *mtr=NULL;size_t mtr_count=0,mtr_cap=0;
 LpNativeStatus status=LP_NATIVE_READY;

 for(size_t i=0;i<candidate->doc.node_count;i++) {
  LpLayoutNode *node=candidate->doc.all_nodes[i];
  if(!node->laid_out||!node->style.motion_path||node->style.motion_path->path_kind==LP_OFFSET_PATH_NONE)continue;
  LpMotionPathProps *mp=node->style.motion_path;
  LpCssLength eff_dist=mp->distance;
  LpOffsetRotateKind eff_rk=mp->rotate_kind;
  float eff_rd=mp->rotate_deg;
  bool changed=false;

  /* 1. CSS @keyframes (live wall-clock or scroll-driven) take priority over transitions. */
  if(node->anim.has_offset_distance) { eff_dist=node->anim.offset_distance; changed=true; }
  if(node->anim.has_offset_rotate) { eff_rk=node->anim.offset_rotate_kind; eff_rd=node->anim.offset_rotate_deg; changed=true; }

  /* 2. CSS Transitions (LIVE mode) for offset-distance & offset-rotate (not overridden by active animation). */
  if(live) {
   const LpLayoutNode *old=reuse?lp_native_frame_find(prior,node->id):NULL;
   if(old&&old->laid_out) {
    uint32_t bits[2]={LP_CSS_TRANSITION_OFFSET_DISTANCE,LP_CSS_TRANSITION_OFFSET_ROTATE};
    for(int bi=0;bi<2;bi++) {
     uint32_t bit=bits[bi];
     if((bit==LP_CSS_TRANSITION_OFFSET_DISTANCE&&node->anim.has_offset_distance)||
        (bit==LP_CSS_TRANSITION_OFFSET_ROTATE&&node->anim.has_offset_rotate))continue;
     LpCssTransitionItem item;
     if(!lpcss_transition_for_property(&node->style,bit,&item)||item.duration_ms+(double)item.delay_ms<=0)continue;
     LpFrameMotionTransition next={0};
     if(!plan_motion_transition(prior,node,old->style.motion_path,mp,bit,&item,request->sample_time_ms,&next))continue;
     LpCssLength sdist=eff_dist;LpOffsetRotateKind srk=eff_rk;float srd=eff_rd;float prog=0.0f;
     if(motion_transition_sample(&next,request->sample_time_ms,&sdist,&srk,&srd,&prog)) {
      if(!isfinite(prog)){status=fail(error,LP_NATIVE_INVALID_METRICS,"nonfinite motion transition progress");goto done;}
      if(!append_motion_transition(&mtr,&mtr_count,&mtr_cap,&next)){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"motion transition allocation");goto done;}
      if(bit==LP_CSS_TRANSITION_OFFSET_DISTANCE)eff_dist=sdist;
      else{eff_rk=srk;eff_rd=srd;}
      changed=true;
      candidate->animations_running=true;
     }
    }
   } else if(use_starting&&node->query_node) {
    const LpComputedStyle *parent_start=NULL;
    if(node->style.tag_kind!=LP_TAG_KIND_HTML&&node->dom_parent) {
     parent_start=&node->dom_parent->style;
     for(size_t j=i;j-->0;) {
      if(candidate->doc.all_nodes[j]==node->dom_parent) {
       if(has_starting[j])parent_start=&starting_styles[j];
       break;
      }
     }
    }
    LpCssComputeStatus cst=lpcss_cascade_compute_starting_style_checked(&candidate->sheet->sheet,
     node->query_node,parent_start,request->viewport,&starting_styles[i],NULL);
    if(cst==LP_CSS_COMPUTE_RESOURCE_FAILURE){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"motion starting-style cascade allocation");goto done;}
    if(cst==LP_CSS_COMPUTE_OK) {
     has_starting[i]=1;
     const LpMotionPathProps *smp=starting_styles[i].motion_path;
     uint32_t bits[2]={LP_CSS_TRANSITION_OFFSET_DISTANCE,LP_CSS_TRANSITION_OFFSET_ROTATE};
     for(int bi=0;bi<2;bi++) {
      uint32_t bit=bits[bi];
      if((bit==LP_CSS_TRANSITION_OFFSET_DISTANCE&&node->anim.has_offset_distance)||
         (bit==LP_CSS_TRANSITION_OFFSET_ROTATE&&node->anim.has_offset_rotate))continue;
      LpCssTransitionItem item;
      if(!lpcss_transition_for_property(&node->style,bit,&item)||item.duration_ms+(double)item.delay_ms<=0)continue;
      LpFrameMotionTransition next={0};
      if(!plan_motion_transition(NULL,node,smp,mp,bit,&item,request->sample_time_ms,&next))continue;
      LpCssLength sdist=eff_dist;LpOffsetRotateKind srk=eff_rk;float srd=eff_rd;float prog=0.0f;
      if(motion_transition_sample(&next,request->sample_time_ms,&sdist,&srk,&srd,&prog)) {
       if(!isfinite(prog)){status=fail(error,LP_NATIVE_INVALID_METRICS,"nonfinite motion starting-style progress");goto done;}
       if(!append_motion_transition(&mtr,&mtr_count,&mtr_cap,&next)){status=fail(error,LP_NATIVE_RESOURCE_FAILURE,"motion transition allocation");goto done;}
       if(bit==LP_CSS_TRANSITION_OFFSET_DISTANCE)eff_dist=sdist;
       else{eff_rk=srk;eff_rd=srd;}
       changed=true;
       candidate->animations_running=true;
      }
     }
    }
   }
  }

  if(changed) {
   LpCssLength saved_dist=mp->distance;
   LpOffsetRotateKind saved_rk=mp->rotate_kind;
   float saved_rd=mp->rotate_deg;
   mp->distance=eff_dist;
   mp->rotate_kind=eff_rk;
   mp->rotate_deg=eff_rd;
   lp_layout_bake_motion_path_node(node,request->viewport.width_px,request->viewport.height_px);
   mp->distance=saved_dist;
   mp->rotate_kind=saved_rk;
   mp->rotate_deg=saved_rd;
  }
 }

 candidate->motion_transitions=mtr;
 candidate->motion_transition_count=mtr_count;
 mtr=NULL;
done:
 free(mtr);
 if(starting_styles) {
  for(size_t i=0;i<candidate->doc.node_count;i++)if(has_starting[i])lp_computed_style_free(&starting_styles[i]);
  free(starting_styles);
  free(has_starting);
 }
 return status;
}

/* Typed FLIP metadata comes from the already checked canonical semantic DTO.
 * No host parser, truncated identity, per-host registry or animation engine. */
static const LpElementValue *flip_props(const LpNativeFrame *frame,const LpLayoutNode *node) {
 const LpMirrorNode *semantic=node->id>=0?lp_mirror_get(&frame->mirror,node->mirror_id):NULL;
 const LpElementValue *value=semantic?lp_element_value_at(semantic->element,5):NULL;
 return value&&value->kind!=LP_ELEMENT_NONE?value:NULL;
}
static size_t flip_hash(LpElementString key) {
 size_t hash=(size_t)2166136261u;
 for(size_t i=0;i<key.length;i++)hash=(hash^key.data[i])*(size_t)16777619u;
 return hash;
}
static const LpFrameFlip *find_flip(const LpNativeFrame *frame,LpElementString key) {
 if(!frame||!frame->flip_bucket_cap)return NULL;
 size_t at=flip_hash(key)&(frame->flip_bucket_cap-1);
 while(frame->flip_buckets[at]) {
  const LpFrameFlip *entry=&frame->flips[frame->flip_buckets[at]-1];
  if(lp_element_string_equals(entry->identity,key))return entry;
  at=(at+1)&(frame->flip_bucket_cap-1);
 }
 return NULL;
}
static bool sample_flip(const LpFrameFlip *flip,double now,float *dx,float *dy) {
 double elapsed=now-flip->start_ms;
 if(flip->duration_ms<=0||elapsed>=flip->duration_ms){*dx=0;*dy=0;return false;}
 float t=lp_timing_eval(&flip->timing,(float)fmax(0,elapsed/flip->duration_ms));
 *dx=flip->dx*(1-t);*dy=flip->dy*(1-t);
 return flip->dx!=0||flip->dy!=0;
}
static bool flip_duration(const LpElementValue *value,double *out) {
 /* Exact integer conversion within the frame clock's representable range.
  * Larger authored values explicitly refuse, rather than truncate/saturate. */
 if(!value||value->kind!=LP_ELEMENT_INTEGER||value->as.span.negative||value->as.span.len>7)return false;
 uint64_t ms=0;for(size_t i=value->as.span.len;i>0;i--)ms=(ms<<8)|value->as.span.ptr[i-1];
 if(ms>UINT64_C(9007199254740991))return false;
 *out=(double)ms;return true;
}
static LpTimingFn flip_timing(uint32_t tag) {
 switch(tag) {
 case 0:return lp_timing_linear();
 case 1:return lp_timing_ease();
 case 2:return (LpTimingFn){.kind=LP_TF_CUBIC,.x1=.42f,.y1=0,.x2=1,.y2=1};
 case 3:return (LpTimingFn){.kind=LP_TF_CUBIC,.x1=0,.y1=0,.x2=.58f,.y2=1};
 default:return (LpTimingFn){.kind=LP_TF_CUBIC,.x1=.42f,.y1=0,.x2=.58f,.y2=1};
 }
}
static LpNativeStatus prepare_flips(LpNativeFrame *candidate,const LpNativeFrame *prior,
 const LpNativeFrameRequest *request,LpNativeError *error) {
 if(request->motion_policy==LP_NATIVE_MOTION_AT_REST)return LP_NATIVE_READY;
 size_t count=0;
 for(size_t i=0;i<candidate->doc.node_count;i++)
  if(candidate->doc.all_nodes[i]->laid_out&&flip_props(candidate,candidate->doc.all_nodes[i]))count++;
 if(!count)return LP_NATIVE_READY;
 if(count>SIZE_MAX/sizeof(*candidate->flips)||count>SIZE_MAX/2)return fail(error,LP_NATIVE_RESOURCE_FAILURE,"FLIP capacity overflow");
 size_t cap=2;while(cap<count*2){if(cap>SIZE_MAX/2)return fail(error,LP_NATIVE_RESOURCE_FAILURE,"FLIP index overflow");cap*=2;}
 if(cap>SIZE_MAX/sizeof(size_t))return fail(error,LP_NATIVE_RESOURCE_FAILURE,"FLIP index allocation overflow");
 candidate->flips=calloc(count,sizeof(*candidate->flips));candidate->flip_buckets=calloc(cap,sizeof(size_t));
 if(!candidate->flips||!candidate->flip_buckets)return fail(error,LP_NATIVE_RESOURCE_FAILURE,"FLIP allocation");
 candidate->flip_bucket_cap=cap;
 bool reuse=prior&&prior->motion_policy==LP_NATIVE_MOTION_LIVE&&prior->engine==candidate->engine&&
  lp_epoch_eq(prior->epoch,candidate->epoch)&&candidate->mirror.generation>=prior->mirror.generation;
 for(size_t i=0;i<candidate->doc.node_count;i++) {
  LpLayoutNode *node=candidate->doc.all_nodes[i];const LpElementValue *props=flip_props(candidate,node);
  if(!node->laid_out||!props)continue;
  LpFrameFlip next={.node_id=node->id,.start_ms=request->sample_time_ms};uint32_t easing;
  if(!lp_element_value_string(lp_element_value_at(props,0),&next.identity)||
     !flip_duration(lp_element_value_at(props,1),&next.duration_ms)||
     !lp_element_value_tag(lp_element_value_at(props,2),&easing)||easing>4) {
   fail(error,LP_NATIVE_INVALID_INPUT,"FLIP duration/metadata outside frame representation");if(error)error->node_id=node->id;return LP_NATIVE_INVALID_INPUT;
  }
  next.timing=flip_timing(easing);lp_styled_doc_viewport_origin(node,&next.origin_x,&next.origin_y);
  if(find_flip(candidate,next.identity)){fail(error,LP_NATIVE_INVALID_INPUT,"duplicate FLIP identity");if(error)error->node_id=node->id;return LP_NATIVE_INVALID_INPUT;}
  const LpFrameFlip *old=reuse?find_flip(prior,next.identity):NULL;
  if(old) {
   float dx,dy;bool active=sample_flip(old,request->sample_time_ms,&dx,&dy);
   if(candidate->mirror.generation!=prior->mirror.generation&&(next.origin_x!=old->origin_x||next.origin_y!=old->origin_y)) {
    next.dx=old->origin_x+dx-next.origin_x;next.dy=old->origin_y+dy-next.origin_y;
   } else if(active) {
    next.start_ms=old->start_ms;next.duration_ms=old->duration_ms;next.timing=old->timing;next.dx=old->dx;next.dy=old->dy;
   }
  }
  size_t index=candidate->flip_count++;candidate->flips[index]=next;
  size_t bucket=flip_hash(next.identity)&(cap-1);while(candidate->flip_buckets[bucket])bucket=(bucket+1)&(cap-1);
  candidate->flip_buckets[bucket]=index+1;
  float dx,dy;if(sample_flip(&next,request->sample_time_ms,&dx,&dy)) {
   node->visual.tx+=dx;node->visual.ty+=dy;node->visual.mask|=LP_CSS_TRANSITION_TRANSFORM;candidate->animations_running=true;
   if(!visual_finite(&node->visual))return fail(error,LP_NATIVE_INVALID_METRICS,"nonfinite FLIP sample");
  }
 }
 return LP_NATIVE_READY;
}
static LpNativeStatus finish_build(LpNativeEngine *engine,LpNativeStatus status) {
 atomic_store_explicit(&engine->building,false,memory_order_release);
 lp_native_engine_release(engine);
 return status;
}
static LpNativeStatus prepare_paint_facts_range(LpNativeFrame *candidate,size_t start_idx,LpNativeError *error) {
 for(size_t k=start_idx;k<candidate->doc.node_count;k++) {
  LpLayoutNode *n=candidate->doc.all_nodes[k];
  LpNativePaintFacts f={0};
  f.overflow_x=lp_layout_used_overflow_x(n);f.overflow_y=lp_layout_used_overflow_y(n);
  f.clip_x=f.overflow_x!=LP_OVERFLOW_VISIBLE;f.clip_y=f.overflow_y!=LP_OVERFLOW_VISIBLE;
  f.user_scroll_x=f.overflow_x==LP_OVERFLOW_AUTO||f.overflow_x==LP_OVERFLOW_SCROLL;
  f.user_scroll_y=f.overflow_y==LP_OVERFLOW_AUTO||f.overflow_y==LP_OVERFLOW_SCROLL;
  LpNativeStatus status=lp_measurer_typography(candidate->measurer,&n->style,&f.typography,error);
  if(status!=LP_NATIVE_READY)return fail(error,status,"paint typography unavailable");
  if(n->placeholder_style) {
   status=lp_measurer_typography(candidate->measurer,n->placeholder_style,&f.placeholder_typography,error);
   if(status!=LP_NATIVE_READY)return fail(error,status,"placeholder typography unavailable");
   f.has_placeholder_typography=true;
  }
  float w=n->width,h=n->height;
  f.box_height=(n->kind==LP_LN_INPUT&&n->error_height>0)?fmaxf(0,h-n->error_height):h;
  float trx=0.0f,try_=0.0f,trw=w,trh=h;
  lp_layout_transform_ref_box(n,&trx,&try_,&trw,&trh);
  float tox=lp_len_resolve(n->style.transform_origin_x,trw);
  float toy=lp_len_resolve(n->style.transform_origin_y,trh);
  f.transform_origin_x=trx+(isnan(tox)?trw*0.5f:tox);
  f.transform_origin_y=try_+(isnan(toy)?trh*0.5f:toy);
  f.transform_origin_z=isfinite(n->style.transform_origin_z)?n->style.transform_origin_z:0.0f;
  f.perspective_origin_x=lp_len_resolve(n->style.perspective_origin_x,w);
  f.perspective_origin_y=lp_len_resolve(n->style.perspective_origin_y,h);
  if(isnan(f.perspective_origin_x))f.perspective_origin_x=w*0.5f;
  if(isnan(f.perspective_origin_y))f.perspective_origin_y=h*0.5f;
  lp_styled_doc_sticky_offset(n,&f.sticky_dx,&f.sticky_dy);
  float min_dim=fminf(w,f.box_height);
  for(int i=0;i<4;i++) {
   LpCssLength l=n->style.radii[i];
   float v=(l.kind==LP_LEN_VALUE||l.kind==LP_LEN_CLAMP)?lp_len_resolve_or(l,min_dim,0):0;
   if(!isfinite(v))return fail(error,LP_NATIVE_INVALID_METRICS,"invalid radius");
   f.radii[i]=fmaxf(0,v);
  }
  float scale=1;
  const int a[4]={0,3,0,1},b[4]={1,2,3,2};
  for(int i=0;i<4;i++) {float sum=f.radii[a[i]]+f.radii[b[i]],limit=i<2?w:f.box_height;
   if(sum>limit&&sum>0)scale=fminf(scale,limit/sum);
  }
  for(int i=0;i<4;i++)f.radii[i]*=scale;
  f.text_wrap_width=n->text_wrap_width;
  f.effective_line_clamp=n->effective_line_clamp>0?n->effective_line_clamp:n->style.line_clamp;
  if(!isfinite(w)||w<0||!isfinite(h)||h<0||!isfinite(f.transform_origin_x)||!isfinite(f.transform_origin_y)||
     !isfinite(f.transform_origin_z)||!isfinite(f.perspective_origin_x)||!isfinite(f.perspective_origin_y)||
     !isfinite(f.sticky_dx)||!isfinite(f.sticky_dy)||!isfinite(f.box_height)||
     !isfinite(f.text_wrap_width)||f.text_wrap_width<0||f.effective_line_clamp<0)
   return fail(error,LP_NATIVE_INVALID_METRICS,"invalid paint geometry");
  n->paint_facts=f;
 }
 return LP_NATIVE_READY;
}

static LpNativeStatus prepare_paint_facts(LpNativeFrame *candidate,LpNativeError *error) {
 return prepare_paint_facts_range(candidate,0,error);
}

/* ============================================================================
 * Same-Document View Transitions (CSS View Transitions Level 1 & Level 2)
 * ============================================================================ */

typedef struct {
 char *name;
 char *classes[LP_VT_MAX_CLASSES];
 uint8_t class_count;
 int64_t old_node_id;
 float old_x,old_y,old_w,old_h;
 LpLayoutNode *old_snapshot; /* owned inside old_doc */
} LpVtOldParticipant;

struct LpActiveViewTransition {
 atomic_uint refs;
 double start_ms;
 double max_end_ms;
 bool max_end_computed;
 char *types[LP_VT_MAX_TYPES];
 const char *type_ptrs[LP_VT_MAX_TYPES];
 uint8_t type_count;
 LpStyledDocument old_doc;
 LpVtOldParticipant *old_parts;
 size_t old_count;
};

static bool lp_vt_retain(LpActiveViewTransition *vt) {
 return vt && retain_refs(&vt->refs);
}

static void lp_vt_release(LpActiveViewTransition *vt) {
 if (!vt) return;
 if (atomic_fetch_sub(&vt->refs, 1) == 1) {
  for (uint8_t i = 0; i < vt->type_count && i < LP_VT_MAX_TYPES; i++) free(vt->types[i]);
  for (size_t i = 0; i < vt->old_count; i++) {
   free(vt->old_parts[i].name);
   for (uint8_t c = 0; c < vt->old_parts[i].class_count && c < LP_VT_MAX_CLASSES; c++) {
    free(vt->old_parts[i].classes[c]);
   }
  }
  free(vt->old_parts);
  lp_styled_doc_free(&vt->old_doc);
  free(vt);
 }
}

static char *vt_strdup(const char *s) {
 if (!s) return NULL;
 size_t len = strlen(s) + 1;
 char *p = (char *)malloc(len);
 if (p) memcpy(p, s, len);
 return p;
}

static bool vt_node_resolve_name(const LpLayoutNode *n, char *buf, size_t cap) {
 if (!n || !n->laid_out || lp_layout_used_display(n) == LP_DISP_NONE) return false;
 if (n->id < -3) return false;
 if (n->style.vt_props && n->style.vt_props->name_kind == LP_VT_NAME_MATCH_ELEMENT) {
  snprintf(buf, cap, "-lp-vt-match-%lld", (long long)n->id);
  return true;
 }
 const char *nm = lpcss_computed_view_transition_name(&n->style);
 if (!nm || !nm[0]) return false;
 snprintf(buf, cap, "%s", nm);
 return true;
}

static void vt_node_viewport_rect(const LpLayoutNode *n, LpViewport vp,
                                  float *ox, float *oy, float *ow, float *oh) {
 if (n->id == -2 && n->style.tag_kind == LP_TAG_KIND_HTML) {
  *ox = 0.0f; *oy = 0.0f; *ow = vp.width_px; *oh = vp.height_px;
  return;
 }
 float vx = 0.0f, vy = 0.0f;
 lp_styled_doc_viewport_origin(n, &vx, &vy);
 *ox = vx;
 *oy = vy;
 *ow = fmaxf(0.0f, n->width);
 *oh = fmaxf(0.0f, n->height);
}

static bool vt_doc_has_duplicate_names(const LpStyledDocument *doc) {
 if (!doc || doc->node_count == 0) return false;
 char **names = (char **)calloc(doc->node_count, sizeof(char *));
 if (!names) return false;
 size_t count = 0;
 bool dup = false;
 char nbuf[128];
 for (size_t i = 0; i < doc->node_count && !dup; i++) {
  const LpLayoutNode *n = doc->all_nodes[i];
  if (!vt_node_resolve_name(n, nbuf, sizeof(nbuf))) continue;
  for (size_t j = 0; j < count; j++) {
   if (strcmp(names[j], nbuf) == 0) { dup = true; break; }
  }
  if (!dup) {
   names[count] = vt_strdup(nbuf);
   if (names[count]) count++;
  }
 }
 for (size_t j = 0; j < count; j++) free(names[j]);
 free(names);
 return dup;
}

static bool vt_compound_has_active_pseudo(const LpCssCompound *c) {
 if (!c) return false;
 for (uint8_t i = 0; i < c->pred_count; i++) {
  const LpCssFuncPred *p = &c->preds[i];
  if (p->kind == LP_PRED_ACTIVE_VIEW_TRANSITION || p->kind == LP_PRED_ACTIVE_VIEW_TRANSITION_TYPE) return true;
  for (uint8_t b = 0; b < p->branch_count; b++) {
   for (uint8_t ci = 0; ci < p->branches[b].chain_len; ci++) {
    if (vt_compound_has_active_pseudo(&p->branches[b].chain[ci])) return true;
   }
  }
 }
 return false;
}

static bool vt_sheet_has_active_pseudo(const LpCssStylesheet *sheet) {
 if (!sheet) return false;
 for (uint32_t ri = 0; ri < sheet->rule_count; ri++) {
  const LpCssRule *rule = &sheet->rules[ri];
  for (uint8_t ci = 0; ci < rule->chain_len; ci++) {
   if (vt_compound_has_active_pseudo(&rule->chain[ci])) return true;
  }
 }
 return false;
}

static void vt_apply_root_canvas_bg_doc(const LpStyledDocument *src_doc, LpLayoutNode *snap, LpViewport vp) {
 if (!src_doc || !snap) return;
 snap->width = vp.width_px;
 snap->height = vp.height_px;
 const LpLayoutNode *html = lp_styled_doc_find_by_id(src_doc, -2);
 const LpLayoutNode *body = lp_styled_doc_find_by_id(src_doc, -3);
 const LpLayoutNode *source = html;
 if (html && !(html->visual.background_color >> 24) && !html->style.has_gradient && body &&
     ((body->visual.background_color >> 24) || body->style.has_gradient)) {
  source = body;
 }
 if (source) {
  if ((source->visual.background_color >> 24) != 0u) {
   snap->style.background_color = source->visual.background_color;
   snap->visual.background_color = source->visual.background_color;
   snap->visual.mask |= LP_CSS_TRANSITION_BACKGROUND_COLOR;
  } else if (!source->style.has_gradient) {
   snap->style.background_color = 0xFFFFFFFFu;
   snap->visual.background_color = 0xFFFFFFFFu;
   snap->visual.mask |= LP_CSS_TRANSITION_BACKGROUND_COLOR;
  }
  if (source != html && source->style.has_gradient && !snap->style.has_gradient) {
   LpComputedStyle tmp;
   memset(&tmp, 0, sizeof(tmp));
   if (lp_computed_style_clone(&source->style, &tmp)) {
    snap->style.bg = tmp.bg;
    snap->style.precise_gradient = tmp.precise_gradient;
    snap->style.has_gradient = tmp.has_gradient;
    tmp.precise_gradient = NULL;
    tmp.has_gradient = false;
   }
   lp_computed_style_free(&tmp);
  }
 } else if ((snap->visual.background_color >> 24) == 0u && !snap->style.has_gradient) {
  snap->style.background_color = 0xFFFFFFFFu;
  snap->visual.background_color = 0xFFFFFFFFu;
  snap->visual.mask |= LP_CSS_TRANSITION_BACKGROUND_COLOR;
 }
}

static void vt_apply_root_canvas_bg(const LpNativeFrame *src_frame, LpLayoutNode *snap, LpViewport vp) {
 if (!src_frame) return;
 vt_apply_root_canvas_bg_doc(&src_frame->doc, snap, vp);
}

static bool vt_attach_root_fixed_children(LpStyledDocument *dst_doc, const LpStyledDocument *src_doc,
                                          LpLayoutNode *root_snap, int64_t *next_id) {
 if (!dst_doc || !src_doc || !root_snap) return true;
 for (size_t i = 0; i < src_doc->fixed_count; i++) {
  const LpLayoutNode *fn = src_doc->fixed_layer[i];
  if (!fn || !fn->laid_out || lp_layout_used_display(fn) == LP_DISP_NONE) continue;
  if (fn->id < -3) continue;
  char nbuf[128];
  if (vt_node_resolve_name(fn, nbuf, sizeof(nbuf))) continue; /* has its own VT group */
  LpLayoutNode *fc = lp_styled_doc_clone_snapshot_subtree(dst_doc, fn, next_id, true);
  if (!fc) return false;
  fc->x = fn->x;
  fc->y = fn->y;
  fc->abs_x = fn->x;
  fc->abs_y = fn->y;
  if (!lp_styled_doc_add_host_child(dst_doc, root_snap, fc)) return false;
 }
 return true;
}

static LpNativeStatus lp_vt_capture_old(const LpNativeFrame *prior, const LpNativeFrameRequest *r,
                                        LpActiveViewTransition **out_vt, bool *out_duplicate,
                                        LpNativeError *error) {
 *out_vt = NULL;
 *out_duplicate = false;
 if (!prior || !r) return LP_NATIVE_READY;
 const LpViewTransitionRequest *req = r->view_transition;
 LpViewport vp = r->viewport;

 LpActiveViewTransition *vt = (LpActiveViewTransition *)calloc(1, sizeof(*vt));
 if (!vt) return fail(error, LP_NATIVE_RESOURCE_FAILURE, "view transition allocation");
 atomic_init(&vt->refs, 1);
 vt->start_ms = r->sample_time_ms;
 lp_styled_doc_init(&vt->old_doc);

 if (req && req->types && req->type_count > 0) {
  for (uint8_t i = 0; i < req->type_count && vt->type_count < LP_VT_MAX_TYPES; i++) {
   const char *t = req->types[i];
   if (!t || !t[0]) continue;
   bool seen = false;
   for (uint8_t j = 0; j < vt->type_count; j++) {
    if (strcmp(vt->types[j], t) == 0) { seen = true; break; }
   }
   if (seen) continue;
   char *cp = vt_strdup(t);
   if (!cp) { lp_vt_release(vt); return fail(error, LP_NATIVE_RESOURCE_FAILURE, "view transition type allocation"); }
   vt->types[vt->type_count] = cp;
   vt->type_ptrs[vt->type_count] = cp;
   vt->type_count++;
  }
 }

 /* W3C View Transitions L2 §4.3: :active-view-transition(-type) activates BEFORE OLD capture.
  * When the stylesheet contains :active-view-transition* selectors, rebuild a temporary OLD
  * document with those pseudo-classes active so OLD snapshots and conditional names match spec. */
 LpStyledDocument recaptured_old;
 bool has_recaptured = false;
 const LpStyledDocument *src_doc = &prior->doc;
 if (prior->sheet && vt_sheet_has_active_pseudo(&prior->sheet->sheet)) {
  lp_styled_doc_init(&recaptured_old);
  LpViewTransitionBuildState old_vt_bs = {0};
  old_vt_bs.active = true;
  old_vt_bs.types = vt->type_count ? vt->type_ptrs : NULL;
  old_vt_bs.type_count = vt->type_count;
  LpNativeStatus st = lp_styled_doc_build_checked_ex(&recaptured_old, &prior->mirror, &prior->sheet->sheet,
   prior->measurer, vp, r->interaction, r->scrolls, r->scroll_count,
   NULL, 0, &old_vt_bs, NULL, r->reject_unresolved_css, NULL, error);
  if (st != LP_NATIVE_READY) {
   lp_styled_doc_free(&recaptured_old);
   lp_vt_release(vt);
   return st;
  }
  for (size_t i = 0; i < recaptured_old.node_count; i++) {
   if (recaptured_old.all_nodes[i]) recaptured_old.all_nodes[i]->visual = static_visual(recaptured_old.all_nodes[i]);
  }
  has_recaptured = true;
  src_doc = &recaptured_old;
 }

 if (vt_doc_has_duplicate_names(src_doc)) {
  if (has_recaptured) lp_styled_doc_free(&recaptured_old);
  lp_vt_release(vt);
  *out_duplicate = true;
  return LP_NATIVE_READY;
 }

 size_t cap = 0;
 int64_t next_snap_id = -200000;
 char nbuf[128];
 for (size_t i = 0; i < src_doc->node_count; i++) {
  const LpLayoutNode *n = src_doc->all_nodes[i];
  if (!vt_node_resolve_name(n, nbuf, sizeof(nbuf))) continue;
  if (vt->old_count == cap) {
   size_t nc = cap ? cap * 2 : 8;
   LpVtOldParticipant *arr = (LpVtOldParticipant *)realloc(vt->old_parts, nc * sizeof(*arr));
   if (!arr) {
    if (has_recaptured) lp_styled_doc_free(&recaptured_old);
    lp_vt_release(vt);
    return fail(error, LP_NATIVE_RESOURCE_FAILURE, "view transition participant allocation");
   }
   vt->old_parts = arr;
   cap = nc;
  }
  LpVtOldParticipant *p = &vt->old_parts[vt->old_count];
  memset(p, 0, sizeof(*p));
  p->name = vt_strdup(nbuf);
  if (!p->name) {
   if (has_recaptured) lp_styled_doc_free(&recaptured_old);
   lp_vt_release(vt);
   return fail(error, LP_NATIVE_RESOURCE_FAILURE, "view transition name allocation");
  }
  p->old_node_id = n->id;
  vt_node_viewport_rect(n, vp, &p->old_x, &p->old_y, &p->old_w, &p->old_h);
  if (n->style.vt_props && n->style.vt_props->class_count > 0) {
   uint8_t cc = n->style.vt_props->class_count;
   if (cc > LP_VT_MAX_CLASSES) cc = LP_VT_MAX_CLASSES;
   for (uint8_t c = 0; c < cc; c++) {
    if (n->style.vt_props->classes[c]) {
     p->classes[p->class_count] = vt_strdup(n->style.vt_props->classes[c]);
     if (!p->classes[p->class_count]) {
      if (has_recaptured) lp_styled_doc_free(&recaptured_old);
      lp_vt_release(vt);
      return fail(error, LP_NATIVE_RESOURCE_FAILURE, "view transition class allocation");
     }
     p->class_count++;
    }
   }
  }
  p->old_snapshot = lp_styled_doc_clone_snapshot_subtree(&vt->old_doc, n, &next_snap_id, true);
  if (!p->old_snapshot) {
   if (has_recaptured) lp_styled_doc_free(&recaptured_old);
   lp_vt_release(vt);
   return fail(error, LP_NATIVE_RESOURCE_FAILURE, "view transition old snapshot clone");
  }
  if (n->id == -2 && n->style.tag_kind == LP_TAG_KIND_HTML) {
   vt_apply_root_canvas_bg_doc(src_doc, p->old_snapshot, vp);
   if (!vt_attach_root_fixed_children(&vt->old_doc, src_doc, p->old_snapshot, &next_snap_id)) {
    if (has_recaptured) lp_styled_doc_free(&recaptured_old);
    lp_vt_release(vt);
    return fail(error, LP_NATIVE_RESOURCE_FAILURE, "view transition old fixed snapshot clone");
   }
  }
  vt->old_count++;
 }

 if (has_recaptured) lp_styled_doc_free(&recaptured_old);
 *out_vt = vt;
 return LP_NATIVE_READY;
}

static bool vt_is_ua_group_anim(const char *name) {
 return name && (strcmp(name, "-ua-vt-group") == 0 || strcmp(name, "-ua-view-transition-group") == 0);
}

static double vt_style_max_end_ms(const LpCssStylesheet *sheet, const LpComputedStyle *s) {
 if (!s) return 0.0;
 double max_end = 0.0;
 if (s->anim_list && s->anim_list->count > 0) {
  for (uint8_t i = 0; i < s->anim_list->count; i++) {
   const LpAnimLayer *L = &s->anim_list->layers[i];
   if (!L->name || !L->name[0]) continue;
   if (!vt_is_ua_group_anim(L->name) && !lpcss_find_keyframes(sheet, L->name)) continue;
   if (L->duration_ms <= 0.0f) continue;
   if (!isfinite(L->iterations)) return INFINITY;
   if (L->iterations <= 0.0f) continue;
   double end = (double)L->delay_ms + (double)L->duration_ms * (double)L->iterations;
   if (end > max_end) max_end = end;
  }
 } else if (s->anim_name && s->anim_name[0]) {
  if (vt_is_ua_group_anim(s->anim_name) || lpcss_find_keyframes(sheet, s->anim_name)) {
   if (s->anim_duration_ms > 0.0f) {
    if (!isfinite(s->anim_iterations)) return INFINITY;
    if (s->anim_iterations > 0.0f) {
     double end = (double)s->anim_delay_ms + (double)s->anim_duration_ms * (double)s->anim_iterations;
     if (end > max_end) max_end = end;
    }
   }
  }
 }
 return max_end;
}

static bool vt_eval_ua_group_progress(const LpComputedStyle *s, double elapsed_ms, float *out_p) {
 if (!s || !out_p) return false;
 bool found = false;
 float dur = 0.0f, delay = 0.0f, iters = 1.0f;
 LpTimingFn tf = lp_timing_ease();
 LpAnimDirection dir = LP_ANIM_DIR_NORMAL;
 LpAnimFill fill = LP_ANIM_FILL_BOTH;
 bool paused = false;

 if (s->anim_list && s->anim_list->count > 0) {
  for (uint8_t i = 0; i < s->anim_list->count; i++) {
   const LpAnimLayer *L = &s->anim_list->layers[i];
   if (vt_is_ua_group_anim(L->name)) {
    found = true;
    dur = L->duration_ms;
    delay = L->delay_ms;
    iters = L->iterations;
    tf = L->timing;
    dir = L->direction;
    fill = L->fill;
    paused = L->paused;
   }
  }
 } else if (vt_is_ua_group_anim(s->anim_name)) {
  found = true;
  dur = s->anim_duration_ms;
  delay = s->anim_delay_ms;
  iters = s->anim_iterations;
  tf = s->anim_timing;
  dir = s->anim_direction;
  fill = s->anim_fill;
  paused = s->anim_paused;
 }
 if (!found) return false;
 if (dur <= 0.0f || iters <= 0.0f) { *out_p = 1.0f; return true; }
 double active_t = (paused ? 0.0 : elapsed_ms) - (double)delay;
 if (active_t < 0.0) {
  if (fill == LP_ANIM_FILL_BACKWARDS || fill == LP_ANIM_FILL_BOTH) {
   bool rev = (dir == LP_ANIM_DIR_REVERSE || dir == LP_ANIM_DIR_ALT_REVERSE);
   *out_p = rev ? 1.0f : 0.0f;
   return true;
  }
  return false;
 }
 double total_dur = isfinite(iters) ? (double)dur * (double)iters : INFINITY;
 double raw_iter = active_t / (double)dur;
 bool finished = isfinite(total_dur) && active_t >= total_dur;
 double iter_idx = 0.0;
 double frac = 0.0;
 if (finished) {
  if (fill != LP_ANIM_FILL_FORWARDS && fill != LP_ANIM_FILL_BOTH) return false;
  iter_idx = ceil((double)iters) - 1.0;
  if (iter_idx < 0.0) iter_idx = 0.0;
  frac = (double)iters - floor((double)iters);
  if (frac <= 0.0) frac = 1.0;
 } else {
  iter_idx = floor(raw_iter);
  frac = raw_iter - iter_idx;
 }
 bool rev = false;
 if (dir == LP_ANIM_DIR_REVERSE) rev = true;
 else if (dir == LP_ANIM_DIR_ALTERNATE) rev = (((int)iter_idx) & 1) != 0;
 else if (dir == LP_ANIM_DIR_ALT_REVERSE) rev = (((int)iter_idx) & 1) == 0;
 double directed = rev ? (1.0 - frac) : frac;
 float eased = lp_timing_eval(&tf, (float)fmax(0.0, fmin(1.0, directed)));
 *out_p = eased;
 return true;
}

static void vt_sample_pseudo_animations(const LpCssStylesheet *sheet, LpViewport vp,
                                        LpLayoutNode *node, double elapsed_ms) {
 if (!sheet || !node) return;
 node->visual = static_visual(node);
 const LpComputedStyle *s = &node->style;
 LpAnimLayerInput inputs[LP_MAX_ANIM_LAYERS];
 memset(inputs, 0, sizeof(inputs));
 size_t lc = 0;
 bool has_kf = false;

 if (s->anim_list && s->anim_list->count > 0) {
  lc = s->anim_list->count;
  if (lc > LP_MAX_ANIM_LAYERS) lc = LP_MAX_ANIM_LAYERS;
  for (size_t i = 0; i < lc; i++) {
   const LpAnimLayer *L = &s->anim_list->layers[i];
   inputs[i].elapsed_ms = L->paused ? 0.0 : elapsed_ms;
   if (L->name && L->name[0] && !vt_is_ua_group_anim(L->name) && lpcss_find_keyframes(sheet, L->name)) {
    has_kf = true;
   }
  }
 } else if (s->anim_name && s->anim_name[0] && !vt_is_ua_group_anim(s->anim_name) &&
            lpcss_find_keyframes(sheet, s->anim_name)) {
  inputs[0].elapsed_ms = s->anim_paused ? 0.0 : elapsed_ms;
  lc = 1;
  has_kf = true;
 }
 if (!has_kf || lc == 0) return;

 LpAnimSample sample = {0};
 bool resolved = false;
 float trx = 0.0f, try_ = 0.0f, trw = node->width, trh = node->height;
 lp_layout_transform_ref_box(node, &trx, &try_, &trw, &trh);
 if (lpcss_animation_sample_layers_checked(sheet, s, vp, trw, trh, inputs, lc, &sample, &resolved, NULL) == LP_CSS_COMPUTE_OK && resolved) {
  node->anim = sample;
  node->anim_live = sample.has_opacity || sample.has_bg || sample.has_transform;
  if (sample.has_opacity) { node->visual.opacity = sample.opacity; node->visual.mask |= LP_CSS_TRANSITION_OPACITY; }
  if (sample.has_bg) { node->visual.background_color = sample.bg; node->visual.mask |= LP_CSS_TRANSITION_BACKGROUND_COLOR; }
  if (sample.has_transform) {
   node->visual.tx = sample.tx; node->visual.ty = sample.ty;
   node->visual.sx = sample.sx; node->visual.sy = sample.sy;
   node->visual.deg = sample.deg;
   node->visual.mask |= LP_CSS_TRANSITION_TRANSFORM;
  }
 }
}

static void vt_compute_replaced_fit(const LpComputedStyle *cs,
                                    float iw, float ih, float gw, float gh,
                                    float *out_bw, float *out_bh,
                                    float *out_dx, float *out_dy,
                                    float *out_sx, float *out_sy) {
 bool has_w = (cs->width.kind == LP_LEN_VALUE || cs->width.kind == LP_LEN_CLAMP);
 bool has_h = (cs->height.kind == LP_LEN_VALUE || cs->height.kind == LP_LEN_CLAMP);
 float bw = gw, bh = gh;
 if (has_w && has_h) {
  bw = fmaxf(0.0f, lp_len_resolve_or(cs->width, gw, gw));
  bh = fmaxf(0.0f, lp_len_resolve_or(cs->height, gh, gh));
 } else if (has_w) {
  bw = fmaxf(0.0f, lp_len_resolve_or(cs->width, gw, gw));
  bh = (iw > 0.0f && ih > 0.0f) ? (bw * ih / iw) : gh;
 } else if (has_h) {
  bh = fmaxf(0.0f, lp_len_resolve_or(cs->height, gh, gh));
  bw = (iw > 0.0f && ih > 0.0f) ? (bh * iw / ih) : gw;
 } else {
  bw = (iw > 0.0f) ? iw : gw;
  bh = (ih > 0.0f) ? ih : gh;
 }
 *out_bw = bw;
 *out_bh = bh;

 if (iw <= 0.0f || ih <= 0.0f || bw <= 0.0f || bh <= 0.0f) {
  *out_dx = 0.0f; *out_dy = 0.0f; *out_sx = 1.0f; *out_sy = 1.0f;
  return;
 }

 float sx = bw / iw;
 float sy = bh / ih;
 LpObjectFit fit = cs->object_fit_set ? cs->object_fit : LP_OBJ_FIT_FILL;
 if (fit == LP_OBJ_FIT_CONTAIN) {
  float s = fminf(sx, sy);
  sx = sy = s;
 } else if (fit == LP_OBJ_FIT_COVER) {
  float s = fmaxf(sx, sy);
  sx = sy = s;
 } else if (fit == LP_OBJ_FIT_NONE) {
  sx = sy = 1.0f;
 } else if (fit == LP_OBJ_FIT_SCALE_DOWN) {
  float s = fminf(1.0f, fminf(sx, sy));
  sx = sy = s;
 }

 float rw = iw * sx;
 float rh = ih * sy;
 float avail_x = bw - rw;
 float avail_y = bh - rh;
 float px = (cs->object_position.x.pct * 0.01f) * avail_x + cs->object_position.x.px;
 if (cs->object_position.from_right) px = avail_x - px;
 float py = (cs->object_position.y.pct * 0.01f) * avail_y + cs->object_position.y.px;
 if (cs->object_position.from_bottom) py = avail_y - py;
 *out_dx = px;
 *out_dy = py;
 *out_sx = sx;
 *out_sy = sy;
}

typedef struct {
 char *name;
 bool has_old;
 bool has_new;
 const LpVtOldParticipant *old_p;
 LpLayoutNode *new_node;
 float new_x, new_y, new_w, new_h;
 const char *classes[LP_VT_MAX_CLASSES];
 uint8_t class_count;
 LpComputedStyle group_style;
 LpComputedStyle pair_style;
 LpComputedStyle old_style;
 LpComputedStyle new_style;
} LpVtGroup;

static LpNativeStatus lp_vt_project_and_sample(LpNativeFrame *candidate,
                                               LpActiveViewTransition *vt,
                                               const LpNativeFrameRequest *r,
                                               bool *out_finished,
                                               LpNativeError *error) {
 *out_finished = false;
 if (!candidate || !vt) return LP_NATIVE_READY;
 const LpStyleQueryNode *html_qn = lp_styled_doc_html_query_node(&candidate->doc);
 LpLayoutNode *html_ln = lp_styled_doc_find_by_id(&candidate->doc, -2);
 if (!html_qn || !html_ln) { *out_finished = true; return LP_NATIVE_READY; }

 /* 1. Collect NEW participants in document order. */
 typedef struct {
  char *name;
  LpLayoutNode *node;
  float x, y, w, h;
 } NewPart;
 size_t new_cap = 8, new_count = 0;
 NewPart *new_parts = (NewPart *)calloc(new_cap, sizeof(*new_parts));
 if (!new_parts) return fail(error, LP_NATIVE_RESOURCE_FAILURE, "view transition new participant allocation");

 LpNativeStatus status = LP_NATIVE_READY;
 LpVtGroup *groups = NULL;
 size_t group_count = 0, group_cap = 0;
 LpComputedStyle vt_root_style;
 memset(&vt_root_style, 0, sizeof(vt_root_style));

 char nbuf[128];
 for (size_t i = 0; i < candidate->doc.node_count; i++) {
  LpLayoutNode *n = candidate->doc.all_nodes[i];
  if (!vt_node_resolve_name(n, nbuf, sizeof(nbuf))) continue;
  if (new_count == new_cap) {
   size_t nc = new_cap * 2;
   NewPart *arr = (NewPart *)realloc(new_parts, nc * sizeof(*arr));
   if (!arr) { status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "view transition new participant realloc"); goto cleanup; }
   new_parts = arr;
   new_cap = nc;
  }
  new_parts[new_count].name = vt_strdup(nbuf);
  if (!new_parts[new_count].name) { status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "view transition name dup"); goto cleanup; }
  new_parts[new_count].node = n;
  vt_node_viewport_rect(n, r->viewport, &new_parts[new_count].x, &new_parts[new_count].y,
                        &new_parts[new_count].w, &new_parts[new_count].h);
  new_count++;
 }

 /* 2. Merge OLD and NEW into paint-ordered groups: "root" first, then remaining NEW, then OLD-only. */
 group_cap = vt->old_count + new_count + 1;
 groups = (LpVtGroup *)calloc(group_cap, sizeof(*groups));
 if (!groups) { status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "view transition group allocation"); goto cleanup; }

 /* Helper lambda-like loop: add "root" first if present in OLD or NEW. */
 for (int pass = 0; pass < 3; pass++) {
  if (pass == 0) {
   const LpVtOldParticipant *op = NULL;
   const NewPart *np = NULL;
   for (size_t j = 0; j < vt->old_count; j++) if (strcmp(vt->old_parts[j].name, "root") == 0) { op = &vt->old_parts[j]; break; }
   for (size_t j = 0; j < new_count; j++) if (strcmp(new_parts[j].name, "root") == 0) { np = &new_parts[j]; break; }
   if (!op && !np) continue;
   LpVtGroup *g = &groups[group_count++];
   g->name = vt_strdup("root");
   if (!g->name) { status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt group name"); goto cleanup; }
   g->has_old = (op != NULL); g->old_p = op;
   g->has_new = (np != NULL);
   if (np) { g->new_node = np->node; g->new_x = np->x; g->new_y = np->y; g->new_w = np->w; g->new_h = np->h; }
  } else if (pass == 1) {
   for (size_t i = 0; i < new_count; i++) {
    if (strcmp(new_parts[i].name, "root") == 0) continue;
    const LpVtOldParticipant *op = NULL;
    for (size_t j = 0; j < vt->old_count; j++) {
     if (strcmp(vt->old_parts[j].name, new_parts[i].name) == 0) { op = &vt->old_parts[j]; break; }
    }
    LpVtGroup *g = &groups[group_count++];
    g->name = vt_strdup(new_parts[i].name);
    if (!g->name) { status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt group name"); goto cleanup; }
    g->has_old = (op != NULL); g->old_p = op;
    g->has_new = true;
    g->new_node = new_parts[i].node;
    g->new_x = new_parts[i].x; g->new_y = new_parts[i].y;
    g->new_w = new_parts[i].w; g->new_h = new_parts[i].h;
   }
  } else {
   for (size_t j = 0; j < vt->old_count; j++) {
    if (strcmp(vt->old_parts[j].name, "root") == 0) continue;
    bool already = false;
    for (size_t k = 0; k < group_count; k++) {
     if (strcmp(groups[k].name, vt->old_parts[j].name) == 0) { already = true; break; }
    }
    if (already) continue;
    LpVtGroup *g = &groups[group_count++];
    g->name = vt_strdup(vt->old_parts[j].name);
    if (!g->name) { status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt group name"); goto cleanup; }
    g->has_old = true; g->old_p = &vt->old_parts[j];
    g->has_new = false;
   }
  }
 }

 if (group_count == 0) { *out_finished = true; goto cleanup; }

 /* Populate view-transition-class per group (NEW element's classes if present, else OLD's). */
 for (size_t gi = 0; gi < group_count; gi++) {
  LpVtGroup *g = &groups[gi];
  if (g->has_new && g->new_node && g->new_node->style.vt_props && g->new_node->style.vt_props->class_count > 0) {
   uint8_t cc = g->new_node->style.vt_props->class_count;
   if (cc > LP_VT_MAX_CLASSES) cc = LP_VT_MAX_CLASSES;
   for (uint8_t c = 0; c < cc; c++) {
    if (g->new_node->style.vt_props->classes[c]) g->classes[g->class_count++] = g->new_node->style.vt_props->classes[c];
   }
  } else if (!g->has_new && g->has_old && g->old_p && g->old_p->class_count > 0) {
   for (uint8_t c = 0; c < g->old_p->class_count && c < LP_VT_MAX_CLASSES; c++) {
    if (g->old_p->classes[c]) g->classes[g->class_count++] = g->old_p->classes[c];
   }
  }
 }

 /* 3. Cascade ::view-transition pseudo-element tree & determine max_end_ms. */
 LpStyleQueryNode vt_root_qn;
 memset(&vt_root_qn, 0, sizeof(vt_root_qn));
 vt_root_qn.tag_kind = LP_TAG_KIND_HTML;
 vt_root_qn.style_parent = html_qn;
 vt_root_qn.originating_element = html_qn;
 vt_root_qn.pseudo_flags = LP_PSEUDO_EXTENDED;
 vt_root_qn.ext_pseudo_element = LP_EXT_PSEUDO_VIEW_TRANSITION;
 lpcss_cascade_compute(&candidate->sheet->sheet, &vt_root_qn, &html_ln->style, r->viewport, &vt_root_style);

 double max_end = vt_style_max_end_ms(&candidate->sheet->sheet, &vt_root_style);
 for (size_t gi = 0; gi < group_count; gi++) {
  LpVtGroup *g = &groups[gi];
  bool paired = g->has_old && g->has_new;

  LpStyleQueryNode g_qn;
  memset(&g_qn, 0, sizeof(g_qn));
  g_qn.tag_kind = LP_TAG_KIND_HTML;
  g_qn.style_parent = &vt_root_qn;
  g_qn.originating_element = html_qn;
  g_qn.pseudo_flags = LP_PSEUDO_EXTENDED;
  g_qn.ext_pseudo_element = LP_EXT_PSEUDO_VIEW_TRANSITION_GROUP;
  g_qn.vt_pseudo_name = g->name;
  g_qn.vt_pseudo_classes = g->class_count ? g->classes : NULL;
  g_qn.vt_pseudo_class_count = g->class_count;
  g_qn.vt_pseudo_paired = paired;
  lpcss_cascade_compute(&candidate->sheet->sheet, &g_qn, &vt_root_style, r->viewport, &g->group_style);

  LpStyleQueryNode p_qn = g_qn;
  p_qn.style_parent = &g_qn;
  p_qn.ext_pseudo_element = LP_EXT_PSEUDO_VIEW_TRANSITION_IMAGE_PAIR;
  lpcss_cascade_compute(&candidate->sheet->sheet, &p_qn, &g->group_style, r->viewport, &g->pair_style);

  double e_g = vt_style_max_end_ms(&candidate->sheet->sheet, &g->group_style);
  double e_p = vt_style_max_end_ms(&candidate->sheet->sheet, &g->pair_style);
  if (e_g > max_end) max_end = e_g;
  if (e_p > max_end) max_end = e_p;

  if (g->has_old) {
   LpStyleQueryNode o_qn = p_qn;
   o_qn.style_parent = &p_qn;
   o_qn.ext_pseudo_element = LP_EXT_PSEUDO_VIEW_TRANSITION_OLD;
   lpcss_cascade_compute(&candidate->sheet->sheet, &o_qn, &g->pair_style, r->viewport, &g->old_style);
   double e_o = vt_style_max_end_ms(&candidate->sheet->sheet, &g->old_style);
   if (e_o > max_end) max_end = e_o;
  }
  if (g->has_new) {
   LpStyleQueryNode n_qn = p_qn;
   n_qn.style_parent = &p_qn;
   n_qn.ext_pseudo_element = LP_EXT_PSEUDO_VIEW_TRANSITION_NEW;
   lpcss_cascade_compute(&candidate->sheet->sheet, &n_qn, &g->pair_style, r->viewport, &g->new_style);
   double e_n = vt_style_max_end_ms(&candidate->sheet->sheet, &g->new_style);
   if (e_n > max_end) max_end = e_n;
  }
 }

 vt->max_end_ms = max_end;
 vt->max_end_computed = true;
 double elapsed = r->sample_time_ms - vt->start_ms;
 if (elapsed < 0.0) elapsed = 0.0;
 if (max_end <= 0.0 || (isfinite(max_end) && elapsed >= max_end)) {
  *out_finished = true;
  goto cleanup;
 }

 /* 4. Build synthetic ::view-transition top-layer subtree in candidate->doc. */
 size_t first_vt_node_idx = candidate->doc.node_count;
 size_t pre_vt_fixed_count = candidate->doc.fixed_count;
 int64_t next_syn_id = -100000;

 LpLayoutNode *vt_root = lp_styled_doc_alloc_synthetic_node(&candidate->doc, next_syn_id--);
 if (!vt_root) { status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt root node allocation"); goto cleanup; }
 lp_computed_style_free(&vt_root->style);
 if (!lp_computed_style_clone(&vt_root_style, &vt_root->style)) {
  status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt root style clone");
  goto cleanup;
 }
 vt_root->x = 0.0f; vt_root->y = 0.0f;
 vt_root->abs_x = 0.0f; vt_root->abs_y = 0.0f;
 vt_root->width = r->viewport.width_px;
 vt_root->height = r->viewport.height_px;
 vt_sample_pseudo_animations(&candidate->sheet->sheet, r->viewport, vt_root, elapsed);
 if (!lp_styled_doc_add_fixed_node(&candidate->doc, vt_root)) {
  status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt root fixed add");
  goto cleanup;
 }

 bool root_participates = false;
 for (size_t gi = 0; gi < group_count; gi++) {
  LpVtGroup *g = &groups[gi];
  if (strcmp(g->name, "root") == 0) root_participates = true;
  bool paired = g->has_old && g->has_new;

  float gx = 0.0f, gy = 0.0f, gw = 0.0f, gh = 0.0f;
  if (paired) {
   float p = 1.0f;
   if (vt_eval_ua_group_progress(&g->group_style, elapsed, &p)) {
    gx = lp_lerpf(g->old_p->old_x, g->new_x, p);
    gy = lp_lerpf(g->old_p->old_y, g->new_y, p);
    gw = fmaxf(0.0f, lp_lerpf(g->old_p->old_w, g->new_w, p));
    gh = fmaxf(0.0f, lp_lerpf(g->old_p->old_h, g->new_h, p));
   } else {
    gx = g->new_x; gy = g->new_y; gw = g->new_w; gh = g->new_h;
   }
  } else if (g->has_new) {
   gx = g->new_x; gy = g->new_y; gw = g->new_w; gh = g->new_h;
  } else {
   gx = g->old_p->old_x; gy = g->old_p->old_y; gw = g->old_p->old_w; gh = g->old_p->old_h;
  }

  LpLayoutNode *g_node = lp_styled_doc_alloc_synthetic_node(&candidate->doc, next_syn_id--);
  if (!g_node) { status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt group node allocation"); goto cleanup; }
  lp_computed_style_free(&g_node->style);
  if (!lp_computed_style_clone(&g->group_style, &g_node->style) ||
      !lp_styled_doc_add_host_child(&candidate->doc, vt_root, g_node)) {
   status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt group node clone");
   goto cleanup;
  }
  g_node->x = 0.0f; g_node->y = 0.0f;
  g_node->abs_x = 0.0f; g_node->abs_y = 0.0f;
  g_node->width = gw; g_node->height = gh;
  vt_sample_pseudo_animations(&candidate->sheet->sheet, r->viewport, g_node, elapsed);
  /* W3C View Transitions L1 §5.3: UA positions ::view-transition-group at (0,0) via transform. */
  if (!(g_node->visual.mask & LP_CSS_TRANSITION_TRANSFORM) && g_node->style.transform.count == 0) {
   g_node->visual.tx = gx; g_node->visual.ty = gy;
   g_node->visual.sx = 1.0f; g_node->visual.sy = 1.0f;
   g_node->visual.deg = 0.0f;
   g_node->visual.mask |= LP_CSS_TRANSITION_TRANSFORM;
  }

  LpLayoutNode *p_node = lp_styled_doc_alloc_synthetic_node(&candidate->doc, next_syn_id--);
  if (!p_node) { status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt image-pair node allocation"); goto cleanup; }
  lp_computed_style_free(&p_node->style);
  if (!lp_computed_style_clone(&g->pair_style, &p_node->style) ||
      !lp_styled_doc_add_host_child(&candidate->doc, g_node, p_node)) {
   status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt image-pair node clone");
   goto cleanup;
  }
  p_node->x = 0.0f; p_node->y = 0.0f;
  p_node->abs_x = gx; p_node->abs_y = gy;
  p_node->width = gw; p_node->height = gh;
  vt_sample_pseudo_animations(&candidate->sheet->sheet, r->viewport, p_node, elapsed);

  for (int side = 0; side < 2; side++) {
   bool is_old = (side == 0);
   if (is_old && !g->has_old) continue;
   if (!is_old && !g->has_new) continue;
   const LpComputedStyle *ps = is_old ? &g->old_style : &g->new_style;
   float iw = is_old ? g->old_p->old_w : g->new_w;
   float ih = is_old ? g->old_p->old_h : g->new_h;
   float bw = gw, bh = gh, dx = 0.0f, dy = 0.0f, sx = 1.0f, sy = 1.0f;
   vt_compute_replaced_fit(ps, iw, ih, gw, gh, &bw, &bh, &dx, &dy, &sx, &sy);

   LpLayoutNode *s_node = lp_styled_doc_alloc_synthetic_node(&candidate->doc, next_syn_id--);
   if (!s_node) { status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt snapshot pseudo node allocation"); goto cleanup; }
   lp_computed_style_free(&s_node->style);
   if (!lp_computed_style_clone(ps, &s_node->style) ||
       !lp_styled_doc_add_host_child(&candidate->doc, p_node, s_node)) {
    status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt snapshot pseudo node clone");
    goto cleanup;
   }
   s_node->x = 0.0f; s_node->y = 0.0f;
   s_node->abs_x = gx; s_node->abs_y = gy;
   s_node->width = bw; s_node->height = bh;
   vt_sample_pseudo_animations(&candidate->sheet->sheet, r->viewport, s_node, elapsed);

   LpLayoutNode *wrap = lp_styled_doc_alloc_synthetic_node(&candidate->doc, next_syn_id--);
   if (!wrap || !lp_styled_doc_add_host_child(&candidate->doc, s_node, wrap)) {
    status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt scale wrapper allocation");
    goto cleanup;
   }
   wrap->x = dx; wrap->y = dy;
   wrap->abs_x = gx + dx; wrap->abs_y = gy + dy;
   wrap->width = iw; wrap->height = ih;
   wrap->style.display = LP_DISP_BLOCK;
   wrap->style.opacity = 1.0f;
   wrap->style.visible = true;
   wrap->style.transform_origin_x = lp_len_px(0.0f);
   wrap->style.transform_origin_y = lp_len_px(0.0f);
   wrap->visual = static_visual(wrap);
   if (fabsf(sx - 1.0f) > 0.0001f || fabsf(sy - 1.0f) > 0.0001f) {
    wrap->visual.sx = sx;
    wrap->visual.sy = sy;
    wrap->visual.mask |= LP_CSS_TRANSITION_TRANSFORM;
   }

   const LpLayoutNode *src_snap = is_old ? g->old_p->old_snapshot : g->new_node;
   LpLayoutNode *snap_clone = lp_styled_doc_clone_snapshot_subtree(&candidate->doc, src_snap, &next_syn_id, !is_old);
   if (!snap_clone || !lp_styled_doc_add_host_child(&candidate->doc, wrap, snap_clone)) {
    status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt snapshot subtree clone");
    goto cleanup;
   }
   if (!is_old && g->new_node && g->new_node->id == -2 && g->new_node->style.tag_kind == LP_TAG_KIND_HTML) {
    vt_apply_root_canvas_bg(candidate, snap_clone, r->viewport);
    if (!vt_attach_root_fixed_children(&candidate->doc, &candidate->doc, snap_clone, &next_syn_id)) {
     status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt new fixed snapshot clone");
     goto cleanup;
    }
   }
  }
 }

 /* 5. Compute paint_facts for all newly synthesized VT nodes. */
 status = prepare_paint_facts_range(candidate, first_vt_node_idx, error);
 if (status != LP_NATIVE_READY) goto cleanup;

 /* 6. Suppress real participating DOM nodes in candidate->doc while transition is active. */
 for (size_t i = 0; i < new_count; i++) {
  if (new_parts[i].node) {
   new_parts[i].node->visual.opacity = 0.0f;
   new_parts[i].node->visual.mask |= LP_CSS_TRANSITION_OPACITY;
  }
 }
 if (root_participates) {
  for (size_t i = 0; i < pre_vt_fixed_count; i++) {
   LpLayoutNode *fn = candidate->doc.fixed_layer[i];
   if (fn && fn->id >= -3) {
    fn->visual.opacity = 0.0f;
    fn->visual.mask |= LP_CSS_TRANSITION_OPACITY;
   }
  }
 }

 if (!lp_vt_retain(vt)) {
  status = fail(error, LP_NATIVE_RESOURCE_FAILURE, "vt retain failed");
  goto cleanup;
 }
 candidate->vt = vt;
 candidate->animations_running = true;

cleanup:
 lp_computed_style_free(&vt_root_style);
 if (groups) {
  for (size_t gi = 0; gi < group_count; gi++) {
   free(groups[gi].name);
   lp_computed_style_free(&groups[gi].group_style);
   lp_computed_style_free(&groups[gi].pair_style);
   lp_computed_style_free(&groups[gi].old_style);
   lp_computed_style_free(&groups[gi].new_style);
  }
  free(groups);
 }
 for (size_t i = 0; i < new_count; i++) free(new_parts[i].name);
 free(new_parts);
 return status;
}

static LpNativeStatus prepare_mounts(LpNativeFrame *candidate,const LpNativeFrameRequest *r,LpNativeError *error) {
 for(size_t i=0;i<r->native_mount_count;i++) {
  uint32_t id=r->native_mounts[i];
  const LpMirrorNode *mounted=lp_mirror_get(&candidate->mirror,id);
  LpLayoutNode *node=lp_styled_doc_find_by_id(&candidate->doc,id);
  LpElementContentKind kind;
  if(!mounted||!node||node->native_mounted||
     !lp_element_props_kind(mounted->element,&kind)||kind!=LP_CONTENT_NATIVE_VIEW) {
   fail(error,LP_NATIVE_INVALID_INPUT,"invalid native mount snapshot");
   if(error)error->node_id=id;
   return LP_NATIVE_INVALID_INPUT;
  }
  node->native_mounted=true;
 }
 for(size_t i=0;i<candidate->doc.node_count;i++) {
  LpLayoutNode *node=candidate->doc.all_nodes[i];
  if(node->native_mounted)node->host_child_count=0;
  for(const LpLayoutNode *parent=node->parent;parent;parent=parent->parent) {
   if(parent->native_mounted) {node->laid_out=false;node->host_child_count=0;break;}
  }
 }
 return LP_NATIVE_READY;
}
static bool compound_could_match_ignoring_hover(const LpCssCompound *c, const LpStyleQueryNode *qn) {
 if (!c || !qn) return true;
 if (c->tag_match == LP_TAG_MATCH_ANY) {
  if (qn->tag_kind == LP_TAG_KIND_RAW_TEXT || qn->tag_kind == LP_TAG_KIND_DOCUMENT) return false;
 } else if (c->tag_match == LP_TAG_MATCH_ROOT || c->tag_match == LP_TAG_MATCH_HTML) {
  if (qn->tag_kind != LP_TAG_KIND_HTML) return false;
 } else if (c->tag_match == LP_TAG_MATCH_BODY) {
  if (qn->tag_kind != LP_TAG_KIND_BODY) return false;
 } else {
  if (qn->tag_kind != (int)c->tag_match) return false;
 }
 if (c->class_count > 0) {
  if (!qn->record) return false;
  for (uint8_t ci = 0; ci < c->class_count; ci++) {
   if (!lp_node_style_has_class(qn->record, c->classes[ci])) return false;
  }
 }
 {
  uint8_t req_other = (uint8_t)(c->pseudo_flags & (LP_PSEUDO_CLASS_MASK & ~LP_PSEUDO_HOVER));
  if ((qn->pseudo_flags & req_other) != req_other) return false;
 }
 return true;
}

static bool compound_hover_may_affect_node(const LpCssCompound *c, const LpStyleQueryNode *qn, unsigned depth) {
 if (!c || !qn) return true;
 if (depth > 64u) return true; /* fail-closed */
 if ((c->pseudo_flags & LP_PSEUDO_HOVER) != 0u) {
  return compound_could_match_ignoring_hover(c, qn);
 }
 for (uint8_t pi = 0; pi < c->pred_count; pi++) {
  const LpCssFuncPred *p = &c->preds[pi];
  if (p->kind == LP_PRED_HAS) {
   for (uint8_t bi = 0; bi < p->branch_count; bi++) {
    const LpCssSelectorBranch *br = &p->branches[bi];
    for (uint8_t ci = 0; ci < br->chain_len; ci++) {
     if (compound_has_hover(&br->chain[ci], depth + 1u) &&
         compound_hover_may_affect_node(&br->chain[ci], qn, depth + 1u)) {
      return true;
     }
    }
   }
  } else {
   for (uint8_t bi = 0; bi < p->branch_count; bi++) {
    const LpCssSelectorBranch *br = &p->branches[bi];
    if (br->chain_len == 0) continue;
    if (compound_has_hover(&br->chain[0], depth + 1u) &&
        compound_could_match_ignoring_hover(c, qn) &&
        compound_hover_may_affect_node(&br->chain[0], qn, depth + 1u)) {
     return true;
    }
    for (uint8_t ci = 1; ci < br->chain_len; ci++) {
     if (compound_has_hover(&br->chain[ci], depth + 1u) &&
         compound_hover_may_affect_node(&br->chain[ci], qn, depth + 1u)) {
      return true;
     }
    }
   }
  }
 }
 return false;
}

static bool hover_collect_ancestors(const LpNativeFrame *frame, int64_t hover_id,
                                    const LpLayoutNode **out, size_t max_out, size_t *out_count) {
 *out_count = 0;
 if (hover_id < 0 || hover_id > (int64_t)UINT32_MAX) return true;
 const LpLayoutNode *n = lp_styled_doc_find_by_id(&frame->doc, hover_id);
 if (!n) {
  if (lp_mirror_get(&frame->mirror, (uint32_t)hover_id) != NULL) return false; /* fail-closed */
  return true;
 }
 size_t cnt = 0;
 for (const LpLayoutNode *cur = n; cur && cur->id != -1; cur = cur->dom_parent) {
  if (cnt >= max_out) return false; /* fail-closed */
  out[cnt++] = cur;
 }
 *out_count = cnt;
 return true;
}

static bool node_list_contains(const LpLayoutNode *const *list, size_t count, const LpLayoutNode *needle) {
 for (size_t i = 0; i < count; i++) {
  if (list[i] == needle) return true;
 }
 return false;
}

static bool hover_change_affects_document(const LpNativeFrame *frame, LpViewport vp,
                                          int64_t built_hover_id, int64_t new_hover_id) {
 if (built_hover_id == new_hover_id) return false;
 const LpNativeStylesheet *ns = frame->sheet;
 if (!ns) return true;
 if (!ns->has_hover_rules) return false;
 if (ns->has_scope_hover) return true; /* fail-closed */
 const LpLayoutNode *old_anc[256];
 const LpLayoutNode *new_anc[256];
 size_t old_cnt = 0, new_cnt = 0;
 if (!hover_collect_ancestors(frame, built_hover_id, old_anc, 256u, &old_cnt) ||
     !hover_collect_ancestors(frame, new_hover_id, new_anc, 256u, &new_cnt)) {
  return true; /* fail-closed */
 }
 const LpLayoutNode *delta[512];
 size_t delta_cnt = 0;
 for (size_t i = 0; i < old_cnt; i++) {
  if (!node_list_contains(new_anc, new_cnt, old_anc[i])) {
   delta[delta_cnt++] = old_anc[i];
  }
 }
 for (size_t i = 0; i < new_cnt; i++) {
  if (!node_list_contains(old_anc, old_cnt, new_anc[i])) {
   delta[delta_cnt++] = new_anc[i];
  }
 }
 if (delta_cnt == 0) return false;
 for (size_t di = 0; di < delta_cnt; di++) {
  if (!delta[di]->query_node) return true; /* fail-closed */
 }
 for (size_t hi = 0; hi < ns->hover_rule_count; hi++) {
  const LpCssRule *rule = &ns->sheet.rules[ns->hover_rule_indices[hi]];
  if (!lpcss_media_matches(rule, vp)) continue;
  for (uint8_t ci = 0; ci < rule->chain_len; ci++) {
   if (!compound_has_hover(&rule->chain[ci], 0u)) continue;
   for (size_t di = 0; di < delta_cnt; di++) {
    if (compound_hover_may_affect_node(&rule->chain[ci], delta[di]->query_node, 0u)) {
     return true;
    }
   }
  }
 }
 return false;
}

static void frame_index_fastpath_nodes(LpNativeFrame *frame) {
 size_t sc = 0, st = 0;
 bool has_anchor = false;
 for (size_t i = 0; i < frame->doc.node_count; i++) {
  LpLayoutNode *n = frame->doc.all_nodes[i];
  if (n->style.anchor_props != NULL) has_anchor = true;
  if (n->scroll_x || n->scroll_y) sc++;
  if (n->style.position == LP_POS_STICKY) st++;
 }
 frame->has_anchor_positioned_nodes = has_anchor;
 frame->scroll_nodes = NULL;
 frame->scroll_node_count = 0;
 frame->sticky_nodes = NULL;
 frame->sticky_node_count = 0;
 frame->node_lists_valid = false;
 if (sc > 0) {
  frame->scroll_nodes = (LpLayoutNode **)malloc(sc * sizeof(*frame->scroll_nodes));
  if (!frame->scroll_nodes) return;
 }
 if (st > 0) {
  frame->sticky_nodes = (LpLayoutNode **)malloc(st * sizeof(*frame->sticky_nodes));
  if (!frame->sticky_nodes) {
   free(frame->scroll_nodes);
   frame->scroll_nodes = NULL;
   return;
  }
 }
 size_t si = 0, ti = 0;
 for (size_t i = 0; i < frame->doc.node_count; i++) {
  LpLayoutNode *n = frame->doc.all_nodes[i];
  if (n->scroll_x || n->scroll_y) frame->scroll_nodes[si++] = n;
  if (n->style.position == LP_POS_STICKY) frame->sticky_nodes[ti++] = n;
 }
 frame->scroll_node_count = si;
 frame->sticky_node_count = ti;
 frame->node_lists_valid = true;
}

static bool frame_cache_update_scrolls(LpNativeFrameCache *c, const LpScrollState *scrolls, size_t count) {
 if (count > c->scroll_cap) {
  if (count > SIZE_MAX / sizeof(*c->scrolls)) return false;
  LpScrollState *grown = (LpScrollState *)realloc(c->scrolls, count * sizeof(*c->scrolls));
  if (!grown) return false;
  c->scrolls = grown;
  c->scroll_cap = count;
 }
 if (count > 0) memcpy(c->scrolls, scrolls, count * sizeof(*c->scrolls));
 c->scroll_count = count;
 return true;
}

static bool frame_cache_scrolls_match(const LpNativeFrameCache *c, const LpScrollState *scrolls, size_t count) {
 if (c->scroll_count != count) return false;
 for (size_t i = 0; i < count; i++) {
  if (c->scrolls[i].node_id != scrolls[i].node_id ||
      !float_bits_eq(c->scrolls[i].scroll_x, scrolls[i].scroll_x) ||
      !float_bits_eq(c->scrolls[i].scroll_y, scrolls[i].scroll_y)) {
   return false;
  }
 }
 return true;
}

static void frame_cache_store(LpNativeFrameCache *c, const LpNativeFrame *frame,
                              const LpNativeFrameRequest *r, LpNativeFrameReport rep) {
 c->valid = false;
 const LpInteractionState *inter = r->interaction;
 int64_t hover_id = inter ? inter->hover_id : -1;
 int64_t active_id = inter ? inter->active_id : -1;
 int64_t focus_id = inter ? inter->focus_id : -1;
 int64_t dragging_id = inter ? inter->dragging_id : -1;
 int64_t drop_over_id = inter ? inter->drop_over_id : -1;
 uint8_t root_dir = inter ? inter->root_directionality : LP_DIR_INHERIT;
 size_t checked_count = (inter && inter->checked_ids) ? inter->checked_count : 0;
 if (inter && inter->checked_count > 0 && !inter->checked_ids) return;

 if (checked_count > c->checked_cap) {
  if (checked_count > SIZE_MAX / sizeof(*c->checked_ids)) return;
  int64_t *grown = (int64_t *)realloc(c->checked_ids, checked_count * sizeof(*c->checked_ids));
  if (!grown) return;
  c->checked_ids = grown;
  c->checked_cap = checked_count;
 }
 if (checked_count > 0) memcpy(c->checked_ids, inter->checked_ids, checked_count * sizeof(*c->checked_ids));
 c->checked_count = checked_count;

 if (!frame_cache_update_scrolls(c, r->scrolls, r->scroll_count)) return;

 if (r->native_mount_count > c->native_mount_cap) {
  if (r->native_mount_count > SIZE_MAX / sizeof(*c->native_mounts)) return;
  uint32_t *grown = (uint32_t *)realloc(c->native_mounts, r->native_mount_count * sizeof(*c->native_mounts));
  if (!grown) return;
  c->native_mounts = grown;
  c->native_mount_cap = r->native_mount_count;
 }
 if (r->native_mount_count > 0) {
  memcpy(c->native_mounts, r->native_mounts, r->native_mount_count * sizeof(*c->native_mounts));
 }
 c->native_mount_count = r->native_mount_count;

 if (r->selection_count > c->selection_cap) {
  if (r->selection_count > SIZE_MAX / sizeof(*c->selections)) return;
  LpSelectionRange *grown = (LpSelectionRange *)realloc(c->selections, r->selection_count * sizeof(*c->selections));
  if (!grown) return;
  c->selections = grown;
  c->selection_cap = r->selection_count;
 }
 if (r->selection_count > 0) {
  memcpy(c->selections, r->selections, r->selection_count * sizeof(*c->selections));
 }
 c->selection_count = r->selection_count;

 c->frame_id = frame->frame_id;
 c->epoch = r->host_epoch;
 c->mirror_revision = r->mirror->revision;
 c->mirror_generation = r->mirror->generation;
 c->mirror_count = r->mirror->count;
 c->mirror_root_count = r->mirror->root_count;
 c->mirror_router_count = r->mirror->router_count;
 c->mirror_buckets = r->mirror->buckets;
 c->mirror_root_ids = r->mirror->root_ids;
 c->sheet = r->stylesheet;
 c->sheet_id = r->stylesheet->sheet_id;
 c->viewport = r->viewport;
 c->viewport_media_env = lp_viewport_media_environment(r->viewport);
 c->built_hover_id = hover_id;
 c->last_hover_id = hover_id;
 c->active_id = active_id;
 c->focus_id = focus_id;
 c->dragging_id = dragging_id;
 c->drop_over_id = drop_over_id;
 c->root_directionality = root_dir;
 c->motion_policy = r->motion_policy;
 c->reject_unresolved_css = r->reject_unresolved_css;
 c->last_report = rep;
 c->valid = true;
}

static bool frame_cache_matches_core(const LpNativeEngine *engine, const LpNativeFrame *prior,
                                     const LpNativeFrameRequest *r) {
 if (!engine->fast_path_enabled || !prior || prior->engine != engine) return false;
 const LpNativeFrameCache *c = &engine->cache;
 if (!c->valid || c->frame_id != prior->frame_id) return false;
 if (prior->animations_running || prior->vt != NULL || prior->vt_skipped ||
     prior->transition_count > 0 || prior->size_transition_count > 0 ||
     prior->motion_transition_count > 0) {
  return false;
 }
 if (prior->animation_count > 0 && r->sample_time_ms < prior->sample_ms) return false;
 if (r->view_transition && r->view_transition->action != LP_VT_REQUEST_NONE) return false;
 if (r->diagnostics.sink != NULL) return false;
 if (!lp_epoch_eq(c->epoch, r->host_epoch)) return false;
 if (c->sheet != r->stylesheet || c->sheet_id != r->stylesheet->sheet_id) return false;
 if (c->motion_policy != r->motion_policy || c->reject_unresolved_css != r->reject_unresolved_css) return false;
 if (r->mirror->revision != c->mirror_revision ||
     r->mirror->generation != c->mirror_generation ||
     r->mirror->count != c->mirror_count ||
     r->mirror->root_count != c->mirror_root_count ||
     r->mirror->router_count != c->mirror_router_count ||
     r->mirror->buckets != c->mirror_buckets ||
     r->mirror->root_ids != c->mirror_root_ids) {
  return false;
 }
 if (!float_bits_eq(c->viewport.width_px, r->viewport.width_px) ||
     !float_bits_eq(c->viewport.height_px, r->viewport.height_px) ||
     !float_bits_eq(c->viewport.density, r->viewport.density) ||
     !float_bits_eq(c->viewport.font_scale, r->viewport.font_scale) ||
     c->viewport.dark != r->viewport.dark ||
     c->viewport_media_env != lp_viewport_media_environment(r->viewport)) {
  return false;
 }
 const LpInteractionState *inter = r->interaction;
 int64_t active_id = inter ? inter->active_id : -1;
 int64_t focus_id = inter ? inter->focus_id : -1;
 int64_t dragging_id = inter ? inter->dragging_id : -1;
 int64_t drop_over_id = inter ? inter->drop_over_id : -1;
 uint8_t root_dir = inter ? inter->root_directionality : LP_DIR_INHERIT;
 size_t checked_count = inter ? inter->checked_count : 0;
 if (active_id != c->active_id || focus_id != c->focus_id ||
     dragging_id != c->dragging_id || drop_over_id != c->drop_over_id ||
     root_dir != c->root_directionality || checked_count != c->checked_count) {
  return false;
 }
 if (checked_count > 0) {
  if (!inter->checked_ids) return false;
  if (memcmp(c->checked_ids, inter->checked_ids, checked_count * sizeof(*c->checked_ids)) != 0) return false;
 }
 if (r->native_mount_count != c->native_mount_count) return false;
 if (r->native_mount_count > 0 &&
     memcmp(c->native_mounts, r->native_mounts, r->native_mount_count * sizeof(*c->native_mounts)) != 0) {
  return false;
 }
 if (r->selection_count != c->selection_count) return false;
 for (size_t i = 0; i < r->selection_count; i++) {
  if (c->selections[i].node_id != r->selections[i].node_id ||
      c->selections[i].start != r->selections[i].start ||
      c->selections[i].end != r->selections[i].end) {
   return false;
  }
 }
 return true;
}

LpNativeStatus lp_native_frame_build(LpNativeEngine *engine,const LpNativeFrameRequest *r,LpNativeFrame **out,LpNativeFrameReport *report,LpNativeError *e){
 if(report)*report=(LpNativeFrameReport){0};
 if(!engine||!r||!r->mirror||!r->stylesheet||!out||(r->motion_policy!=LP_NATIVE_MOTION_LIVE&&r->motion_policy!=LP_NATIVE_MOTION_AT_REST)||!isfinite(r->sample_time_ms)||r->sample_time_ms<0 ||
    !isfinite(r->viewport.width_px)||r->viewport.width_px<0 ||
    !isfinite(r->viewport.height_px)||r->viewport.height_px<0 ||
    !isfinite(r->viewport.density)||r->viewport.density<=0 ||
    !isfinite(r->viewport.font_scale)||r->viewport.font_scale<=0 ||
    (r->scroll_count&&!r->scrolls)||r->scroll_count>SIZE_MAX/sizeof(LpScrollState)||
    (r->selection_count&&!r->selections)||r->selection_count>SIZE_MAX/sizeof(LpSelectionRange)||
    (r->native_mount_count&&!r->native_mounts)||r->native_mount_count>SIZE_MAX/sizeof(uint32_t)||
    (r->view_transition&&r->view_transition->type_count>0&&!r->view_transition->types))
  return fail(e,LP_NATIVE_INVALID_INPUT,"invalid frame request");
 for(size_t i=0;i<r->scroll_count;i++)
  if(!isfinite(r->scrolls[i].scroll_x)||!isfinite(r->scrolls[i].scroll_y))
   return fail(e,LP_NATIVE_INVALID_INPUT,"invalid scroll snapshot");
 bool idle=false;
 if(!atomic_compare_exchange_strong_explicit(&engine->building,&idle,true,memory_order_acquire,memory_order_relaxed))
  return fail(e,LP_NATIVE_INVALID_INPUT,"concurrent or reentrant frame build");
 if(!lp_native_engine_retain(engine)){
  atomic_store_explicit(&engine->building,false,memory_order_release);
  return fail(e,LP_NATIVE_RESOURCE_FAILURE,"build reference exhaustion");
 }

 /* Fail-closed incremental fast paths (no-op, scroll-only, non-matching hover). */
 {
  LpNativeFrame *prior = *out;
  if (frame_cache_matches_core(engine, prior, r)) {
   int64_t new_hover_id = r->interaction ? r->interaction->hover_id : -1;
   bool hover_same = (new_hover_id == engine->cache.last_hover_id);
   bool scrolls_same = frame_cache_scrolls_match(&engine->cache, r->scrolls, r->scroll_count);
   if (hover_same && scrolls_same) {
    /* Path 1: Identical state (no-op). */
    if (report) *report = engine->cache.last_report;
    if (e) *e = (LpNativeError){.status = LP_NATIVE_READY, .node_id = -1};
    engine->stats.frames_total++;
    engine->stats.fast_path_hits++;
    engine->stats.noop_hits++;
    return finish_build(engine, LP_NATIVE_READY);
   }
   if (hover_same && !scrolls_same) {
    /* Path 2: Scroll-only in-place update (requires exclusive ownership and no scroll-dependent layout/style). */
    if (atomic_load_explicit(&prior->refs, memory_order_acquire) == 1u &&
        !prior->has_scroll_driven_anim &&
        !prior->has_anchor_positioned_nodes &&
        !prior->sheet->has_scroll_state_queries &&
        prior->flip_count == 0) {
     LpNativeStatus sc_st = lp_styled_doc_update_scrolls_inplace(
      &prior->doc, r->scrolls, r->scroll_count,
      prior->scroll_nodes, prior->scroll_node_count,
      prior->sticky_nodes, prior->sticky_node_count,
      prior->node_lists_valid);
     if (sc_st == LP_NATIVE_READY) {
      if (!frame_cache_update_scrolls(&engine->cache, r->scrolls, r->scroll_count)) {
       engine->cache.valid = false;
      }
      if (report) *report = engine->cache.last_report;
      if (e) *e = (LpNativeError){.status = LP_NATIVE_READY, .node_id = -1};
      engine->stats.frames_total++;
      engine->stats.fast_path_hits++;
      engine->stats.scroll_only_hits++;
      return finish_build(engine, LP_NATIVE_READY);
     }
     engine->cache.valid = false;
    }
   } else if (!hover_same && scrolls_same) {
    /* Path 3: Hover-only update when no :hover rule can affect any node in Delta(built_hover_id, new_hover_id). */
    if (!hover_change_affects_document(prior, r->viewport, engine->cache.built_hover_id, new_hover_id)) {
     engine->cache.last_hover_id = new_hover_id;
     if (report) *report = engine->cache.last_report;
     if (e) *e = (LpNativeError){.status = LP_NATIVE_READY, .node_id = -1};
     engine->stats.frames_total++;
     engine->stats.fast_path_hits++;
     engine->stats.hover_state_hits++;
     return finish_build(engine, LP_NATIVE_READY);
    }
   }
  }
 }

 LpNativeStatus status=preflight(r->mirror,e);if(status)return finish_build(engine,status);
 LpNativeFrame *candidate=calloc(1,sizeof(*candidate));
 if(!candidate)return finish_build(engine,fail(e,LP_NATIVE_RESOURCE_FAILURE,"frame allocation"));
 atomic_init(&candidate->refs,1);
 candidate->frame_id=(uint64_t)atomic_fetch_add_explicit(&g_lp_frame_id_seq,1,memory_order_relaxed);
 lp_mirror_init(&candidate->mirror);lp_styled_doc_init(&candidate->doc);
 LpActiveViewTransition *pending_vt=NULL;
 LpNativeFrameReport local_report={0};
 if(!lp_native_engine_retain(engine)){status=fail(e,LP_NATIVE_RESOURCE_FAILURE,"engine reference exhaustion");goto refused;}
 candidate->engine=engine;
 if(!lp_native_stylesheet_retain(r->stylesheet)){status=fail(e,LP_NATIVE_RESOURCE_FAILURE,"stylesheet reference exhaustion");goto refused;}
 candidate->sheet=r->stylesheet;candidate->epoch=r->host_epoch;candidate->sample_ms=r->sample_time_ms;candidate->motion_policy=r->motion_policy;
 uint64_t t_clone_start=lp_now_ns();
 char clone_error[192]={0};
 if(!lp_mirror_clone(&candidate->mirror,r->mirror,clone_error,sizeof(clone_error))){
  status=fail(e,LP_NATIVE_SNAPSHOT_CLONE_FAILED,clone_error);goto refused;
 }
 uint64_t t_clone_end=lp_now_ns();
 uint64_t clone_elapsed=(t_clone_end>=t_clone_start)?(t_clone_end-t_clone_start):0;
 candidate->measurer=lp_measurer_create_callbacks(&engine->callbacks,r->viewport.font_scale);
 if(!candidate->measurer){status=fail(e,LP_NATIVE_RESOURCE_FAILURE,"frame text context allocation");goto refused;}
 candidate->measurer->viewport=r->viewport;

 /* Determine whether a same-document View Transition is starting or continuing on this frame. */
 {
  const LpNativeFrame *prior = *out;
  LpViewTransitionAction vt_act = r->view_transition ? r->view_transition->action : LP_VT_REQUEST_NONE;
  bool can_reuse_prior = prior && prior->engine == candidate->engine && lp_epoch_eq(prior->epoch, candidate->epoch);
  if (vt_act == LP_VT_REQUEST_SKIP) {
   candidate->vt_skipped = true;
  } else if (vt_act == LP_VT_REQUEST_START) {
   if (r->motion_policy != LP_NATIVE_MOTION_LIVE || !can_reuse_prior) {
    candidate->vt_skipped = true;
   } else {
    bool old_dup = false;
    status = lp_vt_capture_old(prior, r, &pending_vt, &old_dup, e);
    if (status != LP_NATIVE_READY) goto refused;
    if (old_dup) candidate->vt_skipped = true;
   }
  } else if (r->motion_policy == LP_NATIVE_MOTION_LIVE && can_reuse_prior && prior->vt) {
   double el = r->sample_time_ms - prior->vt->start_ms;
   if (el < 0.0) el = 0.0;
   if (!prior->vt->max_end_computed || !isfinite(prior->vt->max_end_ms) || el < prior->vt->max_end_ms) {
    if (lp_vt_retain(prior->vt)) pending_vt = prior->vt;
   }
  }
 }

 LpViewTransitionBuildState vt_bs = {0};
 if (pending_vt) {
  vt_bs.active = true;
  vt_bs.types = pending_vt->type_count ? pending_vt->type_ptrs : NULL;
  vt_bs.type_count = pending_vt->type_count;
 }

 uint64_t t_sl_start=lp_now_ns();
 status=lp_styled_doc_build_checked_ex(&candidate->doc,&candidate->mirror,&candidate->sheet->sheet,
  candidate->measurer,r->viewport,r->interaction,r->scrolls,r->scroll_count,
  NULL,0,pending_vt?&vt_bs:NULL,
  &r->diagnostics,r->reject_unresolved_css,&local_report,e);
 if(status!=LP_NATIVE_READY)goto refused;

 /* Duplicate view-transition-name in NEW state skips the transition cleanly (W3C VT L1 §4.3). */
 if (pending_vt && vt_doc_has_duplicate_names(&candidate->doc)) {
  lp_vt_release(pending_vt);
  pending_vt = NULL;
  candidate->vt_skipped = true;
  lp_styled_doc_free(&candidate->doc);
  lp_styled_doc_init(&candidate->doc);
  status=lp_styled_doc_build_checked_ex(&candidate->doc,&candidate->mirror,&candidate->sheet->sheet,
   candidate->measurer,r->viewport,r->interaction,r->scrolls,r->scroll_count,
   NULL,0,NULL,&r->diagnostics,r->reject_unresolved_css,&local_report,e);
  if(status!=LP_NATIVE_READY)goto refused;
 }

 {
  LpDisplayOverride *overrides=NULL;size_t override_count=0;
  LpFrameSizeTransition *size_tr=NULL;size_t size_tr_count=0;
  bool size_motion=false;
  status=collect_layout_overrides(candidate,*out,r,&overrides,&override_count,&size_tr,&size_tr_count,&size_motion,e);
  if(status!=LP_NATIVE_READY){free(overrides);free(size_tr);goto refused;}
  candidate->size_transitions=size_tr;
  candidate->size_transition_count=size_tr_count;
  if(size_motion)candidate->animations_running=true;
  if(override_count>0) {
   lp_styled_doc_free(&candidate->doc);
   lp_styled_doc_init(&candidate->doc);
   status=lp_styled_doc_build_checked_ex(&candidate->doc,&candidate->mirror,&candidate->sheet->sheet,
    candidate->measurer,r->viewport,r->interaction,r->scrolls,r->scroll_count,
    overrides,override_count,pending_vt?&vt_bs:NULL,NULL,r->reject_unresolved_css,NULL,e);
   free(overrides);
   if(status!=LP_NATIVE_READY)goto refused;
  } else {
   free(overrides);
  }
 }
 for(size_t i=0;i<r->selection_count;i++){
  lp_styled_doc_set_selection(&candidate->doc,r->selections[i].node_id,r->selections[i].start,r->selections[i].end);
 }
 status=prepare_mounts(candidate,r,e);
 if(status!=LP_NATIVE_READY)goto refused;
 status=prepare_paint_facts(candidate,e);
 if(status!=LP_NATIVE_READY)goto refused;
 /* Animation samples are prepared against candidate-only nodes before publication.
  * Time-driven animations run in LIVE mode only; scroll-driven animations are deterministic
  * functions of scroll offsets and evaluate in both AT_REST and LIVE modes. */
 status=prepare_animations(candidate,*out,r,&local_report,e);
 if(status!=LP_NATIVE_READY)goto refused;
 status=prepare_motion_paths(candidate,*out,r,e);
 if(status!=LP_NATIVE_READY)goto refused;
 status=prepare_visuals(candidate,*out,r,e);
 if(status!=LP_NATIVE_READY)goto refused;
 status=prepare_flips(candidate,*out,r,e);
 if(status!=LP_NATIVE_READY)goto refused;
 if (pending_vt) {
  bool vt_finished = false;
  status = lp_vt_project_and_sample(candidate, pending_vt, r, &vt_finished, e);
  lp_vt_release(pending_vt);
  pending_vt = NULL;
  if (status != LP_NATIVE_READY) goto refused;
  /* If transition had 0ms duration (e.g. prefers-reduced-motion: reduce), rebuild clean final state without :active-view-transition. */
  if (vt_finished && candidate->sheet->sheet.has_view_transition_rules) {
   lp_styled_doc_free(&candidate->doc);
   lp_styled_doc_init(&candidate->doc);
   status=lp_styled_doc_build_checked_ex(&candidate->doc,&candidate->mirror,&candidate->sheet->sheet,
    candidate->measurer,r->viewport,r->interaction,r->scrolls,r->scroll_count,
    NULL,0,NULL,NULL,r->reject_unresolved_css,NULL,e);
   if(status!=LP_NATIVE_READY)goto refused;
   for(size_t i=0;i<r->selection_count;i++){
    lp_styled_doc_set_selection(&candidate->doc,r->selections[i].node_id,r->selections[i].start,r->selections[i].end);
   }
   status=prepare_mounts(candidate,r,e);
   if(status!=LP_NATIVE_READY)goto refused;
   status=prepare_paint_facts(candidate,e);
   if(status!=LP_NATIVE_READY)goto refused;
   status=prepare_visuals(candidate,*out,r,e);
   if(status!=LP_NATIVE_READY)goto refused;
  }
 }
 lp_styled_doc_clear_html_vt_types(&candidate->doc);
 uint64_t t_sl_end=lp_now_ns();
 uint64_t sl_elapsed=(t_sl_end>=t_sl_start)?(t_sl_end-t_sl_start):0;
 if(engine->fast_path_enabled) {
  frame_index_fastpath_nodes(candidate);
  frame_cache_store(&engine->cache,candidate,r,local_report);
 } else {
  engine->cache.valid=false;
 }
 engine->stats.frames_total++;
 engine->stats.full_rebuilds++;
 engine->stats.clone_ns+=clone_elapsed;
 engine->stats.style_layout_ns+=sl_elapsed;
 if(report)*report=local_report;
 LpNativeFrame *old=*out;*out=candidate;lp_native_frame_release(old);
 if(e)*e=(LpNativeError){.status=LP_NATIVE_READY,.node_id=-1};
 return finish_build(engine,LP_NATIVE_READY);
refused:
 if(report)*report=local_report;
 lp_vt_release(pending_vt);
 lp_native_frame_release(candidate);return finish_build(engine,status);
}
const LpLayoutNode *lp_native_frame_root(const LpNativeFrame *n){return n?n->doc.root:NULL;}
const LpStyledDocument *lp_native_frame_document(const LpNativeFrame *n){return n?&n->doc:NULL;}
const LpLayoutNode *lp_native_frame_find(const LpNativeFrame *n,int64_t id){return n?lp_styled_doc_find_by_id(&n->doc,id):NULL;}
const LpLayoutNode *lp_native_frame_hit_test(const LpNativeFrame *n,float x,float y,bool interactive){return n&&isfinite(x)&&isfinite(y)?lp_styled_doc_hit_test(&n->doc,x,y,interactive):NULL;}
const LpViewMirror *lp_native_frame_mirror(const LpNativeFrame *n){return n?&n->mirror:NULL;}
uint32_t lp_native_frame_generation(const LpNativeFrame *n){return n?n->mirror.generation:0;}
bool lp_native_frame_epoch(const LpNativeFrame *n,LpEpoch *out){if(!n||!out)return false;*out=n->epoch;return true;}
const LpScrollState *lp_native_frame_scrolls(const LpNativeFrame *n,size_t *count){if(count)*count=n?n->doc.scroll_count:0;return n?n->doc.scrolls:NULL;}

bool lp_native_frame_animations_running(const LpNativeFrame *n){return n&&n->animations_running;}
bool lp_native_frame_view_transition_active(const LpNativeFrame *n){return n&&n->vt!=NULL;}
bool lp_native_frame_view_transition_skipped(const LpNativeFrame *n){return n&&n->vt_skipped;}

LpNativeStatus lp_native_frame_canvas(const LpNativeFrame *frame,LpNativeCanvasView *inout) {
 if(!frame||!inout)return LP_NATIVE_INVALID_INPUT;
 const LpLayoutNode *html=lp_native_frame_find(frame,-2),*body=lp_native_frame_find(frame,-3);
 if(!html||!body||html->style.tag_kind!=LP_TAG_KIND_HTML||body->style.tag_kind!=LP_TAG_KIND_BODY||
    body->dom_parent!=html)return LP_NATIVE_INVALID_INPUT;
 LpNativeCanvasView view={.positioning_box=html,.suppress_html_background=true};
 const LpLayoutNode *source=html;
 if(!(html->visual.background_color>>24)&&!html->style.has_gradient) {
  source=body;view.suppress_body_background=true;
 }
 if(lp_layout_used_display(html)!=LP_DISP_NONE&&lp_layout_used_display(source)!=LP_DISP_NONE) {
  view.source=source;view.background_color=source->visual.background_color;
 }
 *inout=view;return LP_NATIVE_READY;
}
