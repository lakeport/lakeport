package dev.lakeport.runtime.oracle;

import dev.lakeport.runtime.css.CssParse;
import dev.lakeport.runtime.css.OracleCssParse;
import dev.lakeport.runtime.css.LpCssStylesheet;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Pure Java CSS-text-to-{@code .lpcss} v1 compiler used by {@link LayoutOracleMain} when an oracle batch case
 * supplies raw {@code "css"} or a {@code .css} file path instead of a precompiled {@code .lpcss} binary.
 *
 * <p>Emits canonical little-endian {@code LPCS} v1 bytes (matching {@code LakeportCli.CssParser} + {@code LpCss.encode})
 * and feeds them through {@link LpCssStylesheet#parse(byte[])} so the exact production binary stylesheet reader is exercised.
 */
final class OracleCssCompiler {
    private OracleCssCompiler() {}

    private static final String[] TAGS = {
        "div", "span", "header", "section", "main", "aside", "footer", "nav",
        "h1", "h2", "h3", "p", "button", "input", "textarea"
    };
    private static final int TAG_ROOT = 0xFE;
    private static final int TAG_ANY = 0xFF;

    static LpCssStylesheet compileStylesheet(String cssSource) throws LpCssStylesheet.FormatException {
        return LpCssStylesheet.compileCss(cssSource);
    }

    static byte[] compileToLpCss(String cssSource) {
        String clean = stripComments(cssSource == null ? "" : cssSource);
        List<CssNode> ast = parseNodes(clean);
        WalkEnv env = new WalkEnv();
        walkNodes(ast, new ArrayList<String>(), MediaCond.UNCONDITIONAL, env);

        List<List<String>> orderedLayers = new ArrayList<List<String>>();
        postOrderLayers(env.layerRoots, new ArrayList<String>(), orderedLayers);
        Map<String, Integer> layerIndex = new HashMap<String, Integer>();
        for (int i = 0; i < orderedLayers.size(); i++) {
            layerIndex.put(joinLayerKey(orderedLayers.get(i)), Integer.valueOf(i));
        }

        StringInterner interner = new StringInterner();
        ByteArrayOutputStream ruleBuf = new ByteArrayOutputStream();
        int ruleCount = 0;
        long sourceOrder = 0L;

        for (PendingRule pr : env.pending) {
            int layerOrder = LpCssStylesheet.UNLAYERED;
            if (pr.layer != null && !pr.layer.isEmpty()) {
                Integer idx = layerIndex.get(joinLayerKey(pr.layer));
                if (idx != null) layerOrder = idx.intValue();
            }
            List<String> selectors = splitTop(pr.selector, ',');
            for (String rawSel : selectors) {
                String sel = rawSel.trim();
                if (sel.isEmpty()) continue;
                ParsedSelectorChain chain = parseSelectorChain(sel);
                if (chain == null || chain.compounds.isEmpty() || pr.decls.isEmpty()) {
                    continue;
                }
                int mf = pr.media.flags();
                float minW = pr.media.hasMin ? pr.media.minW : 0f;
                float maxW = pr.media.hasMax ? pr.media.maxW : 0f;

                writeU16LE(ruleBuf, layerOrder);
                writeU32LE(ruleBuf, sourceOrder++);
                writeU32LE(ruleBuf, chain.specificity);
                ruleBuf.write(mf & 0xFF);
                writeF32LE(ruleBuf, minW);
                writeF32LE(ruleBuf, maxW);
                ruleBuf.write(chain.compounds.size() & 0xFF);

                for (ChainCompound c : chain.compounds) {
                    ruleBuf.write(c.combinator & 0xFF);
                    ruleBuf.write(c.tag & 0xFF);
                    ruleBuf.write(c.pseudo & 0xFF);
                    ruleBuf.write(c.classes.size() & 0xFF);
                    for (String cls : c.classes) {
                        writeU32LE(ruleBuf, interner.intern(cls));
                    }
                    ruleBuf.write(c.attrs.size() & 0xFF);
                    for (AttrSpec a : c.attrs) {
                        writeU32LE(ruleBuf, interner.intern(a.name));
                        ruleBuf.write(a.op & 0xFF);
                        writeU32LE(ruleBuf, a.op == LpCssStylesheet.ATTR_EQUALS ? interner.intern(a.val) : 0L);
                    }
                }

                writeU16LE(ruleBuf, pr.decls.size());
                for (DeclSpec d : pr.decls) {
                    writeU32LE(ruleBuf, interner.intern(d.prop));
                    writeU32LE(ruleBuf, interner.intern(d.val));
                    ruleBuf.write(d.important ? 1 : 0);
                }
                ruleCount++;
            }
        }

        ByteArrayOutputStream kfBuf = new ByteArrayOutputStream();
        for (KeyframesSpec kf : env.keyframes) {
            writeU32LE(kfBuf, interner.intern(kf.name));
            writeU16LE(kfBuf, kf.offsets.size());
            for (int s = 0; s < kf.offsets.size(); s++) {
                writeF32LE(kfBuf, kf.offsets.get(s)[0]);
                List<DeclSpec> ds = kf.decls.get(s);
                writeU16LE(kfBuf, ds.size());
                for (DeclSpec d : ds) {
                    writeU32LE(kfBuf, interner.intern(d.prop));
                    writeU32LE(kfBuf, interner.intern(d.val));
                    kfBuf.write(0);
                }
            }
        }

        ByteArrayOutputStream strBuf = new ByteArrayOutputStream();
        for (String s : interner.items) {
            byte[] utf8 = s.getBytes(StandardCharsets.UTF_8);
            writeU16LE(strBuf, utf8.length);
            strBuf.write(utf8, 0, utf8.length);
        }

        byte[] strBytes = strBuf.toByteArray();
        byte[] ruleBytes = ruleBuf.toByteArray();
        ByteArrayOutputStream out = new ByteArrayOutputStream(LpCssStylesheet.HEADER_BYTES + strBytes.length + ruleBytes.length);
        writeU32LE(out, LpCssStylesheet.MAGIC & 0xFFFFFFFFL);
        writeU16LE(out, LpCssStylesheet.VERSION);
        writeU16LE(out, 0);
        writeU32LE(out, interner.items.size());
        writeU32LE(out, ruleCount);
        writeU32LE(out, env.keyframes.size()); // keyframesCount
        writeU32LE(out, 0L); // reserved
        out.write(strBytes, 0, strBytes.length);
        out.write(ruleBytes, 0, ruleBytes.length);
        byte[] kfBytes = kfBuf.toByteArray();
        out.write(kfBytes, 0, kfBytes.length);
        return out.toByteArray();
    }

    /* ------------------------------------------------------------------ AST & Tokenizer */

    private static final class DeclSpec {
        final String prop;
        final String val;
        final boolean important;

        DeclSpec(String prop, String val, boolean important) {
            this.prop = prop;
            this.val = val;
            this.important = important;
        }
    }

    private static final class CssNode {
        final boolean isAt;
        final String nameOrSelector;
        final String prelude;
        final List<CssNode> kids; // null for semicolon @layer;
        final List<DeclSpec> decls;

        private CssNode(boolean isAt, String nameOrSelector, String prelude, List<CssNode> kids, List<DeclSpec> decls) {
            this.isAt = isAt;
            this.nameOrSelector = nameOrSelector;
            this.prelude = prelude;
            this.kids = kids;
            this.decls = decls;
        }

        static CssNode style(String selector, List<DeclSpec> decls) {
            return new CssNode(false, selector, null, null, decls);
        }

        static CssNode atRule(String name, String prelude, List<CssNode> kids) {
            return new CssNode(true, name, prelude, kids, null);
        }
    }

    private static String stripComments(String s) {
        StringBuilder sb = new StringBuilder(s.length());
        int n = s.length();
        int i = 0;
        while (i < n) {
            char c = s.charAt(i);
            if (c == '"' || c == '\'') {
                char q = c;
                sb.append(c);
                i++;
                while (i < n && s.charAt(i) != q) {
                    if (s.charAt(i) == '\\' && i + 1 < n) {
                        sb.append(s.charAt(i)).append(s.charAt(i + 1));
                        i += 2;
                    } else {
                        sb.append(s.charAt(i++));
                    }
                }
                if (i < n) sb.append(s.charAt(i++));
            } else if (c == '/' && i + 1 < n && s.charAt(i + 1) == '*') {
                i += 2;
                while (i + 1 < n && !(s.charAt(i) == '*' && s.charAt(i + 1) == '/')) {
                    i++;
                }
                i = (i + 1 < n) ? (i + 2) : n;
                sb.append(' ');
            } else {
                sb.append(c);
                i++;
            }
        }
        return sb.toString();
    }

    private static List<CssNode> parseNodes(String s) {
        List<CssNode> out = new ArrayList<CssNode>();
        int n = s.length();
        int i = 0;
        while (i < n) {
            while (i < n && Character.isWhitespace(s.charAt(i))) i++;
            if (i >= n) break;
            if (s.charAt(i) == ';') {
                i++;
                continue;
            }
            int headStart = i;
            int paren = 0, bracket = 0;
            while (i < n) {
                char c = s.charAt(i);
                if (c == '"' || c == '\'') {
                    i = skipQuoted(s, i);
                    continue;
                }
                if (c == '(') paren++;
                else if (c == ')' && paren > 0) paren--;
                else if (c == '[') bracket++;
                else if (c == ']' && bracket > 0) bracket--;
                else if (paren == 0 && bracket == 0 && (c == '{' || c == ';')) {
                    break;
                }
                i++;
            }
            String head = s.substring(headStart, i).trim();
            if (i < n && s.charAt(i) == ';') {
                i++;
                if (head.startsWith("@")) {
                    String[] np = splitAtHeader(head);
                    out.add(CssNode.atRule(np[0], np[1], null));
                }
                continue;
            }
            if (i >= n || s.charAt(i) != '{') break;
            int blockStart = i + 1;
            int blockEnd = findMatchingBrace(s, i);
            String inner = s.substring(blockStart, blockEnd);
            i = Math.min(n, blockEnd + 1);

            if (head.startsWith("@")) {
                String[] np = splitAtHeader(head);
                String atName = np[0];
                if ("layer".equals(atName) || "media".equals(atName) || isKeyframesAt(atName)) {
                    out.add(CssNode.atRule(atName, np[1], parseNodes(inner)));
                } else {
                    out.add(CssNode.atRule(atName, np[1], new ArrayList<CssNode>()));
                }
            } else if (!head.isEmpty()) {
                out.add(CssNode.style(head, parseDeclarations(inner)));
            }
        }
        return out;
    }

    static boolean isKeyframesAt(String atName) {
        return "keyframes".equals(atName) || "-webkit-keyframes".equals(atName);
    }

    private static String[] splitAtHeader(String head) {
        int i = 1;
        int n = head.length();
        while (i < n && !Character.isWhitespace(head.charAt(i)) && head.charAt(i) != '(' && head.charAt(i) != '{') {
            i++;
        }
        String name = CssParse.lower(head.substring(1, i).trim());
        String prel = head.substring(i).trim();
        return new String[] {name, prel};
    }

    private static int skipQuoted(String s, int quoteIdx) {
        int n = s.length();
        char q = s.charAt(quoteIdx);
        int i = quoteIdx + 1;
        while (i < n && s.charAt(i) != q) {
            i += (s.charAt(i) == '\\' && i + 1 < n) ? 2 : 1;
        }
        return Math.min(n, i + 1);
    }

    private static int findMatchingBrace(String s, int openBraceIdx) {
        int n = s.length();
        int depth = 1;
        int i = openBraceIdx + 1;
        while (i < n && depth > 0) {
            char c = s.charAt(i);
            if (c == '"' || c == '\'') {
                i = skipQuoted(s, i);
                continue;
            }
            if (c == '{') depth++;
            else if (c == '}') {
                depth--;
                if (depth == 0) return i;
            }
            i++;
        }
        return n;
    }

    private static List<DeclSpec> parseDeclarations(String block) {
        List<DeclSpec> out = new ArrayList<DeclSpec>();
        for (String item : splitTop(block, ';')) {
            String t = item.trim();
            if (t.isEmpty()) continue;
            int colon = findTopLevelChar(t, ':');
            if (colon <= 0) continue;
            String rawProp = t.substring(0, colon).trim();
            String prop = rawProp.startsWith("--") ? rawProp : CssParse.lower(rawProp);
            String val = t.substring(colon + 1).trim();
            boolean imp = false;
            int bang = findLastTopLevelBang(val);
            if (bang >= 0) {
                String afterBang = CssParse.lower(val.substring(bang + 1).trim());
                if ("important".equals(afterBang)) {
                    imp = true;
                    val = val.substring(0, bang).trim();
                }
            }
            if (!prop.isEmpty() && !val.isEmpty()) {
                out.add(new DeclSpec(prop, val, imp));
            }
        }
        return out;
    }

    private static int findLastTopLevelBang(String s) {
        int n = s.length();
        int paren = 0, bracket = 0;
        int last = -1;
        int i = 0;
        while (i < n) {
            char c = s.charAt(i);
            if (c == '"' || c == '\'') {
                i = skipQuoted(s, i);
                continue;
            }
            if (c == '(') paren++;
            else if (c == ')' && paren > 0) paren--;
            else if (c == '[') bracket++;
            else if (c == ']' && bracket > 0) bracket--;
            else if (c == '!' && paren == 0 && bracket == 0) last = i;
            i++;
        }
        return last;
    }

    private static int findTopLevelChar(String s, char target) {
        int n = s.length();
        int paren = 0, bracket = 0;
        int i = 0;
        while (i < n) {
            char c = s.charAt(i);
            if (c == '"' || c == '\'') {
                i = skipQuoted(s, i);
                continue;
            }
            if (c == '(') paren++;
            else if (c == ')' && paren > 0) paren--;
            else if (c == '[') bracket++;
            else if (c == ']' && bracket > 0) bracket--;
            else if (c == target && paren == 0 && bracket == 0) return i;
            i++;
        }
        return -1;
    }

    static List<String> splitTop(String s, char sep) {
        List<String> out = new ArrayList<String>();
        int n = s.length();
        int paren = 0, bracket = 0;
        int start = 0;
        int i = 0;
        while (i < n) {
            char c = s.charAt(i);
            if (c == '"' || c == '\'') {
                i = skipQuoted(s, i);
                continue;
            }
            if (c == '(') paren++;
            else if (c == ')' && paren > 0) paren--;
            else if (c == '[') bracket++;
            else if (c == ']' && bracket > 0) bracket--;
            else if (c == sep && paren == 0 && bracket == 0) {
                out.add(s.substring(start, i));
                start = i + 1;
            }
            i++;
        }
        out.add(s.substring(start));
        return out;
    }

    /* ------------------------------------------------------------------ @layer Tree & @media Flattening */

    private static final class LayerNode {
        final String name;
        final List<LayerNode> kids = new ArrayList<LayerNode>();

        LayerNode(String name) {
            this.name = name;
        }
    }

    private static final class MediaCond {
        static final MediaCond UNCONDITIONAL = new MediaCond(false, 0f, false, 0f, false, false);

        final boolean hasMin;
        final float minW;
        final boolean hasMax;
        final float maxW;
        final boolean dark;
        final boolean light;

        MediaCond(boolean hasMin, float minW, boolean hasMax, float maxW, boolean dark, boolean light) {
            this.hasMin = hasMin;
            this.minW = minW;
            this.hasMax = hasMax;
            this.maxW = maxW;
            this.dark = dark;
            this.light = light;
        }

        int flags() {
            int f = 0;
            if (hasMin) f |= LpCssStylesheet.MEDIA_MIN_WIDTH;
            if (hasMax) f |= LpCssStylesheet.MEDIA_MAX_WIDTH;
            if (dark) f |= LpCssStylesheet.MEDIA_DARK;
            if (light) f |= LpCssStylesheet.MEDIA_LIGHT;
            return f;
        }

        static MediaCond and(MediaCond a, MediaCond b) {
            boolean hm = a.hasMin || b.hasMin;
            float mn = (a.hasMin && b.hasMin) ? Math.max(a.minW, b.minW) : (a.hasMin ? a.minW : b.minW);
            boolean hx = a.hasMax || b.hasMax;
            float mx = (a.hasMax && b.hasMax) ? Math.min(a.maxW, b.maxW) : (a.hasMax ? a.maxW : b.maxW);
            return new MediaCond(hm, mn, hx, mx, a.dark || b.dark, a.light || b.light);
        }
    }

    private static final class PendingRule {
        final List<String> layer; // empty = unlayered
        final MediaCond media;
        final String selector;
        final List<DeclSpec> decls;

        PendingRule(List<String> layer, MediaCond media, String selector, List<DeclSpec> decls) {
            this.layer = layer;
            this.media = media;
            this.selector = selector;
            this.decls = decls;
        }
    }

    private static final class WalkEnv {
        final List<LayerNode> layerRoots = new ArrayList<LayerNode>();
        int anonCount = 0;
        final List<PendingRule> pending = new ArrayList<PendingRule>();
        final List<KeyframesSpec> keyframes = new ArrayList<KeyframesSpec>();
    }

    /** One {@code @keyframes} block: name + (offset, declarations) stops in ascending offset order. */
    private static final class KeyframesSpec {
        final String name;
        final List<float[]> offsets = new ArrayList<float[]>();
        final List<List<DeclSpec>> decls = new ArrayList<List<DeclSpec>>();

        KeyframesSpec(String name) { this.name = name; }
    }

    /** Keyframe selector -> offset in [0, 1] (from / to / percentage), NaN if invalid. */
    static float keyframeOffset(String sel) {
        String t = CssParse.lower(sel.trim());
        if (t.equals("from")) return 0f;
        if (t.equals("to")) return 1f;
        if (!t.endsWith("%")) return Float.NaN;
        double v = CssParse.number(t.substring(0, t.length() - 1));
        if (Double.isNaN(v) || v < 0 || v > 100) return Float.NaN;
        return (float) (v / 100.0);
    }

    private static void collectKeyframes(CssNode at, WalkEnv env) {
        String name = at.prelude.trim();
        if (name.length() >= 2 && (name.charAt(0) == '"' || name.charAt(0) == '\'') && name.charAt(name.length() - 1) == name.charAt(0))
            name = name.substring(1, name.length() - 1);
        if (name.isEmpty() || at.kids == null) return;
        KeyframesSpec spec = new KeyframesSpec(name);
        List<Object[]> stops = new ArrayList<Object[]>();
        int seq = 0;
        for (CssNode k : at.kids) {
            if (k.isAt) continue;
            for (String sel : splitTop(k.nameOrSelector, ',')) {
                float off = keyframeOffset(sel);
                if (Float.isNaN(off)) continue;
                List<DeclSpec> ds = new ArrayList<DeclSpec>();
                for (DeclSpec d : k.decls) if (!d.important) ds.add(d); // CSS Animations 1 §3: !important ignored
                stops.add(new Object[] {Float.valueOf(off), Integer.valueOf(seq++), ds});
            }
        }
        if (stops.isEmpty()) return;
        java.util.Collections.sort(stops, (a, b) -> {
            int c = Float.compare((Float) a[0], (Float) b[0]);
            return c != 0 ? c : Integer.compare((Integer) a[1], (Integer) b[1]);
        });
        for (Object[] s : stops) {
            spec.offsets.add(new float[] {(Float) s[0]});
            @SuppressWarnings("unchecked")
            List<DeclSpec> ds = (List<DeclSpec>) s[2];
            spec.decls.add(ds);
        }
        env.keyframes.add(spec);
    }

    private static void insertLayerPath(List<LayerNode> nodes, List<String> path, int depth) {
        if (depth >= path.size()) return;
        String seg = path.get(depth);
        LayerNode found = null;
        for (LayerNode n : nodes) {
            if (n.name.equals(seg)) {
                found = n;
                break;
            }
        }
        if (found == null) {
            found = new LayerNode(seg);
            nodes.add(found);
        }
        insertLayerPath(found.kids, path, depth + 1);
    }

    private static void postOrderLayers(List<LayerNode> nodes, List<String> prefix, List<List<String>> out) {
        for (LayerNode n : nodes) {
            List<String> next = new ArrayList<String>(prefix);
            next.add(n.name);
            postOrderLayers(n.kids, next, out);
            out.add(next);
        }
    }

    private static String joinLayerKey(List<String> path) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < path.size(); i++) {
            if (i > 0) sb.append('\u0000');
            sb.append(path.get(i));
        }
        return sb.toString();
    }

    private static List<String> extendLayer(WalkEnv env, List<String> cur, String rawName) {
        List<String> full = new ArrayList<String>(cur);
        for (String p : rawName.split("\\.")) {
            String t = p.trim();
            if (!t.isEmpty()) full.add(t);
        }
        insertLayerPath(env.layerRoots, full, 0);
        return full;
    }

    private static void walkNodes(List<CssNode> nodes, List<String> curLayer, MediaCond curMedia, WalkEnv env) {
        for (CssNode n : nodes) {
            if (!n.isAt) {
                env.pending.add(new PendingRule(curLayer, curMedia, n.nameOrSelector, n.decls));
                continue;
            }
            if ("layer".equals(n.nameOrSelector)) {
                if (n.kids == null) {
                    for (String nm : splitTop(n.prelude, ',')) {
                        String t = nm.trim();
                        if (!t.isEmpty()) extendLayer(env, curLayer, t);
                    }
                } else {
                    List<String> nextLayer;
                    if (n.prelude.isEmpty()) {
                        env.anonCount++;
                        nextLayer = new ArrayList<String>(curLayer);
                        nextLayer.add("<anonymous-" + env.anonCount + ">");
                        insertLayerPath(env.layerRoots, nextLayer, 0);
                    } else {
                        nextLayer = extendLayer(env, curLayer, n.prelude);
                    }
                    walkNodes(n.kids, nextLayer, curMedia, env);
                }
            } else if (isKeyframesAt(n.nameOrSelector)) {
                collectKeyframes(n, env);
            } else if ("media".equals(n.nameOrSelector) && n.kids != null) {
                for (String altRaw : splitTop(n.prelude, ',')) {
                    MediaCond parsed = parseMediaAlt(altRaw);
                    if (parsed != null) {
                        walkNodes(n.kids, curLayer, MediaCond.and(curMedia, parsed), env);
                    }
                }
            }
        }
    }

    private static MediaCond parseMediaAlt(String raw) {
        String s = raw.trim();
        if (s.isEmpty()) return MediaCond.UNCONDITIONAL;
        MediaCond acc = MediaCond.UNCONDITIONAL;
        int n = s.length();
        int i = 0;
        while (i < n) {
            while (i < n && Character.isWhitespace(s.charAt(i))) i++;
            if (i >= n) break;
            if (s.charAt(i) == '(') {
                int depth = 1;
                int start = i + 1;
                i++;
                while (i < n && depth > 0) {
                    if (s.charAt(i) == '(') depth++;
                    else if (s.charAt(i) == ')') depth--;
                    i++;
                }
                int end = depth == 0 ? i - 1 : n;
                MediaCond feat = parseMediaFeature(s.substring(start, end).trim());
                if (feat == null) return null;
                acc = MediaCond.and(acc, feat);
            } else {
                int wStart = i;
                while (i < n && !Character.isWhitespace(s.charAt(i)) && s.charAt(i) != '(') i++;
                String word = CssParse.lower(s.substring(wStart, i));
                if ("and".equals(word) || "screen".equals(word) || "all".equals(word) || "only".equals(word)) {
                    continue;
                }
                return null;
            }
        }
        return acc;
    }

    private static MediaCond parseMediaFeature(String inner) {
        String low = CssParse.lower(inner.trim());
        int colon = low.indexOf(':');
        if (colon > 0) {
            String feat = low.substring(0, colon).trim();
            String val = low.substring(colon + 1).trim();
            if ("min-width".equals(feat)) {
                Float px = parseMediaPx(val);
                return px == null ? null : new MediaCond(true, px.floatValue(), false, 0f, false, false);
            }
            if ("max-width".equals(feat)) {
                Float px = parseMediaPx(val);
                return px == null ? null : new MediaCond(false, 0f, true, px.floatValue(), false, false);
            }
            if ("prefers-color-scheme".equals(feat)) {
                if ("dark".equals(val)) return new MediaCond(false, 0f, false, 0f, true, false);
                if ("light".equals(val)) return new MediaCond(false, 0f, false, 0f, false, true);
                return null;
            }
            return null;
        }
        // Media Queries Level 4 range syntax: e.g. width >= 768px, width < 600px, 640px <= width <= 1024px
        List<String> toks = tokenizeRange(low);
        if (toks.size() == 3) {
            if ("width".equals(toks.get(0))) {
                Float v = parseMediaPx(toks.get(2));
                return v == null ? null : applyWidthRight(MediaCond.UNCONDITIONAL, toks.get(1), v.floatValue());
            }
            if ("width".equals(toks.get(2))) {
                Float v = parseMediaPx(toks.get(0));
                return v == null ? null : applyWidthLeft(MediaCond.UNCONDITIONAL, v.floatValue(), toks.get(1));
            }
        } else if (toks.size() == 5 && "width".equals(toks.get(2))) {
            Float v1 = parseMediaPx(toks.get(0));
            Float v2 = parseMediaPx(toks.get(4));
            if (v1 == null || v2 == null) return null;
            MediaCond c1 = applyWidthLeft(MediaCond.UNCONDITIONAL, v1.floatValue(), toks.get(1));
            return c1 == null ? null : applyWidthRight(c1, toks.get(3), v2.floatValue());
        }
        return null;
    }

    private static MediaCond applyWidthRight(MediaCond base, String op, float v) {
        if (">=".equals(op)) return MediaCond.and(base, new MediaCond(true, v, false, 0f, false, false));
        if (">".equals(op)) return MediaCond.and(base, new MediaCond(true, v + 0.02f, false, 0f, false, false));
        if ("<=".equals(op)) return MediaCond.and(base, new MediaCond(false, 0f, true, v, false, false));
        if ("<".equals(op)) return MediaCond.and(base, new MediaCond(false, 0f, true, v - 0.02f, false, false));
        return null;
    }

    private static MediaCond applyWidthLeft(MediaCond base, float v, String op) {
        if ("<=".equals(op)) return applyWidthRight(base, ">=", v);
        if ("<".equals(op)) return applyWidthRight(base, ">", v);
        if (">=".equals(op)) return applyWidthRight(base, "<=", v);
        if (">".equals(op)) return applyWidthRight(base, "<", v);
        return null;
    }

    private static List<String> tokenizeRange(String s) {
        List<String> toks = new ArrayList<String>();
        StringBuilder cur = new StringBuilder();
        int n = s.length();
        int i = 0;
        while (i < n) {
            char c = s.charAt(i);
            if (c == '<' || c == '>' || c == '=') {
                String t = cur.toString().trim();
                if (!t.isEmpty()) toks.add(t);
                cur = new StringBuilder();
                if ((c == '<' || c == '>') && i + 1 < n && s.charAt(i + 1) == '=') {
                    toks.add(s.substring(i, i + 2));
                    i += 2;
                } else {
                    toks.add(String.valueOf(c));
                    i++;
                }
            } else {
                cur.append(c);
                i++;
            }
        }
        String last = cur.toString().trim();
        if (!last.isEmpty()) toks.add(last);
        return toks;
    }

    private static Float parseMediaPx(String raw) {
        String s = CssParse.lower(raw.trim());
        float factor = 1f;
        if (s.endsWith("rem")) {
            factor = 16f;
            s = s.substring(0, s.length() - 3).trim();
        } else if (s.endsWith("em")) {
            factor = 16f;
            s = s.substring(0, s.length() - 2).trim();
        } else if (s.endsWith("px")) {
            s = s.substring(0, s.length() - 2).trim();
        }
        try {
            return Float.valueOf(Float.parseFloat(s) * factor);
        } catch (NumberFormatException e) {
            return null;
        }
    }

    /* ------------------------------------------------------------------ Selectors & Specificity */

    private static final class AttrSpec {
        final String name; // without "data-"
        final int op;
        final String val;

        AttrSpec(String name, int op, String val) {
            this.name = name;
            this.op = op;
            this.val = val;
        }
    }

    private static final class ChainCompound {
        final int combinator;
        final int tag;
        final int pseudo;
        final List<String> classes;
        final List<AttrSpec> attrs;

        ChainCompound(int combinator, int tag, int pseudo, List<String> classes, List<AttrSpec> attrs) {
            this.combinator = combinator;
            this.tag = tag;
            this.pseudo = pseudo;
            this.classes = classes;
            this.attrs = attrs;
        }
    }

    private static final class ParsedSelectorChain {
        final List<ChainCompound> compounds;
        final long specificity;

        ParsedSelectorChain(List<ChainCompound> compounds, long specificity) {
            this.compounds = compounds;
            this.specificity = specificity;
        }
    }

    private static ParsedSelectorChain parseSelectorChain(String sel) {
        List<String> rawParts = new ArrayList<String>();
        List<Integer> combinatorsAfter = new ArrayList<Integer>();
        int n = sel.length();
        int i = 0;
        while (i < n && Character.isWhitespace(sel.charAt(i))) i++;
        int start = i;
        int paren = 0, bracket = 0;
        while (i < n) {
            char c = sel.charAt(i);
            if (c == '"' || c == '\'') {
                i = skipQuoted(sel, i);
                continue;
            }
            if (c == '(') { paren++; i++; continue; }
            if (c == ')' && paren > 0) { paren--; i++; continue; }
            if (c == '[') { bracket++; i++; continue; }
            if (c == ']' && bracket > 0) { bracket--; i++; continue; }
            if (paren == 0 && bracket == 0 && (Character.isWhitespace(c) || c == '>' || c == '+' || c == '~')) {
                String comp = sel.substring(start, i).trim();
                if (comp.isEmpty()) return null;
                int comb = LpCssStylesheet.COMB_DESCENDANT;
                while (i < n && (Character.isWhitespace(sel.charAt(i)) || sel.charAt(i) == '>' || sel.charAt(i) == '+' || sel.charAt(i) == '~')) {
                    char cc = sel.charAt(i);
                    if (cc == '>') comb = LpCssStylesheet.COMB_CHILD;
                    else if (cc == '+' || cc == '~') return null; // unsupported sibling combinators
                    i++;
                }
                if (i < n) {
                    rawParts.add(comp);
                    combinatorsAfter.add(Integer.valueOf(comb));
                    start = i;
                    continue;
                } else {
                    break;
                }
            }
            i++;
        }
        String tail = sel.substring(start).trim();
        if (!tail.isEmpty()) {
            rawParts.add(tail);
        }
        if (rawParts.isEmpty()) return null;

        int specA = 0, specB = 0, specC = 0;
        int len = rawParts.size();
        List<ChainCompound> rtl = new ArrayList<ChainCompound>(len);

        for (int step = 0; step < len; step++) {
            int idx = len - 1 - step;
            int rightComb = (idx == len - 1) ? LpCssStylesheet.COMB_TARGET : combinatorsAfter.get(idx).intValue();
            CompoundParse cp = parseCompound(rawParts.get(idx), idx == len - 1);
            if (cp == null) return null;
            specA += cp.specA;
            specB += cp.specB;
            specC += cp.specC;
            rtl.add(new ChainCompound(rightComb, cp.tagCode, cp.pseudoFlags, cp.classes, cp.attrs));
        }

        long spec = ((long) Math.min(specA, 255) << 16)
                | ((long) Math.min(specB, 255) << 8)
                | (long) Math.min(specC, 255);
        return new ParsedSelectorChain(rtl, spec);
    }

    private static final class CompoundParse {
        int tagCode = TAG_ANY;
        int pseudoFlags = 0;
        final List<String> classes = new ArrayList<String>();
        final List<AttrSpec> attrs = new ArrayList<AttrSpec>();
        int specA = 0, specB = 0, specC = 0;
    }

    private static CompoundParse parseCompound(String raw, boolean isTarget) {
        CompoundParse cp = new CompoundParse();
        int n = raw.length();
        int i = 0;
        // Optional leading tag or '*'
        if (i < n) {
            char c = raw.charAt(i);
            if (c == '*') {
                cp.tagCode = TAG_ANY;
                i++;
            } else if (c != '.' && c != '[' && c != ':' && c != '#') {
                int start = i;
                while (i < n && isIdentChar(raw.charAt(i))) i++;
                String tag = CssParse.lower(raw.substring(start, i));
                if ("html".equals(tag) || "body".equals(tag)) {
                    cp.tagCode = TAG_ROOT;
                } else {
                    int ti = findTag(tag);
                    if (ti < 0) return null;
                    cp.tagCode = ti;
                }
                cp.specC += 1;
            }
        }

        while (i < n) {
            char c = raw.charAt(i);
            if (c == '#') {
                return null; // ID selectors unsupported in native .lpcss
            } else if (c == '.') {
                i++;
                int start = i;
                while (i < n && isIdentChar(raw.charAt(i))) i++;
                if (i == start) return null;
                cp.classes.add(raw.substring(start, i));
                cp.specB += 1;
            } else if (c == '[') {
                int close = findClosingBracket(raw, i);
                if (close < 0) return null;
                String body = raw.substring(i + 1, close).trim();
                i = close + 1;
                AttrSpec as = parseAttrBody(body);
                if (as == null) return null;
                cp.attrs.add(as);
                cp.specB += 1;
            } else if (c == ':') {
                boolean isElement = (i + 1 < n && raw.charAt(i + 1) == ':');
                i += isElement ? 2 : 1;
                int start = i;
                while (i < n && isIdentChar(raw.charAt(i))) i++;
                if (i == start) return null;
                String pName = CssParse.lower(raw.substring(start, i));
                if (i < n && raw.charAt(i) == '(') {
                    return null;
                }
                if (isElement || "before".equals(pName) || "after".equals(pName)) {
                    if (!isTarget) return null;
                    if ((cp.pseudoFlags & 0x30) != 0) return null;
                    if ("before".equals(pName)) cp.pseudoFlags |= 0x10;
                    else if ("after".equals(pName)) cp.pseudoFlags |= 0x20;
                    else return null;
                    cp.specC += 1;
                } else if ("root".equals(pName)) {
                    cp.tagCode = TAG_ROOT;
                    cp.specB += 1;
                } else if ("hover".equals(pName)) {
                    cp.pseudoFlags |= 1;
                    cp.specB += 1;
                } else if ("focus".equals(pName) || "focus-visible".equals(pName)) {
                    cp.pseudoFlags |= 2;
                    cp.specB += 1;
                } else if ("active".equals(pName)) {
                    cp.pseudoFlags |= 4;
                    cp.specB += 1;
                } else if ("disabled".equals(pName)) {
                    cp.pseudoFlags |= 8;
                    cp.specB += 1;
                } else {
                    return null;
                }
            } else {
                return null;
            }
        }
        return cp;
    }

    private static int findClosingBracket(String s, int openIdx) {
        int n = s.length();
        int i = openIdx + 1;
        while (i < n) {
            char c = s.charAt(i);
            if (c == '"' || c == '\'') {
                i = skipQuoted(s, i);
                continue;
            }
            if (c == ']') return i;
            i++;
        }
        return -1;
    }

    private static AttrSpec parseAttrBody(String body) {
        int n = body.length();
        int i = 0;
        while (i < n && isIdentChar(body.charAt(i))) i++;
        if (i == 0) return null;
        String rawName = body.substring(0, i);
        if (!rawName.startsWith("data-") || rawName.length() <= 5) return null;
        String shortName = rawName.substring(5);
        while (i < n && Character.isWhitespace(body.charAt(i))) i++;
        if (i >= n) {
            return new AttrSpec(shortName, LpCssStylesheet.ATTR_EXISTS, null);
        }
        if (body.charAt(i) != '=') return null;
        i++;
        while (i < n && Character.isWhitespace(body.charAt(i))) i++;
        if (i >= n) return new AttrSpec(shortName, LpCssStylesheet.ATTR_EQUALS, "");
        char q = body.charAt(i);
        String val;
        if (q == '"' || q == '\'') {
            int endQ = skipQuoted(body, i);
            int contentEnd = (endQ > i + 1 && body.charAt(endQ - 1) == q) ? endQ - 1 : endQ;
            val = body.substring(i + 1, contentEnd);
            i = endQ;
        } else {
            int vStart = i;
            while (i < n && !Character.isWhitespace(body.charAt(i))) i++;
            val = body.substring(vStart, i);
        }
        while (i < n && Character.isWhitespace(body.charAt(i))) i++;
        if (i != n) return null; // case-insensitive flags unsupported natively
        return new AttrSpec(shortName, LpCssStylesheet.ATTR_EQUALS, val);
    }

    private static int findTag(String lower) {
        for (int i = 0; i < TAGS.length; i++) {
            if (TAGS[i].equals(lower)) return i;
        }
        return -1;
    }

    private static boolean isIdentChar(char c) {
        return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
                || (c >= '0' && c <= '9') || c == '-' || c == '_' || c > 127;
    }

    /* ------------------------------------------------------------------ Binary Little-Endian Helpers */

    private static final class StringInterner {
        final Map<String, Long> map = new HashMap<String, Long>();
        final List<String> items = new ArrayList<String>();

        long intern(String s) {
            Long idx = map.get(s);
            if (idx != null) return idx.longValue();
            long n = items.size();
            items.add(s);
            map.put(s, Long.valueOf(n));
            return n;
        }
    }

    private static void writeU16LE(ByteArrayOutputStream out, int v) {
        out.write(v & 0xFF);
        out.write((v >>> 8) & 0xFF);
    }

    private static void writeU32LE(ByteArrayOutputStream out, long v) {
        out.write((int) (v & 0xFFL));
        out.write((int) ((v >>> 8) & 0xFFL));
        out.write((int) ((v >>> 16) & 0xFFL));
        out.write((int) ((v >>> 24) & 0xFFL));
    }

    private static void writeF32LE(ByteArrayOutputStream out, float f) {
        writeU32LE(out, Float.floatToRawIntBits(f) & 0xFFFFFFFFL);
    }
}
