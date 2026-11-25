package dev.lakeport.runtime.ui;
import dev.lakeport.runtime.*;
import java.util.*;
import static dev.lakeport.runtime.ui.NativePaintStyle.*;
/** A pin on one immutable C document. Snapshot constructor transfers ownership, including on failure.
 * Construct a separate candidate before replacing an installed pin. Every reader keeps its pin until close. */
public final class NativeDocument implements AutoCloseable {
 private static final class Owner {
  final NativeFrameSnapshot snapshot; int pins=1;
  Owner(NativeFrameSnapshot s) {snapshot=s;}
  synchronized void retain(){if(pins==0)throw new IllegalStateException("closed document");if(pins==Integer.MAX_VALUE)throw new IllegalStateException("document pin capacity exhausted");pins++;}
  synchronized void release(){if(--pins==0)snapshot.close();}
 }
 private final Owner owner;
 private boolean closed;
 public final List<Long> identity;
 public final Map<Long,Element> elements;
 public final List<Element> allNodes, fixedLayer;
 public final List<?> scrolls;
 public final Element root;
 public final CanvasBackground canvas;
 public final String currentUrl;
 public final String currentTitle;
 public final boolean canGoBack;
 public final NativeFrameSnapshot.Record source;
 public NativeDocument(NativeStyleFrame.Frame frame) {this(frame.project());}
 public NativeDocument(NativeFrameSnapshot owningSnapshot) {
  owner=new Owner(Objects.requireNonNull(owningSnapshot));
  try {
   source=owningSnapshot.document;identity=owningSnapshot.identity;
   currentUrl=(String)required(source,"current_url");canGoBack=flag(source,"can_go_back");
   Map<Long,Semantic> semantics=new LinkedHashMap<>();
   for(ViewMirror.Node n:owningSnapshot.semantics)if(semantics.put(n.id,new Semantic(n))!=null)throw new IllegalArgumentException("duplicate semantic ID");
   Map<Long,Element> map=new LinkedHashMap<>();
   for(Object o:(List<?>)required(source,"all_nodes")) {
    NativeFrameSnapshot.Record r=(NativeFrameSnapshot.Record)o;
    long id=integer(r,"id"); Element e=new Element(r,semantics.get(id));
    if(map.put(id,e)!=null)throw new IllegalArgumentException("duplicate C node ID");
   }
   for(Element e:map.values())e.link(map);
   elements=Collections.unmodifiableMap(map);allNodes=Collections.unmodifiableList(new ArrayList<>(map.values()));
   root=lookup(map,required(source,"root"));fixedLayer=links(map,(List<?>)required(source,"fixed_layer"));
   scrolls=(List<?>)required(source,"scrolls");
   canvas=new CanvasBackground(owningSnapshot.canvas,map);
   String resolvedTitle=null;
   Object rawTitle=source.get("current_title");
   if(rawTitle instanceof String&&!((String)rawTitle).isEmpty()){
    resolvedTitle=(String)rawTitle;
   }else{
    for(Element e:allNodes){
     NativeSemantic.Router router=NativeSemantic.router(e);
     if(router!=null&&router.title!=null&&!router.title.isEmpty()){
      resolvedTitle=router.title;
      break;
     }
    }
   }
   currentTitle=resolvedTitle;
  } catch(Throwable failure) {owner.release();throw failure;}
 }
 private NativeDocument(NativeDocument d) {
  owner=d.owner;owner.retain();identity=d.identity;elements=d.elements;allNodes=d.allNodes;
  fixedLayer=d.fixedLayer;scrolls=d.scrolls;root=d.root;canvas=d.canvas;source=d.source;currentUrl=d.currentUrl;currentTitle=d.currentTitle;canGoBack=d.canGoBack;
 }
 public synchronized NativeDocument deepSnapshot(){checkOpen();return new NativeDocument(this);}
 public synchronized void checkOpen(){if(closed)throw new IllegalStateException("closed document pin");}
 public synchronized Element element(long id){checkOpen();return elements.get(id);}
 public synchronized int[] filterOutset(long node,boolean backdrop,double scale){checkOpen();return owner.snapshot.filterOutset(node,backdrop,scale);}
 public synchronized boolean applyFilter(long node,boolean backdrop,byte[] rgba,int width,int height,double scale,boolean edgeClamp){checkOpen();return owner.snapshot.applyFilter(node,backdrop,rgba,width,height,scale,edgeClamp);}
 public synchronized boolean applyMask(long node,byte[] rgba,int width,int height,double boxX,double boxY,double scale){checkOpen();return owner.snapshot.applyMask(node,rgba,width,height,boxX,boxY,scale);}
 public synchronized int bgFlags(long node){checkOpen();return owner.snapshot.bgFlags(node);}
 public synchronized boolean renderBackground(long node,byte[] rgba,int width,int height,double scale,byte[] textMask){checkOpen();return owner.snapshot.renderBackground(node,rgba,width,height,scale,textMask);}
 public synchronized double[] borderImageOutsets(long node){checkOpen();return owner.snapshot.borderImageOutsets(node);}
 public synchronized boolean renderBorderImage(long node,byte[] rgba,int width,int height,double scale,byte[] extRgba,int extW,int extH){checkOpen();return owner.snapshot.renderBorderImage(node,rgba,width,height,scale,extRgba,extW,extH);}
 public synchronized boolean blendComposite(long node,byte[] dstRgba,byte[] srcRgba,int width,int height,float opacity){checkOpen();return owner.snapshot.blendComposite(node,dstRgba,srcRgba,width,height,opacity);}
 public synchronized double[] resolveTransform(long node){checkOpen();return owner.snapshot.resolveTransform(node);}
 public synchronized byte[] warpTransform(byte[] srcRgba,int srcW,int srcH,double ux0,double uy0,double srcScale,double[] mat16,int clipX0,int clipY0,int clipX1,int clipY1,int[] outBounds4){checkOpen();return owner.snapshot.warpTransform(srcRgba,srcW,srcH,ux0,uy0,srcScale,mat16,clipX0,clipY0,clipX1,clipY1,outBounds4);}
 public synchronized double[] clipPathCommands(long node){checkOpen();return owner.snapshot.clipPathCommands(node);}
 public synchronized byte[] patchFontPalette(long node,byte[] sfnt){checkOpen();return owner.snapshot.patchFontPalette(node,sfnt);}
 /** Exact provenance of the installed semantic frame; commit clocks are deliberately not substituted. */
 public synchronized boolean matches(dev.lakeport.runtime.Wire2.Epoch epoch,long generation) {
  checkOpen();return identity.size()==4&&identity.get(0)==epoch.owner&&identity.get(1)==epoch.lifetime
   &&identity.get(2)==epoch.reload&&identity.get(3)==generation;
 }
 @Override public synchronized void close(){if(!closed){closed=true;owner.release();}}
 /** C-selected canvas source and positioning box. No Java CSS matching or propagation. */
 public static final class CanvasBackground {
  public final Element source,positioningBox;
  public final int backgroundColor;
  public final boolean suppressHtmlBackground,suppressBodyBackground;
  private CanvasBackground(NativeFrameSnapshot.Record r,Map<Long,Element> nodes){
   source=lookup(nodes,required(r,"source"));positioningBox=lookup(nodes,required(r,"positioning_box"));
   backgroundColor=(int)integer(r,"background_color");
   suppressHtmlBackground=flag(r,"suppress_html_background");suppressBodyBackground=flag(r,"suppress_body_background");
  }
 }
 private static Element lookup(Map<Long,Element> map,Object id){if(id==null)return null;Element e=map.get((Long)id);if(e==null)throw new IllegalArgumentException("dangling C node: "+id);return e;}
 private static List<Element> links(Map<Long,Element> map,List<?> ids){List<Element> result=new ArrayList<>();for(Object id:ids)result.add(lookup(map,id));return Collections.unmodifiableList(result);}
 /** C uses null for absent painted text. Android text widgets consume an empty string. */
 private static String paintedText(NativeFrameSnapshot.Record record,String field){Object value=required(record,field);return value==null?"":(String)value;}
 /** Complete canonical semantic payload, recursively frozen; no LPST reconstruction. */
 public static final class Semantic {
  public final long id; public final String type,label,value,error;public final boolean enabled;
  public final Long parent;public final List<Long> children;public final List<?> element;
  Semantic(ViewMirror.Node n){id=n.id;type=n.type;label=n.label;value=n.value;error=n.error;enabled=n.enabled;parent=n.parent;children=Collections.unmodifiableList(new ArrayList<>(n.children));element=n.element==null?null:(List<?>)freeze(n.element);}
  /** Immutable opaque canonical bytes. Consumers acquire independent mutable copies. */
  public static final class Bytes {
   private final byte[] value;
   private Bytes(byte[] bytes){value=bytes.clone();}
   public byte[] copyBytes(){return value.clone();}
   @Override public boolean equals(Object other){return other instanceof Bytes&&Arrays.equals(value,((Bytes)other).value);}
   @Override public int hashCode(){return Arrays.hashCode(value);}
  }
  private static Object freeze(Object v){
   if(v instanceof Object[])return freeze(Arrays.asList((Object[])v));
   if(v instanceof List<?>){List<Object> out=new ArrayList<>();for(Object x:(List<?>)v)out.add(freeze(x));return Collections.unmodifiableList(out);}
   if(v instanceof byte[])return new Bytes((byte[])v);
   return v;
  }
  /** Fresh canonical arrays for a single SDK consumer; no arrays are shared with this document. */
  public Object[] copyCanonical(){return element==null?null:(Object[])copy(element);}
  private static Object copy(Object v){
   if(v instanceof Bytes)return ((Bytes)v).copyBytes();
   if(v instanceof List<?>){List<?> l=(List<?>)v;Object[] out=new Object[l.size()];for(int i=0;i<out.length;i++)out[i]=copy(l.get(i));return out;}
   return v;
  }

 }
 public static final class Element {
  public final NativeFrameSnapshot.Record source;
  public final Semantic semantic;
  public final NativePaintStyle paint,placeholderPaint,selectionPaint;
  public final NativePaintStyle.PaintFacts paint_facts;
  public final long id;
  private Element parent,domParent,hostParent;
  private List<Element> children,hostChildren;
  public Element parent(){return parent;}public Element domParent(){return domParent;}public Element hostParent(){return hostParent;}
  public List<Element> children(){return children;}public List<Element> hostChildren(){return hostChildren;}
  public final double abs_x;
  public final double abs_y;
  public final NativeFrameSnapshot.Record anim;
  public final boolean anim_live;
  public final long child_count;
  public final long col_rule_count;
  public final List<?> col_rules;
  public final String display_text;
  public final long drag_payload_id;
  public final boolean draggable;
  public final boolean drop_target;
  public final long drop_zone_id;
  public final boolean enabled;
  public final double error_height;
  public final String error_text;
  public final double height;
  public final long host_child_count;
  public final boolean in_fixed_layer;
  public final boolean is_pseudo;
  public final String kind;
  public final boolean laid_out;
  public final boolean marker_explicit_content;
  public final long mirror_id;
  public final boolean multiline;
  public final boolean native_mounted;
  public final double pad_bottom;
  public final double pad_left;
  public final double pad_right;
  public final double pad_top;
  public final String placeholder;
  public final String placeholder_display_text;
  public final double scroll_height;
  public final double scroll_offset_x;
  public final double scroll_offset_y;
  public final double scroll_width;
  public final boolean scroll_x;
  public final boolean scroll_y;
  public final double scrollbar_gutter_bottom;
  public final double scrollbar_gutter_left;
  public final double scrollbar_gutter_right;
  public final int selection_start;
  public final int selection_end;
  public final boolean suppress_background;
  public final boolean suppress_borders;
  public final boolean svg_container;
  public final boolean svg_shape;
  public final List<?>  svg_viewbox;
  public final String text;
  public final long tree_order;
  public final double width;
  public final double x;
  public final double y;
  private Element(NativeFrameSnapshot.Record r,Semantic semantic){source=r;this.semantic=semantic;id=integer(r,"id");
   paint_facts=new NativePaintStyle.PaintFacts(record(r,"paint_facts"));
   paint=new NativePaintStyle(record(r,"style"),record(r,"visual"),paint_facts,false);
   NativeFrameSnapshot.Record p=record(r,"placeholder_style");placeholderPaint=p==null?null:new NativePaintStyle(p,null,paint_facts,true);
   NativeFrameSnapshot.Record sel=record(r,"selection_style");selectionPaint=sel==null?null:new NativePaintStyle(sel,null,paint_facts,false);
   abs_x=number(r,"abs_x");
   abs_y=number(r,"abs_y");
   anim=record(r,"anim");
   anim_live=flag(r,"anim_live");
   child_count=integer(r,"child_count");
   col_rule_count=integer(r,"col_rule_count");
   col_rules=(List<?>)required(r,"col_rules");
   display_text=paintedText(r,"display_text");
   drag_payload_id=integer(r,"drag_payload_id");
   draggable=flag(r,"draggable");
   drop_target=flag(r,"drop_target");
   drop_zone_id=integer(r,"drop_zone_id");
   enabled=flag(r,"enabled");
   error_height=number(r,"error_height");
   error_text=paintedText(r,"error_text");
   height=number(r,"height");
   host_child_count=integer(r,"host_child_count");
   in_fixed_layer=flag(r,"in_fixed_layer");
   is_pseudo=flag(r,"is_pseudo");
   kind=symbol(r,"kind","LP_LN_BOX","LP_LN_TEXT","LP_LN_BUTTON","LP_LN_INPUT");
   laid_out=flag(r,"laid_out");
   marker_explicit_content=flag(r,"marker_explicit_content");
   mirror_id=integer(r,"mirror_id");
   multiline=flag(r,"multiline");
   native_mounted=flag(r,"native_mounted");
   pad_bottom=number(r,"pad_bottom");
   pad_left=number(r,"pad_left");
   pad_right=number(r,"pad_right");
   pad_top=number(r,"pad_top");
   placeholder=paintedText(r,"placeholder");
   placeholder_display_text=paintedText(r,"placeholder_display_text");
   scroll_height=number(r,"scroll_height");
   scroll_offset_x=number(r,"scroll_offset_x");
   scroll_offset_y=number(r,"scroll_offset_y");
   scroll_width=number(r,"scroll_width");
   scroll_x=flag(r,"scroll_x");
   scroll_y=flag(r,"scroll_y");
   scrollbar_gutter_bottom=number(r,"scrollbar_gutter_bottom");
   scrollbar_gutter_left=number(r,"scrollbar_gutter_left");
   scrollbar_gutter_right=number(r,"scrollbar_gutter_right");
   selection_start=(int)integer(r,"selection_start");
   selection_end=(int)integer(r,"selection_end");
   suppress_background=flag(r,"suppress_background");
   suppress_borders=flag(r,"suppress_borders");
   svg_container=flag(r,"svg_container");
   svg_shape=flag(r,"svg_shape");
   svg_viewbox=(List<?>)required(r,"svg_viewbox");
   text=paintedText(r,"text");
   tree_order=integer(r,"tree_order");
   width=number(r,"width");
   x=number(r,"x");
   y=number(r,"y");
  }
  public boolean hasSelectionColors(){
   if(selectionPaint!=null&&(selectionPaint.author_bg||selectionPaint.author_color||selectionPaint.text_shadow_count>0||!selectionPaint.text_decoration_color_is_current))return true;
   return selection_end>selection_start;
  }
  public int selectionBgColor(){
   if(selectionPaint!=null&&(selectionPaint.author_bg||selectionPaint.author_color||selectionPaint.text_shadow_count>0||!selectionPaint.text_decoration_color_is_current)){
    return selectionPaint.author_bg?selectionPaint.background_color:0x00000000;
   }
   return selection_end>selection_start?0xFF3390FF:0x00000000;
  }
  public int selectionFgColor(){
   if(selectionPaint!=null&&(selectionPaint.author_bg||selectionPaint.author_color||selectionPaint.text_shadow_count>0||!selectionPaint.text_decoration_color_is_current)){
    return selectionPaint.author_color?selectionPaint.color:paint.finalColor("color");
   }
   return selection_end>selection_start?0xFFFFFFFF:paint.finalColor("color");
  }
  private void link(Map<Long,Element> map){parent=lookup(map,required(source,"parent"));domParent=lookup(map,required(source,"dom_parent"));hostParent=lookup(map,required(source,"host_parent"));children=links(map,(List<?>)required(source,"children"));hostChildren=links(map,(List<?>)required(source,"host_children"));}
 }
}
