package dev.lakeport.runtime;
/** Real current generated Chat root over the same JNI and session boundary. No widget/device claim. */
public final class CurrentLeanTest {
    private CurrentLeanTest() {}
    public static void main(String[] args) {
        java.util.List<Runnable> queue=new java.util.ArrayList<>();
        LakeportSession s=new LakeportSession(new Lp2Client(),new Wire2.Epoch(42,1,1),(r,d)->queue.add(r),rev->true);
        try {
            LakeportSession.Result boot=s.start();
            if(!boot.installed()||s.terminal!=null||s.mirror.size()<100)throw new AssertionError("current Chat boot: "+s.terminal);
            int nodes=s.mirror.size();long button=-1;
            for(ViewMirror.Node root:s.mirror.roots())for(ViewMirror.Node n:s.mirror.preorder(root.id))
                if(n.isButton()&&n.enabled&&n.element!=null){button=n.id;break;}
            if(button<0)throw new AssertionError("no typed button");
            NativeWire.Event click=new NativeWire.Event();click.kind=0;
            LakeportSession.Result result=s.event(button,click);
            if(!result.installed()||s.terminal!=null)throw new AssertionError("typed click: "+s.terminal);
            System.out.println("CurrentLeanTest: PASS (actual Chat JNI/session boot "+nodes+" nodes, typed click "+s.mirror.size()+" nodes)");
        } finally {s.dispose("test complete");}
    }
}
