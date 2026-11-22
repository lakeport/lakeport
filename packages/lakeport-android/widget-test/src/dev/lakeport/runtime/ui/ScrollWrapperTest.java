package dev.lakeport.runtime.ui;
import android.view.View;
import dev.lakeport.runtime.*;
import dev.lakeport.runtime.css.ViewportContext;
import java.lang.reflect.Field;
import java.nio.file.*;
import java.util.Map;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import static org.junit.Assert.*;
/** Current production C/JNI and actual Android widgets; coherent synthetic session, no app/device claim. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk=28,manifest=Config.NONE,qualifiers="mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class ScrollWrapperTest {
 static byte[] css(String name)throws Exception{return Files.readAllBytes(Path.of(System.getProperty("widget.task"),"fixtures",name+".lpcss"));}
 @SuppressWarnings("unchecked") static LakeportAndroidRenderer.NodeView node(LakeportAndroidRenderer r,long id)throws Exception{Field f=LakeportAndroidRenderer.class.getDeclaredField("views");f.setAccessible(true);return ((Map<Long,LakeportAndroidRenderer.NodeView>)f.get(r)).get(id);}
 static void layout(View v){v.measure(View.MeasureSpec.makeMeasureSpec(320,View.MeasureSpec.EXACTLY),View.MeasureSpec.makeMeasureSpec(240,View.MeasureSpec.EXACTLY));v.layout(0,0,320,240);}
 static void attached(LakeportAndroidRenderer r)throws Exception{
  LakeportAndroidRenderer.NodeView n=node(r,1);assertNotNull(n.hs);assertNotNull(n.vs);assertEquals("horizontal wrapper keeps content",1,n.hs.getChildCount());assertSame(n.box,n.hs.getChildAt(0));assertSame(n.hs,n.vs.getChildAt(0));assertEquals(1,n.box.getChildCount());assertSame(node(r,2).outer,n.box.getChildAt(0));assertEquals("horizontal viewport width",100,n.hs.getWidth());assertTrue(n.box.getWidth()>=300);
 }
 @Test public void childrenAndOffsetsSurviveWrapperChanges()throws Exception{
  LakeportSession session=new LakeportSession(new Lp2Client(),new Wire2.Epoch(42,1,1),(r,d)->{},rev->true);ScrollFixture.create(session);
  LakeportAndroidRenderer r=new LakeportAndroidRenderer(RuntimeEnvironment.getApplication(),session,css("scroll-dual"),new ViewportContext(320,240,1,false),new LakeportAndroidRenderer.Host(){public void failed(String s){throw new AssertionError(s);}public void documentBackground(int c){}});
  try{
   r.hydrate();layout(r.view());attached(r);LakeportAndroidRenderer.NodeView n=node(r,1);View box=n.box,child=node(r,2).outer;assertTrue("coherent accepted source",n.binding.matches(session.hostEpoch,session.state.generation));
   n.hs.scrollTo(37,0);n.vs.scrollTo(0,41);assertEquals(37,n.hs.getScrollX());assertEquals(41,n.vs.getScrollY());r.relayout();layout(r.view());assertEquals(37,node(r,1).el.scroll_offset_x,0);assertEquals(41,node(r,1).el.scroll_offset_y,0);
   r.updateStylesheet(css("scroll-visible"));layout(r.view());assertSame(box,node(r,1).box);assertSame(box,node(r,1).outer);assertNull(node(r,1).hs);assertNull(node(r,1).vs);assertSame(child,node(r,2).outer);assertSame(child,node(r,1).box.getChildAt(0));
   r.updateStylesheet(css("scroll-dual"));layout(r.view());attached(r);assertSame(box,node(r,1).box);assertSame(child,node(r,2).outer);
  }finally{r.tearDown();session.dispose("test-finished");}
 }
}
