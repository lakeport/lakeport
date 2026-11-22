package dev.lakeport.runtime;

import dev.lakeport.runtime.ui.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;

/** Actual compiled Chat -> canonical JNI -> C style/frame -> production paint DTO.
 * Synthetic shaping facts make this a transport/lifetime test, not device font or pixel conformance. */
public final class CurrentFrameTest {
    private CurrentFrameTest() {}
    static NativeStyleFrame.Measurements facts() {
        return new NativeStyleFrame.Measurements(){
            public float[] font(String f,float s,int w,boolean i){return new float[]{s*.8f,s*.2f};}
            public float[] shape(byte[] bytes,String f,float s,int w,boolean i,float l,float ws,float h,float hl,float width,int max){
                String text=new String(bytes,StandardCharsets.UTF_8);int count=text.codePointCount(0,text.length());
                float natural=count*s*.5f,used=Float.isInfinite(width)?natural:Math.min(natural,width);
                int lines=width>0&&Float.isFinite(width)?Math.max(1,(int)Math.ceil(natural/width)):1;
                if(max>0)lines=Math.min(lines,max);
                return new float[]{used,lines*h,used,lines};
            }
        };
    }
    static NativeStyleFrame.Environment environment(){return new NativeStyleFrame.Environment(390,844,1,1,false,8985,false,NativeStyleFrame.MotionPolicy.AT_REST,0);}
    static NativeStyleFrame.Frame build(NativeStyleFrame engine,LakeportSession s,byte[] sheet,NativeStyleFrame.Frame old){
        Wire2.Epoch e=s.hostEpoch;return engine.build(s.mirror,sheet,environment(),new long[]{e.owner,e.lifetime,e.reload},new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],old);
    }
    static void check(boolean condition,String message){if(!condition)throw new AssertionError(message);}
    static int inspect(NativeDocument d,LakeportSession s){
        check(d.matches(s.hostEpoch,s.state.generation),"actual session frame provenance");
        check(!d.matches(new Wire2.Epoch(43,1,1),s.state.generation),"foreign owner");
        check(!d.matches(new Wire2.Epoch(42,2,1),s.state.generation),"foreign lifetime");
        check(!d.matches(new Wire2.Epoch(42,1,2),s.state.generation),"foreign reload");
        check(!d.matches(s.hostEpoch,s.state.generation+1),"stale generation");
        int svg=0,semantics=0;String routedUrl=null;boolean back=false;
        for(NativeDocument.Element e:d.allNodes){
            if(e.semantic!=null)semantics++;
            for(NativePaintStyle.BorderEdge edge:NativePaintStyle.BorderEdge.values()){
                List<?> colors=(List<?>)e.paint.finalVisual().get("border_colors");
                check(e.paint.finalBorderColor(edge)==(int)((Number)colors.get(edge.ordinal())).longValue(),"final edge color projection");
            }
            check(Double.isFinite(e.paint.typography.font_css_px)&&e.paint.typography.font_css_px>0,"used font");
            if(e.svg_container){SvgModel.Drawing drawing=SvgModel.resolveTree(e);check(drawing!=null,"C SVG transport");svg++;}
            NativeSemantic.Router route=NativeSemantic.router(e);if(route!=null){check(route.url.startsWith("/"),"typed route");if(routedUrl==null){routedUrl=route.url;back=route.canGoBack;}}
            if(NativeSemantic.is(e,NativeSemantic.Kind.IMAGE))check(NativeSemantic.image(e).src!=null,"typed image");
        }
        check(semantics==s.mirror.size(),"complete semantic tree");check(Objects.equals(d.currentUrl,routedUrl)&&d.canGoBack==back,"authoritative C router reflection");return svg;
    }
    public static void main(String[] args)throws Exception {
        byte[] stylesheet=Files.readAllBytes(Path.of(args[0]));List<Runnable> pending=new ArrayList<>();
        LakeportSession session=new LakeportSession(new Lp2Client(),new Wire2.Epoch(42,1,1),(r,d)->pending.add(r),revision->true);
        try(NativeStyleFrame engine=new NativeStyleFrame(facts())){
            check(session.start().installed()&&session.terminal==null,"actual Chat boot");
            int nodes=session.mirror.size();check(nodes>100,"actual tree");
            try(NativeStyleFrame.Frame first=build(engine,session,stylesheet,null);NativeDocument document=new NativeDocument(first);NativeDocument retained=document.deepSnapshot()){
                int svg=inspect(document,session);check(svg>0,"real Chat SVG roots");
                long oldId=document.root.id;double oldWidth=document.root.width;long button=-1;
                for(NativeDocument.Element e:document.allNodes)if(e.enabled&&NativeSemantic.allows(e,0)){button=e.id;break;}
                check(button>=0,"typed click target");NativeWire.Event click=new NativeWire.Event();click.kind=0;
                check(session.event(button,click).installed()&&session.terminal==null,"actual typed click");
                try(NativeStyleFrame.Frame next=build(engine,session,stylesheet,first);NativeDocument nextDocument=new NativeDocument(next)){
                    inspect(nextDocument,session);check(retained.root.id==oldId&&retained.root.width==oldWidth,"immutable old frame");
                    check(retained.allNodes.size()==document.allNodes.size(),"retained semantic tree");
                    System.out.println("CurrentFrameTest PASS: actual Chat "+nodes+" -> "+session.mirror.size()+" nodes; SVG roots "+svg+"; C diagnostics "+next.diagnosticCount+" / unresolved "+next.unresolvedCssCount);
                }
            }
        }finally{session.dispose("frame integration test complete");}
    }
}
