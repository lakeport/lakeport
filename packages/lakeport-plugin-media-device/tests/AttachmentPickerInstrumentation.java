package dev.lakeport.plugins.media;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.os.Bundle;
import java.util.concurrent.*;

@SuppressWarnings("deprecation")
public final class AttachmentPickerInstrumentation extends Instrumentation {
    public void onCreate(Bundle state){super.onCreate(state);start();}
    static void check(boolean ok,String message){if(!ok)throw new AssertionError(message);}
    private void onMain(Runnable operation){
        final Throwable[] failure={null};
        runOnMainSync(()->{try{operation.run();}catch(Throwable e){failure[0]=e;}});
        if(failure[0]!=null)throw new AssertionError(failure[0]);
    }
    public void onStart(){Throwable failure=null;
        try{execute();}catch(Throwable e){failure=e;}
        AttachmentPickerProbeActivity activity=AttachmentPickerProbeActivity.current;
        if(activity!=null)runOnMainSync(activity::finish);
        Bundle result=new Bundle();result.putString("stream",failure==null?
            "PASS real Android Fragment/Activity: cold restored fragment with null saved state/callback never launches UI; cancelled late permission/result ignored; real Activity recreation cancels once and restored fragment never switches to library. External intents intentionally blocked: no capture-success claim.\n":"FAIL "+failure+"\n");
        finish(failure==null?-1:0,result);
    }
    private void execute()throws Exception{
        AttachmentPickerProbeActivity activity=(AttachmentPickerProbeActivity)startActivitySync(new Intent(getTargetContext(),AttachmentPickerProbeActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        final int[] callbacks={0};
        final AttachmentPicker[] live={null};
        onMain(()->{
            // Android may restore a fragment with null saved instance state.
            Fragment orphan=new AttachmentPicker();activity.getFragmentManager().beginTransaction().add(orphan,"orphan").commitNow();
            activity.getFragmentManager().executePendingTransactions();
            check(AttachmentPickerProbeActivity.launches==0,"restored callback-less fragment launched external UI");
            check(activity.getFragmentManager().findFragmentByTag("orphan")==null,"orphan fragment retained");
            live[0]=AttachmentPicker.open(activity,false,(data,mime,name,error)->{
                check(data==null&&error instanceof CancellationException,"cancel returned media success");callbacks[0]++;
            });
            check(AttachmentPickerProbeActivity.launches==1,"live library operation did not reach intent boundary");
            live[0].cancel();live[0].cancel();
            live[0].onRequestPermissionsResult(22,new String[]{android.Manifest.permission.CAMERA},new int[]{PackageManager.PERMISSION_GRANTED});
            live[0].onActivityResult(21,Activity.RESULT_OK,new Intent());
            activity.getFragmentManager().executePendingTransactions();
            check(callbacks[0]==1&&AttachmentPickerProbeActivity.launches==1,"cancelled late permission/result launched UI or completed again");
            live[0]=AttachmentPicker.open(activity,false,(data,mime,name,error)->{
                check(data==null&&error instanceof CancellationException,"destroy returned media success");callbacks[0]++;
            });
            check(AttachmentPickerProbeActivity.launches==2,"second live request missing");
            AttachmentPickerProbeActivity.resumed=new CountDownLatch(1);activity.recreate();
        });
        check(AttachmentPickerProbeActivity.resumed.await(10,TimeUnit.SECONDS),"Activity recreation resume timed out");waitForIdleSync();
        onMain(()->{
            check(AttachmentPickerProbeActivity.current!=activity,"Activity was not recreated");
            AttachmentPickerProbeActivity.current.getFragmentManager().executePendingTransactions();
            check(AttachmentPickerProbeActivity.launches==2,"restored picker switched source/launched UI");
            check(callbacks[0]==2,"Activity destroy did not cancel exactly once");
            live[0].onRequestPermissionsResult(22,new String[]{android.Manifest.permission.CAMERA},new int[]{PackageManager.PERMISSION_GRANTED});
            live[0].cancel();
            check(callbacks[0]==2&&AttachmentPickerProbeActivity.launches==2,"destroyed picker admitted late callback");
        });
    }
}
