package dev.lakeport.runtime;

import dev.lakeport.runtime.css.ComputedStyle;
import dev.lakeport.runtime.css.CssCascadeResolver;
import dev.lakeport.runtime.css.LpCssStylesheet;
import dev.lakeport.runtime.css.TagKind;
import dev.lakeport.runtime.css.ViewportContext;
import dev.lakeport.runtime.layout.FlexGridLayoutEngine;
import dev.lakeport.runtime.layout.LayoutNode;
import dev.lakeport.runtime.layout.MonospaceTextMeasurer;
import dev.lakeport.runtime.ui.StyledDocument;

import java.util.ArrayList;
import java.util.List;

/** Lynx-style Flexbox / Grid / block / positioned layout suite (host JVM, deterministic text measurement). */
final class LayoutSuite {
    private LayoutSuite() {}

    /* ------------------------------------------------------------------ synthetic boxes */

    static final CssCascadeResolver UA = new CssCascadeResolver(LpCssStylesheet.empty());
    static final ViewportContext VP = new ViewportContext(1000, 800, 1, false);

    static final class B {
        final TestNode node;
        final LayoutNode layout;
        final String css;
        final List<B> kids = new ArrayList<B>();

        B(TestNode node, int kind, String css, String text) {
            this.node = node;
            this.layout = new LayoutNode(0, kind);
            this.css = css;
            if (text != null) layout.text = text;
        }

        B add(String css) { return add(TagKind.DIV, LayoutNode.BOX, css, null); }

        B text(String css, String text) { return add(TagKind.SPAN, LayoutNode.TEXT, css, text); }

        B add(int tag, int kind, String css, String text) {
            TestNode tn = node.child(tag);
            B b = new B(tn, kind, css, text);
            kids.add(b);
            layout.add(b.layout);
            return b;
        }

        void style(ComputedStyle parent) {
            layout.style = UA.computeWithStyleAttribute(node, css, parent, VP);
            for (B k : kids) k.style(layout.style);
        }
    }

    static B doc() { return new B(TestNode.doc(), LayoutNode.BOX, "", null); }

    static FlexGridLayoutEngine run(B d, float w, float h) {
        d.style(null);
        FlexGridLayoutEngine e = new FlexGridLayoutEngine(new MonospaceTextMeasurer());
        e.layout(d.layout, w, h);
        return e;
    }

    static float[] xs(B parent) {
        float[] o = new float[parent.kids.size()];
        for (int i = 0; i < o.length; i++) o[i] = parent.kids.get(i).layout.x;
        return o;
    }

    static boolean near(float[] a, float... b) {
        if (a.length != b.length) return false;
        for (int i = 0; i < a.length; i++) if (Math.abs(a[i] - b[i]) > 0.01f) return false;
        return true;
    }

    static String str(float[] a) { return java.util.Arrays.toString(a); }

    static void justify(TestSupport t, String jc, float... expect) {
        B d = doc();
        B row = d.add("display: flex; width: 300px; justify-content: " + jc);
        for (int i = 0; i < 3; i++) row.add("width: 50px; height: 10px; flex: none");
        run(d, 1000, 800);
        float[] got = xs(row);
        t.check("justify-content: " + jc + " -> " + str(got), near(got, expect));
    }

    static TestSupport run(String boardLpcss) throws Exception {
        TestSupport t = new TestSupport("flexbox-grid-layout");

        /* ---------- flexbox ---------- */
        justify(t, "flex-start", 0, 50, 100);
        justify(t, "center", 75, 125, 175);
        justify(t, "flex-end", 150, 200, 250);
        justify(t, "space-between", 0, 125, 250);
        justify(t, "space-around", 25, 125, 225);
        justify(t, "space-evenly", 37.5f, 125, 212.5f);
        {
            B d = doc();
            B row = d.add("display: flex; width: 300px; gap: 0");
            B a = row.add("flex: 1 1 0%; height: 10px"), b = row.add("flex: 2 1 0%; height: 10px");
            run(d, 1000, 800);
            t.check("flex-grow 1:2 of 300 -> 100/200", Math.abs(a.layout.width - 100) < 0.01 && Math.abs(b.layout.width - 200) < 0.01
                    && Math.abs(b.layout.x - 100) < 0.01);
        }
        {
            B d = doc();
            B row = d.add("display: flex; width: 200px");
            B a = row.add("width: 150px; min-width: 120px; height: 10px"), b = row.add("width: 150px; height: 10px");
            run(d, 1000, 800);
            t.check("flex-shrink with a min-width violation freezes and redistributes (120/80): " + a.layout.width + "/" + b.layout.width,
                    Math.abs(a.layout.width - 120) < 0.01 && Math.abs(b.layout.width - 80) < 0.01);
        }
        {
            B d = doc();
            B row = d.add("display: flex; width: 200px");
            B a = row.add("width: 100px; height: 10px; flex-shrink: 3"), b = row.add("width: 200px; height: 10px");
            run(d, 1000, 800);
            // overflow 100; scaled factors 3*100=300 and 1*200=200 -> a shrinks 60, b 40.
            t.check("flex-shrink scaled by base size (40/160): " + a.layout.width + "/" + b.layout.width,
                    Math.abs(a.layout.width - 40) < 0.01 && Math.abs(b.layout.width - 160) < 0.01);
        }
        {
            B d = doc();
            B row = d.add("display: flex; flex-wrap: wrap; width: 200px; gap: 10px");
            for (int i = 0; i < 4; i++) row.add("width: 80px; height: 20px; flex: none");
            run(d, 1000, 800);
            LayoutNode r = row.layout;
            boolean ok = r.children.get(0).y == 0 && r.children.get(1).y == 0 && Math.abs(r.children.get(2).y - 30) < 0.01
                    && Math.abs(r.children.get(1).x - 90) < 0.01 && r.children.get(2).x == 0 && Math.abs(r.height - 50) < 0.01;
            t.check("flex-wrap: wrap with row/column gap -> 2 lines, height 50 (got " + r.height + ")", ok);
        }
        {
            B d = doc();
            B row = d.add("display: flex; height: 100px; width: 300px; align-items: center");
            B a = row.add("width: 50px; height: 20px"), b = row.add("width: 50px; height: 20px; align-self: flex-end"),
                    c = row.add("width: 50px; align-self: stretch"), e = row.add("width: 50px; height: 30px; align-self: flex-start");
            run(d, 1000, 800);
            t.check("align-items center / align-self flex-end, stretch, flex-start",
                    Math.abs(a.layout.y - 40) < 0.01 && Math.abs(b.layout.y - 80) < 0.01 && c.layout.y == 0
                            && Math.abs(c.layout.height - 100) < 0.01 && e.layout.y == 0);
        }
        {
            B d = doc();
            B row = d.add("display: flex; width: 300px");
            row.add("width: 50px; height: 10px");
            B push = row.add("width: 50px; height: 10px; margin-left: auto");
            run(d, 1000, 800);
            t.check("margin-left: auto pushes to the end", Math.abs(push.layout.x - 250) < 0.01);
        }
        {
            B d = doc();
            B col = d.add("display: flex; flex-direction: column; height: 300px; width: 100px");
            B a = col.add("height: 50px"), b = col.add("flex: 1"), c = col.add("height: 50px");
            run(d, 1000, 800);
            t.check("column flex: flex: 1 fills the remaining height (200)", Math.abs(b.layout.height - 200) < 0.01
                    && Math.abs(c.layout.y - 250) < 0.01 && Math.abs(a.layout.width - 100) < 0.01);
        }
        {
            B d = doc();
            B row = d.add("display: flex; flex-direction: row-reverse; width: 300px");
            B a = row.add("width: 50px; height: 10px"), b = row.add("width: 60px; height: 10px");
            run(d, 1000, 800);
            t.check("row-reverse places the first item at the main end", Math.abs(a.layout.x - 250) < 0.01 && Math.abs(b.layout.x - 190) < 0.01);
        }
        {
            B d = doc();
            B row = d.add("display: flex; width: 120px");
            B txt = row.text("", "Supercalifragilistic word");
            B fix = row.add("width: 100px; height: 10px; flex: none");
            run(d, 1000, 800);
            // min-width:auto: the 20-char word (160dp at 8dp/char) cannot shrink; overflow is allowed.
            t.check("automatic minimum size keeps the longest word (" + txt.layout.width + ")", Math.abs(txt.layout.width - 160) < 0.01);
            B d2 = doc();
            B row2 = d2.add("display: flex; width: 120px");
            B txt2 = row2.text("min-width: 0", "Supercalifragilistic word");
            row2.add("width: 100px; height: 10px; flex: none");
            run(d2, 1000, 800);
            t.check("min-width: 0 lets the text item shrink (" + txt2.layout.width + ")", Math.abs(txt2.layout.width - 20) < 0.01);
            t.check("fixed sibling keeps its width", Math.abs(fix.layout.width - 100) < 0.01);
        }
        {
            B d = doc();
            B row = d.add("display: flex; width: 300px; padding: 10px; border: 2px solid; box-sizing: border-box; gap: 8px");
            B a = row.add("flex: 1; height: 10px; order: 2"), b = row.add("flex: 1; height: 10px; order: 1");
            run(d, 1000, 800);
            t.check("order reorders items; border-box content width 276 split with gap 8 -> 134 each",
                    Math.abs(b.layout.x - 12) < 0.01 && Math.abs(a.layout.x - 154) < 0.01 && Math.abs(a.layout.width - 134) < 0.01
                            && Math.abs(row.layout.width - 300) < 0.01);
        }
        t.scenario("flexbox: justify-content (6 modes), grow, shrink with min-width freeze, scaled shrink, wrap + gaps, align-items/self, auto margins, column grow, row-reverse, automatic minimum size, order, box-sizing");

        /* ---------- grid ---------- */
        {
            B d = doc();
            B g = d.add("display: grid; width: 800px; grid-template-columns: 200px 1fr 2fr; column-gap: 20px; row-gap: 10px");
            List<B> cells = new ArrayList<B>();
            for (int i = 0; i < 4; i++) cells.add(g.add("height: " + (20 + 10 * i) + "px"));
            run(d, 1000, 800);
            boolean ok = Math.abs(cells.get(0).layout.width - 200) < 0.01 && Math.abs(cells.get(1).layout.width - 186.667) < 0.01
                    && Math.abs(cells.get(2).layout.width - 373.333) < 0.01 && Math.abs(cells.get(1).layout.x - 220) < 0.01
                    && Math.abs(cells.get(2).layout.x - 426.667) < 0.01 && Math.abs(cells.get(3).layout.y - 50) < 0.01
                    && cells.get(3).layout.x == 0;
            t.check("grid 200px 1fr 2fr in 800 with gaps -> 200/186.67/373.33; row 2 at y=50 (row height = max 40 + gap 10)", ok);
            t.near("grid height = 40 + 10 + 50", 100, g.layout.height);
        }
        {
            B d = doc();
            B g = d.add("display: grid; width: 600px; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 0");
            B a = g.add("grid-column: span 2; height: 10px"), b = g.add("height: 10px"), c = g.add("grid-column: 1 / -1; height: 10px"),
                    e = g.add("height: 10px");
            run(d, 1000, 800);
            t.check("auto-placement: span 2, full-row 1 / -1, wraps to next row",
                    Math.abs(a.layout.width - 400) < 0.01 && Math.abs(b.layout.x - 400) < 0.01 && Math.abs(c.layout.width - 600) < 0.01
                            && Math.abs(c.layout.y - 10) < 0.01 && Math.abs(e.layout.y - 20) < 0.01 && e.layout.x == 0);
        }
        {
            B d = doc();
            B g = d.add("display: grid; width: 300px; grid-template-columns: 1fr 1fr");
            B a = g.text("", "Supercalifragilisticexpialidocious"); // 34 chars -> 272dp min-content
            B b = g.add("height: 10px");
            run(d, 1000, 800);
            t.check("1fr (minmax(auto, 1fr)) grows to the item's min-content (272) and the other fr takes the rest (28)",
                    Math.abs(a.layout.width - 272) < 0.01 && Math.abs(b.layout.width - 28) < 0.01);
            B d2 = doc();
            B g2 = d2.add("display: grid; width: 300px; grid-template-columns: repeat(2, minmax(0, 1fr))");
            B a2 = g2.text("", "Supercalifragilisticexpialidocious");
            run(d2, 1000, 800);
            t.check("minmax(0, 1fr) splits equally regardless of content (150)", Math.abs(a2.layout.width - 150) < 0.01);
        }
        {
            B d = doc();
            B g = d.add("display: grid; width: 900px; grid-template-columns: repeat(auto-fill, minmax(200px, 1fr)); gap: 16px");
            for (int i = 0; i < 5; i++) g.add("height: 10px");
            run(d, 1000, 800);
            // (900 + 16) / (200 + 16) = 4 tracks of (900 - 48) / 4 = 213.
            t.check("repeat(auto-fill, minmax(200px, 1fr)) -> 4 tracks of 213; 5th item on row 2",
                    Math.abs(g.kids.get(0).layout.width - 213) < 0.01 && Math.abs(g.kids.get(4).layout.y - 26) < 0.01);
        }
        t.scenario("grid: fixed + fr tracks with gaps, span / 1 / -1 auto-placement, fr minimum (auto vs 0), repeat(auto-fill, minmax())");

        /* ---------- block / inline / positioning / scroll ---------- */
        {
            B d = doc();
            B blk = d.add("width: 400px");
            B a = blk.add("height: 10px; margin-bottom: 20px"), b = blk.add("height: 10px; margin-top: 30px"),
                    c = blk.add("height: 10px; max-width: 100px; margin: 0 auto");
            run(d, 1000, 800);
            t.check("adjacent sibling margins collapse (max 30) and margin: 0 auto centres a max-width box",
                    Math.abs(b.layout.y - 40) < 0.01 && Math.abs(c.layout.x - 150) < 0.01 && Math.abs(c.layout.width - 100) < 0.01
                            && a.layout.width == 400);
        }
        {
            B d = doc();
            B blk = d.add("width: 300px; text-align: center");
            B b1 = blk.add(TagKind.BUTTON, LayoutNode.BUTTON, "padding: 0 10px", "OK");
            B b2 = blk.add(TagKind.BUTTON, LayoutNode.BUTTON, "padding: 0 10px", "Cancel");
            run(d, 1000, 800);
            // OK = 16 + 20 = 36, Cancel = 48 + 20 = 68 -> line 104 centred in 300 -> starts at 98.
            t.check("inline-block buttons flow on one line and honour text-align: center (" + b1.layout.x + "," + b2.layout.x + ")",
                    Math.abs(b1.layout.x - 98) < 0.01 && Math.abs(b2.layout.x - 134) < 0.01 && b1.layout.y == b2.layout.y);
        }
        {
            B d = doc();
            B card = d.add("position: relative; width: 200px; height: 100px; margin-left: 50px; border: 5px solid");
            B badge = card.add("position: absolute; top: 4px; right: 6px; width: 20px; height: 10px");
            B fill = card.add("position: absolute; inset: 0");
            run(d, 1000, 800);
            // content-box card: border box 210 x 110, padding box 200 x 100 at (5, 5).
            t.check("absolute: top/right against the positioned ancestor's padding box (" + badge.layout + ")",
                    badge.layout.hostParent == card.layout && Math.abs(badge.layout.x - (5 + 200 - 6 - 20)) < 0.01
                            && Math.abs(badge.layout.y - 9) < 0.01 && Math.abs(badge.layout.absX - (50 + 179)) < 0.01);
            t.check("absolute inset: 0 fills the padding box (" + fill.layout + ")", Math.abs(fill.layout.width - 200) < 0.01
                    && Math.abs(fill.layout.height - 100) < 0.01 && Math.abs(fill.layout.x - 5) < 0.01 && Math.abs(fill.layout.y - 5) < 0.01);
            t.check("content-box: border box = width + 2 x border", Math.abs(card.layout.width - 210) < 0.01 && Math.abs(card.layout.height - 110) < 0.01);
        }
        {
            B d = doc();
            B wrap = d.add("padding-top: 30px");
            B rel = wrap.add("position: relative; top: 7px; left: 3px; height: 10px");
            run(d, 1000, 800);
            t.check("position: relative offsets visually", Math.abs(rel.layout.y - 37) < 0.01 && Math.abs(rel.layout.x - 3) < 0.01);
        }
        {
            B d = doc();
            B sc = d.add("height: 100px; overflow-y: auto; padding: 10px");
            for (int i = 0; i < 3; i++) sc.add("height: 100px");
            B hidden = sc.add("display: none; height: 999px");
            run(d, 1000, 800);
            t.check("overflow-y: auto -> scroll container with content extent 320 (incl. padding)", sc.layout.scrollY
                    && Math.abs(sc.layout.scrollHeight - 320) < 0.01 && Math.abs(sc.layout.height - 120) < 0.01);
            t.check("display: none is not laid out", !hidden.layout.laidOut);
        }
        {
            B d = doc();
            B app = d.add("position: relative");
            B low = app.add("position: absolute; z-index: 1; width: 10px; height: 10px");
            B neg = app.add("position: absolute; z-index: -1; width: 10px; height: 10px");
            B flow = app.add("height: 10px");
            B high = app.add("position: absolute; z-index: 9; width: 10px; height: 10px");
            run(d, 1000, 800);
            List<LayoutNode> order = app.layout.hostChildren;
            t.check("paint order: negative z, in-flow, z 1, z 9", order.size() == 4 && order.get(0) == neg.layout
                    && order.get(1) == flow.layout && order.get(2) == low.layout && order.get(3) == high.layout);
        }
        {
            B d = doc();
            B outer = d.add("width: 400px");
            B pct = outer.add("width: 50%; padding: 10px; height: 20px");
            B cb = outer.add("width: 50%; padding: 10px; box-sizing: border-box; height: 20px");
            run(d, 1000, 800);
            t.check("percent width: content-box adds padding (220) / border-box includes it (200)",
                    Math.abs(pct.layout.width - 220) < 0.01 && Math.abs(cb.layout.width - 200) < 0.01);
        }
        t.scenario("block: sibling margin collapse, auto-margin centring, inline runs + text-align; position relative/absolute (insets, inset: 0), paint order by z-index, overflow scroll extents, display: none, percent + box-sizing");

        /* ---------- Workspace Board document (realistic .lpcss + LPST tree) ---------- */
        LpCssStylesheet sheet = LpCssStylesheet.parse(TestSupport.read(boardLpcss));
        CssCascadeResolver res = new CssCascadeResolver(sheet);
        BoardFixture f = BoardFixture.standard(true);
        ViewMirror mirror = f.mirror();
        StyledDocument sd = new StyledDocument(mirror, res);
        sd.rebuild();
        FlexGridLayoutEngine engine = new FlexGridLayoutEngine(new MonospaceTextMeasurer());
        ViewportContext desk = new ViewportContext(1280, 800, 2f, false);
        sd.layout(engine, desk);
        LayoutNode topbar = sd.element(f.ids.get("topbar")).layout, composer = sd.element(f.ids.get("composer")).layout;
        LayoutNode board = sd.element(f.ids.get("board")).layout;
        LayoutNode[] cols = {sd.element(f.ids.get("column1")).layout, sd.element(f.ids.get("column2")).layout,
                sd.element(f.ids.get("column3")).layout};
        t.check("topbar spans the viewport with height 53 (12 + 28 + 12 + 1 border)", topbar.width == 1280 && Math.abs(topbar.height - 53) < 0.01);
        LayoutNode brand = sd.element(f.ids.get("brand")).layout, summary = sd.element(f.ids.get("summary")).layout;
        t.check("topbar: justify-content space-between + align-items center", Math.abs(brand.x - 20) < 0.01
                && Math.abs(summary.x - (1280 - 20 - summary.width)) < 0.01 && Math.abs(summary.y - (12 + (28 - summary.height) / 2)) < 0.01);
        LayoutNode field = sd.element(f.ids.get("field")).layout, add = sd.element(f.ids.get("add")).layout;
        t.check("composer: flex: 1 field fills, button keeps its width, stretched to the line height",
                Math.abs(field.width - 1140) < 0.01 && Math.abs(add.width - 92) < 0.01 && Math.abs(add.x - 1168) < 0.01
                        && Math.abs(add.height - field.height) < 0.01 && Math.abs(composer.y - 53) < 0.01);
        float colW = (1240 - 32) / 3f;
        boolean three = true;
        for (int i = 0; i < 3; i++) {
            three &= Math.abs(cols[i].width - colW) < 0.01 && Math.abs(cols[i].x - (20 + i * (colW + 16))) < 0.01
                    && Math.abs(cols[i].y - cols[0].y) < 0.01;
        }
        t.check("1280dp: 3 equal columns repeat(3, minmax(0, 1fr)) of " + colW + " with 16dp gaps, same row", three);
        t.check("1280dp: columns share the row height (stretch)", cols[0].height == cols[1].height && cols[1].height == cols[2].height);
        LayoutNode card1 = sd.element(f.ids.get("card101")).layout, card2 = sd.element(f.ids.get("card102")).layout;
        t.check("cards fill the column content box and stack with the 10dp gap",
                Math.abs(card1.width - (colW - 26)) < 0.01 && Math.abs(card2.y - (card1.y + card1.height + 10)) < 0.01);
        t.facts.put("desk_column_width", colW);
        t.facts.put("desk_board_xywh", board.x + "," + board.y + "," + board.width + "," + board.height);
        LayoutNode backdrop = sd.element(f.ids.get("backdrop")).layout, drawer = sd.element(f.ids.get("drawer")).layout;
        t.check("position: fixed; inset: 0 backdrop covers the viewport on the overlay layer", backdrop.fixedLayer && backdrop.x == 0
                && backdrop.y == 0 && backdrop.width == 1280 && backdrop.height == 800);
        t.check("right-anchored 380dp drawer: x = 900, full height", drawer.fixedLayer && Math.abs(drawer.x - 900) < 0.01 && drawer.y == 0
                && Math.abs(drawer.width - 380) < 0.01 && Math.abs(drawer.height - 800) < 0.01);
        t.check("overlay layer paint order: backdrop (z 40) under drawer (z 50)", engine.fixedLayer.size() == 2
                && engine.fixedLayer.get(0) == backdrop && engine.fixedLayer.get(1) == drawer);
        LayoutNode close = sd.element(f.ids.get("close")).layout;
        t.check("drawer content is laid out inside the drawer (padding 20, column flex)", close.hostParent == drawer && close.x == 20
                && Math.abs(sd.element(f.ids.get("drawerField")).layout.width - 340) < 0.01);
        t.check("drawer is a vertical scroll container (overflow-y: auto)", drawer.scrollY);
        ComputedStyle cardStyle = sd.element(f.ids.get("card101")).computed;
        t.check("[data-priority=high] + inline --badge var: 4px #dc2626 left border", cardStyle.borderLeft == 4 && cardStyle.borderLeftColor == 0xffdc2626);
        t.check("document is the vertical scroll viewport", sd.document.layout.scrollY && sd.document.layout.height == 800);

        // Phone width: the same document reflows to one column.
        ViewportContext phone = new ViewportContext(390, 844, 3f, false);
        sd.layout(engine, phone);
        boolean one = true;
        for (int i = 0; i < 3; i++) one &= Math.abs(cols[i].width - 350) < 0.01 && Math.abs(cols[i].x - 20) < 0.01;
        one &= Math.abs(cols[1].y - (cols[0].y + cols[0].height + 16)) < 0.01 && Math.abs(cols[2].y - (cols[1].y + cols[1].height + 16)) < 0.01;
        t.check("390dp: @media (max-width: 899px) reflows to 1 column of 350dp stacked with 16dp row gaps", one);
        t.check("390dp: columns size to their own content again", cols[0].height > cols[1].height);
        t.check("390dp: composer field shrinks (250) next to the 92dp button", Math.abs(field.width - 250) < 0.01);
        t.check("390dp: drawer keeps 380dp (max-width 100% = 390) anchored right at x = 10", Math.abs(drawer.width - 380) < 0.01
                && Math.abs(drawer.x - 10) < 0.01 && Math.abs(drawer.height - 844) < 0.01);
        t.check("390dp: topbar texts wrap inside the bar without overlapping", brand.x + brand.width <= summary.x + 0.01
                && summary.x + summary.width <= 370.01);
        t.check("390dp: the document scrolls (content taller than 844dp)", sd.document.layout.scrollHeight > 844);
        t.facts.put("phone_document_scroll_height", sd.document.layout.scrollHeight);

        // Dark scheme: tokens flip, layout is unchanged.
        float cw = cols[0].width;
        sd.layout(engine, phone.withDark(true));
        t.color("dark scheme: column surface token", 0xff171a21, sd.element(f.ids.get("column1")).computed.backgroundColor);
        t.color("dark scheme: inherited text color", 0xffe6e9ef, sd.element(f.ids.get("brand")).computed.color);
        t.check("dark scheme does not change geometry", cols[0].width == cw);
        sd.layout(engine, desk);
        t.check("back to 1280dp: 3 columns again", Math.abs(cols[2].x - (20 + 2 * (colW + 16))) < 0.01);
        t.facts.put("engine_layout_calls_last_pass", engine.layoutCalls);
        t.facts.put("engine_cache_hits_last_pass", engine.cacheHits);
        t.scenario("Workspace Board: 1280dp 3 x repeat(3, minmax(0, 1fr)) + 16dp gaps -> 390dp single column; fixed inset:0 backdrop + 380dp right drawer; dark scheme");
        return t;
    }
}
