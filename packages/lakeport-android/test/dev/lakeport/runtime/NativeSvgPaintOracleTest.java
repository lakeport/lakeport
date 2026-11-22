package dev.lakeport.runtime;
import dev.lakeport.runtime.ui.OracleSvgModel;
import dev.lakeport.runtime.css.TagKind;
import dev.lakeport.runtime.ui.SvgModel;
/** Preserves attribute projection behavior while live input ownership changes. */
public final class NativeSvgPaintOracleTest {
 private NativeSvgPaintOracleTest() {}
 public static void main(String[] args) {
  TestNode svg=TestNode.doc().child(TagKind.DIV).svg("kind","svg").svg("viewBox","0 0 24 24").svg("fill","currentColor");
  TestNode group=svg.child(TagKind.DIV).svg("kind","g").svg("transform","translate(2 3)");
  TestNode path=group.child(TagKind.DIV).svg("kind","path").svg("d","M0 0 A1 1 0 0 0 1 1");
  group.child(TagKind.DIV).svg("kind","ellipse");
  SvgModel.Drawing drawing=OracleSvgModel.resolveTree(svg,n -> n==path?0x80402010:0xffabcdef);
  if(drawing==null||drawing.shapes.size()!=1||drawing.skipped!=1)throw new AssertionError("arc and invalid primitive");
  SvgModel.Shape shape=drawing.shapes.get(0);
  if(shape.fill!=0x80402010L||shape.transform[4]!=2||shape.transform[5]!=3)throw new AssertionError("descendant currentColor and group transform");
  if(SvgModel.resolveTree((dev.lakeport.runtime.ui.NativeDocument.Element)null)!=null)throw new AssertionError("null live root");
  System.out.println("NativeSvgPaintOracleTest PASS: arc, rejected primitive, nested transform, per-node currentColor");
 }
}
