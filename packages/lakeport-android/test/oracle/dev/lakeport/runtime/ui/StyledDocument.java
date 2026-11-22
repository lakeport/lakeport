package dev.lakeport.runtime.ui;

import dev.lakeport.runtime.ViewMirror;
import dev.lakeport.runtime.css.ComputedStyle;
import dev.lakeport.runtime.css.CssCascadeResolver;
import dev.lakeport.runtime.css.CssInteractionState;
import dev.lakeport.runtime.css.StyledNode;
import dev.lakeport.runtime.css.TagKind;
import dev.lakeport.runtime.css.ViewportContext;
import dev.lakeport.runtime.layout.FlexGridLayoutEngine;
import dev.lakeport.runtime.layout.LayoutNode;
import dev.lakeport.runtime.plugin.LakeportPluginRegistry;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Platform-free document model joining the Reply2 {@link ViewMirror} tree, the LPST style records and host-local
 * element state (pseudo-classes, synthetic {@code data-*} attributes) into the {@link StyledNode} tree the
 * cascade evaluates and the {@link LayoutNode} tree the layout engine sizes. The Android renderer and the host
 * JVM tests drive the identical object.
 *
 * <p>Element mapping: a Reply2 group without an LPST record is a {@code div}, a text node without one is CSS
 * anonymous text (inherits, matches no selector), buttons and inputs default to {@code button}/{@code input}.
 * The synthetic document element (matched by {@code :root}) parents every Reply2 root, ordered by node id.
 * Synthetic attributes: {@code data-invalid="true"} on inputs that carry a Reply2 error, and during native
 * drag-and-drop {@code data-dragging} on the source and {@code data-drop-active} on the hovered drop target
 * (LPST attributes of the same name take precedence).
 */
public final class StyledDocument {
    public final class Element implements StyledNode {
        public final long id;
        final Element pseudoHost;
        final int pseudoElementBit;
        ViewMirror.Node node;
        ElementPresentation record;
        Element parent;
        Element beforeEl, afterEl;
        final List<Element> domChildren = new ArrayList<Element>();
        final List<Element> children = new ArrayList<Element>();
        int pseudo;
        final Map<String, String> synthetic = new HashMap<String, String>();
        public ComputedStyle computed;
        public final LayoutNode layout;
        float nativeIntrinsicW = Float.NaN, nativeIntrinsicH = Float.NaN;

        Element(long id, int kind) {
            this(id, kind, null, 0);
        }

        Element(long id, int kind, Element pseudoHost, int pseudoElementBit) {
            this.id = id;
            this.pseudoHost = pseudoHost;
            this.pseudoElementBit = pseudoElementBit;
            this.layout = new LayoutNode(id, kind);
        }

        public ViewMirror.Node node() { return node; }

        public ElementPresentation record() { return record; }

        public Element parent() { return parent; }

        public List<Element> children() { return Collections.unmodifiableList(children); }

        public List<Element> domChildren() { return Collections.unmodifiableList(domChildren); }

        public boolean isPseudoElement() { return pseudoHost != null; }

        public Element beforeElement() {
            return beforeEl != null && elements.containsKey(beforeEl.id) ? beforeEl : null;
        }

        public Element afterElement() {
            return afterEl != null && elements.containsKey(afterEl.id) ? afterEl : null;
        }

        public boolean isDocument() { return node == null && pseudoHost == null; }

        public String type() {
            if (pseudoHost != null) return layout.kind == LayoutNode.TEXT ? "text" : "group";
            return node == null ? "document" : node.type;
        }

        @Override
        public int tagKind() {
            if (pseudoHost != null) return pseudoHost.tagKind();
            if (node == null) return TagKind.DOCUMENT;
            if (record != null) return record.tagKind;
            if (node.isGroup()) return TagKind.DIV;
            if (node.isButton()) return TagKind.BUTTON;
            if (node.isInput()) return TagKind.INPUT;
            return TagKind.RAW_TEXT;
        }

        @Override
        public StyledNode styleParent() { return pseudoHost != null ? pseudoHost.parent : parent; }

        @Override
        public StyledNode selectorOrigin() { return pseudoHost != null ? pseudoHost : this; }

        @Override
        public List<? extends StyledNode> styleChildren() {
            return pseudoHost != null ? Collections.<Element>emptyList() : domChildren;
        }

        @Override
        public boolean hasClass(String name) {
            if (pseudoHost != null) return pseudoHost.hasClass(name);
            return record != null && record.classes.contains(name);
        }

        @Override
        public List<String> classList() {
            if (pseudoHost != null) return pseudoHost.classList();
            return record == null ? Collections.<String>emptyList() : record.classes;
        }

        @Override
        public String dataAttr(String name) {
            if (pseudoHost != null) return pseudoHost.dataAttr(name);
            String v=null;
            if(record!=null)for(String[] attr:record.attrs)if(dev.lakeport.runtime.css.CssSelector.asciiLower(attr[0]).equals(dev.lakeport.runtime.css.CssSelector.asciiLower(name)))v=attr[1];
            return v != null ? v : synthetic.get(name);
        }

        @Override
        public StyledNode.AttributeValue standardAttribute(String name) {
            if (pseudoHost != null) return pseudoHost.standardAttribute(name);
            if ("disabled".equals(name) && node != null && (node.isButton() || node.isInput()))
                return node.enabled ? StyledNode.AttributeValue.absent() : StyledNode.AttributeValue.present("");
            return StyledNode.AttributeValue.unknown();
        }

        @Override
        public int pseudoState() {
            if (pseudoHost != null) return (pseudoHost.pseudoState() & PSEUDO_CLASS_MASK) | pseudoElementBit;
            int p = (pseudo & ~CssInteractionState.ACTIONS) | interaction.flags(this);
            if (node != null && (node.isButton() || node.isInput()) && !node.enabled) p |= DISABLED;
            return p;
        }

        @Override
        public List<String[]> inlineCustomProperties() {
            if (pseudoHost != null) return null;
            return record == null ? null : record.vars;
        }

        public boolean draggable() { return record != null && record.draggable(); }

        public boolean dropTarget() { return record != null && record.dropTarget(); }

        public boolean multiline() {
            return node != null && node.isInput() && record != null && (record.multiline() || record.tagKind == TagKind.TEXTAREA);
        }

        public String placeholder() {
            if (record != null) return record.placeholder;
            return node != null && node.label != null ? node.label : "";
        }

        @Override
        public String toString() {
            String suffix = pseudoElementBit == BEFORE ? "::before" : pseudoElementBit == AFTER ? "::after" : "";
            return TagKind.name(tagKind()) + "#" + id + classList() + suffix;
        }
    }

    private final ViewMirror mirror;
    private CssCascadeResolver resolver;
    private final Map<Long, Element> elements = new HashMap<Long, Element>();
    private final List<Long> removedPseudos = new ArrayList<Long>();
    public final Element document;
    private ViewportContext lastViewport;
    private final CssInteractionState interaction=new CssInteractionState();

    public StyledDocument(ViewMirror mirror, CssCascadeResolver resolver) {
        this.mirror = mirror;
        this.resolver = resolver;
        this.document = new Element(-1, LayoutNode.BOX);
    }

    public CssCascadeResolver resolver() { return resolver; }

    /** Hot-swaps the active cascade resolver (used by HMR without resetting session state). */
    public void setResolver(CssCascadeResolver resolver) {
        if (resolver != null) this.resolver = resolver;
    }

    public Element element(long id) { return elements.get(id); }

    public int size() { return elements.size(); }

    /** Drains ids of pseudo-elements deactivated during {@link #restyle} so renderers can detach their views. */
    public List<Long> drainRemovedPseudos() {
        if (removedPseudos.isEmpty()) return Collections.emptyList();
        List<Long> out = new ArrayList<Long>(removedPseudos);
        removedPseudos.clear();
        return out;
    }

    static int layoutKind(ViewMirror.Node n) {
        if (n.isGroup()) return LayoutNode.BOX;
        if (n.isText()) return LayoutNode.TEXT;
        if (n.isButton()) return n.element == null ? LayoutNode.BUTTON : LayoutNode.BOX;
        return LayoutNode.INPUT;
    }

    /** Re-synchronises elements with the mirror + style table (after every commit). Returns removed ids. */
    public List<Long> rebuild() {
        List<Long> removed = new ArrayList<Long>();
        Map<Long, Boolean> live = new HashMap<Long, Boolean>();
        document.domChildren.clear();
        document.children.clear();
        document.layout.children.clear();
        for (ViewMirror.Node r : mirror.roots()) attach(document, r, live);
        for (Long id : new ArrayList<Long>(elements.keySet())) {
            if (!live.containsKey(id)) {
                elements.remove(id);
                removed.add(id);
            }
        }
        removedPseudos.removeAll(removed);
        interaction.clear();
        for(Element e:elements.values())if(!e.isPseudoElement())interaction.changed(e,0,e.pseudo);
        return removed;
    }

    private void attach(Element parent, ViewMirror.Node n, Map<Long, Boolean> live) {
        Element e = elements.get(n.id);
        if (e == null || e.isPseudoElement() || !e.type().equals(n.type) || e.layout.kind != layoutKind(n)) {
            e = new Element(n.id, layoutKind(n));
            elements.put(n.id, e);
        }
        live.put(n.id, Boolean.TRUE);
        if (e.beforeEl != null && elements.containsKey(e.beforeEl.id)) live.put(e.beforeEl.id, Boolean.TRUE);
        if (e.afterEl != null && elements.containsKey(e.afterEl.id)) live.put(e.afterEl.id, Boolean.TRUE);
        e.node = n;
        e.record = n.element == null ? null : new ElementPresentation(n.element);
        e.parent = parent;
        parent.domChildren.add(e);
        parent.children.add(e);
        parent.layout.add(e.layout);
        e.domChildren.clear();
        e.children.clear();
        e.layout.children.clear();
        if (n.isInput()) {
            if (n.error != null && !n.error.isEmpty()) e.synthetic.put("invalid", "true");
            else e.synthetic.remove("invalid");
        }
        for (Long c : n.children) attach(e, mirror.get(c), live);
    }

    /** Computes every element's style (pre-order, parent first), including active {@code ::before}/{@code ::after}. */
    public void restyle(ViewportContext vp) {
        lastViewport = vp;
        restyle(document, null, vp);
    }

    private void restyle(Element e, ComputedStyle parent, ViewportContext vp) {
        e.computed = resolver.compute(e, parent, vp);
        if (e.tagKind() == TagKind.RAW_TEXT && parent != null) {
            // Anonymous text is the inline content of its block container: line clamping and text-overflow are
            // the container's (same rule as the layout oracle).
            e.computed.lineClamp = parent.lineClamp;
            e.computed.textOverflowEllipsis = parent.textOverflowEllipsis;
        }
        LayoutNode l = e.layout;
        l.style = e.computed;
        boolean real = e.pseudoHost == null && e.node != null;
        l.svgViewBox = real && e.node.isGroup() ? SvgModel.parseViewBox(SemanticElement.svg(e,"viewBox")) : null;
        l.svgShape = real && SemanticElement.is(e,"svg") && e.parent != null
                && (e.parent.layout.svgViewBox != null || e.parent.layout.svgShape);
        String nvType = real && e.node.isGroup() && l.svgViewBox == null && !l.svgShape
                ? (SemanticElement.is(e,"nativeView") ? SemanticElement.field(e,1) : null) : null;
        boolean hasNativeView = nvType != null && !nvType.isEmpty()
                && LakeportPluginRegistry.getInstance().getViewFactory(nvType) != null;
        boolean isImg = real && e.node.isGroup() && l.svgViewBox == null && !l.svgShape && !hasNativeView
                && SemanticElement.is(e,"image");
        if (l.svgViewBox != null) {
            float sw = SvgModel.parseDimension(SemanticElement.svg(e,"width"));
            float sh = SvgModel.parseDimension(SemanticElement.svg(e,"height"));
            l.intrinsicW = sw;
            l.intrinsicH = sh;
            l.intrinsicRatio = Float.NaN;
            l.replaced = l.isSvg() || !Float.isNaN(sw) || !Float.isNaN(sh);
        } else if (isImg) {
            float iw = SvgModel.parseDimension(SemanticElement.field(e,4));
            float ih = SvgModel.parseDimension(SemanticElement.field(e,5));
            l.intrinsicW = iw;
            l.intrinsicH = ih;
            l.intrinsicRatio = (!Float.isNaN(iw) && iw > 0f && !Float.isNaN(ih) && ih > 0f) ? (iw / ih) : Float.NaN;
            l.replaced = true;
        } else if (hasNativeView) {
            l.intrinsicW = e.nativeIntrinsicW;
            l.intrinsicH = e.nativeIntrinsicH;
            l.intrinsicRatio = Float.NaN;
            l.replaced = true;
        } else {
            l.intrinsicW = Float.NaN;
            l.intrinsicH = Float.NaN;
            l.intrinsicRatio = Float.NaN;
            l.replaced = false;
        }
        if (e.pseudoHost != null) {
            if (l.kind == LayoutNode.TEXT) l.text = e.computed.content == null ? "" : e.computed.content;
            return;
        }
        if (e.node != null) {
            ViewMirror.Node n = e.node;
            if (n.isText()) l.text = n.value == null ? "" : n.value;
            else if (n.isButton()) l.text = n.element == null && n.label != null ? n.label : ""; // typed accessible label is never visible content
            else if (n.isInput()) {
                l.text = n.value == null ? "" : n.value;
                l.placeholder = e.placeholder();
                e.computed.placeholderStyle=resolver.computePlaceholder(e,e.computed,vp);
                l.multiline = e.multiline();
                l.errorText = e.record == null ? n.error : null;
            }
        }
        if (hasNativeView) {
            deactivatePseudo(e.beforeEl);
            deactivatePseudo(e.afterEl);
            e.children.clear();
            l.children.clear();
            return;
        }
        boolean canPseudo = e.node != null && e.node.isGroup() && (resolver.hasBeforeRules() || resolver.hasAfterRules());
        Element before = canPseudo ? syncPseudo(e, true, vp) : null;
        Element after = canPseudo ? syncPseudo(e, false, vp) : null;
        if (!canPseudo) {
            deactivatePseudo(e.beforeEl);
            deactivatePseudo(e.afterEl);
        }
        e.children.clear();
        l.children.clear();
        if (before != null) {
            e.children.add(before);
            l.add(before.layout);
        }
        for (Element c : e.domChildren) {
            e.children.add(c);
            l.add(c.layout);
            restyle(c, e.computed, vp);
        }
        if (after != null) {
            e.children.add(after);
            l.add(after.layout);
        }
    }

    private Element syncPseudo(Element host, boolean before, ViewportContext vp) {
        if (before ? !resolver.hasBeforeRules() : !resolver.hasAfterRules()) {
            deactivatePseudo(before ? host.beforeEl : host.afterEl);
            return null;
        }
        long pid = before ? -(host.id * 2L + 2L) : -(host.id * 2L + 3L);
        int bit = before ? StyledNode.BEFORE : StyledNode.AFTER;
        Element pe = before ? host.beforeEl : host.afterEl;
        if (pe == null) {
            pe = new Element(pid, LayoutNode.BOX, host, bit);
            if (before) host.beforeEl = pe;
            else host.afterEl = pe;
        }
        pe.parent = host;
        ComputedStyle pcs = resolver.compute(pe, host.computed, vp);
        if (pcs.content == null || pcs.isNone()) {
            deactivatePseudo(pe);
            return null;
        }
        int wantKind = pcs.content.isEmpty() ? LayoutNode.BOX : LayoutNode.TEXT;
        if (pe.layout.kind != wantKind) {
            pe = new Element(pid, wantKind, host, bit);
            pe.parent = host;
            if (before) host.beforeEl = pe;
            else host.afterEl = pe;
        }
        pe.computed = pcs;
        pe.layout.style = pcs;
        if (wantKind == LayoutNode.TEXT) pe.layout.text = pcs.content;
        elements.put(pid, pe);
        removedPseudos.remove(Long.valueOf(pid));
        return pe;
    }

    private void deactivatePseudo(Element pe) {
        if (pe != null && elements.remove(pe.id) != null) removedPseudos.add(pe.id);
    }

    /** restyle + layout for a viewport. */
    public void layout(FlexGridLayoutEngine engine, ViewportContext vp) {
        restyle(vp);
        engine.layout(document.layout, vp.widthDp, vp.heightDp);
    }

    public ViewportContext viewport() { return lastViewport; }

    /** Sets or clears a pseudo-class bit (hover / focus / active); returns true when it changed. */
    public boolean setPseudo(long id, int flag, boolean on) {
        Element e = elements.get(id);
        if (e == null || e.isPseudoElement()) return false;
        flag &= StyledNode.PSEUDO_CLASS_MASK;
        int before = e.pseudo;
        e.pseudo = on ? before | flag : before & ~flag;
        if(before==e.pseudo)return false;
        interaction.changed(e,before,e.pseudo);
        return true;
    }

    /** Sets (value != null) or clears a synthetic data attribute; returns true when it changed. */
    public boolean setSynthetic(long id, String name, String value) {
        Element e = elements.get(id);
        if (e == null || e.isPseudoElement()) return false;
        String before = e.synthetic.get(name);
        if (value == null) e.synthetic.remove(name);
        else e.synthetic.put(name, value);
        return before == null ? value != null : !before.equals(value);
    }

    /** Nearest drop-target element at or above {@code id}, or null. */
    public Element dropTargetFor(long id) {
        for (Element e = elements.get(id); e != null && !e.isDocument(); e = e.parent) if (e.dropTarget()) return e;
        return null;
    }

    /** Nearest draggable element at or above {@code id}, or null. */
    public Element draggableFor(long id) {
        for (Element e = elements.get(id); e != null && !e.isDocument(); e = e.parent) if (e.draggable()) return e;
        return null;
    }

    /** Pre-order active elements (document excluded). */
    public List<Element> preorder() {
        List<Element> out = new ArrayList<Element>();
        walk(document, out);
        out.remove(0);
        return out;
    }

    /** Pre-order DOM elements from {@code domChildren} (document excluded, includes suppressed fallback subtrees). */
    public List<Element> domPreorder() {
        List<Element> out = new ArrayList<Element>();
        walkDom(document, out);
        out.remove(0);
        return out;
    }

    private void walk(Element e, List<Element> out) {
        out.add(e);
        for (Element c : e.children) walk(c, out);
    }

    private void walkDom(Element e, List<Element> out) {
        out.add(e);
        for (Element c : e.domChildren) walkDom(c, out);
    }
}
