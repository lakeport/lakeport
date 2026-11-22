package dev.lakeport.runtime.css;

import java.util.Collections;
import java.util.HashMap;
import java.util.Map;
import java.util.TreeMap;

/**
 * Computed custom properties of one element as a persistent chain over its parent's. Unregistered custom properties
 * always inherit; {@code @property}-registered custom properties obey {@code inherits} and fall back to
 * {@code initial-value} when absent or invalid at computed-value time. A name mapped to {@link #INVALID} is the
 * guaranteed-invalid value (e.g. {@code --x: initial} on an unregistered property or a reference cycle).
 */
public final class CustomProperties {
    static final String INVALID = new String("<guaranteed-invalid>");
    public static final CustomProperties EMPTY = new CustomProperties(null, Collections.<String, String>emptyMap(),
            Collections.<String, LpCssStylesheet.PropertyRegistration>emptyMap());

    final CustomProperties parent;
    final Map<String, String> own;
    final Map<String, LpCssStylesheet.PropertyRegistration> registrations;

    CustomProperties(CustomProperties parent, Map<String, String> own) {
        this(parent, own, parent != null ? parent.registrations : Collections.<String, LpCssStylesheet.PropertyRegistration>emptyMap());
    }

    CustomProperties(CustomProperties parent, Map<String, String> own,
            Map<String, LpCssStylesheet.PropertyRegistration> registrations) {
        this.parent = parent;
        this.own = own;
        this.registrations = registrations == null
                ? Collections.<String, LpCssStylesheet.PropertyRegistration>emptyMap()
                : registrations;
    }

    /** Computed value (whitespace-trimmed token string), or null when absent / guaranteed-invalid. */
    public String get(String name) {
        LpCssStylesheet.PropertyRegistration reg = registrations.get(name);
        if (reg != null && !reg.inherits) {
            String v = own.get(name);
            if (v == null || v == INVALID) return reg.initialValue;
            return v;
        }
        for (CustomProperties c = this; c != null; c = c.parent) {
            String v = c.own.get(name);
            if (v != null) return v == INVALID ? (reg != null ? reg.initialValue : null) : v;
        }
        return reg != null ? reg.initialValue : null;
    }

    boolean declaresOwn() { return !own.isEmpty(); }

    /** Flattened view for diagnostics/tests (sorted). */
    public Map<String, String> flatten() {
        Map<String, String> all = new HashMap<String, String>();
        java.util.ArrayList<CustomProperties> chain = new java.util.ArrayList<CustomProperties>();
        for (CustomProperties c = this; c != null; c = c.parent) chain.add(c);
        for (int i = chain.size() - 1; i >= 0; i--) {
            for (Map.Entry<String, String> e : chain.get(i).own.entrySet()) {
                LpCssStylesheet.PropertyRegistration reg = registrations.get(e.getKey());
                if (i > 0 && reg != null && !reg.inherits) continue;
                all.put(e.getKey(), e.getValue());
            }
        }
        for (Map.Entry<String, LpCssStylesheet.PropertyRegistration> e : registrations.entrySet()) {
            String k = e.getKey();
            String v = all.get(k);
            if ((v == null || v == INVALID) && e.getValue().initialValue != null) {
                all.put(k, e.getValue().initialValue);
            }
        }
        Map<String, String> out = new TreeMap<String, String>();
        for (Map.Entry<String, String> e : all.entrySet()) if (e.getValue() != INVALID) out.put(e.getKey(), e.getValue());
        return out;
    }
}
