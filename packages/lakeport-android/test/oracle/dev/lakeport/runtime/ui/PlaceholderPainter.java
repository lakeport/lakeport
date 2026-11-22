package dev.lakeport.runtime.ui;

import android.content.res.ColorStateList;
import android.text.Layout;
import android.text.SpannableString;
import android.text.Spanned;
import android.text.TextPaint;
import android.text.style.AlignmentSpan;
import android.text.style.MetricAffectingSpan;
import android.widget.EditText;
import dev.lakeport.runtime.css.ComputedStyle;
import dev.lakeport.runtime.layout.AndroidTextMeasurer;
import dev.lakeport.runtime.layout.TextTransform;

/** Paints native EditText hints independently of entered text. Layout properties are intentionally not applied. */
public final class PlaceholderPainter {
    private PlaceholderPainter() {}
    public static void apply(EditText edit,String text,ComputedStyle style,AndroidTextMeasurer measurer,ColorStateList nativeColors) {
        if(style==null) { edit.setHintTextColor(nativeColors);edit.setHint(text);return; }
        int nativeColor=nativeColors.getColorForState(edit.getDrawableState(),nativeColors.getDefaultColor());
        final int hintColor=style.placeholderTextColor(nativeColor);
        SpannableString hint=new SpannableString(TextTransform.apply(text,style));
        if(hint.length()>0) {
            hint.setSpan(new MetricAffectingSpan() {
                @Override public void updateDrawState(TextPaint paint) { measurer.configure(paint,style);paint.setColor(hintColor); }
                @Override public void updateMeasureState(TextPaint paint) { measurer.configure(paint,style); }
            },0,hint.length(),Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            Layout.Alignment alignment=style.textAlign==ComputedStyle.TA_CENTER ? Layout.Alignment.ALIGN_CENTER
                    : style.textAlign==ComputedStyle.TA_RIGHT || style.textAlign==ComputedStyle.TA_END ? Layout.Alignment.ALIGN_OPPOSITE : Layout.Alignment.ALIGN_NORMAL;
            hint.setSpan(new AlignmentSpan.Standard(alignment),0,hint.length(),Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        }
        edit.setHintTextColor(hintColor);
        edit.setHint(hint); // EditText owns the empty-value visibility rule; this never changes edit.getText().
    }
}
