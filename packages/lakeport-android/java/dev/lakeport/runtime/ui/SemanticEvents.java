package dev.lakeport.runtime.ui;

import android.view.KeyEvent;
import android.view.MotionEvent;
import dev.lakeport.runtime.NativeWire;
import java.util.function.Consumer;

/** Platform input projection. Admission and capture lifetimes remain session-owned. */
public final class SemanticEvents {
    public static final String[] KINDS={
        "click","pointerDown","pointerMove","pointerUp","pointerCancel",
        "keyDown","keyUp","focus","blur","scroll",
        "touchStart","touchMove","touchEnd","touchCancel","pan","pinch","swipe",
        "change","submit","close",
        "pointerEnter","pointerLeave","wheel","doubleClick","contextMenu","longPress","beforeInput"
    };
    private final float density;
    private final float touchSlopPx;
    private final Consumer<NativeWire.Event> sink;
    private float startX,startY,pinch;
    private boolean panning;
    public SemanticEvents(float density,Consumer<NativeWire.Event> sink) {
        this(density,8f*density,sink);
    }
    public SemanticEvents(float density,float touchSlopPx,Consumer<NativeWire.Event> sink) {
        this.density=density;
        this.touchSlopPx=Math.max(0f,touchSlopPx);
        this.sink=sink;
    }
    static long fixed(double n) {
        double scaled=n*1000;
        if(!Double.isFinite(scaled) || scaled>=0x1p63 || scaled < -0x1p63)
            throw new IllegalArgumentException("element event coordinate exceeds host integer range");
        return Math.round(scaled);
    }
    private static void modifiers(NativeWire.Pointer p,int m) {
        p.shift=(m&KeyEvent.META_SHIFT_ON)!=0;p.control=(m&KeyEvent.META_CTRL_ON)!=0;
        p.alt=(m&KeyEvent.META_ALT_ON)!=0;p.meta=(m&KeyEvent.META_META_ON)!=0;
    }
    public static NativeWire.Event buildKeyEvent(KeyEvent e) {
        if(e==null || (e.getAction()!=KeyEvent.ACTION_DOWN && e.getAction()!=KeyEvent.ACTION_UP))return null;
        NativeWire.Event out=new NativeWire.Event();out.kind=e.getAction()==KeyEvent.ACTION_DOWN?5:6;
        out.code=KeyEvent.keyCodeToString(e.getKeyCode());
        int unicode=e.getUnicodeChar();
        switch(e.getKeyCode()) {
        case KeyEvent.KEYCODE_ESCAPE:out.key="Escape";break;
        case KeyEvent.KEYCODE_ENTER:out.key="Enter";break;
        case KeyEvent.KEYCODE_DEL:out.key="Backspace";break;
        case KeyEvent.KEYCODE_TAB:out.key="Tab";break;
        case KeyEvent.KEYCODE_DPAD_LEFT:out.key="ArrowLeft";break;
        case KeyEvent.KEYCODE_DPAD_RIGHT:out.key="ArrowRight";break;
        case KeyEvent.KEYCODE_DPAD_UP:out.key="ArrowUp";break;
        case KeyEvent.KEYCODE_DPAD_DOWN:out.key="ArrowDown";break;
        default:out.key=unicode>0 && Character.isValidCodePoint(unicode)?new String(Character.toChars(unicode)):out.code;break;
        }
        out.repeat=e.getRepeatCount()>0;modifiers(out.pointer,e.getMetaState());return out;
    }
    public void key(KeyEvent e) {
        NativeWire.Event out=buildKeyEvent(e);
        if(out!=null)sink.accept(out);
    }
    private NativeWire.Pointer pointer(MotionEvent e,int i) {
        NativeWire.Pointer p=new NativeWire.Pointer();p.id=e.getPointerId(i);
        p.x=fixed(e.getX(i)/density);p.y=fixed(e.getY(i)/density);p.pressure=fixed(e.getPressure(i));
        if(p.pressure<0)throw new IllegalArgumentException("negative pointer pressure");
        p.buttons=e.getButtonState();modifiers(p,e.getMetaState());return p;
    }
    public static NativeWire.Event scroll(float x,float y,float dx,float dy) {
        NativeWire.Event out=new NativeWire.Event();out.kind=9;out.x=fixed(x);out.y=fixed(y);out.deltaX=fixed(dx);out.deltaY=fixed(dy);return out;
    }
    public void motion(MotionEvent e) {
        int action=e.getActionMasked();
        // Scroll payloads report actual scroll offsets from the native scroller.
        // A wheel sample alone is not a scroll and may be consumed by a widget.
        if(action==MotionEvent.ACTION_SCROLL)return;
        if(action==MotionEvent.ACTION_HOVER_ENTER || action==MotionEvent.ACTION_HOVER_EXIT) {
            NativeWire.Event hover=new NativeWire.Event();
            hover.kind=action==MotionEvent.ACTION_HOVER_ENTER?20:21;
            hover.pointer=pointer(e,e.getActionIndex());
            sink.accept(hover);
            return;
        }
        int k;
        switch(action) {
        case MotionEvent.ACTION_DOWN:case MotionEvent.ACTION_POINTER_DOWN:k=1;break;
        case MotionEvent.ACTION_MOVE:k=2;break;
        case MotionEvent.ACTION_UP:case MotionEvent.ACTION_POINTER_UP:k=3;break;
        case MotionEvent.ACTION_CANCEL:k=4;break;
        default:return;
        }
        int index=e.getActionIndex();
        if(k==2) { for(int i=0;i<e.getPointerCount();i++){NativeWire.Event out=new NativeWire.Event();out.kind=k;out.pointer=pointer(e,i);sink.accept(out);} }
        else { NativeWire.Event out=new NativeWire.Event();out.kind=k;out.pointer=pointer(e,index);sink.accept(out); }
        if(e.getToolType(index)==MotionEvent.TOOL_TYPE_FINGER) {
            NativeWire.Event touch=new NativeWire.Event();touch.kind=k+9;
            int count=(k==1 || k==3)?1:e.getPointerCount();
            touch.contacts=new NativeWire.Pointer[count];
            for(int i=0;i<count;i++)touch.contacts[i]=pointer(e,(k==1 || k==3)?index:i);
            sink.accept(touch);
        }
        if(action==MotionEvent.ACTION_DOWN){startX=e.getX();startY=e.getY();pinch=0;panning=false;}
        if(e.getPointerCount()==2 && action==MotionEvent.ACTION_POINTER_DOWN)pinch=distance(e);
        if(k==2 || k==3) {
            double dist=Math.hypot(e.getX()-startX,e.getY()-startY);
            if(k==2 && !panning && dist>=touchSlopPx)panning=true;
            if((k==2 && panning) || (k==3 && dist>=touchSlopPx)) {
                NativeWire.Event g=new NativeWire.Event();g.kind=k==2?14:16;g.x=fixed(e.getX()/density);g.y=fixed(e.getY()/density);
                g.deltaX=fixed((e.getX()-startX)/density);g.deltaY=fixed((e.getY()-startY)/density);g.scale=1000;
                sink.accept(g);
            }
            if(k==2 && e.getPointerCount()==2 && pinch>0){
                NativeWire.Event p=new NativeWire.Event();p.kind=15;p.x=fixed(e.getX()/density);p.y=fixed(e.getY()/density);
                p.deltaX=fixed((e.getX()-startX)/density);p.deltaY=fixed((e.getY()-startY)/density);
                p.scale=fixed(distance(e)/pinch);sink.accept(p);
            }
        }
        if(k==3 || k==4){pinch=0;panning=false;}
    }
    private static float distance(MotionEvent e) { return (float)Math.hypot(e.getX(0)-e.getX(1),e.getY(0)-e.getY(1)); }
}
