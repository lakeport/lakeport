package dev.lakeport.runtime.ui;

import dev.lakeport.runtime.css.StyledNode;
import dev.lakeport.runtime.plugin.NativeProperties;

/** Accessors over the normalized shared-C DTO, deliberately without wire validation. */
public final class SemanticElement {
    public interface Source { Object[] semanticElement(); }
    private SemanticElement() {}
    public static Object[] props(StyledNode node) {
        if(node instanceof Source)return ((Source)node).semanticElement();
        if(!(node instanceof StyledDocument.Element))return null;
        dev.lakeport.runtime.ViewMirror.Node n=((StyledDocument.Element)node).node();
        return n==null?null:n.element;
    }
    public static Object[] content(StyledNode n) { Object[] p=props(n);return p==null?null:(Object[])p[0]; }
    public static boolean is(StyledNode n,String kind) { Object[] c=content(n);return c!=null && kind.equals(new String[]{"container","button","input","image","svg","nativeView","text"}[((Number)c[0]).intValue()]); }
    public static String field(StyledNode n,int i) { Object[] c=content(n);if(c==null)return null;int tag=((Number)c[0]).intValue();Object value=tag>=3&&tag<=5?((Object[])c[1])[i-1]:c[i];if(tag==4&&i==1)return new String[]{"svg","path","circle","rect","line","polyline","polygon","ellipse","g","defs","linearGradient","radialGradient","clipPath","stop"}[((Number)value).intValue()];if(tag==3&&i==3)return new String[]{"contain","cover","fill","none","scale-down"}[((Number)value).intValue()];return (String)value; }
    public static Object[] router(StyledNode n) { Object[] p=props(n);return p==null?null:(Object[])p[4]; }
    public static Object[] flip(StyledNode n) { Object[] p=props(n);if(p==null||p[5]==null)return null;Object[] f=(Object[])p[5];return new Object[]{f[0],f[1].toString(),new String[]{"linear","ease","easeIn","easeOut","easeInOut"}[((Number)f[2]).intValue()]}; }
    public static boolean allows(StyledNode n,String kind) { Object[] p=props(n);if(p==null || !((Boolean)p[2]))return false;for(Object k:(Object[])p[3])if(kind.equals(SemanticEvents.KINDS[((Number)k).intValue()]))return true;return false; }
    public static NativeProperties nativeProperties(StyledNode n) { return new NativeProperties((Object[])((Object[])content(n)[1])[1]); }
    public static String svg(StyledNode n,String key) {
        if(!is(n,"svg"))return null;
        for(Object entry:(Object[])((Object[])content(n)[1])[1]) { Object[] p=(Object[])entry;if(key.equals(new String[]{"viewBox","d","cx","cy","r","x","y","width","height","rx","ry","x1","y1","x2","y2","points","fill","stroke","stroke-width","stroke-linecap","stroke-linejoin","fill-rule","clip-rule","opacity","transform","fill-opacity","stroke-opacity","clip-path","id","offset","stop-color","stop-opacity","gradientUnits","gradientTransform","fx","fy","clipPathUnits"}[((Number)p[0]).intValue()]))return (String)p[1]; }
        return null;
    }
}
