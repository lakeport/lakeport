package dev.lakeport.runtime.ui;
import android.os.SystemClock;
import android.view.MotionEvent;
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
/**
 * Text mirror nodes carry no enabled flag, so their views must not absorb pointers as a
 * disabled control would. Found on an Android 15 emulator: taps on a button label never
 * reached the element's click listener. Current production C/JNI and actual widgets;
 * coherent synthetic session, no app/device claim.
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk=28,manifest=Config.NONE,qualifiers="mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class TextPointerTest {
 static byte[] css(String name)throws Exception{return Files.readAllBytes(Path.of(System.getProperty("widget.task"),"fixtures",name+".lpcss"));}
 @SuppressWarnings("unchecked") static LakeportAndroidRenderer.NodeView node(LakeportAndroidRenderer r,long id)throws Exception{Field f=LakeportAndroidRenderer.class.getDeclaredField("views");f.setAccessible(true);return ((Map<Long,LakeportAndroidRenderer.NodeView>)f.get(r)).get(id);}
 @Test public void textNodeDoesNotAbsorbElementPointer()throws Exception{
  LakeportSession session=new LakeportSession(new Lp2Client(),new Wire2.Epoch(42,1,1),(r,d)->{},rev->true);TextPointerFixture.create(session);
  LakeportAndroidRenderer r=new LakeportAndroidRenderer(RuntimeEnvironment.getApplication(),session,css("text-pointer"),new ViewportContext(320,240,1,false),new LakeportAndroidRenderer.Host(){public void failed(String s){throw new AssertionError(s);}public void documentBackground(int c){}});
  try{
   r.hydrate();View root=r.view();root.measure(View.MeasureSpec.makeMeasureSpec(320,View.MeasureSpec.EXACTLY),View.MeasureSpec.makeMeasureSpec(240,View.MeasureSpec.EXACTLY));root.layout(0,0,320,240);
   LakeportAndroidRenderer.NodeView box=node(r,1),text=node(r,2);
   assertNotNull("element view",box);assertNotNull("text view",text);assertNotNull(text.text);
   assertTrue("coherent accepted source",text.binding.matches(session.hostEpoch,session.state.generation));
   assertTrue("element enabled",box.el.enabled);
   assertFalse("text mirror nodes carry no enabled flag",text.el.enabled);
   assertTrue("text laid out",text.el.laid_out);
   long t=SystemClock.uptimeMillis();
   MotionEvent down=MotionEvent.obtain(t,t,MotionEvent.ACTION_DOWN,4,4,0);
   try{assertFalse("text view must pass pointers to its element ancestor",text.text.dispatchTouchEvent(down));}finally{down.recycle();}
  }finally{r.tearDown();session.dispose("test-finished");}
 }
}
