package dev.lakeport.runtime.css;

/**
 * Element kinds shared by `.lpcss` v1 selector {@code tagMatch} and the `LPST` v1 {@code tagKind} byte
 * (docs/implementation/136 §1.1 / §2): 0=div .. 14=textarea, plus the selector-only codes 0xFE (:root) and
 * 0xFF (*). Two runtime-only kinds exist that never appear on the wire: {@link #RAW_TEXT} (a Reply2 text node
 * without an LPST record, i.e. CSS anonymous text that cannot be matched by any selector) and
 * {@link #DOCUMENT} (the synthetic document element, the html analogue that {@code :root} matches).
 */
public final class TagKind {
    private TagKind() {}

    public static final int DIV = 0, SPAN = 1, HEADER = 2, SECTION = 3, MAIN = 4, ASIDE = 5, FOOTER = 6, NAV = 7,
            H1 = 8, H2 = 9, H3 = 10, P = 11, BUTTON = 12, INPUT = 13, TEXTAREA = 14;
    /** Number of wire tag kinds (0..14). */
    public static final int COUNT = 15;
    /** Selector-only tagMatch codes. */
    public static final int MATCH_ROOT = 0xFE, MATCH_ANY = 0xFF;
    /** Runtime-only kinds (never encoded). */
    public static final int RAW_TEXT = -1, DOCUMENT = -2, BODY = -3;

    private static final String[] NAMES = {"div", "span", "header", "section", "main", "aside", "footer", "nav", "h1",
            "h2", "h3", "p", "button", "input", "textarea"};

    public static boolean isWire(int k) { return k >= 0 && k < COUNT; }

    public static boolean isValidMatch(int m) { return isWire(m) || m == MATCH_ROOT || m == MATCH_ANY; }

    public static String name(int k) {
        if (isWire(k)) return NAMES[k];
        if (k == MATCH_ROOT) return ":root";
        if (k == MATCH_ANY) return "*";
        if (k == RAW_TEXT) return "#text";
        if (k == DOCUMENT) return "#document";
        if (k == BODY) return "body";
        return "tag" + k;
    }

    /** Wire kind for an HTML tag name, or -1. */
    public static int fromName(String n) {
        for (int i = 0; i < NAMES.length; i++) if (NAMES[i].equals(n)) return i;
        return -1;
    }

    public static boolean isHeading(int k) { return k == H1 || k == H2 || k == H3; }

    public static boolean isFormControl(int k) { return k == BUTTON || k == INPUT || k == TEXTAREA; }
}
