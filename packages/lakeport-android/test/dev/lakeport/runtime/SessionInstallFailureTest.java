package dev.lakeport.runtime;
/** Synthetic malformed delivery exercises the session's real install failure boundary over JNI. */
public final class SessionInstallFailureTest {
    private SessionInstallFailureTest() {}
    public static void main(String[] args) throws Exception {
        Wire2.Epoch epoch=new Wire2.Epoch(42,1,1);
        Wire2.Header header=new Wire2.Header();
        header.generation=3;header.hostDeliveryCommit=41;header.held=new Wire2.Summary(41,2);
        Wire2.Snapshot snapshot=new Wire2.Snapshot();snapshot.binding=new Wire2.Binding();
        Wire2.Binding binding=snapshot.binding;
        binding.hostEpoch=epoch;binding.generation=3;binding.presentationCommit=41;binding.count=2;binding.requestSeq=9;
        for(long appCommit:new long[]{0,0xffffffffL}) {
            binding.appCommit=appCommit;
            if(!LakeportSession.heldBinds(header,snapshot,9,epoch))throw new AssertionError("independent application clock rejected");
        }
        header.hostDeliveryCommit=40;
        if(LakeportSession.heldBinds(header,snapshot,9,epoch))throw new AssertionError("delivery clock mutant accepted");
        header.hostDeliveryCommit=41;header.held=new Wire2.Summary(40,2);
        if(LakeportSession.heldBinds(header,snapshot,9,epoch))throw new AssertionError("held clock mutant accepted");
        java.lang.reflect.Method install=LakeportSession.class.getDeclaredMethod("installed",Lp2Client.Dispatch.class,long.class);
        install.setAccessible(true);
        for(int outcome:new int[]{1,3}) {
            LakeportSession s=new LakeportSession(new Lp2Client(),new Wire2.Epoch(42,1,1),(r,d)->{},rev->true);
            try {
                LakeportSession.Result boot=s.start();if(!boot.installed())throw new AssertionError("synthetic model boot: "+boot.klass+" "+boot.detail+" terminal="+s.terminal);
                long generation=s.state.generation,commit=s.state.commit,seq=s.state.nextSeq,installed=s.stats.installed;
                Lp2Client.Dispatch d=new Lp2Client.Dispatch();d.heldBytes=new byte[0];
                d.publicBytes=Wire2.encodeRawFrame(3,java.util.List.of(
                    new Wire2.RawRecord(Wire2.TAG_HEADER,new long[]{outcome,0,42,1,1,999,999,seq+1,outcome==1?1:2,0,1,999,0,0,0,0,1,0},new String[0]),
                    Wire2.decodeRawFrame(CompleteElementTest.frame(0x261a,40000,CompleteElementTest.props(""))).records.get(1),
                    new Wire2.RawRecord(Wire2.TAG_PLACE,new long[]{40000,1,40001,0},new String[0])));
                // Prove the rollback specimen reaches operation installation, not header refusal.
                if(Wire2.decodeReply2(d.publicBytes).ops.size()!=2)throw new AssertionError("rollback operations");
                LakeportSession.Result result=(LakeportSession.Result)install.invoke(s,d,seq);
                if(!"hostInvariant".equals(result.klass)||s.terminal==null)throw new AssertionError("failed install must terminate session");
                if(s.state.generation!=generation||s.state.commit!=commit||s.state.nextSeq!=seq||s.stats.installed!=installed)
                    throw new AssertionError("failed install advanced accepted state");
                if(s.mirror.size()!=0)throw new AssertionError("failed session must release owned mirror");
            } finally {s.dispose("test complete");}
        }
        java.lang.reflect.Method delivery = LakeportSession.class.getDeclaredMethod(
                "deliverEffectResponse", int.class, byte[].class);
        delivery.setAccessible(true);
        for (boolean busy : new boolean[]{false, true}) {
            java.util.ArrayDeque<Runnable> queue = new java.util.ArrayDeque<>();
            LakeportSession s = new LakeportSession(new Lp2Client(), new Wire2.Epoch(42,1,1),
                    (r,d) -> queue.add(r), rev -> true);
            try {
                if (!s.start().installed()) throw new AssertionError("delivery fixture boot");
                if (s.effectPlatform() != null) throw new AssertionError("implicit model provider");
                if (busy) {
                    java.lang.reflect.Field field = LakeportSession.class.getDeclaredField("busy");
                    field.setAccessible(true);
                    field.setBoolean(s, true);
                }
                delivery.invoke(s, 5, new byte[]{0});
                int retries = 0;
                while (!queue.isEmpty() && retries++ < 100) queue.remove().run();
                if (s.terminal == null || !queue.isEmpty() || retries > 65)
                    throw new AssertionError("terminal delivery must fail closed in bounded attempts");
            } finally { s.dispose("delivery test complete"); }
        }
        System.out.println("SessionInstallFailureTest: PASS (incremental/remount failure, accepted state unchanged, fail-closed disposal, refused/busy terminal delivery)");
    }
}
