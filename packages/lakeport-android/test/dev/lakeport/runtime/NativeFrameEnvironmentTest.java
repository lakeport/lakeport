package dev.lakeport.runtime;

import java.nio.file.Files;
import java.nio.file.Path;

/** Production C fixtures; measurements are synthetic test facts. */
public final class NativeFrameEnvironmentTest {
    private NativeFrameEnvironmentTest() {}
    private static NativeStyleFrame.Frame build(NativeStyleFrame e,ViewMirror m,byte[] css,long mask,
            boolean strict,NativeStyleFrame.MotionPolicy motion,NativeStyleFrame.Frame previous) {
        return e.build(m,css,new NativeStyleFrame.Environment(320,240,1,1,false,mask,strict,motion,100),
                new long[]{1,2,3},new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],previous);
    }
    private static double opacity(NativeStyleFrame.Frame frame) {
        try(NativeFrameSnapshot snapshot=frame.project()) {
            NativeFrameSnapshot.Record html=null;
            for(Object value:(java.util.List<?>)snapshot.document.get("all_nodes")){
                NativeFrameSnapshot.Record node=(NativeFrameSnapshot.Record)value;
                long id=((Number)node.get("id")).longValue();
                if(id==-1&&((Double)((NativeFrameSnapshot.Record)node.get("visual")).get("opacity"))!=1)throw new AssertionError("author CSS targets host viewport");
                if(id==-2)html=node;
            }
            if(html==null)throw new AssertionError("missing actual HTML CSS root");
            return (Double)((NativeFrameSnapshot.Record)html.get("visual")).get("opacity");
        }
    }
    public static void main(String[] args) throws Exception {
        NativeStyleFrame.Measurements facts=new NativeStyleFrame.Measurements() {
            public float[] font(String f,float s,int w,boolean i){return new float[]{s*.8f,s*.2f};}
            public float[] shape(byte[] t,String f,float s,int w,boolean i,float l,float v,float h,float half,float width,int max){return new float[]{10,h,10,1};}
        };
        for(long mask:new long[]{-1,0x100000000L,0x4000,3,12,48,192,1536,6144}) {
            try {new NativeStyleFrame.Environment(320,240,1,1,false,mask,false,NativeStyleFrame.MotionPolicy.LIVE,0);throw new AssertionError("mask accepted "+mask);}
            catch(IllegalArgumentException expected) { }
        }
        try(ViewMirror mirror=new ViewMirror();NativeStyleFrame engine=new NativeStyleFrame(facts)) {
            Wire2.Op op=new Wire2.Op();op.type="createText";op.id=1;op.value="fixture";dev.lakeport.runtime.MirrorFixture.apply(mirror,op);
            byte[] media=Files.readAllBytes(Path.of(args[0]));
            try(NativeStyleFrame.Frame zero=build(engine,mirror,media,0,true,NativeStyleFrame.MotionPolicy.LIVE,null);
                NativeStyleFrame.Frame selected=build(engine,mirror,media,1|4|16|256|512|4096|8192,true,NativeStyleFrame.MotionPolicy.LIVE,zero)) {
                if(Math.abs(opacity(zero)-.2)>.001 || Math.abs(opacity(selected)-.77)>.001)throw new AssertionError("C media selection "+zero.geometry(1)[4]+" / "+selected.geometry(1)[4]);
                long all=1|4|16|256|512|4096|8192;
                for(long missing:new long[]{1,4,16,256,512,4096,8192}) {
                    try(NativeStyleFrame.Frame absent=build(engine,mirror,media,all & ~missing,true,NativeStyleFrame.MotionPolicy.LIVE,selected)) {
                        if(Math.abs(opacity(absent)-.2)>.001)throw new AssertionError("media presence lost "+missing);
                    }
                }
                try(NativeStyleFrame.Frame portrait=engine.build(mirror,media,
                        new NativeStyleFrame.Environment(240,320,1,1,false,all,true,NativeStyleFrame.MotionPolicy.LIVE,100),
                        new long[]{1,2,3},new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],selected)) {
                    if(Math.abs(opacity(portrait)-.2)>.001)throw new AssertionError("viewport media ignored");
                }
                if(selected.identity().length!=4)throw new AssertionError("identity polluted");
                byte[] unknown=Files.readAllBytes(Path.of(args[1]));
                try(NativeStyleFrame.Frame allowed=build(engine,mirror,unknown,0,false,NativeStyleFrame.MotionPolicy.LIVE,selected);
                    NativeStyleFrame.Frame retained=allowed.retain();NativeFrameSnapshot snapshot=allowed.project()) {
                    if(allowed.unresolvedCssCount<=0 || allowed.diagnosticCount<=0 || retained.unresolvedCssCount!=allowed.unresolvedCssCount
                            || snapshot.unresolvedCssCount!=allowed.unresolvedCssCount)throw new AssertionError("report ownership");
                    try {build(engine,mirror,unknown,0,true,NativeStyleFrame.MotionPolicy.LIVE,selected);throw new AssertionError("strict accepted");}
                    catch(NativeStyleFrame.BuildException expected) { }
                    if(Math.abs(opacity(selected)-.77)>.001)throw new AssertionError("strict refusal changed previous");
                }
                byte[] motion=Files.readAllBytes(Path.of(args[2]));
                try(NativeStyleFrame.Frame live=build(engine,mirror,motion,0,true,NativeStyleFrame.MotionPolicy.LIVE,null);
                    NativeStyleFrame.Frame rest=build(engine,mirror,motion,0,true,NativeStyleFrame.MotionPolicy.AT_REST,null)) {
                    if(!live.animationsRunning() || rest.animationsRunning())throw new AssertionError("motion disposition");
                }
            }
        }
        System.out.println("NativeFrameEnvironmentTest: PASS");
    }
}
