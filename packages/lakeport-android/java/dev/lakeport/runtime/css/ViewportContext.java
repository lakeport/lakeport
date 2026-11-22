package dev.lakeport.runtime.css;

/**
 * Media/viewport inputs of the cascade: viewport size in dp (== CSS px), display density (px per dp, used only by
 * native view mapping), dark/light scheme and the user font scale (Android accessibility text size; applied to
 * text measurement and native text size so layout and drawing agree).
 */
public final class ViewportContext {
    public final float widthDp, heightDp, density, fontScale;
    public final boolean dark, hoverCapable, print, reducedMotion, anyHover;
    /** pointer: 0 none, 1 coarse, 2 fine; anyPointer: bit0 coarse, bit1 fine. */
    public final int pointer, anyPointer;

    public ViewportContext(float widthDp, float heightDp, float density, boolean dark) {
        this(widthDp, heightDp, density, dark, 1f);
    }

    public ViewportContext(float widthDp, float heightDp, float density, boolean dark, float fontScale) {
        this(widthDp, heightDp, density, dark, fontScale, false);
    }

    public ViewportContext(float widthDp, float heightDp, float density, boolean dark, float fontScale, boolean hoverCapable) {
        this(widthDp, heightDp, density, dark, fontScale, false, false, hoverCapable,
                hoverCapable ? 2 : 1, hoverCapable, hoverCapable ? 2 : 1);
    }

    public ViewportContext(float widthDp, float heightDp, float density, boolean dark, float fontScale,
            boolean print, boolean reducedMotion, boolean hoverCapable, int pointer, boolean anyHover, int anyPointer) {
        if (pointer < 0 || pointer > 2 || anyPointer < 0 || anyPointer > 3) throw new IllegalArgumentException("pointer capability");
        this.print = print; this.reducedMotion = reducedMotion; this.pointer = pointer;
        this.anyHover = anyHover; this.anyPointer = anyPointer;
        this.hoverCapable = hoverCapable;
        this.widthDp = widthDp;
        this.heightDp = heightDp;
        this.density = density;
        this.dark = dark;
        this.fontScale = fontScale > 0 ? fontScale : 1f;
    }

    public ViewportContext withSize(float w, float h) { return new ViewportContext(w, h, density, dark, fontScale, print, reducedMotion, hoverCapable, pointer, anyHover, anyPointer); }

    public ViewportContext withDark(boolean d) { return new ViewportContext(widthDp, heightDp, density, d, fontScale, print, reducedMotion, hoverCapable, pointer, anyHover, anyPointer); }

    public boolean sameMedia(ViewportContext o) {
        return o != null && o.widthDp == widthDp && o.heightDp == heightDp && o.dark == dark && o.density == density && o.fontScale == fontScale && o.hoverCapable == hoverCapable && o.print == print && o.reducedMotion == reducedMotion
                && o.pointer == pointer && o.anyHover == anyHover && o.anyPointer == anyPointer;
    }

    public boolean matchesRequirements(int mask) {
        boolean[] values = {!print, print, reducedMotion, !reducedMotion, hoverCapable, !hoverCapable,
                pointer == 0, pointer == 1, pointer == 2, anyHover, !anyHover,
                anyPointer == 0, (anyPointer & 1) != 0, (anyPointer & 2) != 0};
        if ((mask & ~0x3fff) != 0) return false;
        for (int i = 0; i < values.length; i++) if ((mask & (1 << i)) != 0 && !values[i]) return false;
        return true;
    }

    @Override
    public String toString() {
        return "viewport(" + widthDp + "x" + heightDp + "dp, density " + density + ", " + (dark ? "dark" : "light") + ")";
    }
}
