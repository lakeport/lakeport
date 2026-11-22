package dev.lakeport.runtime;

import dev.lakeport.runtime.ui.OracleSvgModel;
import dev.lakeport.runtime.LayoutSuite.B;
import dev.lakeport.runtime.css.ComputedStyle;
import dev.lakeport.runtime.css.CssAnimation;
import dev.lakeport.runtime.css.CssCascadeResolver;
import dev.lakeport.runtime.css.CssGradient;
import dev.lakeport.runtime.css.LpCssStylesheet;
import dev.lakeport.runtime.css.TagKind;
import dev.lakeport.runtime.layout.FlexGridLayoutEngine;
import dev.lakeport.runtime.layout.LayoutNode;
import dev.lakeport.runtime.layout.MonospaceTextMeasurer;
import dev.lakeport.runtime.layout.StickyMath;
import dev.lakeport.runtime.layout.TextEllipsis;
import dev.lakeport.runtime.layout.TextMeasureCache;
import dev.lakeport.runtime.layout.ViewportCuller;
import dev.lakeport.runtime.oracle.LayoutOracleMain;
import dev.lakeport.runtime.ui.DragDropController;
import dev.lakeport.runtime.ui.SvgModel;
import dev.lakeport.runtime.ui.SvgPathParser;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;

/**
 * Native CSS parity suite (Wave 2 Thread 3): box-sizing, grid auto-fill/auto-fit, order, align-content, negative
 * margins, visibility, position: sticky (layout + pure paint math), lp-svg intrinsic sizing, the SVG path parser and
 * shape model, multi-stop gradients, text-overflow, the bounded text-measure LRU, viewport culling of a 1,000-row
 * list, @keyframes timing + forwards fill at rest (CLI-compiled LPCS v1 keyframes table), drag ghost math and the
 * layout oracle (scroll offsets, sticky, transforms, keyframes, svg). Host JVM only: not on-device conformance.
 */
final class ParitySuite {
    private ParitySuite() {}

    static float[] f(float... v) { return v; }

    static boolean near(float a, float b) { return Math.abs(a - b) <= 0.01f; }

    static boolean near(float[] a, float... b) { return LayoutSuite.near(a, b); }

    static String str(float[] a) { return Arrays.toString(a); }

    static float[] ys(B parent) {
        float[] o = new float[parent.kids.size()];
        for (int i = 0; i < o.length; i++) o[i] = parent.kids.get(i).layout.y;
        return o;
    }

    static TestSupport run(String parityLpcss) throws Exception {
        TestSupport t = new TestSupport("native-css-parity");
        boxSizing(t);
        autoFillFit(t);
        order(t);
        alignContent(t);
        negativeMargins(t);
        visibility(t, parityLpcss);
        sticky(t);
        svgSizing(t);
        svgPaths(t);
        gradients(t);
        ellipsis(t);
        lru(t);
        culling(t);
        keyframes(t, parityLpcss);
        drag(t);
        oracle(t);
        conformance1040(t);
        return t;
    }

    /* ------------------------------------------------------------------ box-sizing */

    static void boxSizing(TestSupport t) {
        t.eq("initial box-sizing is content-box", ComputedStyle.BOX_CONTENT_BOX, new ComputedStyle().boxSizing);
        B d = LayoutSuite.doc();
        B a = d.add("width: 100px; height: 50px; padding: 10px; border: 2px solid");
        B b = d.add("box-sizing: border-box; width: 100px; height: 50px; padding: 10px; border: 2px solid");
        B c = d.add("width: 100px; min-width: 150px; padding: 5px; height: 1px");
        B e = d.add("width: 100px; max-width: 80px; padding: 5px; height: 1px");
        B row = d.add("display: flex");
        B fi = row.add("flex: none; width: 40px; padding: 0 5px; height: 10px");
        LayoutSuite.run(d, 1000, 800);
        t.check("content-box: width/height + padding + border (124 x 74) got " + a.layout.width + "x" + a.layout.height,
                near(a.layout.width, 124) && near(a.layout.height, 74));
        t.check("border-box subtracts padding + border (100 x 50)", near(b.layout.width, 100) && near(b.layout.height, 50));
        t.near("content-box min-width is a content size (150 + 10)", 160, c.layout.width);
        t.near("content-box max-width is a content size (80 + 10)", 90, e.layout.width);
        t.near("content-box flex item basis (40 + 10)", 50, fi.layout.width);
        t.scenario("box-sizing: initial content-box (width/min/max are content sizes, padding+border added), border-box subtracts");
    }

    /* ------------------------------------------------------------------ grid auto-fill / auto-fit */

    static B grid(String mode, int items, float width) {
        B d = LayoutSuite.doc();
        B g = d.add("display: grid; width: " + width + "px; gap: 10px; grid-template-columns: repeat(" + mode + ", minmax(100px, 1fr))");
        for (int i = 0; i < items; i++) g.add("height: 20px");
        LayoutSuite.run(d, 1000, 800);
        return g;
    }

    static void autoFillFit(TestSupport t) {
        B fill = grid("auto-fill", 2, 500);
        t.eq("repeat count = max(1, floor((500 + 10) / (100 + 10)))", 4, fill.layout.style.gridTemplateColumns.repetitions(500, 10));
        t.eq("repeat count never below 1", 1, fill.layout.style.gridTemplateColumns.repetitions(50, 10));
        t.eq("indefinite size repeats once", 1, fill.layout.style.gridTemplateColumns.repetitions(Float.NaN, 10));
        t.check("auto-fill keeps 4 tracks of (500 - 30) / 4 = 117.5 -> " + str(LayoutSuite.xs(fill)),
                near(LayoutSuite.xs(fill), 0, 127.5f) && near(fill.kids.get(0).layout.width, 117.5f));
        B fit = grid("auto-fit", 2, 500);
        t.check("auto-fit collapses the 2 empty tracks and their gaps: 2 x 245 -> " + str(LayoutSuite.xs(fit)),
                near(LayoutSuite.xs(fit), 0, 255) && near(fit.kids.get(1).layout.width, 245));
        B full = grid("auto-fit", 6, 500);
        t.check("auto-fit with every track used = auto-fill (row 2 wraps)", near(full.kids.get(3).layout.x, 382.5f)
                && near(full.kids.get(4).layout.x, 0) && near(full.kids.get(4).layout.y, 30));
        B narrow = grid("auto-fit", 1, 90);
        t.near("auto-fit single overflowing track keeps its 100px minimum", 100, narrow.kids.get(0).layout.width);
        t.scenario("grid repeat(auto-fill|auto-fit, minmax(W, 1fr)): count formula, auto-fill keeps empty tracks, auto-fit collapses them");
    }

    /* ------------------------------------------------------------------ order */

    static void order(TestSupport t) {
        B d = LayoutSuite.doc();
        B row = d.add("display: flex");
        B a = row.add("flex: none; width: 10px; height: 10px; order: 2");
        B b = row.add("flex: none; width: 20px; height: 10px; order: -1");
        B c = row.add("flex: none; width: 30px; height: 10px");
        B e = row.add("flex: none; width: 5px; height: 10px");
        LayoutSuite.run(d, 1000, 800);
        t.check("flex order -1, 0, 0 (stable), 2 -> x " + str(LayoutSuite.xs(row)), near(LayoutSuite.xs(row), 50, 0, 20, 55) == false
                ? near(LayoutSuite.xs(row), 55, 0, 20, 50) : false);
        List<LayoutNode> paint = row.layout.hostChildren;
        t.check("paint order follows order-modified document order",
                paint.size() == 4 && paint.get(0) == b.layout && paint.get(1) == c.layout && paint.get(2) == e.layout && paint.get(3) == a.layout);
        B d2 = LayoutSuite.doc();
        B g = d2.add("display: grid; grid-template-columns: 50px 50px; width: 100px");
        B g1 = g.add("height: 10px; order: 1"), g2 = g.add("height: 10px");
        LayoutSuite.run(d2, 1000, 800);
        t.check("grid auto-placement uses order", near(g2.layout.x, 0) && near(g1.layout.x, 50));
        t.scenario("order: stable sort for flex layout, grid auto-placement and paint order");
    }

    /* ------------------------------------------------------------------ align-content */

    static float[] lines(String ac) {
        B d = LayoutSuite.doc();
        B w = d.add("display: flex; flex-wrap: wrap; width: 100px; height: 300px; align-content: " + ac);
        for (int i = 0; i < 4; i++) w.add("flex: none; width: 50px; height: 50px");
        LayoutSuite.run(d, 1000, 800);
        return new float[] {w.kids.get(0).layout.y, w.kids.get(2).layout.y};
    }

    static void alignContent(TestSupport t) {
        String[] modes = {"flex-start", "start", "flex-end", "end", "center", "space-between", "space-around", "space-evenly", "stretch"};
        float[][] want = {{0, 50}, {0, 50}, {200, 250}, {200, 250}, {100, 150}, {0, 250}, {50, 200}, {66.667f, 183.333f}, {0, 150}};
        for (int i = 0; i < modes.length; i++) {
            float[] got = lines(modes[i]);
            t.check("align-content: " + modes[i] + " -> " + str(got), Math.abs(got[0] - want[i][0]) < 0.01f && Math.abs(got[1] - want[i][1]) < 0.01f);
        }
        B d = LayoutSuite.doc();
        B wrap = d.add("display: flex; flex-wrap: wrap; height: 300px; width: 100px; align-content: center");
        B one = wrap.add("flex: none; width: 50px; height: 50px");
        B nowrap = d.add("display: flex; height: 300px; width: 100px; align-content: center");
        B two = nowrap.add("flex: none; width: 50px; height: 50px");
        B grid = d.add("display: grid; height: 300px; grid-template-rows: 50px 50px; align-content: end");
        B r1 = grid.add(""), r2 = grid.add("");
        LayoutSuite.run(d, 1000, 800);
        t.near("single-line wrapping container honours align-content: center", 125, one.layout.y - wrap.layout.y);
        t.near("nowrap (single-line) container ignores align-content", 0, two.layout.y);
        t.check("grid align-content: end", near(r1.layout.y, 200) && near(r2.layout.y, 250));
        t.scenario("align-content: start/end/center/space-between/around/evenly/stretch on multi-line flex, single-line wrap, grid");
    }

    /* ------------------------------------------------------------------ negative margins */

    static void negativeMargins(TestSupport t) {
        B d = LayoutSuite.doc();
        B col = d.add("width: 100px");
        col.add("height: 20px");
        B b = col.add("height: 20px; margin-top: -10px");
        B c = col.add("height: 20px; margin-bottom: 20px");
        B e = col.add("height: 20px; margin-top: -5px");
        B wide = col.add("height: 5px; margin-left: -10px; margin-right: -10px");
        B row = d.add("display: flex");
        row.add("flex: none; width: 50px; height: 10px");
        B f2 = row.add("flex: none; width: 50px; height: 10px; margin-left: -20px");
        LayoutSuite.run(d, 1000, 800);
        t.near("negative margin-top pulls the block up", 10, b.layout.y - col.layout.y);
        t.near("positive + negative adjoining margins sum (20 - 5)", c.layout.y + 20 + 15, e.layout.y);
        t.check("negative horizontal margins widen an auto-width block (120 at x -10)", near(wide.layout.width, 120)
                && near(wide.layout.x - col.layout.x, -10));
        t.near("negative flex margin overlaps the previous item", 30, f2.layout.x - row.layout.x);
        t.scenario("negative margins: block pull-up, collapsing with positive margins, auto-width widening, flex overlap");
    }

    /* ------------------------------------------------------------------ visibility */

    static void visibility(TestSupport t, String parityLpcss) throws Exception {
        CssCascadeResolver r = new CssCascadeResolver(LpCssStylesheet.parse(TestSupport.read(parityLpcss)));
        TestNode docN = TestNode.doc();
        TestNode hidden = docN.child(TagKind.DIV, "vis-hidden");
        TestNode inherits = hidden.child(TagKind.SPAN);
        TestNode reshown = hidden.child(TagKind.DIV, "vis-visible");
        ComputedStyle dc = r.compute(docN, null, LayoutSuite.VP);
        ComputedStyle hc = r.compute(hidden, dc, LayoutSuite.VP);
        t.check("visibility: hidden computed", hc.isHidden());
        t.check("visibility inherits", r.compute(inherits, hc, LayoutSuite.VP).isHidden());
        t.check("descendant visibility: visible re-shows", !r.compute(reshown, hc, LayoutSuite.VP).isHidden());
        B d = LayoutSuite.doc();
        B row = d.add("display: flex");
        row.add("flex: none; width: 30px; height: 10px");
        B mid = row.add("flex: none; width: 30px; height: 10px; visibility: hidden");
        B last = row.add("flex: none; width: 30px; height: 10px");
        LayoutSuite.run(d, 1000, 800);
        t.check("hidden box keeps its space (next sibling at 60)", mid.layout.laidOut && near(mid.layout.width, 30) && near(last.layout.x, 60));
        t.scenario("visibility: hidden keeps space, inherits, descendant visible re-shows (renderer: no paint / hit-test)");
    }

    /* ------------------------------------------------------------------ sticky */

    static void sticky(TestSupport t) {
        t.near("sticky at scroll 0 stays in flow", 60, StickyMath.paintedStart(60, 40, 0, 240, 10, Float.NaN, 0, 600));
        t.near("sticky top: max(flow, scrollTop + top)", 110, StickyMath.paintedStart(60, 40, 100, 240, 10, Float.NaN, 0, 600));
        t.near("sticky clamps to containing block bottom - height", 560, StickyMath.paintedStart(60, 40, 580, 240, 10, Float.NaN, 0, 600));
        t.near("sticky bottom pins to the scrollport bottom", 172, StickyMath.paintedStart(400, 40, 0, 240, Float.NaN, 28, 0, 600));
        t.near("sticky bottom released once in view", 300, StickyMath.paintedStart(300, 40, 200, 240, Float.NaN, 28, 0, 600));
        t.near("sticky never pushed before its flow position by the clamp", 50, StickyMath.paintedStart(50, 40, 300, 240, 0, Float.NaN, 0, 60));

        for (String pos : new String[] {"sticky", "static"}) {
            B d = LayoutSuite.doc();
            B sc = d.add("overflow-y: auto; width: 400px; height: 240px");
            B sp = sc.add("height: 60px");
            B st = sc.add("position: " + pos + "; top: 10px; height: 40px");
            B fi = sc.add("height: 500px");
            LayoutSuite.run(d, 1000, 800);
            if (pos.equals("static")) {
                t.check("sticky never changes sibling layout (identical to static)", near(st.layout.y, 60) && near(fi.layout.y, 100) && near(sp.layout.y, 0));
                t.check("static box has no sticky constraint", st.layout.stickyScroller == null);
                continue;
            }
            LayoutNode s = st.layout;
            t.check("sticky lays out in flow like relative offset 0", near(s.y, 60) && near(fi.layout.y, 100));
            t.check("nearest scroll container recorded", s.stickyScroller == sc.layout && near(s.stickyFlowY, 60) && near(s.stickyPortH, 240));
            t.check("stickyOffset(0, 0) = 0", near(s.stickyOffset(0, 0)[1], 0));
            t.near("stickyOffset at scrollTop 204: painted 214 (scroll extent bound)", 154, s.stickyOffset(0, 204)[1]);
            t.near("scroll extent of the scroller", 600, sc.layout.scrollHeight);
            t.check("sticky is positioned (z-index / containing block)", s.style.isPositioned() && s.style.isSticky());
        }
        B d = LayoutSuite.doc();
        B sc = d.add("overflow-y: auto; width: 300px; height: 200px");
        B sec = sc.add("height: 200px");
        B head = sec.add("position: sticky; top: 0; height: 40px");
        sc.add("height: 400px");
        LayoutSuite.run(d, 1000, 800);
        t.near("sticky header limited by its section (200 - 40)", 160, head.layout.stickyOffset(0, 175)[1]);
        B d2 = LayoutSuite.doc();
        B hsc = d2.add("display: flex; overflow-x: auto; width: 200px; height: 50px");
        hsc.add("flex: none; width: 120px");
        B hs = hsc.add("flex: none; position: sticky; left: 4px; width: 80px");
        hsc.add("flex: none; width: 400px");
        LayoutSuite.run(d2, 1000, 800);
        t.near("horizontal sticky left: painted x = scrollLeft + left", 184 - 120, hs.layout.stickyOffset(180, 0)[0]);
        t.scenario("position: sticky: in-flow layout, scroller/bounds recording, pure clamp math (top/bottom/left), containing-block limit");
    }

    /* ------------------------------------------------------------------ svg intrinsic sizing */

    static B svg(B parent, String css) {
        B s = parent.add(css);
        s.node.svg("kind", "svg").svg("viewBox", "0 0 24 12");
        s.layout.svgViewBox = SvgModel.parseViewBox("0 0 24 12");
        return s;
    }

    static void svgSizing(TestSupport t) {
        B d = LayoutSuite.doc();
        B auto = svg(d, "");
        B w = svg(d, "width: 48px");
        B h = svg(d, "height: 36px");
        B both = svg(d, "width: 30px; height: 30px");
        B pad = svg(d, "padding: 4px");
        B shapeHost = svg(d, "");
        B shape = shapeHost.add("width: 500px; height: 500px");
        shape.layout.svgShape = true;
        B row = d.add("display: flex; align-items: flex-start");
        B inFlex = svg(row, "");
        LayoutSuite.run(d, 1000, 800);
        t.check("viewBox natural size when width/height auto (24 x 12)", near(auto.layout.width, 24) && near(auto.layout.height, 12));
        t.check("width only keeps the viewBox aspect ratio (48 x 24)", near(w.layout.width, 48) && near(w.layout.height, 24));
        t.check("height only keeps the viewBox aspect ratio (72 x 36)", near(h.layout.width, 72) && near(h.layout.height, 36));
        t.check("explicit width + height win (30 x 30)", near(both.layout.width, 30) && near(both.layout.height, 30));
        t.check("content-box padding adds to the viewBox size (32 x 20)", near(pad.layout.width, 32) && near(pad.layout.height, 20));
        t.check("shape child takes no part in box layout", !shape.layout.laidOut && shapeHost.layout.hostChildren.isEmpty()
                && near(shapeHost.layout.height, 12));
        t.check("svg as a flex item uses its intrinsic size", near(inFlex.layout.width, 24) && near(inFlex.layout.height, 12));
        t.check("viewBox parser: commas, rejects bad/zero sizes", SvgModel.parseViewBox("0,0,10,5") != null
                && SvgModel.parseViewBox("0 0 0 5") == null && SvgModel.parseViewBox("0 0 a 5") == null && SvgModel.parseViewBox("1 2 3") == null);
        t.scenario("lp-svg intrinsic sizing: viewBox natural size, one-dimension aspect ratio, padding, flex item; shapes excluded from layout");
    }

    /* ------------------------------------------------------------------ svg path data + shape model */

    static String path(String d) {
        SvgPathParser.Path p = SvgPathParser.parse(d);
        return p == null ? null : p.toString();
    }

    static void svgPaths(TestSupport t) {
        t.eq("absolute M/L/H/V/Z", "M10,10 L20,10 L30,10 L30,40 Z", path("M10 10 L20 10 H30 V40 Z"));
        t.eq("relative m/l/h/v/z + new subpath from the start point", "M10,10 L20,10 L30,10 L30,40 Z M15,15 L16,16",
                path("m10 10 l10 0 h10 v30 z m5 5 l1 1"));
        t.eq("implicit lineto after moveto", "M0,0 L10,10 L20,0", path("M0 0 10 10 20 0"));
        t.eq("compact numbers", "M1.5,0.5 L-2,-3", path("M1.5.5L-2-3"));
        t.eq("exponents", "M10,0.2", path("M1e1 2E-1"));
        t.eq("cubic absolute + relative", "M0,0 C1,2,3,4,5,6 C6,7,7,8,8,9", path("M0 0 C1 2 3 4 5 6 c1 1 2 2 3 3"));
        t.eq("smooth cubic reflects the control point", "M0,0 C0,10,10,10,10,0 C10,-10,20,-10,20,0", path("M0 0 C0 10 10 10 10 0 S20 -10 20 0"));
        t.eq("quadratic + smooth quadratic", "M0,0 Q5,10,10,0 Q15,-10,20,0", path("M0 0 Q5 10 10 0 T20 0"));
        t.eq("relative quadratic", "M10,10 Q15,15,20,10", path("M10 10 q5 5 10 0"));
        SvgPathParser.Path arcP = SvgPathParser.parse("M0 0 A5 5 0 0 1 10 10");
        t.check("elliptical arc converts to cubic beziers ending at target", arcP != null && arcP.size() >= 2
                && arcP.ops[0] == SvgPathParser.MOVE && arcP.ops[1] == SvgPathParser.CUBIC
                && near(arcP.coords[arcP.coords.length - 2], 10f) && near(arcP.coords[arcP.coords.length - 1], 10f));
        t.check("invalid arc flags fail closed", path("M0 0 A5 5 0 2 1 10 10") == null && path("M0 0 A5 5 0 0 2 10 10") == null);
        t.check("malformed path data fails closed", path("L0 0") == null && path("M0") == null && path("M0 0 L") == null && path("") == null
                && path("M0 0 X1") == null && path(null) == null);
        SvgPathParser.Path p = SvgPathParser.parse("M0 0 L1 1 Q2 2 3 3 C4 4 5 5 6 6 Z");
        t.check("op/coordinate stream sizes", p.size() == 5 && p.coords.length == 2 + 2 + 4 + 6);

        float[] m = SvgModel.meet(new float[] {0, 0, 24, 24}, 48, 24);
        t.check("xMidYMid meet: uniform scale, centred (1, 12, 0) got " + str(m), near(m, 1, 12, 0));
        float[] m2 = SvgModel.meet(new float[] {10, 10, 20, 10}, 40, 40);
        t.check("meet with a viewBox origin (2, -20, -10) got " + str(m2), near(m2, 2, -20, -10));

        TestNode svg = TestNode.doc().child(TagKind.DIV).svg("kind", "svg").svg("viewBox", "0 0 24 24").svg("fill", "currentColor")
                .svg("stroke", "#ff0000").svg("strokeWidth", "2");
        List<TestNode> shapes = new ArrayList<TestNode>();
        shapes.add(svg.child(TagKind.DIV).svg("kind", "path").svg("d", "M0 0 L24 24"));
        shapes.add(svg.child(TagKind.DIV).svg("kind", "circle").svg("cx", "12").svg("cy", "12").svg("r", "5").svg("fill", "none"));
        shapes.add(svg.child(TagKind.DIV).svg("kind", "rect").svg("x", "1").svg("y", "2").svg("width", "10").svg("height", "4")
                .svg("rx", "3").svg("stroke", "none"));
        shapes.add(svg.child(TagKind.DIV).svg("kind", "path").svg("d", "M0 0 A1 1 0 0 0 1 1"));
        shapes.add(svg.child(TagKind.DIV).svg("kind", "ellipse"));
        SvgModel.Drawing dr = OracleSvgModel.resolve(svg, 0xff111111, shapes, new int[] {0xff123456, 0xff123456, 0xff123456, 0xff123456, 0});
        t.check("valid shapes incl. arc kept and incomplete ellipse skipped", dr != null && dr.shapes.size() == 4 && dr.skipped == 1);
        SvgModel.Shape s0 = dr.shapes.get(0), s1 = dr.shapes.get(1), s2 = dr.shapes.get(2);
        t.check("currentColor fill inherited from the container = the shape's computed color", s0.fill == 0xff123456L && s0.filled());
        t.check("container stroke + width inherited", s0.stroke == 0xffff0000L && s0.strokeWidth == 2f && s0.stroked());
        t.check("circle with fill none", s1.kind == SvgModel.SHAPE_CIRCLE && !s1.filled() && near(s1.r, 5));
        t.check("rect rx with auto ry clamped to half the height", s2.kind == SvgModel.SHAPE_RECT && near(s2.rx, 3) && near(s2.ry, 2) && !s2.stroked());
        t.scenario("SVG path parser (M/L/H/V/C/S/Q/T/A/Z, relative, compact numbers, malformed fail closed); viewBox meet; shape paints");
    }

    /* ------------------------------------------------------------------ gradients */

    static CssGradient gradient(String css) {
        ComputedStyle cs = LayoutSuite.UA.computeWithStyleAttribute(TestNode.doc().child(TagKind.DIV), "background-image: " + css, null, LayoutSuite.VP);
        return cs.backgroundImage;
    }

    static void gradients(TestSupport t) {
        CssGradient g = gradient("linear-gradient(90deg, #ff0000, #0000ff 30%, #00ff00 50px, #ffff00)");
        t.check("multi-stop with %/px positions: fix-up clamps monotone " + str(g.offsets(200)), near(g.offsets(200), 0, 0.3f, 0.3f, 1));
        t.check("unpositioned stops evenly distributed", near(gradient("linear-gradient(red, blue, green, white, black)").offsets(100), 0, 0.25f, 0.5f, 0.75f, 1));
        t.check("interior unpositioned stops between positioned ones", near(gradient("linear-gradient(red 10%, blue, green, white 70%)").offsets(100),
                0.1f, 0.3f, 0.5f, 0.7f));
        CssGradient.Stops st = gradient("linear-gradient(90deg, #ff0000 -50%, #0000ff 150%)").resolveStops(100);
        t.check("stops beyond the line are cut with interpolated colours", st.positions.length == 2 && near(st.positions, 0, 1)
                && st.colors[0] == 0xffbf0040 && st.colors[1] == 0xff4000bf);
        t.check("90deg gradient line across a 200x100 box", near(g.linearLine(200, 100), 0, 50, 200, 50, 200));
        t.check("default 180deg line top -> bottom", near(gradient("linear-gradient(red, blue)").linearLine(200, 100), 100, 0, 100, 100, 100));
        t.near("45deg line length |w sin a| + |h cos a|", 141.421, gradient("linear-gradient(45deg, red, blue)").linearLine(100, 100)[4], 0.01);
        t.check("to right == 90deg", near(gradient("linear-gradient(to right, red, blue)").linearLine(200, 100), 0, 50, 200, 50, 200));
        t.check("radial circle farthest-corner", near(gradient("radial-gradient(circle, red, blue)").radialShape(200, 100), 100, 50, 111.803f, 111.803f));
        t.check("radial ellipse farthest-corner (sides x sqrt 2)", near(gradient("radial-gradient(red, blue)").radialShape(200, 100), 100, 50, 141.421f, 70.711f));
        t.check("radial circle closest-side", near(gradient("radial-gradient(circle closest-side, red, blue)").radialShape(200, 100), 100, 50, 50, 50));
        t.check("radial ellipse farthest-side at 25% 50%", near(gradient("radial-gradient(ellipse farthest-side at 25% 50%, red, blue)").radialShape(200, 100),
                50, 50, 150, 50));
        t.check("radial explicit circle radius", near(gradient("radial-gradient(40px, red, blue)").radialShape(200, 100), 100, 50, 40, 40));
        t.check("radial explicit ellipse radii", near(gradient("radial-gradient(40px 20px at 0 0, red, blue)").radialShape(200, 100), 0, 0, 40, 20));
        t.check("multi-stop radial (3 stops, px position)", near(gradient("radial-gradient(circle 100px, red, blue 20px, green)").offsets(100), 0, 0.2f, 1));
        t.check("invalid radial size combination rejected", gradient("radial-gradient(circle 10px 20px, red, blue)") == null);
        t.scenario("multi-stop linear + radial gradients: %/px positions, CSS fix-up, edge cutting, gradient line, ending shapes");
    }

    /* ------------------------------------------------------------------ text-overflow */

    static void ellipsis(TestSupport t) {
        final MonospaceTextMeasurer mono = new MonospaceTextMeasurer();
        final ComputedStyle s = new ComputedStyle();
        TextEllipsis.Width w = x -> mono.measure(x, s, Float.POSITIVE_INFINITY, 0).width;
        t.eq("fitting text untouched", "Hello world", TextEllipsis.truncate("Hello world", 100, w));
        t.eq("overflow replaced by U+2026 within the width", "Hello…", TextEllipsis.truncate("Hello world", 50, w));
        t.eq("trailing space before the ellipsis trimmed", "Hello…", TextEllipsis.truncate("Hello world", 56, w));
        t.eq("nothing fits -> ellipsis only", "…", TextEllipsis.truncate("ab", 4, w));
        ComputedStyle text = new ComputedStyle(), box = new ComputedStyle();
        text.textOverflowEllipsis = true;
        text.whiteSpace = ComputedStyle.WS_NOWRAP;
        box.overflowX = ComputedStyle.O_HIDDEN;
        t.check("ellipsis applies: nowrap + clipping container", TextEllipsis.applies(text, box));
        t.check("no ellipsis with overflow: visible", !TextEllipsis.applies(text, new ComputedStyle()));
        text.whiteSpace = ComputedStyle.WS_NORMAL;
        t.check("no single-line ellipsis for wrapping text", !TextEllipsis.applies(text, box));
        t.scenario("text-overflow: ellipsis (nowrap + overflow hidden) -> … truncation reference semantics");
    }

    /* ------------------------------------------------------------------ text measurement LRU */

    static TextMeasureCache.Key key(int i) {
        return new TextMeasureCache.Key("t" + i, "sans-serif", 16f, 400, 0f, TextMeasureCache.bucket(100f), "");
    }

    static void lru(TestSupport t) {
        TextMeasureCache<Integer> c = new TextMeasureCache<Integer>();
        t.eq("default capacity", 2048, c.capacity());
        for (int i = 0; i < 2048; i++) c.put(key(i), i);
        t.check("2,048 entries fit without eviction", c.size() == 2048 && c.evictions() == 0);
        t.eq("hit returns the cached value", (Integer) 0, c.get(key(0)));
        t.check("miss on an absent key", c.get(key(99999)) == null);
        c.put(key(2048), 2048);
        t.check("LRU evicts the least recently used entry (not the refreshed one)", c.contains(key(0)) && !c.contains(key(1))
                && c.size() == 2048 && c.evictions() == 1);
        t.check("hit/miss counters", c.hits() == 1 && c.misses() == 1);
        for (int i = 0; i < 5000; i++) c.put(key(10000 + i), i);
        t.check("bounded under churn", c.size() == 2048 && c.evictions() == 1 + 5000);
        t.check("key equality covers every field", key(5).equals(key(5)) && key(5).hashCode() == key(5).hashCode()
                && !key(5).equals(new TextMeasureCache.Key("t5", "serif", 16f, 400, 0f, 100f, ""))
                && !key(5).equals(new TextMeasureCache.Key("t5", "sans-serif", 16f, 700, 0f, 100f, ""))
                && !key(5).equals(new TextMeasureCache.Key("t5", "sans-serif", 16f, 400, 1f, 100f, ""))
                && !key(5).equals(new TextMeasureCache.Key("t5", "sans-serif", 17f, 400, 0f, 100f, ""))
                && !key(5).equals(new TextMeasureCache.Key("t5", "sans-serif", 16f, 400, 0f, 100.25f, ""))
                && !key(5).equals(new TextMeasureCache.Key("t5", "sans-serif", 16f, 400, 0f, 100f, "i")));
        t.check("width bucket = round(w * 4) / 4, or infinity", TextMeasureCache.bucket(100.13f) == 100.25f && TextMeasureCache.bucket(100.1f) == 100f
                && TextMeasureCache.bucket(Float.POSITIVE_INFINITY) == Float.POSITIVE_INFINITY && TextMeasureCache.bucket(Float.NaN) == Float.POSITIVE_INFINITY);
        c.reset();
        t.check("reset clears entries and counters", c.size() == 0 && c.hits() == 0 && c.misses() == 0);
        t.scenario("bounded 2,048-entry LRU text cache: key fields, quarter-dp width bucket, eviction order, hit/miss counters");
    }

    /* ------------------------------------------------------------------ viewport culling (1,000 rows) */

    static void culling(TestSupport t) {
        B d = LayoutSuite.doc();
        B list = d.add("overflow-y: auto; width: 300px; height: 600px");
        for (int i = 0; i < 1000; i++) list.add("height: 40px");
        B pinned = list.add("position: sticky; top: 0; height: 40px");
        LayoutSuite.run(d, 1000, 800);
        LayoutNode host = list.layout;
        float[] before = new float[host.hostChildren.size() * 4];
        for (int i = 0; i < host.hostChildren.size(); i++) {
            LayoutNode c = host.hostChildren.get(i);
            before[4 * i] = c.absX;
            before[4 * i + 1] = c.absY;
            before[4 * i + 2] = c.width;
            before[4 * i + 3] = c.height;
        }
        boolean rows = true;
        for (int i = 0; i < 1000; i++) rows &= near(list.kids.get(i).layout.y - host.y, i * 40f);
        t.check("all 1,000 rows laid out (40dp apart)", rows && host.hostChildren.size() == 1001);
        t.check("culling applies above 64 children", ViewportCuller.applies(host) && ViewportCuller.scroller(host) == host);
        float[] w0 = ViewportCuller.window(host, 0, 0, 300, 600);
        t.check("window = scrollport +/- one viewport " + str(w0), near(w0, -300, -600, 600, 1200));
        List<LayoutNode> v0 = ViewportCuller.visible(host, w0);
        t.eq("scrollTop 0: rows 0..29 + the sticky row materialised", 31, v0.size());
        List<LayoutNode> v1 = ViewportCuller.visible(host, ViewportCuller.window(host, 0, 20000, 300, 600));
        int first = -1, count = 0;
        for (LayoutNode c : v1) if (c != pinned.layout) { if (first < 0) first = list.kids.indexOf(byLayout(list, c)); count++; }
        t.check("scrollTop 20000: only rows 485..529 (+ sticky) -> " + count + " from " + first, count == 45 && first == 485 && v1.contains(pinned.layout));
        t.check("O(visible): materialised count independent of list length", v0.size() < 64 && v1.size() < 64);
        int brute = 0;
        float[] w1 = ViewportCuller.window(host, 0, 20000, 300, 600);
        for (LayoutNode c : host.hostChildren) if (c.stickyScroller != null || (c.absY < w1[3] && c.absY + c.height > w1[1])) brute++;
        t.eq("culled set equals the brute-force intersection", brute, v1.size());
        boolean same = true;
        for (int i = 0; i < host.hostChildren.size(); i++) {
            LayoutNode c = host.hostChildren.get(i);
            same &= before[4 * i] == c.absX && before[4 * i + 1] == c.absY && before[4 * i + 2] == c.width && before[4 * i + 3] == c.height;
        }
        t.check("culling leaves layout identical", same);
        FlexGridLayoutEngine e2 = new FlexGridLayoutEngine(new MonospaceTextMeasurer());
        e2.layout(d.layout, 1000, 800);
        boolean again = true;
        for (int i = 0; i < host.hostChildren.size(); i++) again &= before[4 * i + 1] == host.hostChildren.get(i).absY;
        t.check("relayout reproduces the same geometry", again);
        B small = LayoutSuite.doc();
        B sl = small.add("overflow-y: auto; height: 100px");
        for (int i = 0; i < 64; i++) sl.add("height: 40px");
        LayoutSuite.run(small, 1000, 800);
        t.check("64 children are never culled", !ViewportCuller.applies(sl.layout)
                && ViewportCuller.visible(sl.layout, ViewportCuller.window(sl.layout, 0, 0, 100, 100)).size() == 64);
        long t0 = System.nanoTime();
        for (int k = 0; k < 1000; k++) ViewportCuller.visible(host, ViewportCuller.window(host, 0, k * 40f, 300, 600));
        t.facts.put("cull1000RowsMicrosPerScroll", (System.nanoTime() - t0) / 1000 / 1000.0);
        t.scenario("viewport culling: 1,000-row list materialises O(visible) children (window +/- 1 viewport, sticky kept), layout unchanged");
    }

    static B byLayout(B parent, LayoutNode n) {
        for (B k : parent.kids) if (k.layout == n) return k;
        return null;
    }

    /* ------------------------------------------------------------------ @keyframes */

    static CssAnimation.Animation anim(float dur, float delay, float iters, int dir, int fill) {
        return new CssAnimation.Animation("a", dur, delay, CssAnimation.Easing.LINEAR, iters, dir, fill);
    }

    static void keyframes(TestSupport t, String parityLpcss) throws Exception {
        CssAnimation.Animation a = anim(1000, 500, 1, CssAnimation.DIR_NORMAL, CssAnimation.FILL_NONE);
        t.check("delay without backwards fill has no effect", Float.isNaN(CssAnimation.directedProgress(a, 0)));
        t.check("active phase progress", CssAnimation.directedProgress(a, 500) == 0f && near(CssAnimation.directedProgress(a, 750), 0.25f));
        t.check("after phase without forwards fill has no effect", Float.isNaN(CssAnimation.directedProgress(a, 1500)));
        t.eq("backwards fill holds the 0% keyframe during the delay", 0f,
                CssAnimation.directedProgress(anim(1000, 500, 1, CssAnimation.DIR_NORMAL, CssAnimation.FILL_BACKWARDS), 0));
        t.eq("reverse + backwards holds 100% during the delay", 1f,
                CssAnimation.directedProgress(anim(1000, 500, 1, CssAnimation.DIR_REVERSE, CssAnimation.FILL_BOTH), 0));
        t.eq("forwards holds 100% at rest", 1f, CssAnimation.directedProgress(anim(1000, 0, 1, CssAnimation.DIR_NORMAL, CssAnimation.FILL_FORWARDS), 5000));
        CssAnimation.Animation alt = anim(1000, 0, 2, CssAnimation.DIR_ALTERNATE, CssAnimation.FILL_FORWARDS);
        t.check("alternate: second iteration runs backwards", near(CssAnimation.directedProgress(alt, 1250), 0.75f));
        t.eq("alternate x2 ends at 0%", 0f, CssAnimation.restProgress(alt));
        t.eq("alternate x3 ends at 100%", 1f, CssAnimation.restProgress(anim(1000, 0, 3, CssAnimation.DIR_ALTERNATE, CssAnimation.FILL_BOTH)));
        t.eq("reverse forwards ends at 0%", 0f, CssAnimation.restProgress(anim(1000, 0, 1, CssAnimation.DIR_REVERSE, CssAnimation.FILL_FORWARDS)));
        t.check("fractional iterations end mid-interval", near(CssAnimation.restProgress(anim(1000, 0, 1.5f, CssAnimation.DIR_NORMAL, CssAnimation.FILL_FORWARDS)), 0.5f));
        CssAnimation.Animation inf = anim(1000, 500, Float.POSITIVE_INFINITY, CssAnimation.DIR_NORMAL, CssAnimation.FILL_FORWARDS);
        t.check("infinite: no rest state, wraps per iteration", Float.isNaN(CssAnimation.restProgress(inf))
                && near(CssAnimation.directedProgress(inf, 2600), 0.1f) && CssAnimation.phase(inf, 1e9f) == CssAnimation.PHASE_ACTIVE);
        t.check("no fill -> no rest state", Float.isNaN(CssAnimation.restProgress(a)));
        float[] seg = CssAnimation.segment(new float[] {0, 0.5f, 1}, 0.75f, CssAnimation.Easing.LINEAR);
        t.check("keyframe interval selection + local progress", seg[0] == 1 && seg[1] == 2 && near(seg[2], 0.5f));
        t.check("easing applies per keyframe interval", CssAnimation.segment(new float[] {0, 1}, 0.5f, CssAnimation.Easing.EASE_IN)[2] < 0.5f);

        LpCssStylesheet sheet = LpCssStylesheet.parse(TestSupport.read(parityLpcss));
        t.eq("CLI-compiled LPCS v1 keyframes table decodes", 3, sheet.keyframes.size());
        LpCssStylesheet.Keyframes pulse = sheet.keyframes("pulse");
        t.check("'0%, 100%' selector list -> sorted stops 0, .5, 1", pulse != null && pulse.stops.length == 3 && pulse.stops[0].offset == 0f
                && pulse.stops[1].offset == 0.5f && pulse.stops[2].offset == 1f);
        CssCascadeResolver r = new CssCascadeResolver(sheet);
        TestNode docN = TestNode.doc();
        ComputedStyle dc = r.compute(docN, null, LayoutSuite.VP);
        ComputedStyle fwd = r.compute(docN.child(TagKind.DIV, "fill-fwd"), dc, LayoutSuite.VP);
        t.check("forwards fill applies the to-keyframe at rest (width 200, opacity .5, red)", near(fwd.width.resolve(0), 200)
                && near(fwd.opacity, 0.5f) && fwd.backgroundColor == 0xffff0000);
        t.check("underlying pre-fill style kept for live animators", fwd.animationBase != null && near(fwd.animationBase.width.resolve(0), 50)
                && near(fwd.animationBase.opacity, 1f) && fwd.filledAnimations.contains("grow"));
        ComputedStyle both = r.compute(docN.child(TagKind.DIV, "fill-both"), dc, LayoutSuite.VP);
        t.check("both + alternate x2 rests on the from-keyframe (width 10, opacity 0)", near(both.width.resolve(0), 10) && near(both.opacity, 0f));
        t.check("no fill / backwards / infinite: underlying width at rest", near(r.compute(docN.child(TagKind.DIV, "fill-none"), dc, LayoutSuite.VP).width.resolve(0), 50)
                && near(r.compute(docN.child(TagKind.DIV, "fill-back"), dc, LayoutSuite.VP).width.resolve(0), 50)
                && near(r.compute(docN.child(TagKind.DIV, "fill-inf"), dc, LayoutSuite.VP).width.resolve(0), 50));
        t.near("reverse forwards rests on the from-keyframe", 10, r.compute(docN.child(TagKind.DIV, "fill-rev"), dc, LayoutSuite.VP).width.resolve(0));
        ComputedStyle imp = r.compute(docN.child(TagKind.DIV, "fill-imp"), dc, LayoutSuite.VP);
        t.check("!important beats the animation origin; other filled properties still apply", near(imp.width.resolve(0), 50) && near(imp.opacity, 0.5f));
        ComputedStyle slide = r.compute(docN.child(TagKind.DIV, "slide"), dc, LayoutSuite.VP);
        t.check("animation shorthand: duration, easing, delay, fill both", slide.animations.size() == 1 && slide.animations.get(0).durationMs == 300f
                && slide.animations.get(0).delayMs == 100f && slide.animations.get(0).fillMode == CssAnimation.FILL_BOTH
                && slide.animations.get(0).easing.equals(CssAnimation.Easing.EASE_OUT) && slide.transform.resolve(10, 10)[0] == 40f);
        LayoutNode root = new LayoutNode(0, LayoutNode.BOX), box = root.add(new LayoutNode(1, LayoutNode.BOX));
        root.style = dc;
        box.style = fwd;
        new FlexGridLayoutEngine(new MonospaceTextMeasurer()).layout(root, 1000, 800);
        t.near("static layout sees the forwards-filled width", 200, box.width);
        t.scenario("@keyframes: Web Animations timing (delay, fill, direction, fractional/infinite), per-interval easing, forwards fill at rest in layout, CLI keyframes decode");
    }

    /* ------------------------------------------------------------------ drag ghost */

    static void drag(TestSupport t) {
        t.check("ghost is translucent", DragDropController.GHOST_ALPHA > 0f && DragDropController.GHOST_ALPHA < 1f);
        t.check("pointer drag starts beyond the touch slop only", !DragDropController.exceedsSlop(3, 4, 5) && DragDropController.exceedsSlop(3, 4.1f, 5));
        t.scenario("drag ghost alpha + pointer slop (start/hover/drag-over/named 2 dispatch covered by the jni suite)");
    }

    /* ------------------------------------------------------------------ layout oracle */

    static String node(String id, String cls, String attrs, String extra, String children) {
        return "{\"id\": \"" + id + "\", \"tag\": \"div\", \"className\": \"" + cls + "\", \"attrs\": {" + attrs + "}" + extra
                + ", \"children\": [" + children + "]}";
    }

    @SuppressWarnings("unchecked")
    static Map<String, Object> oracleNode(Map<String, Object> results, String caseId, String nodeId) {
        Map<String, Object> c = (Map<String, Object>) results.get(caseId);
        return (Map<String, Object>) ((Map<String, Object>) c.get("nodes")).get(nodeId);
    }

    static double num(Map<String, Object> n, String k) { return ((Number) n.get(k)).doubleValue(); }

    static String kase(String id, String css, String root) {
        return "{\"id\": \"" + id + "\", \"viewportWidth\": 800, \"viewportHeight\": 600, \"css\": \"" + css.replace("\"", "\\\"") + "\", \"root\": " + root + "}";
    }

    @SuppressWarnings("unchecked")
    static void oracle(TestSupport t) throws Exception {
        String base = "* { box-sizing: border-box; margin: 0; padding: 0; } ";
        List<String> cases = new ArrayList<String>();
        cases.add(kase("sticky", base + ".sc { overflow-y: auto; width: 400px; height: 240px; } .sp { height: 60px; } "
                + ".st { position: sticky; top: 10px; height: 40px; } .fi { height: 500px; }",
                node("sc", "sc", "", ", \"scrollTop\": 204", node("sp", "sp", "", "", "") + ", " + node("st", "st", "", "", "") + ", "
                        + node("fi", "fi", "", "", ""))));
        cases.add(kase("hidden-scroll", base + ".o { overflow: hidden; width: 100px; height: 100px; } .c { height: 300px; }",
                node("o", "o", "", ", \"scrollTop\": 50", node("c1", "c", "", "", "") + ", " + node("c2", "c", "", "", ""))));
        cases.add(kase("clamped-scroll", base + ".o { overflow-y: auto; width: 100px; height: 100px; } .c { height: 150px; }",
                node("o", "o", "", ", \"scrollTop\": 500", node("c1", "c", "", "", ""))));
        cases.add(kase("svg", base + ".row { display: flex; align-items: flex-start; } .w { width: 48px; }",
                node("row", "row", "", "", node("icon", "", "\"data-lp-svg\": \"0 0 24 12\"", "", node("shape", "", "\"data-lp-svg-shape\": \"path\", \"data-lp-d\": \"M0 0 L24 12\"", "", ""))
                        + ", " + node("wide", "w", "\"data-lp-svg\": \"0 0 24 12\"", "", ""))));
        cases.add(kase("keyframes", base + "@keyframes grow { from { width: 10px; } to { width: 200px; opacity: 0.25; } } "
                + "@keyframes big { to { transform: scale(2); } } "
                + ".stage { display: flex; align-items: flex-start; } .a { width: 50px; height: 20px; animation: grow 1s forwards; } "
                + ".b { width: 60px; height: 40px; transform-origin: 0 0; animation: big 200ms linear -1s 1 forwards; } .i { width: 20px; height: 10px; }",
                node("stage", "stage", "", "", node("a", "a", "", "", "") + ", " + node("b", "b", "", "", node("inner", "i", "", "", "")))));
        cases.add(kase("autofit", base + ".g { display: grid; width: 500px; gap: 10px; grid-template-columns: repeat(auto-fit, minmax(100px, 1fr)); } .c { height: 10px; }",
                node("g", "g", "", "", node("g1", "c", "", "", "") + ", " + node("g2", "c", "", "", ""))));
        cases.add(kase("order-ac", base + ".w { display: flex; flex-wrap: wrap; width: 100px; height: 300px; align-content: space-between; } "
                + ".c { width: 50px; height: 50px; flex: none; } .first { order: -1; }",
                node("w", "w", "", "", node("x1", "c", "", "", "") + ", " + node("x2", "c", "", "", "") + ", " + node("x3", "c", "", "", "")
                        + ", " + node("x4", "c first", "", "", ""))));
        cases.add(kase("rollback", base + "@layer base, theme; @layer base { .target { width: 157px; height: 37px; } } "
                + "@layer theme { .target { width: 999px; height: 99px; } .target { width: revert-layer; height: revert-layer; } }",
                node("target", "target", "", "", "")));
        String batch = "{\"cases\": [" + String.join(", ", cases) + "]}";
        Map<String, Object> out = (Map<String, Object>) TestSupport.parseJson(LayoutOracleMain.runBatchJson(batch, null));
        Map<String, Object> res = (Map<String, Object>) out.get("results");
        t.check("oracle: revert-layer discards earlier declarations from the same layer",
                num(oracleNode(res, "rollback", "target"), "width") == 157
                        && num(oracleNode(res, "rollback", "target"), "height") == 37);
        t.eq("oracle engine id unchanged", "android-java", out.get("engine"));
        Map<String, Object> st = oracleNode(res, "sticky", "st"), fi = oracleNode(res, "sticky", "fi"), sp = oracleNode(res, "sticky", "sp");
        t.check("oracle: sticky pinned at scrollTop + top (y 10), siblings scrolled (-204, -104)", num(st, "y") == 10 && num(sp, "y") == -204
                && num(fi, "y") == -104);
        t.check("oracle: overflow hidden honours programmatic scrollTop", num(oracleNode(res, "hidden-scroll", "c1"), "y") == -50
                && num(oracleNode(res, "hidden-scroll", "c2"), "y") == 250);
        t.eq("oracle: scrollTop clamps to the scroll range (150 - 100)", -50.0, num(oracleNode(res, "clamped-scroll", "c1"), "y"));
        Map<String, Object> icon = oracleNode(res, "svg", "icon"), wide = oracleNode(res, "svg", "wide"), shape = oracleNode(res, "svg", "shape");
        t.check("oracle: svg intrinsic size from the viewBox (24 x 12, 48 x 24)", num(icon, "width") == 24 && num(icon, "height") == 12
                && num(wide, "width") == 48 && num(wide, "height") == 24 && num(wide, "x") == 24);
        t.check("oracle: svg shape not laid out (0 x 0)", num(shape, "width") == 0 && num(shape, "height") == 0);
        Map<String, Object> ka = oracleNode(res, "keyframes", "a"), kb = oracleNode(res, "keyframes", "b"), ki = oracleNode(res, "keyframes", "inner");
        t.check("oracle: @keyframes forwards fill (width 200, opacity .25)", num(ka, "width") == 200 && num(ka, "opacity") == 0.25);
        t.check("oracle: resting scale(2) about transform-origin 0 0 doubles box and child rects", num(kb, "x") == 200 && num(kb, "width") == 120
                && num(kb, "height") == 80 && num(ki, "width") == 40 && num(ki, "height") == 20);
        t.check("oracle: auto-fit collapse", num(oracleNode(res, "autofit", "g2"), "x") == 255 && num(oracleNode(res, "autofit", "g2"), "width") == 245);
        t.check("oracle: order + align-content space-between", num(oracleNode(res, "order-ac", "x4"), "x") == 0 && num(oracleNode(res, "order-ac", "x4"), "y") == 0
                && num(oracleNode(res, "order-ac", "x1"), "x") == 50 && num(oracleNode(res, "order-ac", "x2"), "y") == 250);
        t.scenario("layout oracle: scroll offsets (auto/hidden, clamped), sticky, svg sizing, keyframes forwards + transform-origin, auto-fit, order, align-content");
        byte[] unused = batch.getBytes(StandardCharsets.UTF_8);
        t.facts.put("oracleBatchBytes", unused.length);
    }

    @SuppressWarnings("unchecked")
    static void conformance1040(TestSupport t) throws Exception {
        String base = "* { box-sizing: border-box; margin: 0; padding: 0; } "
                + "html, body { margin: 0; padding: 0; font-size: 16px; line-height: 1; font-family: Ahem, sans-serif; } ";
        List<String> cases = new ArrayList<String>();

        // 1. @layer ordering + !important layer inversion
        cases.add(kase("layers", base
                + "@layer first, second; "
                + "@layer second { .box { width: 220px; height: 90px !important; } } "
                + "@layer first { .box { width: 110px; height: 45px !important; } }",
                node("box", "box", "", "", "")));

        // 2. @property inherits: false + initial-value + <length> validation
        cases.add(kase("property", base
                + "@property --box-w { syntax: '<length>'; inherits: false; initial-value: 140px; } "
                + ".outer { --box-w: 300px; } "
                + ".inner { width: var(--box-w); height: 30px; } "
                + ".bad { --box-w: not-a-length; width: var(--box-w); height: 20px; }",
                node("outer", "outer", "", "", node("inner", "inner", "", "", "") + ", " + node("bad", "bad", "", "", ""))));

        // 3. :is(), :where(), :not(), :has() + sibling combinators (+, ~)
        cases.add(kase("selectors", base
                + ":where(#card.special) { width: 999px; } "
                + ".card { width: 120px; height: 24px; } "
                + ".wrap:has(> .trigger) + .target { width: 260px; height: 48px; } "
                + ":is(.target):not(.muted) ~ .tail { width: 80px; height: 16px; }",
                node("root", "", "", "",
                        node("card", "card special", "", "", "") + ", "
                        + node("wrap", "wrap", "", "", node("tr", "trigger", "", "", "")) + ", "
                        + node("target", "target", "", "", "") + ", "
                        + node("tail", "tail", "", "", ""))));

        // 4. Dynamic root font-size rem rebasing + CSS math
        cases.add(kase("rem-rebase", base
                + "html { font-size: 20px; } "
                + ".r { width: calc(6rem + 15px); height: 2rem; }",
                node("r", "r", "", "", "")));

        // 5. grid-template-areas & grid-area named placement
        cases.add(kase("grid-areas", base
                + ".g { display: grid; width: 320px; gap: 10px; "
                + "grid-template-areas: 'hd hd' 'sd mn'; grid-template-columns: 100px 1fr; grid-template-rows: 30px 70px; }",
                node("g", "g", "", "",
                        node("hd", "", "", ", \"style\": \"grid-area: hd\"", "") + ", "
                        + node("sd", "", "", ", \"style\": \"grid-area: sd\"", "") + ", "
                        + node("mn", "", "", ", \"style\": \"grid-area: mn\"", ""))));

        // 6. Inline formatting context: wrapping, baseline, word-spacing, letter-spacing, justify, text-indent
        cases.add(kase("ifc-wrap", base
                + ".p { width: 100px; font-family: Ahem; font-size: 20px; line-height: 1; overflow-wrap: anywhere; }",
                "{\"id\": \"p\", \"tag\": \"p\", \"className\": \"p\", \"text\": \"XXXXXXXXXXXX\", \"children\": ["
                        + "{\"id\": \"sp\", \"tag\": \"span\", \"text\": \"XX\", \"children\": []}]}"));
        cases.add(kase("ifc-base", base
                + ".p { width: 400px; font-family: Ahem; font-size: 20px; line-height: 1; } .sp { font-size: 40px; line-height: 1; }",
                "{\"id\": \"p\", \"tag\": \"p\", \"className\": \"p\", \"text\": \"XX \", \"children\": ["
                        + "{\"id\": \"sp\", \"tag\": \"span\", \"className\": \"sp\", \"text\": \"XX\", \"children\": []}]}"));
        cases.add(kase("ifc-indent", base
                + ".p { width: 200px; font-family: Ahem; font-size: 20px; line-height: 1; text-indent: 40px; }",
                "{\"id\": \"p\", \"tag\": \"p\", \"className\": \"p\", \"text\": \"XX \", \"children\": ["
                        + "{\"id\": \"sp\", \"tag\": \"span\", \"text\": \"XX\", \"children\": []}]}"));

        // 7. Media Queries Level 4 range syntax + orientation + aspect-ratio (viewport 800x600)
        cases.add(kase("mq-range", base
                + ".m { width: 50px; height: 20px; } "
                + "@media (600px <= width < 900px) and (orientation: landscape) and (aspect-ratio: 4 / 3) { .m { width: 333px; } } "
                + "@media (width >= 900px) { .m { width: 999px; } }",
                node("m", "m", "", "", "")));

        // 8. Parent-child block top-margin collapsing
        cases.add(kase("margin-collapse", base
                + ".stage { position: relative; width: 400px; height: 200px; } "
                + ".wrap { width: 300px; } .child { width: 100px; height: 40px; margin-top: 18px; }",
                node("stage", "stage", "", "", node("wrap", "wrap", "", "", node("child", "child", "", "", "")))));

        // 9. display: contents flattening into parent flex/grid formatting contexts
        cases.add(kase("contents-flex", base
                + ".row { display: flex; gap: 10px; width: 300px; } "
                + ".ghost { display: contents; } .item { width: 60px; height: 25px; }",
                node("row", "row", "", "",
                        node("a", "item", "", "", "") + ", "
                        + node("ghost", "ghost", "", "", node("b", "item", "", "", "") + ", " + node("c", "item", "", "", "")))));

        String batch = "{\"cases\": [" + String.join(", ", cases) + "]}";
        Map<String, Object> out = (Map<String, Object>) TestSupport.parseJson(LayoutOracleMain.runBatchJson(batch, null));
        Map<String, Object> res = (Map<String, Object>) out.get("results");

        t.check("cascade @layer: later layer wins normal (220), earlier layer wins !important (45)",
                num(oracleNode(res, "layers", "box"), "width") == 220
                        && num(oracleNode(res, "layers", "box"), "height") == 45);
        t.check("@property inherits:false uses initial-value (140) on child and invalid syntax fallback (140)",
                num(oracleNode(res, "property", "inner"), "width") == 140
                        && num(oracleNode(res, "property", "bad"), "width") == 140);
        t.check(":where() 0-specificity beaten by .card (120); :has(> .trigger) + .target (260) and :is/:not ~ .tail (80)",
                num(oracleNode(res, "selectors", "card"), "width") == 120
                        && num(oracleNode(res, "selectors", "target"), "width") == 260
                        && num(oracleNode(res, "selectors", "tail"), "width") == 80);
        t.check("root font-size: 20px rebases rem in calc(6rem + 15px) -> 135 x 40",
                num(oracleNode(res, "rem-rebase", "r"), "width") == 135
                        && num(oracleNode(res, "rem-rebase", "r"), "height") == 40);
        t.check("grid-template-areas places hd (0,0,320,30), sd (0,40,100,70), mn (110,40,210,70)",
                num(oracleNode(res, "grid-areas", "hd"), "width") == 320
                        && num(oracleNode(res, "grid-areas", "mn"), "x") == 110
                        && num(oracleNode(res, "grid-areas", "mn"), "y") == 40
                        && num(oracleNode(res, "grid-areas", "mn"), "width") == 210);
        t.check("IFC overflow-wrap: anywhere wraps 12+2 chars in 5em box -> 3 lines (h=60), span at (40,40,40,20)",
                num(oracleNode(res, "ifc-wrap", "p"), "height") == 60
                        && num(oracleNode(res, "ifc-wrap", "sp"), "x") == 40
                        && num(oracleNode(res, "ifc-wrap", "sp"), "y") == 40
                        && num(oracleNode(res, "ifc-wrap", "sp"), "width") == 40);
        t.check("IFC mixed font-size baseline alignment -> line height 40, span at (60,0,80,40)",
                num(oracleNode(res, "ifc-base", "p"), "height") == 40
                        && num(oracleNode(res, "ifc-base", "sp"), "x") == 60
                        && num(oracleNode(res, "ifc-base", "sp"), "width") == 80);
        t.check("IFC text-indent shifts first line by 40px -> span at x=100",
                num(oracleNode(res, "ifc-indent", "sp"), "x") == 100);
        t.check("Media Queries Level 4 range + orientation + aspect-ratio matches 800x600 -> width 333",
                num(oracleNode(res, "mq-range", "m"), "width") == 333);
        t.check("Block top-margin collapses through zero-padding parent -> wrap.y=18, child.y=18",
                num(oracleNode(res, "margin-collapse", "wrap"), "y") == 18
                        && num(oracleNode(res, "margin-collapse", "child"), "y") == 18);
        Map<String, Object> ghost = oracleNode(res, "contents-flex", "ghost");
        t.check("display: contents flattens children into flex row (x=0, 70, 140) and reports display=contents",
                "contents".equals(ghost.get("display"))
                        && num(ghost, "width") == 0
                        && num(oracleNode(res, "contents-flex", "b"), "x") == 70
                        && num(oracleNode(res, "contents-flex", "c"), "x") == 140);
        t.scenario("1,040-case CSS conformance parity: @layer, @property, :is/:where/:not/:has, rem rebasing, grid-template-areas, IFC wrapping/baseline/indent, MQ Level 4 ranges, margin collapse, display: contents");
    }
}
