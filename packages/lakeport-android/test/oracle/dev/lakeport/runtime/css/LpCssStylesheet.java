package dev.lakeport.runtime.css;

import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CharsetDecoder;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;

/**
 * Zero-dependency parser for the `.lpcss` v1 binary stylesheet IR (docs/implementation/136 §2, little-endian):
 *
 * <pre>
 * Header (24 bytes): magic "LPCS" (u32 0x5343504C) | version u16 = 1 | flags u16 (bit0 registrations) | stringCount u32
 *                    | ruleCount u32 | keyframesCount u32 | registrationCount u32 (0 unless bit0 set)
 * String table:      stringCount x (byteLen u16, UTF-8 bytes)
 * Rule table:        ruleCount x
 *   layerOrder u16 (0xFFFF = unlayered, 0..N-1 = declared @layer order) | sourceOrder u32 | specificity u32
 *   | mediaFlags u8 (bit0 min-width, bit1 max-width, bit2 dark, bit3 light) | minWidthPx f32 | maxWidthPx f32
 *   | chainLen u8 (>= 1, right-to-left) | chainLen x compound | declCount u16 | declCount x declaration
 *   compound:    combinatorToRight u8 (0 target, 1 descendant, 2 child) | tagMatch u8 (0..14, 0xFE :root, 0xFF *)
 *                | pseudoFlags u8 (bit0 :hover, bit1 :focus, bit2 :active, bit3 :disabled)
 *                | classCount u8 | classCount x classStrIdx u32
 *                | attrCount u8 | attrCount x (attrNameIdx u32, attrOp u8 (0 exists, 1 equals), attrValIdx u32)
 *   registration (after keyframes): nameIdx u32 | syntaxIdx u32 | inherits u8 | initialIdx u32 (0xffffffff = absent)
 *   declaration: propNameIdx u32 | rawValIdx u32 | important u8 (0/1)
 * </pre>
 *
 * Parsing is strict and fails closed with {@link FormatException}: every index, enum code, reserved field and
 * length is validated and trailing bytes are rejected. Nothing is repaired or guessed.
 */
public final class LpCssStylesheet {
    public static final int MAGIC = 0x5343504C; // "LPCS"
    public static final int VERSION = 1;
    public static final int HEADER_BYTES = 24;
    public static final int UNLAYERED = 0xFFFF;
    public static final int MEDIA_MIN_WIDTH = 1, MEDIA_MAX_WIDTH = 2, MEDIA_DARK = 4, MEDIA_LIGHT = 8, MEDIA_HOVER = 16;
    public static final int COMB_TARGET = 0, COMB_DESCENDANT = 1, COMB_CHILD = 2,
            COMB_NEXT_SIBLING = 3, COMB_SUBSEQUENT_SIBLING = 4;
    public static final int ATTR_EXISTS = 0, ATTR_EQUALS = 1;

    public static final class FormatException extends Exception {
        private static final long serialVersionUID = 1L;
        public final int offset;

        FormatException(String what, int offset) {
            super(what + " at byte " + offset);
            this.offset = offset;
        }
    }

    public static final class AttrMatcher {
        public final String name; // without the "data-" prefix
        public final int op;
        public final int flags, namespace;
        public final String value; // null for ATTR_EXISTS

        AttrMatcher(String name, int op, String value) {
            this(name, op, value, 0, 0);
        }
        public AttrMatcher(String name, int op, String value, int flags, int namespace) {
            this.name=name; this.op=op; this.value=value; this.flags=flags; this.namespace=namespace;
        }
    }

    /** Left-to-right relative selector branch inside {@code :has(...)}. */
    public static final class RelativeSelector {
        public final int[] combinators; // combinators[0] is leading combinator from anchor (DESCENDANT, CHILD, +, ~)
        public final Compound[] compounds;

        RelativeSelector(int[] combinators, Compound[] compounds) {
            this.combinators = combinators;
            this.compounds = compounds;
        }
    }

    /** Functional selector pseudo-class ({@code :is()}, {@code :where()}, {@code :not()}, {@code :has()}). */
    public static final class PseudoFunc {
        public static final int FUNC_IS = 1, FUNC_WHERE = 2, FUNC_NOT = 3, FUNC_HAS = 4;

        public final int kind;
        public final Compound[][] branches; // right-to-left chains for :is, :where, :not
        public final RelativeSelector[] relBranches; // left-to-right relative chains for :has

        PseudoFunc(int kind, Compound[][] branches, RelativeSelector[] relBranches) {
            this.kind = kind;
            this.branches = branches;
            this.relBranches = relBranches;
        }
    }

    static final PseudoFunc[] EMPTY_PSEUDO_FUNCS = new PseudoFunc[0];

    /** General Media Queries Level 4 boolean/range predicate evaluated against {@link ViewportContext}. */
    public interface MediaPredicate {
        boolean matches(ViewportContext v);
    }

    /** Registered custom property definition from {@code @property --name { ... }} (CSS Properties & Values 1). */
    public static final class PropertyRegistration {
        public final String name;
        public final String syntax; // trimmed unquoted syntax string, e.g. "*" or "<length>"
        public final boolean inherits;
        public final String initialValue; // null only when syntax is "*" and initial-value was omitted

        PropertyRegistration(String name, String syntax, boolean inherits, String initialValue) {
            this.name = name;
            this.syntax = syntax;
            this.inherits = inherits;
            this.initialValue = initialValue;
        }

        public boolean isUniversal() {
            return "*".equals(syntax);
        }

        /** Validates a substituted value against this registration's {@code syntax}. */
        public boolean matchesValue(String rawValue, boolean isInitial) {
            return CssStylesheetCompiler.matchesPropertySyntax(syntax, rawValue, isInitial);
        }
    }

    /** Structural pseudo-class over semantic element siblings. */
    public static final class StructuralTest {
        public final int kind, a, b;
        public final boolean negated;
        public StructuralTest(int kind, boolean negated, int a, int b) {
            this.kind=kind; this.negated=negated; this.a=a; this.b=b;
        }
    }
    static final StructuralTest[] EMPTY_STRUCTURAL_TESTS = new StructuralTest[0];

    /** One compound selector of a right-to-left chain. */
    public static final class Compound {
        public final int combinatorToRight, tagMatch, pseudoFlags;
        public final String id; // null unless an #id selector was parsed from CSS text
        public final String[] classes;
        public final AttrMatcher[] attrs;
        public final PseudoFunc[] pseudoFuncs;
        public final StructuralTest[] structuralTests;

        Compound(int comb, int tag, int pseudo, String[] classes, AttrMatcher[] attrs) {
            this(comb, tag, pseudo, null, classes, attrs, EMPTY_PSEUDO_FUNCS);
        }

        Compound(int comb, int tag, int pseudo, String id, String[] classes, AttrMatcher[] attrs, PseudoFunc[] pseudoFuncs) {
            this(comb, tag, pseudo, id, classes, attrs, pseudoFuncs, EMPTY_STRUCTURAL_TESTS);
        }
        Compound(int comb, int tag, int pseudo, String id, String[] classes, AttrMatcher[] attrs, PseudoFunc[] pseudoFuncs, StructuralTest[] tests) {
            this.structuralTests=tests;
            this.combinatorToRight = comb;
            this.tagMatch = tag;
            this.pseudoFlags = pseudo;
            this.id = id;
            this.classes = classes;
            this.attrs = attrs;
            this.pseudoFuncs = pseudoFuncs == null ? EMPTY_PSEUDO_FUNCS : pseudoFuncs;
        }
    }

    public static final class Declaration {
        public final String property; // canonical lowercase name or "--custom"
        public final String rawValue;
        public final boolean important;
        public final int index; // position inside its rule (later wins on equal priority)

        Declaration(String property, String rawValue, boolean important, int index) {
            this.property = property;
            this.rawValue = rawValue;
            this.important = important;
            this.index = index;
        }
    }

    public static final class Rule {
        public final int index, layerOrder;
        public final long sourceOrder, specificity;
        public final int mediaFlags;
        public final int mediaRequirements;
        public final CssSupports.Program supports;
        public final float minWidth, maxWidth;
        public final MediaPredicate mediaPredicate;
        public final Compound[] chain;
        public final Declaration[] declarations;

        Rule(int index, int layerOrder, long sourceOrder, long specificity, int mediaFlags, float minWidth, float maxWidth,
                Compound[] chain, Declaration[] declarations) {
            this(index, layerOrder, sourceOrder, specificity, mediaFlags, minWidth, maxWidth, null, chain, declarations);
        }

        Rule(int index, int layerOrder, long sourceOrder, long specificity, int mediaFlags, float minWidth, float maxWidth,
                MediaPredicate mediaPredicate, Compound[] chain, Declaration[] declarations) {
            this(index, layerOrder, sourceOrder, specificity, mediaFlags, minWidth, maxWidth, mediaPredicate, chain, declarations, 0);
        }

        Rule(int index, int layerOrder, long sourceOrder, long specificity, int mediaFlags, float minWidth, float maxWidth,
                MediaPredicate mediaPredicate, Compound[] chain, Declaration[] declarations, int mediaRequirements) {
            this(index, layerOrder, sourceOrder, specificity, mediaFlags, minWidth, maxWidth, mediaPredicate, chain, declarations, mediaRequirements, CssSupports.Program.EMPTY);
        }

        Rule(int index, int layerOrder, long sourceOrder, long specificity, int mediaFlags, float minWidth, float maxWidth,
                MediaPredicate mediaPredicate, Compound[] chain, Declaration[] declarations, int mediaRequirements, CssSupports.Program supports) {
            this.supports = supports;
            this.mediaRequirements = mediaRequirements;
            this.index = index;
            this.layerOrder = layerOrder;
            this.sourceOrder = sourceOrder;
            this.specificity = specificity;
            this.mediaFlags = mediaFlags;
            this.minWidth = minWidth;
            this.maxWidth = maxWidth;
            this.mediaPredicate = mediaPredicate;
            this.chain = chain;
            this.declarations = declarations;
        }

        public boolean unlayered() { return layerOrder == UNLAYERED; }

        /** {@code @media} evaluation against the viewport (CSS px == dp). */
        public boolean mediaMatches(ViewportContext v) {
            if (supports.evaluate() != CssSupports.Truth.TRUE) return false;
            if (!v.matchesRequirements(mediaRequirements)) return false;
            if ((mediaFlags & MEDIA_MIN_WIDTH) != 0 && !(v.widthDp >= minWidth)) return false;
            if ((mediaFlags & MEDIA_MAX_WIDTH) != 0 && !(v.widthDp <= maxWidth)) return false;
            if ((mediaFlags & MEDIA_DARK) != 0 && !v.dark) return false;
            if ((mediaFlags & MEDIA_HOVER) != 0 && !v.hoverCapable) return false;
            if ((mediaFlags & MEDIA_LIGHT) != 0 && v.dark) return false;
            if (mediaPredicate != null && !mediaPredicate.matches(v)) return false;
            return true;
        }
    }

    public static final class KeyframeStop {
        public final float offset;
        public final Declaration[] declarations;

        KeyframeStop(float offset, Declaration[] declarations) {
            this.offset = offset;
            this.declarations = declarations;
        }
    }

    public static final class Keyframes {
        public final String name;
        public final KeyframeStop[] stops;

        Keyframes(String name, KeyframeStop[] stops) {
            this.name = name;
            this.stops = stops;
        }
    }

    public final int version, flags;
    public final long keyframesCount;
    public final List<String> strings;
    public final List<Rule> rules;
    public final List<Keyframes> keyframes;
    public final Map<String, PropertyRegistration> properties;
    public final int byteLength;

    LpCssStylesheet(int version, int flags, long keyframesCount, List<String> strings, List<Rule> rules,
            List<Keyframes> keyframes, int len) {
        this(version, flags, keyframesCount, strings, rules, keyframes, Collections.<String, PropertyRegistration>emptyMap(), len);
    }

    LpCssStylesheet(int version, int flags, long keyframesCount, List<String> strings, List<Rule> rules,
            List<Keyframes> keyframes, Map<String, PropertyRegistration> properties, int len) {
        this.version = version;
        this.flags = flags;
        this.keyframesCount = keyframesCount;
        this.strings = Collections.unmodifiableList(strings);
        this.rules = Collections.unmodifiableList(rules);
        this.keyframes = Collections.unmodifiableList(keyframes);
        this.properties = properties == null || properties.isEmpty()
                ? Collections.<String, PropertyRegistration>emptyMap()
                : Collections.unmodifiableMap(properties);
        this.byteLength = len;
    }

    /** Lookup {@code @keyframes} by name (last definition in cascade order wins), or null. */
    public Keyframes keyframes(String name) {
        for (int i = keyframes.size() - 1; i >= 0; i--) {
            Keyframes kf = keyframes.get(i);
            if (kf.name.equals(name)) return kf;
        }
        return null;
    }

    /** An empty stylesheet (UA defaults only). */
    public static LpCssStylesheet empty() {
        return new LpCssStylesheet(VERSION, 0, 0, new ArrayList<String>(), new ArrayList<Rule>(), new ArrayList<Keyframes>(), 0);
    }

    /** Compiles raw CSS stylesheet text into a runtime {@link LpCssStylesheet}. */
    public static LpCssStylesheet compileCss(String cssSource) {
        return CssStylesheetCompiler.compile(cssSource);
    }

    private static final class Reader {
        final byte[] b;
        int off;

        Reader(byte[] b) { this.b = b; }

        void need(int n, String what) throws FormatException {
            if (n < 0 || b.length - off < n) throw new FormatException("truncated " + what, off);
        }

        int u8(String what) throws FormatException {
            need(1, what);
            return b[off++] & 0xff;
        }

        int u16(String what) throws FormatException {
            need(2, what);
            int v = (b[off] & 0xff) | ((b[off + 1] & 0xff) << 8);
            off += 2;
            return v;
        }

        long u32(String what) throws FormatException {
            need(4, what);
            long v = (b[off] & 0xffL) | ((b[off + 1] & 0xffL) << 8) | ((b[off + 2] & 0xffL) << 16) | ((b[off + 3] & 0xffL) << 24);
            off += 4;
            return v;
        }

        float f32(String what) throws FormatException { return Float.intBitsToFloat((int) u32(what)); }
    }

    private static String utf8(byte[] b, int off, int len, int at) throws FormatException {
        CharsetDecoder d = StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT);
        try {
            return d.decode(ByteBuffer.wrap(b, off, len)).toString();
        } catch (CharacterCodingException e) {
            throw new FormatException("malformed UTF-8 string", at);
        }
    }

    public static LpCssStylesheet parse(byte[] bytes) throws FormatException {
        Reader r = new Reader(bytes);
        if (bytes.length < HEADER_BYTES) throw new FormatException("truncated header", 0);
        long magic = r.u32("magic");
        if (magic != (MAGIC & 0xffffffffL)) throw new FormatException("bad magic", 0);
        int version = r.u16("version");
        if (version != VERSION) throw new FormatException("unsupported version " + version, 4);
        int flags = r.u16("flags");
        if ((flags & ~(63 | 128 | 256)) != 0) throw new FormatException("non-zero header flags " + flags, 6);
        long stringCount = r.u32("stringCount");
        long ruleCount = r.u32("ruleCount");
        long keyframes = r.u32("keyframesCount");
        long reserved = r.u32("reserved");
        if ((flags & 1) == 0 && reserved != 0) throw new FormatException("non-zero reserved header word", 20);
        // Each string costs >= 2 bytes and each rule >= 27 bytes; each keyframes entry >= 12 bytes.
        if (stringCount * 2 > bytes.length - HEADER_BYTES) throw new FormatException("impossible stringCount", 8);
        List<String> strings = new ArrayList<String>((int) stringCount);
        for (long i = 0; i < stringCount; i++) {
            int at = r.off;
            int len = r.u16("string length");
            r.need(len, "string bytes");
            strings.add(utf8(bytes, r.off, len, at));
            r.off += len;
        }
        // Smallest rule: 2+4+4+1+4+4+1 header, one 5-byte compound (no classes/attrs), declCount u16 = 27 bytes.
        if (ruleCount * 27 > bytes.length - r.off) throw new FormatException("impossible ruleCount", 12);
        List<Rule> rules = new ArrayList<Rule>((int) ruleCount);
        long lastOrder = -1;
        for (int i = 0; i < ruleCount; i++) {
            int at = r.off;
            int layer = r.u16("layerOrder");
            long source = r.u32("sourceOrder");
            if (source >= ruleCount) throw new FormatException("sourceOrder " + source + " >= ruleCount", at + 2);
            if (source < lastOrder) throw new FormatException("rule table not sorted by sourceOrder", at + 2);
            lastOrder = source;
            long spec = r.u32("specificity");
            int media = r.u8("mediaFlags");
            if ((media & ~0x1f) != 0) throw new FormatException("unknown mediaFlags bits " + media, r.off - 1);
            float minW = r.f32("minWidthPx");
            float maxW = r.f32("maxWidthPx");
            if (((media & MEDIA_MIN_WIDTH) != 0 && Float.isNaN(minW)) || ((media & MEDIA_MAX_WIDTH) != 0 && Float.isNaN(maxW)))
                throw new FormatException("NaN media width", r.off - 8);
            int chainLen=r.u8("chainLen");
            if(chainLen<1) throw new FormatException("empty selector chain",r.off-1);
            Compound[] chain=readChain(r,strings,flags,chainLen,new int[]{0},0,false,false);
            int declCount = r.u16("declCount");
            Declaration[] decls = new Declaration[declCount];
            for (int k = 0; k < declCount; k++) {
                String prop = str(strings, r.u32("propNameIdx"), r.off - 4);
                String raw = str(strings, r.u32("rawValIdx"), r.off - 4);
                int imp = r.u8("important");
                if (imp > 1) throw new FormatException("important must be 0 or 1", r.off - 1);
                if (prop.isEmpty()) throw new FormatException("empty property name", r.off - 9);
                decls[k] = new Declaration(prop, raw, imp == 1, k);
            }
            rules.add(new Rule(i, layer, source, spec, media, minW, maxW, chain, decls));
        }
        if (keyframes * 12 > bytes.length - r.off) throw new FormatException("impossible keyframesCount", 16);
        List<Keyframes> kfList = new ArrayList<Keyframes>((int) keyframes);
        for (long i = 0; i < keyframes; i++) {
            String name = str(strings, r.u32("keyframesNameIdx"), r.off - 4);
            if (name.isEmpty()) throw new FormatException("empty keyframes name", r.off - 4);
            int stopCount = r.u16("stopCount");
            if (stopCount < 1) throw new FormatException("empty @keyframes", r.off - 2);
            KeyframeStop[] stops = new KeyframeStop[stopCount];
            float prevOff = -1f;
            for (int s = 0; s < stopCount; s++) {
                float stopOff = r.f32("stopOffset");
                if (Float.isNaN(stopOff) || stopOff < 0f || stopOff > 1f || stopOff < prevOff)
                    throw new FormatException("bad keyframe stop offset " + stopOff, r.off - 4);
                prevOff = stopOff;
                int declCount = r.u16("stopDeclCount");
                Declaration[] decls = new Declaration[declCount];
                for (int k = 0; k < declCount; k++) {
                    String prop = str(strings, r.u32("propNameIdx"), r.off - 4);
                    String raw = str(strings, r.u32("rawValIdx"), r.off - 4);
                    int imp = r.u8("important");
                    if (imp > 1) throw new FormatException("important must be 0 or 1", r.off - 1);
                    if (prop.isEmpty()) throw new FormatException("empty property name", r.off - 9);
                    decls[k] = new Declaration(prop, raw, imp == 1, k);
                }
                stops[s] = new KeyframeStop(stopOff, decls);
            }
            kfList.add(new Keyframes(name, stops));
        }
        long registrationCount = (flags & 1) != 0 ? reserved : 0;
        if (registrationCount * 13 > bytes.length - r.off)
            throw new FormatException("impossible registrationCount", 20);
        Map<String, PropertyRegistration> registrations = new java.util.LinkedHashMap<String, PropertyRegistration>();
        for (long i = 0; i < registrationCount; i++) {
            String name = str(strings, r.u32("registrationNameIdx"), r.off - 4);
            String syntax = str(strings, r.u32("registrationSyntaxIdx"), r.off - 4);
            int inherits = r.u8("registrationInherits");
            long initialIdx = r.u32("registrationInitialIdx");
            String initial = initialIdx == 0xffffffffL ? null : str(strings, initialIdx, r.off - 4);
            if (!name.startsWith("--") || name.length() < 3 || syntax.isEmpty() || inherits > 1 ||
                    (!"*".equals(syntax) && initial == null))
                throw new FormatException("invalid property registration", r.off - 13);
            registrations.put(name, new PropertyRegistration(name, syntax, inherits == 1, initial));
        }
        if ((flags & 2) != 0) {
            if ((long) rules.size() * 4 > bytes.length - r.off) throw new FormatException("truncated media requirement vector", r.off);
            for (int i = 0; i < rules.size(); i++) {
                long mask = r.u32("mediaRequirements");
                if ((mask & ~0x3fffL) != 0) throw new FormatException("unknown media requirement bits", r.off - 4);
                Rule old = rules.get(i);
                rules.set(i, new Rule(old.index, old.layerOrder, old.sourceOrder, old.specificity, old.mediaFlags,
                        old.minWidth, old.maxWidth, old.mediaPredicate, old.chain, old.declarations, (int) mask));
            }
        }
        if ((flags & 16) != 0) {
            for (int i = 0; i < rules.size(); i++) {
                int count = r.u16("supportsCount");
                if (count > 256) throw new FormatException("supports instruction limit", r.off - 2);
                List<CssSupports.Instruction> code = new ArrayList<CssSupports.Instruction>();
                for (int k = 0; k < count; k++) {
                    int opcode = r.u8("supportsOpcode");
                    String property = null, value = null;
                    if (opcode == 1 || opcode == 5 || opcode == 6) property = str(strings, r.u32("supportsPropertyOrRawIdx"), r.off - 4);
                    if (opcode == 1) value = str(strings, r.u32("supportsValueIdx"), r.off - 4);
                    code.add(new CssSupports.Instruction(opcode, property, value));
                }
                CssSupports.Program program;
                try { program = new CssSupports.Program(code); }
                catch (IllegalArgumentException ex) { throw new FormatException(ex.getMessage(), r.off); }
                Rule old = rules.get(i);
                rules.set(i, new Rule(old.index, old.layerOrder, old.sourceOrder, old.specificity, old.mediaFlags,
                        old.minWidth, old.maxWidth, old.mediaPredicate, old.chain, old.declarations, old.mediaRequirements, program));
            }
        }
        if ((flags & 128) != 0) {
            if ((flags & 1) == 0 || registrationCount == 0) throw new FormatException("registration descriptors require registrations", 6);
            for (long i = 0; i < registrationCount; i++) {
                int count = r.u16("descriptorCount");
                if (count == 0xffff) continue;
                for (int j = 0; j < count; j++) {
                    String prop = str(strings, r.u32("descriptorPropIdx"), r.off - 4);
                    str(strings, r.u32("descriptorValIdx"), r.off - 4);
                    int imp = r.u8("descriptorImportant");
                    if (prop.isEmpty() || imp > 1) throw new FormatException("invalid registration descriptor", r.off - 9);
                }
            }
        }
        if (r.off != bytes.length) throw new FormatException("trailing bytes after rule table", r.off);
        return new LpCssStylesheet(version, flags, keyframes, strings, rules, kfList, registrations, bytes.length);
    }

    private static Compound[] readChain(Reader r, List<String> strings, int flags, int chainLen, int[] budget, int depth, boolean inHas, boolean argument) throws FormatException {
        Compound[] chain = new Compound[chainLen];
            for (int c = 0; c < chainLen; c++) {
                if (++budget[0]>4096) throw new FormatException("selector compound budget",r.off);
                int cat = r.off;
                int comb = r.u8("combinator");
                if (c == 0 ? comb != COMB_TARGET : (comb < COMB_DESCENDANT || comb > ((flags & 36) != 0 ? COMB_SUBSEQUENT_SIBLING : COMB_CHILD)))
                    throw new FormatException("bad combinatorToRight " + comb + " for chain[" + c + "]", cat);
                int tag = r.u8("tagMatch");
                if (!TagKind.isValidMatch(tag)) throw new FormatException("bad tagMatch " + tag, cat + 1);
                int pseudo = r.u8("pseudoFlags");
                if ((pseudo & StyledNode.PLACEHOLDER) != 0 && (flags & 8) == 0) throw new FormatException("placeholder requires header flag 8",cat+2);
                if ((pseudo & ~0x7f) != 0) throw new FormatException("unknown pseudoFlags bits " + pseudo, cat + 2);
                if (Integer.bitCount(pseudo & 0x70) > 1) throw new FormatException("conflicting pseudo-element bits " + pseudo, cat + 2);
                if ((argument || c > 0) && (pseudo & 0x70) != 0) throw new FormatException("pseudo-element on ancestor compound", cat + 2);
                int classCount = r.u8("classCount");
                String[] classes = new String[classCount];
                for (int k = 0; k < classCount; k++) classes[k] = str(strings, r.u32("classStrIdx"), r.off - 4);
                int attrCount = r.u8("attrCount");
                AttrMatcher[] attrs = new AttrMatcher[attrCount];
                for (int k = 0; k < attrCount; k++) {
                    String name = str(strings, r.u32("attrNameIdx"), r.off - 4);
                    int op = r.u8("attrOp");
                    long valIdx = r.u32("attrValIdx");
                    int af=(flags&32)!=0 ? r.u8("attrFlags") : 0;
                    int ns=(flags&32)!=0 ? r.u8("attrNamespace") : 0;
                    if (name.isEmpty() || af>2 || ns>1 || op> ((flags&32)!=0?6:1) || (op==0 && (valIdx!=0 || af!=0)))
                        throw new FormatException("invalid attribute matcher",r.off);
                    attrs[k]=new AttrMatcher(name,op,op==0?null:str(strings,valIdx,r.off),af,ns);
                }
                StructuralTest[] tests=EMPTY_STRUCTURAL_TESTS;
                if ((flags & 4) != 0) {
                    int count=r.u8("structuralTestCount"); tests=new StructuralTest[count];
                    for(int k=0;k<count;k++) {
                        int kind=r.u8("structuralKind"), negated=r.u8("structuralNegated");
                        int a=(int)r.u32("structuralA"), b=(int)r.u32("structuralB");
                        if(kind<1 || kind>6 || negated>1 || ((kind==3 || kind==6) && (a!=0 || b!=0)))
                            throw new FormatException("invalid structural test",r.off-10);
                        tests[k]=new StructuralTest(kind,negated==1,a,b);
                    }
                }
                PseudoFunc[] funcs=EMPTY_PSEUDO_FUNCS;
                if ((flags&32)!=0) {
                    int count=r.u8("predicateCount");
                    if(count>32 || (count>0 && depth>=16)) throw new FormatException("selector predicate limit",r.off-1);
                    funcs=new PseudoFunc[count];
                    for(int k=0;k<count;k++) {
                        int kind=r.u8("predicateKind"), branches=r.u8("branchCount");
                        if(kind<1 || kind>4 || branches>64 || (branches==0 && kind>=3) || (kind==4 && inHas))
                            throw new FormatException("invalid selector predicate",r.off-2);
                        Compound[][] absolute=kind==4?null:new Compound[branches][];
                        RelativeSelector[] relative=kind==4?new RelativeSelector[branches]:null;
                        for(int b=0;b<branches;b++) {
                            int leading=r.u8("branchLeading"), len=r.u8("branchChainLen");
                            if(len==0 || (kind==4 ? leading<1 || leading>4 : leading!=0)) throw new FormatException("invalid selector branch",r.off-2);
                            Compound[] branch=readChain(r,strings,flags,len,budget,depth+1,inHas || kind==4,true);
                            if(kind==4) {
                                int[] combs=new int[len]; Compound[] ltr=new Compound[len];
                                for(int q=0;q<len;q++) { ltr[q]=branch[len-1-q];combs[q]=q==0?leading:branch[len-q].combinatorToRight; }
                                relative[b]=new RelativeSelector(combs,ltr);
                            } else absolute[b]=branch;
                        }
                        funcs[k]=new PseudoFunc(kind,absolute,relative);
                    }
                }
                chain[c] = new Compound(comb, tag, pseudo, null, classes, attrs, funcs, tests);
            }
        return chain;
    }

    private static String str(List<String> strings, long idx, int at) throws FormatException {
        if (idx < 0 || idx >= strings.size()) throw new FormatException("string index " + idx + " out of range", at);
        return strings.get((int) idx);
    }

    /** Distinct declared layer orders (excluding unlayered), ascending. */
    public List<Integer> layerOrders() {
        List<Integer> out = new ArrayList<Integer>();
        for (Rule r : rules) if (!r.unlayered() && !out.contains(r.layerOrder)) out.add(r.layerOrder);
        Collections.sort(out);
        return out;
    }
}
