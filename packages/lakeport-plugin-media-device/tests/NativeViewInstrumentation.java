package dev.lakeport.runtime;
import android.app.Instrumentation;
import android.os.Bundle;
import android.view.*;
import android.widget.FrameLayout;
import dev.lakeport.runtime.css.*;
import dev.lakeport.runtime.plugin.*;
import dev.lakeport.runtime.ui.*;
import dev.lakeport.runtime.layout.*;
import java.io.*;
import java.util.*;

/** Real Android views/resources and accepted compiled Lean initial plan; explicit synthetic mirror removal fixture. */
public final class NativeViewInstrumentation extends Instrumentation {
    private static long findNative(ViewMirror mirror,ViewMirror.Node node,String type) {
        if(node.element!=null) { Object[] c=(Object[])node.element[0];if("nativeView".equals(c[0]) && type.equals(c[1]))return node.id; }
        for(Long id:node.children) { long found=findNative(mirror,mirror.get(id),type);if(found>=0)return found; }return -1;
    }
    public void onCreate(Bundle b){super.onCreate(b);start();}
    static void check(boolean b,String m){if(!b)throw new AssertionError(m);}
    public void onStart(){final Throwable[] failure={null};
        runOnMainSync(()->{try{execute();}catch(Throwable e){failure[0]=e;}});
        Bundle result=new Bundle();result.putString("stream",failure[0]==null?
            "Real Android renderer/compiled Lean initial plan PASS: view reparent/relayout retains resource, remount/factory replacement/removal/session disposal close once; reentrant disposal/creation teardown cannot remount or leak returned resource. Removal fixture mutates mirror explicitly; not a refinement proof.\n":"FAIL "+failure[0]+"\n");
        finish(failure[0]==null?-1:0,result);
    }
    private void execute()throws Exception{
        File data=new File(getTargetContext().getFilesDir(),"native-view-resource");try(FileOutputStream f=new FileOutputStream(data)){f.write(new byte[]{1,2,3});}
        List<FileInputStream> resources=new ArrayList<>();List<View> mounted=new ArrayList<>();final int[] oldClosed={0},newClosed={0};
        final boolean[] tearDownOnDispose={false};final LakeportAndroidRenderer[] active={null};
        class Factory implements LakeportNativeViewFactory {
            final boolean old;Factory(boolean old){this.old=old;}
            public View createView(android.content.Context c,dev.lakeport.runtime.plugin.NativeProperties props){try{
                FileInputStream stream=new FileInputStream(data);resources.add(stream);View v=new View(c);v.setTag(stream);mounted.add(v);return v;
            }catch(IOException e){throw new RuntimeException(e);}}
            public void updateView(View v,dev.lakeport.runtime.plugin.NativeProperties props){}
            public void disposeView(View v){try{if(old)oldClosed[0]++;else newClosed[0]++;((FileInputStream)v.getTag()).close();if(tearDownOnDispose[0])active[0].tearDown();}catch(IOException e){throw new RuntimeException(e);}}
        }
        String type="dev.lakeport.media.attachment-host";LakeportPluginRegistry registry=LakeportPluginRegistry.getInstance();registry.registerView(type,new Factory(true));
        LakeportSession session=new LakeportSession(new Lp2Client(),new Wire2.Epoch(42,1,1),(r,d)->{},revision->true);
        check(session.start().installed(),"actual compiled Lean initialize failed");
        LakeportAndroidRenderer renderer=new LakeportAndroidRenderer(getTargetContext(),session,new CssCascadeResolver(LpCssStylesheet.empty()),new ViewportContext(390,844,1,false,1),new LakeportAndroidRenderer.Host(){
            public void failed(String m){if(!m.startsWith("disposed:"))throw new AssertionError(m);}
            public void documentBackground(int argb){}
        });
        active[0]=renderer;session.setListener(renderer);renderer.hydrate();check(mounted.size()==1,"native instance not mounted");
        View first=mounted.get(0);FrameLayout other=new FrameLayout(getTargetContext());if(first.getParent() instanceof ViewGroup)((ViewGroup)first.getParent()).removeView(first);other.addView(first);
        renderer.relayout();check(mounted.size()==1&&resources.get(0).getChannel().isOpen(),"layout reparent disposed view");
        renderer.hydrate();check(oldClosed[0]==1&&mounted.size()==2&&!resources.get(0).getChannel().isOpen(),"remount did not close old instance once");
        registry.registerView(type,new Factory(false));renderer.relayout();check(oldClosed[0]==2&&mounted.size()==3,"factory replacement lifetime");
        long nativeId=-1;for(ViewMirror.Node n:session.mirror.roots()) { long found=findNative(session.mirror,n,type);if(found>=0)nativeId=found; }
        check(nativeId>=0,"compiled app native node missing");
        Object[] nativeProps=session.mirror.get(nativeId).element;
        Wire2.Op remove=new Wire2.Op();remove.type="remove";remove.id=nativeId;List<ViewMirror.Node> gone=session.mirror.apply(remove);
        renderer.committed(session,new LakeportSession.Commit(Collections.singletonList(remove),gone,null,false));check(newClosed[0]==1,"true removal not disposed once");
        Wire2.Op create=new Wire2.Op();create.type="createElement";create.element=nativeProps;create.id=nativeId;session.mirror.apply(create);
        renderer.committed(session,new LakeportSession.Commit(Collections.singletonList(create),Collections.emptyList(),null,false));check(mounted.size()==4,"remount fixture missing");
        tearDownOnDispose[0]=true;
        registry.registerView(type,new LakeportNativeViewFactory(){
            public View createView(android.content.Context c,dev.lakeport.runtime.plugin.NativeProperties props){throw new AssertionError("created after reentrant disposal teardown");}
            public void updateView(View v,dev.lakeport.runtime.plugin.NativeProperties props){}
        });
        renderer.relayout();renderer.relayout();check(newClosed[0]==2&&mounted.size()==4,"dispose callback remounted after teardown");
        final LakeportAndroidRenderer[] creating={null};final int[] creationClosed={0};
        registry.registerView(type,new LakeportNativeViewFactory(){
            public View createView(android.content.Context c,dev.lakeport.runtime.plugin.NativeProperties props){try{
                FileInputStream stream=new FileInputStream(data);resources.add(stream);View view=new View(c);view.setTag(stream);mounted.add(view);
                creating[0].tearDown();return view;
            }catch(IOException e){throw new RuntimeException(e);}}
            public void updateView(View v,dev.lakeport.runtime.plugin.NativeProperties props){}
            public void disposeView(View v){try{creationClosed[0]++;((FileInputStream)v.getTag()).close();}catch(IOException e){throw new RuntimeException(e);}}
        });
        creating[0]=new LakeportAndroidRenderer(getTargetContext(),session,new CssCascadeResolver(LpCssStylesheet.empty()),new ViewportContext(390,844,1,false,1),new LakeportAndroidRenderer.Host(){
            public void failed(String m){if(!m.startsWith("disposed:"))throw new AssertionError(m);}
            public void documentBackground(int argb){}
        });
        session.setListener(creating[0]);creating[0].hydrate();creating[0].relayout();
        check(creationClosed[0]==1&&mounted.size()==5,"factory-created resource not closed on reentrant teardown");
        session.dispose("native-view-test");creating[0].tearDown();creating[0].relayout();
        check(creationClosed[0]==1&&mounted.size()==5,"session teardown repeated or remounted");
        for(FileInputStream r:resources)check(!r.getChannel().isOpen(),"native file resource still open");
        check(data.delete(),"test resource cleanup failed");
    }
}
