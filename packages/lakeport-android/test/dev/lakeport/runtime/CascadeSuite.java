package dev.lakeport.runtime;

import dev.lakeport.runtime.css.ComputedStyle;
import dev.lakeport.runtime.css.CssCascadeResolver;
import dev.lakeport.runtime.css.CssColor;
import dev.lakeport.runtime.css.CssTransform;
import dev.lakeport.runtime.css.CssGradient;
import dev.lakeport.runtime.css.CssLength;
import dev.lakeport.runtime.css.CssShadow;
import dev.lakeport.runtime.css.GridTemplate;
import dev.lakeport.runtime.css.LpCssStylesheet;
import dev.lakeport.runtime.css.StyledNode;
import dev.lakeport.runtime.css.TagKind;
import dev.lakeport.runtime.css.ViewportContext;

import java.util.Arrays;
import java.util.List;
import java.util.Map;

/** `.lpcss` v1 loader + CSS Cascade 5 / Variables / inheritance / media / pseudo / attribute / value suite. */
final class CascadeSuite {
    private CascadeSuite() {}

    static ComputedStyle cs(CssCascadeResolver r, TestNode n, ViewportContext vp) {
        if (n == null) return null;
        return r.compute(n, cs(r, n.parent, vp), vp);
    }

    @SuppressWarnings("unchecked")
    static TestSupport run(String lpcss, String rulesJson) throws Exception {
        TestSupport t = new TestSupport("lpcss-cascade-inheritance");
        byte[] bytes = TestSupport.read(lpcss);
        LpCssStylesheet sheet = LpCssStylesheet.parse(bytes);
        t.facts.put("lpcss_bytes", bytes.length);
        t.facts.put("rules", sheet.rules.size());
        t.facts.put("strings", sheet.strings.size());

        /* ---------- binary layout cross-check against the independent fixture compiler's sidecar ---------- */
        Map<String, Object> side = (Map<String, Object>) TestSupport.parseJson(new String(TestSupport.read(rulesJson), "UTF-8"));
        List<Object> rules = (List<Object>) side.get("rules");
        t.eq("rule count equals sidecar", rules.size(), sheet.rules.size());
        int mism = 0;
        for (int i = 0; i < rules.size() && i < sheet.rules.size(); i++) {
            Map<String, Object> jr = (Map<String, Object>) rules.get(i);
            LpCssStylesheet.Rule r = sheet.rules.get(i);
            boolean ok = num(jr, "layerOrder") == r.layerOrder && num(jr, "sourceOrder") == r.sourceOrder
                    && num(jr, "specificity") == r.specificity && num(jr, "mediaFlags") == r.mediaFlags
                    && ((Double) jr.get("minWidth")).floatValue() == r.minWidth && ((Double) jr.get("maxWidth")).floatValue() == r.maxWidth;
            List<Object> chain = (List<Object>) jr.get("chain");
            ok &= chain.size() == r.chain.length;
            for (int k = 0; ok && k < chain.size(); k++) {
                Map<String, Object> jc = (Map<String, Object>) chain.get(k);
                LpCssStylesheet.Compound c = r.chain[k];
                ok = num(jc, "comb") == c.combinatorToRight && num(jc, "tag") == c.tagMatch && num(jc, "pseudo") == c.pseudoFlags
                        && jc.get("classes").equals(Arrays.asList(c.classes));
                List<Object> ja = (List<Object>) jc.get("attrs");
                ok &= ja.size() == c.attrs.length;
                for (int a = 0; ok && a < ja.size(); a++) {
                    List<Object> x = (List<Object>) ja.get(a);
                    ok = x.get(0).equals(c.attrs[a].name) && ((Double) x.get(1)).intValue() == c.attrs[a].op
                            && (x.get(2) == null ? c.attrs[a].value == null : x.get(2).equals(c.attrs[a].value));
                }
            }
            List<Object> decls = (List<Object>) jr.get("decls");
            ok &= decls.size() == r.declarations.length;
            for (int k = 0; ok && k < decls.size(); k++) {
                List<Object> d = (List<Object>) decls.get(k);
                ok = d.get(0).equals(r.declarations[k].property) && d.get(1).equals(r.declarations[k].rawValue)
                        && (((Double) d.get(2)).intValue() == 1) == r.declarations[k].important;
            }
            if (!ok) mism++;
        }
        t.eq("every rule decodes byte-for-byte like the fixture compiler wrote it", 0, mism);
        t.eq("layer orders", Arrays.asList(0, 1, 2), sheet.layerOrders());
        t.eq("unlayered :root is 0xFFFF", 0xFFFF, sheet.rules.get(0).layerOrder);
        t.eq(":root specificity (0,1,0)", 0x100L, sheet.rules.get(0).specificity);
        t.scenario("binary .lpcss v1 decoded and cross-checked against the fixture compiler's rule sidecar");

        /* ---------- strict loader negatives ---------- */
        negative(t, "bad magic", patch(bytes, 0, 0x58));
        negative(t, "version 2", patch(bytes, 4, 2));
        negative(t, "unknown header flags", patch(bytes, 6, 16));
        negative(t, "keyframes != 0", patch(bytes, 16, 1));
        negative(t, "reserved != 0", patch(bytes, 20, 1));
        negative(t, "truncated", Arrays.copyOf(bytes, bytes.length - 3));
        byte[] trailing = Arrays.copyOf(bytes, bytes.length + 1);
        negative(t, "trailing byte", trailing);
        byte[] huge = bytes.clone();
        huge[12] = (byte) 0xff;
        huge[13] = (byte) 0xff;
        negative(t, "impossible ruleCount", huge);
        t.scenario("loader fails closed on bad magic/version/flags/reserved/truncation/trailing bytes/counts");

        CssCascadeResolver res = new CssCascadeResolver(sheet);
        ViewportContext wide = new ViewportContext(1280, 800, 2.625f, false), phone = new ViewportContext(390, 844, 3f, false);
        ViewportContext dark = wide.withDark(true);
        TestNode doc = TestNode.doc();

        /* ---------- 1/2/3: layers, importance, specificity, order ---------- */
        t.color("unlayered beats later more-specific @layer rule", 0xff0000ff, cs(res, doc.child(TagKind.DIV, "t-layer", "x"), wide).color);
        t.color("earliest-layer !important wins over later layer / unlayered !important", 0xff010101,
                cs(res, doc.child(TagKind.DIV, "t-imp", "x", "y"), wide).color);
        t.color("unlayered !important beats layered normal", 0xff050505, cs(res, doc.child(TagKind.DIV, "t-imp2", "x"), wide).color);
        t.color("higher specificity beats later source order (same layer)", 0xff0a0a0a, cs(res, doc.child(TagKind.DIV, "t-spec", "y"), wide).color);
        t.color("specificity tie broken by sourceOrder", 0xff0d0d0d, cs(res, doc.child(TagKind.DIV, "t-order"), wide).color);
        t.color("later @layer beats earlier @layer (normal)", 0xff0e0e02, cs(res, doc.child(TagKind.DIV, "t-laylow"), wide).color);
        t.scenario("CSS Cascade 5: unlayered > layered (normal), earliest-layer !important wins, specificity then source order");

        /* ---------- 4: custom properties ---------- */
        TestNode tv = doc.child(TagKind.DIV, "t-var");
        ComputedStyle v = cs(res, tv, wide);
        t.near("var(--space) uses element's own --space", 20, v.paddingTop.resolve(0));
        t.near("var(--missing, 7px) fallback", 7, v.paddingLeft.resolve(0));
        t.near("nested fallback var(--missing, var(--space))", 20, v.paddingRight.resolve(0));
        t.near("custom property chain --chain-1 -> --chain-2", 6, v.marginTop.resolve(0));
        ComputedStyle vc = cs(res, tv.child(TagKind.SPAN, "t-var-child"), wide);
        t.near("child inherits the parent's --space", 20, vc.paddingBottom.resolve(0));
        t.near("unrelated element sees :root --space", 10, cs(res, doc.child(TagKind.DIV, "t-var-child"), wide).paddingBottom.resolve(0));
        ComputedStyle cy = cs(res, doc.child(TagKind.DIV, "t-cycle"), wide);
        t.near("cycle member --a is invalid -> fallback 33px", 33, cy.width.resolve(0));
        t.near("self-cycle --self -> fallback 44px", 44, cy.height.resolve(0));
        t.check("var(--a) without fallback -> invalid at computed-value time -> min-width initial (auto)", cy.minWidth.isAuto());
        t.check("cycle members are absent from computed custom properties",
                cy.custom.get("--a") == null && cy.custom.get("--b") == null && cy.custom.get("--self") == null);
        t.color("LPST inline --badge overrides stylesheet --badge", 0xff00ff00,
                cs(res, doc.child(TagKind.DIV, "t-inline").var("--badge", "#00ff00"), wide).backgroundColor);
        t.color("author !important custom property beats inline var", 0xffff00ff,
                cs(res, doc.child(TagKind.DIV, "t-inline-imp").var("--badge", "#00ff00"), wide).backgroundColor);
        ComputedStyle gp = cs(res, doc.child(TagKind.DIV, "t-gap"), wide);
        t.near("shorthand with var(): padding-top", 3, gp.paddingTop.resolve(0));
        t.near("shorthand with var() + calc(): padding-right", 6, gp.paddingRight.resolve(0));
        t.scenario("custom properties: :root + element scopes, inheritance, var() fallbacks, chains, cycle safety, inline LPST vars");

        /* ---------- 5: typography inheritance ---------- */
        TestNode type = doc.child(TagKind.DIV, "t-type");
        TestNode text = type.child(TagKind.SPAN);
        ComputedStyle ts = cs(res, text, wide);
        t.color("color inherits", 0xff123456, ts.color);
        t.near("font-size inherits", 18, ts.fontSize);
        t.eq("font-weight inherits", 700, ts.fontWeight);
        t.eq("text-align inherits", ComputedStyle.TA_CENTER, ts.textAlign);
        t.eq("text-transform inherits", ComputedStyle.TT_UPPERCASE, ts.textTransform);
        t.near("letter-spacing inherits as computed px (0.1em of 18px)", 1.8, ts.letterSpacing, 1e-4);
        ComputedStyle small = cs(res, type.child(TagKind.SPAN, "t-small"), wide);
        t.check("unitless line-height inherits as a number", small.lineHeightKind == ComputedStyle.LH_NUMBER && small.lineHeight == 1.5f);
        t.near("used line-height scales with the child font (1.5 x 10px)", 15, small.lineHeightPx(small.fontSize));
        TestNode pct = doc.child(TagKind.DIV, "t-type", "t-type-pct");
        ComputedStyle pchild = cs(res, pct.child(TagKind.SPAN, "t-small"), wide);
        t.check("percentage line-height inherits as computed px (150% of 18px)", pchild.lineHeightKind == ComputedStyle.LH_PX
                && Math.abs(pchild.lineHeight - 27f) < 1e-3);
        t.near("em font-size relative to parent (1.5em of 18px)", 27, cs(res, type.child(TagKind.SPAN, "t-em"), wide).fontSize);
        t.color("color: inherit", 0xff123456, cs(res, type.child(TagKind.SPAN, "t-inherit"), wide).color);
        ComputedStyle ini = cs(res, type.child(TagKind.SPAN, "t-initial"), wide);
        t.near("font-size: initial -> 16px", 16, ini.fontSize);
        t.color("color: initial -> canvas text black", 0xff000000, ini.color);
        t.eq("font-weight: unset inherits (700)", 700, cs(res, type.child(TagKind.SPAN, "t-unset"), wide).fontWeight);
        TestNode raw = type.child(TagKind.RAW_TEXT);
        raw.classes.add("t-small");
        ComputedStyle rawS = cs(res, raw, wide);
        t.check("anonymous text matches no selector and inherits", rawS.fontSize == 18 && rawS.color == 0xff123456);
        t.color("non-inherited background is not inherited", 0, cs(res, doc.child(TagKind.DIV, "t-bg-inherit").child(TagKind.DIV), wide).backgroundColor);
        t.color("background-color: inherit", 0xfffafafa,
                cs(res, doc.child(TagKind.DIV, "t-bg-inherit").child(TagKind.DIV, "t-bg-inherit-child"), wide).backgroundColor);
        t.scenario("typography inheritance (color/font-size/font-weight/line-height/letter-spacing/text-align/text-transform) + inherit/initial/unset");

        /* ---------- 6/7: attributes and pseudo-classes ---------- */
        ComputedStyle high = cs(res, doc.child(TagKind.DIV, "card").attr("priority", "high"), wide);
        t.check("[data-priority=\"high\"] border-left 4px #ef4444", high.borderLeft == 4 && high.borderLeftColor == 0xffef4444);
        t.near("[data-priority] exists matcher", 3, high.paddingTop.resolve(0));
        t.near("[data-priority=\"low\"] beats [data-priority] by order", 9, cs(res, doc.child(TagKind.DIV, "card").attr("priority", "low"), wide).paddingTop.resolve(0));
        t.check("no attribute -> no match", cs(res, doc.child(TagKind.DIV, "card"), wide).borderLeft == 0);
        t.color(".btn", 0xff2563eb, cs(res, doc.child(TagKind.BUTTON, "btn"), wide).backgroundColor);
        t.color(".btn:active", 0xff1d4ed8, cs(res, doc.child(TagKind.BUTTON, "btn").state(StyledNode.ACTIVE), wide).backgroundColor);
        t.near(".btn:disabled opacity", 0.5, cs(res, doc.child(TagKind.BUTTON, "btn").state(StyledNode.DISABLED), wide).opacity);
        t.color(".btn:hover", 0xffffffff, cs(res, doc.child(TagKind.BUTTON, "btn").state(StyledNode.HOVER), wide).color);
        ComputedStyle foc = cs(res, doc.child(TagKind.INPUT, "field").state(StyledNode.FOCUS), wide);
        t.color(".field:focus border-top-color", 0xff2563eb, foc.borderTopColor);
        t.color("unfocused field border-top-color = currentColor", 0xff111111, cs(res, doc.child(TagKind.INPUT, "field"), wide).borderTopColor);
        t.scenario("[data-*] exists/equals matchers and :hover/:focus/:active/:disabled");

        /* ---------- 8: media ---------- */
        TestNode media = doc.child(TagKind.DIV, "t-media");
        t.near("@media (min-width: 900px) at 1280dp", 300, cs(res, media, wide).width.resolve(0));
        t.near("@media (max-width: 899px) at 390dp", 200, cs(res, media, phone).width.resolve(0));
        t.near("boundary 899dp matches max-width 899px", 200, cs(res, media, wide.withSize(899, 800)).width.resolve(0));
        t.near("boundary 900dp matches min-width 900px", 300, cs(res, media, wide.withSize(900, 800)).width.resolve(0));
        ComputedStyle dm = cs(res, media, dark);
        t.color("(prefers-color-scheme: dark)", 0xffeeeeee, dm.color);
        t.near("(min-width: 900px) and (prefers-color-scheme: dark)", 50, dm.height.resolve(0));
        t.check("light-only rule absent in dark", dm.backgroundColor == 0);
        t.color("(prefers-color-scheme: light)", 0xfffffffe, cs(res, media, wide).backgroundColor);
        t.check("dark+wide rule absent on a dark phone", cs(res, media, phone.withDark(true)).height.isAuto());
        t.color(":root token in light", 0xff2563eb, cs(res, doc.child(TagKind.DIV, "t-brand"), wide).color);
        t.color(":root token redefined under dark scheme", 0xff93c5fd, cs(res, doc.child(TagKind.DIV, "t-brand"), dark).color);
        t.scenario("@media min/max-width (dp) incl. boundaries and prefers-color-scheme dark/light");

        /* ---------- 9: shorthands / values ---------- */
        ComputedStyle sh = cs(res, doc.child(TagKind.DIV, "t-short"), wide);
        t.check("padding: 1px 2px 3px", sh.paddingTop.px == 1 && sh.paddingRight.px == 2 && sh.paddingBottom.px == 3 && sh.paddingLeft.px == 2);
        t.check("margin: 4px auto", sh.marginTop.px == 4 && sh.marginRight.isAuto() && sh.marginBottom.px == 4 && sh.marginLeft.isAuto());
        t.check("border: 2px dashed rgba(255,0,0,.5)", sh.borderTop == 2 && sh.borderLeft == 2 && sh.borderTopStyle == ComputedStyle.BS_DASHED
                && sh.borderRightColor == 0x80ff0000);
        t.check("border-radius: 8px 4px / 2px", sh.radii[0].px == 8 && sh.radii[1].px == 2 && sh.radii[2].px == 4 && sh.radii[3].px == 2
                && sh.radii[4].px == 8 && sh.radii[6].px == 4);
        t.check("flex: 2 -> 2 1 0%", sh.flexGrow == 2 && sh.flexShrink == 1 && sh.flexBasis.isValue() && sh.flexBasis.pct == 0 && sh.flexBasis.px == 0);
        t.check("gap: 12px 6px", sh.rowGap.px == 12 && sh.columnGap.px == 6);
        ComputedStyle s2 = cs(res, doc.child(TagKind.DIV, "t-short2"), wide);
        t.check("flex: none -> 0 0 auto", s2.flexGrow == 0 && s2.flexShrink == 0 && s2.flexBasis.isAuto());
        t.check("padding-inline: 5px 6px (logical)", s2.paddingLeft.px == 5 && s2.paddingRight.px == 6);
        t.check("margin-block: 7px (logical)", s2.marginTop.px == 7 && s2.marginBottom.px == 7);
        t.check("border-bottom: 1px solid -> currentColor", s2.borderBottom == 1 && s2.borderBottomColor == 0xff00ff00 && s2.borderTop == 0);
        ComputedStyle ins = cs(res, doc.child(TagKind.DIV, "t-inset"), wide);
        t.check("inset: 0 10% auto 5px + position fixed + z-index", ins.position == ComputedStyle.P_FIXED && ins.top.px == 0
                && ins.right.pct == 10 && ins.bottom.isAuto() && ins.left.px == 5 && !ins.zIndexAuto && ins.zIndex == 40);
        t.check("position: fixed is blockified", ins.display == ComputedStyle.D_BLOCK);
        ComputedStyle bg = cs(res, doc.child(TagKind.DIV, "t-bg"), wide);
        CssGradient g = bg.backgroundImage;
        t.check("background: linear-gradient(135deg, red, blue 80%)", g != null && g.type == CssGradient.LINEAR && g.angleDeg == 135
                && g.argb()[0] == 0xffff0000 && g.argb()[1] == 0xff0000ff && g.positions[1].pct == 80 && bg.backgroundColor == 0);
        t.near("gradient stop offsets fix-up", 0.8, g.offsets(100)[1], 1e-6);
        ComputedStyle bg2 = cs(res, doc.child(TagKind.DIV, "t-bg2"), wide);
        t.check("background: color + to-right gradient", bg2.backgroundColor == 0xfffdfdfd && bg2.backgroundImage != null
                && bg2.backgroundImage.angleFor(100, 50) == 90);
        ComputedStyle shd = cs(res, doc.child(TagKind.DIV, "t-shadow"), wide);
        t.check("box-shadow: 2 layers, second inset", shd.boxShadow.size() == 2 && shd.boxShadow.get(1).inset);
        t.near("box-shadow -> elevation (y + blur/2)/2", 5, CssShadow.elevationDp(shd.boxShadow));
        t.eq("box-shadow -> shadow alpha 0.25", 64, CssShadow.shadowColor(shd.boxShadow) >>> 24);
        ComputedStyle gr = cs(res, doc.child(TagKind.DIV, "t-grid"), wide);
        List<GridTemplate.Track> tr = gr.gridTemplateColumns.tracks;
        t.check("repeat(3, minmax(0, 1fr))", tr.size() == 3 && tr.get(0).kind == GridTemplate.Track.MINMAX && tr.get(0).min.kind == GridTemplate.Track.FIXED
                && tr.get(0).min.length.px == 0 && tr.get(0).max.kind == GridTemplate.Track.FR && tr.get(0).max.fr == 1);
        List<GridTemplate.Track> tr2 = cs(res, doc.child(TagKind.DIV, "t-grid2"), wide).gridTemplateColumns.tracks;
        t.check("200px 1fr 2fr", tr2.size() == 3 && tr2.get(0).length.px == 200 && tr2.get(1).fr == 1 && tr2.get(2).fr == 2);
        GridTemplate auto = cs(res, doc.child(TagKind.DIV, "t-grid3"), wide).gridTemplateColumns;
        t.eq("repeat(auto-fill, minmax(200px, 1fr)) expands to 4 tracks in 900dp (gap 16)", 4, auto.expand(900, 16).size());
        ComputedStyle un = cs(res, doc.child(TagKind.DIV, "t-units"), wide);
        t.near("2rem = 32dp", 32, un.width.resolve(0));
        t.near("50vh at 800dp", 400, un.height.resolve(0));
        t.near("10vw at 1280dp", 128, un.minHeight.resolve(0));
        t.near("calc(100% - 32px) at basis 400", 368, un.maxWidth.resolve(400));
        t.check("calc() keeps the percentage symbolic", un.maxWidth.dependsOnBasis() && Float.isNaN(un.maxWidth.resolve(Float.NaN)));
        t.near("1.5em with font-size 20px", 30, un.marginLeft.resolve(0));
        ComputedStyle col = cs(res, doc.child(TagKind.DIV, "t-colors"), wide);
        t.color("#abc", 0xffaabbcc, col.color);
        t.color("hsl(120, 100%, 25%)", 0xff008000, col.backgroundColor);
        t.color("rebeccapurple", 0xff663399, col.borderTopColor);
        t.color("#11223344", 0x44112233, col.borderRightColor);
        t.color("transparent", 0, col.borderBottomColor);
        int ok = col.borderLeftColor;
        t.check("oklch(62.8% 0.2577 29.23) ~ #ff0000 (got " + TestSupport.hex(ok) + ")", ((ok >> 16) & 0xff) >= 250 && ((ok >> 8) & 0xff) <= 6 && (ok & 0xff) <= 6);
        ComputedStyle tw = cs(res, doc.child(TagKind.DIV, "t-tw"), wide);
        t.color("color-mix(in oklab, black 40%, transparent)", 0x66000000, tw.backgroundColor);
        t.color("rgb(37 99 235 / 50%)", 0x802563eb, tw.color);
        t.check("unsupported properties are reported, never silently claimed",
                !res.unsupportedProperties().contains("transform") && res.unsupportedProperties().contains("filter")
                        && !res.unsupportedProperties().contains("outline-color"));
        t.facts.put("unsupported_properties", res.unsupportedProperties().toString());
        CssCascadeResolver missingEffects = new CssCascadeResolver(LpCssStylesheet.compileCss(
                ".probe{color:red;--token:yes;backdrop-filter:blur(8px);perspective:12px;"
                + "font-feature-settings:'liga';made-up:1}.probe{backdrop-filter:blur(4px)}"));
        t.check("recognized no-effect properties and unknown properties are all diagnosed once",
                missingEffects.unsupportedProperties().equals(new java.util.TreeSet<String>(Arrays.asList(
                        "backdrop-filter", "perspective", "font-feature-settings", "made-up"))));
        t.color("unsupported-effect diagnostics preserve effective supported color", 0xffff0000,
                cs(missingEffects, doc.child(TagKind.DIV, "probe"), wide).color);
        t.check("supported declarations and custom storage alone emit no unsupported warning",
                new CssCascadeResolver(LpCssStylesheet.compileCss("div{color:blue;--token:yes}"))
                        .unsupportedProperties().isEmpty());
        t.check("named color table has 148 CSS names + system colors", CssColor.namedCount() >= 148);
        ComputedStyle individual = res.computeWithStyleAttribute(doc.child(TagKind.DIV),
                "scale:150% 50%; transform:translateY(3px); rotate:var(--angle); translate:25% -8px; --angle:6deg", null, wide);
        t.check("individual T R S precedes transform list", individual.transform.ops.length == 4
                && individual.transform.ops[0].kind == CssTransform.OP_TRANSLATE
                && individual.transform.ops[1].kind == CssTransform.OP_ROTATE
                && individual.transform.ops[2].kind == CssTransform.OP_SCALE
                && individual.transform.ops[3].kind == CssTransform.OP_TRANSLATE);
        float[] individualValue = individual.transform.resolve(200,100);
        t.near("individual translate percentage",50,individualValue[0]);
        t.near("individual translate with list",-5,individualValue[1]);
        t.near("individual percent scale X",1.5f,individualValue[2]);
        t.near("individual percent scale Y",.5f,individualValue[3]);
        t.near("individual rotate dynamic var",6,individualValue[4]);
        ComputedStyle inheritedIndividual = res.computeWithStyleAttribute(doc.child(TagKind.DIV),
                "translate:inherit; rotate:inherit; scale:none; transform:none",individual,wide);
        t.check("individual inheritance and none remain independent", inheritedIndividual.transform.ops.length == 2
                && inheritedIndividual.transform.resolve(200,100)[0] == 50);
        t.check("individual 3D axis rejected", CssTransform.parseIndividual("rotate","x 10deg",null) == null);
        t.check("individual 3D components rejected", CssTransform.parseIndividual("translate","1px 2px 3px",null) == null);
        String[] modernColors = {
            "oklch(62.3% .214 259.815)",
            "oklab(.6279553606 .2248630611 .1258462985 / 50%)",
            "lab(54.29054295% 80.80492033 69.89098826)",
            "lch(54.29054295 106.837191 40.852613deg)",
            "color(display-p3 1 .5 0)",
            "color(srgb-linear .21404114 0 1 / 25%)",
            "color-mix(in srgb, red, transparent)",
            "color-mix(in srgb, red 20%, blue 20%)",
            "color-mix(in srgb-linear, black, white)",
            "color-mix(in oklab, red, blue)",
            "color-mix(in oklch, red, blue)",
            "color-mix(in oklch longer hue, red, blue)",
        };
        int[] modernExpected = {0xff2b7fff, 0x80ff0000, 0xffff0000, 0xffff0000, 0xffff7600, 0x408000ff, 0x80ff0000, 0x66800080, 0xffbcbcbc, 0xff8c53a2, 0xffba00c2, 0xff009300};
        for (int i = 0; i < modernColors.length; i++) {
            long parsed = CssColor.parse(modernColors[i]);
            boolean matches = parsed != CssColor.INVALID;
            for (int channel = 0; channel < 4; channel++)
                matches &= Math.abs(((CssColor.argb(parsed) >>> (channel*8)) & 255) - ((modernExpected[i] >>> (channel*8)) & 255)) <= 1;
            t.check("modern colour " + modernColors[i], matches);
        }
        for (String invalidColor : new String[] {"lab(50% 0 0 0)", "color-mix(in srgb longer hue, red, blue)", "color-mix(in oklch sideways hue, red, blue)", "color-mix(in srgb, red -10%, blue)", "color-mix(in srgb, red 110%, blue)", "color-mix(in srgb, red 20% 30%, blue)", "color-mix(in srgb, red 0%, blue 0%)"})
            t.check("invalid modern colour " + invalidColor, CssColor.parse(invalidColor) == CssColor.INVALID);
        String deepColor = "red";
        for (int i = 0; i < 40; i++) deepColor = "color-mix(in srgb, " + deepColor + ", blue)";
        t.check("nested dynamic colour budget", CssColor.parse(deepColor) == CssColor.INVALID);
        t.scenario("shorthands padding/margin/border/border-radius/flex/gap/inset/background(gradient)/logical; box-shadow->elevation; grid-template-columns; units px/rem/em/%/vw/vh/calc; colors hex/rgb/hsl/oklch/color-mix/named");

        /* ---------- 10/11/12/13 ---------- */
        t.color("invalid declaration dropped -> lower priority applies", 0xff00aa00, cs(res, doc.child(TagKind.DIV, "t-invalid", "x"), wide).color);
        t.check("dropped declarations counted", res.invalidDeclarationsDropped() >= 1);
        TestNode outer = doc.child(TagKind.DIV, "outer");
        t.color("child combinator matches direct child", 0xff0e0e0e, cs(res, outer.child(TagKind.DIV, "direct"), wide).color);
        t.color("child combinator does not match grandchild", 0xff111111, cs(res, outer.child(TagKind.DIV).child(TagKind.DIV, "direct"), wide).color);
        t.color("descendant combinator matches grandchild", 0xff0f0f0f, cs(res, outer.child(TagKind.DIV).child(TagKind.DIV, "deep"), wide).color);
        ComputedStyle fl = cs(res, doc.child(TagKind.DIV, "t-flex").child(TagKind.SPAN), wide);
        t.eq("flex item span is blockified", ComputedStyle.D_BLOCK, fl.display);
        t.eq("UA: span is inline", ComputedStyle.D_INLINE, cs(res, doc.child(TagKind.DIV).child(TagKind.SPAN), wide).display);
        t.eq("UA: h1 2em bold", 32f, cs(res, doc.child(TagKind.H1), wide).fontSize);
        t.eq("UA: button inline-block", ComputedStyle.D_INLINE_BLOCK, cs(res, doc.child(TagKind.DIV).child(TagKind.BUTTON), wide).display);
        t.check("matchedRules() reports the matching author rules in source order",
                res.matchedRules(doc.child(TagKind.DIV, "t-order"), wide).size() == 2);
        CssLength l = cs(res, doc.child(TagKind.DIV, "t-media"), phone).width;
        t.check("CssLength toString", "200px".equals(l.toString()));

        ComputedStyle mot = cs(res, doc.child(TagKind.DIV, "t-motion"), wide);
        float[] tf = mot.transform.resolve(200f, 80f);
        t.near("transform translate(12px, -50%) tx", 12f, tf[0]);
        t.near("transform translate(12px, -50%) ty on 80dp box", -40f, tf[1]);
        t.near("transform scale(1.25)", 1.25f, tf[2]);
        t.near("transform rotate(15deg)", 15f, tf[4]);
        t.eq("transition list count", 2, mot.transitions.size());
        t.near("cubic-bezier(0.22, 1, 0.36, 1) midpoint > 0.7", 0.87f, mot.transitions.get(0).easing.sample(0.5f), 0.1f);

        ViewMirror pm = new ViewMirror();
        Wire2.Op opG = new Wire2.Op(); opG.element=dev.lakeport.runtime.MirrorFixture.props(0);opG.type="createElement"; opG.id = 1;
        Wire2.Op opPG = new Wire2.Op(); opPG.type = "place"; opPG.id = 1; opPG.parent = null; opPG.index = 0;
        Wire2.Op opT = new Wire2.Op(); opT.type = "createText"; opT.id = 2; opT.value = "Card body";
        Wire2.Op opPT = new Wire2.Op(); opPT.type = "place"; opPT.id = 2; opPT.parent = 1L; opPT.index = 0;
        dev.lakeport.runtime.MirrorFixture.apply(pm,opG); dev.lakeport.runtime.MirrorFixture.apply(pm,opPG); dev.lakeport.runtime.MirrorFixture.apply(pm,opT); dev.lakeport.runtime.MirrorFixture.apply(pm,opPT);
        PresentationFixture.set(pm,1,TagKind.DIV,"t-pseudo","",java.util.Collections.emptyList(),java.util.Collections.emptyList());
        dev.lakeport.runtime.ui.StyledDocument pdoc = new dev.lakeport.runtime.ui.StyledDocument(pm, res);
        pdoc.rebuild();
        dev.lakeport.runtime.layout.FlexGridLayoutEngine peng = new dev.lakeport.runtime.layout.FlexGridLayoutEngine(
                new dev.lakeport.runtime.layout.MonospaceTextMeasurer());
        pdoc.layout(peng, wide);
        dev.lakeport.runtime.ui.StyledDocument.Element hostEl = pdoc.element(1L);
        dev.lakeport.runtime.ui.StyledDocument.Element beforeEl = hostEl.beforeElement();
        t.check("::before pseudo-element materialized and laid out as 4dp left bar",
                beforeEl != null && beforeEl.isPseudoElement()
                        && Math.abs(beforeEl.layout.width - 4f) < 0.01f
                        && Math.abs(beforeEl.layout.x - 0f) < 0.01f
                        && Math.abs(beforeEl.layout.y - 10f) < 0.01f
                        && Math.abs(beforeEl.layout.height - (hostEl.layout.height - 20f)) < 0.01f
                        && beforeEl.computed.backgroundColor == 0xff10b981);
        byte[] navBytes = LakeportSession.encodeNavigate("/board/task/42?tab=notes");
        t.check("Wire2 Term.string navigate round-trips", "/board/task/42?tab=notes".equals(LakeportSession.decodeNavigate(navBytes)));
        byte[] backBytes = LakeportSession.encodeBack();
        Wire2.DataPayload backP = Wire2.decodeDataPayload(backBytes);
        t.check("Wire2 Term.unit back round-trips", "unit".equals(backP.code.tag) && "unit".equals(backP.term.tag));
        t.scenario("invalid-at-parse-time fallback, child vs descendant combinators, UA defaults, blockification, motion, ::before layout, router codecs");
        registeredProperties(t);
        MediaEnvironmentSuite.run(t);
        UnitlessMathSuite.run(t);
        StructuralSelectorSuite.run(t);
        return t;
    }

    private static void registeredProperties(TestSupport t) throws Exception {
        String[] strings = {"--tw-x", "<length>", "0px", "--theme", "4px"};
        java.nio.ByteBuffer b = java.nio.ByteBuffer.allocate(256).order(java.nio.ByteOrder.LITTLE_ENDIAN);
        b.putInt(0x5343504c).putShort((short) 1).putShort((short) 1);
        b.putInt(strings.length).putInt(0).putInt(0).putInt(2);
        for (String str : strings) {
            byte[] utf8 = str.getBytes(java.nio.charset.StandardCharsets.UTF_8);
            b.putShort((short) utf8.length).put(utf8);
        }
        b.putInt(0).putInt(1).put((byte) 0).putInt(2);
        b.putInt(3).putInt(1).put((byte) 1).putInt(4);
        byte[] binary = Arrays.copyOf(b.array(), b.position());
        LpCssStylesheet sheet = LpCssStylesheet.parse(binary);
        t.eq("binary registrations retained", 2, sheet.properties.size());
        CssCascadeResolver resolver = new CssCascadeResolver(sheet);
        ViewportContext vp = new ViewportContext(800, 600, 1, false);
        TestNode parent = TestNode.doc().child(TagKind.DIV).var("--tw-x", "30px").var("--theme", "12px");
        ComputedStyle p = cs(resolver, parent, vp);
        t.eq("own declaration beats registration default", "30px", p.custom.get("--tw-x"));
        TestNode child = parent.child(TagKind.DIV).var("--ref", "var(--tw-x)");
        ComputedStyle c = cs(resolver, child, vp);
        t.eq("registered inherits false resets on child", "0px", c.custom.get("--tw-x"));
        t.eq("var references use child's noninheriting default", "0px", c.custom.get("--ref"));
        t.eq("registered inherits true uses parent", "12px", c.custom.get("--theme"));
        t.eq("explicit inherit overrides registered inherits false", "30px",
                cs(resolver, parent.child(TagKind.DIV).var("--tw-x", "inherit"), vp).custom.get("--tw-x"));
        t.eq("initial resets registered property", "0px",
                cs(resolver, parent.child(TagKind.DIV).var("--tw-x", "initial"), vp).custom.get("--tw-x"));
        LpCssStylesheet hoverSheet = LpCssStylesheet.compileCss("@media (hover: hover) { div { --hover: yes; } }");
        CssCascadeResolver hoverResolver = new CssCascadeResolver(hoverSheet);
        t.eq("touch viewport excludes hover query", null, cs(hoverResolver, child, vp).custom.get("--hover"));
        t.eq("hover-capable viewport includes hover query", "yes", cs(hoverResolver, child,
                new ViewportContext(800, 600, 1, false, 1, true)).custom.get("--hover"));
        negative(t, "invalid registration inherits byte", patch(binary, binary.length - 18, 2));
        negative(t, "truncated registration", Arrays.copyOf(binary, binary.length - 1));
        t.scenario("binary @property defaults participate after cascade and obey inheritance");
    }

    static long num(Map<String, Object> m, String k) { return ((Double) m.get(k)).longValue(); }

    static byte[] patch(byte[] b, int off, int v) {
        byte[] c = b.clone();
        c[off] = (byte) v;
        return c;
    }

    static void negative(TestSupport t, String name, byte[] b) {
        try {
            LpCssStylesheet.parse(b);
            t.check("loader rejects " + name, false);
        } catch (LpCssStylesheet.FormatException e) {
            t.check("loader rejects " + name + " (" + e.getMessage() + ")", true);
        }
    }
}
