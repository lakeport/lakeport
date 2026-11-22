package dev.lakeport.runtime;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.charset.StandardCharsets;

/** Exercises the actual production C engine via JNI. Synthetic shaping is explicitly a test provider. */
public final class NativeStyleFrameTest {
    private NativeStyleFrameTest() {}
    private static final class Facts implements NativeStyleFrame.Measurements {
        boolean fail;
        boolean sawRocket;
        boolean badMetrics;
        final IllegalStateException fault = new IllegalStateException("injected provider failure");
        @Override public float[] font(String family,float size,int weight,boolean italic) {
            if(fail) throw fault;
            return new float[]{badMetrics?Float.NaN:size*.8f,size*.2f};
        }
        @Override public float[] shape(byte[] bytes,String family,float size,int weight,boolean italic,
                float letter,float word,float line,float half,float width,int maxLines) {
            if(fail) throw fault;
            String s=new String(bytes,StandardCharsets.UTF_8);sawRocket|=s.contains("🚀");
            float w=s.codePointCount(0,s.length())*size*.5f;
            return new float[]{w,line,w,1};
        }
    }
    private static NativeStyleFrame.Frame build(NativeStyleFrame engine,ViewMirror mirror,byte[] sheet,NativeStyleFrame.Frame prior) {
        return engine.build(mirror,sheet,new NativeStyleFrame.Environment(320,240,1,1,false,8985,true,NativeStyleFrame.MotionPolicy.LIVE,100),new long[]{1,2,3},new long[]{-1,-1,-1,-1,-1},
                new long[0],new float[0],new long[0],prior);
    }
    public static void main(String[] args) throws Exception {
        byte[] sheet=Files.readAllBytes(Path.of(args[0]));Facts facts=new Facts();
        NativeStyleFrame engine=new NativeStyleFrame(facts);ViewMirror mirror=new ViewMirror();
        Wire2.Op text=new Wire2.Op();text.type="createText";text.id=1;text.value="hello 🚀";dev.lakeport.runtime.MirrorFixture.apply(mirror,text);
        NativeStyleFrame.Frame first=build(engine,mirror,sheet,null);
        if(first.geometry(1)==null||first.geometry(1)[4]<=0||!facts.sawRocket)throw new AssertionError("actual C layout / UTF-8 callback");
        NativeFrameSnapshot projected=first.project();
        java.util.List<?> nodes=(java.util.List<?>)projected.document.get("all_nodes");
        if(nodes.size()<2)throw new AssertionError("synthetic root missing");
        NativeFrameSnapshot.Record projectedText=null;
        for(Object item:nodes) {
            NativeFrameSnapshot.Record node=(NativeFrameSnapshot.Record)item;
            if(Long.valueOf(1).equals(node.get("id"))) projectedText=node;
        }
        if(projectedText==null || !"hello 🚀".equals(projectedText.get("text")))throw new AssertionError("owned text");
        NativeFrameSnapshot.Record style=(NativeFrameSnapshot.Record)projectedText.get("style");
        if(!(style.get("display") instanceof String) || !style.fields.containsKey("transitions")
                || !style.fields.containsKey("custom") || !projectedText.fields.containsKey("anim"))
            throw new AssertionError("style / animation coverage");
        NativeFrameSnapshot.Record visual=(NativeFrameSnapshot.Record)projectedText.get("visual");
        if(visual==null || !visual.fields.keySet().equals(new java.util.HashSet<String>(
                java.util.Arrays.asList("mask","opacity","background_color","color","border_colors",
                        "tx","ty","sx","sy","deg","visible","display","border_styles")))) throw new AssertionError("final visual coverage");
        if(!Double.valueOf(1).equals(visual.get("opacity"))
                || !Double.valueOf(1).equals(visual.get("sx"))
                || !Double.valueOf(1).equals(visual.get("sy"))
                || !(visual.get("visible") instanceof Boolean)
                || !(visual.get("display") instanceof String)
                || ((java.util.List<?>)visual.get("border_colors")).size()!=4
                || ((java.util.List<?>)visual.get("border_styles")).size()!=4)
            throw new AssertionError("final visual defaults / four atomic borders");
        if(args[0].contains("families")) {
            NativeFrameSnapshot.Record rootNode=(NativeFrameSnapshot.Record)nodes.get(0);
            NativeFrameSnapshot.Record rootStyle=(NativeFrameSnapshot.Record)rootNode.get("style");
            if(!"LP_DISP_GRID".equals(rootStyle.get("display")) || !Long.valueOf(0xff123456L).equals(rootStyle.get("color"))
                    || !Long.valueOf(1).equals(rootStyle.get("shadow_count")))throw new AssertionError("nondefault paint/enums");
            NativeFrameSnapshot.Record grid=(NativeFrameSnapshot.Record)rootStyle.get("grid_cols");
            NativeFrameSnapshot.Record transform=(NativeFrameSnapshot.Record)rootStyle.get("transform");
            NativeFrameSnapshot.Record custom=(NativeFrameSnapshot.Record)rootStyle.get("custom");
            NativeFrameSnapshot.Record transitions=(NativeFrameSnapshot.Record)rootStyle.get("transitions");
            if(!Long.valueOf(2).equals(grid.get("count")) || !Long.valueOf(3).equals(transform.get("count"))
                    || !Long.valueOf(1).equals(custom.get("count")) || !Long.valueOf(1).equals(transitions.get("property_count")))
                throw new AssertionError("nested style ownership");
        }
        NativeFrameSnapshot.GradientRef gradient=null;
        if(Path.of(args[0]).getFileName().toString().contains("gradient")) {
            NativeFrameSnapshot.Record rootStyle=(NativeFrameSnapshot.Record)((NativeFrameSnapshot.Record)nodes.get(0)).get("style");
            gradient=(NativeFrameSnapshot.GradientRef)rootStyle.get("precise_gradient");
            if(gradient==null || gradient.styleSlot!=NativeFrameSnapshot.StyleSlot.MAIN)throw new AssertionError("typed gradient missing");
            NativeFrameSnapshot.Raster r=gradient.raster(17,13,1.5,.25,.75);
            if(r.width!=26||r.height!=21||r.stride!=104||r.pixels.length!=546)throw new AssertionError("raster metadata");
            java.nio.ByteBuffer bytes=java.nio.ByteBuffer.allocate(r.pixels.length*4).order(java.nio.ByteOrder.LITTLE_ENDIAN);
            for(int pixel:r.pixels)bytes.putInt(pixel);
            Files.write(Path.of(args[0]+".pixels"),bytes.array());
            for(double bad:new double[]{0,-1,Double.NaN,Double.POSITIVE_INFINITY,9}) {
                try {gradient.raster(17,13,bad,0,0);throw new AssertionError("scale accepted");}
                catch(NativeFrameSnapshot.GradientException expected) { }
            }
            try {gradient.raster(17,13,1,1,0);throw new AssertionError("phase accepted");}
            catch(NativeFrameSnapshot.GradientException expected) { }
            try {gradient.raster(5000,5000,1,0,0);throw new AssertionError("resource accepted");}
            catch(NativeFrameSnapshot.GradientException expected) { if(expected.status!=3)throw expected; }
        }
        try {style.fields.clear();throw new AssertionError("mutable projection");}
        catch(UnsupportedOperationException expected) { }
        long[] identity=first.identity();if(identity[0]!=1||identity[1]!=2||identity[2]!=3)throw new AssertionError("epoch");
        float width=first.geometry(1)[4];
        text.value="changed";text.type="setText";dev.lakeport.runtime.MirrorFixture.apply(mirror,text);
        if(!"hello 🚀".equals(first.semantics()[0].value))throw new AssertionError("canonical snapshot mutated");
        facts.fail=true;
        try {build(engine,mirror,sheet,first);throw new AssertionError("callback failure accepted");}
        catch(IllegalStateException expected) {
            if(expected!=facts.fault)throw new AssertionError("provider exception identity lost",expected);
        }
        if(first.geometry(1)[4]!=width)throw new AssertionError("failed candidate changed prior frame");
        facts.fail=false;
        facts.badMetrics=true;
        // A fresh engine avoids satisfied text cache entries masking callback refusal.
        try(NativeStyleFrame invalidMetricsEngine=new NativeStyleFrame(facts)) {
            try {build(invalidMetricsEngine,mirror,sheet,null);throw new AssertionError("invalid metrics accepted");}
            catch(NativeStyleFrame.BuildException expected) {
                if(expected.status!=6 || expected.getMessage().isEmpty())
                    throw new AssertionError("typed metrics diagnostic",expected);
            }
        }
        facts.badMetrics=false;
        if(first.geometry(1)[4]!=width)throw new AssertionError("metrics refusal changed prior frame");
        try {engine.build(mirror,sheet,new NativeStyleFrame.Environment(320,240,1,1,false,8985,true,NativeStyleFrame.MotionPolicy.LIVE,100),new long[]{1,2,3},
                new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[]{999},first);
            throw new AssertionError("unknown native mount accepted");}
        catch(NativeStyleFrame.BuildException expected) {
            if(expected.status!=1)throw new AssertionError("typed mount diagnostic",expected);
        }
        if(first.geometry(1)[4]!=width)throw new AssertionError("mount refusal mutated prior frame");
        text.value="embedded\u0000NUL";dev.lakeport.runtime.MirrorFixture.apply(mirror,text);
        try {build(engine,mirror,sheet,first);throw new AssertionError("NUL accepted");}
        catch(NativeStyleFrame.BuildException expected) {
            if(expected.status!=4 || expected.nodeId!=1 || expected.getMessage().isEmpty())
                throw new AssertionError("typed NUL diagnostic",expected);
        }
        text.value="changed";dev.lakeport.runtime.MirrorFixture.apply(mirror,text);
        java.lang.reflect.Method query=NativeStyleFrame.class.getDeclaredMethod("identity0",long.class);
        query.setAccessible(true);
        java.lang.reflect.Method projectQuery=NativeStyleFrame.class.getDeclaredMethod("project0",long.class,int.class);
        projectQuery.setAccessible(true);
        java.lang.reflect.Field handle=first.getClass().getDeclaredField("handle");handle.setAccessible(true);
        for(int budget:new int[]{0,1,10,100}) {
            try {projectQuery.invoke(null,handle.getLong(first),budget);throw new AssertionError("injection accepted");}
            catch(java.lang.reflect.InvocationTargetException expected) {
                if(!(expected.getCause() instanceof OutOfMemoryError))throw expected;
            }
            if(first.geometry(1)[4]!=width)throw new AssertionError("projection failure mutated C frame");
            try(NativeFrameSnapshot probe=first.project()) { if(probe.document==null)throw new AssertionError("projection"); }
        }

        for(long invalid:new long[]{0,-1,Long.MAX_VALUE}) {
            try {projectQuery.invoke(null,invalid,-1);throw new AssertionError("invalid projection capability");}
            catch(java.lang.reflect.InvocationTargetException expected) {
                if(!(expected.getCause() instanceof IllegalArgumentException))throw expected;
            }
            try {query.invoke(null,invalid);throw new AssertionError("invalid capability accepted");}
            catch(java.lang.reflect.InvocationTargetException expected) {
                if(!(expected.getCause() instanceof IllegalArgumentException)) throw expected;
            }
        }
        try(NativeStyleFrame.Frame next=build(engine,mirror,sheet,first)) {
            if(!"changed".equals(next.semantics()[0].value))throw new AssertionError("new semantics");
        }
        try {engine.build(mirror,sheet,new NativeStyleFrame.Environment(320,240,1,1,false,8985,true,NativeStyleFrame.MotionPolicy.LIVE,100),new long[]{1,2},
                new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],first);
            throw new AssertionError("invalid epoch shape accepted");}
        catch(NativeStyleFrame.BuildException expected) {
            if(expected.status!=1 || expected.nodeId!=-1)throw new AssertionError("request diagnostic",expected);
        }
        try(NativeStyleFrame.Frame viewport=engine.build(mirror,sheet,new NativeStyleFrame.Environment(180,120,1,1,false,8985,true,NativeStyleFrame.MotionPolicy.LIVE,120),new long[]{1,2,4},
                new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],first)) {
            if(viewport.identity()[2]!=4 || first.identity()[2]!=3 || first.geometry(1)[4]!=width)
                throw new AssertionError("viewport candidate changed old frame identity/geometry");
        }
        NativeStyleFrame.Frame reader=first.retain();first.close();mirror.close();engine.close();
        if(reader.geometry(1)[4]!=width||!"hello 🚀".equals(reader.semantics()[0].value))throw new AssertionError("retained frame lost source");
        NativeFrameSnapshot afterClose=reader.project();
        if(!afterClose.document.fields.keySet().equals(projected.document.fields.keySet()))throw new AssertionError("reader projection");
        Thread readerThread=new Thread(() -> { try(NativeFrameSnapshot probe=reader.project()) { if(probe.document==null)throw new AssertionError("reader projection"); } });
        readerThread.start();readerThread.join();
        reader.close();
        if(gradient!=null) {
            gradient.raster(17,13,1.5,.25,.75);
            projected.close();
            try {gradient.raster(17,13,1,0,0);throw new AssertionError("closed snapshot accepted");}
            catch(IllegalStateException expected) { }
        }
        projected.close();
        afterClose.close();
        if(!"hello 🚀".equals(projectedText.get("text")))throw new AssertionError("snapshot lifetime");
        try {reader.identity();throw new AssertionError("closed frame accepted");}catch(IllegalStateException expected) { }
        System.out.println("NativeStyleFrameTest: PASS (actual C engine, synthetic facts, UTF-8, snapshot, failure preservation, retained reader)");
    }
}
