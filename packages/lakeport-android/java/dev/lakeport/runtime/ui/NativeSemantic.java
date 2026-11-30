package dev.lakeport.runtime.ui;

import dev.lakeport.runtime.plugin.NativeProperties;
import java.util.List;

/** Typed read-only views of the canonical C semantic DTO. No wire or CSS parsing. */
public final class NativeSemantic {
    private NativeSemantic() {}
    public enum Kind {
        CONTAINER, BUTTON, INPUT, IMAGE, SVG, NATIVE_VIEW, TEXT,
        LINK, SELECT, OPTION, OPTGROUP, LABEL, FORM, DIALOG, HR
    }
    public enum ImageFit { CONTAIN, COVER, FILL, NONE, SCALE_DOWN }
    public enum Loading { EAGER, LAZY }
    public enum Decoding { AUTO, SYNC, ASYNC }
    public static final String[] ARIA_ROLES = {
        "banner","complementary","contentinfo","form","main","navigation","region","search",
        "alert","alertdialog","button","checkbox","combobox","dialog","gridcell","link",
        "listbox","menu","menubar","menuitem","menuitemcheckbox","menuitemradio","option","progressbar",
        "radio","radiogroup","scrollbar","searchbox","separator","slider","spinbutton","status",
        "switch","tab","tablist","tabpanel","textbox","timer","tooltip","tree",
        "treegrid","treeitem","article","cell","columnheader","definition","directory","document",
        "feed","figure","group","heading","img","list","listitem","math",
        "none","note","presentation","row","rowgroup","rowheader","table","term",
        "toolbar","log","marquee"
    };
    public static final String[] ARIA_LIVES = {"off", "polite", "assertive"};
    public static final String[] ARIA_CURRENTS = {"false", "true", "page", "step", "location", "date", "time"};
    public static final String[] ARIA_TRISTATES = {"false", "true", "mixed"};
    public enum SvgKind {
        SVG("svg"), PATH("path"), CIRCLE("circle"), RECT("rect"), LINE("line"),
        POLYLINE("polyline"), POLYGON("polygon"), ELLIPSE("ellipse"), GROUP("g"), DEFS("defs"),
        LINEAR_GRADIENT("linearGradient"), RADIAL_GRADIENT("radialGradient"), CLIP_PATH("clipPath"), STOP("stop"),
        MASK("mask"), FILTER("filter"), FE_GAUSSIAN_BLUR("feGaussianBlur"), FE_OFFSET("feOffset"),
        FE_COLOR_MATRIX("feColorMatrix"), FE_DROP_SHADOW("feDropShadow"), FE_FLOOD("feFlood"),
        FE_COMPOSITE("feComposite"), FE_BLEND("feBlend"), FE_MERGE("feMerge"), FE_MERGE_NODE("feMergeNode"),
        FE_COMPONENT_TRANSFER("feComponentTransfer"), FE_FUNC_R("feFuncR"), FE_FUNC_G("feFuncG"),
        FE_FUNC_B("feFuncB"), FE_FUNC_A("feFuncA"), FE_MORPHOLOGY("feMorphology");
        public final String xmlName;
        SvgKind(String name) { xmlName=name; }
    }
    public enum SvgAttribute {
        VIEW_BOX("viewBox"), PATH("d"), CX("cx"), CY("cy"), R("r"), X("x"), Y("y"), WIDTH("width"), HEIGHT("height"),
        RX("rx"), RY("ry"), X1("x1"), Y1("y1"), X2("x2"), Y2("y2"), POINTS("points"), FILL("fill"), STROKE("stroke"),
        STROKE_WIDTH("stroke-width"), STROKE_LINECAP("stroke-linecap"), STROKE_LINEJOIN("stroke-linejoin"),
        FILL_RULE("fill-rule"), CLIP_RULE("clip-rule"), OPACITY("opacity"), TRANSFORM("transform"),
        FILL_OPACITY("fill-opacity"), STROKE_OPACITY("stroke-opacity"), CLIP_PATH("clip-path"), ID("id"),
        OFFSET("offset"), STOP_COLOR("stop-color"), STOP_OPACITY("stop-opacity"), GRADIENT_UNITS("gradientUnits"),
        GRADIENT_TRANSFORM("gradientTransform"), FX("fx"), FY("fy"), CLIP_PATH_UNITS("clipPathUnits"),
        MASK_UNITS("maskUnits"), MASK_CONTENT_UNITS("maskContentUnits"), MASK_TYPE("mask-type"),
        MASK("mask"), FILTER("filter"), FILTER_UNITS("filterUnits"), PRIMITIVE_UNITS("primitiveUnits"),
        COLOR_INTERPOLATION_FILTERS("color-interpolation-filters"), IN("in"), IN2("in2"), RESULT("result"),
        STD_DEVIATION("stdDeviation"), EDGE_MODE("edgeMode"), DX("dx"), DY("dy"), TYPE("type"),
        VALUES("values"), FLOOD_COLOR("flood-color"), FLOOD_OPACITY("flood-opacity"), OPERATOR("operator"),
        K1("k1"), K2("k2"), K3("k3"), K4("k4"), MODE("mode"), TABLE_VALUES("tableValues"),
        SLOPE("slope"), INTERCEPT("intercept"), AMPLITUDE("amplitude"), EXPONENT("exponent"), RADIUS("radius");
        public final String xmlName;
        SvgAttribute(String name) { xmlName=name; }
    }
    private static List<?> props(NativeDocument.Element node) {
        return node==null?null:props(node.semantic);
    }
    private static List<?> props(NativeDocument.Semantic semantic) {
        return semantic==null?null:semantic.element;
    }
    private static List<?> list(Object value) { return (List<?>)value; }
    private static int tag(Object value) { return Math.toIntExact(((Number)value).longValue()); }
    private static List<?> content(NativeDocument.Element node) {
        List<?> p=props(node);return p==null?null:list(p.get(0));
    }
    public static Kind kind(NativeDocument.Element node) {
        return node==null?null:kind(node.semantic);
    }
    static Kind kind(NativeDocument.Semantic semantic) {
        List<?> p=props(semantic);
        if(p==null)return null;
        List<?> c=list(p.get(0));
        if(c==null)return null;
        int k=tag(c.get(0));
        Kind[] values=Kind.values();
        return k>=0&&k<values.length?values[k]:null;
    }
    public static boolean is(NativeDocument.Element node,Kind kind) { return kind(node)==kind; }
    private static List<?> record(NativeDocument.Element node,Kind expected) {
        if(!is(node,expected))throw new IllegalArgumentException("semantic kind is not "+expected);
        return list(content(node).get(1));
    }
    public static boolean allows(NativeDocument.Element node,int eventKind) {
        if(eventKind<0||eventKind>=27)throw new IllegalArgumentException("event kind");
        List<?> p=props(node);
        if(p==null||!node.enabled||!((Boolean)p.get(2)))return false;
        for(Object kind:list(p.get(3)))if(tag(kind)==eventKind)return true;
        return false;
    }
    public static final class Router {
        public final String url;public final boolean canGoBack;public final String title;
        private Router(List<?> r) {url=(String)r.get(0);canGoBack=(Boolean)r.get(1);title=r.size()>2?(String)r.get(2):null;}
    }
    public static Router router(NativeDocument.Element node) {
        List<?> p=props(node);return p==null||p.get(4)==null?null:new Router(list(p.get(4)));
    }
    public static final class A11y {
        public final String id, role, ariaLabel, ariaLabelledBy, ariaDescribedBy;
        public final Integer tabIndex;
        public final Boolean ariaExpanded, ariaSelected, ariaDisabled, ariaHidden, ariaModal;
        public final String ariaChecked, ariaPressed, ariaLive, ariaControls, ariaCurrent;
        public final String focusCommandKind, focusCommandTargetId;
        private static String str(List<?> a, int idx) { Object v = idx < a.size() ? a.get(idx) : null; return v instanceof String ? (String) v : null; }
        private static Boolean bool(List<?> a, int idx) { Object v = idx < a.size() ? a.get(idx) : null; return v instanceof Boolean ? (Boolean) v : null; }
        private static String table(List<?> a, int idx, String[] names) {
            Object v = idx < a.size() ? a.get(idx) : null;
            if (!(v instanceof Number)) return null;
            int t = tag(v);
            return t >= 0 && t < names.length ? names[t] : null;
        }
        private A11y(List<?> a) {
            id = str(a, 0);
            role = table(a, 1, ARIA_ROLES);
            Object ti = a.size() > 2 ? a.get(2) : null;
            tabIndex = ti instanceof Number ? Integer.valueOf(Math.toIntExact(((Number) ti).longValue())) : null;
            ariaLabel = str(a, 3);
            ariaLabelledBy = str(a, 4);
            ariaDescribedBy = str(a, 5);
            ariaExpanded = bool(a, 6);
            ariaSelected = bool(a, 7);
            ariaChecked = table(a, 8, ARIA_TRISTATES);
            ariaPressed = table(a, 9, ARIA_TRISTATES);
            ariaDisabled = bool(a, 10);
            ariaHidden = bool(a, 11);
            ariaLive = table(a, 12, ARIA_LIVES);
            ariaModal = bool(a, 13);
            ariaControls = str(a, 14);
            ariaCurrent = table(a, 15, ARIA_CURRENTS);
            Object fc = a.size() > 16 ? a.get(16) : null;
            if (fc instanceof List<?> && ((List<?>) fc).size() >= 2) {
                List<?> fcl = (List<?>) fc;
                focusCommandKind = fcl.get(0) instanceof Number && tag(fcl.get(0)) == 0 ? "focus" : "blur";
                focusCommandTargetId = fcl.get(1) instanceof String ? (String) fcl.get(1) : null;
            } else {
                focusCommandKind = null;
                focusCommandTargetId = null;
            }
        }
    }
    public static A11y a11y(NativeDocument.Element node) {
        return node == null ? null : a11y(node.semantic);
    }
    static A11y a11y(NativeDocument.Semantic semantic) {
        List<?> p = props(semantic);
        if (p == null || p.size() <= 9 || !(p.get(9) instanceof List<?>)) return null;
        return new A11y(list(p.get(9)));
    }
    public static final class Image {
        public final String src,alt,widthHint,heightHint;
        public final ImageFit fit;public final Loading loading;public final Decoding decoding;
        private Image(List<?> r) {
            src=(String)r.get(0);alt=(String)r.get(1);fit=ImageFit.values()[tag(r.get(2))];
            widthHint=(String)r.get(3);heightHint=(String)r.get(4);
            loading=Loading.values()[tag(r.get(5))];decoding=Decoding.values()[tag(r.get(6))];
        }
    }
    public enum LinkTarget {
        SELF("_self"), BLANK("_blank"), PARENT("_parent"), TOP("_top");
        public final String htmlValue;
        LinkTarget(String htmlValue) { this.htmlValue = htmlValue; }
        public static LinkTarget fromHtml(String value) {
            if ("_blank".equals(value)) return BLANK;
            if ("_parent".equals(value)) return PARENT;
            if ("_top".equals(value)) return TOP;
            return SELF;
        }
    }
    public static final class Link {
        public final String href;
        public final LinkTarget target;
        public final String rel;
        private Link(List<?> r) {
            Object h = !r.isEmpty() ? r.get(0) : null;
            href = h instanceof String ? (String) h : "";
            Object t = r.size() > 1 ? r.get(1) : null;
            if (t instanceof Number) {
                int idx = tag(t);
                LinkTarget[] vals = LinkTarget.values();
                target = idx >= 0 && idx < vals.length ? vals[idx] : LinkTarget.SELF;
            } else if (t instanceof String) {
                target = LinkTarget.fromHtml((String) t);
            } else {
                target = LinkTarget.SELF;
            }
            Object rl = r.size() > 2 ? r.get(2) : null;
            rel = rl instanceof String ? (String) rl : null;
        }
    }
    /** Width/height hints are semantic source only: layout uses the C node geometry. */
    public static Image image(NativeDocument.Element node) {return new Image(record(node,Kind.IMAGE));}
    public static Link link(NativeDocument.Element node) {return new Link(record(node,Kind.LINK));}
    public static Link linkOrNull(NativeDocument.Element node) {return is(node,Kind.LINK)?link(node):null;}
    /**
     * Validates an external URI for safe Android {@code ACTION_VIEW} launch.
     * Permits only {@code http://}, {@code https://}, and {@code mailto:} with non-empty targets
     * and rejects control characters, relative paths, and unsafe schemes ({@code javascript:},
     * {@code file:}, {@code content:}, {@code intent:}, {@code data:}, etc.).
     */
    public static String safeExternalHref(String rawHref) {
        if (rawHref == null) return null;
        String trimmed = rawHref.trim();
        if (trimmed.isEmpty()) return null;
        for (int i = 0; i < trimmed.length(); i++) {
            char c = trimmed.charAt(i);
            if (c < 0x20 || c == 0x7f) return null;
        }
        String lower = trimmed.toLowerCase(java.util.Locale.ROOT);
        if (lower.startsWith("https://")) {
            return trimmed.length() > "https://".length() && !Character.isWhitespace(trimmed.charAt(8)) ? trimmed : null;
        }
        if (lower.startsWith("http://")) {
            return trimmed.length() > "http://".length() && !Character.isWhitespace(trimmed.charAt(7)) ? trimmed : null;
        }
        if (lower.startsWith("mailto:")) {
            String rest = trimmed.substring("mailto:".length()).trim();
            return rest.isEmpty() ? null : trimmed;
        }
        return null;
    }
    public static SvgKind svgKind(NativeDocument.Element node) {return SvgKind.values()[tag(record(node,Kind.SVG).get(0))];}
    public static String svg(NativeDocument.Element node,SvgAttribute attribute) {
        if(!is(node,Kind.SVG))return null;
        List<?> attributes=list(record(node,Kind.SVG).get(1));
        // Canonical C semantic queries select the last authored duplicate.
        for(int i=attributes.size()-1;i>=0;i--) {
            List<?> pair=list(attributes.get(i));if(tag(pair.get(0))==attribute.ordinal())return (String)pair.get(1);
        }
        return null;
    }
    public static String nativeViewType(NativeDocument.Element node) {return (String)record(node,Kind.NATIVE_VIEW).get(0);}
    /** Pre-frame native availability pass over an immutable canonical mirror snapshot. */
    public static String nativeViewTypeOrNull(NativeDocument.Semantic semantic) {
        if(semantic.element==null)return null;
        List<?> content=list(semantic.element.get(0));
        if(tag(content.get(0))!=Kind.NATIVE_VIEW.ordinal())return null;
        return (String)list(content.get(1)).get(0);
    }
    public static NativeProperties nativeProperties(NativeDocument.Semantic semantic) {
        if(nativeViewTypeOrNull(semantic)==null)throw new IllegalArgumentException("not a native view");
        Object[] p=semantic.copyCanonical();
        return new NativeProperties((Object[])((Object[])((Object[])p[0])[1])[1]);
    }
    private static final String[] INPUT_TYPES = {
        "text", "password", "email", "number", "search", "tel",
        "url", "date", "checkbox", "radio", "range", "file"
    };
    /** Read-only presentation attribute lookup (last authored pair wins, matching C). */
    public static String attr(NativeDocument.Element node, String name) {
        return node == null ? null : attr(node.semantic, name);
    }
    static String attr(NativeDocument.Semantic semantic, String name) {
        if (name == null) return null;
        List<?> p = props(semantic);
        if (p == null || p.size() <= 6 || !(p.get(6) instanceof List<?>)) return null;
        List<?> presentation = list(p.get(6));
        if (presentation.size() <= 2 || !(presentation.get(2) instanceof List<?>)) return null;
        List<?> attrs = list(presentation.get(2));
        for (int i = attrs.size() - 1; i >= 0; i--) {
            if (!(attrs.get(i) instanceof List<?>)) continue;
            List<?> pair = list(attrs.get(i));
            if (pair.size() >= 2 && name.equals(pair.get(0)) && pair.get(1) instanceof String) {
                return (String) pair.get(1);
            }
        }
        return null;
    }
    /** Cross-platform automation test identifier from `data-testid` (does not alter accessible name). */
    public static String testId(NativeDocument.Element node) {
        return node == null ? null : testId(node.semantic);
    }
    static String testId(NativeDocument.Semantic semantic) {
        String v = attr(semantic, "testid");
        if (v == null || v.isEmpty()) v = attr(semantic, "data-testid");
        return (v != null && !v.isEmpty()) ? v : null;
    }
    public static String inputType(NativeDocument.Element node) {
        if (is(node, Kind.INPUT)) {
            List<?> c = content(node);
            if (c != null && c.size() > 5 && c.get(5) instanceof List<?>) {
                List<?> extras = list(c.get(5));
                if (!extras.isEmpty() && extras.get(0) instanceof Number) {
                    int idx = tag(extras.get(0));
                    if (idx >= 0 && idx < INPUT_TYPES.length) return INPUT_TYPES[idx];
                }
            }
        }
        String a = attr(node, "type");
        return (a != null && !a.isEmpty()) ? a : "text";
    }
    public static String inputAutoComplete(NativeDocument.Element node) {
        if (is(node, Kind.INPUT)) {
            List<?> c = content(node);
            if (c != null && c.size() > 5 && c.get(5) instanceof List<?>) {
                List<?> extras = list(c.get(5));
                if (extras.size() > 8 && extras.get(8) instanceof String) {
                    String s = (String) extras.get(8);
                    if (!s.isEmpty()) return s;
                }
            }
        }
        String a = attr(node, "autocomplete");
        if (a == null || a.isEmpty()) a = attr(node, "autoComplete");
        return (a != null && !a.isEmpty()) ? a : null;
    }
    /** SDK consumers get their own arrays and bytes; no document storage escapes. */
    public static NativeProperties nativeProperties(NativeDocument.Element node) {
        if(!is(node,Kind.NATIVE_VIEW))throw new IllegalArgumentException("not a native view");
        Object[] p=node.semantic.copyCanonical();
        return new NativeProperties((Object[])((Object[])((Object[])p[0])[1])[1]);
    }
}
