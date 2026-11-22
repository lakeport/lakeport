package dev.lakeport.runtime.ui;

import android.text.Editable;
import android.text.TextWatcher;
import android.view.MotionEvent;
import android.widget.EditText;
import dev.lakeport.runtime.*;
import dev.lakeport.runtime.css.ViewportContext;
import java.nio.file.*;
import java.lang.reflect.Field;
import java.util.*;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import static org.junit.Assert.*;

/** Production widgets and shared C frames; synthetic transport, no Lean/device/paint claim. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk=28, manifest=Config.NONE)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class WidgetRegressionTest {
    static byte[] css(String name) throws Exception {
        return Files.readAllBytes(Path.of(System.getProperty("widget.task"),"fixtures",name+".lpcss"));
    }
    @SuppressWarnings("unchecked")
    static LakeportAndroidRenderer.NodeView node(LakeportAndroidRenderer r,long id) throws Exception {
        Field f=LakeportAndroidRenderer.class.getDeclaredField("views");f.setAccessible(true);
        return ((Map<Long,LakeportAndroidRenderer.NodeView>)f.get(r)).get(id);
    }
    static void input(LakeportSession s,long id,String value,boolean enabled) {
        Wire2.Op op=new Wire2.Op();op.element=dev.lakeport.runtime.MirrorFixture.props(13);op.type="createElement";op.id=id;op.value=value;op.enabled=enabled;op.label="Input";
        dev.lakeport.runtime.MirrorFixture.apply(s.mirror,op);
    }
    @Test public void actualWidgetsRetainStateAcrossNativeFrames() throws Exception {
        assertTrue(Lp2Native.loadError(),Lp2Native.ensureLoaded());
        LakeportSession s=new LakeportSession(new Lp2Client(),new Wire2.Epoch(42,1,1),(r,d)->{},rev->true);
        List<String> failures=new ArrayList<>();
        LakeportAndroidRenderer r=null;
        try {
            input(s,1,"populated",true);
            r=new LakeportAndroidRenderer(RuntimeEnvironment.getApplication(),s,css("visible"),
                new ViewportContext(320,240,1,false),new LakeportAndroidRenderer.Host(){
                    public void failed(String m){failures.add(m);}
                    public void documentBackground(int argb){}
                });
            dev.lakeport.runtime.layout.AndroidFrameMeasurements facts =
                new dev.lakeport.runtime.layout.AndroidFrameMeasurements(RuntimeEnvironment.getApplication().getAssets(),null,1);
            System.out.println("ACTUAL_ROBOLECTRIC_FONT="+Arrays.toString(facts.font("sans-serif",16,400,false)));
            System.out.println("ACTUAL_ROBOLECTRIC_SHAPE="+Arrays.toString(facts.shape(
                "populated".getBytes(java.nio.charset.StandardCharsets.UTF_8),"sans-serif",16,400,false,0,0,19.2f,1.6f,200,0)));
            r.hydrate();
            EditText edit=node(r,1).edit;
            assertEquals("populated",edit.getText().toString());
            assertTrue("native selection remains enabled",edit.isLongClickable());
            edit.setSelection(2,6);
            int[] mutations={0};
            edit.addTextChangedListener(new TextWatcher(){
                public void beforeTextChanged(CharSequence t,int st,int count,int after){}
                public void onTextChanged(CharSequence t,int st,int before,int count){mutations[0]++;}
                public void afterTextChanged(Editable e){}
            });
            r.updateStylesheet(css("hidden"));
            assertSame(edit,node(r,1).edit);
            assertEquals("populated",edit.getText().toString());
            assertEquals(2,edit.getSelectionStart());assertEquals(6,edit.getSelectionEnd());
            r.updateStylesheet(css("visible"));
            r.updateStylesheet(css("restyle"));
            assertSame(edit,node(r,1).edit);
            assertEquals("populated",edit.getText().toString());
            assertEquals(2,edit.getSelectionStart());assertEquals(6,edit.getSelectionEnd());
            assertEquals("CSS-only frames must not call text setters",0,mutations[0]);
            r.updateStylesheet(css("hidden"));
            input(s,2,"initially hidden",true);
            r.updateStylesheet(css("hidden")); // no Commit/createInput value-write list
            r.updateStylesheet(css("visible"));
            assertEquals("initially hidden",node(r,2).edit.getText().toString());
            input(s,3,"newly materialized",true);
            r.updateStylesheet(css("visible")); // no hydrate/writeAll or physical value op
            assertEquals("newly materialized",node(r,3).edit.getText().toString());
            r.updateStylesheet(css("pointer"));
            MotionEvent event=MotionEvent.obtain(0,0,MotionEvent.ACTION_DOWN,1,1,0);
            try {assertFalse("pointer-events:none rejects widget dispatch",edit.dispatchTouchEvent(event));}
            finally {event.recycle();}
            assertEquals(0,mutations[0]);
            assertNull(s.terminal);
            assertTrue("unexpected host failures "+failures,failures.isEmpty());
        } finally {
            if(r!=null)r.tearDown();
            s.dispose("widget fixture complete");
            assertEquals(0,s.mirror.size());
            assertTrue("unexpected host failures "+failures,failures.isEmpty());
        }
    }
}
