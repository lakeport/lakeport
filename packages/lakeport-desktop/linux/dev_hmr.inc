/* All calls occur on the host's UI/semantic thread. Superseded and rejected
 * HMR modules are reclaimed via lp_dev_module_unload (dlclose) after their
 * runtime handle is disposed/released so 100+ hot reloads stay flat in RSS
 * and open library handle count. */
static LpDevModule dev_active_module;
static bool dev_active_module_loaded;
static size_t dev_active_module_count;
static size_t dev_unloaded_module_count;

static void host_dev_unload_active_module(void) {
 if (dev_active_module_loaded) {
  lp_dev_module_unload(&dev_active_module);
  dev_active_module_loaded = false;
  if (dev_active_module_count > 0) dev_active_module_count--;
  dev_unloaded_module_count++;
 }
}

static bool host_has_native_views(const LpViewMirror *mirror){
 for(size_t i=0;i<mirror->bucket_cap;i++){
  const LpMirrorNode *n=mirror->buckets[i];
  if(n&&n->element&&lp_element_attr(n->element,"viewType"))return true;
 }
 return false;
}

static const char *host_hmr_node_key(const LpMirrorNode *n) {
 if (!n) return NULL;
 if (n->element) {
  const LpElementValue *lc = lp_element_value_at(lp_element_value_at(n->element, 10), 2);
  LpElementString ks = {0};
  if (lp_element_value_string(lp_element_value_at(lc, 0), &ks) &&
      ks.data && ks.length > 0 && !memchr(ks.data, '\0', ks.length)) {
   return (const char *)ks.data;
  }
  const char *k = lp_element_attr(n->element, "id");
  if (k && *k) return k;
  if (n->style) {
   k = lp_node_style_attr(n->style, "key");
   if (k && *k) return k;
  }
  k = lp_element_attr(n->element, "name");
  if (k && *k) return k;
  k = lp_element_attr(n->element, "aria-label");
  if (k && *k) return k;
 }
 if (n->label && *n->label) return n->label;
 return NULL;
}

static size_t host_hmr_count_key(const LpViewMirror *mirror, const char *key) {
 if (!mirror || !key || !*key) return 0;
 size_t count = 0;
 for (size_t i = 0; i < mirror->bucket_cap; i++) {
  const LpMirrorNode *n = mirror->buckets[i];
  if (!n) continue;
  const char *nk = host_hmr_node_key(n);
  if (nk && strcmp(nk, key) == 0) count++;
 }
 return count;
}

static const LpMirrorNode *host_hmr_find_unique_by_key(const LpViewMirror *mirror, const char *key) {
 if (!mirror || !key || !*key) return NULL;
 const LpMirrorNode *hit = NULL;
 for (size_t i = 0; i < mirror->bucket_cap; i++) {
  const LpMirrorNode *n = mirror->buckets[i];
  if (!n) continue;
  const char *nk = host_hmr_node_key(n);
  if (nk && strcmp(nk, key) == 0) {
   if (hit) return NULL;
   hit = n;
  }
 }
 return hit;
}

static int64_t host_hmr_resolve_node(const LpViewMirror *old_mirror, const LpViewMirror *new_mirror, int64_t old_id) {
 if (old_id < 0 || !old_mirror || !new_mirror) return -1;
 const LpMirrorNode *old_node = lp_mirror_get(old_mirror, (uint32_t)old_id);
 if (!old_node) return -1;
 const char *old_key = host_hmr_node_key(old_node);
 if (old_key) {
  int64_t hit = -1;
  for (size_t i = 0; i < new_mirror->bucket_cap; i++) {
   const LpMirrorNode *cand = new_mirror->buckets[i];
   if (!cand || cand->kind != old_node->kind) continue;
   const char *cand_key = host_hmr_node_key(cand);
   if (cand_key && strcmp(cand_key, old_key) == 0) {
    if (hit >= 0) return -1;
    hit = (int64_t)cand->id;
   }
  }
  return hit;
 }
 const LpMirrorNode *same_id = lp_mirror_get(new_mirror, (uint32_t)old_id);
 if (same_id && same_id->kind == old_node->kind && !host_hmr_node_key(same_id)) return (int64_t)same_id->id;
 return -1;
}

static size_t host_hmr_clamp_utf8_offset(const char *s, size_t offset) {
 if (!s) return 0;
 size_t len = strlen(s);
 if (offset >= len) return len;
 while (offset > 0 && (((unsigned char)s[offset]) & 0xC0u) == 0x80u) offset--;
 return offset;
}

static size_t host_hmr_char_to_utf8_byte(const char *s, int char_offset) {
 if (!s || char_offset <= 0) return 0;
 glong chars = g_utf8_strlen(s, -1);
 if (chars <= 0) return 0;
 if ((glong)char_offset >= chars) return strlen(s);
 const char *p = g_utf8_offset_to_pointer(s, (glong)char_offset);
 return (size_t)(p - s);
}

static int host_hmr_utf8_byte_to_char(const char *s, size_t byte_offset) {
 if (!s) return 0;
 size_t clamped = host_hmr_clamp_utf8_offset(s, byte_offset);
 glong c = g_utf8_pointer_to_offset(s, s + clamped);
 if (c < 0) return 0;
 if (c > G_MAXINT) return G_MAXINT;
 return (int)c;
}

static bool host_hmr_input_is_multiline(const LpMirrorNode *mn) {
 if (!mn) return false;
 if (mn->element) {
  const LpElementValue *content = lp_element_value_at(mn->element, 0);
  uint32_t mode_tag = 0;
  if (lp_element_value_tag(lp_element_value_at(content, 4), &mode_tag)) {
   return mode_tag != 0u;
  }
 }
 return mn->style && ((mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 ||
                      mn->style->tag_kind == LP_TAG_KIND_TEXTAREA);
}

static const char *host_hmr_input_type_str(const LpMirrorNode *mn) {
 const char *t = (mn && mn->element) ? lp_element_attr(mn->element, "type") : NULL;
 if ((!t || !*t) && mn && mn->style) t = lp_node_style_attr(mn->style, "type");
 return (t && *t) ? t : "text";
}

typedef struct {
 uint32_t old_id;
 int64_t  target_id;
 char    *key;
 char    *input_type;
 char    *text;
 size_t   text_len;
 size_t   cursor_utf8;
 size_t   anchor_utf8;
 bool     multiline;
 bool     is_password;
 bool     focused;
} HostHmrInputDraft;

typedef struct {
 uint32_t old_id;
 int64_t  new_id;
 bool     has_sel;
 int      sel_start;
 int      sel_end;
 int      pos;
} HostHmrInputSlotMap;

static void host_hmr_free_drafts(HostHmrInputDraft *drafts, size_t count) {
 if (!drafts) return;
 for (size_t i = 0; i < count; i++) {
  if (drafts[i].text) {
   if (drafts[i].is_password) {
    lp_password_secure_zero(drafts[i].text, drafts[i].text_len);
   }
   free(drafts[i].text);
  }
  free(drafts[i].key);
  free(drafts[i].input_type);
 }
 free(drafts);
}

static bool host_hmr_validate_live_native_views(const HostApp *app, char *error, size_t cap) {
 for (size_t i = 0; i < app->mirror.bucket_cap; i++) {
  const LpMirrorNode *mn = app->mirror.buckets[i];
  if (!mn || !mn->element) continue;
  const char *vt = lp_element_attr(mn->element, "viewType");
  if (!vt) continue;
  if (!*vt || !lp_element_native_properties(mn->element)) {
   snprintf(error, cap, "HMR refused: invalid live native-view properties");
   return false;
  }
  const char *key = host_hmr_node_key(mn);
  if (!key || !*key || host_hmr_count_key(&app->mirror, key) != 1) {
   snprintf(error, cap, "HMR refused: mounted native-view requires a unique key");
   return false;
  }
 }
 for (size_t i = 0; i < app->native_view_count; i++) {
  const HostNativeViewInst *inst = &app->native_views[i];
  const LpMirrorNode *mn = inst->node_id >= 0
   ? lp_mirror_get(&app->mirror, (uint32_t)inst->node_id)
   : NULL;
  const char *vt = (mn && mn->element) ? lp_element_attr(mn->element, "viewType") : NULL;
  const char *key = host_hmr_node_key(mn);
  if (!mn || !vt || !inst->view_type || strcmp(vt, inst->view_type) != 0 ||
      !key || !*key || host_hmr_count_key(&app->mirror, key) != 1) {
   snprintf(error, cap, "HMR refused: mounted native-view lost unique keyed identity");
   return false;
  }
 }
 return true;
}

static bool host_hmr_stage_native_views(const HostApp *app, const LpViewMirror *next_mirror,
                                        HostNativeViewInst **out_staged, char *error, size_t cap) {
 *out_staged = NULL;
 for (size_t i = 0; i < app->mirror.bucket_cap; i++) {
  const LpMirrorNode *old_mn = app->mirror.buckets[i];
  if (!old_mn || !old_mn->element) continue;
  const char *old_vt = lp_element_attr(old_mn->element, "viewType");
  if (!old_vt) continue;
  const char *key = host_hmr_node_key(old_mn);
  if (!key || !*key) {
   snprintf(error, cap, "HMR native-view handoff refused: missing key");
   return false;
  }
  const LpMirrorNode *cand = host_hmr_find_unique_by_key(next_mirror, key);
  if (!cand || !cand->element) {
   snprintf(error, cap, "HMR native-view handoff refused: '%s' removed or ambiguous", key);
   return false;
  }
  const char *cand_vt = lp_element_attr(cand->element, "viewType");
  if (!cand_vt || strcmp(old_vt, cand_vt) != 0 || !lp_element_native_properties(cand->element)) {
   snprintf(error, cap, "HMR native-view handoff refused: '%s' changed viewType or kind", key);
   return false;
  }
 }
 for (size_t i = 0; i < next_mirror->bucket_cap; i++) {
  const LpMirrorNode *cand = next_mirror->buckets[i];
  if (!cand || !cand->element) continue;
  const char *vt = lp_element_attr(cand->element, "viewType");
  if (!vt) continue;
  if (!*vt || !lp_element_native_properties(cand->element)) {
   snprintf(error, cap, "HMR native-view handoff refused: invalid candidate native-view");
   return false;
  }
  const char *key = host_hmr_node_key(cand);
  if (!key || !*key || host_hmr_count_key(next_mirror, key) != 1) {
   snprintf(error, cap, "HMR native-view handoff refused: candidate native-view requires a unique key");
   return false;
  }
 }
 if (app->native_view_count == 0) return true;
 HostNativeViewInst *staged = calloc(app->native_view_count, sizeof(*staged));
 if (!staged) {
  snprintf(error, cap, "HMR native-view staging allocation failed");
  return false;
 }
 for (size_t i = 0; i < app->native_view_count; i++) {
  const LpMirrorNode *old_mn = lp_mirror_get(&app->mirror, (uint32_t)app->native_views[i].node_id);
  const char *key = host_hmr_node_key(old_mn);
  const LpMirrorNode *cand = host_hmr_find_unique_by_key(next_mirror, key);
  if (!cand) {
   free(staged);
   snprintf(error, cap, "HMR native-view handoff refused: '%s' missing in candidate", key ? key : "");
   return false;
  }
  for (size_t j = 0; j < i; j++) {
   if (staged[j].node_id == (int64_t)cand->id) {
    free(staged);
    snprintf(error, cap, "HMR native-view handoff refused: duplicate target node");
    return false;
   }
  }
  staged[i] = app->native_views[i];
  staged[i].node_id = (int64_t)cand->id;
 }
 *out_staged = staged;
 return true;
}

static bool host_hmr_capture_drafts(HostApp *app, HostHmrInputDraft **out_drafts,
                                    size_t *out_count, char *error, size_t cap) {
 *out_drafts = NULL;
 *out_count = 0;
 HostHmrInputDraft *list = NULL;
 size_t count = 0, list_cap = 0;

 for (size_t i = 0; i < app->mirror.bucket_cap; i++) {
  const LpMirrorNode *mn = app->mirror.buckets[i];
  if (!mn || mn->kind != LP_NODE_INPUT) continue;

  LpElementString committed = {0};
  if (mn->element) {
   const LpElementValue *content = lp_element_value_at(mn->element, 0);
   lp_element_value_string(lp_element_value_at(content, 1), &committed);
  }
  const char *comm_ptr = committed.data ? (const char *)committed.data : "";
  size_t comm_len = committed.data ? committed.length : 0;

  bool multiline = host_hmr_input_is_multiline(mn);
  bool is_pw = !multiline && host_input_is_password(mn);
  char *owned_gtk_text = NULL;
  const char *live = mn->value ? mn->value : "";
  size_t cursor_utf8 = 0, anchor_utf8 = 0;

  if (host_native_input_is_mounted(app, (int64_t)mn->id)) {
   HostNativeInputInst *inst = host_native_input_find(app, (int64_t)mn->id);
   if (inst && inst->editor) {
    if (inst->multiline) {
     GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(inst->editor));
     GtkTextIter s_it, e_it, ins_it, bnd_it;
     gtk_text_buffer_get_bounds(buf, &s_it, &e_it);
     owned_gtk_text = gtk_text_buffer_get_text(buf, &s_it, &e_it, FALSE);
     live = owned_gtk_text ? owned_gtk_text : "";
     gtk_text_buffer_get_iter_at_mark(buf, &ins_it, gtk_text_buffer_get_insert(buf));
     gtk_text_buffer_get_iter_at_mark(buf, &bnd_it, gtk_text_buffer_get_selection_bound(buf));
     cursor_utf8 = host_hmr_char_to_utf8_byte(live, gtk_text_iter_get_offset(&ins_it));
     anchor_utf8 = host_hmr_char_to_utf8_byte(live, gtk_text_iter_get_offset(&bnd_it));
    } else if (inst->is_password && LP_IS_PASSWORD_SURFACE(inst->editor)) {
     LpPasswordSurface *pw = LP_PASSWORD_SURFACE(inst->editor);
     live = lp_password_surface_get_text_utf8(pw);
     if (!live) live = "";
     cursor_utf8 = host_hmr_char_to_utf8_byte(live, (int)pw->caret);
     anchor_utf8 = host_hmr_char_to_utf8_byte(live, (int)pw->sel_bound);
    } else {
     live = gtk_editable_get_text(GTK_EDITABLE(inst->editor));
     if (!live) live = "";
     int sel_s = 0, sel_e = 0;
     if (gtk_editable_get_selection_bounds(GTK_EDITABLE(inst->editor), &sel_s, &sel_e)) {
      size_t sb = host_hmr_char_to_utf8_byte(live, sel_s);
      size_t eb = host_hmr_char_to_utf8_byte(live, sel_e);
      if (app->edit_cursor_init && app->edit_node_id == (int64_t)mn->id &&
          app->edit_cursor == sb && app->edit_anchor == eb) {
       cursor_utf8 = sb;
       anchor_utf8 = eb;
      } else {
       anchor_utf8 = sb;
       cursor_utf8 = eb;
      }
     } else {
      int pos = gtk_editable_get_position(GTK_EDITABLE(inst->editor));
      cursor_utf8 = anchor_utf8 = host_hmr_char_to_utf8_byte(live, pos);
     }
    }
   }
  } else {
   if (app->edit_cursor_init && app->edit_node_id == (int64_t)mn->id) {
    cursor_utf8 = host_hmr_clamp_utf8_offset(live, app->edit_cursor);
    anchor_utf8 = host_hmr_clamp_utf8_offset(live, app->edit_anchor);
   } else {
    cursor_utf8 = anchor_utf8 = strlen(live);
   }
  }

  size_t live_len = strlen(live);
  bool is_draft = (live_len != comm_len) || (live_len > 0 && memcmp(live, comm_ptr, live_len) != 0);
  if (!is_draft) {
   g_free(owned_gtk_text);
   continue;
  }

  if (!mn->enabled || host_input_is_readonly(mn) || !host_input_is_text_control(mn)) {
   g_free(owned_gtk_text);
   host_hmr_free_drafts(list, count);
   snprintf(error, cap, "HMR refused: unmigrated draft on disabled, readOnly, or non-text input");
   return false;
  }
  const char *key = host_hmr_node_key(mn);
  if (!key || !*key || host_hmr_count_key(&app->mirror, key) != 1) {
   g_free(owned_gtk_text);
   host_hmr_free_drafts(list, count);
   snprintf(error, cap, "HMR refused: active input draft requires a unique key");
   return false;
  }

  if (count == list_cap) {
   size_t nc = list_cap ? list_cap * 2 : 4;
   HostHmrInputDraft * grown = realloc(list, nc * sizeof(*grown));
   if (!grown) {
    g_free(owned_gtk_text);
    host_hmr_free_drafts(list, count);
    snprintf(error, cap, "HMR draft snapshot allocation failed");
    return false;
   }
   list = grown;
   list_cap = nc;
  }

  char *key_copy = strdup(key);
  char *type_copy = strdup(host_hmr_input_type_str(mn));
  char *text_copy = malloc(live_len + 1);
  if (text_copy) {
   if (live_len > 0) memcpy(text_copy, live, live_len);
   text_copy[live_len] = '\0';
  }
  g_free(owned_gtk_text);
  if (!key_copy || !type_copy || !text_copy) {
   if (text_copy && is_pw) lp_password_secure_zero(text_copy, live_len);
   free(key_copy);
   free(type_copy);
   free(text_copy);
   host_hmr_free_drafts(list, count);
   snprintf(error, cap, "HMR draft copy allocation failed");
   return false;
  }

  list[count++] = (HostHmrInputDraft){
   .old_id = mn->id,
   .target_id = -1,
   .key = key_copy,
   .input_type = type_copy,
   .text = text_copy,
   .text_len = live_len,
   .cursor_utf8 = host_hmr_clamp_utf8_offset(text_copy, cursor_utf8),
   .anchor_utf8 = host_hmr_clamp_utf8_offset(text_copy, anchor_utf8),
   .multiline = multiline,
   .is_password = is_pw,
   .focused = (app->inter.focus_id == (int64_t)mn->id),
  };
 }

 *out_drafts = list;
 *out_count = count;
 return true;
}

static bool host_hmr_stage_drafts(HostApp *next, HostHmrInputDraft *drafts,
                                  size_t draft_count, char *error, size_t cap) {
 for (size_t i = 0; i < draft_count; i++) {
  HostHmrInputDraft *d = &drafts[i];
  const LpMirrorNode *cand = host_hmr_find_unique_by_key(&next->mirror, d->key);
  if (!cand) {
   snprintf(error, cap, "HMR input draft handoff refused: '%s' missing or ambiguous in candidate", d->key);
   return false;
  }
  for (size_t j = 0; j < i; j++) {
   if (drafts[j].target_id == (int64_t)cand->id) {
    snprintf(error, cap, "HMR input draft handoff refused: duplicate target for '%s'", d->key);
    return false;
   }
  }
  if (cand->kind != LP_NODE_INPUT || !cand->enabled || host_input_is_readonly(cand) ||
      !host_input_is_text_control(cand) ||
      host_hmr_input_is_multiline(cand) != d->multiline ||
      strcasecmp(host_hmr_input_type_str(cand), d->input_type) != 0) {
   snprintf(error, cap, "HMR input draft handoff refused: '%s' changed kind, type, or editability", d->key);
   return false;
  }

  uint32_t target_id = cand->id;
  bool sent = host_send_input(next, target_id, d->text);
  if (!sent || next->terminal || next->phase != LP_PHASE_IDLE ||
      next->readiness != LP_READY_ACCEPT_EXTERNAL) {
   snprintf(error, cap, "HMR input draft handoff refused: candidate rejected draft for '%s'", d->key);
   return false;
  }
  const LpMirrorNode *after = lp_mirror_get(&next->mirror, target_id);
  if (!after || !host_hmr_node_key(after) || strcmp(host_hmr_node_key(after), d->key) != 0) {
   after = host_hmr_find_unique_by_key(&next->mirror, d->key);
  }
  if (!after || after->kind != LP_NODE_INPUT || !after->enabled || host_input_is_readonly(after) ||
      host_hmr_input_is_multiline(after) != d->multiline ||
      strcasecmp(host_hmr_input_type_str(after), d->input_type) != 0 ||
      !after->value || strlen(after->value) != d->text_len ||
      memcmp(after->value, d->text, d->text_len) != 0) {
   snprintf(error, cap, "HMR input draft handoff refused: candidate altered or dropped draft for '%s'", d->key);
   return false;
  }
  d->target_id = (int64_t)after->id;
 }
 return true;
}

static HostHmrInputSlotMap *host_hmr_prepare_input_slot_map(HostApp *app, const LpViewMirror *next_mirror) {
 if (!app || app->cfg.headless || !app->overlay || app->native_input_count == 0) return NULL;
 HostHmrInputSlotMap *map = calloc(app->native_input_count, sizeof(*map));
 if (!map) return NULL;
 for (size_t i = 0; i < app->native_input_count; i++) {
  HostNativeInputInst *inst = &app->native_inputs[i];
  map[i].old_id = inst->node_id;
  map[i].new_id = -1;
  map[i].pos = -1;
  if (inst->editor) {
   if (inst->multiline) {
    GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(inst->editor));
    GtkTextIter ins_it, bnd_it;
    gtk_text_buffer_get_iter_at_mark(buf, &ins_it, gtk_text_buffer_get_insert(buf));
    gtk_text_buffer_get_iter_at_mark(buf, &bnd_it, gtk_text_buffer_get_selection_bound(buf));
    int ins_c = gtk_text_iter_get_offset(&ins_it);
    int bnd_c = gtk_text_iter_get_offset(&bnd_it);
    if (ins_c != bnd_c) {
     map[i].has_sel = true;
     map[i].sel_start = bnd_c;
     map[i].sel_end = ins_c;
    } else {
     map[i].pos = ins_c;
    }
   } else if (inst->is_password && LP_IS_PASSWORD_SURFACE(inst->editor)) {
    LpPasswordSurface *pw = LP_PASSWORD_SURFACE(inst->editor);
    map[i].pos = lp_password_surface_get_position(pw);
    map[i].has_sel = lp_password_surface_get_selection_bounds(pw, &map[i].sel_start, &map[i].sel_end) ? true : false;
   } else {
    map[i].pos = gtk_editable_get_position(GTK_EDITABLE(inst->editor));
    map[i].has_sel = gtk_editable_get_selection_bounds(GTK_EDITABLE(inst->editor), &map[i].sel_start, &map[i].sel_end) ? true : false;
   }
  }
  int64_t mapped = host_hmr_resolve_node(&app->mirror, next_mirror, (int64_t)inst->node_id);
  if (mapped < 0) continue;
  const LpMirrorNode *cand = lp_mirror_get(next_mirror, (uint32_t)mapped);
  if (!cand || cand->kind != LP_NODE_INPUT || !host_input_is_text_control(cand)) continue;
  bool cand_ml = host_hmr_input_is_multiline(cand);
  bool cand_pw = !cand_ml && host_input_is_password(cand);
  if (cand_ml != inst->multiline || cand_pw != inst->is_password) continue;
  bool dup = false;
  for (size_t j = 0; j < i; j++) {
   if (map[j].new_id == mapped) { dup = true; break; }
  }
  if (!dup) map[i].new_id = mapped;
 }
 return map;
}

static void host_hmr_rebind_input_slots(HostApp *app, const HostHmrInputSlotMap *map, size_t map_count) {
 if (!app || !map || app->cfg.headless || !app->overlay) return;
 size_t limit = map_count < app->native_input_count ? map_count : app->native_input_count;
 for (size_t i = 0; i < limit; i++) {
  if (map[i].new_id < 0) continue;
  HostNativeInputInst *inst = &app->native_inputs[i];
  if (inst->node_id != map[i].old_id) continue;
  uint32_t next_id = (uint32_t)map[i].new_id;
  if (inst->node_id == next_id) continue;
  if (inst->css_provider && inst->editor) {
   char old_cls[48], new_cls[48];
   snprintf(old_cls, sizeof(old_cls), "lp-native-input-%u", inst->node_id);
   snprintf(new_cls, sizeof(new_cls), "lp-native-input-%u", next_id);
   gtk_widget_remove_css_class(inst->editor, old_cls);
   gtk_widget_add_css_class(inst->editor, new_cls);
   if (inst->container && inst->container != inst->editor) {
    gtk_widget_remove_css_class(inst->container, old_cls);
    gtk_widget_add_css_class(inst->container, new_cls);
   }
   inst->style_hash = 0;
  }
  inst->node_id = next_id;
  if (inst->editor) {
   g_object_set_data(G_OBJECT(inst->editor), "lp-node-id", GUINT_TO_POINTER(next_id));
   if (inst->multiline) {
    GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(inst->editor));
    if (buf) g_object_set_data(G_OBJECT(buf), "lp-node-id", GUINT_TO_POINTER(next_id));
   }
  }
 }
}

static void host_hmr_apply_editor_selection_chars(HostNativeInputInst *inst, int anchor_c, int cursor_c) {
 if (!inst || !inst->editor) return;
 bool prev_sync = inst->syncing;
 inst->syncing = true;
 if (inst->multiline) {
  GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(inst->editor));
  if (buf) {
   int total = gtk_text_buffer_get_char_count(buf);
   int a = anchor_c < 0 ? 0 : (anchor_c > total ? total : anchor_c);
   int c = cursor_c < 0 ? 0 : (cursor_c > total ? total : cursor_c);
   GtkTextIter ins_it, bnd_it;
   gtk_text_buffer_get_iter_at_offset(buf, &ins_it, c);
   gtk_text_buffer_get_iter_at_offset(buf, &bnd_it, a);
   gtk_text_buffer_select_range(buf, &ins_it, &bnd_it);
  }
 } else if (inst->is_password && LP_IS_PASSWORD_SURFACE(inst->editor)) {
  LpPasswordSurface *pw = LP_PASSWORD_SURFACE(inst->editor);
  int total = (int)pw->char_len;
  int a = anchor_c < 0 ? 0 : (anchor_c > total ? total : anchor_c);
  int c = cursor_c < 0 ? 0 : (cursor_c > total ? total : cursor_c);
  if (a != c) {
   int lo = a < c ? a : c;
   int hi = a < c ? c : a;
   lp_password_surface_select_region(pw, lo, hi);
  } else {
   lp_password_surface_set_position(pw, c);
  }
 } else {
  const char *t = gtk_editable_get_text(GTK_EDITABLE(inst->editor));
  int total = t ? (int)g_utf8_strlen(t, -1) : 0;
  int a = anchor_c < 0 ? 0 : (anchor_c > total ? total : anchor_c);
  int c = cursor_c < 0 ? 0 : (cursor_c > total ? total : cursor_c);
  if (a != c) {
   int lo = a < c ? a : c;
   int hi = a < c ? c : a;
   gtk_editable_select_region(GTK_EDITABLE(inst->editor), lo, hi);
  } else {
   gtk_editable_set_position(GTK_EDITABLE(inst->editor), c);
  }
 }
 inst->syncing = prev_sync;
}

static void host_hmr_restore_gtk_input_state(HostApp *app,
                                             const HostHmrInputSlotMap *slot_map, size_t slot_count,
                                             const HostHmrInputDraft *drafts, size_t draft_count) {
 if (!app || app->cfg.headless || !app->overlay) return;
 if (app->inter.focus_id >= 0) {
  HostNativeInputInst *f_inst = host_native_input_find(app, app->inter.focus_id);
  if (f_inst && f_inst->editor && f_inst->enabled && !gtk_widget_has_focus(f_inst->editor)) {
   host_native_input_focus_node(app, app->inter.focus_id);
  }
 }
 for (int pass = 0; pass < 2; pass++) {
  bool want_focused = (pass == 1);
  if (slot_map) {
   for (size_t i = 0; i < slot_count; i++) {
    if (slot_map[i].new_id < 0) continue;
    if ((slot_map[i].new_id == app->inter.focus_id) != want_focused) continue;
    bool handled_by_draft = false;
    for (size_t d = 0; d < draft_count; d++) {
     if (drafts[d].target_id == slot_map[i].new_id) { handled_by_draft = true; break; }
    }
    if (handled_by_draft) continue;
    HostNativeInputInst *inst = host_native_input_find(app, slot_map[i].new_id);
    if (!inst) continue;
    if (slot_map[i].has_sel) {
     host_hmr_apply_editor_selection_chars(inst, slot_map[i].sel_start, slot_map[i].sel_end);
    } else if (slot_map[i].pos >= 0) {
     host_hmr_apply_editor_selection_chars(inst, slot_map[i].pos, slot_map[i].pos);
    }
   }
  }
  for (size_t d = 0; d < draft_count; d++) {
   if (drafts[d].target_id < 0) continue;
   if ((drafts[d].target_id == app->inter.focus_id) != want_focused) continue;
   HostNativeInputInst *inst = host_native_input_find(app, drafts[d].target_id);
   if (!inst) continue;
   const LpMirrorNode *mn = lp_mirror_get(&app->mirror, (uint32_t)drafts[d].target_id);
   const char *val = (mn && mn->value) ? mn->value : "";
   int anchor_c = host_hmr_utf8_byte_to_char(val, drafts[d].anchor_utf8);
   int cursor_c = host_hmr_utf8_byte_to_char(val, drafts[d].cursor_utf8);
   host_hmr_apply_editor_selection_chars(inst, anchor_c, cursor_c);
  }
 }
}

static void host_cancel_generation_effects(HostApp *app) {
 host_cancel_work_timers(app);
 app->pending_timer_count = 0;
 native_http_cleanup(app);
 native_ws_cleanup(app);
 for (size_t i = 0; i < app->queued_effect_count; i++) {
  lp_effect_req_free(&app->queued_effects[i]);
 }
 app->queued_effect_count = 0;
}

static bool host_hmr_ime_active(const HostApp *app) {
 return app && (app->ime_composing || (app->ime_preedit && *app->ime_preedit) ||
                host_native_input_ime_active(app));
}

static bool host_admit_module_styled(HostApp *app,const char *path,LpNativeStylesheet *candidate_styles,char *error,size_t cap){
#define HMR_REFUSE(message) do{snprintf(error,cap,"%s",message);return false;}while(0)
 if(app->terminal||app->read_frame||app->phase!=LP_PHASE_IDLE||app->readiness!=LP_READY_ACCEPT_EXTERNAL)
  HMR_REFUSE("live generation is not idle");
 if(host_hmr_ime_active(app))
  HMR_REFUSE("HMR deferred: active IME composition in progress");
 if(app->epoch.reload==UINT32_MAX)HMR_REFUSE("reload epoch exhausted");
 const LpDevRuntimeApi *old=host_api(app);
 if(!old->hmr_save)HMR_REFUSE("live root has no checkpoint API");
 if(!host_hmr_validate_live_native_views(app,error,cap))return false;
 HostHmrInputDraft *drafts=NULL;
 size_t draft_count=0;
 if(!host_hmr_capture_drafts(app,&drafts,&draft_count,error,cap))return false;
 int32_t n=old->hmr_save(app->runtime_handle);
 if(n<0){host_hmr_free_drafts(drafts,draft_count);HMR_REFUSE("live checkpoint refused");}
 uint8_t *checkpoint=malloc(n?(size_t)n:1);
 if(!checkpoint){host_hmr_free_drafts(drafts,draft_count);HMR_REFUSE("checkpoint allocation refused");}
 if(n)memcpy(checkpoint,(const void *)old->in_buf(app->runtime_handle),(size_t)n);
 LpDevModule module={0};
 if(!lp_dev_module_load(path,&module,error,cap)){free(checkpoint);host_hmr_free_drafts(drafts,draft_count);return false;}
 HostApp next={0};next.runtime=module.api;next.dev_staging=true;
 next.cfg=app->cfg;next.engine=app->engine;next.measurer=app->measurer;
 next.epoch=app->epoch;next.epoch.reload++;
 next.pub_cap=app->pub_cap;next.held_cap=app->held_cap;
 next.vp=app->vp;next.inter=(LpInteractionState){-1,-1,-1,-1,-1,NULL,0,0};
 next.clock_origin_ms=app->clock_origin_ms;
 lp_mirror_init(&next.mirror);
 next.runtime_handle=module.api->open();
 bool ready=next.runtime_handle&&module.api->reserve(next.runtime_handle,(uint32_t)n>65536?(uint32_t)n:65536,next.pub_cap,next.held_cap)==LP_OK&&
  module.api->init(next.runtime_handle)==LP_OK;
 if(ready){
  if(n)memcpy((void *)module.api->in_buf(next.runtime_handle),checkpoint,(size_t)n);
  ready=module.api->hmr_restore(next.runtime_handle,(uint32_t)n,next.epoch.reload)==LP_OK;
 }
 free(checkpoint);
 if(ready && candidate_styles){
  ready=lp_native_stylesheet_retain(candidate_styles);
  if(ready)next.styles=candidate_styles;
 } else if(ready){
  char *dir=g_path_get_dirname(path),*style_path=g_build_filename(dir,"bundle.lpcss",NULL);
  size_t length=0;uint8_t *bytes=read_entire_file(style_path,&length);
  LpNativeError style_error={0};
  ready=bytes&&lp_native_stylesheet_parse(bytes,length,&next.styles,&style_error)==LP_NATIVE_READY;
  free(bytes);g_free(dir);g_free(style_path);
 }
 char stage_err[220]={0};
 if(ready)ready=host_send_initialize(&next)&&!next.terminal&&
  next.phase==LP_PHASE_IDLE&&next.readiness==LP_READY_ACCEPT_EXTERNAL;
 if(ready && draft_count>0){
  ready=host_hmr_stage_drafts(&next,drafts,draft_count,stage_err,sizeof(stage_err));
 }
 HostNativeViewInst *staged_native_views=NULL;
 if(ready){
  ready=host_hmr_stage_native_views(app,&next.mirror,&staged_native_views,stage_err,sizeof(stage_err));
  if(ready && staged_native_views){
   next.native_views=staged_native_views;
   next.native_view_count=app->native_view_count;
  }
 }
 /* Preserve focus, hover, and keyed scroll container offsets before first frame build. */
 LpScrollState *preserved_scrolls=NULL;
 size_t preserved_scroll_count=0;
 if(ready){
  next.inter.focus_id=host_hmr_resolve_node(&app->mirror,&next.mirror,app->inter.focus_id);
  next.inter.hover_id=host_hmr_resolve_node(&app->mirror,&next.mirror,app->inter.hover_id);
  if(app->input_scroll_count>0){
   preserved_scrolls=malloc(app->input_scroll_count*sizeof(*preserved_scrolls));
   if(!preserved_scrolls){
    ready=false;
   } else {
    for(size_t i=0;i<app->input_scroll_count;i++){
     int64_t mapped=host_hmr_resolve_node(&app->mirror,&next.mirror,app->input_scrolls[i].node_id);
     if(mapped<0)continue;
     bool dup=false;
     for(size_t j=0;j<preserved_scroll_count;j++){
      if(preserved_scrolls[j].node_id==mapped){
       preserved_scrolls[j].scroll_x=app->input_scrolls[i].scroll_x;
       preserved_scrolls[j].scroll_y=app->input_scrolls[i].scroll_y;
       dup=true;
       break;
      }
     }
     if(!dup){
      preserved_scrolls[preserved_scroll_count++]=(LpScrollState){
       mapped,app->input_scrolls[i].scroll_x,app->input_scrolls[i].scroll_y
      };
     }
    }
    next.input_scrolls=preserved_scrolls;
    next.input_scroll_count=preserved_scroll_count;
   }
  }
 }
 if(ready){host_layout(&next);ready=!next.terminal&&next.frame;}
 size_t slot_map_count=app->native_input_count;
 HostHmrInputSlotMap *slot_map=ready?host_hmr_prepare_input_slot_map(app,&next.mirror):NULL;
 if(!ready){
  if(next.runtime_handle){module.api->dispose(next.runtime_handle);module.api->release(next.runtime_handle);}
  lp_dev_module_unload(&module);
  dev_unloaded_module_count++;
  free(staged_native_views);
  free(slot_map);
  host_hmr_free_drafts(drafts,draft_count);
  free(preserved_scrolls);
  lp_mirror_free(&next.mirror);
  if(next.frame)lp_native_frame_release(next.frame);
  lp_native_stylesheet_release(next.styles);
  for(size_t i=0;i<next.queued_effect_count;i++)lp_effect_req_free(&next.queued_effects[i]);
  free(next.queued_effects);
  const char *detail=stage_err[0]?stage_err:(next.terminal_msg[0]?next.terminal_msg:"migration/init/frame/native-view admission");
  snprintf(error,cap,"candidate refused: %.180s",detail);
  return false;
 }
 /* Cancel old-generation timers/HTTP/WebSockets/queued effects before cutover
  * so stale callbacks can never fire against the new generation. */
 host_cancel_generation_effects(app);
 int64_t next_edit_node=app->edit_cursor_init
  ? host_hmr_resolve_node(&app->mirror,&next.mirror,app->edit_node_id)
  : -1;
 const HostHmrInputDraft *edit_draft=NULL;
 for(size_t d=0;d<draft_count;d++){
  if(next_edit_node>=0 && drafts[d].target_id==next_edit_node){edit_draft=&drafts[d];break;}
  if(next_edit_node<0 && (drafts[d].focused || draft_count==1)){edit_draft=&drafts[d];}
 }
 if(next_edit_node<0 && edit_draft)next_edit_node=edit_draft->target_id;
 /* No effect execution, callback, GTK call or fallible construction is allowed
  * between this cut and complete runtime/mirror/frame adoption. */
 uint32_t old_handle=app->runtime_handle;
 LpViewMirror old_mirror=app->mirror;LpNativeFrame *old_frame=app->frame;
 LpNativeStylesheet *old_styles=app->styles;
 LpScrollState *old_scrolls=app->input_scrolls;
 LpEffectReq *old_effects=app->queued_effects;
 app->runtime=next.runtime;app->runtime_handle=next.runtime_handle;
 app->epoch=next.epoch;app->generation=next.generation;app->next_seq=next.next_seq;
 app->delivery_commit=next.delivery_commit;app->phase=next.phase;app->readiness=next.readiness;
 app->mirror=next.mirror;app->frame=next.frame;app->styles=next.styles;app->inter=next.inter;
 app->input_scrolls=preserved_scrolls;app->input_scroll_count=preserved_scroll_count;
 app->queued_effects=next.queued_effects;app->queued_effect_count=next.queued_effect_count;app->queued_effect_cap=next.queued_effect_cap;
 app->layout_cache.valid=false;
 if(staged_native_views){
  for(size_t i=0;i<app->native_view_count;i++){
   app->native_views[i].node_id=staged_native_views[i].node_id;
   app->native_views[i].props_generation=app->generation^1u;
  }
  free(staged_native_views);
 }
 lp_drag_reset(&app->drag);app->suppress_click=false;
 if(next_edit_node>=0){
  const LpMirrorNode *edit_mn=lp_mirror_get(&app->mirror,(uint32_t)next_edit_node);
  if(edit_mn&&edit_mn->kind==LP_NODE_INPUT){
   const char *val=edit_mn->value?edit_mn->value:"";
   size_t cur_in=edit_draft?edit_draft->cursor_utf8:app->edit_cursor;
   size_t anc_in=edit_draft?edit_draft->anchor_utf8:app->edit_anchor;
   app->edit_node_id=next_edit_node;
   app->edit_cursor=host_hmr_clamp_utf8_offset(val,cur_in);
   app->edit_anchor=host_hmr_clamp_utf8_offset(val,anc_in);
   app->edit_last_len=strlen(val);
   app->edit_cursor_init=true;
  } else {
   app->edit_node_id=-1;app->edit_cursor=0;app->edit_anchor=0;app->edit_last_len=0;app->edit_cursor_init=false;
  }
 } else {
  app->edit_node_id=-1;app->edit_cursor=0;app->edit_anchor=0;app->edit_last_len=0;app->edit_cursor_init=false;
 }
 old->dispose(old_handle);old->release(old_handle);
 host_dev_unload_active_module();
 dev_active_module=module;
 dev_active_module_loaded=true;
 dev_active_module_count=1;
 free(old_scrolls);
 free(old_effects);
 lp_mirror_free(&old_mirror);if(old_frame)lp_native_frame_release(old_frame);
 lp_native_stylesheet_release(old_styles);
 host_hmr_rebind_input_slots(app,slot_map,slot_map_count);
 size_t nv_before=app->native_view_count;
 host_apply_native_views(app);
 bool need_relayout=(app->native_view_count!=nv_before);
 if(app->queued_effect_count>0&&!app->terminal){
  host_process_queued_work(app,false);
  need_relayout=true;
 }
 if(need_relayout&&!app->terminal)host_layout(app);
 host_sync_native_view_geometry(app);
 host_sync_native_inputs(app);
 host_hmr_restore_gtk_input_state(app,slot_map,slot_map_count,drafts,draft_count);
 free(slot_map);
 host_hmr_free_drafts(drafts,draft_count);
 host_sync_a11y_tree(app);
 host_a11y_sync_focus(app);
 if(app->drawing_area)gtk_widget_queue_draw(app->drawing_area);
 return true;
#undef HMR_REFUSE
}

static bool host_admit_module(HostApp *app,const char *path,char *error,size_t cap){
 return host_admit_module_styled(app,path,NULL,error,cap);
}
static bool host_admit_stylesheet(HostApp *app,LpNativeStylesheet *styles,char *error,size_t cap){
 if(app->terminal||app->read_frame){
  snprintf(error,cap,"stylesheet adoption requires an idle frame reader");return false;
 }
 if(host_hmr_ime_active(app)){
  snprintf(error,cap,"HMR deferred: active IME composition in progress");return false;
 }
 if(!host_hmr_validate_live_native_views(app,error,cap))return false;
 HostApp next={0};next.dev_staging=true;
 next.cfg=app->cfg;next.epoch=app->epoch;next.engine=app->engine;next.measurer=app->measurer;
 next.styles=styles;next.mirror=app->mirror;next.vp=app->vp;next.inter=app->inter;
 next.input_scrolls=app->input_scrolls;next.input_scroll_count=app->input_scroll_count;
 next.native_views=app->native_views;next.native_view_count=app->native_view_count;
 next.clock_origin_ms=app->clock_origin_ms;
 host_layout(&next);
 if(next.terminal||!next.frame){
  if(next.frame)lp_native_frame_release(next.frame);
  snprintf(error,cap,"stylesheet frame refused: %.180s",next.terminal_msg);return false;
 }
 if(!lp_native_stylesheet_retain(styles)){
  lp_native_frame_release(next.frame);snprintf(error,cap,"stylesheet reference limit");return false;
 }
 LpNativeFrame *old_frame=app->frame;LpNativeStylesheet *old_styles=app->styles;
 app->frame=next.frame;app->styles=styles;
 app->layout_cache.valid=false;
 lp_native_frame_release(old_frame);lp_native_stylesheet_release(old_styles);
 host_sync_native_view_geometry(app);
 host_sync_native_inputs(app);
 host_sync_a11y_tree(app);
 host_a11y_sync_focus(app);
 if(app->drawing_area)gtk_widget_queue_draw(app->drawing_area);
 return true;
}
