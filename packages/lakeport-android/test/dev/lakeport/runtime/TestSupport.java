package dev.lakeport.runtime;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Minimal dependency-free check harness + JSON reader/writer for the host suites. */
public final class TestSupport {
    public final String suite;
    public int checks;
    public final List<String> failures = new ArrayList<String>();
    public final Map<String, Object> facts = new LinkedHashMap<String, Object>();
    public final List<String> scenarios = new ArrayList<String>();

    public TestSupport(String suite) { this.suite = suite; }

    public boolean check(String name, boolean ok) {
        checks++;
        if (!ok) {
            failures.add(name);
            System.out.println("  FAIL " + suite + ": " + name);
        }
        return ok;
    }

    public boolean eq(String name, Object expected, Object actual) {
        boolean ok = expected == null ? actual == null : expected.equals(actual);
        return check(name + " (expected " + expected + ", got " + actual + ")", ok);
    }

    public boolean near(String name, double expected, double actual, double eps) {
        return check(name + " (expected " + expected + ", got " + actual + ")", Math.abs(expected - actual) <= eps);
    }

    public boolean near(String name, double expected, double actual) { return near(name, expected, actual, 0.01); }

    public boolean color(String name, int expected, int actual) {
        return check(name + " (expected " + hex(expected) + ", got " + hex(actual) + ")", expected == actual);
    }

    public boolean throwsIt(String name, Runnable r) {
        try {
            r.run();
        } catch (RuntimeException e) {
            return check(name + " -> " + e.getClass().getSimpleName() + ": " + e.getMessage(), true);
        }
        return check(name + " (expected an exception)", false);
    }

    public static String hex(int argb) { return String.format("#%08x", argb); }

    public void scenario(String s) {
        scenarios.add(s);
        System.out.println("  - " + s);
    }

    public boolean ok() { return failures.isEmpty(); }

    public Map<String, Object> toMap() {
        Map<String, Object> m = new LinkedHashMap<String, Object>();
        m.put("suite", suite);
        m.put("checks", checks);
        m.put("failures", failures);
        m.put("pass", failures.isEmpty());
        m.put("scenarios", scenarios);
        m.put("facts", facts);
        return m;
    }

    public static byte[] read(String path) {
        try {
            return Files.readAllBytes(Paths.get(path));
        } catch (IOException e) {
            throw new IllegalStateException("cannot read " + path + ": " + e);
        }
    }

    public static void write(String path, String text) {
        try {
            Path p = Paths.get(path);
            if (p.getParent() != null) Files.createDirectories(p.getParent());
            Files.write(p, text.getBytes(StandardCharsets.UTF_8));
        } catch (IOException e) {
            throw new IllegalStateException("cannot write " + path + ": " + e);
        }
    }

    /* ------------------------------------------------------------------ JSON */

    public static String json(Object o) {
        StringBuilder b = new StringBuilder();
        json(o, b, 0);
        return b.toString();
    }

    @SuppressWarnings("unchecked")
    static void json(Object o, StringBuilder b, int ind) {
        String pad = "\n" + " ".repeat(ind + 1), end = "\n" + " ".repeat(ind);
        if (o == null) b.append("null");
        else if (o instanceof String) quote((String) o, b);
        else if (o instanceof Number || o instanceof Boolean) b.append(o);
        else if (o instanceof Map) {
            Map<String, Object> m = (Map<String, Object>) o;
            if (m.isEmpty()) { b.append("{}"); return; }
            b.append('{');
            int k = 0;
            for (Map.Entry<String, Object> e : m.entrySet()) {
                b.append(k++ > 0 ? "," : "").append(pad);
                quote(e.getKey(), b);
                b.append(": ");
                json(e.getValue(), b, ind + 1);
            }
            b.append(end).append('}');
        } else if (o instanceof List) {
            List<Object> l = (List<Object>) o;
            if (l.isEmpty()) { b.append("[]"); return; }
            b.append('[');
            for (int k = 0; k < l.size(); k++) {
                b.append(k > 0 ? "," : "").append(pad);
                json(l.get(k), b, ind + 1);
            }
            b.append(end).append(']');
        } else quote(String.valueOf(o), b);
    }

    static void quote(String s, StringBuilder b) {
        b.append('"');
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '"' || c == '\\') b.append('\\').append(c);
            else if (c == '\n') b.append("\\n");
            else if (c < 0x20) b.append(String.format("\\u%04x", (int) c));
            else b.append(c);
        }
        b.append('"');
    }

    /** Small strict JSON parser (objects -> LinkedHashMap, arrays -> ArrayList, numbers -> Double). */
    public static Object parseJson(String s) {
        int[] i = {0};
        Object v = value(s, i);
        ws(s, i);
        if (i[0] != s.length()) throw new IllegalStateException("trailing JSON");
        return v;
    }

    static void ws(String s, int[] i) { while (i[0] < s.length() && Character.isWhitespace(s.charAt(i[0]))) i[0]++; }

    static Object value(String s, int[] i) {
        ws(s, i);
        char c = s.charAt(i[0]);
        if (c == '{') {
            Map<String, Object> m = new LinkedHashMap<String, Object>();
            i[0]++;
            ws(s, i);
            if (s.charAt(i[0]) == '}') { i[0]++; return m; }
            while (true) {
                ws(s, i);
                String k = (String) value(s, i);
                ws(s, i);
                i[0]++; // :
                m.put(k, value(s, i));
                ws(s, i);
                if (s.charAt(i[0]++) == '}') return m;
            }
        }
        if (c == '[') {
            List<Object> l = new ArrayList<Object>();
            i[0]++;
            ws(s, i);
            if (s.charAt(i[0]) == ']') { i[0]++; return l; }
            while (true) {
                l.add(value(s, i));
                ws(s, i);
                if (s.charAt(i[0]++) == ']') return l;
            }
        }
        if (c == '"') {
            StringBuilder b = new StringBuilder();
            i[0]++;
            while (true) {
                char d = s.charAt(i[0]++);
                if (d == '"') return b.toString();
                if (d == '\\') {
                    char e = s.charAt(i[0]++);
                    if (e == 'n') b.append('\n');
                    else if (e == 't') b.append('\t');
                    else if (e == 'u') { b.append((char) Integer.parseInt(s.substring(i[0], i[0] + 4), 16)); i[0] += 4; }
                    else b.append(e);
                } else b.append(d);
            }
        }
        if (s.startsWith("true", i[0])) { i[0] += 4; return Boolean.TRUE; }
        if (s.startsWith("false", i[0])) { i[0] += 5; return Boolean.FALSE; }
        if (s.startsWith("null", i[0])) { i[0] += 4; return null; }
        int st = i[0];
        while (i[0] < s.length() && "+-0123456789.eE".indexOf(s.charAt(i[0])) >= 0) i[0]++;
        return Double.parseDouble(s.substring(st, i[0]));
    }
}
