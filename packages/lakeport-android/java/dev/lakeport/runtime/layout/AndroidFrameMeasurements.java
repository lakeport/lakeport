package dev.lakeport.runtime.layout;

import android.graphics.Paint;
import android.graphics.Typeface;
import android.os.Build;
import android.text.Layout;
import android.text.SpannableString;
import android.text.Spanned;
import android.text.StaticLayout;
import android.text.TextPaint;
import android.text.style.MetricAffectingSpan;
import android.text.style.ReplacementSpan;
import dev.lakeport.runtime.NativeStyleFrame;
import android.content.res.AssetManager;
import java.io.File;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;

/** Platform font/shaping facts for shared C; no cascade, box layout or font-scale evaluation. */
public final class AndroidFrameMeasurements implements NativeStyleFrame.Measurements {
    private final float density;
    private final AndroidFontEnvironment fonts;
    public AndroidFontEnvironment fonts() { return fonts; }
    private final Thread owner = Thread.currentThread();
    public AndroidFrameMeasurements(float density) { this(null, null, density); }
    public AndroidFrameMeasurements(AssetManager assets, File directory, float density) {
        if (!Float.isFinite(density) || density <= 0) throw new IllegalArgumentException("density");
        this.density = density;
        this.fonts = new AndroidFontEnvironment(assets, directory);
    }
    @Override public void registerFontFaces(byte[] lpffBlob) {
        if (Thread.currentThread() != owner) throw new IllegalStateException("measurement owner thread");
        fonts.registerFontFaces(lpffBlob);
    }
    private TextPaint paint(String family,float effectiveFont,int weight,boolean italic,float spacing,AndroidFontEnvironment.ResolvedFont rf) {
        if(Thread.currentThread()!=owner) throw new IllegalStateException("measurement owner thread");
        if(Thread.currentThread().isInterrupted()) throw new IllegalStateException("measurement cancelled");
        if(!Float.isFinite(effectiveFont) || effectiveFont<=0 || !Float.isFinite(spacing))
            throw new IllegalArgumentException("font metrics request");
        float adjFont = (rf.face != null) ? Math.max(0.1f, effectiveFont * rf.face.sizeAdjust) : effectiveFont;
        TextPaint p=new TextPaint(Paint.ANTI_ALIAS_FLAG);
        p.setTypeface(rf.typeface);
        p.setTextSize(adjFont*density);
        p.setLetterSpacing(spacing/adjFont);
        if (rf.face != null && rf.face.features != null) p.setFontFeatureSettings(rf.face.features);
        if (rf.face != null && rf.face.variations != null && Build.VERSION.SDK_INT >= 26) p.setFontVariationSettings(rf.face.variations);
        return p;
    }
    @Override public float[] font(String family,float size,int weight,boolean italic) {
        AndroidFontEnvironment.ResolvedFont rf = fonts.resolveFont(family, weight, italic, 0x20);
        Paint.FontMetrics metrics=paint(family,size,weight,italic,0,rf).getFontMetrics();
        float rawAsc = -metrics.ascent / density;
        float rawDsc = metrics.descent / density;
        float rawGap = Math.max(0f, metrics.leading / density);
        if (rf.face != null && rf.face.hasMetricOverrides()) {
            float adjAsc = rf.face.hasAscentOverride ? (size * rf.face.ascentOverride) : rawAsc;
            float adjDsc = rf.face.hasDescentOverride ? (size * rf.face.descentOverride) : rawDsc;
            float adjGap = rf.face.hasLineGapOverride ? (size * rf.face.lineGapOverride) : rawGap;
            return new float[]{ adjAsc + 0.5f * adjGap, adjDsc + 0.5f * adjGap, adjAsc + adjDsc + adjGap };
        }
        return new float[]{ rawAsc, rawDsc };
    }
    public static final class FontFaceRunSpan extends MetricAffectingSpan {
        private final Typeface typeface;
        private final float textSizePx;
        private final String features;
        private final String variations;
        public FontFaceRunSpan(Typeface tf, float textSizePx, String features, String variations) {
            this.typeface = tf;
            this.textSizePx = textSizePx;
            this.features = features;
            this.variations = variations;
        }
        private void apply(TextPaint p) {
            p.setTypeface(typeface);
            p.setTextSize(textSizePx);
            if (features != null) p.setFontFeatureSettings(features);
            if (variations != null && Build.VERSION.SDK_INT >= 26) p.setFontVariationSettings(variations);
        }
        @Override public void updateDrawState(TextPaint p) { apply(p); }
        @Override public void updateMeasureState(TextPaint p) { apply(p); }
    }
    private static final class Space extends ReplacementSpan {
        private final float extra;
        Space(float extra) { this.extra=extra; }
        @Override public int getSize(Paint paint,CharSequence text,int start,int end,Paint.FontMetricsInt metrics) {
            if(metrics!=null) paint.getFontMetricsInt(metrics);
            return Math.round(paint.measureText(text,start,end)+extra);
        }
        @Override public void draw(android.graphics.Canvas canvas,CharSequence text,int start,int end,
                float x,int top,int y,int bottom,Paint paint) {
            canvas.drawText(text,start,end,x,y,paint);
        }
    }
    public static final class TabSpacerSpan extends ReplacementSpan {
        private final int widthPx;
        public TabSpacerSpan(int widthPx) { this.widthPx=Math.max(0,widthPx); }
        @Override public int getSize(Paint paint,CharSequence text,int start,int end,Paint.FontMetricsInt metrics) {
            if(metrics!=null) paint.getFontMetricsInt(metrics);
            return widthPx;
        }
        @Override public void draw(android.graphics.Canvas canvas,CharSequence text,int start,int end,
                float x,int top,int y,int bottom,Paint paint) { }
    }
    /** CSS Text 3 §4.2 exact tab stop advance formula (mirrors lp_text_tab_advance in C). */
    public static double tabAdvance(double position,double interval,double minimum) {
        if(!Double.isFinite(position)||!Double.isFinite(interval)||!Double.isFinite(minimum)||interval<=0.0) return 0.0;
        double pos=Math.max(0.0,position);
        double minAdv=Math.max(0.0,minimum);
        double rem=pos%interval;
        if(rem<0.0) rem+=interval;
        double adv=interval-rem;
        if(adv<minAdv) adv+=interval;
        return adv;
    }
    /** Applies CSS word-spacing, tab-size, and positive text-indent spans for measurement and rendering. */
    public static CharSequence shapeTabs(String rawText,TextPaint paint,float density,float wordSpacingCss,
            float tabSize,boolean tabSizeIsLength,boolean preserveTabs) {
        return shapeText(rawText,paint,density,wordSpacingCss,tabSize,tabSizeIsLength,preserveTabs,0f);
    }
    public static CharSequence shapeText(String rawText,TextPaint paint,float density,float wordSpacingCss,
            float tabSize,boolean tabSizeIsLength,boolean preserveTabs,float textIndentCssPx) {
        return shapeTextWithFontFaces(rawText,paint,density,wordSpacingCss,tabSize,tabSizeIsLength,preserveTabs,
                textIndentCssPx,null,null,0f,400,false,null,null);
    }
    public static CharSequence shapeTextWithFontFaces(String rawText,TextPaint paint,float density,float wordSpacingCss,
            float tabSize,boolean tabSizeIsLength,boolean preserveTabs,float textIndentCssPx,
            AndroidFontEnvironment fonts,String family,float baseFontCssPx,int weight,boolean italic,
            String elementFeatures,String elementVariations) {
        boolean rawHasTab=rawText.indexOf('\t')>=0;
        boolean zeroTab=rawHasTab && preserveTabs && !(Float.isFinite(tabSize)&&tabSize>0f);
        String text;
        if(rawHasTab && !preserveTabs) text=rawText.replace('\t',' ');
        else if(zeroTab) text=rawText.replace("\t","");
        else text=rawText;
        boolean hasPreservedTab=rawHasTab && preserveTabs && !zeroTab;
        int indentPx=(Float.isFinite(textIndentCssPx)&&textIndentCssPx>1e-4f)?Math.round(textIndentCssPx*density):0;
        boolean hasUnicodeRange=(fonts!=null && family!=null && fonts.styleHasUnicodeRange(family) && !text.isEmpty());
        if(wordSpacingCss==0f && !hasPreservedTab && indentPx<=0 && !hasUnicodeRange) return text;
        // Substitute U+FFFC for preserved tabs (and optional leading positive text-indent spacer)
        // so Android StaticLayout never intercepts U+0009 with built-in 20px TabStops.
        String body=hasPreservedTab?text.replace('\t','\uFFFC'):text;
        int prefix=indentPx>0?1:0;
        String backing=prefix>0?("\uFFFC"+body):body;
        SpannableString spannable=new SpannableString(backing);
        if(prefix>0) {
            spannable.setSpan(new TabSpacerSpan(indentPx),0,1,0);
        }
        if(hasUnicodeRange) {
            int i = 0;
            int n = body.length();
            while (i < n) {
                int cp = Character.codePointAt(body, i);
                AndroidFontEnvironment.ResolvedFont rf = fonts.resolveFont(family, weight, italic, cp);
                int runStart = i;
                i += Character.charCount(cp);
                while (i < n) {
                    int ncp = Character.codePointAt(body, i);
                    AndroidFontEnvironment.ResolvedFont nrf = fonts.resolveFont(family, weight, italic, ncp);
                    if (nrf.face != rf.face || nrf.typeface != rf.typeface) break;
                    i += Character.charCount(ncp);
                }
                float runSize = (rf.face != null) ? Math.max(0.1f, baseFontCssPx * rf.face.sizeAdjust) : baseFontCssPx;
                String mergedFeat = mergeOpenTypeList(rf.face != null ? rf.face.features : null, elementFeatures);
                String mergedVar = mergeOpenTypeList(rf.face != null ? rf.face.variations : null, elementVariations);
                spannable.setSpan(new FontFaceRunSpan(rf.typeface, runSize * density, mergedFeat, mergedVar),
                        runStart + prefix, i + prefix, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            }
        }
        if(wordSpacingCss!=0f) {
            for(int i=0;i<text.length();i++) if(text.charAt(i)==' ') spannable.setSpan(new Space(wordSpacingCss*density),i+prefix,i+prefix+1,0);
        }
        if(hasPreservedTab) {
            double spacePx=Math.max(0.0,paint.measureText(" ")+wordSpacingCss*density);
            TextPaint zeroPaint=new TextPaint(paint);
            zeroPaint.setLetterSpacing(0f);
            double zeroPx=zeroPaint.measureText("0");
            if(!Double.isFinite(zeroPx)||zeroPx<=0.0) zeroPx=0.5*paint.getTextSize();
            double tabVal=(double)tabSize;
            double intervalPx=tabSizeIsLength?(tabVal*density):(tabVal*spacePx);
            double minPx=0.5*zeroPx;
            int lineStart=0;
            for(int i=0;i<text.length();i++) {
                char c=text.charAt(i);
                if(c=='\n') { lineStart=i+prefix+1; continue; }
                if(c!='\t') continue;
                int si=i+prefix;
                int wPx=0;
                if(intervalPx>0.0) {
                    double posPx=(si>lineStart)?Layout.getDesiredWidth(spannable.subSequence(lineStart,si),paint):0.0;
                    if(!Double.isFinite(posPx)||posPx<0.0) posPx=0.0;
                    wPx=(int)Math.round(tabAdvance(posPx,intervalPx,minPx));
                }
                spannable.setSpan(new TabSpacerSpan(wPx),si,si+1,0);
            }
        }
        return spannable;
    }
    public static String mergeOpenTypeList(String faceList, String elemList) {
        if (faceList == null || faceList.isEmpty()) return elemList;
        if (elemList == null || elemList.isEmpty()) return faceList;
        return faceList + ", " + elemList;
    }
    @Override public float[] shape(byte[] bytes,String family,float size,int weight,boolean italic,
            float letter,float word,float lineHeight,float halfLeading,float width,int maxLines) {
        return shapeWithTabAndIndent(bytes,family,size,weight,italic,letter,word,lineHeight,halfLeading,width,maxLines,8.0f,false,false,0f);
    }
    @Override public float[] shapeWithTab(byte[] bytes,String family,float size,int weight,boolean italic,
            float letter,float word,float lineHeight,float halfLeading,float width,int maxLines,
            float tabSize,boolean tabSizeIsLength,boolean preserveTabs) {
        return shapeWithTabAndIndent(bytes,family,size,weight,italic,letter,word,lineHeight,halfLeading,width,maxLines,tabSize,tabSizeIsLength,preserveTabs,0f);
    }
    @Override public float[] shapeWithTabAndIndent(byte[] bytes,String family,float size,int weight,boolean italic,
            float letter,float word,float lineHeight,float halfLeading,float width,int maxLines,
            float tabSize,boolean tabSizeIsLength,boolean preserveTabs,float textIndentCssPx) {
        if(!Float.isFinite(word) || !Float.isFinite(lineHeight) || lineHeight<0
                || !Float.isFinite(halfLeading) || Float.isNaN(width) || width<0 || maxLines<0)
            throw new IllegalArgumentException("paragraph metrics request");
        final String text;
        try { text=StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString(); }
        catch(CharacterCodingException failure) { throw new IllegalArgumentException("invalid UTF-8",failure); }
        AndroidFontEnvironment.ResolvedFont rf = fonts.resolveFont(family, weight, italic, 0x20);
        TextPaint p=paint(family,size,weight,italic,letter,rf);
        float posIndent=(Float.isFinite(textIndentCssPx)&&textIndentCssPx>1e-4f)?textIndentCssPx:0f;
        float negIndent=(Float.isFinite(textIndentCssPx)&&textIndentCssPx<-1e-4f)?textIndentCssPx:0f;
        CharSequence content=shapeTextWithFontFaces(text,p,density,word,tabSize,tabSizeIsLength,preserveTabs,posIndent,
                fonts,family,size,weight,italic,null,null);
        double pixels=Float.isInfinite(width)?Math.ceil(Layout.getDesiredWidth(content,p)):Math.floor(width*density);
        if(!Double.isFinite(pixels)||pixels>Integer.MAX_VALUE) throw new IllegalArgumentException("shape width");
        int constraint=Math.max(1,(int)pixels);
        Paint.FontMetrics fm=p.getFontMetrics();
        float lineSpacingAdd=lineHeight*density-(fm.descent-fm.ascent);
        int effMax=maxLines>0?maxLines:Integer.MAX_VALUE;
        if(negIndent<0f && !Float.isInfinite(width)) {
            int w0=Math.max(1,constraint+Math.round(-negIndent*density));
            StaticLayout probe=StaticLayout.Builder.obtain(content,0,content.length(),p,w0)
                    .setIncludePad(false).setLineSpacing(lineSpacingAdd,1)
                    .setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE).setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE)
                    .setMaxLines(effMax).build();
            if(probe.getLineCount()<=1 || effMax==1) {
                float wLine0=Math.max(0f,probe.getLineWidth(0)+negIndent*density);
                float clamped=Math.min(wLine0,(float)constraint);
                return new float[]{clamped/density,probe.getHeight()/density,clamped/density,probe.getLineCount()};
            }
            int split=probe.getLineEnd(0);
            float wLine0=Math.max(0f,probe.getLineWidth(0)+negIndent*density);
            StaticLayout tail=StaticLayout.Builder.obtain(content,split,content.length(),p,constraint)
                    .setIncludePad(false).setLineSpacing(lineSpacingAdd,1)
                    .setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE).setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE)
                    .setMaxLines(effMax>1?effMax-1:Integer.MAX_VALUE).build();
            float measured=wLine0,last=0f;
            for(int i=0;i<tail.getLineCount();i++) { last=tail.getLineWidth(i); measured=Math.max(measured,last); }
            int totalLines=Math.min(effMax,1+tail.getLineCount());
            float totalH=(float)totalLines*lineHeight*density;
            return new float[]{Math.min(measured,(float)constraint)/density,totalH/density,last/density,totalLines};
        }
        StaticLayout layout=StaticLayout.Builder.obtain(content,0,content.length(),p,constraint)
                .setIncludePad(false).setLineSpacing(lineSpacingAdd,1)
                .setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE).setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE)
                .setMaxLines(effMax).build();
        float measured=0,last=0;
        for(int i=0;i<layout.getLineCount();i++) { last=layout.getLineWidth(i); measured=Math.max(measured,last); }
        return new float[]{measured/density,layout.getHeight()/density,last/density,layout.getLineCount()};
    }

    private static boolean lbIsSmallKana(int cp) {
        return cp==0x3041||cp==0x3043||cp==0x3045||cp==0x3047||cp==0x3049||cp==0x3063||
               cp==0x3083||cp==0x3085||cp==0x3087||cp==0x308E||cp==0x3095||cp==0x3096||
               cp==0x30A1||cp==0x30A3||cp==0x30A5||cp==0x30A7||cp==0x30A9||cp==0x30C3||
               cp==0x30E3||cp==0x30E5||cp==0x30E7||cp==0x30EE||cp==0x30F5||cp==0x30F6||
               (cp>=0x31F0&&cp<=0x31FF)||(cp>=0xFF67&&cp<=0xFF6F);
    }
    private static boolean lbIsProlonged(int cp) { return cp==0x30FC||cp==0xFF70; }
    private static boolean lbIsIteration(int cp) { return cp==0x3005||cp==0x303B||cp==0x309D||cp==0x309E||cp==0x30FD||cp==0x30FE; }
    private static boolean lbIsHyphenRelaxed(int cp) { return cp==0x2010||cp==0x2013||cp==0x301C||cp==0x30A0; }
    private static boolean lbIsCenteredPunct(int cp) {
        return cp==0x00B7||cp==0x30FB||cp==0xFF65||cp==0x003A||cp==0x003B||cp==0xFF1A||cp==0xFF1B||cp==0x0021||cp==0x003F||cp==0xFF01||cp==0xFF1F;
    }
    private static boolean lbIsInseparable(int cp) { return cp==0x2014||cp==0x2025||cp==0x2026||cp==0x22EF; }
    private static boolean lbIsPrefix(int cp) { return cp==0x0024||cp==0x00A3||cp==0x00A5||cp==0x20AC||cp==0xFF04||cp==0xFFE1||cp==0xFFE5||cp==0x2116; }
    private static boolean lbIsPostfix(int cp) { return cp==0x0025||cp==0x00B0||cp==0x2030||cp==0x2032||cp==0x2033||cp==0x2103||cp==0xFF05; }
    private static boolean lbIsSpace(int cp) { return cp==' '||cp=='\t'||cp=='\n'||cp=='\r'||cp==0x3000; }

    public static String prepareLineBreak(String text, String mode) {
        if (text == null || text.isEmpty() || mode == null || "LP_LINE_BREAK_AUTO".equals(mode)) return text;
        boolean anywhere = "LP_LINE_BREAK_ANYWHERE".equals(mode);
        boolean loose = "LP_LINE_BREAK_LOOSE".equals(mode);
        boolean normal = "LP_LINE_BREAK_NORMAL".equals(mode);
        boolean strict = "LP_LINE_BREAK_STRICT".equals(mode);
        if (!anywhere && !loose && !normal && !strict) return text;
        StringBuilder sb = new StringBuilder(text.length() * 2);
        int prev = -1;
        int len = text.length();
        for (int i = 0; i < len; ) {
            int cp = text.codePointAt(i);
            int clen = Character.charCount(cp);
            if (prev >= 0 && !lbIsSpace(prev) && !lbIsSpace(cp)) {
                if (anywhere) {
                    if (prev != 0x200B && cp != 0x200B && cp != 0x200D && prev != 0x200D &&
                        !(cp >= 0x0300 && cp <= 0x036F) && !(cp >= 0xFE00 && cp <= 0xFE0F)) {
                        sb.append('\u200B');
                    }
                } else if (loose) {
                    if (lbIsSmallKana(cp) || lbIsProlonged(cp) || lbIsIteration(cp) ||
                        lbIsHyphenRelaxed(cp) || lbIsInseparable(cp) || lbIsCenteredPunct(cp) ||
                        lbIsPostfix(cp) || lbIsPrefix(prev)) {
                        sb.append('\u200B');
                    }
                } else if (normal) {
                    if (lbIsIteration(cp) || lbIsInseparable(cp) || lbIsCenteredPunct(cp) ||
                        lbIsPostfix(cp) || lbIsPrefix(prev)) {
                        sb.append('\u2060');
                    } else if (lbIsSmallKana(cp) || lbIsProlonged(cp) || lbIsHyphenRelaxed(cp)) {
                        sb.append('\u200B');
                    }
                } else if (strict) {
                    if (lbIsSmallKana(cp) || lbIsProlonged(cp) || lbIsIteration(cp) ||
                        lbIsHyphenRelaxed(cp) || lbIsInseparable(cp) || lbIsCenteredPunct(cp) ||
                        lbIsPostfix(cp) || lbIsPrefix(prev)) {
                        sb.append('\u2060');
                    }
                }
            }
            sb.appendCodePoint(cp);
            prev = cp;
            i += clen;
        }
        return sb.toString();
    }
}
