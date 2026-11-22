package dev.lakeport.runtime;

import dev.lakeport.runtime.css.StyledNode;
import dev.lakeport.runtime.css.TagKind;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Builder-style {@link StyledNode} for cascade unit tests. */
final class TestNode implements StyledNode, dev.lakeport.runtime.ui.SemanticElement.Source {
    final int tag;
    TestNode parent;
    TestNode selectorOriginNode;
    final List<String> classes = new ArrayList<String>();
    final Map<String, String> attrs = new HashMap<String, String>();
    final List<String[]> vars = new ArrayList<String[]>();
    final List<TestNode> children = new ArrayList<TestNode>();
    int pseudo;

    TestNode(int tag) { this.tag = tag; }

    static TestNode doc() { return new TestNode(TagKind.DOCUMENT); }

    TestNode child(int tag, String... cls) {
        TestNode c = new TestNode(tag);
        c.parent = this;
        c.classes.addAll(Arrays.asList(cls));
        children.add(c);
        return c;
    }

    TestNode attr(String k, String v) {
        attrs.put(k, v);
        return this;
    }

    private String svgKind;
    private final Map<String,String> svgAttrs=new java.util.LinkedHashMap<>();
    TestNode svg(String key,String value) {
        if(key.equals("kind"))svgKind=value;else svgAttrs.put(key.replace("strokeWidth","stroke-width").replace("strokeLinecap","stroke-linecap").replace("strokeLinejoin","stroke-linejoin").replace("fillRule","fill-rule").replace("clipPath","clip-path").replace("stopColor","stop-color").replace("stopOpacity","stop-opacity"),value);
        return this;
    }
    @Override public Object[] semanticElement() {
        if(svgKind==null)return null;
        Object[] pairs=new Object[svgAttrs.size()];int i=0;
        for(Map.Entry<String,String> p:svgAttrs.entrySet())pairs[i++]=new Object[]{(long)java.util.Arrays.asList("viewBox","d","cx","cy","r","x","y","width","height","rx","ry","x1","y1","x2","y2","points","fill","stroke","stroke-width","stroke-linecap","stroke-linejoin","fill-rule","clip-rule","opacity","transform","fill-opacity","stroke-opacity","clip-path","id","offset","stop-color","stop-opacity","gradientUnits","gradientTransform","fx","fy","clipPathUnits").indexOf(p.getKey()),p.getValue()};
        return new Object[]{new Object[]{4L,new Object[]{(long)java.util.Arrays.asList("svg","path","circle","rect","line","polyline","polygon","ellipse","g","defs","linearGradient","radialGradient","clipPath","stop").indexOf(svgKind),pairs}},"",true,new Object[0],null,null,new Object[]{"",new Object[0],new Object[0]},null,null};
    }

    TestNode var(String k, String v) {
        vars.add(new String[] {k, v});
        return this;
    }

    TestNode state(int p) {
        pseudo = p;
        return this;
    }

    @Override public int tagKind() { return tag; }
    @Override public StyledNode styleParent() { return parent; }
    @Override public StyledNode selectorOrigin() { return selectorOriginNode != null ? selectorOriginNode : this; }
    @Override public List<? extends StyledNode> styleChildren() { return children; }
    @Override public boolean hasClass(String name) { return classes.contains(name); }
    @Override public List<String> classList() { return classes; }
    @Override public String dataAttr(String name) { return attrs.get(name); }
    @Override public int pseudoState() { return pseudo; }
    @Override public List<String[]> inlineCustomProperties() { return vars; }
}
