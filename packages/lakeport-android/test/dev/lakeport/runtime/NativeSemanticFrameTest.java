package dev.lakeport.runtime;

import dev.lakeport.runtime.ui.*;
import java.util.*;
import java.nio.file.*;
import static dev.lakeport.runtime.Wire2.Term.*;
import static dev.lakeport.runtime.CompleteElementTest.*;

/** Canonical C DTO test, not a manually patched Java mirror. */
public final class NativeSemanticFrameTest {
    private NativeSemanticFrameTest() {}
    static Wire2.Term seq(Wire2.Term... xs){return sequence(xs,0,xs.length);}
    static Wire2.Term sequence(Wire2.Term[] xs,int start,int n){
        if(n==0)return ctor(1,0,unit());if(n==1)return ctor(1,1,xs[start]);
        return ctor(1,2,pair(sequence(xs,start,n/2),sequence(xs,start+n/2,n-n/2)));
    }
    public static void main(String[] args)throws Exception {
        Wire2.Term attrs=seq(pair(nat(0),string("0 0 8 8")),pair(nat(16),string("red")),pair(nat(0),string("0 0 16 16")),pair(nat(16),string("currentColor")));
        Wire2.Term props=ctor(4,0,record(ctor(3,4,record(nat(0),attrs)),string("icon"),bool(true),seq(record(nat(0),unit()),record(nat(5),unit())),none(),none(),record(string("svg"),seq(),seq()),none(),none()));
        try(ViewMirror mirror=new ViewMirror();NativeStyleFrame engine=new NativeStyleFrame(CurrentFrameTest.facts())){
            mirror.install(frame(0x261a,9,props),false);
            try(NativeStyleFrame.Frame frame=engine.build(mirror,Files.readAllBytes(Path.of(args[0])),CurrentFrameTest.environment(),new long[]{1,2,3},new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],null);NativeDocument document=new NativeDocument(frame)){
                NativeDocument.Element svg=document.element(9);if(!svg.svg_container)throw new AssertionError("actual C SVG");
                if(!"0 0 16 16".equals(NativeSemantic.svg(svg,NativeSemantic.SvgAttribute.VIEW_BOX)))throw new AssertionError("last duplicate SVG source");
                if(((Number)svg.svg_viewbox.get(2)).floatValue()!=16)throw new AssertionError("C duplicate viewBox");
                if(SvgModel.resolveTree(svg).viewBox[2]!=16)throw new AssertionError("production SVG projection");
                if(!NativeSemantic.allows(svg,0)||!NativeSemantic.allows(svg,5)||NativeSemantic.allows(svg,9))throw new AssertionError("typed event subscriptions");
                for(NativePaintStyle.BorderEdge edge:NativePaintStyle.BorderEdge.values())svg.paint.finalBorderColor(edge);
            }
        }
        // A typed input's accessibility label must never become a missing/empty placeholder.
        Wire2.Term input=ctor(4,0,record(ctor(3,2,record(string(""),unit(),none(),string(""),nat(0))),string("Accessible label"),bool(true),seq(),none(),none(),record(string(""),seq(),seq()),none(),none()));
        try(ViewMirror mirror=new ViewMirror();NativeStyleFrame engine=new NativeStyleFrame(CurrentFrameTest.facts())){
            mirror.install(frame(0x261a,10,input),false);
            try(NativeStyleFrame.Frame frame=engine.build(mirror,Files.readAllBytes(Path.of(args[0])),CurrentFrameTest.environment(),new long[]{1,2,3},new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],null);NativeDocument document=new NativeDocument(frame)){
                NativeDocument.Element field=document.element(10);
                if(!field.placeholder.isEmpty()||!field.placeholder_display_text.isEmpty()||!"Accessible label".equals(field.semantic.label))throw new AssertionError("typed empty placeholder replaced by accessibility label");
            }
        }
        System.out.println("NativeSemanticFrameTest PASS: actual canonical SVG duplicate winner, C geometry and live painter projection, typed events, final border colors and independent input label/placeholder");
    }
}
