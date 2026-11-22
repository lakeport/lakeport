#ifndef LAKEPORT_NATIVE_CSS_ATTRIBUTES_H
#define LAKEPORT_NATIVE_CSS_ATTRIBUTES_H
/* Read-only CSS query projection from committed canonical props. The frame
 * already ran lp_props_require_c_strings; this does not duplicate that check,
 * decode a schema, retain strings or create independent presentation state.
 * Unknown platform/plugin attributes remain UNKNOWN, never invented absent. */
static LpAttributeAvailability lp_css_attribute_span(const char *s,size_t n,const char **value,size_t *length){
    *value=s;*length=n;return LP_ATTRIBUTE_PRESENT;
}
static LpAttributeAvailability lp_canonical_standard_attribute(const LpStyleQueryNode *query,const char *name,
    const char **value,size_t *length,void *context){
    (void)query;
    const LpMirrorNode *node=context;LpElementContentKind kind;
    if(!node||!name||!value||!length)return LP_ATTRIBUTE_UNKNOWN;
    if(!node->element&&!strcmp(name,"type")&&node->kind==LP_NODE_INPUT&&node->style){
        for(size_t i=0;i<node->style->attr_count;i++){
            const char *k=node->style->attrs[i].key;
            if(k&&((k[0]=='t'||k[0]=='T')&&(k[1]=='y'||k[1]=='Y')&&(k[2]=='p'||k[2]=='P')&&(k[3]=='e'||k[3]=='E')&&k[4]=='\0')){
                const char *tv=node->style->attrs[i].val;
                if(tv&&*tv)return lp_css_attribute_span(tv,strlen(tv),value,length);
            }
        }
    }
    if((!strcmp(name,"lang")||!strcmp(name,"xml:lang"))&&node->style){
        for(size_t i=0;i<node->style->attr_count;i++){
            const char *k=node->style->attrs[i].key;
            if(k&&!strcmp(k,name)){
                const char *lv=node->style->attrs[i].val;
                return lp_css_attribute_span(lv?lv:"",lv?strlen(lv):0,value,length);
            }
        }
        if(!node->element)return LP_ATTRIBUTE_ABSENT;
    }
    if(!lp_element_props_kind(node->element,&kind))return LP_ATTRIBUTE_UNKNOWN;
    /* Plugins may own their host attributes; opaque properties are not queried. */
    if(kind==LP_CONTENT_NATIVE_VIEW)return LP_ATTRIBUTE_UNKNOWN;
    bool control=kind==LP_CONTENT_BUTTON||kind==LP_CONTENT_INPUT;
    if(!strcmp(name,"class")){
        if(!node->style)return LP_ATTRIBUTE_UNKNOWN;
        return node->style->class_name_len?lp_css_attribute_span(node->style->class_name,node->style->class_name_len,value,length):LP_ATTRIBUTE_ABSENT;
    }
    if(!strcmp(name,"aria-label")){
        LpElementString label;
        if(!lp_element_value_string(lp_element_value_at(node->element,1),&label))return LP_ATTRIBUTE_UNKNOWN;
        return label.length?lp_css_attribute_span((const char*)label.data,label.length,value,length):LP_ATTRIBUTE_ABSENT;
    }
    if(!strcmp(name,"aria-disabled"))return lp_css_attribute_span(node->enabled?"false":"true",node->enabled?5:4,value,length);
    if(!strcmp(name,"disabled"))return control&&!node->enabled?lp_css_attribute_span("",0,value,length):LP_ATTRIBUTE_ABSENT;
    if(!strcmp(name,"type")){
        if(kind==LP_CONTENT_BUTTON)return lp_css_attribute_span("button",6,value,length);
        if(kind==LP_CONTENT_INPUT&&node->style&&node->style->tag_kind==LP_TAG_KIND_INPUT){
            for(size_t i=0;i<node->style->attr_count;i++){
                const char *k=node->style->attrs[i].key;
                if(k&&((k[0]=='t'||k[0]=='T')&&(k[1]=='y'||k[1]=='Y')&&(k[2]=='p'||k[2]=='P')&&(k[3]=='e'||k[3]=='E')&&k[4]=='\0')){
                    const char *tv=node->style->attrs[i].val;
                    if(tv&&*tv)return lp_css_attribute_span(tv,strlen(tv),value,length);
                }
            }
            const char *el_type=lp_element_attr(node->element,"type");
            if(el_type&&*el_type)return lp_css_attribute_span(el_type,strlen(el_type),value,length);
            return lp_css_attribute_span("text",4,value,length);
        }
        return LP_ATTRIBUTE_ABSENT;
    }
    if(!strcmp(name,"placeholder")){
        if(kind!=LP_CONTENT_INPUT)return LP_ATTRIBUTE_ABSENT;
        if(!node->style)return LP_ATTRIBUTE_UNKNOWN;
        return node->style->placeholder_len?lp_css_attribute_span(node->style->placeholder,node->style->placeholder_len,value,length):LP_ATTRIBUTE_ABSENT;
    }
    if(!strcmp(name,"aria-invalid"))return kind==LP_CONTENT_INPUT&&node->error_len?lp_css_attribute_span("true",4,value,length):LP_ATTRIBUTE_ABSENT;
    if(!strcmp(name,"draggable")){
        if(!node->style)return LP_ATTRIBUTE_UNKNOWN;
        return node->style->flags&LP_LPST_FLAG_DRAGGABLE?lp_css_attribute_span("true",4,value,length):LP_ATTRIBUTE_ABSENT;
    }
    if(!strcmp(name,"role")||!strcmp(name,"tabindex")){
        if(control)return LP_ATTRIBUTE_ABSENT;
        bool clickable=lp_element_props_subscribed(node->element,0);
        if(!strcmp(name,"role"))return clickable?lp_css_attribute_span("button",6,value,length):LP_ATTRIBUTE_ABSENT;
        bool focusable=clickable||lp_element_props_subscribed(node->element,5)||lp_element_props_subscribed(node->element,6)||
            lp_element_props_subscribed(node->element,7)||lp_element_props_subscribed(node->element,8);
        return focusable?lp_css_attribute_span(node->enabled?"0":"-1",node->enabled?1:2,value,length):LP_ATTRIBUTE_ABSENT;
    }
    if(!strcmp(name,"id")){
        if(kind==LP_CONTENT_SVG){
            const LpElementValue *record=lp_element_value_at(lp_element_value_at(node->element,0),1);
            const LpElementValue *attributes=lp_element_value_at(record,1);
            if(!attributes||attributes->kind!=LP_ELEMENT_VECTOR)return LP_ATTRIBUTE_UNKNOWN;
            for(size_t i=attributes->as.vector.count;i>0;i--){
                const LpElementValue *pair=lp_element_value_at(attributes,i-1);uint32_t tag;
                if(lp_element_value_tag(lp_element_value_at(pair,0),&tag)&&tag==28){
                    LpElementString id;if(!lp_element_value_string(lp_element_value_at(pair,1),&id))return LP_ATTRIBUTE_UNKNOWN;
                    return lp_css_attribute_span((const char*)id.data,id.length,value,length);
                }
            }
        }
        return LP_ATTRIBUTE_ABSENT;
    }
    if(!strcmp(name,"title")||!strcmp(name,"lang")||!strcmp(name,"xml:lang")||!strcmp(name,"dir")||
       !strcmp(name,"hidden")||!strcmp(name,"open")||!strcmp(name,"inert")||
       !strcmp(name,"readonly")||!strcmp(name,"required")||!strcmp(name,"checked")||
       !strcmp(name,"selected")||!strcmp(name,"multiple")||
       !strcmp(name,"aria-expanded")||!strcmp(name,"aria-busy")||!strcmp(name,"aria-checked")||
       !strcmp(name,"aria-current")||!strcmp(name,"aria-hidden")||!strcmp(name,"aria-modal")||
       !strcmp(name,"aria-pressed")||
       !strcmp(name,"aria-readonly")||!strcmp(name,"aria-required")||!strcmp(name,"aria-selected"))
        return LP_ATTRIBUTE_ABSENT;
    if(kind==LP_CONTENT_IMAGE&&(!strcmp(name,"alt")||!strcmp(name,"loading")||!strcmp(name,"decoding"))){
        if(!strcmp(name,"alt")){
            const LpElementValue *record=lp_element_value_at(lp_element_value_at(node->element,0),1);LpElementString alt;
            return lp_element_value_string(lp_element_value_at(record,1),&alt)?lp_css_attribute_span((const char*)alt.data,alt.length,value,length):LP_ATTRIBUTE_UNKNOWN;
        }
        const char *s=lp_element_attr(node->element,name); /* enum-derived literals */
        return s?lp_css_attribute_span(s,strlen(s),value,length):LP_ATTRIBUTE_UNKNOWN;
    }
    return LP_ATTRIBUTE_UNKNOWN;
}
#endif
