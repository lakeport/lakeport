package dev.lakeport.runtime.oracle;

import dev.lakeport.runtime.css.CssParse;
import dev.lakeport.runtime.css.ComputedStyle;
import dev.lakeport.runtime.css.CssCascadeResolver;
import dev.lakeport.runtime.css.OracleCssParse;
import dev.lakeport.runtime.css.LpCssStylesheet;
import dev.lakeport.runtime.css.StyledNode;
import dev.lakeport.runtime.css.TagKind;
import dev.lakeport.runtime.css.ViewportContext;
import dev.lakeport.runtime.layout.FlexGridLayoutEngine;
import dev.lakeport.runtime.layout.LayoutNode;
import dev.lakeport.runtime.layout.TextMeasurer;
import dev.lakeport.runtime.ui.SvgModel;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Headless cross-platform CSS Cascade & Layout Oracle CLI (`engine = "android-java"`).
 *
 * <p>Zero third-party dependencies, zero {@code android.*} imports, and zero direct bytecode references to
 * {@code java.awt.*} (uses direct {@link ByteBuffer}
 * OpenType {@code head}/{@code hhea}/{@code OS/2}/{@code cmap}/{@code hmtx} table parsing so Android minSdk 24
 * {@code d8} and {@code api_check.py} pass cleanly).
 */
public final class LayoutOracleMain {
    private LayoutOracleMain() {}


    public static void main(String[] args) throws Exception {
        System.setProperty("java.awt.headless", "true");
        String inPath = null;
        String outPath = null;
        String cliFontsDir = null;
        List<String> positional = new ArrayList<String>();

        for (int i = 0; i < args.length; i++) {
            String a = args[i];
            if (("--batch".equals(a) || "--in".equals(a)) && i + 1 < args.length) {
                inPath = args[++i];
            } else if ("--out".equals(a) && i + 1 < args.length) {
                outPath = args[++i];
            } else if ("--fonts-dir".equals(a) && i + 1 < args.length) {
                cliFontsDir = args[++i];
            } else if (!a.startsWith("-")) {
                positional.add(a);
            } else {
                throw new IllegalArgumentException("Unknown or incomplete argument: " + a);
            }
        }
        if (inPath == null && positional.size() >= 1) inPath = positional.get(0);
        if (outPath == null && positional.size() >= 2) outPath = positional.get(1);
        if (inPath == null || outPath == null) {
            throw new IllegalArgumentException(
                    "Usage: LayoutOracleMain --batch <in.json> --out <out.json> [--fonts-dir <dir>]");
        }

        File inFile = new File(inPath).getAbsoluteFile();
        String jsonText = new String(readFileBytes(inFile), StandardCharsets.UTF_8);
        String outJson = runBatchJson(jsonText, cliFontsDir, inFile.getParentFile());
        File outFile = new File(outPath);
        File parent = outFile.getParentFile();
        if (parent != null && !parent.exists()) {
            parent.mkdirs();
        }
        writeFileBytes(outFile, outJson.getBytes(StandardCharsets.UTF_8));
    }

    /** Executes an entire batch JSON string and returns the serialized output JSON string. */
    public static String runBatchJson(String inputJson, String overrideFontsDir) throws IOException {
        return runBatchJson(inputJson, overrideFontsDir, new File("."));
    }

    /** Executes an entire batch JSON string resolving relative paths against {@code baseDir}. */
    @SuppressWarnings("unchecked")
    public static String runBatchJson(String inputJson, String overrideFontsDir, File baseDir) throws IOException {
        File effectiveBaseDir = baseDir != null ? baseDir : new File(".");
        Map<String, Object> rootObj = (Map<String, Object>) Json.parse(inputJson);
        if (overrideFontsDir == null && rootObj.containsKey("fontsDir") && !(rootObj.get("fontsDir") instanceof String))
            throw new IOException("Batch fontsDir must be a nonempty directory path string");
        String fontsDirStr = overrideFontsDir != null ? overrideFontsDir : optString(rootObj, "fontsDir", null);
        File fontsDir = resolveFontsDirectory(effectiveBaseDir, fontsDirStr);
        OracleFontMeasurer measurer = new OracleFontMeasurer(fontsDir);

        List<Object> cases = optList(rootObj, "cases");
        Map<String, CssCascadeResolver> resolverCache = new HashMap<String, CssCascadeResolver>();
        Map<String, Object> resultsObj = new LinkedHashMap<String, Object>();

        for (int i = 0; i < cases.size(); i++) {
            Map<String, Object> caseObj = (Map<String, Object>) cases.get(i);
            String caseId = optString(caseObj, "id", "case-" + i);
            String lpcssPath = optString(caseObj, "lpcssPath",
                    optString(caseObj, "lpcssFile", optString(caseObj, "stylesheetPath", null)));
            String rawCss = optNullableString(caseObj, "css");
            String cssFile = optString(caseObj, "cssFile", null);

            Map<String, Object> vpObj = optMap(caseObj, "viewport");
            float defVw = vpObj != null ? optFloat(vpObj, "width", 800f) : 800f;
            float defVh = vpObj != null ? optFloat(vpObj, "height", 600f) : 600f;
            boolean defDark = vpObj != null && optBoolean(vpObj, "dark", false);
            float vw = optFloat(caseObj, "viewportWidth", defVw);
            float vh = optFloat(caseObj, "viewportHeight", defVh);
            boolean dark = optBoolean(caseObj, "darkMode", defDark);

            CssCascadeResolver resolver;
            if (lpcssPath != null && !lpcssPath.trim().isEmpty()) {
                File f = resolveFile(effectiveBaseDir, lpcssPath.trim());
                String cacheKey = "lpcss:" + f.getPath();
                resolver = resolverCache.get(cacheKey);
                if (resolver == null) {
                    try {
                        LpCssStylesheet sheet = LpCssStylesheet.parse(readFileBytes(f));
                        resolver = new CssCascadeResolver(sheet);
                    } catch (LpCssStylesheet.FormatException e) {
                        throw new IOException("Invalid .lpcss at " + f + ": " + e.getMessage(), e);
                    }
                    resolverCache.put(cacheKey, resolver);
                }
            } else if (rawCss != null && !rawCss.trim().isEmpty()) {
                String cacheKey = "inline:" + rawCss;
                resolver = resolverCache.get(cacheKey);
                if (resolver == null) {
                    try {
                        LpCssStylesheet sheet = OracleCssCompiler.compileStylesheet(rawCss);
                        resolver = new CssCascadeResolver(sheet);
                    } catch (LpCssStylesheet.FormatException e) {
                        throw new IOException("Failed to compile inline CSS for " + caseId + ": " + e.getMessage(), e);
                    }
                    resolverCache.put(cacheKey, resolver);
                }
            } else if (cssFile != null && !cssFile.trim().isEmpty()) {
                File f = resolveFile(effectiveBaseDir, cssFile.trim());
                String cacheKey = "cssFile:" + f.getPath();
                resolver = resolverCache.get(cacheKey);
                if (resolver == null) {
                    try {
                        byte[] fileBytes = readFileBytes(f);
                        LpCssStylesheet sheet;
                        if (f.getName().endsWith(".lpcss")) {
                            sheet = LpCssStylesheet.parse(fileBytes);
                        } else {
                            sheet = OracleCssCompiler.compileStylesheet(new String(fileBytes, StandardCharsets.UTF_8));
                        }
                        resolver = new CssCascadeResolver(sheet);
                    } catch (LpCssStylesheet.FormatException e) {
                        throw new IOException("Failed to load stylesheet " + f + ": " + e.getMessage(), e);
                    }
                    resolverCache.put(cacheKey, resolver);
                }
            } else {
                resolver = resolverCache.get("");
                if (resolver == null) {
                    resolver = new CssCascadeResolver(LpCssStylesheet.empty());
                    resolverCache.put("", resolver);
                }
            }

            Map<String, Object> rootNodeJson = optMap(caseObj, "root");
            Map<String, Object> nodesOut = new LinkedHashMap<String, Object>();
            if (rootNodeJson != null) {
                ViewportContext vp = new ViewportContext(vw, vh, 1f, dark, 1f);
                List<OracleNode> namedNodes = new ArrayList<OracleNode>();
                long[] idSeq = {1L};
                OracleNode parsedRoot = buildTree(rootNodeJson, null, idSeq, namedNodes);
                OracleNode docRoot;
                if (parsedRoot.tagKind == TagKind.DOCUMENT) {
                    docRoot = parsedRoot;
                } else if (parsedRoot.tagKind == TagKind.BODY) {
                    docRoot = OracleNode.syntheticDocument(idSeq[0]++);
                    parsedRoot.parent = docRoot;
                    docRoot.domChildren.add(parsedRoot);
                } else {
                    docRoot = OracleNode.syntheticDocument(idSeq[0]++);
                    OracleNode bodyNode = OracleNode.syntheticBody(idSeq[0]++);
                    bodyNode.parent = docRoot;
                    docRoot.domChildren.add(bodyNode);
                    parsedRoot.parent = bodyNode;
                    bodyNode.domChildren.add(parsedRoot);
                }

                computeStyles(docRoot, null, resolver, vp, idSeq);
                FlexGridLayoutEngine engine = new FlexGridLayoutEngine(measurer);
                engine.layout(docRoot.layout, vw, vh);

                Map<OracleNode, float[]> visualOffsets = new HashMap<OracleNode, float[]>();
                Map<LayoutNode, OracleNode> byLayout = new HashMap<LayoutNode, OracleNode>();
                indexLayout(docRoot, byLayout);
                accumulateVisual(docRoot, IDENTITY, vw, vh, byLayout, visualOffsets);

                for (OracleNode node : namedNodes) {
                    nodesOut.put(node.nodeId, serializeNodeMetrics(node, vw, vh, visualOffsets.get(node)));
                }
            }

            Map<String, Object> caseResult = new LinkedHashMap<String, Object>();
            caseResult.put("nodes", nodesOut);
            resultsObj.put(caseId, caseResult);
        }

        Map<String, Object> outRoot = new LinkedHashMap<String, Object>();
        outRoot.put("engine", "android-java");
        // Bind this measurement to the exact input bytes, including for file-backed batches.
        try {
            byte[] digest = java.security.MessageDigest.getInstance("SHA-256")
                    .digest(inputJson.getBytes(StandardCharsets.UTF_8));
            StringBuilder hex = new StringBuilder();
            for (byte b : digest) hex.append(String.format(java.util.Locale.ROOT, "%02x", b & 255));
            outRoot.put("suiteSha256", hex.toString());
        } catch (java.security.NoSuchAlgorithmException e) {
            throw new IllegalStateException("SHA-256 unavailable", e);
        }
        outRoot.put("fonts", measurer.inventory());
        outRoot.put("fontMeasurement", "OpenType cmap/hmtx advances; no shaping or ambient font fallback");
        outRoot.put("results", resultsObj);
        return Json.stringify(outRoot, true);
    }

    static File resolveFontsDirectory(File base, String explicit) throws IOException {
        if (explicit != null) {
            if (explicit.trim().isEmpty()) throw new IOException("Explicit fonts directory is empty");
            return validateFontsDirectory(resolveFile(base, explicit.trim()));
        }
        for (File ancestor = base.getCanonicalFile(); ancestor != null; ancestor = ancestor.getParentFile()) {
            File candidate = new File(ancestor, "packages/lakeport-style/fonts");
            if (candidate.exists()) return validateFontsDirectory(candidate);
        }
        throw new IOException("Pinned fonts not found above " + base.getCanonicalPath()
                + "; provide --fonts-dir or batch fontsDir");
    }

    private static File validateFontsDirectory(File directory) throws IOException {
        File canonical = directory.getCanonicalFile();
        if (!canonical.isDirectory() || !canonical.canRead())
            throw new IOException("Unreadable fonts directory: " + canonical);
        File[] files = canonical.listFiles();
        boolean hasFont = false;
        if (files != null) for (File file : files)
            if (file.isFile() && file.getName().endsWith(".ttf")) hasFont = true;
        if (!hasFont) throw new IOException("Fonts directory has no .ttf files: " + canonical);
        return canonical;
    }

    private static File resolveFile(File baseDir, String pathStr) {
        File f = new File(pathStr);
        return f.isAbsolute() ? f : new File(baseDir, pathStr);
    }

    /* ====================================================================== Tree & Style Construction */

    static final class OracleNode implements StyledNode {
        final long internalId;
        final String nodeId; // non-empty JSON "id", or null
        final int tagKind;
        final OracleNode pseudoHost;
        final int pseudoElementBit;
        final List<String> classes;
        final Map<String, String> attrs;
        final List<String[]> inlineVars;
        final String inlineStyleAttr;
        final String text;
        final String placeholder;
        final boolean multiline;
        final int pseudoFlags;

        OracleNode parent;
        final List<OracleNode> domChildren = new ArrayList<OracleNode>();
        final List<OracleNode> activeChildren = new ArrayList<OracleNode>();
        ComputedStyle computed;
        final LayoutNode layout;
        /** Programmatic scroll offsets from the batch JSON ("scrollTop" / "scrollLeft"), applied when scrollable. */
        float scrollTop, scrollLeft;

        OracleNode(long internalId, String nodeId, int tagKind, int layoutKind,
                OracleNode pseudoHost, int pseudoElementBit,
                List<String> classes, Map<String, String> attrs, List<String[]> inlineVars,
                String inlineStyleAttr, String text, String placeholder, boolean multiline, int pseudoFlags) {
            this.internalId = internalId;
            this.nodeId = nodeId;
            this.tagKind = tagKind;
            this.pseudoHost = pseudoHost;
            this.pseudoElementBit = pseudoElementBit;
            this.classes = classes;
            this.attrs = attrs;
            this.inlineVars = inlineVars;
            this.inlineStyleAttr = inlineStyleAttr;
            this.text = text;
            this.placeholder = placeholder;
            this.multiline = multiline;
            this.pseudoFlags = pseudoFlags;
            this.layout = new LayoutNode(internalId, layoutKind);
            if (text != null && (layoutKind == LayoutNode.TEXT || layoutKind == LayoutNode.BUTTON || layoutKind == LayoutNode.INPUT)) {
                this.layout.text = text;
            }
            if (placeholder != null && layoutKind == LayoutNode.INPUT) {
                this.layout.placeholder = placeholder;
            }
            this.layout.multiline = multiline;
        }

        static OracleNode syntheticDocument(long internalId) {
            return new OracleNode(internalId, null, TagKind.DOCUMENT, LayoutNode.BOX,
                    null, 0, Collections.<String>emptyList(), Collections.<String, String>emptyMap(),
                    Collections.<String[]>emptyList(), null, null, null, false, 0);
        }

        static OracleNode syntheticBody(long internalId) {
            return new OracleNode(internalId, null, TagKind.BODY, LayoutNode.BOX,
                    null, 0, Collections.<String>emptyList(), Collections.<String, String>emptyMap(),
                    Collections.<String[]>emptyList(), null, null, null, false, 0);
        }

        static OracleNode rawTextLeaf(long internalId, OracleNode parent, String textContent) {
            OracleNode leaf = new OracleNode(internalId, null, TagKind.RAW_TEXT, LayoutNode.TEXT,
                    null, 0, Collections.<String>emptyList(), Collections.<String, String>emptyMap(),
                    Collections.<String[]>emptyList(), null, textContent, null, false, 0);
            leaf.parent = parent;
            return leaf;
        }

        @Override
        public int tagKind() {
            return pseudoHost != null ? pseudoHost.tagKind() : tagKind;
        }

        @Override
        public StyledNode styleParent() {
            return pseudoHost != null ? pseudoHost.parent : parent;
        }

        @Override
        public List<? extends StyledNode> styleChildren() {
            return pseudoHost != null ? Collections.<OracleNode>emptyList() : domChildren;
        }

        @Override
        public String elementId() {
            return pseudoHost != null ? pseudoHost.elementId() : nodeId;
        }

        @Override
        public boolean hasClass(String name) {
            if (pseudoHost != null) return pseudoHost.hasClass(name);
            return classes.contains(name);
        }

        @Override
        public List<String> classList() {
            return pseudoHost != null ? pseudoHost.classList() : classes;
        }

        @Override
        public String dataAttr(String name) {
            if (pseudoHost != null) return pseudoHost.dataAttr(name);
            if (name == null) return null;
            String v = attrs.get(name);
            if (v != null) return v;
            if (name.startsWith("data-")) {
                return attrs.get(name.substring(5));
            }
            return attrs.get("data-" + name);
        }

        @Override
        public int pseudoState() {
            if (pseudoHost != null) {
                return (pseudoHost.pseudoState() & PSEUDO_CLASS_MASK) | pseudoElementBit;
            }
            return pseudoFlags;
        }

        @Override
        public List<String[]> inlineCustomProperties() {
            if (pseudoHost != null) return null;
            return inlineVars.isEmpty() ? null : inlineVars;
        }
    }

    static int mapTagKind(String rawTag, boolean hasExplicitTag, String text) {
        if (!hasExplicitTag && text != null) {
            return TagKind.RAW_TEXT;
        }
        String t = rawTag == null ? "div" : CssParse.lower(rawTag.trim());
        switch (t) {
            case "document":
            case "#document":
            case "html":
            case ":root":
                return TagKind.DOCUMENT;
            case "body":
                return TagKind.BODY;
            case "#text":
            case "text":
                return TagKind.RAW_TEXT;
            case "div":
                return TagKind.DIV;
            case "span":
                return TagKind.SPAN;
            case "header":
                return TagKind.HEADER;
            case "section":
                return TagKind.SECTION;
            case "main":
                return TagKind.MAIN;
            case "aside":
                return TagKind.ASIDE;
            case "footer":
                return TagKind.FOOTER;
            case "nav":
                return TagKind.NAV;
            case "h1":
                return TagKind.H1;
            case "h2":
                return TagKind.H2;
            case "h3":
                return TagKind.H3;
            case "p":
                return TagKind.P;
            case "button":
                return TagKind.BUTTON;
            case "input":
                return TagKind.INPUT;
            case "textarea":
                return TagKind.TEXTAREA;
            case "a":
            case "label":
            case "strong":
            case "em":
            case "b":
            case "i":
            case "code":
            case "small":
                return TagKind.SPAN;
            default:
                return TagKind.DIV;
        }
    }

    @SuppressWarnings("unchecked")
    private static OracleNode buildTree(Map<String, Object> json, OracleNode parent,
            long[] idSeq, List<OracleNode> namedNodes) {
        String rawId = optString(json, "id", null);
        String nodeId = (rawId != null && !rawId.isEmpty()) ? rawId : null;
        boolean hasTag = json.containsKey("tag") && json.get("tag") != null;
        String rawTag = optString(json, "tag", null);
        String text = optNullableString(json, "text");
        String placeholder = optNullableString(json, "placeholder");
        int tagKind = mapTagKind(rawTag, hasTag, text);

        List<String> classes = new ArrayList<String>();
        List<Object> rawClasses = optList(json, "classes");
        for (Object c : rawClasses) {
            if (c != null) {
                String cs = String.valueOf(c).trim();
                if (!cs.isEmpty() && !classes.contains(cs)) classes.add(cs);
            }
        }
        String classNameStr = optString(json, "className", null);
        if (classNameStr != null && !classNameStr.trim().isEmpty()) {
            for (String tok : classNameStr.trim().split("[ \\t\\n\\r\\f]+")) {
                if (!tok.isEmpty() && !classes.contains(tok)) classes.add(tok);
            }
        }

        Map<String, String> attrs = new HashMap<String, String>();
        Map<String, Object> rawAttrs = optMap(json, "attrs");
        int pseudoFlags = 0;
        if (rawAttrs != null) {
            for (Map.Entry<String, Object> e : rawAttrs.entrySet()) {
                String k = e.getKey();
                if (k == null || k.isEmpty() || e.getValue() == null) continue;
                String val = String.valueOf(e.getValue());
                attrs.put(k, val);
                if (k.startsWith("data-") && k.length() > 5) {
                    String stripped = k.substring(5);
                    if (!attrs.containsKey(stripped)) attrs.put(stripped, val);
                }
                if (("disabled".equalsIgnoreCase(k) || "data-disabled".equalsIgnoreCase(k))
                        && !"false".equalsIgnoreCase(val)) {
                    pseudoFlags |= StyledNode.DISABLED;
                }
            }
        }
        List<Object> rawPseudos = optList(json, "pseudo");
        for (Object pObj : rawPseudos) {
            if (pObj == null) continue;
            String ps = CssParse.lower(String.valueOf(pObj).trim());
            if ("hover".equals(ps)) pseudoFlags |= StyledNode.HOVER;
            else if ("focus".equals(ps) || "focus-visible".equals(ps)) pseudoFlags |= StyledNode.FOCUS;
            else if ("active".equals(ps)) pseudoFlags |= StyledNode.ACTIVE;
            else if ("disabled".equals(ps)) pseudoFlags |= StyledNode.DISABLED;
        }
        if (optBoolean(json, "disabled", false)) pseudoFlags |= StyledNode.DISABLED;
        if (optBoolean(json, "hover", false)) pseudoFlags |= StyledNode.HOVER;
        if (optBoolean(json, "focus", false)) pseudoFlags |= StyledNode.FOCUS;
        if (optBoolean(json, "active", false)) pseudoFlags |= StyledNode.ACTIVE;

        Map<String, String> mergedVars = new LinkedHashMap<String, String>();
        Map<String, Object> altVars = optMap(json, "vars");
        if (altVars != null) {
            for (Map.Entry<String, Object> e : altVars.entrySet()) {
                String k = e.getKey();
                if (k == null || k.trim().isEmpty() || e.getValue() == null) continue;
                String name = k.trim();
                if (!name.startsWith("--")) name = "--" + name;
                mergedVars.put(name, String.valueOf(e.getValue()));
            }
        }
        Map<String, Object> rawVars = optMap(json, "styleVars");
        if (rawVars != null) {
            for (Map.Entry<String, Object> e : rawVars.entrySet()) {
                String k = e.getKey();
                if (k == null || k.trim().isEmpty() || e.getValue() == null) continue;
                String name = k.trim();
                if (!name.startsWith("--")) name = "--" + name;
                mergedVars.put(name, String.valueOf(e.getValue()));
            }
        }
        List<String[]> inlineVars = new ArrayList<String[]>(mergedVars.size());
        for (Map.Entry<String, String> e : mergedVars.entrySet()) {
            inlineVars.add(new String[] {e.getKey(), e.getValue()});
        }

        String inlineStyle = optNullableString(json, "style");
        List<Object> rawChildren = optList(json, "children");
        boolean hasElementChildren = !rawChildren.isEmpty();

        boolean multiline = tagKind == TagKind.TEXTAREA
                || "true".equalsIgnoreCase(attrs.get("multiline"))
                || optBoolean(json, "multiline", false);

        int layoutKind;
        if (tagKind == TagKind.RAW_TEXT) {
            layoutKind = LayoutNode.TEXT;
        } else if (tagKind == TagKind.BUTTON && !hasElementChildren) {
            layoutKind = LayoutNode.BUTTON;
        } else if ((tagKind == TagKind.INPUT || tagKind == TagKind.TEXTAREA) && !hasElementChildren) {
            layoutKind = LayoutNode.INPUT;
        } else {
            layoutKind = LayoutNode.BOX;
        }

        OracleNode node = new OracleNode(idSeq[0]++, nodeId, tagKind, layoutKind,
                null, 0, classes, attrs, inlineVars, inlineStyle, text, placeholder, multiline, pseudoFlags);
        node.scrollTop = optFloat(json, "scrollTop", 0f);
        node.scrollLeft = optFloat(json, "scrollLeft", 0f);
        node.parent = parent;
        if (nodeId != null) {
            namedNodes.add(node);
        }

        if (hasElementChildren) {
            if (layoutKind == LayoutNode.BOX && text != null && !text.isEmpty()) {
                node.domChildren.add(OracleNode.rawTextLeaf(idSeq[0]++, node, text));
            }
            for (Object childObj : rawChildren) {
                if (childObj instanceof Map) {
                    OracleNode child = buildTree((Map<String, Object>) childObj, node, idSeq, namedNodes);
                    node.domChildren.add(child);
                } else if (childObj instanceof String) {
                    String s = (String) childObj;
                    if (!s.isEmpty()) {
                        node.domChildren.add(OracleNode.rawTextLeaf(idSeq[0]++, node, s));
                    }
                }
            }
        } else if (layoutKind == LayoutNode.BOX && text != null && !text.isEmpty()) {
            node.domChildren.add(OracleNode.rawTextLeaf(idSeq[0]++, node, text));
        }

        return node;
    }

    private static void computeStyles(OracleNode node, ComputedStyle parentStyle,
            CssCascadeResolver resolver, ViewportContext vp, long[] idSeq) {
        if (node.inlineStyleAttr != null && !node.inlineStyleAttr.trim().isEmpty()) {
            node.computed = resolver.computeWithStyleAttribute(node, node.inlineStyleAttr, parentStyle, vp);
        } else {
            node.computed = resolver.compute(node, parentStyle, vp);
        }
        if (node.tagKind == TagKind.RAW_TEXT && parentStyle != null) {
            node.computed.lineClamp = parentStyle.lineClamp;
            node.computed.textOverflowEllipsis = parentStyle.textOverflowEllipsis;
        }
        node.layout.style = node.computed;
        // LPST v1 SVG convention (dataAttrs): lp-svg containers size from their viewBox; lp-svg-shape children are
        // painted by the container and take no part in box layout (serialised as not laid out).
        boolean real = node.pseudoHost == null && node.tagKind != TagKind.RAW_TEXT && node.tagKind != TagKind.DOCUMENT
                && (node.tagKind != TagKind.BODY || node.nodeId != null);
        node.layout.svgViewBox = real && node.layout.kind == LayoutNode.BOX
                ? SvgModel.parseViewBox(node.dataAttr(SvgModel.ATTR_SVG)) : null;
        node.layout.svgShape = real && node.dataAttr(SvgModel.ATTR_SHAPE) != null && node.parent != null
                && (node.parent.layout.svgViewBox != null || node.parent.layout.svgShape);
        boolean isImg = real && node.layout.kind == LayoutNode.BOX && node.layout.svgViewBox == null && !node.layout.svgShape
                && (node.dataAttr("lp-img-el") != null || node.dataAttr("lp-img") != null);
        if (node.layout.svgViewBox != null) {
            float sw = SvgModel.parseDimension(node.dataAttr("lp-svg-w"));
            float sh = SvgModel.parseDimension(node.dataAttr("lp-svg-h"));
            node.layout.intrinsicW = sw;
            node.layout.intrinsicH = sh;
            node.layout.intrinsicRatio = Float.NaN;
            node.layout.replaced = node.layout.isSvg() || !Float.isNaN(sw) || !Float.isNaN(sh);
        } else if (isImg) {
            float iw = SvgModel.parseDimension(node.dataAttr("lp-w"));
            float ih = SvgModel.parseDimension(node.dataAttr("lp-h"));
            node.layout.intrinsicW = iw;
            node.layout.intrinsicH = ih;
            node.layout.intrinsicRatio = (!Float.isNaN(iw) && iw > 0f && !Float.isNaN(ih) && ih > 0f) ? (iw / ih) : Float.NaN;
            node.layout.replaced = true;
        } else {
            node.layout.intrinsicW = Float.NaN;
            node.layout.intrinsicH = Float.NaN;
            node.layout.intrinsicRatio = Float.NaN;
            node.layout.replaced = false;
        }
        node.activeChildren.clear();
        node.layout.children.clear();

        if (node.pseudoHost != null || node.layout.kind != LayoutNode.BOX) {
            return;
        }

        boolean canPseudo = real;
        if (canPseudo && resolver.hasBeforeRules()) {
            OracleNode before = buildPseudo(node, StyledNode.BEFORE, resolver, vp, idSeq);
            if (before != null) {
                node.activeChildren.add(before);
                node.layout.add(before.layout);
            }
        }
        for (OracleNode child : node.domChildren) {
            node.activeChildren.add(child);
            node.layout.add(child.layout);
            computeStyles(child, node.computed, resolver, vp, idSeq);
        }
        if (canPseudo && resolver.hasAfterRules()) {
            OracleNode after = buildPseudo(node, StyledNode.AFTER, resolver, vp, idSeq);
            if (after != null) {
                node.activeChildren.add(after);
                node.layout.add(after.layout);
            }
        }
    }

    private static OracleNode buildPseudo(OracleNode host, int bit, CssCascadeResolver resolver,
            ViewportContext vp, long[] idSeq) {
        OracleNode probe = new OracleNode(idSeq[0]++, null, host.tagKind, LayoutNode.BOX,
                host, bit, Collections.<String>emptyList(), Collections.<String, String>emptyMap(),
                Collections.<String[]>emptyList(), null, null, null, false, 0);
        probe.parent = host;
        ComputedStyle pcs = resolver.compute(probe, host.computed, vp);
        if (pcs.content == null || pcs.isNone()) return null;
        int wantKind = pcs.content.isEmpty() ? LayoutNode.BOX : LayoutNode.TEXT;
        OracleNode pe = wantKind == LayoutNode.BOX ? probe
                : new OracleNode(probe.internalId, null, host.tagKind, LayoutNode.TEXT,
                        host, bit, Collections.<String>emptyList(), Collections.<String, String>emptyMap(),
                        Collections.<String[]>emptyList(), null, pcs.content, null, false, 0);
        pe.parent = host;
        pe.computed = pcs;
        pe.layout.style = pcs;
        if (wantKind == LayoutNode.TEXT) pe.layout.text = pcs.content;
        return pe;
    }

    /*
     * Visual pass: each node's painted rect is its layout box mapped through a 2-D affine matrix {a, b, c, d, e, f}
     * (x' = a x + c y + e, y' = b x + d y + f) composed down the tree from
     *   - programmatic scroll offsets ("scrollTop" / "scrollLeft" on a scroll container, clamped to its scroll
     *     range, Chromium semantics) shifting every descendant,
     *   - position: sticky paint offsets (LayoutNode#stickyOffset at the scroller's clamped offsets), and
     *   - transforms about transform-origin (translate / scale / rotate),
     * then reported as the bounding box (getBoundingClientRect). With an identity linear part the box keeps its exact
     * layout size and only moves by the accumulated translation (bit-identical to the translation-only oracle).
     */
    static final float[] IDENTITY = {1f, 0f, 0f, 1f, 0f, 0f};

    static float[] mul(float[] p, float[] m) {
        return new float[] {p[0] * m[0] + p[2] * m[1], p[1] * m[0] + p[3] * m[1], p[0] * m[2] + p[2] * m[3],
                p[1] * m[2] + p[3] * m[3], p[0] * m[4] + p[2] * m[5] + p[4], p[1] * m[4] + p[3] * m[5] + p[5]};
    }

    static boolean linearIdentity(float[] m) { return m[0] == 1f && m[1] == 0f && m[2] == 0f && m[3] == 1f; }

    /** Clamped programmatic scroll offsets {left, top} of a scroll container node (0, 0 otherwise). */
    static float[] scrollOffsets(OracleNode n) {
        if (n == null || n.computed == null || !n.layout.laidOut || !n.computed.isScrollContainer()) return new float[] {0f, 0f};
        LayoutNode l = n.layout;
        ComputedStyle s = n.computed;
        float clientW = l.width - s.borderLeft - s.borderRight, clientH = l.height - s.borderTop - s.borderBottom;
        float maxL = Math.max(0f, l.scrollWidth - clientW), maxT = Math.max(0f, l.scrollHeight - clientH);
        return new float[] {Math.max(0f, Math.min(maxL, n.scrollLeft)), Math.max(0f, Math.min(maxT, n.scrollTop))};
    }

    private static void accumulateVisual(OracleNode node, float[] parentM, float vw, float vh,
            Map<LayoutNode, OracleNode> byLayout, Map<OracleNode, float[]> out) {
        ComputedStyle cs = node.computed;
        LayoutNode ln = node.layout;
        float[] m = parentM;
        if (ln.laidOut && ln.stickyScroller != null) {
            float[] so = scrollOffsets(byLayout.get(ln.stickyScroller));
            float[] d = ln.stickyOffset(so[0], so[1]);
            if (d[0] != 0f || d[1] != 0f) m = mul(m, new float[] {1f, 0f, 0f, 1f, d[0], d[1]});
        }
        if (cs != null && ln.laidOut && !cs.transform.isIdentity()) {
            float[] tf = cs.transform.resolve(ln.width, ln.height, cs.fontSize, vw, vh);
            float rad = (float) Math.toRadians(tf[4]);
            float cos = tf[4] == 0f ? 1f : (float) Math.cos(rad), sin = tf[4] == 0f ? 0f : (float) Math.sin(rad);
            float a = cos * tf[2], b = sin * tf[2], c = -sin * tf[3], d = cos * tf[3];
            float ox = ln.absX + cs.transformOriginX.resolve(ln.width, cs.fontSize, vw, vh);
            float oy = ln.absY + cs.transformOriginY.resolve(ln.height, cs.fontSize, vw, vh);
            if (Float.isNaN(ox)) ox = ln.absX + ln.width / 2f;
            if (Float.isNaN(oy)) oy = ln.absY + ln.height / 2f;
            float e = tf[0] + (ox - (a * ox + c * oy)), f = tf[1] + (oy - (b * ox + d * oy));
            m = mul(m, new float[] {a, b, c, d, e, f});
        }
        out.put(node, m);
        float[] so = scrollOffsets(node);
        float[] childM = so[0] != 0f || so[1] != 0f ? mul(m, new float[] {1f, 0f, 0f, 1f, -so[0], -so[1]}) : m;
        for (OracleNode c : node.activeChildren) accumulateVisual(c, childM, vw, vh, byLayout, out);
    }

    private static void indexLayout(OracleNode n, Map<LayoutNode, OracleNode> out) {
        out.put(n.layout, n);
        for (OracleNode c : n.activeChildren) indexLayout(c, out);
    }

    private static Map<String, Object> serializeNodeMetrics(OracleNode node, float vw, float vh, float[] tfOff) {
        LayoutNode ln = node.layout;
        ComputedStyle cs = node.computed;
        float[] tm = tfOff != null ? tfOff : IDENTITY;
        float x = 0f, y = 0f, w = 0f, h = 0f;
        if (ln.laidOut && linearIdentity(tm)) {
            x = snap(ln.absX + tm[4]);
            y = snap(ln.absY + tm[5]);
            w = snap(ln.width);
            h = snap(ln.height);
        } else if (ln.laidOut) {
            float minX = Float.POSITIVE_INFINITY, minY = Float.POSITIVE_INFINITY;
            float maxX = Float.NEGATIVE_INFINITY, maxY = Float.NEGATIVE_INFINITY;
            for (int k = 0; k < 4; k++) {
                float px = ln.absX + ((k & 1) != 0 ? ln.width : 0f), py = ln.absY + ((k & 2) != 0 ? ln.height : 0f);
                float qx = tm[0] * px + tm[2] * py + tm[4], qy = tm[1] * px + tm[3] * py + tm[5];
                minX = Math.min(minX, qx);
                minY = Math.min(minY, qy);
                maxX = Math.max(maxX, qx);
                maxY = Math.max(maxY, qy);
            }
            x = snap(minX);
            y = snap(minY);
            w = snap(maxX - minX);
            h = snap(maxY - minY);
        }

        float bt = snap(cs.borderTop);
        float br = snap(cs.borderRight);
        float bb = snap(cs.borderBottom);
        float bl = snap(cs.borderLeft);

        float pt, pr, pb, pl;
        if (ln.laidOut) {
            pt = snap(Math.max(0f, ln.padTop - cs.borderTop));
            pr = snap(Math.max(0f, ln.padRight - cs.borderRight));
            pb = snap(Math.max(0f, ln.padBottom - cs.borderBottom));
            pl = snap(Math.max(0f, ln.padLeft - cs.borderLeft));
        } else {
            pt = snap(resolveNonNeg(cs.paddingTop, 0f, cs.fontSize, vw, vh));
            pr = snap(resolveNonNeg(cs.paddingRight, 0f, cs.fontSize, vw, vh));
            pb = snap(resolveNonNeg(cs.paddingBottom, 0f, cs.fontSize, vw, vh));
            pl = snap(resolveNonNeg(cs.paddingLeft, 0f, cs.fontSize, vw, vh));
        }

        List<Object> padArr = new ArrayList<Object>(4);
        padArr.add(Double.valueOf(pt));
        padArr.add(Double.valueOf(pr));
        padArr.add(Double.valueOf(pb));
        padArr.add(Double.valueOf(pl));

        List<Object> borderArr = new ArrayList<Object>(4);
        borderArr.add(Double.valueOf(bt));
        borderArr.add(Double.valueOf(br));
        borderArr.add(Double.valueOf(bb));
        borderArr.add(Double.valueOf(bl));

        Map<String, Object> m = new LinkedHashMap<String, Object>();
        m.put("x", Double.valueOf(x));
        m.put("y", Double.valueOf(y));
        m.put("width", Double.valueOf(w));
        m.put("height", Double.valueOf(h));
        m.put("display", displayKeyword(cs.display));
        m.put("backgroundColor", formatColor(cs.backgroundColor));
        m.put("color", formatColor(cs.color));
        m.put("fontSize", Double.valueOf(snap(cs.fontSize)));
        m.put("opacity", Double.valueOf(snap(cs.opacity)));
        m.put("padding", padArr);
        m.put("border", borderArr);
        return m;
    }

    private static float resolveNonNeg(dev.lakeport.runtime.css.CssLength l, float basis, float fs, float vw, float vh) {
        if (!l.isValue()) return 0f;
        float v = l.resolve(basis, fs, vw, vh);
        return Float.isNaN(v) ? 0f : Math.max(0f, v);
    }

    static String displayKeyword(int d) {
        switch (d) {
            case ComputedStyle.D_NONE: return "none";
            case ComputedStyle.D_CONTENTS: return "contents";
            case ComputedStyle.D_BLOCK: return "block";
            case ComputedStyle.D_FLEX: return "flex";
            case ComputedStyle.D_GRID: return "grid";
            case ComputedStyle.D_INLINE: return "inline";
            case ComputedStyle.D_INLINE_BLOCK: return "inline-block";
            case ComputedStyle.D_INLINE_FLEX: return "inline-flex";
            case ComputedStyle.D_INLINE_GRID: return "inline-grid";
            default: return "block";
        }
    }

    static String formatColor(int argb) {
        int a = (argb >>> 24) & 0xff;
        if (a == 0) return "transparent";
        int r = (argb >>> 16) & 0xff;
        int g = (argb >>> 8) & 0xff;
        int b = argb & 0xff;
        if (a == 255) {
            return String.format(Locale.ROOT, "#%02x%02x%02x", Integer.valueOf(r), Integer.valueOf(g), Integer.valueOf(b));
        }
        return String.format(Locale.ROOT, "#%02x%02x%02x%02x",
                Integer.valueOf(r), Integer.valueOf(g), Integer.valueOf(b), Integer.valueOf(a));
    }

    static float snap(float v) {
        if (Float.isNaN(v) || Float.isInfinite(v)) return 0f;
        if (Math.abs(v) < 1e-5f) return 0f;
        float roundedInt = Math.round(v);
        if (Math.abs(v - roundedInt) < 1e-4f) return roundedInt == 0f ? 0f : roundedInt;
        float r = Math.round(v * 1000f) / 1000f;
        return r == 0f ? 0f : r;
    }

    /* ====================================================================== OpenType + Reflective AWT Font Measurer */

    static final class OpenTypeMetrics {
        final int unitsPerEm;
        final int typoAscent;
        final int typoDescent;
        final int typoLineGap;
        final int[] advanceWidths;
        final byte[] rawTtf;
        final int cmapFmt12Off;
        final int cmapFmt4Off;

        OpenTypeMetrics(byte[] ttf) {
            this.rawTtf = ttf;
            validateOpenType(ttf);
            ByteBuffer bb = ByteBuffer.wrap(ttf).order(ByteOrder.BIG_ENDIAN);
            int numTables = bb.remaining() >= 12 ? (bb.getShort(4) & 0xffff) : 0;
            int headOff = -1, hheaOff = -1, os2Off = -1, os2Len = 0, hmtxOff = -1, hmtxLen = 0, cmapOff = -1;
            int maxpOff = -1;
            for (int i = 0; i < numTables; i++) {
                int rec = 12 + i * 16;
                if (rec + 16 > ttf.length) break;
                int tag = bb.getInt(rec);
                int off = bb.getInt(rec + 8);
                int len = bb.getInt(rec + 12);
                if (off < 0 || len < 0 || (long) off + (long) len > ttf.length) continue;
                switch (tag) {
                    case 0x68656164: headOff = off; break; // 'head'
                    case 0x68686561: hheaOff = off; break; // 'hhea'
                    case 0x4F532F32: os2Off = off; os2Len = len; break; // 'OS/2'
                    case 0x686D7478: hmtxOff = off; hmtxLen = len; break; // 'hmtx'
                    case 0x636D6170: cmapOff = off; break; // 'cmap'
                    case 0x6D617870: maxpOff = off; break; // 'maxp'
                    default: break;
                }
            }
            int upm = bb.getShort(headOff + 18) & 0xffff;
            this.unitsPerEm = upm;

            int hAsc = bb.getShort(hheaOff + 4);
            int hDesc = bb.getShort(hheaOff + 6);
            int hGap = bb.getShort(hheaOff + 8);
            int numHMetrics = bb.getShort(hheaOff + 34) & 0xffff;
            int numGlyphs = bb.getShort(maxpOff + 4) & 0xffff;

            if (os2Off >= 0 && os2Len >= 74) {
                this.typoAscent = bb.getShort(os2Off + 68);
                this.typoDescent = bb.getShort(os2Off + 70);
                this.typoLineGap = bb.getShort(os2Off + 72);
            } else {
                this.typoAscent = hAsc;
                this.typoDescent = hDesc;
                this.typoLineGap = hGap;
            }

            if (hmtxOff >= 0 && numHMetrics > 0) {
                int total = Math.max(numGlyphs, numHMetrics);
                int[] adv = new int[total];
                int last = 0;
                for (int g = 0; g < total; g++) {
                    if (g < numHMetrics && hmtxOff + g * 4 + 2 <= hmtxOff + hmtxLen) {
                        last = bb.getShort(hmtxOff + g * 4) & 0xffff;
                    }
                    adv[g] = last;
                }
                this.advanceWidths = adv;
            } else {
                this.advanceWidths = new int[0];
            }

            int f12 = -1, f4 = -1;
            if (cmapOff >= 0 && cmapOff + 4 <= ttf.length) {
                int subCount = bb.getShort(cmapOff + 2) & 0xffff;
                for (int i = 0; i < subCount; i++) {
                    int rec = cmapOff + 4 + i * 8;
                    if (rec + 8 > ttf.length) break;
                    int subOff = cmapOff + bb.getInt(rec + 4);
                    if (subOff < 0 || subOff + 4 > ttf.length) continue;
                    int fmt = bb.getShort(subOff) & 0xffff;
                    if (fmt == 12 && f12 < 0) f12 = subOff;
                    else if (fmt == 4 && f4 < 0) f4 = subOff;
                }
            }
            this.cmapFmt12Off = f12;
            this.cmapFmt4Off = f4;
        }

        private static void validateOpenType(byte[] bytes) {
            ByteBuffer b = ByteBuffer.wrap(bytes).order(ByteOrder.BIG_ENDIAN);
            if (bytes.length < 12 || b.getInt(0) != 0x00010000)
                throw new IllegalArgumentException("Expected TrueType sfnt header");
            int count = b.getShort(4) & 65535;
            if (count == 0 || 12L + count * 16L > bytes.length)
                throw new IllegalArgumentException("Truncated font table directory");
            Map<Integer, int[]> tables = new HashMap<Integer, int[]>();
            for (int i = 0; i < count; i++) {
                int p = 12 + i * 16, off = b.getInt(p + 8), len = b.getInt(p + 12);
                if (off < 0 || len < 0 || (long) off + len > bytes.length)
                    throw new IllegalArgumentException("Truncated font table");
                int tag = b.getInt(p);
                if (tables.containsKey(tag)) throw new IllegalArgumentException("Duplicate font table");
                long checksum = 0;
                for (long offset = 0; offset < len; offset += 4) {
                    long word = 0;
                    for (int j = 0; j < 4; j++) {
                        long index = offset + j;
                        int value = index < len ? bytes[off + (int) index] & 255 : 0;
                        // head.checkSumAdjustment is zero when computing this table's checksum.
                        if (tag == 0x68656164 && index >= 8 && index < 12) value = 0;
                        word = (word << 8) | value;
                    }
                    checksum = (checksum + word) & 0xffffffffL;
                }
                if (checksum != (b.getInt(p + 4) & 0xffffffffL))
                    throw new IllegalArgumentException("Invalid font table checksum");
                tables.put(tag, new int[] {off, len});
            }
            int[] tags = {0x68656164, 0x68686561, 0x6d617870, 0x686d7478, 0x636d6170};
            int[] minimum = {54, 36, 6, 4, 4};
            for (int i = 0; i < tags.length; i++)
                if (!tables.containsKey(tags[i]) || tables.get(tags[i])[1] < minimum[i])
                    throw new IllegalArgumentException("Missing/truncated required font table");
            int units = b.getShort(tables.get(tags[0])[0] + 18) & 65535;
            int metrics = b.getShort(tables.get(tags[1])[0] + 34) & 65535;
            int glyphs = b.getShort(tables.get(tags[2])[0] + 4) & 65535;
            if (units < 16 || units > 16384 || metrics == 0 || metrics > glyphs
                    || metrics * 4L + (glyphs - metrics) * 2L > tables.get(tags[3])[1])
                throw new IllegalArgumentException("Invalid font units/glyph metrics");
            int[] cmap = tables.get(tags[4]);
            int records = b.getShort(cmap[0] + 2) & 65535;
            if (4L + records * 8L > cmap[1]) throw new IllegalArgumentException("Truncated cmap records");
            boolean supported = false;
            for (int i = 0; i < records; i++) {
                int relative = b.getInt(cmap[0] + 4 + i * 8 + 4);
                if (relative < 0 || relative + 4L > cmap[1]) throw new IllegalArgumentException("Invalid cmap offset");
                int p = cmap[0] + relative, format = b.getShort(p) & 65535;
                if (format == 4) {
                    int len = b.getShort(p + 2) & 65535;
                    if (len < 16 || relative + (long) len > cmap[1]) throw new IllegalArgumentException("Truncated cmap4");
                    int segments = b.getShort(p + 6) & 65535;
                    if (segments == 0 || (segments & 1) != 0 || 16L + segments * 4L > len)
                        throw new IllegalArgumentException("Invalid cmap4 segments");
                    supported = true;
                } else if (format == 12) {
                    if (relative + 16L > cmap[1]) throw new IllegalArgumentException("Truncated cmap12");
                    int len = b.getInt(p + 4), groups = b.getInt(p + 12);
                    if (len < 16 || groups < 0 || relative + (long) len > cmap[1] || 16L + groups * 12L > len)
                        throw new IllegalArgumentException("Invalid cmap12 groups");
                    supported = true;
                }
            }
            if (!supported) throw new IllegalArgumentException("No supported Unicode cmap4/cmap12");
        }

        double normalLineHeight(float fontSizePx) {
            double span = (double) typoAscent + Math.abs((double) typoDescent) + (double) typoLineGap;
            return (span / (double) unitsPerEm) * (double) fontSizePx;
        }

        int glyphId(int cp) {
            ByteBuffer bb = ByteBuffer.wrap(rawTtf).order(ByteOrder.BIG_ENDIAN);
            if (cmapFmt12Off >= 0 && cmapFmt12Off + 16 <= rawTtf.length) {
                int nGroups = bb.getInt(cmapFmt12Off + 12);
                int lo = 0, hi = nGroups - 1;
                while (lo <= hi) {
                    int mid = (lo + hi) >>> 1;
                    int gOff = cmapFmt12Off + 16 + mid * 12;
                    if (gOff + 12 > rawTtf.length) break;
                    long startCp = bb.getInt(gOff) & 0xffffffffL;
                    long endCp = bb.getInt(gOff + 4) & 0xffffffffL;
                    if (cp < startCp) hi = mid - 1;
                    else if (cp > endCp) lo = mid + 1;
                    else {
                        long startGid = bb.getInt(gOff + 8) & 0xffffffffL;
                        return (int) (startGid + (cp - startCp));
                    }
                }
            }
            if (cp <= 0xffff && cmapFmt4Off >= 0 && cmapFmt4Off + 14 <= rawTtf.length) {
                int segCountX2 = bb.getShort(cmapFmt4Off + 6) & 0xffff;
                int segCount = segCountX2 / 2;
                int endCountBase = cmapFmt4Off + 14;
                int startCountBase = endCountBase + segCountX2 + 2;
                int idDeltaBase = startCountBase + segCountX2;
                int idRangeOffsetBase = idDeltaBase + segCountX2;
                for (int s = 0; s < segCount; s++) {
                    int endOff = endCountBase + s * 2;
                    if (idRangeOffsetBase + s * 2 + 2 > rawTtf.length) break;
                    int endC = bb.getShort(endOff) & 0xffff;
                    if (cp > endC) continue;
                    int startC = bb.getShort(startCountBase + s * 2) & 0xffff;
                    if (cp < startC) return 0;
                    int idDelta = bb.getShort(idDeltaBase + s * 2);
                    int idRangeOffset = bb.getShort(idRangeOffsetBase + s * 2) & 0xffff;
                    if (idRangeOffset == 0) {
                        return (cp + idDelta) & 0xffff;
                    }
                    int glyphIndexAddr = idRangeOffsetBase + s * 2 + idRangeOffset + (cp - startC) * 2;
                    if (glyphIndexAddr + 2 > rawTtf.length) return 0;
                    int gid = bb.getShort(glyphIndexAddr) & 0xffff;
                    return gid == 0 ? 0 : ((gid + idDelta) & 0xffff);
                }
            }
            return 0;
        }

        double openTypeRunAdvance(String text, float fontSizePx) {
            if (advanceWidths.length == 0 || text.isEmpty()) return 0.0;
            long sumUnits = 0;
            for (int i = 0; i < text.length(); ) {
                int cp = text.codePointAt(i);
                i += Character.charCount(cp);
                int gid = glyphId(cp);
                if (gid < 0 || gid >= advanceWidths.length) gid = 0;
                sumUnits += advanceWidths[gid];
            }
            return ((double) sumUnits / (double) unitsPerEm) * (double) fontSizePx;
        }
    }

    static final class OracleFontMeasurer implements TextMeasurer {
        private final File fontsDir;
        private final Map<String, OpenTypeMetrics> fileCache = new LinkedHashMap<String, OpenTypeMetrics>();

        OracleFontMeasurer(File fontsDir) throws IOException {
            this.fontsDir = validateFontsDirectory(fontsDir);
        }

        private OpenTypeMetrics loadFontFile(String fileName) {
            if (fileCache.containsKey(fileName)) return fileCache.get(fileName);
            File file = new File(fontsDir, fileName);
            try {
                OpenTypeMetrics metrics = new OpenTypeMetrics(readFileBytes(file));
                fileCache.put(fileName, metrics);
                return metrics;
            } catch (IOException | IllegalArgumentException e) {
                throw new IllegalStateException("Cannot load pinned oracle font " + file + ": " + e.getMessage(), e);
            }
        }

        List<Object> inventory() throws IOException {
            List<Object> entries = new ArrayList<Object>();
            for (Map.Entry<String, OpenTypeMetrics> entry : fileCache.entrySet()) {
                Map<String, Object> row = new LinkedHashMap<String, Object>();
                row.put("path", new File(fontsDir, entry.getKey()).getCanonicalPath());
                try {
                    byte[] digest = java.security.MessageDigest.getInstance("SHA-256").digest(entry.getValue().rawTtf);
                    StringBuilder hex = new StringBuilder();
                    for (byte value : digest) hex.append(String.format(Locale.ROOT, "%02x", value & 255));
                    row.put("sha256", hex.toString());
                } catch (java.security.NoSuchAlgorithmException e) { throw new IllegalStateException(e); }
                entries.add(row);
            }
            return entries;
        }

        private OpenTypeMetrics resolveFont(ComputedStyle s) {
            boolean bold = s.fontWeight >= 600;
            String raw = s.fontFamily == null ? "sans-serif" : s.fontFamily;
            for (String token : raw.split(",")) {
                String clean = token.trim();
                if ((clean.startsWith("'") && clean.endsWith("'")) || (clean.startsWith("\"") && clean.endsWith("\""))) {
                    if (clean.length() >= 2) clean = clean.substring(1, clean.length() - 1).trim();
                }
                String lower = CssParse.lower(clean);
                if ("ahem".equals(lower)) return loadFontFile("Ahem.ttf");
                if ("inter".equals(lower)) return loadFontFile(bold ? "Inter-Bold.ttf" : "Inter-Regular.ttf");
                if ("lakeportsans".equals(lower) || "lakeport sans".equals(lower)
                        || "sans-serif".equals(lower) || "system-ui".equals(lower)
                        || "-apple-system".equals(lower) || "blinkmacsystemfont".equals(lower)
                        || "roboto".equals(lower) || "segoe ui".equals(lower))
                    return loadFontFile(bold ? "LakeportSans-Bold.ttf" : "LakeportSans-Regular.ttf");
                // Unknown families may advance only through the declared CSS family list.
                // Restrict filenames to direct children; never traverse arbitrary paths.
                if (!clean.isEmpty() && clean.indexOf('/') < 0 && clean.indexOf('\\') < 0) {
                    String face = clean + (bold ? "-Bold.ttf" : "-Regular.ttf");
                    if (new File(fontsDir, face).isFile()) return loadFontFile(face);
                    if (new File(fontsDir, clean + ".ttf").isFile()) return loadFontFile(clean + ".ttf");
                }
            }
            throw new IllegalStateException("No pinned oracle font for declared family list: " + raw + " in " + fontsDir);
        }

        @Override
        public float lineHeight(ComputedStyle s) {
            float px = s.fontSize;
            if (s.lineHeightKind == ComputedStyle.LH_NUMBER) {
                return snap(s.lineHeight * px);
            }
            if (s.lineHeightKind == ComputedStyle.LH_PX) {
                return snap(s.lineHeight);
            }
            OpenTypeMetrics m = resolveFont(s);
            return snap((float) m.normalLineHeight(px));
        }

        @Override
        public float fontAscent(ComputedStyle s) {
            OpenTypeMetrics m = resolveFont(s);
            if (m != null && m.unitsPerEm > 0) {
                return (float) (((double) m.typoAscent / (double) m.unitsPerEm) * (double) s.fontSize);
            }
            throw new IllegalStateException("Missing validated font ascent");
        }

        @Override
        public float fontDescent(ComputedStyle s) {
            OpenTypeMetrics m = resolveFont(s);
            if (m != null && m.unitsPerEm > 0) {
                return (float) ((Math.abs((double) m.typoDescent) / (double) m.unitsPerEm) * (double) s.fontSize);
            }
            throw new IllegalStateException("Missing validated font descent");
        }

        @Override
        public float measureRun(String run, ComputedStyle s) {
            return rawRunWidth(run, s, resolveFont(s));
        }

        private float measureRunWidth(String run, ComputedStyle s, OpenTypeMetrics m) {
            return snap(rawRunWidth(run, s, m));
        }

        private float rawRunWidth(String run, ComputedStyle s, OpenTypeMetrics m) {
            if (run == null || run.isEmpty()) return 0f;
            float px = s.fontSize;
            double adv = m.openTypeRunAdvance(run, px);
            if (s.letterSpacing != 0f) {
                int cps = run.codePointCount(0, run.length());
                adv += cps * (double) s.letterSpacing;
            }
            if (s.wordSpacing != 0f) {
                int spaces = 0;
                for (int i = 0; i < run.length(); i++) {
                    if (run.charAt(i) == ' ') spaces++;
                }
                if (spaces > 0) adv += spaces * (double) s.wordSpacing;
            }
            return (float) Math.max(0.0, adv);
        }

        private static String normalizeNormalSpaces(String para) {
            StringBuilder sb = new StringBuilder(para.length());
            boolean prevSpace = true;
            for (int i = 0; i < para.length(); i++) {
                char c = para.charAt(i);
                if (c == ' ' || c == '\t' || c == '\r' || c == '\f') {
                    if (!prevSpace) {
                        sb.append(' ');
                        prevSpace = true;
                    }
                } else {
                    sb.append(c);
                    prevSpace = false;
                }
            }
            String out = sb.toString();
            return out.endsWith(" ") ? out.substring(0, out.length() - 1) : out;
        }

        @Override
        public Size measure(String text, ComputedStyle s, float maxWidth, int maxLines) {
            if (text == null || text.isEmpty()) return new Size(0f, 0f, 0);
            float lh = lineHeight(s);
            OpenTypeMetrics m = resolveFont(s);
            boolean nowrap = s.whiteSpace == ComputedStyle.WS_NOWRAP || s.whiteSpace == ComputedStyle.WS_PRE;
            boolean collapseWs = s.whiteSpace == ComputedStyle.WS_NORMAL
                    || s.whiteSpace == ComputedStyle.WS_NOWRAP
                    || s.whiteSpace == ComputedStyle.WS_PRE_LINE;
            boolean breakAll = !nowrap && s.wordBreak == ComputedStyle.WB_BREAK_ALL;
            boolean emergencyBreak = !nowrap && (s.overflowWrap == ComputedStyle.OW_ANYWHERE
                    || s.overflowWrap == ComputedStyle.OW_BREAK_WORD
                    || s.wordBreak == ComputedStyle.WB_BREAK_WORD);

            String[] rawParas = (s.whiteSpace == ComputedStyle.WS_NORMAL || s.whiteSpace == ComputedStyle.WS_NOWRAP)
                    ? new String[] {text.replace('\n', ' ')}
                    : text.split("\n", -1);

            float widest = 0f;
            int lines = 0;

            for (String rawPara : rawParas) {
                String para = collapseWs ? normalizeNormalSpaces(rawPara) : rawPara;
                if (nowrap || Float.isInfinite(maxWidth)) {
                    float w = measureRunWidth(para, s, m);
                    widest = Math.max(widest, w);
                    lines++;
                    continue;
                }
                if (para.isEmpty()) {
                    lines++;
                    continue;
                }
                if (breakAll) {
                    lines++;
                    StringBuilder cur = new StringBuilder();
                    float curW = 0f;
                    for (int i = 0; i < para.length(); ) {
                        int cp = para.codePointAt(i);
                        int n = Character.charCount(cp);
                        String chStr = para.substring(i, i + n);
                        i += n;
                        String cand = cur.toString() + chStr;
                        float candW = measureRunWidth(cand, s, m);
                        if (cur.length() > 0 && candW > maxWidth + 1e-3f) {
                            widest = Math.max(widest, curW);
                            lines++;
                            cur = new StringBuilder();
                            if (!collapseWs || !" ".equals(chStr)) {
                                cur.append(chStr);
                                curW = measureRunWidth(chStr, s, m);
                            } else {
                                curW = 0f;
                            }
                        } else {
                            cur.append(chStr);
                            curW = candW;
                        }
                    }
                    widest = Math.max(widest, curW);
                    continue;
                }
                String[] words = para.split(" ", -1);
                String curLine = "";
                float curW = 0f;
                boolean hasWord = false;
                lines++;
                for (String word : words) {
                    if (hasWord) {
                        String cand = curLine + " " + word;
                        float candW = measureRunWidth(cand, s, m);
                        if (candW <= maxWidth + 1e-3f) {
                            curLine = cand;
                            curW = candW;
                            continue;
                        }
                        widest = Math.max(widest, curW);
                        lines++;
                        curLine = "";
                        curW = 0f;
                        hasWord = false;
                    }
                    float wordW = measureRunWidth(word, s, m);
                    if (emergencyBreak && wordW > maxWidth + 1e-3f) {
                        StringBuilder chunk = new StringBuilder();
                        float chunkW = 0f;
                        for (int i = 0; i < word.length(); ) {
                            int cp = word.codePointAt(i);
                            int n = Character.charCount(cp);
                            String chStr = word.substring(i, i + n);
                            i += n;
                            String cand = chunk.toString() + chStr;
                            float candW = measureRunWidth(cand, s, m);
                            if (chunk.length() > 0 && candW > maxWidth + 1e-3f) {
                                widest = Math.max(widest, chunkW);
                                lines++;
                                chunk = new StringBuilder();
                                chunk.append(chStr);
                                chunkW = measureRunWidth(chStr, s, m);
                            } else {
                                chunk.append(chStr);
                                chunkW = candW;
                            }
                        }
                        curLine = chunk.toString();
                        curW = chunkW;
                    } else {
                        curLine = word;
                        curW = wordW;
                    }
                    hasWord = true;
                }
                widest = Math.max(widest, curW);
            }

            if (maxLines > 0 && lines > maxLines) {
                lines = maxLines;
            }
            float reportedW = (nowrap && s.textOverflowEllipsis && !Float.isInfinite(maxWidth))
                    ? Math.min(widest, maxWidth)
                    : widest;
            return new Size(snap(reportedW), snap(lines * lh), lines);
        }

        @Override
        public float minContentWidth(String text, ComputedStyle s) {
            if (text == null || text.isEmpty()) return 0f;
            if (s.whiteSpace == ComputedStyle.WS_NOWRAP || s.whiteSpace == ComputedStyle.WS_PRE) {
                if (s.textOverflowEllipsis) return 0f;
                return measure(text, s, Float.POSITIVE_INFINITY, 0).width;
            }
            OpenTypeMetrics m = resolveFont(s);
            float longest = 0f;
            if (s.wordBreak == ComputedStyle.WB_BREAK_ALL
                    || s.wordBreak == ComputedStyle.WB_BREAK_WORD
                    || s.overflowWrap == ComputedStyle.OW_ANYWHERE) {
                for (int i = 0; i < text.length(); ) {
                    int cp = text.codePointAt(i);
                    int n = Character.charCount(cp);
                    if (cp != ' ' && cp != '\t' && cp != '\n' && cp != '\r' && cp != '\f') {
                        longest = Math.max(longest, measureRunWidth(text.substring(i, i + n), s, m));
                    }
                    i += n;
                }
                return snap(longest);
            }
            for (String w : text.split("[ \\t\\n\\r\\f]+")) {
                if (!w.isEmpty()) {
                    longest = Math.max(longest, measureRunWidth(w, s, m));
                }
            }
            return snap(longest);
        }
    }

    /* ====================================================================== Minimal Recursive-Descent JSON Codec */

    static final class Json {
        private final String s;
        private int pos;

        private Json(String s) { this.s = s; }

        static Object parse(String text) {
            Json p = new Json(text);
            Object v = p.readValue();
            p.skipWs();
            if (p.pos != p.s.length()) {
                throw new IllegalArgumentException("Trailing JSON content at offset " + p.pos);
            }
            return v;
        }

        private void skipWs() {
            while (pos < s.length()) {
                char c = s.charAt(pos);
                if (c == ' ' || c == '\t' || c == '\n' || c == '\r') pos++;
                else break;
            }
        }

        private Object readValue() {
            skipWs();
            if (pos >= s.length()) throw new IllegalArgumentException("Unexpected end of JSON");
            char c = s.charAt(pos);
            if (c == '{') return readObject();
            if (c == '[') return readArray();
            if (c == '"') return readString();
            if (c == 't') { expect("true"); return Boolean.TRUE; }
            if (c == 'f') { expect("false"); return Boolean.FALSE; }
            if (c == 'n') { expect("null"); return null; }
            if (c == '-' || (c >= '0' && c <= '9')) return readNumber();
            throw new IllegalArgumentException("Unexpected JSON char '" + c + "' at offset " + pos);
        }

        private void expect(String kw) {
            if (!s.startsWith(kw, pos)) {
                throw new IllegalArgumentException("Expected '" + kw + "' at offset " + pos);
            }
            pos += kw.length();
        }

        private Map<String, Object> readObject() {
            pos++; // '{'
            Map<String, Object> map = new LinkedHashMap<String, Object>();
            skipWs();
            if (pos < s.length() && s.charAt(pos) == '}') {
                pos++;
                return map;
            }
            while (true) {
                skipWs();
                if (pos >= s.length() || s.charAt(pos) != '"') {
                    throw new IllegalArgumentException("Expected object key string at offset " + pos);
                }
                String key = readString();
                skipWs();
                if (pos >= s.length() || s.charAt(pos) != ':') {
                    throw new IllegalArgumentException("Expected ':' at offset " + pos);
                }
                pos++;
                Object val = readValue();
                map.put(key, val);
                skipWs();
                if (pos >= s.length()) throw new IllegalArgumentException("Unterminated JSON object");
                char sep = s.charAt(pos++);
                if (sep == '}') break;
                if (sep != ',') throw new IllegalArgumentException("Expected ',' or '}' at offset " + (pos - 1));
            }
            return map;
        }

        private List<Object> readArray() {
            pos++; // '['
            List<Object> list = new ArrayList<Object>();
            skipWs();
            if (pos < s.length() && s.charAt(pos) == ']') {
                pos++;
                return list;
            }
            while (true) {
                list.add(readValue());
                skipWs();
                if (pos >= s.length()) throw new IllegalArgumentException("Unterminated JSON array");
                char sep = s.charAt(pos++);
                if (sep == ']') break;
                if (sep != ',') throw new IllegalArgumentException("Expected ',' or ']' at offset " + (pos - 1));
            }
            return list;
        }

        private String readString() {
            pos++; // '"'
            StringBuilder sb = new StringBuilder();
            while (pos < s.length()) {
                char c = s.charAt(pos++);
                if (c == '"') return sb.toString();
                if (c == '\\') {
                    if (pos >= s.length()) throw new IllegalArgumentException("Unterminated escape in JSON string");
                    char esc = s.charAt(pos++);
                    switch (esc) {
                        case '"': sb.append('"'); break;
                        case '\\': sb.append('\\'); break;
                        case '/': sb.append('/'); break;
                        case 'b': sb.append('\b'); break;
                        case 'f': sb.append('\f'); break;
                        case 'n': sb.append('\n'); break;
                        case 'r': sb.append('\r'); break;
                        case 't': sb.append('\t'); break;
                        case 'u': {
                            if (pos + 4 > s.length()) throw new IllegalArgumentException("Short \\u escape");
                            int hex = Integer.parseInt(s.substring(pos, pos + 4), 16);
                            pos += 4;
                            sb.append((char) hex);
                            break;
                        }
                        default:
                            throw new IllegalArgumentException("Invalid JSON escape \\" + esc);
                    }
                } else {
                    sb.append(c);
                }
            }
            throw new IllegalArgumentException("Unterminated JSON string");
        }

        private Double readNumber() {
            int start = pos;
            if (s.charAt(pos) == '-') pos++;
            while (pos < s.length() && isDigit(s.charAt(pos))) pos++;
            if (pos < s.length() && s.charAt(pos) == '.') {
                pos++;
                while (pos < s.length() && isDigit(s.charAt(pos))) pos++;
            }
            if (pos < s.length() && (s.charAt(pos) == 'e' || s.charAt(pos) == 'E')) {
                pos++;
                if (pos < s.length() && (s.charAt(pos) == '+' || s.charAt(pos) == '-')) pos++;
                while (pos < s.length() && isDigit(s.charAt(pos))) pos++;
            }
            return Double.valueOf(Double.parseDouble(s.substring(start, pos)));
        }

        private static boolean isDigit(char c) { return c >= '0' && c <= '9'; }

        static String stringify(Object value, boolean pretty) {
            StringBuilder sb = new StringBuilder(4096);
            writeJson(sb, value, pretty ? 0 : -1);
            if (pretty) sb.append('\n');
            return sb.toString();
        }

        @SuppressWarnings("unchecked")
        private static void writeJson(StringBuilder sb, Object v, int indent) {
            if (v == null) {
                sb.append("null");
            } else if (v instanceof Boolean) {
                sb.append(((Boolean) v).booleanValue() ? "true" : "false");
            } else if (v instanceof Number) {
                double d = ((Number) v).doubleValue();
                if (Double.isNaN(d) || Double.isInfinite(d) || Math.abs(d) < 1e-9) {
                    sb.append("0.0");
                } else if (Math.floor(d) == d && Math.abs(d) < 1e12) {
                    sb.append((long) d).append(".0");
                } else {
                    String fs = String.format(Locale.ROOT, "%.4f", Double.valueOf(d));
                    int end = fs.length();
                    while (end > 2 && fs.charAt(end - 1) == '0' && fs.charAt(end - 2) != '.') end--;
                    sb.append(fs, 0, end);
                }
            } else if (v instanceof String) {
                writeEscaped(sb, (String) v);
            } else if (v instanceof List) {
                List<Object> list = (List<Object>) v;
                sb.append('[');
                for (int i = 0; i < list.size(); i++) {
                    if (i > 0) sb.append(indent >= 0 ? ", " : ",");
                    writeJson(sb, list.get(i), -1);
                }
                sb.append(']');
            } else if (v instanceof Map) {
                Map<String, Object> map = (Map<String, Object>) v;
                if (map.isEmpty()) {
                    sb.append("{}");
                    return;
                }
                sb.append('{');
                int nextIndent = indent >= 0 ? indent + 2 : -1;
                int idx = 0;
                for (Map.Entry<String, Object> e : map.entrySet()) {
                    if (idx++ > 0) sb.append(',');
                    if (indent >= 0) {
                        sb.append('\n');
                        for (int s = 0; s < nextIndent; s++) sb.append(' ');
                    }
                    writeEscaped(sb, e.getKey());
                    sb.append(indent >= 0 ? ": " : ":");
                    writeJson(sb, e.getValue(), nextIndent);
                }
                if (indent >= 0) {
                    sb.append('\n');
                    for (int s = 0; s < indent; s++) sb.append(' ');
                }
                sb.append('}');
            } else {
                writeEscaped(sb, String.valueOf(v));
            }
        }

        private static void writeEscaped(StringBuilder sb, String str) {
            sb.append('"');
            for (int i = 0; i < str.length(); i++) {
                char c = str.charAt(i);
                switch (c) {
                    case '"': sb.append("\\\""); break;
                    case '\\': sb.append("\\\\"); break;
                    case '\b': sb.append("\\b"); break;
                    case '\f': sb.append("\\f"); break;
                    case '\n': sb.append("\\n"); break;
                    case '\r': sb.append("\\r"); break;
                    case '\t': sb.append("\\t"); break;
                    default:
                        if (c < 0x20) {
                            sb.append(String.format(Locale.ROOT, "\\u%04x", Integer.valueOf(c)));
                        } else {
                            sb.append(c);
                        }
                        break;
                }
            }
            sb.append('"');
        }
    }

    /* ====================================================================== File & Map Helpers (API 1) */

    static byte[] readFileBytes(File f) throws IOException {
        InputStream in = new FileInputStream(f);
        try {
            ByteArrayOutputStream bos = new ByteArrayOutputStream();
            byte[] buf = new byte[16384];
            int n;
            while ((n = in.read(buf)) > 0) bos.write(buf, 0, n);
            return bos.toByteArray();
        } finally {
            in.close();
        }
    }

    static void writeFileBytes(File f, byte[] data) throws IOException {
        FileOutputStream out = new FileOutputStream(f);
        try {
            out.write(data);
            out.flush();
        } finally {
            out.close();
        }
    }

    static String optString(Map<String, Object> m, String key, String def) {
        if (m == null) return def;
        Object v = m.get(key);
        return v == null ? def : String.valueOf(v);
    }

    static String optNullableString(Map<String, Object> m, String key) {
        if (m == null) return null;
        Object v = m.get(key);
        return v == null ? null : String.valueOf(v);
    }

    static float optFloat(Map<String, Object> m, String key, float def) {
        if (m == null) return def;
        Object v = m.get(key);
        if (v instanceof Number) return ((Number) v).floatValue();
        if (v instanceof String) {
            try { return Float.parseFloat((String) v); } catch (NumberFormatException ignored) {}
        }
        return def;
    }

    static boolean optBoolean(Map<String, Object> m, String key, boolean def) {
        if (m == null) return def;
        Object v = m.get(key);
        if (v instanceof Boolean) return ((Boolean) v).booleanValue();
        if (v instanceof String) return Boolean.parseBoolean((String) v);
        return def;
    }

    @SuppressWarnings("unchecked")
    static List<Object> optList(Map<String, Object> m, String key) {
        if (m == null) return Collections.emptyList();
        Object v = m.get(key);
        return v instanceof List ? (List<Object>) v : Collections.emptyList();
    }

    @SuppressWarnings("unchecked")
    static Map<String, Object> optMap(Map<String, Object> m, String key) {
        if (m == null) return null;
        Object v = m.get(key);
        return v instanceof Map ? (Map<String, Object>) v : null;
    }
}
