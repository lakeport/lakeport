#!/usr/bin/env python3
"""Generate direct JNI field copies, failing closed on unclassified fields/types."""
import re, pathlib, hashlib, sys
def emit(path, content):
 if "--check" in sys.argv:
  if not path.exists() or path.read_text()!=content: raise SystemExit("stale projection: "+str(path))
 else: path.write_text(content)
root=pathlib.Path(__file__).resolve().parents[3]
base=root/'packages/lakeport-desktop/linux'
paths=[base/x for x in ['lpcss_native.h','layout_native.h','lp_native_pure.h','lp_color_gradient.h','lp_filter_native.h','lp_mask_native.h','lp_bg_blend_native.h','lp_border_image_native.h','lp_transform3d_native.h','lp_clip_path_native.h','lp_shape_outside_native.h','lp_motion_path_native.h','lp_list_table_native.h','lp_scroll_native.h','lp_multicol_float_native.h','lp_generated_content_native.h']]
paths.append(root/'packages/lakeport-host/native/lp2_wire_native.h')
paths.append(root/'packages/lakeport-host/native/native_text.h')
paths.append(root/'packages/lakeport-host/native/native_style_engine.h')
text='\n'.join(p.read_text() for p in paths)
text=re.sub(r'/\*.*?\*/|//[^\n]*','',text,flags=re.S)
structs={n:b for b,n in re.findall(r'typedef\s+struct\s*(?:\w+\s*)?\{([^{}]*)\}\s*(\w+)\s*;',text)}
for n,b in re.findall(r'struct\s+(LpLayoutNode|LpStyledDocument)\s*\{([^{}]*)\}[^;]*;',text):structs[n]=b
enums={n:re.findall(r'\b(LP_\w+)\s*(?:=[^,]+)?(?=,|$)',b.strip()) for b,n in re.findall(r'typedef\s+enum\s*\{([^{}]*)\}\s*(\w+)\s*;',text)}
counts={'tracks':'count','auto_tracks':'auto_count','line_names':'line_names_count','subgrid_auto_names':'subgrid_auto_count','names':'count','grid_areas':'grid_area_count','entries':'count','properties':'property_count','durations_ms':'duration_count','delays_ms':'delay_count','timings':'timing_count','behaviors':'behavior_count','children':'child_count','host_children':'host_child_count','all_nodes':'node_count','fixed_layer':'fixed_count','scrolls':'scroll_count','selections':'selection_count','points':'point_count','col_rules':'col_rule_count','items':'item_count','pairs':'pair_count','ops':'op_count','font_alt_features':'font_alt_feature_count','nodes':'node_count','overrides':'override_count'}
skip={'LpLayoutNode':{'record':'canonical semantics owned separately','query_node':'owned selector graph; not paint data','child_cap':'construction capacity','host_child_cap':'construction capacity','min_content_cache':'construction cache','min_content_own_cache':'construction cache','max_content_cache':'construction cache','cache':'construction cache','cache_cursor':'construction cache','ruby_over_extra':'ruby construction metadata','ruby_under_extra':'ruby construction metadata','ruby_overhang_start':'ruby construction metadata','ruby_overhang_end':'ruby construction metadata','ruby_base_baseline':'ruby construction metadata','has_ruby_metrics':'ruby construction metadata','has_ruby_base_ws':'ruby construction metadata','ruby_base_ws':'ruby construction metadata'},'LpStyledDocument':{'root_context':'owned selector graph; not paint data','node_cap':'construction capacity','fixed_cap':'construction capacity','scroll_cap':'construction capacity','selection_cap':'construction capacity'},'LpClipPath':{'svg_def':'opaque native SVG clipPath definition; evaluated via buildClipPath0'},'LpFilterOp':{'svg_def':'opaque native SVG filter definition; evaluated via applyFilter0'},'LpMaskImageLayer':{'gradient':'opaque native mask gradient; evaluated via applyMask0','svg_mask':'opaque native SVG mask definition; evaluated via applyMask0'},'LpBgImageLayer':{'gradient':'opaque native background gradient; evaluated via renderBackground0'}}
out=[];decl=[];manifest=[];done=set()
def fields(n):
 for statement in structs[n].split(';'):
  statement=statement.strip()
  if not statement:continue
  m=re.match(r'(?:const\s+)?(?:struct\s+)?(\w+)\s+(.*)',statement)
  if not m:raise Exception(statement)
  typ,rest=m.groups()
  for field in rest.split(','):
   f=re.fullmatch(r'\s*(\*\s*\*?|)\s*(\w+)(?:\[(\w+)\])?\s*',field)
   if not f:raise Exception((n,statement,field))
   ptr,name,arr=f.groups();yield typ,ptr.replace(' ',''),name,arr

def value(t,expr):
 if t in enums:
  fn='pj_'+t
  if t not in done:
   done.add(t);decl.append(f'static jobject {fn}(JNIEnv*, {t});')
   out.append(f'static jobject {fn}(JNIEnv *e,{t} v){{switch(v){{'+''.join(f'case {x}:return pj_ascii(e,"{x}");' for x in enums[t])+'default:return pj_int(e,(jlong)v);}}')
  return f'{fn}(e,{expr})'
 if t in structs:
  generate(t);return f'pj_{t}(e,&({expr}))'
 if t in ['float','double']:return f'pj_real(e,{expr})'
 if t=='bool':return f'pj_bool(e,{expr})'
 if t in ['int','int32_t','int64_t','uint8_t','uint16_t','uint32_t','uint64_t','size_t','LpColor']:return f'pj_int(e,(jlong)({expr}))'
 raise Exception(('unknown',t,expr))
def generate(n):
 if n in done:return
 done.add(n);decl.append(f'static jobject pj_{n}(JNIEnv*,const {n}*);')
 fs=list(fields(n));kept=[f for f in fs if f[2] not in skip.get(n,{})]
 code=[f'static jobject pj_{n}(JNIEnv *e,const {n} *v){{', 'if(!v)return NULL;if((*e)->PushLocalFrame(e,32)<0)return NULL;',f'jobjectArray names=pj_array_str(e,{len(kept)}),values=pj_array_obj(e,{len(kept)});','if(!names||!values)goto fail;']
 for t,ptr,name,arr in fs:
  if name in skip.get(n,{}):manifest.append(f'{n}.{name}: omitted: {skip[n][name]}');continue
  idx=[f[2] for f in kept].index(name);expr=f'v->{name}'
  manifest.append(f'{n}.{name}: copied ({t}{ptr}{"["+arr+"]" if arr else ""})')
  code.append('{ jobject item=NULL;')
  if name=='precise_gradient':code.append(f'item=pj_gradient(e,{expr});')
  elif n=='LpLayoutNode' and name in ('style','placeholder_style'):
   generate('LpComputedStyle')
   code.append(f'pj_node=v->id;pj_slot={1 if name=="placeholder_style" else 0};item=pj_LpComputedStyle(e,{expr if ptr else "&("+expr+")"});')
  elif ptr=='*' and t=='char' and arr:
   # Fixed array of borrowed C strings (for example container_names): String-or-null per slot.
   code.append(f'jobjectArray a=pj_array_obj(e,{arr});if(!a)goto fail;for(size_t k=0;k<{arr};k++){{jobject x={expr}[k]?string_span(e,{expr}[k],strlen({expr}[k])):NULL;if((*e)->ExceptionCheck(e))goto fail;if(!pj_set(e,a,k,x))goto fail;}}item=a;')
  elif ptr=='**' and t=='char' and name in counts:
   count='v->'+counts[name]
   code.append(f'jobjectArray a=pj_array_obj(e,{count});if(!a)goto fail;for(size_t k=0;k<{count};k++){{jobject x={expr}&&{expr}[k]?string_span(e,{expr}[k],strlen({expr}[k])):NULL;if((*e)->ExceptionCheck(e))goto fail;if(!pj_set(e,a,k,x))goto fail;}}item=a;')
  elif not ptr and t=='char' and arr:
   code.append(f'size_t _clen=0;while(_clen<(size_t)({arr})&&{expr}[_clen])_clen++;item=string_span(e,{expr},_clen);')
  elif ptr and t=='char':code.append(f'if({expr})item=string_span(e,{expr},strlen({expr}));')
  elif t=='LpLayoutNode' and ptr:
   if ptr=='*':code.append(f'if({expr})item=pj_int(e,{expr}->id);')
   else:
    count='v->'+counts[name];code.append(f'jobjectArray a=pj_array_obj(e,{count});if(!a)goto fail;for(size_t k=0;k<{count};k++){{jobject x={'pj_LpLayoutNode(e,'+expr+'[k])' if name=='all_nodes' else 'pj_int(e,'+expr+'[k]->id)'};if(!pj_set(e,a,k,x))goto fail;}}item=a;')
  elif arr or (ptr and name in counts):
   count=arr or 'v->'+counts[name];x=value(t,expr+'[k]')
   code.append(f'jobjectArray a=pj_array_obj(e,{count});if(!a)goto fail;for(size_t k=0;k<{count};k++){{jobject x={x};if(!pj_set(e,a,k,x))goto fail;}}item=a;')
  elif ptr:
   if t not in structs:raise Exception((n,name,ptr,t))
   generate(t);code.append(f'item=pj_{t}(e,{expr});')
  else:code.append(f'item={value(t,expr)};')
  code.append(f'if((*e)->ExceptionCheck(e))goto fail;if(!pj_set(e,values,{idx},item))goto fail; if(!pj_set(e,names,{idx},pj_ascii(e,"{name}")))goto fail;}}')
 code+=['jobject result=pj_record(e,names,values);if(!result||(*e)->ExceptionCheck(e))goto fail;return (*e)->PopLocalFrame(e,result);','fail:(*e)->PopLocalFrame(e,NULL);return NULL;}']
 out.append('\n'.join(code))
generate('LpLayoutNode');generate('LpStyledDocument')
generate('LpColorValue')
generate('LpNativeCanvasView')
header='/* Generated by tools/generate-frame-projection.py; do not hand edit. */\n'
p=root/'packages/lakeport-android/c/native_frame_projection_generated.inc';emit(p,(header+'\n'.join(decl+out)+'\n').replace('goto fail;', '{goto fail;}').replace(';if',';\nif').replace(';return',';\nreturn').replace('; if',';\nif'))
emit(root/'packages/lakeport-android/c/frame-projection-manifest.txt','\n'.join(sorted(manifest))+'\n\nHeader identities (regenerate on change):\n'+''.join(hashlib.sha256(p.read_bytes()).hexdigest()+'  '+str(p.relative_to(root))+'\n' for p in paths))
