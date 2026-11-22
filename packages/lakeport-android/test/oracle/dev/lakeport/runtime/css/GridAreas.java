package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Parsed {@code grid-template-areas} value (CSS Grid 1 §7.3): an explicit {@code rows x cols} grid of optional
 * rectangular named areas, each exposing 1-based {@code [rowStart, rowEnd)} and {@code [colStart, colEnd)} grid
 * lines plus implicit {@code <area>-start} / {@code <area>-end} line names.
 */
public final class GridAreas {
    public static final class Area {
        /** 1-based grid line indices (e.g. a single cell at (0,0) has rowStart=1, rowEnd=2, colStart=1, colEnd=2). */
        public final int rowStart, rowEnd, colStart, colEnd;

        Area(int rowStart, int rowEnd, int colStart, int colEnd) {
            this.rowStart = rowStart;
            this.rowEnd = rowEnd;
            this.colStart = colStart;
            this.colEnd = colEnd;
        }

        @Override
        public boolean equals(Object o) {
            if (!(o instanceof Area)) return false;
            Area a = (Area) o;
            return rowStart == a.rowStart && rowEnd == a.rowEnd && colStart == a.colStart && colEnd == a.colEnd;
        }

        @Override
        public int hashCode() {
            return (((rowStart * 31 + rowEnd) * 31) + colStart) * 31 + colEnd;
        }
    }

    public final int rows, cols;
    public final Map<String, Area> areas;

    private GridAreas(int rows, int cols, Map<String, Area> areas) {
        this.rows = rows;
        this.cols = cols;
        this.areas = Collections.unmodifiableMap(areas);
    }

    /** Resolves a custom-ident grid line ({@code area}, {@code area-start}, or {@code area-end}); 0 if unknown. */
    public int resolveLine(String ident, boolean column, boolean isStart) {
        if (ident == null) return 0;
        Area direct = areas.get(ident);
        if (direct != null) {
            return column ? (isStart ? direct.colStart : direct.colEnd) : (isStart ? direct.rowStart : direct.rowEnd);
        }
        if (ident.endsWith("-start") && ident.length() > 6) {
            Area a = areas.get(ident.substring(0, ident.length() - 6));
            if (a != null) return column ? a.colStart : a.rowStart;
        }
        if (ident.endsWith("-end") && ident.length() > 4) {
            Area a = areas.get(ident.substring(0, ident.length() - 4));
            if (a != null) return column ? a.colEnd : a.rowEnd;
        }
        return 0;
    }

    /**
     * Parses {@code grid-template-areas}; returns {@link #NONE} sentinel as null for {@code none} when caller checks
     * {@code "none"} first, or a non-null {@link GridAreas} for valid row strings, or null when invalid.
     */
    public static GridAreas parse(String raw) {
        if (raw == null) return null;
        String s = raw.trim();
        if (s.isEmpty()) return null;
        List<List<String>> matrix = new ArrayList<List<String>>();
        int i = 0, n = s.length();
        int cols = -1;
        while (i < n) {
            while (i < n && Character.isWhitespace(s.charAt(i))) i++;
            if (i >= n) break;
            char q = s.charAt(i);
            if (q != '"' && q != '\'') return null;
            i++;
            StringBuilder rowStr = new StringBuilder();
            boolean closed = false;
            while (i < n) {
                char c = s.charAt(i++);
                if (c == q) {
                    closed = true;
                    break;
                }
                if (c == '\\' && i < n) rowStr.append(s.charAt(i++));
                else rowStr.append(c);
            }
            if (!closed) return null;
            List<String> cells = tokenizeRow(rowStr.toString());
            if (cells == null || cells.isEmpty()) return null;
            if (cols < 0) cols = cells.size();
            else if (cells.size() != cols) return null;
            matrix.add(cells);
        }
        if (matrix.isEmpty() || cols <= 0) return null;
        int rows = matrix.size();

        // Validate rectangularity of every named area.
        Map<String, int[]> bounds = new LinkedHashMap<String, int[]>(); // [minR, maxR, minC, maxC, count]
        for (int r = 0; r < rows; r++) {
            List<String> row = matrix.get(r);
            for (int c = 0; c < cols; c++) {
                String cell = row.get(c);
                if (cell == null) continue;
                int[] b = bounds.get(cell);
                if (b == null) {
                    bounds.put(cell, new int[] {r, r, c, c, 1});
                } else {
                    if (r < b[0]) b[0] = r;
                    if (r > b[1]) b[1] = r;
                    if (c < b[2]) b[2] = c;
                    if (c > b[3]) b[3] = c;
                    b[4]++;
                }
            }
        }
        Map<String, Area> areas = new LinkedHashMap<String, Area>();
        for (Map.Entry<String, int[]> e : bounds.entrySet()) {
            int[] b = e.getValue();
            int expected = (b[1] - b[0] + 1) * (b[3] - b[2] + 1);
            if (b[4] != expected) return null; // non-rectangular or disconnected area
            areas.put(e.getKey(), new Area(b[0] + 1, b[1] + 2, b[2] + 1, b[3] + 2));
        }
        return new GridAreas(rows, cols, areas);
    }

    private static List<String> tokenizeRow(String row) {
        List<String> out = new ArrayList<String>();
        int i = 0, n = row.length();
        while (i < n) {
            char c = row.charAt(i);
            if (Character.isWhitespace(c)) {
                i++;
                continue;
            }
            if (c == '.') {
                while (i < n && row.charAt(i) == '.') i++;
                out.add(null);
                continue;
            }
            if (isNameStart(c)) {
                int start = i;
                while (i < n && isNameChar(row.charAt(i))) i++;
                out.add(row.substring(start, i));
                continue;
            }
            return null;
        }
        return out;
    }

    private static boolean isNameStart(char c) {
        return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == '-' || c >= 0x80;
    }

    private static boolean isNameChar(char c) {
        return isNameStart(c) || (c >= '0' && c <= '9');
    }

    /** True when {@code tok} is a valid CSS {@code <custom-ident>} for grid line placement. */
    public static boolean isCustomIdent(String tok) {
        if (tok == null) return false;
        String s = tok.trim();
        if (s.isEmpty() || s.startsWith("--")) return false;
        char c0 = s.charAt(0);
        if (c0 >= '0' && c0 <= '9') return false;
        if (c0 == '-' && s.length() > 1 && s.charAt(1) >= '0' && s.charAt(1) <= '9') return false;
        if (c0 == '-' && s.length() == 1) return false;
        for (int i = 0; i < s.length(); i++) {
            if (!isNameChar(s.charAt(i))) return false;
        }
        String low = CssParse.lower(s);
        return !low.equals("auto") && !low.equals("span") && !low.equals("default")
                && !CssProperties.isGlobalKeyword(low);
    }

    @Override
    public boolean equals(Object o) {
        if (this == o) return true;
        if (!(o instanceof GridAreas)) return false;
        GridAreas g = (GridAreas) o;
        return rows == g.rows && cols == g.cols && areas.equals(g.areas);
    }

    @Override
    public int hashCode() {
        return (rows * 31 + cols) * 31 + areas.hashCode();
    }
}
