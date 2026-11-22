package dev.lakeport.runtime;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

/** Actual compiled Lean generations through production JNI/session/C frame code.
 * The host JVM uses an explicitly synthetic font provider, not Android widgets. */
public final class NativeHotReplacementTest {
    private NativeHotReplacementTest() {}
    private static void check(boolean value,String message) { if(!value)throw new AssertionError(message); }
    private static long button(LakeportSession s) {
        for(ViewMirror.Node root:s.mirror.roots())for(ViewMirror.Node n:s.mirror.preorder(root.id))
            if(n.isButton()&&n.enabled)return n.id;
        throw new AssertionError("no button");
    }
    private static void count(LakeportSession s,int expected) {
        boolean found=false;
        for(ViewMirror.Node root:s.mirror.roots())for(ViewMirror.Node n:s.mirror.preorder(root.id))
            if(n.isText()&&String.valueOf(expected).equals(n.value))found=true;
        check(found,"expected retained counter "+expected+", terminal="+s.terminal);
    }
    private static final class Fonts implements NativeStyleFrame.Measurements {
        boolean fail;
        @Override public float[] font(String f,float s,int w,boolean i) {
            if(fail)throw new IllegalStateException("injected frame failure");return new float[]{s*.8f,s*.2f};
        }
        @Override public float[] shape(byte[] b,String f,float s,int w,boolean i,float l,float x,float h,float half,float width,int lines) {
            if(fail)throw new IllegalStateException("injected frame failure");return new float[]{b.length*s*.5f,h,b.length*s*.5f,1};
        }
    }
    private static NativeStyleFrame.Frame frame(NativeStyleFrame engine,LakeportSession s,byte[] css) {
        return engine.build(s.mirror,css,new NativeStyleFrame.Environment(400,300,1,1,false,8985,true,
                NativeStyleFrame.MotionPolicy.AT_REST,0),new long[]{s.hostEpoch.owner,s.hostEpoch.lifetime,s.hostEpoch.reload},
                new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],null);
    }
    public static void main(String[] args) throws Exception {
        check(args.length==5,"usage: v1.so v2.so incompatible.so first.lpcss second.lpcss");
        List<Runnable> scheduled=new ArrayList<>();
        LakeportSession old=new LakeportSession(Lp2Client.fromModule(args[0]),new Wire2.Epoch(42,1,1),
                (r,d)->scheduled.add(r),rev->{throw new AssertionError("storage executed during counter HMR");});
        LakeportSession current=old;
        Fonts fonts=new Fonts();
        byte[] css=Files.readAllBytes(Path.of(args[3])),css2=Files.readAllBytes(Path.of(args[4]));
        try(NativeStyleFrame engine=new NativeStyleFrame(fonts)) {
            check(old.start().installed(),"actual Lean v1 boot");count(old,0);
            check(old.press(button(old)).installed(),"click v1");count(old,1);
            check(old.press(button(old)).installed(),"click v1 again");count(old,2);
            java.util.concurrent.atomic.AtomicReference<Throwable> wrongThread=new java.util.concurrent.atomic.AtomicReference<>();
            Thread foreign=new Thread(()->{
                try {old.client.checkpoint();wrongThread.set(new AssertionError("foreign owner read accepted"));}
                catch(IllegalStateException expected) { }
                catch(Throwable error) {wrongThread.set(error);}
            });foreign.start();foreign.join();
            if(wrongThread.get()!=null)throw new AssertionError("thread affinity",wrongThread.get());
            check(old.client.lifecycle()==Lp2Client.READY,"foreign owner changed active module");
            try(NativeStyleFrame.Frame visible=frame(engine,old,css)) {
                check(visible.identity()[2]==1,"old owning frame remains available");
                try {old.prepareHotReplacement(Lp2Client.fromModule(args[2]));throw new AssertionError("incompatible accepted");}
                catch(IllegalStateException expected) {check(expected.getMessage().contains("restore"),"codec refusal");}
                count(old,2);check(old.terminal==null,"bad candidate changed old session");
                try {old.prepareHotReplacement(Lp2Client.fromModule("/does/not/exist.so"));throw new AssertionError("missing module accepted");}
                catch(IllegalStateException expected) {count(old,2);}
                // Candidate creation is inert; rejected render must leave old state usable.
                try(LakeportSession.PreparedReplacement prepared=old.prepareHotReplacement(Lp2Client.fromModule(args[1]))) {
                    count(prepared.candidate,2);
                    try {prepared.candidate.press(button(prepared.candidate));throw new AssertionError("staged input accepted");}
                    catch(IllegalStateException expected) { }
                    fonts.fail=true;
                    try(NativeStyleFrame failingEngine=new NativeStyleFrame(fonts)) {frame(failingEngine,prepared.candidate,css2);throw new AssertionError("failed frame accepted");}
                    catch(IllegalStateException expected) { }
                    finally {fonts.fail=false;}
                }
                check(old.terminal==null,"failed frame retired old");count(old,2);
                // Any event on the old session after checkpoint invalidates a deferred commit.
                try(LakeportSession.PreparedReplacement prepared=old.prepareHotReplacement(Lp2Client.fromModule(args[1]))) {
                    check(old.press(button(old)).installed(),"old remains interactive during preparation");count(old,3);
                    try {prepared.commit();throw new AssertionError("stale cut accepted");}
                    catch(IllegalStateException expected) {check(expected.getMessage().contains("cut"),"stale cut refusal");}
                }
                try(LakeportSession.PreparedReplacement prepared=old.prepareHotReplacement(Lp2Client.fromModule(args[1]));
                        NativeStyleFrame.Frame next=frame(engine,prepared.candidate,css2)) {
                    count(prepared.candidate,3);
                    check(next.identity()[2]==2,"candidate owning C frame epoch");
                    // Exact C CSS records show the candidate stylesheet was evaluated.
                    try(NativeFrameSnapshot projected=next.project()) {
                        List<?> nodes=(List<?>)projected.document.get("all_nodes");
                        NativeFrameSnapshot.Record root=(NativeFrameSnapshot.Record)nodes.get(0);
                        NativeFrameSnapshot.Record style=(NativeFrameSnapshot.Record)root.get("style");
                        check(Long.valueOf(0xff123456L).equals(style.get("background_color")),"candidate CSS");
                    }
                    current=prepared.commit();
                }
                check(old.terminal!=null,"old session retired");
                check("terminal".equals(old.press(1).klass),"old callback rejected");
                check(current.hostEpoch.reload==2,"new reload epoch");count(current,3);
                check(current.press(button(current)).installed(),"v2 click");count(current,5);
                Wire2.Request stale=new Wire2.Request(old.hostEpoch,current.state.nextSeq,Wire2.Payload.of("initialize"));
                Lp2Client.Dispatch refused=current.client.dispatch(Wire2.encodeRequest2(stale),current.publicCap,current.heldCap);
                check("refused".equals(refused.klass),"actual Lean rejects old epoch");count(current,5);
                check(scheduled.isEmpty(),"no command/timer replay during replacement");
                check(old.client.lifecycle()!=Lp2Client.READY,"released route cannot reach a new generation");
            }
        } finally {current.dispose("test finished");old.dispose("test finished");}
        System.out.println("NativeHotReplacementTest: PASS (actual Lean +1 -> +2, retained3 ->5, incompatible/refused frame/stale cut/old callback+epoch, candidate C CSS, no command replay; host JVM, device gate unrun)");
    }
}
