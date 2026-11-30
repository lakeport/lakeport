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
        // Canonical Link semantic props + safe external URI allowlist + Router currentTitle resolution.
        Wire2.Term linkProps=ctor(4,0,record(
            ctor(3,7,record(string("https://lakeport.dev/docs"),nat(1),some(string("noopener noreferrer")))),
            string("Documentation"),bool(true),seq(),
            some(record(string("/docs"),bool(true),some(string("Docs — Lakeport")))),
            none(),record(string("a"),seq(),seq()),none(),none()));
        try(ViewMirror mirror=new ViewMirror();NativeStyleFrame engine=new NativeStyleFrame(CurrentFrameTest.facts())){
            mirror.install(frame(0x261a,11,linkProps),false);
            try(NativeStyleFrame.Frame frame=engine.build(mirror,Files.readAllBytes(Path.of(args[0])),CurrentFrameTest.environment(),new long[]{1,2,3},new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],null);NativeDocument document=new NativeDocument(frame)){
                NativeDocument.Element anchor=document.element(11);
                if(!NativeSemantic.is(anchor,NativeSemantic.Kind.LINK))throw new AssertionError("expected Kind.LINK");
                NativeSemantic.Link link=NativeSemantic.link(anchor);
                if(!"https://lakeport.dev/docs".equals(link.href))throw new AssertionError("link href mismatch: "+link.href);
                if(link.target!=NativeSemantic.LinkTarget.BLANK)throw new AssertionError("link target mismatch: "+link.target);
                if(!"noopener noreferrer".equals(link.rel))throw new AssertionError("link rel mismatch: "+link.rel);
                if(!"Docs — Lakeport".equals(document.currentTitle))throw new AssertionError("document currentTitle mismatch: "+document.currentTitle);
                try(NativeDocument snap=document.deepSnapshot()){
                    if(!"Docs — Lakeport".equals(snap.currentTitle))throw new AssertionError("deepSnapshot lost currentTitle");
                }
            }
        }
        if(!"https://lakeport.dev".equals(NativeSemantic.safeExternalHref(" https://lakeport.dev ")))throw new AssertionError("https must be allowed");
        if(!"http://example.org/a?b=1".equals(NativeSemantic.safeExternalHref("http://example.org/a?b=1")))throw new AssertionError("http must be allowed");
        if(!"mailto:hi@lakeport.dev".equals(NativeSemantic.safeExternalHref("mailto:hi@lakeport.dev")))throw new AssertionError("mailto must be allowed");
        if(NativeSemantic.safeExternalHref("javascript:alert(1)")!=null)throw new AssertionError("javascript: must be rejected");
        if(NativeSemantic.safeExternalHref("file:///etc/passwd")!=null)throw new AssertionError("file: must be rejected");
        if(NativeSemantic.safeExternalHref("content://contacts/people")!=null)throw new AssertionError("content: must be rejected");
        if(NativeSemantic.safeExternalHref("intent://scan/#Intent;end")!=null)throw new AssertionError("intent: must be rejected");
        if(NativeSemantic.safeExternalHref("/relative/path")!=null)throw new AssertionError("relative route must not launch external intent");
        if(NativeSemantic.safeExternalHref("https://evil.com\nInjected")!=null)throw new AssertionError("control chars must be rejected");
        // Canonical schema-3 C->JNI->NativeDocument roundtrip for data-testid + footer a11y.
        Wire2.Term[] footerA11yFields = new Wire2.Term[17];
        Arrays.fill(footerA11yFields, none());
        footerA11yFields[1] = some(nat(5)); // AriaRole.navigation
        footerA11yFields[3] = some(string("Main tabs"));
        Wire2.Term footerProps = ctor(4, 0, record(
            ctor(3, 0, nat(2)), // ContainerTag.footer
            string("Main tabs"),
            bool(true),
            seq(),
            none(),
            none(),
            record(string("safe-bottom"), seq(), seq(pair(string("testid"), string("mobile-tab-bar")))),
            none(),
            none(),
            some(record(footerA11yFields))));
        Wire2.Term cardProps = ctor(4, 0, record(
            ctor(3, 0, nat(0)), // ContainerTag.div
            string(""),
            bool(true),
            seq(),
            none(),
            none(),
            record(string("mobile-card"), seq(), seq(pair(string("testid"), string("mobile-capability-1")))),
            none(),
            none(),
            none()));
        try(ViewMirror mirror=new ViewMirror();NativeStyleFrame engine=new NativeStyleFrame(CurrentFrameTest.facts())){
            mirror.install(frame(0x261a,12,footerProps),false);
            mirror.install(frame(0x261a,13,cardProps),false);
            try(NativeStyleFrame.Frame frame=engine.build(mirror,Files.readAllBytes(Path.of(args[0])),CurrentFrameTest.environment(),new long[]{1,2,3},new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],null);NativeDocument document=new NativeDocument(frame)){
                NativeDocument.Element footer=document.element(12);
                if(!"mobile-tab-bar".equals(NativeSemantic.testId(footer)))throw new AssertionError("footer testId mismatch: "+NativeSemantic.testId(footer));
                NativeSemantic.A11y fa=NativeSemantic.a11y(footer);
                if(fa==null||!"navigation".equals(fa.role)||!"Main tabs".equals(fa.ariaLabel))throw new AssertionError("footer a11y mismatch");
                NativeDocument.Element card=document.element(13);
                if(!"mobile-capability-1".equals(NativeSemantic.testId(card)))throw new AssertionError("card testId mismatch: "+NativeSemantic.testId(card));
                if(NativeSemantic.a11y(card)!=null)throw new AssertionError("unlabelled card must not synthesize a11y");
                if(card.semantic.label!=null&&!card.semantic.label.isEmpty())throw new AssertionError("unlabelled card must not synthesize semantic.label");
            }
        }
        System.out.println("NativeSemanticFrameTest PASS: actual canonical SVG duplicate winner, C geometry and live painter projection, typed events, final border colors, independent input label/placeholder, Link semantic props/URI allowlist, Router currentTitle, and data-testid/a11y C->JNI projection");
    }
}
