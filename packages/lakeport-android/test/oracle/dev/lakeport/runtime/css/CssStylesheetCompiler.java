package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Pure Java CSS stylesheet text compiler producing runtime {@link LpCssStylesheet} instances with full support for:
 * <ul>
 *   <li>CSS Cascade 5 {@code @layer} statements, nested blocks, and anonymous layers</li>
 *   <li>CSS Properties &amp; Values API Level 1 {@code @property --name} ({@code syntax}, {@code inherits}, {@code initial-value})</li>
 *   <li>CSS Media Queries Level 4 boolean logic ({@code not}, {@code and}, {@code or}), {@code orientation}, {@code aspect-ratio},
 *       {@code width}/{@code height}, {@code prefers-color-scheme}, and single/double range comparisons ({@code <, <=, >, >=, =})</li>
 *   <li>Selectors Level 4 ({@code :is()}, {@code :where()}, {@code :not()}, {@code :has()}, {@code >}, {@code +}, {@code ~})</li>
 *   <li>CSS Animations {@code @keyframes}</li>
 * </ul>
 */
final class CssStylesheetCompiler {
    private CssStylesheetCompiler() {}

    static LpCssStylesheet compile(String cssSource) {
        if (cssSource == null || cssSource.trim().isEmpty()) {
            return LpCssStylesheet.empty();
        }
        String clean = stripComments(cssSource);
        List<CssNode> ast = parseNodes(clean);
        WalkEnv env = new WalkEnv();
        walkNodes(ast, new ArrayList<String>(), null, CssSupports.Program.EMPTY, env);

        List<List<String>> orderedLayers = new ArrayList<List<String>>();
        postOrderLayers(env.layerRoots, new ArrayList<String>(), orderedLayers);
        Map<String, Integer> layerIndex = new HashMap<String, Integer>();
        for (int i = 0; i < orderedLayers.size(); i++) {
            layerIndex.put(joinLayerKey(orderedLayers.get(i)), Integer.valueOf(i));
        }

        List<LpCssStylesheet.Rule> rules = new ArrayList<LpCssStylesheet.Rule>();
        long sourceOrder = 0L;
        for (PendingRule pr : env.pending) {
            int layerOrder = LpCssStylesheet.UNLAYERED;
            if (pr.layer != null && !pr.layer.isEmpty()) {
                Integer idx = layerIndex.get(joinLayerKey(pr.layer));
                if (idx != null) layerOrder = idx.intValue();
            }
            LpCssStylesheet.Declaration[] decls = buildDecls(pr.decls);
            if (decls.length == 0) continue;
            for (String rawSel : splitTop(pr.selector, ',')) {
                String sel = rawSel.trim();
                if (sel.isEmpty()) continue;
                ParsedChain chain = parseComplexSelector(sel, true);
                if (chain == null || chain.rtl.length == 0) { System.err.println("Lakeport CSS: invalid or unimplemented selector: "+sel); continue; }
                int ruleIdx = rules.size();
                rules.add(new LpCssStylesheet.Rule(
                        ruleIdx, layerOrder, sourceOrder++, packSpecificity(chain.spec),
                        0, 0f, 0f, pr.media, chain.rtl, decls, 0, pr.supports));
            }
        }

        List<LpCssStylesheet.Keyframes> kfList = new ArrayList<LpCssStylesheet.Keyframes>(env.keyframes.size());
        for (KeyframesSpec kf : env.keyframes) {
            LpCssStylesheet.KeyframeStop[] stops = new LpCssStylesheet.KeyframeStop[kf.offsets.size()];
            for (int i = 0; i < stops.length; i++) {
                stops[i] = new LpCssStylesheet.KeyframeStop(kf.offsets.get(i).floatValue(), buildDecls(kf.decls.get(i)));
            }
            kfList.add(new LpCssStylesheet.Keyframes(kf.name, stops));
        }

        return new LpCssStylesheet(LpCssStylesheet.VERSION, 0, kfList.size(),
                Collections.<String>emptyList(), rules, kfList, env.properties, cssSource.length());
    }

    private static LpCssStylesheet.Declaration[] buildDecls(List<DeclSpec> specs) {
        LpCssStylesheet.Declaration[] out = new LpCssStylesheet.Declaration[specs.size()];
        for (int i = 0; i < specs.size(); i++) {
            DeclSpec d = specs.get(i);
            out[i] = new LpCssStylesheet.Declaration(d.prop, d.val, d.important, i);
        }
        return out;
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
        final String rawBlock;
        final List<CssNode> kids; // null for semicolon @layer;
        final List<DeclSpec> decls;

        private CssNode(boolean isAt, String nameOrSelector, String prelude, String rawBlock, List<CssNode> kids, List<DeclSpec> decls) {
            this.isAt = isAt;
            this.nameOrSelector = nameOrSelector;
            this.prelude = prelude;
            this.rawBlock = rawBlock;
            this.kids = kids;
            this.decls = decls;
        }

        static CssNode style(String selector, List<DeclSpec> decls) {
            return new CssNode(false, selector, null, null, null, decls);
        }

        static CssNode atRule(String name, String prelude, String rawBlock, List<CssNode> kids) {
            return new CssNode(true, name, prelude, rawBlock, kids, null);
        }
    }

    static String stripComments(String s) {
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
                    out.add(CssNode.atRule(np[0], np[1], null, null));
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
                if ("layer".equals(atName) || "media".equals(atName) || "supports".equals(atName) || isKeyframesAt(atName)) {
                    out.add(CssNode.atRule(atName, np[1], inner, parseNodes(inner)));
                } else {
                    out.add(CssNode.atRule(atName, np[1], inner, new ArrayList<CssNode>()));
                }
            } else if (!head.isEmpty()) {
                out.add(CssNode.style(head, parseDeclarations(inner)));
            }
        }
        return out;
    }

    private static boolean isKeyframesAt(String atName) {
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

    static int skipQuoted(String s, int quoteIdx) {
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

    /* ------------------------------------------------------------------ @layer, @property, @keyframes & @media Walk */

    private static final class LayerNode {
        final String name;
        final List<LayerNode> kids = new ArrayList<LayerNode>();

        LayerNode(String name) { this.name = name; }
    }

    private static final class PendingRule {
        final List<String> layer;
        final LpCssStylesheet.MediaPredicate media;
        final String selector;
        final List<DeclSpec> decls;
        final CssSupports.Program supports;

        PendingRule(List<String> layer, LpCssStylesheet.MediaPredicate media, String selector, List<DeclSpec> decls, CssSupports.Program supports) {
            this.layer = layer;
            this.supports = supports;
            this.media = media;
            this.selector = selector;
            this.decls = decls;
        }
    }

    private static final class KeyframesSpec {
        final String name;
        final List<Float> offsets = new ArrayList<Float>();
        final List<List<DeclSpec>> decls = new ArrayList<List<DeclSpec>>();

        KeyframesSpec(String name) { this.name = name; }
    }

    private static final class WalkEnv {
        final List<LayerNode> layerRoots = new ArrayList<LayerNode>();
        int anonCount = 0;
        final List<PendingRule> pending = new ArrayList<PendingRule>();
        final List<KeyframesSpec> keyframes = new ArrayList<KeyframesSpec>();
        final Map<String, LpCssStylesheet.PropertyRegistration> properties =
                new LinkedHashMap<String, LpCssStylesheet.PropertyRegistration>();
    }

    private static float keyframeOffset(String sel) {
        String t = CssParse.lower(sel.trim());
        if (t.equals("from")) return 0f;
        if (t.equals("to")) return 1f;
        if (!t.endsWith("%")) return Float.NaN;
        double v = CssParse.number(t.substring(0, t.length() - 1));
        if (Double.isNaN(v) || v < 0 || v > 100) return Float.NaN;
        return (float) (v / 100.0);
    }

    private static void collectKeyframes(CssNode at, WalkEnv env) {
        String name = unquoteIfQuoted(at.prelude.trim());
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
                for (DeclSpec d : k.decls) if (!d.important) ds.add(d);
                stops.add(new Object[] {Float.valueOf(off), Integer.valueOf(seq++), ds});
            }
        }
        if (stops.isEmpty()) return;
        Collections.sort(stops, (a, b) -> {
            int c = Float.compare((Float) a[0], (Float) b[0]);
            return c != 0 ? c : Integer.compare((Integer) a[1], (Integer) b[1]);
        });
        for (Object[] s : stops) {
            spec.offsets.add((Float) s[0]);
            @SuppressWarnings("unchecked")
            List<DeclSpec> ds = (List<DeclSpec>) s[2];
            spec.decls.add(ds);
        }
        env.keyframes.add(spec);
    }

    private static void collectProperty(CssNode at, WalkEnv env) {
        String propName = at.prelude == null ? "" : at.prelude.trim();
        if (!propName.startsWith("--") || propName.length() < 3 || at.rawBlock == null) return;
        for (int i = 0; i < propName.length(); i++) {
            if (Character.isWhitespace(propName.charAt(i))) return;
        }
        List<DeclSpec> decls = parseDeclarations(at.rawBlock);
        String syntax = null;
        Boolean inherits = null;
        String initialValue = null;
        for (DeclSpec d : decls) {
            if (d.important) continue; // CSS P&V 1 §4: !important is invalid in @property descriptors
            if ("syntax".equals(d.prop)) {
                String unq = unquoteStrictlyQuoted(d.val);
                if (unq != null) syntax = unq.trim();
            } else if ("inherits".equals(d.prop)) {
                String lv = CssParse.lower(d.val.trim());
                if ("true".equals(lv)) inherits = Boolean.TRUE;
                else if ("false".equals(lv)) inherits = Boolean.FALSE;
            } else if ("initial-value".equals(d.prop)) {
                initialValue = d.val.trim();
            }
        }
        if (syntax == null || syntax.isEmpty() || inherits == null) return;
        if (!isValidSyntaxDefinition(syntax)) return;
        if ("*".equals(syntax)) {
            if (initialValue != null && ValueParser.hasVar(initialValue)) return;
        } else {
            if (initialValue == null || initialValue.isEmpty() || ValueParser.hasVar(initialValue)) return;
            if (!matchesPropertySyntax(syntax, initialValue, true)) return;
        }
        env.properties.put(propName, new LpCssStylesheet.PropertyRegistration(
                propName, syntax, inherits.booleanValue(), initialValue));
    }

    private static String unquoteIfQuoted(String s) {
        if (s.length() >= 2 && (s.charAt(0) == '"' || s.charAt(0) == '\'') && s.charAt(s.length() - 1) == s.charAt(0)) {
            return s.substring(1, s.length() - 1);
        }
        return s;
    }

    private static String unquoteStrictlyQuoted(String raw) {
        String s = raw.trim();
        if (s.length() < 2) return null;
        char q = s.charAt(0);
        if ((q != '"' && q != '\'') || skipQuoted(s, 0) != s.length() || s.charAt(s.length() - 1) != q) return null;
        return s.substring(1, s.length() - 1);
    }

    private static boolean isValidSyntaxDefinition(String syntax) {
        if ("*".equals(syntax)) return true;
        List<String> alts = splitTop(syntax, '|');
        if (alts.isEmpty()) return false;
        for (String rawAlt : alts) {
            String alt = rawAlt.trim();
            if (alt.endsWith("+") || alt.endsWith("#")) alt = alt.substring(0, alt.length() - 1).trim();
            if (alt.isEmpty()) return false;
            if (alt.startsWith("<") && alt.endsWith(">")) {
                String dt = CssParse.lower(alt);
                if (!dt.equals("<length>") && !dt.equals("<number>") && !dt.equals("<percentage>")
                        && !dt.equals("<length-percentage>") && !dt.equals("<color>") && !dt.equals("<integer>")
                        && !dt.equals("<angle>") && !dt.equals("<time>") && !dt.equals("<resolution>")
                        && !dt.equals("<transform-function>") && !dt.equals("<transform-list>")
                        && !dt.equals("<custom-ident>") && !dt.equals("<image>") && !dt.equals("<url>")) {
                    return false;
                }
            } else if (!GridAreas.isCustomIdent(alt)) {
                return false;
            }
        }
        return true;
    }

    static boolean matchesPropertySyntax(String syntax, String rawValue, boolean isInitial) {
        if (rawValue == null) return false;
        String val = rawValue.trim();
        if ("*".equals(syntax)) return !val.isEmpty();
        if (val.isEmpty() || CssProperties.isGlobalKeyword(val)) return false;
        for (String rawAlt : splitTop(syntax, '|')) {
            String alt = rawAlt.trim();
            char mult = 0;
            if (alt.endsWith("+") || alt.endsWith("#")) {
                mult = alt.charAt(alt.length() - 1);
                alt = alt.substring(0, alt.length() - 1).trim();
            }
            if (mult == '+') {
                List<String> parts = CssParse.splitSpaces(val);
                if (!parts.isEmpty() && allMatchSingleSyntax(alt, parts, isInitial)) return true;
            } else if (mult == '#') {
                List<String> parts = CssParse.splitTopLevel(val, ',');
                if (!parts.isEmpty() && allMatchSingleSyntax(alt, parts, isInitial)) return true;
            } else if (matchesSingleSyntax(alt, val, isInitial)) {
                return true;
            }
        }
        return false;
    }

    private static boolean allMatchSingleSyntax(String comp, List<String> parts, boolean isInitial) {
        for (String p : parts) {
            if (!matchesSingleSyntax(comp, p.trim(), isInitial)) return false;
        }
        return true;
    }

    private static boolean matchesSingleSyntax(String comp, String val, boolean isInitial) {
        if (val.isEmpty()) return false;
        if (!comp.startsWith("<")) return comp.equals(val);
        String dt = CssParse.lower(comp);
        switch (dt) {
            case "<length>": {
                if (isInitial && hasFontRelativeUnit(val)) return false;
                return OracleCssParse.length(val, OracleCssParse.UnitContext.NEUTRAL, false, true) != null;
            }
            case "<length-percentage>": {
                if (isInitial && hasFontRelativeUnit(val)) return false;
                return OracleCssParse.length(val, OracleCssParse.UnitContext.NEUTRAL, true, true) != null;
            }
            case "<percentage>": {
                String l = val.trim();
                if (l.endsWith("%")) return !Double.isNaN(CssParse.number(l.substring(0, l.length() - 1)));
                CssMathEvaluator.Expr e = CssMathEvaluator.parse(l);
                return e != null && !e.isNumber() && e.dependsOnPercent();
            }
            case "<number>": {
                if (!Double.isNaN(CssParse.number(val))) return true;
                CssMathEvaluator.Expr e = CssMathEvaluator.parse(val);
                return e != null && e.isNumber();
            }
            case "<integer>": {
                double n = CssParse.number(val);
                if (!Double.isNaN(n)) return !val.contains(".") && !val.contains("e") && !val.contains("E");
                CssMathEvaluator.Expr e = CssMathEvaluator.parse(val);
                if (e != null && e.isNumber()) {
                    double ev = e.eval(0, 16, 16, 1000, 1000);
                    return !Double.isNaN(ev) && ev == Math.rint(ev);
                }
                return false;
            }
            case "<color>": {
                long c = CssColor.parse(val);
                return c != CssColor.INVALID && (!isInitial || c != CssColor.CURRENT);
            }
            case "<angle>":
                return !Float.isNaN(CssParse.angleDeg(val));
            case "<time>":
                return !Float.isNaN(CssAnimation.parseTimeMs(val, true));
            case "<custom-ident>":
                return GridAreas.isCustomIdent(val);
            case "<transform-function>":
            case "<transform-list>":
                return !"none".equalsIgnoreCase(val) && CssTransform.parse(val, OracleCssParse.UnitContext.NEUTRAL) != null;
            default:
                return true;
        }
    }

    private static boolean hasFontRelativeUnit(String raw) {
        String s = CssParse.lower(raw);
        int n = s.length();
        for (int i = 0; i < n; i++) {
            char c = s.charAt(i);
            if (Character.isDigit(c) || c == '.') {
                while (i < n && (Character.isDigit(s.charAt(i)) || s.charAt(i) == '.')) i++;
                int uStart = i;
                while (i < n && Character.isLetter(s.charAt(i))) i++;
                String u = s.substring(uStart, i);
                if (u.equals("em") || u.equals("rem") || u.equals("ex") || u.equals("ch") || u.equals("lh") || u.equals("rlh")) {
                    return true;
                }
                i--;
            }
        }
        return false;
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

    private static LpCssStylesheet.MediaPredicate andMedia(
            final LpCssStylesheet.MediaPredicate a, final LpCssStylesheet.MediaPredicate b) {
        if (a == null) return b;
        if (b == null) return a;
        return v -> a.matches(v) && b.matches(v);
    }

    private static void walkNodes(List<CssNode> nodes, List<String> curLayer,
            LpCssStylesheet.MediaPredicate curMedia, CssSupports.Program curSupports, WalkEnv env) {
        for (CssNode n : nodes) {
            if (!n.isAt) {
                env.pending.add(new PendingRule(curLayer, curMedia, n.nameOrSelector, n.decls, curSupports));
                continue;
            }
            if (!curSupports.instructions.isEmpty() && ("layer".equals(n.nameOrSelector) || "property".equals(n.nameOrSelector) || isKeyframesAt(n.nameOrSelector) || "font-face".equals(n.nameOrSelector))) {
                System.err.println("Lakeport CSS: conditional @" + n.nameOrSelector + " is not implemented");
                continue;
            }
            if ("supports".equals(n.nameOrSelector) && n.kids != null) {
                CssSupports.Program guard = CssSupports.parse(n.prelude);
                if (guard == null) { System.err.println("Lakeport CSS: invalid or unsupported @supports grammar: " + n.prelude); continue; }
                try { walkNodes(n.kids, curLayer, curMedia, curSupports.and(guard), env); }
                catch (IllegalArgumentException ex) { System.err.println("Lakeport CSS: @supports program limit"); }
            } else if ("layer".equals(n.nameOrSelector)) {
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
                    walkNodes(n.kids, nextLayer, curMedia, curSupports, env);
                }
            } else if ("property".equals(n.nameOrSelector)) {
                collectProperty(n, env);
            } else if (isKeyframesAt(n.nameOrSelector)) {
                collectKeyframes(n, env);
            } else if ("media".equals(n.nameOrSelector) && n.kids != null) {
                LpCssStylesheet.MediaPredicate qList = parseMediaQueryList(n.prelude);
                walkNodes(n.kids, curLayer, andMedia(curMedia, qList), curSupports, env);
            }
        }
    }

    /* ------------------------------------------------------------------ Media Queries Level 4 */

    private static final LpCssStylesheet.MediaPredicate MEDIA_TRUE = v -> true;
    private static final LpCssStylesheet.MediaPredicate MEDIA_FALSE = v -> false;

    static LpCssStylesheet.MediaPredicate parseMediaQueryList(String prelude) {
        if (prelude == null || prelude.trim().isEmpty()) return MEDIA_TRUE;
        List<LpCssStylesheet.MediaPredicate> queries = new ArrayList<LpCssStylesheet.MediaPredicate>();
        for (String raw : splitTop(prelude, ',')) {
            LpCssStylesheet.MediaPredicate q = parseSingleMediaQuery(raw.trim());
            queries.add(q == null ? MEDIA_FALSE : q);
        }
        if (queries.size() == 1) return queries.get(0);
        return v -> {
            for (LpCssStylesheet.MediaPredicate q : queries) {
                if (q.matches(v)) return true;
            }
            return false;
        };
    }

    private static LpCssStylesheet.MediaPredicate parseSingleMediaQuery(String s) {
        if (s.isEmpty()) return MEDIA_TRUE;
        MediaScanner sc = new MediaScanner(s);
        sc.skipWs();
        // Optional leading [not | only] <media-type> [and <media-condition-without-or>]
        int saved = sc.pos;
        String firstWord = sc.peekWord();
        boolean negateWhole = false;
        LpCssStylesheet.MediaPredicate typePred = null;
        if (firstWord != null) {
            String lw = CssParse.lower(firstWord);
            if ("not".equals(lw) || "only".equals(lw)) {
                sc.readWord();
                sc.skipWs();
                if (sc.pos < sc.s.length() && sc.s.charAt(sc.pos) == '(') {
                    if ("only".equals(lw)) return MEDIA_FALSE;
                    // "not (...)" is a <media-not> condition; rewind and parse as condition!
                    sc.pos = saved;
                } else {
                    String mediaType = sc.readWord();
                    if (mediaType == null) return MEDIA_FALSE;
                    negateWhole = "not".equals(lw);
                    typePred = evalMediaType(CssParse.lower(mediaType));
                    if (typePred == null) return MEDIA_FALSE;
                }
            } else {
                sc.readWord();
                typePred = evalMediaType(lw);
                if (typePred == null) return MEDIA_FALSE;
            }
        }
        LpCssStylesheet.MediaPredicate cond = null;
        sc.skipWs();
        if (typePred != null) {
            if (sc.pos < sc.s.length()) {
                String conj = sc.readWord();
                if (conj == null || !"and".equals(CssParse.lower(conj))) return MEDIA_FALSE;
                cond = parseMediaCondition(sc, false);
                if (cond == null) return MEDIA_FALSE;
            }
        } else {
            cond = parseMediaCondition(sc, true);
            if (cond == null) return MEDIA_FALSE;
        }
        sc.skipWs();
        if (sc.pos != sc.s.length()) return MEDIA_FALSE;
        final LpCssStylesheet.MediaPredicate tp = typePred;
        final LpCssStylesheet.MediaPredicate cp = cond;
        LpCssStylesheet.MediaPredicate combined;
        if (tp != null && cp != null) combined = v -> tp.matches(v) && cp.matches(v);
        else if (tp != null) combined = tp;
        else combined = cp;
        if (negateWhole) {
            final LpCssStylesheet.MediaPredicate inner = combined;
            return v -> !inner.matches(v);
        }
        return combined;
    }

    private static LpCssStylesheet.MediaPredicate evalMediaType(String lowerType) {
        if ("all".equals(lowerType)) return MEDIA_TRUE;
        if ("screen".equals(lowerType)) return v -> !v.print;
        if ("print".equals(lowerType)) return v -> v.print;
        if ("speech".equals(lowerType)) return MEDIA_FALSE;
        return null;
    }

    private static LpCssStylesheet.MediaPredicate parseMediaCondition(MediaScanner sc, boolean allowOr) {
        sc.skipWs();
        String w = sc.peekWord();
        if (w != null && "not".equals(CssParse.lower(w))) {
            sc.readWord();
            LpCssStylesheet.MediaPredicate inner = parseMediaInParens(sc);
            if (inner == null) return null;
            return v -> !inner.matches(v);
        }
        LpCssStylesheet.MediaPredicate first = parseMediaInParens(sc);
        if (first == null) return null;
        List<LpCssStylesheet.MediaPredicate> list = new ArrayList<LpCssStylesheet.MediaPredicate>();
        list.add(first);
        String opMode = null; // "and" or "or" (CSS MQ 4 forbids mixing without parens)
        while (true) {
            sc.skipWs();
            int mark = sc.pos;
            String op = sc.readWord();
            if (op == null) break;
            String lop = CssParse.lower(op);
            if (!"and".equals(lop) && !(allowOr && "or".equals(lop))) {
                sc.pos = mark;
                break;
            }
            if (opMode == null) opMode = lop;
            else if (!opMode.equals(lop)) return null;
            LpCssStylesheet.MediaPredicate next = parseMediaInParens(sc);
            if (next == null) return null;
            list.add(next);
        }
        if (list.size() == 1) return first;
        final boolean isAnd = "and".equals(opMode);
        return v -> {
            for (LpCssStylesheet.MediaPredicate p : list) {
                boolean m = p.matches(v);
                if (isAnd && !m) return false;
                if (!isAnd && m) return true;
            }
            return isAnd;
        };
    }

    private static LpCssStylesheet.MediaPredicate parseMediaInParens(MediaScanner sc) {
        sc.skipWs();
        if (sc.pos >= sc.s.length() || sc.s.charAt(sc.pos) != '(') return null;
        int start = sc.pos + 1;
        int depth = 1;
        int i = start;
        while (i < sc.s.length() && depth > 0) {
            char c = sc.s.charAt(i);
            if (c == '"' || c == '\'') {
                i = skipQuoted(sc.s, i);
                continue;
            }
            if (c == '(') depth++;
            else if (c == ')') depth--;
            i++;
        }
        if (depth != 0) return null;
        String inner = sc.s.substring(start, i - 1).trim();
        sc.pos = i;
        if (inner.isEmpty()) return MEDIA_FALSE;
        // Nested media-condition: starts with '(' or 'not '
        String low = CssParse.lower(inner);
        if (inner.charAt(0) == '(' || low.startsWith("not ") || low.startsWith("not(")) {
            MediaScanner sub = new MediaScanner(inner);
            LpCssStylesheet.MediaPredicate nested = parseMediaCondition(sub, true);
            sub.skipWs();
            if (nested != null && sub.pos == sub.s.length()) return nested;
        }
        LpCssStylesheet.MediaPredicate feat = parseMediaFeature(inner);
        // Per MQ 4 <general-enclosed>: unknown features inside (...) evaluate to false rather than invalidating 'or'
        return feat != null ? feat : MEDIA_FALSE;
    }

    private static LpCssStylesheet.MediaPredicate parseMediaFeature(String inner) {
        String low = CssParse.lower(inner.trim());
        int colon = findTopLevelChar(low, ':');
        if (colon > 0) {
            String feat = low.substring(0, colon).trim();
            String val = low.substring(colon + 1).trim();
            switch (feat) {
                case "min-width": {
                    Double px = parseMediaLengthPx(val);
                    return px == null ? null : v -> v.widthDp >= px.doubleValue() - 1e-5;
                }
                case "max-width": {
                    Double px = parseMediaLengthPx(val);
                    return px == null ? null : v -> v.widthDp <= px.doubleValue() + 1e-5;
                }
                case "width": {
                    Double px = parseMediaLengthPx(val);
                    return px == null ? null : v -> Math.abs(v.widthDp - px.doubleValue()) <= 1e-4;
                }
                case "min-height": {
                    Double px = parseMediaLengthPx(val);
                    return px == null ? null : v -> v.heightDp >= px.doubleValue() - 1e-5;
                }
                case "max-height": {
                    Double px = parseMediaLengthPx(val);
                    return px == null ? null : v -> v.heightDp <= px.doubleValue() + 1e-5;
                }
                case "height": {
                    Double px = parseMediaLengthPx(val);
                    return px == null ? null : v -> Math.abs(v.heightDp - px.doubleValue()) <= 1e-4;
                }
                case "orientation":
                    if ("portrait".equals(val)) return v -> v.heightDp >= v.widthDp;
                    if ("landscape".equals(val)) return v -> v.widthDp > v.heightDp;
                    return null;
                case "prefers-reduced-motion":
                    if ("reduce".equals(val)) return v -> v.reducedMotion;
                    if ("no-preference".equals(val)) return v -> !v.reducedMotion;
                    return null;
                case "pointer":
                    if ("none".equals(val)) return v -> v.pointer == 0;
                    if ("coarse".equals(val)) return v -> v.pointer == 1;
                    if ("fine".equals(val)) return v -> v.pointer == 2;
                    return null;
                case "any-pointer":
                    if ("none".equals(val)) return v -> v.anyPointer == 0;
                    if ("coarse".equals(val)) return v -> (v.anyPointer & 1) != 0;
                    if ("fine".equals(val)) return v -> (v.anyPointer & 2) != 0;
                    return null;
                case "any-hover":
                    if ("hover".equals(val)) return v -> v.anyHover;
                    if ("none".equals(val)) return v -> !v.anyHover;
                    return null;
                case "hover":
                    if ("hover".equals(val)) return v -> v.hoverCapable;
                    if ("none".equals(val)) return v -> !v.hoverCapable;
                    return null;
                case "prefers-color-scheme":
                    if ("dark".equals(val)) return v -> v.dark;
                    if ("light".equals(val)) return v -> !v.dark;
                    return null;
                case "min-aspect-ratio": {
                    Double ratio = parseMediaRatio(val);
                    return ratio == null ? null : v -> v.heightDp > 0 && ((double) v.widthDp / (double) v.heightDp) >= ratio.doubleValue() - 1e-9;
                }
                case "max-aspect-ratio": {
                    Double ratio = parseMediaRatio(val);
                    return ratio == null ? null : v -> v.heightDp > 0 && ((double) v.widthDp / (double) v.heightDp) <= ratio.doubleValue() + 1e-9;
                }
                case "aspect-ratio": {
                    Double ratio = parseMediaRatio(val);
                    return ratio == null ? null : v -> v.heightDp > 0 && Math.abs(((double) v.widthDp / (double) v.heightDp) - ratio.doubleValue()) <= 1e-6;
                }
                default:
                    return null;
            }
        }
        // Boolean context: (width), (height), (aspect-ratio), (prefers-color-scheme), (color)
        if ("width".equals(low)) return v -> v.widthDp > 0;
        if ("height".equals(low)) return v -> v.heightDp > 0;
        if ("aspect-ratio".equals(low)) return v -> v.widthDp > 0 && v.heightDp > 0;
        if ("color".equals(low) || "prefers-color-scheme".equals(low)) return MEDIA_TRUE;

        // Media Queries Level 4 range syntax: single (feat op val / val op feat) and double (v1 op1 feat op2 v2)
        List<String> toks = tokenizeRange(low);
        if (toks.size() == 3) {
            String a = toks.get(0), op = toks.get(1), b = toks.get(2);
            if (isRangeFeature(a)) return buildSingleRange(a, op, b, false);
            if (isRangeFeature(b)) return buildSingleRange(b, flipOp(op), a, false);
        } else if (toks.size() == 5 && isRangeFeature(toks.get(2))) {
            String v1 = toks.get(0), op1 = toks.get(1), feat = toks.get(2), op2 = toks.get(3), v2 = toks.get(4);
            if (!compatibleDoubleRangeOps(op1, op2)) return null;
            LpCssStylesheet.MediaPredicate left = buildSingleRange(feat, flipOp(op1), v1, true);
            LpCssStylesheet.MediaPredicate right = buildSingleRange(feat, op2, v2, true);
            if (left == null || right == null) return null;
            return v -> left.matches(v) && right.matches(v);
        }
        return null;
    }

    private static boolean isRangeFeature(String s) {
        return "width".equals(s) || "height".equals(s) || "aspect-ratio".equals(s);
    }

    private static boolean compatibleDoubleRangeOps(String op1, String op2) {
        boolean lt1 = "<".equals(op1) || "<=".equals(op1);
        boolean lt2 = "<".equals(op2) || "<=".equals(op2);
        boolean gt1 = ">".equals(op1) || ">=".equals(op1);
        boolean gt2 = ">".equals(op2) || ">=".equals(op2);
        return (lt1 && lt2) || (gt1 && gt2);
    }

    private static String flipOp(String op) {
        switch (op) {
            case "<": return ">";
            case "<=": return ">=";
            case ">": return "<";
            case ">=": return "<=";
            case "=": return "=";
            default: return "";
        }
    }

    private static LpCssStylesheet.MediaPredicate buildSingleRange(String feat, String op, String rawVal, boolean disallowEq) {
        if (disallowEq && "=".equals(op)) return null;
        if (!"<".equals(op) && !"<=".equals(op) && !">".equals(op) && !">=".equals(op) && !"=".equals(op)) return null;
        if ("aspect-ratio".equals(feat)) {
            Double target = parseMediaRatio(rawVal);
            if (target == null) return null;
            final double t = target.doubleValue();
            return v -> {
                if (v.heightDp <= 0) return false;
                double actual = (double) v.widthDp / (double) v.heightDp;
                return compareDouble(actual, op, t, 1e-9);
            };
        }
        Double px = parseMediaLengthPx(rawVal);
        if (px == null) return null;
        final double t = px.doubleValue();
        final boolean isWidth = "width".equals(feat);
        return v -> {
            double actual = isWidth ? v.widthDp : v.heightDp;
            return compareDouble(actual, op, t, 1e-5);
        };
    }

    private static boolean compareDouble(double actual, String op, double target, double eps) {
        switch (op) {
            case "<": return actual < target - eps;
            case "<=": return actual <= target + eps;
            case ">": return actual > target + eps;
            case ">=": return actual >= target - eps;
            case "=": return Math.abs(actual - target) <= eps;
            default: return false;
        }
    }

    private static List<String> tokenizeRange(String s) {
        List<String> toks = new ArrayList<String>();
        StringBuilder cur = new StringBuilder();
        int n = s.length();
        int paren = 0;
        int i = 0;
        while (i < n) {
            char c = s.charAt(i);
            if (c == '(') { paren++; cur.append(c); i++; continue; }
            if (c == ')' && paren > 0) { paren--; cur.append(c); i++; continue; }
            if (paren == 0 && (c == '<' || c == '>' || c == '=')) {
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

    private static Double parseMediaLengthPx(String raw) {
        CssLength len = OracleCssParse.length(raw.trim(), OracleCssParse.UnitContext.NEUTRAL, false, true);
        if (len == null || !len.isAbsolute()) return null;
        float px = len.resolve(0f);
        return Float.isNaN(px) ? null : Double.valueOf(px);
    }

    private static Double parseMediaRatio(String raw) {
        String s = raw.trim();
        int slash = findTopLevelChar(s, '/');
        if (slash < 0) {
            double n = evalMediaNumber(s);
            return Double.isNaN(n) || n <= 0 ? null : Double.valueOf(n);
        }
        double w = evalMediaNumber(s.substring(0, slash).trim());
        double h = evalMediaNumber(s.substring(slash + 1).trim());
        if (Double.isNaN(w) || Double.isNaN(h) || w <= 0 || h <= 0) return null;
        return Double.valueOf(w / h);
    }

    private static double evalMediaNumber(String raw) {
        double n = CssParse.number(raw);
        if (!Double.isNaN(n)) return n;
        CssMathEvaluator.Expr e = CssMathEvaluator.parse(raw);
        return e != null && e.isNumber() ? e.eval(0, 16, 16, 1000, 1000) : Double.NaN;
    }

    private static final class MediaScanner {
        final String s;
        int pos;

        MediaScanner(String s) { this.s = s; }

        void skipWs() {
            while (pos < s.length() && Character.isWhitespace(s.charAt(pos))) pos++;
        }

        String peekWord() {
            int save = pos;
            String w = readWord();
            pos = save;
            return w;
        }

        String readWord() {
            skipWs();
            int start = pos;
            while (pos < s.length()) {
                char c = s.charAt(pos);
                if (Character.isWhitespace(c) || c == '(' || c == ')') break;
                pos++;
            }
            return pos > start ? s.substring(start, pos) : null;
        }
    }

    /* ------------------------------------------------------------------ Selectors Level 4 & Specificity */

    private static final class ParsedChain {
        final LpCssStylesheet.Compound[] rtl;
        final int[] spec; // {a, b, c}

        ParsedChain(LpCssStylesheet.Compound[] rtl, int[] spec) {
            this.rtl = rtl;
            this.spec = spec;
        }
    }

    private static final class ParsedRelative {
        final LpCssStylesheet.RelativeSelector rel;
        final int[] spec; // {a, b, c}

        ParsedRelative(LpCssStylesheet.RelativeSelector rel, int[] spec) {
            this.rel = rel;
            this.spec = spec;
        }
    }

    private static final class CompoundBuild {
        int tagCode = TagKind.MATCH_ANY;
        int pseudoFlags = 0;
        String id;
        final List<String> classes = new ArrayList<String>();
        final List<LpCssStylesheet.AttrMatcher> attrs = new ArrayList<LpCssStylesheet.AttrMatcher>();
        final List<LpCssStylesheet.StructuralTest> tests = new ArrayList<LpCssStylesheet.StructuralTest>();
        final List<LpCssStylesheet.PseudoFunc> funcs = new ArrayList<LpCssStylesheet.PseudoFunc>();
        int specA, specB, specC;

        LpCssStylesheet.Compound toCompound(int combinatorToRight) {
            return new LpCssStylesheet.Compound(
                    combinatorToRight,
                    tagCode,
                    pseudoFlags,
                    id,
                    classes.toArray(new String[0]),
                    attrs.toArray(new LpCssStylesheet.AttrMatcher[0]),
                    funcs.isEmpty() ? LpCssStylesheet.EMPTY_PSEUDO_FUNCS : funcs.toArray(new LpCssStylesheet.PseudoFunc[0]), tests.toArray(new LpCssStylesheet.StructuralTest[0]));
        }
    }

    private static long packSpecificity(int[] s) {
        return ((long) Math.min(s[0], 255) << 16)
                | ((long) Math.min(s[1], 255) << 8)
                | (long) Math.min(s[2], 255);
    }

    private static int compareSpec(int[] x, int[] y) {
        if (x[0] != y[0]) return Integer.compare(x[0], y[0]);
        if (x[1] != y[1]) return Integer.compare(x[1], y[1]);
        return Integer.compare(x[2], y[2]);
    }

    private static ParsedChain parseComplexSelector(String sel, boolean allowPseudoElementOnTarget) {
        if(!CssSelector.boundedText(sel))return null;
        List<String> rawParts = new ArrayList<String>();
        List<Integer> combinatorsAfter = new ArrayList<Integer>();
        if (!splitComplexSteps(sel, false, null, rawParts, combinatorsAfter)) return null;
        if (rawParts.isEmpty()) return null;

        int len = rawParts.size();
        if(len>255)return null;
        LpCssStylesheet.Compound[] rtl = new LpCssStylesheet.Compound[len];
        int specA = 0, specB = 0, specC = 0;
        for (int step = 0; step < len; step++) {
            int idx = len - 1 - step;
            int rightComb = (idx == len - 1) ? LpCssStylesheet.COMB_TARGET : combinatorsAfter.get(idx).intValue();
            CompoundBuild cb = parseCompound(rawParts.get(idx), allowPseudoElementOnTarget && idx == len - 1);
            if (cb == null) return null;
            specA += cb.specA;
            specB += cb.specB;
            specC += cb.specC;
            rtl[step] = cb.toCompound(rightComb);
        }
        if(!CssSelector.validMetadata(rtl)){System.err.println("Lakeport CSS: invalid/over-budget selector predicates");return null;}
        return new ParsedChain(rtl, new int[] {specA, specB, specC});
    }

    private static ParsedRelative parseRelativeSelector(String sel) {
        int[] leadingComb = {LpCssStylesheet.COMB_DESCENDANT};
        List<String> rawParts = new ArrayList<String>();
        List<Integer> combinatorsAfter = new ArrayList<Integer>();
        if (!splitComplexSteps(sel, true, leadingComb, rawParts, combinatorsAfter)) return null;
        if (rawParts.isEmpty()) return null;

        int len = rawParts.size();
        int[] combs = new int[len];
        LpCssStylesheet.Compound[] ltr = new LpCssStylesheet.Compound[len];
        int specA = 0, specB = 0, specC = 0;
        for (int i = 0; i < len; i++) {
            int c = (i == 0) ? leadingComb[0] : combinatorsAfter.get(i - 1).intValue();
            CompoundBuild cb = parseCompound(rawParts.get(i), false);
            if (cb == null) return null;
            specA += cb.specA;
            specB += cb.specB;
            specC += cb.specC;
            combs[i] = c;
            ltr[i] = cb.toCompound(LpCssStylesheet.COMB_TARGET);
        }
        return new ParsedRelative(new LpCssStylesheet.RelativeSelector(combs, ltr), new int[] {specA, specB, specC});
    }

    private static boolean splitComplexSteps(String sel, boolean allowLeadingCombinator, int[] leadingOut,
            List<String> rawParts, List<Integer> combinatorsAfter) {
        int n = sel.length();
        int i = 0;
        while (i < n && Character.isWhitespace(sel.charAt(i))) i++;
        if (i >= n) return false;
        if (allowLeadingCombinator) {
            char lead = sel.charAt(i);
            if (lead == '>' || lead == '+' || lead == '~') {
                leadingOut[0] = charToCombinator(lead);
                i++;
                while (i < n && Character.isWhitespace(sel.charAt(i))) i++;
                if (i >= n) return false;
            }
        }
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
                if (comp.isEmpty()) return false;
                int comb = LpCssStylesheet.COMB_DESCENDANT;
                int explicitCount = 0;
                while (i < n && (Character.isWhitespace(sel.charAt(i)) || sel.charAt(i) == '>'
                        || sel.charAt(i) == '+' || sel.charAt(i) == '~')) {
                    char cc = sel.charAt(i);
                    if (cc == '>' || cc == '+' || cc == '~') {
                        explicitCount++;
                        if (explicitCount > 1) return false;
                        comb = charToCombinator(cc);
                    }
                    i++;
                }
                if (i < n) {
                    rawParts.add(comp);
                    combinatorsAfter.add(Integer.valueOf(comb));
                    start = i;
                    continue;
                } else {
                    if (explicitCount > 0) return false; // trailing combinator
                    break;
                }
            }
            i++;
        }
        if (paren != 0 || bracket != 0) return false;
        String tail = sel.substring(start).trim();
        if (!tail.isEmpty()) rawParts.add(tail);
        return !rawParts.isEmpty();
    }

    private static int charToCombinator(char c) {
        if (c == '>') return LpCssStylesheet.COMB_CHILD;
        if (c == '+') return LpCssStylesheet.COMB_NEXT_SIBLING;
        if (c == '~') return LpCssStylesheet.COMB_SUBSEQUENT_SIBLING;
        return LpCssStylesheet.COMB_DESCENDANT;
    }

    private static CompoundBuild parseCompound(String raw, boolean allowPseudoElement) {
        CompoundBuild cp = new CompoundBuild();
        int n = raw.length();
        int i = 0;
        if (i < n) {
            char c = raw.charAt(i);
            if (c == '*') {
                cp.tagCode = TagKind.MATCH_ANY;
                i++;
            } else if (c != '.' && c != '[' && c != ':' && c != '#') {
                int start = i;
                while (i < n && isIdentChar(raw.charAt(i))) i++;
                if (i == start) return null;
                String tag = CssParse.lower(raw.substring(start, i));
                if ("html".equals(tag)) {
                    cp.tagCode = TagKind.MATCH_ROOT;
                } else if ("body".equals(tag)) {
                    cp.tagCode = TagKind.BODY;
                } else {
                    int ti = TagKind.fromName(tag);
                    if (ti < 0) return null;
                    cp.tagCode = ti;
                }
                cp.specC += 1;
            }
        }

        while (i < n) {
            char c = raw.charAt(i);
            if (c == '#') {
                i++;
                int start = i;
                while (i < n && isIdentChar(raw.charAt(i))) i++;
                if (i == start) return null;
                String idVal = raw.substring(start, i);
                cp.attrs.add(new LpCssStylesheet.AttrMatcher("id",1,idVal,0,1));
                cp.specA += 1;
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
                LpCssStylesheet.AttrMatcher as = parseAttrBody(body);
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
                    if (isElement) return null;
                    int close = ValueParser.matchParen(raw, i);
                    if (close < 0) return null;
                    String argBody = raw.substring(i + 1, close);
                    i = close + 1;
                    if (!parseFunctionalPseudo(cp, pName, argBody)) return null;
                    continue;
                }
                if (isElement || "before".equals(pName) || "after".equals(pName)) {
                    if (!allowPseudoElement) return null;
                    if ((cp.pseudoFlags & 0x70) != 0) return null;
                    if ("before".equals(pName)) cp.pseudoFlags |= StyledNode.BEFORE;
                    else if ("after".equals(pName)) cp.pseudoFlags |= StyledNode.AFTER;
                    else if (isElement && "placeholder".equals(pName)) cp.pseudoFlags |= StyledNode.PLACEHOLDER;
                    else return null;
                    cp.specC += 1;
                } else if ("first-child".equals(pName) || "last-child".equals(pName) || "only-child".equals(pName) ||
                        "first-of-type".equals(pName) || "last-of-type".equals(pName) || "only-of-type".equals(pName)) {
                    int kind="first-child".equals(pName)?1:"last-child".equals(pName)?2:"only-child".equals(pName)?3:
                            "first-of-type".equals(pName)?4:"last-of-type".equals(pName)?5:6;
                    cp.tests.add(new LpCssStylesheet.StructuralTest(kind,false,0,(kind==3 || kind==6)?0:1));
                    cp.specB++;
                } else if ("root".equals(pName)) {
                    if (cp.tagCode != TagKind.MATCH_ANY && cp.tagCode != TagKind.MATCH_ROOT) {
                        return null;
                    }
                    cp.tagCode = TagKind.MATCH_ROOT;
                    cp.specB += 1;
                } else if ("hover".equals(pName)) {
                    cp.pseudoFlags |= StyledNode.HOVER;
                    cp.specB += 1;
                } else if ("focus".equals(pName) || "focus-visible".equals(pName)) {
                    cp.pseudoFlags |= StyledNode.FOCUS;
                    cp.specB += 1;
                } else if ("active".equals(pName)) {
                    cp.pseudoFlags |= StyledNode.ACTIVE;
                    cp.specB += 1;
                } else if ("disabled".equals(pName)) {
                    cp.pseudoFlags |= StyledNode.DISABLED;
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

    private static int[] parseAnB(String raw) {
        String s=CssParse.lower(raw.trim());
        if(s.equals("odd")) return new int[]{2,1};
        if(s.equals("even")) return new int[]{2,0};
        try { if(s.matches("[+-]?[0-9]+")) return new int[]{0,Integer.parseInt(s)}; }
        catch(NumberFormatException ex) { return null; }
        java.util.regex.Matcher m=java.util.regex.Pattern.compile("^([+-]?[0-9]*)n(?:\\s*([+-])\\s*([0-9]+))?$").matcher(s);
        if(!m.matches()) return null;
        try {
            String coefficient=m.group(1); int a=coefficient.isEmpty() || coefficient.equals("+")?1:coefficient.equals("-")?-1:Integer.parseInt(coefficient);
            int b=m.group(2)==null?0:Integer.parseInt(m.group(2)+m.group(3));
            return new int[]{a,b};
        } catch(NumberFormatException ex) { return null; }
    }

    private static boolean unverifiedSelectorAtom(String arg) {
        if(arg.indexOf('\\')>=0 || arg.matches("(?s).*\\|(?!=).*"))return true;
        if(java.util.regex.Pattern.compile(":(?:checked|enabled|indeterminate|focus-visible|focus-within|required|optional|read-only|read-write|valid|invalid|user-valid|user-invalid|default|placeholder-shown|empty|scope|lang|dir|any-link|link|visited|target|fullscreen|modal|open|defined)(?![a-zA-Z0-9_-])").matcher(arg).find())return true;
        java.util.regex.Matcher tags=java.util.regex.Pattern.compile("(?:^|[ \\t\\n\\r\\f>+~,(])([a-zA-Z][a-zA-Z0-9_-]*)").matcher(arg);
        while(tags.find()){String name=CssSelector.asciiLower(tags.group(1));if(TagKind.fromName(name)<0 && !name.equals("html") && !name.equals("body"))return true;}
        return arg.matches("(?s).*:nth-(?:last-)?child\\([^)]* of .*?");
    }

    private static boolean parseFunctionalPseudo(CompoundBuild cp, String pName, String argBody) {
        int structuralKind="nth-child".equals(pName)?1:"nth-last-child".equals(pName)?2:
                "nth-of-type".equals(pName)?4:"nth-last-of-type".equals(pName)?5:0;
        if(structuralKind!=0) {
            int[] ab=parseAnB(argBody); if(ab==null) return false;
            cp.tests.add(new LpCssStylesheet.StructuralTest(structuralKind,false,ab[0],ab[1])); cp.specB++; return true;
        }
        if ("is".equals(pName) || "where".equals(pName) || "matches".equals(pName)) {
            boolean isWhere = "where".equals(pName);
            List<LpCssStylesheet.Compound[]> valid = new ArrayList<LpCssStylesheet.Compound[]>();
            int[] maxSpec = {0, 0, 0};
            if (!argBody.trim().isEmpty()) {
                for (String rawArg : splitTop(argBody, ',')) {
                    String arg = rawArg.trim();
                    if (arg.isEmpty()) continue;
                    // Forgiving selector list (Selectors 4 §4.2): skip unsupported/invalid arguments.
                    ParsedChain pc = parseComplexSelector(arg, false);
                    if (pc == null) {
                        if(unverifiedSelectorAtom(arg)){System.err.println("Lakeport CSS: unverified functional selector atom: "+arg);return false;}
                        continue;
                    }
                    valid.add(pc.rtl);
                    if (compareSpec(pc.spec, maxSpec) > 0) maxSpec = pc.spec;
                }
            }
            int kind = isWhere ? LpCssStylesheet.PseudoFunc.FUNC_WHERE : LpCssStylesheet.PseudoFunc.FUNC_IS;
            cp.funcs.add(new LpCssStylesheet.PseudoFunc(
                    kind, valid.toArray(new LpCssStylesheet.Compound[0][]), null));
            if (!isWhere) {
                cp.specA += maxSpec[0];
                cp.specB += maxSpec[1];
                cp.specC += maxSpec[2];
            }
            return true;
        }
        if ("not".equals(pName)) {
            if (argBody.trim().isEmpty()) return false;
            List<LpCssStylesheet.Compound[]> branches = new ArrayList<LpCssStylesheet.Compound[]>();
            int[] maxSpec = {0, 0, 0};
            for (String rawArg : splitTop(argBody, ',')) {
                String arg = rawArg.trim();
                if (arg.isEmpty()) return false;
                ParsedChain pc = parseComplexSelector(arg, false);
                if (pc == null) return false;
                branches.add(pc.rtl);
                if (compareSpec(pc.spec, maxSpec) > 0) maxSpec = pc.spec;
            }
            if (branches.isEmpty()) return false;
            cp.funcs.add(new LpCssStylesheet.PseudoFunc(
                    LpCssStylesheet.PseudoFunc.FUNC_NOT,
                    branches.toArray(new LpCssStylesheet.Compound[0][]), null));
            cp.specA += maxSpec[0];
            cp.specB += maxSpec[1];
            cp.specC += maxSpec[2];
            return true;
        }
        if ("has".equals(pName)) {
            if (argBody.trim().isEmpty()) return false;
            // Per Selectors 4 §4.5: :has() is unforgiving (or forgiving in older drafts, unforgiving in final spec);
            // reject empty/invalid branches, keep max specificity across branches.
            List<LpCssStylesheet.RelativeSelector> rels = new ArrayList<LpCssStylesheet.RelativeSelector>();
            int[] maxSpec = {0, 0, 0};
            for (String rawArg : splitTop(argBody, ',')) {
                String arg = rawArg.trim();
                if (arg.isEmpty()) return false;
                ParsedRelative pr = parseRelativeSelector(arg);
                if (pr == null) return false;
                rels.add(pr.rel);
                if (compareSpec(pr.spec, maxSpec) > 0) maxSpec = pr.spec;
            }
            if (rels.isEmpty()) return false;
            cp.funcs.add(new LpCssStylesheet.PseudoFunc(
                    LpCssStylesheet.PseudoFunc.FUNC_HAS, null,
                    rels.toArray(new LpCssStylesheet.RelativeSelector[0])));
            cp.specA += maxSpec[0];
            cp.specB += maxSpec[1];
            cp.specC += maxSpec[2];
            return true;
        }
        return false;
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

    private static LpCssStylesheet.AttrMatcher parseAttrBody(String body) {
        int n=body.length(),i=0;while(i<n && isIdentChar(body.charAt(i)))i++;
        if(i==0)return null;
        String rawName=CssSelector.asciiLower(body.substring(0,i));
        int ns=rawName.startsWith("data-")?0:1;
        String name=ns==0?rawName.substring(5):rawName;if(name.isEmpty())return null;
        while(i<n && CssSelectorSpace(body.charAt(i)))i++;
        if(i==n)return new LpCssStylesheet.AttrMatcher(name,0,null,0,ns);
        int op=1;char c=body.charAt(i++);
        if(c!='=') {
            op=c=='~'?2:c=='|'?3:c=='^'?4:c=='$'?5:c=='*'?6:-1;
            if(op<0 || i>=n || body.charAt(i++)!='=')return null;
        }
        while(i<n && CssSelectorSpace(body.charAt(i)))i++;
        if(i==n)return null;
        String value;char q=body.charAt(i);
        if(q=='\'' || q=='"') {
            int end=skipQuoted(body,i);if(end<=i+1 || body.charAt(end-1)!=q)return null;
            value=body.substring(i+1,end-1);i=end;
            if(value.indexOf('\\')>=0)return null; // Escaped attribute value grammar remains an explicit native gate.
        } else { int start=i;while(i<n && isIdentChar(body.charAt(i)))i++;if(start==i)return null;value=body.substring(start,i); }
        int beforeSpace=i;while(i<n && CssSelectorSpace(body.charAt(i)))i++;
        int flags=0;
        if(i<n) { if(i==beforeSpace || i+1!=n)return null;char flag=body.charAt(i);flags=flag=='i'||flag=='I'?1:flag=='s'||flag=='S'?2:-1;if(flags<0)return null; }
        return new LpCssStylesheet.AttrMatcher(name,op,value,flags,ns);
    }
    private static boolean CssSelectorSpace(char c){return c==' ' || c=='\t' || c=='\n' || c=='\r' || c=='\f';}

    private static boolean isIdentChar(char c) {
        return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
                || (c >= '0' && c <= '9') || c == '-' || c == '_' || c > 127;
    }
}
