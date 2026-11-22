package dev.lakeport.runtime.css;

import java.util.Collections;
import java.util.List;

/**
 * The element view the cascade needs: tag kind, classes, {@code data-*} attributes, pseudo-class state, the
 * element-attached (inline) custom properties from LPST {@code varCount}, and the style parent (the synthetic
 * document element is the parent of every Reply2 root; it is the only node matched by {@code :root}).
 */
public interface StyledNode {
    int HOVER = 1, FOCUS = 2, ACTIVE = 4, DISABLED = 8;
    int BEFORE = 0x10, AFTER = 0x20, PLACEHOLDER = 0x40;
    int PSEUDO_CLASS_MASK = 0x0f, PSEUDO_ELEMENT_MASK = 0x70;

    /** {@link TagKind} wire kind 0..14, {@link TagKind#DOCUMENT}, {@link TagKind#BODY} or {@link TagKind#RAW_TEXT}. */
    int tagKind();

    StyledNode styleParent();

    /** Originating element for generated pseudo selectors; ordinary elements return themselves. */
    default StyledNode selectorOrigin() { return this; }

    /** Ordered child nodes (used by {@code :has()} and sibling combinators); empty when omitted. */
    default List<? extends StyledNode> styleChildren() {
        return Collections.emptyList();
    }

    /** Optional element ID attribute for CSS {@code #id} matching, or null when absent. */
    default String elementId() {
        return null;
    }

    /** Independent standard-attribute context: null value means known absent only when available. */
    final class AttributeValue {
        public final boolean available;
        public final String value;
        private AttributeValue(boolean available, String value) { this.available=available; this.value=value; }
        public static AttributeValue unknown() { return new AttributeValue(false,null); }
        public static AttributeValue absent() { return new AttributeValue(true,null); }
        public static AttributeValue present(String value) { if(value==null)throw new IllegalArgumentException("attribute value");return new AttributeValue(true,value); }
    }
    default AttributeValue standardAttribute(String name) {
        String id="id".equals(name)?elementId():null;
        return id!=null ? AttributeValue.present(id) : AttributeValue.unknown();
    }

    boolean hasClass(String name);

    /** Distinct class tokens (rule-index lookup). */
    List<String> classList();

    /** Value of {@code data-<name>}, or null when absent. */
    String dataAttr(String name);

    /** Bitwise-or of {@link #HOVER}..{@link #DISABLED} and optional {@link #BEFORE}/{@link #AFTER}. */
    int pseudoState();

    /** Element-attached custom properties: {name ("--x"), raw value} pairs in LPST order (later wins). */
    List<String[]> inlineCustomProperties();
}
