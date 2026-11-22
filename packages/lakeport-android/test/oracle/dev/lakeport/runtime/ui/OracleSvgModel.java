package dev.lakeport.runtime.ui;
import dev.lakeport.runtime.css.StyledNode;
import java.util.*;
/** Test-only semantic adapter. All SVG paint/path algorithms execute production SvgModel. */
public final class OracleSvgModel {
    private OracleSvgModel() {}
    public interface ColorLookup { int colorOf(StyledNode node); }
    public static boolean isContainer(StyledNode n) { return SvgModel.parseViewBox(SemanticElement.svg(n,"viewBox")) != null; }
    public static boolean isShape(StyledNode n) { return SemanticElement.is(n,"svg") && SemanticElement.field(n,1) != null; }
    public static SvgModel.Drawing resolveTree(StyledNode n, ColorLookup colors) {
        return n == null ? null : SvgModel.resolveTree(new Source(n, colors));
    }
    public static SvgModel.Drawing resolve(StyledNode n, int color, List<? extends StyledNode> shapes, int[] colors) {
        Map<StyledNode,Integer> map = new IdentityHashMap<>();
        if (shapes != null && colors != null) for (int i=0;i<Math.min(shapes.size(),colors.length);i++) map.put(shapes.get(i),colors[i]);
        if (n == null) return null;
        Source root = new Source(n, node -> map.getOrDefault(node,color));
        root.topChildren = shapes;
        root.hasTopChildren = true;
        return SvgModel.resolveTree(root);
    }
    private static final class Source implements SvgModel.PaintSource {
        final StyledNode node; final ColorLookup colors;
        List<? extends StyledNode> topChildren; boolean hasTopChildren;
        Source(StyledNode node, ColorLookup colors) { this.node=node; this.colors=colors; }
        public String kind() { return SemanticElement.is(node,"svg") ? SemanticElement.field(node,1) : null; }
        public String attribute(String name) { return SemanticElement.svg(node,name); }
        public boolean displayNone() { return node instanceof StyledDocument.Element && ((StyledDocument.Element)node).computed != null && ((StyledDocument.Element)node).computed.isNone(); }
        public int color() { return colors == null ? 0xff000000 : colors.colorOf(node); }
        public List<SvgModel.PaintSource> children() {
            List<SvgModel.PaintSource> out=new ArrayList<>();
            List<? extends StyledNode> children = hasTopChildren ? topChildren : node.styleChildren();
            if (children != null) for (StyledNode child:children) out.add(new Source(child,colors));
            return out;
        }
    }
}
