package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;

/**
 * The native CSS cascade (CSS Cascade 5, Selectors 4 subset, CSS Variables 1) over any {@link StyledNode} tree.
 *
 * <p><b>Precedence.</b> Every declaration gets a priority compared lexicographically:
 * <pre>
 *   band       0 = UA normal, 1 = author normal, 2 = author !important
 *   attached   1 for element-attached (LPST inline custom properties), else 0  [Cascade 5 §6.1 step 3]
 *   layerKey   normal: layerOrder (unlayered 0xFFFF is the implicit final layer and wins)
 *              !important: 0xFFFF - layerOrder (earlier layers win; unlayered !important is weakest)
 *   specificity, sourceOrder, declaration index
 * </pre>
 * i.e. normal {@code (0, layerOrder, specificity, sourceOrder)} and important {@code (1, 0xFFFF - layerOrder,
 * specificity, sourceOrder)} as required by docs 136 §2.
 *
 * <p><b>Values.</b> Shorthands are expanded to longhands before comparison; a declaration that is invalid without
 * {@code var()} is dropped at parse time (so a lower-priority declaration applies), while a {@code var()} that
 * fails at computed-value time makes the property behave as {@code unset}. Custom properties inherit, resolve
 * nested {@code var(--x, fallback)} and every member of a reference cycle becomes guaranteed-invalid.
 * {@code color, font-*, line-height, letter-spacing, text-align, text-transform, white-space, visibility,
 * pointer-events} inherit unless declared ({@code inherit / initial / unset} honoured).
 */
public final class CssCascadeResolver {
    static final int BAND_UA = 0, BAND_AUTHOR = 1, BAND_IMPORTANT = 2;

    /** A rule entry in the index (author or UA). */
    static final class IndexedRule {
        final LpCssStylesheet.Rule rule; // null for UA rules
        final int band;
        final int uaTag; // UA: TagKind wire kind or DOCUMENT/RAW_TEXT
        final String[][] uaDecls;
        final int uaOrder;

        IndexedRule(LpCssStylesheet.Rule r) {
            rule = r;
            band = BAND_AUTHOR;
            uaTag = 0;
            uaDecls = null;
            uaOrder = 0;
        }

        IndexedRule(int tag, String[][] decls, int order) {
            rule = null;
            band = BAND_UA;
            uaTag = tag;
            uaDecls = decls;
            uaOrder = order;
        }
    }

    /** Winning declaration of one longhand / custom property. */
    static final class Declared {
        String value;
        boolean pending; // contains var(): substitute (and expand `shorthand`) at computed-value time
        String shorthand;
        long hi, lo, tie;
        boolean author;
    }

    private final LpCssStylesheet sheet;
    private final Map<String, List<IndexedRule>> byClass = new HashMap<String, List<IndexedRule>>();
    private final List<List<IndexedRule>> byTag = new ArrayList<List<IndexedRule>>();
    private final List<IndexedRule> byRoot = new ArrayList<IndexedRule>();
    private final List<IndexedRule> universal = new ArrayList<IndexedRule>();
    private final List<IndexedRule> ua = new ArrayList<IndexedRule>();
    private final Map<String, Boolean> validity = new HashMap<String, Boolean>();
    private final Map<String, Map<String, String>> expansions = new HashMap<String, Map<String, String>>();
    private final Set<String> unknownSupports = new java.util.TreeSet<String>();
    private final Set<String> unsupported = new TreeSet<String>();
    private boolean hasBeforeRules, hasAfterRules;
    private int invalidDropped;

    public CssCascadeResolver(LpCssStylesheet sheet) {
        this.sheet = sheet == null ? LpCssStylesheet.empty() : sheet;
        for (int i = 0; i < TagKind.COUNT; i++) byTag.add(new ArrayList<IndexedRule>());
        for (LpCssStylesheet.Rule r : this.sheet.rules) {
            unknownSupports.addAll(r.supports.unknownQueries());
            IndexedRule ir = new IndexedRule(r);
            LpCssStylesheet.Compound key = r.chain[0];
            if ((key.pseudoFlags & StyledNode.BEFORE) != 0) hasBeforeRules = true;
            if ((key.pseudoFlags & StyledNode.AFTER) != 0) hasAfterRules = true;
            if (key.classes.length > 0) {
                List<IndexedRule> l = byClass.get(key.classes[0]);
                if (l == null) byClass.put(key.classes[0], l = new ArrayList<IndexedRule>());
                l.add(ir);
            } else if (TagKind.isWire(key.tagMatch)) byTag.get(key.tagMatch).add(ir);
            else if (key.tagMatch == TagKind.MATCH_ROOT) byRoot.add(ir);
            else universal.add(ir);
            for (LpCssStylesheet.Declaration d : r.declarations) {
                String p = d.property;
                if (!CssProperties.isCustom(p) && CssProperties.physical(CssParse.lower(p)) == null
                        && !CssProperties.isShorthand(CssParse.lower(p)))
                    unsupported.add(p);
            }
        }
        if (!unknownSupports.isEmpty()) System.err.println("Lakeport CSS: unverified supports queries: " + unknownSupports);
        buildUa();
        if (!unsupported.isEmpty()) {
            StringBuilder warning = new StringBuilder("Lakeport CSS: unsupported native properties: ");
            boolean first = true;
            for (String property : unsupported) {
                if (!first) warning.append(", ");
                warning.append(property);
                first = false;
            }
            System.err.println(warning.toString());
        }
    }

    public LpCssStylesheet stylesheet() { return sheet; }

    public boolean hasBeforeRules() { return hasBeforeRules; }

    public boolean hasAfterRules() { return hasAfterRules; }

    /** Author properties without native support (accepted, ignored) — reported, never silently claimed. */
    public Set<String> unsupportedSupportsConditions() { return Collections.unmodifiableSet(unknownSupports); }

    public Set<String> unsupportedProperties() { return Collections.unmodifiableSet(unsupported); }

    /** Author declarations dropped as invalid at parse time (count across all computations so far). */
    public int invalidDeclarationsDropped() { return invalidDropped; }

    /* ------------------------------------------------------------------ UA stylesheet (lowest priority) */

    private void ua(int tag, String... kv) {
        String[][] d = new String[kv.length / 2][];
        for (int i = 0; i < d.length; i++) d[i] = new String[] {kv[2 * i], kv[2 * i + 1]};
        ua.add(new IndexedRule(tag, d, ua.size()));
    }

    /**
     * Native UA defaults. Display types and heading/paragraph metrics follow the HTML rendering section; form
     * controls get touch-friendly padding (browsers differ here anyway); author CSS overrides all of it.
     */
    private void buildUa() {
        ua(TagKind.DOCUMENT, "display", "block", "color", "#000000", "font-size", "16px", "line-height", "normal",
                "font-family", "sans-serif");
        for (int t : new int[] {TagKind.BODY, TagKind.DIV, TagKind.HEADER, TagKind.SECTION, TagKind.MAIN, TagKind.ASIDE,
                TagKind.FOOTER, TagKind.NAV, TagKind.P, TagKind.H1, TagKind.H2, TagKind.H3})
            ua(t, "display", "block");
        ua(TagKind.SPAN, "display", "inline");
        ua(TagKind.RAW_TEXT, "display", "inline");
        ua(TagKind.H1, "font-size", "2em", "font-weight", "700", "margin-top", "0.67em", "margin-bottom", "0.67em");
        ua(TagKind.H2, "font-size", "1.5em", "font-weight", "700", "margin-top", "0.83em", "margin-bottom", "0.83em");
        ua(TagKind.H3, "font-size", "1.17em", "font-weight", "700", "margin-top", "1em", "margin-bottom", "1em");
        ua(TagKind.P, "margin-top", "1em", "margin-bottom", "1em");
        ua(TagKind.BUTTON, "display", "inline-block", "text-align", "center", "padding-top", "8px", "padding-bottom", "8px",
                "padding-left", "16px", "padding-right", "16px");
        ua(TagKind.INPUT, "display", "inline-block", "padding-top", "8px", "padding-bottom", "8px", "padding-left", "12px",
                "padding-right", "12px");
        ua(TagKind.TEXTAREA, "display", "inline-block", "padding-top", "8px", "padding-bottom", "8px", "padding-left",
                "12px", "padding-right", "12px", "white-space", "pre-wrap");
    }

    /* ------------------------------------------------------------------ selector matching */

    private static boolean isElementNode(StyledNode n) {
        return n != null && n.tagKind() != TagKind.RAW_TEXT && n.tagKind() != TagKind.DOCUMENT && (n.pseudoState() & StyledNode.PSEUDO_ELEMENT_MASK) == 0;
    }

    private static boolean hasBodyChild(StyledNode doc) {
        for (StyledNode kid : doc.styleChildren()) {
            if (kid.tagKind() == TagKind.BODY) return true;
        }
        return false;
    }

    static boolean compoundMatches(LpCssStylesheet.Compound c,StyledNode n) {
        return CssSelector.evaluateCompound(c,n,new java.util.HashSet<String>())==CssSupports.Truth.TRUE;
    }
    public static CssSupports.Truth matchTruth(LpCssStylesheet.Rule r,StyledNode n) {
        return CssSelector.evaluate(r,n,new java.util.HashSet<String>());
    }
    public static boolean matches(LpCssStylesheet.Rule r,StyledNode n) { return matchTruth(r,n)==CssSupports.Truth.TRUE; }
    private final Set<String> unknownSelectors=new java.util.TreeSet<String>();
    public Set<String> unavailableSelectorContexts(){return Collections.unmodifiableSet(unknownSelectors);}
    private boolean selectorMatches(LpCssStylesheet.Rule r,StyledNode n) {
        int before=unknownSelectors.size();CssSupports.Truth result=CssSelector.evaluate(r,n,unknownSelectors);
        if(unknownSelectors.size()!=before)System.err.println("Lakeport CSS: unavailable selector context: "+unknownSelectors);
        return result==CssSupports.Truth.TRUE;
    }

    /** Author rules matching {@code n} under {@code vp}, in source order (diagnostics / tests). */
    public List<LpCssStylesheet.Rule> matchedRules(StyledNode n, ViewportContext vp) {
        List<LpCssStylesheet.Rule> out = new ArrayList<LpCssStylesheet.Rule>();
        for (IndexedRule ir : candidates(n)) {
            if (ir.rule != null && ir.rule.mediaMatches(vp) && selectorMatches(ir.rule, n)) out.add(ir.rule);
        }
        Collections.sort(out, (a, b) -> Long.compare(a.sourceOrder, b.sourceOrder) != 0 ? Long.compare(a.sourceOrder, b.sourceOrder)
                : Integer.compare(a.index, b.index));
        return out;
    }

    private List<IndexedRule> candidates(StyledNode n) {
        List<IndexedRule> out = new ArrayList<IndexedRule>(universal);
        int tag = n.tagKind();
        if (TagKind.isWire(tag)) out.addAll(byTag.get(tag));
        if (tag == TagKind.DOCUMENT) out.addAll(byRoot);
        if (tag != TagKind.RAW_TEXT) {
            for (String c : n.classList()) {
                List<IndexedRule> l = byClass.get(c);
                if (l != null) out.addAll(l);
            }
        }
        return out;
    }

    /* ------------------------------------------------------------------ declared values */

    static long hi(int band, boolean attached, int layerKey, long specificity) {
        return ((long) band << 50) | ((attached ? 1L : 0L) << 49) | ((long) (layerKey & 0xffff) << 32) | (specificity & 0xffffffffL);
    }

    /** Later-or-equal wins on a full tie; {@code tie} (rule index) keeps bucket iteration order irrelevant. */
    static boolean beats(long hi, long lo, long tie, Declared d) {
        if (d == null || hi > d.hi) return true;
        if (hi < d.hi) return false;
        if (lo != d.lo) return lo > d.lo;
        return tie >= d.tie;
    }

    private boolean valid(String prop, String raw) {
        String k = prop + '\u0000' + raw;
        Boolean v = validity.get(k);
        if (v == null) {
            v = ValueParser.validate(prop, raw);
            validity.put(k, v);
        }
        return v;
    }

    private Map<String, String> expansion(String shorthand, String value) {
        String k = shorthand + '\u0000' + value;
        if (expansions.containsKey(k)) return expansions.get(k);
        Map<String, String> m = CssProperties.expand(shorthand, value);
        expansions.put(k, m);
        return m;
    }

    private void offer(Map<String, Declared> out, String prop, String value, boolean pending, String shorthand, long hi,
            long lo, long tie, boolean author) {
        Declared cur = out.get(prop);
        if (!beats(hi, lo, tie, cur)) return;
        Declared d = new Declared();
        d.value = value;
        d.pending = pending;
        d.shorthand = shorthand;
        d.hi = hi;
        d.lo = lo;
        d.tie = tie;
        d.author = author;
        out.put(prop, d);
    }

    private void declare(Map<String, Declared> out, String rawProp, String raw, long hi, long lo, long tie, boolean author) {
        if (CssProperties.isCustom(rawProp)) {
            offer(out, rawProp, raw.trim(), false, null, hi, lo, tie, author);
            return;
        }
        String prop = CssParse.lower(rawProp);
        boolean hasVar = ValueParser.hasVar(raw);
        String[] longs = CssProperties.longhandsOf(prop);
        if (longs != null) {
            if (hasVar) {
                for (String l : longs) offer(out, l, raw, true, prop, hi, lo, tie, author);
                return;
            }
            Map<String, String> ex = expansion(prop, raw);
            if (ex == null) {
                if (author) invalidDropped++;
                return;
            }
            for (Map.Entry<String, String> e : ex.entrySet()) {
                if (!ValueParser.isGlobalKeyword(e.getValue()) && !valid(e.getKey(), e.getValue())) {
                    if (author) invalidDropped++;
                    return;
                }
            }
            for (Map.Entry<String, String> e : ex.entrySet()) offer(out, e.getKey(), e.getValue(), false, null, hi, lo, tie, author);
            return;
        }
        String phys = CssProperties.physical(prop);
        if (phys == null) return; // unsupported / ignored (reported by the constructor)
        if (!hasVar && !ValueParser.isGlobalKeyword(raw) && !valid(phys, raw)) {
            if (author) invalidDropped++;
            return;
        }
        offer(out, phys, raw, hasVar, null, hi, lo, tie, author);
    }

    /** All winning declarations for {@code n} (author + UA + element-attached custom properties). */
    Map<String, Declared> collect(StyledNode n, ViewportContext vp) {
        Map<String, Declared> out = new HashMap<String, Declared>();
        Map<String, List<Declared>> authorValues = new HashMap<String, List<Declared>>();
        int tag = n.tagKind();
        boolean pseudoElement = (n.pseudoState() & StyledNode.PSEUDO_ELEMENT_MASK) != 0;
        if (!pseudoElement) {
            for (IndexedRule ir : ua) {
                if (ir.uaTag != tag) continue;
                for (int k = 0; k < ir.uaDecls.length; k++)
                    declare(out, ir.uaDecls[k][0], ir.uaDecls[k][1], hi(BAND_UA, false, 0, 1), ((long) ir.uaOrder << 16) | k, 0, false);
            }
        }
        if (tag != TagKind.RAW_TEXT) {
            for (IndexedRule ir : candidates(n)) {
                LpCssStylesheet.Rule r = ir.rule;
                if (!r.mediaMatches(vp) || !selectorMatches(r, n)) continue;
                for (LpCssStylesheet.Declaration d : r.declarations) {
                    int band = d.important ? BAND_IMPORTANT : BAND_AUTHOR;
                    int layerKey = d.important ? 0xFFFF - r.layerOrder : r.layerOrder;
                    Map<String, Declared> expanded = new HashMap<String, Declared>();
                    declare(expanded, d.property, d.rawValue, hi(band, false, layerKey, r.specificity), (r.sourceOrder << 16) | d.index,
                            r.index, true);
                    for (Map.Entry<String, Declared> e : expanded.entrySet()) {
                        authorValues.computeIfAbsent(e.getKey(), k -> new ArrayList<Declared>()).add(e.getValue());
                    }
                }
            }
            // Resolve rollback before discarding lower-priority declarations. A revert-layer
            // declaration excludes its entire layer, including earlier declarations in that layer.
            for (Map.Entry<String, List<Declared>> e : authorValues.entrySet()) {
                List<Declared> values = e.getValue();
                values.sort((a, b) -> {
                    int cmp = Long.compare(b.hi, a.hi);
                    if (cmp == 0) cmp = Long.compare(b.lo, a.lo);
                    return cmp == 0 ? Long.compare(b.tie, a.tie) : cmp;
                });
                Set<Long> excludedLayers = new TreeSet<Long>();
                boolean revertAuthor = false;
                for (Declared d : values) {
                    long layer = d.hi >>> 32;
                    if (revertAuthor || excludedLayers.contains(layer)) continue;
                    if (d.value.equalsIgnoreCase("revert-layer")) {
                        excludedLayers.add(layer);
                    } else if (d.value.equalsIgnoreCase("revert")) {
                        revertAuthor = true;
                    } else {
                        Declared previous = out.get(e.getKey());
                        if (beats(d.hi, d.lo, d.tie, previous)) out.put(e.getKey(), d);
                        break;
                    }
                }
            }
            if (!pseudoElement) {
                List<String[]> inline = n.inlineCustomProperties();
                if (inline != null) {
                    for (int k = 0; k < inline.size(); k++) {
                        String[] kv = inline.get(k);
                        if (kv[0] == null || !kv[0].startsWith("--")) continue;
                        // Element-attached normal declaration: above every author normal rule, below !important.
                        offer(out, kv[0], kv[1] == null ? "" : kv[1].trim(), false, null, hi(BAND_AUTHOR, true, 0xFFFF, 0), k, 0, true);
                    }
                }
            }
        }
        return out;
    }

    /* ------------------------------------------------------------------ custom properties */

    private static final int UNRESOLVED = 0, VISITING = 1, DONE = 2;

    private CustomProperties baseCustom(ComputedStyle parent) {
        if (parent != null) return parent.custom;
        if (sheet.properties.isEmpty()) return CustomProperties.EMPTY;
        return new CustomProperties(null, Collections.<String, String>emptyMap(), sheet.properties);
    }

    /** Resolves the element's own custom properties over the inherited chain (cycle-safe). */
    CustomProperties resolveCustom(Map<String, Declared> declared, CustomProperties inherited) {
        final Map<String, String> own = new LinkedHashMap<String, String>();
        for (Map.Entry<String, Declared> e : declared.entrySet()) if (e.getKey().startsWith("--")) own.put(e.getKey(), e.getValue().value);
        if (own.isEmpty()) {
            if (!sheet.properties.isEmpty()) {
                return new CustomProperties(inherited, Collections.<String, String>emptyMap(), sheet.properties);
            }
            return inherited;
        }
        final Map<String, String> result = new HashMap<String, String>();
        final Map<String, Integer> state = new HashMap<String, Integer>();
        final Set<String> cyclic = new java.util.HashSet<String>();
        final ArrayList<String> stack = new ArrayList<String>();
        final CustomProperties parentChain = inherited;
        for (String name : own.keySet()) resolveOne(name, own, result, state, cyclic, stack, parentChain);
        Map<String, String> fin = new HashMap<String, String>();
        for (String name : own.keySet()) {
            String v = cyclic.contains(name) ? null : result.get(name);
            fin.put(name, v == null ? CustomProperties.INVALID : v);
        }
        return new CustomProperties(inherited, fin, sheet.properties);
    }

    private String resolveOne(final String name, final Map<String, String> own, final Map<String, String> result,
            final Map<String, Integer> state, final Set<String> cyclic, final ArrayList<String> stack,
            final CustomProperties inherited) {
        Integer st = state.get(name);
        if (st != null && st == DONE) return cyclic.contains(name) ? null : result.get(name);
        if (st != null && st == VISITING) {
            for (int i = stack.indexOf(name); i >= 0 && i < stack.size(); i++) cyclic.add(stack.get(i));
            return null;
        }
        state.put(name, VISITING);
        stack.add(name);
        LpCssStylesheet.PropertyRegistration reg = sheet.properties.get(name);
        String raw = own.get(name);
        String value;
        String kw = CssParse.lower(raw.trim());
        if (kw.equals("initial")) {
            value = reg != null ? reg.initialValue : null;
        } else if (kw.equals("inherit")) {
            value = inherited.get(name);
        } else if (kw.equals("unset") || kw.equals("revert") || kw.equals("revert-layer")) {
            value = (reg != null && !reg.inherits) ? reg.initialValue : inherited.get(name);
        } else {
            value = ValueParser.substitute(raw, ref -> {
                if (own.containsKey(ref)) return resolveOne(ref, own, result, state, cyclic, stack, inherited);
                LpCssStylesheet.PropertyRegistration referenced = sheet.properties.get(ref);
                return referenced != null && !referenced.inherits ? referenced.initialValue : inherited.get(ref);
            });
            if (value != null) {
                value = value.trim();
                if (reg != null && !reg.matchesValue(value, false)) {
                    value = reg.inherits ? inherited.get(name) : reg.initialValue;
                }
            } else if (reg != null) {
                value = reg.inherits ? inherited.get(name) : reg.initialValue;
            }
        }
        stack.remove(stack.size() - 1);
        state.put(name, DONE);
        if (cyclic.contains(name)) return null;
        if (value != null) result.put(name, value);
        return value;
    }


    /* ------------------------------------------------------------------ animation fill at rest */

    /**
     * CSS Animations 1 §3 / §4.9 {@code animation-fill-mode: forwards|both}: once a finite animation has finished,
     * its end keyframe (the 100%/{@code to} stop for a normal-direction animation; the 0% stop when direction and
     * iteration parity end it there) stays applied. Static computed style (the oracle / host layout) is the
     * at-rest state, so those declarations join the cascade in the animation origin: above every normal author
     * and element-attached declaration, below {@code !important} (Cascade 5 §6.1). The pre-fill style is kept in
     * {@link ComputedStyle#animationBase} for live animators. Only exact 0%/100% end states are applied; a
     * fractional iteration count that ends mid-interval is left unfilled (reported via
     * {@link #fillSkipped()}).
     */
    private ComputedStyle applyFillAtRest(ComputedStyle cs, ComputedStyle parent, ViewportContext vp,
            Map<String, Declared> declared) {
        if (cs.animations.isEmpty() || sheet.keyframes.isEmpty()) return cs;
        Map<String, Declared> d2 = null;
        List<String> names = null;
        long k = 0;
        for (CssAnimation.Animation a : cs.animations) {
            float p = CssAnimation.restProgress(a);
            if (Float.isNaN(p)) continue;
            LpCssStylesheet.Keyframes kf = sheet.keyframes(a.name);
            if (kf == null) continue;
            float want;
            if (p >= 1f - 1e-6f) want = 1f;
            else if (p <= 1e-6f) want = 0f;
            else {
                fillSkipped++;
                continue;
            }
            for (LpCssStylesheet.KeyframeStop st : kf.stops) {
                if (Math.abs(st.offset - want) > 1e-6f) continue;
                for (LpCssStylesheet.Declaration d : st.declarations) {
                    if (d.important || CssProperties.isCustom(d.property) || CssAnimation.ignoredInKeyframes(d.property)) continue;
                    if (d2 == null) d2 = new HashMap<String, Declared>(declared);
                    declare(d2, d.property, d.rawValue, hi(BAND_AUTHOR, true, 0xFFFF, 0xffffffffL), (1L << 62) + k, k, true);
                    k++;
                }
            }
            if (names == null) names = new ArrayList<String>();
            names.add(a.name);
        }
        if (d2 == null) return cs;
        ComputedStyle filled = new ComputedStyle();
        filled.tagKind = cs.tagKind;
        filled.custom = cs.custom;
        new StyleComputer(filled, parent, vp, d2).run();
        filled.animationBase = cs;
        filled.filledAnimations = Collections.unmodifiableList(names);
        return filled;
    }

    private int fillSkipped;

    /** Forwards fills skipped because the end state lies strictly inside a keyframe interval (fractional count). */
    public int fillSkipped() { return fillSkipped; }

    /* ------------------------------------------------------------------ computed values */

    private static final class PlaceholderQuery implements StyledNode {
        final StyledNode owner;
        PlaceholderQuery(StyledNode owner) { this.owner=owner; }
        public int tagKind() { return owner.tagKind(); }
        public StyledNode styleParent() { return owner.styleParent(); }
        public StyledNode selectorOrigin() { return owner; }
        public boolean hasClass(String name) { return owner.hasClass(name); }
        public List<String> classList() { return owner.classList(); }
        public String elementId() { return owner.elementId(); }
        public String dataAttr(String name) { return owner.dataAttr(name); }
        public int pseudoState() { return (owner.pseudoState() & PSEUDO_CLASS_MASK) | PLACEHOLDER; }
        public List<String[]> inlineCustomProperties() { return null; }
    }
    /** Computes an input's placeholder independently of its actual value and without inserting a child node. */
    public ComputedStyle computePlaceholder(StyledNode owner, ComputedStyle ownerStyle, ViewportContext vp) {
        StyledNode query=new PlaceholderQuery(owner);
        Map<String,Declared> declarations=collect(query,vp);
        ComputedStyle cs=new ComputedStyle();cs.tagKind=owner.tagKind();
        cs.custom=resolveCustom(declarations,ownerStyle.custom);
        new StyleComputer(cs,ownerStyle,vp,declarations).run();
        return cs;
    }

    /** Computes the style of {@code n} given its parent's computed style (null for the document element). */
    public ComputedStyle compute(StyledNode n, ComputedStyle parent, ViewportContext vp) {
        Map<String, Declared> declared = collect(n, vp);
        ComputedStyle cs = new ComputedStyle();
        cs.tagKind = n.tagKind();
        cs.custom = resolveCustom(declared, baseCustom(parent));
        StyleComputer sc = new StyleComputer(cs, parent, vp, declared);
        sc.run();
        return applyFillAtRest(cs, parent, vp, declared);
    }

    /**
     * Computes {@code n} with an additional element-attached declaration block (HTML {@code style} attribute
     * semantics: above every author normal rule, below author {@code !important}; {@code !important} inside the
     * block wins over everything). LPST v1 carries only inline custom properties; this entry point exists for
     * tooling and the host layout tests, which express synthetic boxes as CSS text through the real cascade.
     */
    public ComputedStyle computeWithStyleAttribute(StyledNode n, String styleAttr, ComputedStyle parent, ViewportContext vp) {
        Map<String, Declared> declared = collect(n, vp);
        int k = 0;
        for (String d : CssParse.splitTopLevel(styleAttr, ';')) {
            int c = d.indexOf(':');
            if (c <= 0) continue;
            String prop = d.substring(0, c).trim(), val = d.substring(c + 1).trim();
            boolean imp = false;
            String lv = CssParse.lower(val);
            int bang = lv.lastIndexOf('!');
            if (bang >= 0 && lv.substring(bang + 1).trim().equals("important")) {
                imp = true;
                val = val.substring(0, bang).trim();
            }
            declare(declared, prop, val, hi(imp ? BAND_IMPORTANT : BAND_AUTHOR, true, 0xFFFF, 0xffffffffL), k++, 0, true);
        }
        ComputedStyle cs = new ComputedStyle();
        cs.tagKind = n.tagKind();
        cs.custom = resolveCustom(declared, baseCustom(parent));
        new StyleComputer(cs, parent, vp, declared).run();
        return applyFillAtRest(cs, parent, vp, declared);
    }

    /** Evaluates one {@code @keyframes} stop overlaid onto {@code base} (CSS Animations 1 §3: !important ignored). */
    public ComputedStyle computeKeyframeStop(ComputedStyle base, ComputedStyle parent, ViewportContext vp,
            LpCssStylesheet.Declaration[] stopDecls) {
        Map<String, Declared> declared = new HashMap<String, Declared>();
        for (int k = 0; k < stopDecls.length; k++) {
            LpCssStylesheet.Declaration d = stopDecls[k];
            if (d.important) continue;
            declare(declared, d.property, d.rawValue, hi(BAND_AUTHOR, true, 0xFFFF, 0xffffffffL), k, k, true);
        }
        ComputedStyle cs = new ComputedStyle();
        cs.tagKind = base.tagKind;
        cs.custom = base.custom;
        // Start keyframe overlay from base visual values so omitted properties preserve base style.
        cs.opacity = base.opacity;
        cs.transform = base.transform;
        cs.transformList = base.transformList;
        cs.individualTranslate = base.individualTranslate; cs.individualRotate = base.individualRotate; cs.individualScale = base.individualScale;
        cs.backgroundColor = base.backgroundColor;
        cs.color = base.color;
        cs.fontSize = base.fontSize;
        cs.rootFontSize = base.rootFontSize;
        StyleComputer sc = new StyleComputer(cs, parent, vp, declared);
        sc.ctx = new OracleCssParse.UnitContext(base.fontSize, base.rootFontSize, vp.widthDp, vp.heightDp);
        for (String p : new ArrayList<String>(declared.keySet())) {
            if (!p.startsWith("--")) sc.applyKeyProp(p);
        }
        return cs;
    }

    /** Computes a whole subtree (convenience for tests and the renderer). */
    public void computeTree(StyledNode n, ComputedStyle parent, ViewportContext vp, Map<StyledNode, ComputedStyle> out,
            ChildrenOf children) {
        ComputedStyle cs = compute(n, parent, vp);
        out.put(n, cs);
        for (StyledNode c : children.of(n)) computeTree(c, cs, vp, out, children);
    }

    public interface ChildrenOf {
        List<? extends StyledNode> of(StyledNode n);
    }
}
