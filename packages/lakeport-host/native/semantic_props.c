/* Borrowed semantic queries and the read-only CSS projection.
 * The schema decoder is element_value.c. No JSON or second wire parser lives
 * here. */
static const char *const semantic_event_names[] = {
    "click",      "pointerDown", "pointerMove", "pointerUp",   "pointerCancel",
    "keyDown",    "keyUp",       "focus",       "blur",        "scroll",
    "touchStart", "touchMove",   "touchEnd",    "touchCancel", "pan",
    "pinch",      "swipe",       "change",      "submit",      "close"};
static const char *const semantic_svg_names[] = {
    "svg",                 "path",         "circle",
    "rect",                "line",         "polyline",
    "polygon",             "ellipse",      "group",
    "defs",                "linearGradient","radialGradient",
    "clipPath",            "stop",         "mask",
    "filter",              "feGaussianBlur","feOffset",
    "feColorMatrix",       "feDropShadow", "feFlood",
    "feComposite",         "feBlend",      "feMerge",
    "feMergeNode",         "feComponentTransfer", "feFuncR",
    "feFuncG",             "feFuncB",      "feFuncA",
    "feMorphology"};
static const char *const semantic_svg_attributes[] = {"viewBox",
                                                      "d",
                                                      "cx",
                                                      "cy",
                                                      "r",
                                                      "x",
                                                      "y",
                                                      "width",
                                                      "height",
                                                      "rx",
                                                      "ry",
                                                      "x1",
                                                      "y1",
                                                      "x2",
                                                      "y2",
                                                      "points",
                                                      "fill",
                                                      "stroke",
                                                      "strokeWidth",
                                                      "strokeLinecap",
                                                      "strokeLinejoin",
                                                      "fillRule",
                                                      "clipRule",
                                                      "opacity",
                                                      "transform",
                                                      "fillOpacity",
                                                      "strokeOpacity",
                                                      "clipPath",
                                                      "id",
                                                      "offset",
                                                      "stopColor",
                                                      "stopOpacity",
                                                      "gradientUnits",
                                                      "gradientTransform",
                                                      "fx",
                                                      "fy",
                                                      "clipPathUnits",
                                                      "maskUnits",
                                                      "maskContentUnits",
                                                      "maskType",
                                                      "mask",
                                                      "filter",
                                                      "filterUnits",
                                                      "primitiveUnits",
                                                      "colorInterpolationFilters",
                                                      "in",
                                                      "in2",
                                                      "result",
                                                      "stdDeviation",
                                                      "edgeMode",
                                                      "dx",
                                                      "dy",
                                                      "type",
                                                      "values",
                                                      "floodColor",
                                                      "floodOpacity",
                                                      "operator",
                                                      "k1",
                                                      "k2",
                                                      "k3",
                                                      "k4",
                                                      "mode",
                                                      "tableValues",
                                                      "slope",
                                                      "intercept",
                                                      "amplitude",
                                                      "exponent",
                                                      "radius"};
static const char *const semantic_input_types[] = {
    "text", "password", "email", "number", "search", "tel",
    "url",  "date",     "checkbox", "radio", "range", "file"};
static const char *const semantic_link_targets[] = {
    "_self", "_blank", "_parent", "_top"};
static const char *const semantic_aria_roles[] = {
    "banner", "complementary", "contentinfo", "form", "main", "navigation",
    "region", "search", "alert", "alertdialog", "button", "checkbox",
    "combobox", "dialog", "gridcell", "link", "listbox", "menu", "menubar",
    "menuitem", "menuitemcheckbox", "menuitemradio", "option", "progressbar",
    "radio", "radiogroup", "scrollbar", "searchbox", "separator", "slider",
    "spinbutton", "status", "switch", "tab", "tablist", "tabpanel", "textbox",
    "timer", "tooltip", "tree", "treegrid", "treeitem", "article", "cell",
    "columnheader", "definition", "directory", "document", "feed", "figure",
    "group", "heading", "img", "list", "listitem", "math", "none", "note",
    "presentation", "row", "rowgroup", "rowheader", "table", "term", "toolbar",
    "log", "marquee"};
static const char *const semantic_aria_live[] = {"off", "polite", "assertive"};
static const char *const semantic_aria_current[] = {
    "false", "true", "page", "step", "location", "date", "time"};
static const char *const semantic_aria_tristate[] = {"false", "true", "mixed"};

static const LpElementValue *semantic_content(const LpElementValue *props) {
  return lp_element_value_at(props, 0);
}
static const char *semantic_string(const LpElementValue *value) {
  LpElementString span;
  return lp_element_value_string(value, &span) ? (const char *)span.data : NULL;
}
static const char *semantic_choice(const LpElementValue *value,
                                   const char *const *names, size_t count) {
  uint32_t tag;
  return lp_element_value_tag(value, &tag) && tag < count ? names[tag] : NULL;
}
const char *lp_element_attr(const LpElementValue *props, const char *name) {
  static const char *const kinds[] = {
      "container", "button", "input", "image", "svg", "nativeView", "text",
      "link", "select", "option", "optgroup", "label", "form", "dialog", "hr"};
  static const char *const fits[] = {"contain", "cover", "fill", "none",
                                     "scaleDown"};
  static const char *const loading[] = {"eager", "lazy"};
  static const char *const decoding[] = {"auto", "sync", "async"};
  LpElementContentKind kind;
  if (!name || !lp_element_props_kind(props, &kind))
    return NULL;
  if (!strcmp(name, "kind"))
    return kinds[kind];
  const LpElementValue *a11y = lp_element_props_a11y(props);
  if (a11y && a11y->kind == LP_ELEMENT_VECTOR) {
    if (!strcmp(name, "id")) {
      const char *aid = semantic_string(lp_element_value_at(a11y, 0));
      if (aid && *aid) return aid;
      if (kind != LP_CONTENT_SVG) return aid;
    }
    if (!strcmp(name, "role"))
      return semantic_choice(lp_element_value_at(a11y, 1), semantic_aria_roles, 67);
    if (!strcmp(name, "aria-label"))
      return semantic_string(lp_element_value_at(a11y, 3));
    if (!strcmp(name, "aria-labelledby"))
      return semantic_string(lp_element_value_at(a11y, 4));
    if (!strcmp(name, "aria-describedby"))
      return semantic_string(lp_element_value_at(a11y, 5));
    if (!strcmp(name, "aria-checked"))
      return semantic_choice(lp_element_value_at(a11y, 8), semantic_aria_tristate, 3);
    if (!strcmp(name, "aria-pressed"))
      return semantic_choice(lp_element_value_at(a11y, 9), semantic_aria_tristate, 3);
    if (!strcmp(name, "aria-live"))
      return semantic_choice(lp_element_value_at(a11y, 12), semantic_aria_live, 3);
    if (!strcmp(name, "aria-controls"))
      return semantic_string(lp_element_value_at(a11y, 14));
    if (!strcmp(name, "aria-current"))
      return semantic_choice(lp_element_value_at(a11y, 15), semantic_aria_current, 7);
  }
  if (strncmp(name, "data-", 5) == 0 && name[5] != '\0') {
    const char *want = name + 5;
    size_t want_len = strlen(want);
    size_t full_len = strlen(name);
    const LpElementValue *presentation = lp_element_value_at(props, 6);
    const LpElementValue *data_attrs = lp_element_value_at(presentation, 2);
    if (data_attrs && data_attrs->kind == LP_ELEMENT_VECTOR) {
      for (size_t i = data_attrs->as.vector.count; i > 0; --i) {
        const LpElementValue *pair = lp_element_value_at(data_attrs, i - 1);
        LpElementString kspan;
        if (!lp_element_value_string(lp_element_value_at(pair, 0), &kspan))
          continue;
        bool match =
            (kspan.length == want_len &&
             (!want_len || !memcmp(kspan.data, want, want_len))) ||
            (kspan.length == full_len &&
             !memcmp(kspan.data, name, full_len));
        if (match)
          return semantic_string(lp_element_value_at(pair, 1));
      }
    }
    return NULL;
  }
  const LpElementValue *content = semantic_content(props);
  const LpElementValue *record = lp_element_value_at(content, 1);
  if (kind == LP_CONTENT_IMAGE) {
    if (!strcmp(name, "src"))
      return semantic_string(lp_element_value_at(record, 0));
    if (!strcmp(name, "alt"))
      return semantic_string(lp_element_value_at(record, 1));
    if (!strcmp(name, "fit"))
      return semantic_choice(lp_element_value_at(record, 2), fits, 5);
    if (!strcmp(name, "width"))
      return semantic_string(lp_element_value_at(record, 3));
    if (!strcmp(name, "height"))
      return semantic_string(lp_element_value_at(record, 4));
    if (!strcmp(name, "loading"))
      return semantic_choice(lp_element_value_at(record, 5), loading, 2);
    if (!strcmp(name, "decoding"))
      return semantic_choice(lp_element_value_at(record, 6), decoding, 3);
  } else if (kind == LP_CONTENT_SVG) {
    if (!strcmp(name, "svgKind"))
      return semantic_choice(lp_element_value_at(record, 0), semantic_svg_names,
                             sizeof(semantic_svg_names) / sizeof(semantic_svg_names[0]));
    const LpElementValue *attributes = lp_element_value_at(record, 1);
    for (size_t i = attributes->as.vector.count; i > 0; --i) {
      const LpElementValue *pair = lp_element_value_at(attributes, i - 1);
      const char *key = semantic_choice(
          lp_element_value_at(pair, 0), semantic_svg_attributes,
          sizeof(semantic_svg_attributes) / sizeof(semantic_svg_attributes[0]));
      if (key && !strcmp(name, key))
        return semantic_string(lp_element_value_at(pair, 1));
    }
  } else if (kind == LP_CONTENT_NATIVE_VIEW && !strcmp(name, "viewType")) {
    return semantic_string(lp_element_value_at(record, 0));
  } else if (kind == LP_CONTENT_INPUT) {
    const LpElementValue *extras = lp_element_value_at(content, 5);
    if (!strcmp(name, "type"))
      return extras && extras->kind == LP_ELEMENT_VECTOR
                 ? semantic_choice(lp_element_value_at(extras, 0),
                                   semantic_input_types, 12)
                 : "text";
    if (extras && extras->kind == LP_ELEMENT_VECTOR) {
      if (!strcmp(name, "min"))
        return semantic_string(lp_element_value_at(extras, 3));
      if (!strcmp(name, "max"))
        return semantic_string(lp_element_value_at(extras, 4));
      if (!strcmp(name, "step"))
        return semantic_string(lp_element_value_at(extras, 5));
      if (!strcmp(name, "autoComplete"))
        return semantic_string(lp_element_value_at(extras, 8));
      if (!strcmp(name, "name"))
        return semantic_string(lp_element_value_at(extras, 9));
      if (!strcmp(name, "form"))
        return semantic_string(lp_element_value_at(extras, 10));
    }
  } else if (kind == LP_CONTENT_LINK) {
    if (!strcmp(name, "href"))
      return semantic_string(lp_element_value_at(record, 0));
    if (!strcmp(name, "target"))
      return semantic_choice(lp_element_value_at(record, 1),
                             semantic_link_targets, 4);
    if (!strcmp(name, "rel"))
      return semantic_string(lp_element_value_at(record, 2));
  } else if (kind == LP_CONTENT_SELECT) {
    if (!strcmp(name, "value"))
      return semantic_string(lp_element_value_at(record, 0));
    if (!strcmp(name, "name"))
      return semantic_string(lp_element_value_at(record, 1));
    if (!strcmp(name, "form"))
      return semantic_string(lp_element_value_at(record, 4));
    if (!strcmp(name, "error"))
      return semantic_string(lp_element_value_at(record, 5));
  } else if (kind == LP_CONTENT_OPTION && !strcmp(name, "value")) {
    return semantic_string(lp_element_value_at(record, 0));
  } else if (kind == LP_CONTENT_OPTGROUP && !strcmp(name, "label")) {
    return semantic_string(lp_element_value_at(record, 0));
  } else if (kind == LP_CONTENT_LABEL &&
             (!strcmp(name, "for") || !strcmp(name, "htmlFor"))) {
    return semantic_string(lp_element_value_at(record, 0));
  }
  return NULL;
}
const LpElementValue *
lp_element_native_properties(const LpElementValue *props) {
  LpElementContentKind kind;
  return lp_element_props_kind(props, &kind) && kind == LP_CONTENT_NATIVE_VIEW
             ? lp_element_value_at(
                   lp_element_value_at(semantic_content(props), 1), 1)
             : NULL;
}

static char *semantic_copy_string(const LpElementValue *value, size_t *length) {
  LpElementString span;
  if (!lp_element_value_string(value, &span) || span.length == SIZE_MAX)
    return NULL;
  char *copy = malloc(span.length + 1);
  if (!copy)
    return NULL;
  if (span.length)
    memcpy(copy, span.data, span.length);
  copy[span.length] = 0;
  *length = span.length;
  return copy;
}
static bool semantic_pairs(const LpElementValue *pairs, LpKeyVal **out,
                           size_t *count) {
  size_t length = pairs->as.vector.count;
  *count = 0;
  if (length > SIZE_MAX / sizeof(**out))
    return false;
  *out = calloc(length ? length : 1, sizeof(**out));
  if (!*out)
    return false;
  *count = length;
  for (size_t i = 0; i < *count; ++i) {
    const LpElementValue *pair = lp_element_value_at(pairs, i);
    size_t key_length, value_length;
    (*out)[i].key =
        semantic_copy_string(lp_element_value_at(pair, 0), &key_length);
    (*out)[i].val =
        semantic_copy_string(lp_element_value_at(pair, 1), &value_length);
    if (!(*out)[i].key || !(*out)[i].val)
      return false;
  }
  return true;
}
static bool semantic_space(unsigned char c) {
  return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f';
}
static bool semantic_classes(LpNodeStyle *style) {
  size_t capacity = 0;
  for (size_t i = 0; i < style->class_name_len;) {
    while (i < style->class_name_len &&
           semantic_space((unsigned char)style->class_name[i]))
      ++i;
    size_t start = i;
    while (i < style->class_name_len &&
           !semantic_space((unsigned char)style->class_name[i]))
      ++i;
    size_t length = i - start;
    if (!length)
      continue;
    if (style->class_count == capacity) {
      size_t next = capacity ? capacity * 2 : 8;
      if (next < capacity || next > SIZE_MAX / sizeof(*style->classes))
        return false;
      char **items = realloc(style->classes, next * sizeof(*items));
      if (!items)
        return false;
      style->classes = items;
      capacity = next;
    }
    char *token = malloc(length + 1);
    if (!token)
      return false;
    memcpy(token, style->class_name + start, length);
    token[length] = 0;
    style->classes[style->class_count++] = token;
  }
  return true;
}
LpNodeStyle *lp_node_style_project(uint32_t node_id,
                                   const LpElementValue *props) {
  LpElementContentKind kind;
  if (!lp_element_props_kind(props, &kind))
    return NULL;
  LpNodeStyle *style = calloc(1, sizeof(*style));
  if (!style)
    return NULL;
  style->node_id = node_id;
  const LpElementValue *content = semantic_content(props);
  const LpElementValue *presentation = lp_element_value_at(props, 6);
  style->class_name = semantic_copy_string(lp_element_value_at(presentation, 0),
                                           &style->class_name_len);
  if (!style->class_name || !semantic_classes(style) ||
      !semantic_pairs(lp_element_value_at(presentation, 1), &style->vars,
                      &style->var_count) ||
      !semantic_pairs(lp_element_value_at(presentation, 2), &style->attrs,
                      &style->attr_count))
    goto bad;
  uint32_t tag;
  style->tag_kind = 0;
  if (kind == LP_CONTENT_CONTAINER &&
      lp_element_value_tag(lp_element_value_at(content, 1), &tag))
    style->tag_kind = tag <= 11 ? (uint8_t)tag : 0;
  else if (kind == LP_CONTENT_BUTTON)
    style->tag_kind = 12;
  else if (kind == LP_CONTENT_INPUT) {
    if (!lp_element_value_tag(lp_element_value_at(content, 4), &tag))
      goto bad;
    style->tag_kind = tag ? 14 : 13;
    style->flags |= tag ? LP_LPST_FLAG_MULTILINE : 0;
    style->placeholder = semantic_copy_string(lp_element_value_at(content, 3),
                                              &style->placeholder_len);
    if (!style->placeholder)
      goto bad;
  } else if (kind == LP_CONTENT_TEXT) {
    static const uint8_t tags[] = {1, 8, 9, 10, 11};
    if (!lp_element_value_tag(lp_element_value_at(content, 1), &tag) ||
        tag >= 10)
      goto bad;
    style->tag_kind = tag < 5 ? tags[tag] : 1;
  } else if (kind == LP_CONTENT_LINK) {
    style->tag_kind = 15;
  }
  const LpElementValue *drag = lp_element_value_at(props, 7),
                       *drop = lp_element_value_at(props, 8);
  if (lp_element_value_tag(drag, &style->drag_payload_id))
    style->flags |= LP_LPST_FLAG_DRAGGABLE;
  if (lp_element_value_tag(drop, &style->drop_zone_id))
    style->flags |= LP_LPST_FLAG_DROP_TARGET;
  return style;
bad:
  lp_node_style_free(style);
  free(style);
  return NULL;
}

/* Capability check for adapters whose painter/selector API accepts C strings.
 * Canonical DTO storage is length-bearing and accepts NUL. Native property
 * values are delivered through the span-aware plugin API and are not shortened
 * here. */
static bool semantic_c_string(const LpElementValue *value) {
  return value && (value->kind == LP_ELEMENT_NONE ||
                   (value->kind == LP_ELEMENT_STRING &&
                    (!value->as.span.len || !memchr(value->as.span.ptr, 0, value->as.span.len))));
}
static bool semantic_c_pairs(const LpElementValue *pairs, bool key_is_tag) {
  for (size_t i = 0; i < pairs->as.vector.count; ++i) {
    const LpElementValue *pair = lp_element_value_at(pairs, i);
    if ((!key_is_tag && !semantic_c_string(lp_element_value_at(pair, 0))) ||
        !semantic_c_string(lp_element_value_at(pair, 1)))
      return false;
  }
  return true;
}
bool lp_props_require_c_strings(const LpElementValue *props,const char **field) {
  const char *issue=NULL;
  LpElementContentKind kind;
  if(!lp_element_props_kind(props,&kind))issue="invalid canonical element";
  else if(!semantic_c_string(lp_element_value_at(props,1)))issue="label";
  else {
    const LpElementValue *content=semantic_content(props),*record=lp_element_value_at(content,1);
    if(kind==LP_CONTENT_INPUT){
      const char *names[]={"input value","input error","input placeholder"};
      for(size_t i=1;i<=3;i++)if(!semantic_c_string(lp_element_value_at(content,i))){issue=names[i-1];break;}
      const LpElementValue *extras=lp_element_value_at(content,5);
      if(!issue && extras && extras->kind==LP_ELEMENT_VECTOR){
        const size_t eidx[]={3,4,5,8,9,10};
        const char *enames[]={"input min","input max","input step","input autoComplete","input name","input form"};
        for(size_t i=0;i<6;i++)if(!semantic_c_string(lp_element_value_at(extras,eidx[i]))){issue=enames[i];break;}
      }
    }else if(kind==LP_CONTENT_TEXT){
      if(!semantic_c_string(lp_element_value_at(content,2)))issue="text content";
    }else if(kind==LP_CONTENT_IMAGE){
      const size_t indices[]={0,1,3,4};const char *names[]={"image src","image alt","image width","image height"};
      for(size_t i=0;i<4;i++)if(!semantic_c_string(lp_element_value_at(record,indices[i]))){issue=names[i];break;}
    }else if(kind==LP_CONTENT_SVG){
      if(!semantic_c_pairs(lp_element_value_at(record,1),true))issue="SVG attributes";
    }else if(kind==LP_CONTENT_NATIVE_VIEW && !semantic_c_string(lp_element_value_at(record,0)))issue="native viewType";
    else if(kind==LP_CONTENT_LINK){
      if(!semantic_c_string(lp_element_value_at(record,0)))issue="link href";
      else if(!semantic_c_string(lp_element_value_at(record,2)))issue="link rel";
    }else if(kind==LP_CONTENT_SELECT){
      const size_t sidx[]={0,1,4,5};const char *snames[]={"select value","select name","select form","select error"};
      for(size_t i=0;i<4;i++)if(!semantic_c_string(lp_element_value_at(record,sidx[i]))){issue=snames[i];break;}
    }else if(kind==LP_CONTENT_OPTION){
      if(!semantic_c_string(lp_element_value_at(record,0)))issue="option value";
    }else if(kind==LP_CONTENT_OPTGROUP){
      if(!semantic_c_string(lp_element_value_at(record,0)))issue="optgroup label";
    }else if(kind==LP_CONTENT_LABEL){
      if(!semantic_c_string(lp_element_value_at(record,0)))issue="label htmlFor";
    }
    const LpElementValue *router=lp_element_value_at(props,4),*flip=lp_element_value_at(props,5),*presentation=lp_element_value_at(props,6);
    if(!issue && router->kind!=LP_ELEMENT_NONE && !semantic_c_string(lp_element_value_at(router,0)))issue="router URL";
    if(!issue && router->kind!=LP_ELEMENT_NONE && router->as.vector.count>2 && !semantic_c_string(lp_element_value_at(router,2)))issue="router title";
    if(!issue && flip->kind!=LP_ELEMENT_NONE && !semantic_c_string(lp_element_value_at(flip,0)))issue="flip identity";
    if(!issue && !semantic_c_string(lp_element_value_at(presentation,0)))issue="presentation classes";
    if(!issue && !semantic_c_pairs(lp_element_value_at(presentation,1),false))issue="presentation variables";
    if(!issue && !semantic_c_pairs(lp_element_value_at(presentation,2),false))issue="presentation attributes";
    const LpElementValue *a11y=lp_element_props_a11y(props);
    if(!issue && a11y && a11y->kind==LP_ELEMENT_VECTOR){
      const size_t aidx[]={0,3,4,5,14};
      const char *anames[]={"a11y id","a11y ariaLabel","a11y ariaLabelledBy","a11y ariaDescribedBy","a11y ariaControls"};
      for(size_t i=0;i<5;i++)if(!semantic_c_string(lp_element_value_at(a11y,aidx[i]))){issue=anames[i];break;}
      const LpElementValue *fc=lp_element_value_at(a11y,16);
      if(!issue && fc && fc->kind==LP_ELEMENT_VECTOR && !semantic_c_string(lp_element_value_at(fc,1)))issue="a11y focusCommand target";
    }
  }
  if(field)*field=issue;
  return issue==NULL;
}
