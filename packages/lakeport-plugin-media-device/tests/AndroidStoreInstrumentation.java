package dev.lakeport.plugins.media;
import android.app.Instrumentation;
import android.os.Bundle;
import android.util.Base64;
import org.json.JSONObject;
import java.util.Arrays;

/** Executes real private filesystem operations under the target APK UID. */
public final class AndroidStoreInstrumentation extends Instrumentation {
    private String phase="write";
    public void onCreate(Bundle b){super.onCreate(b);if(b!=null)phase=b.getString("phase","write");start();}
    static void check(boolean yes,String message){if(!yes)throw new AssertionError(message);}
    public void onStart(){Bundle result=new Bundle();try{
        AttachmentStore fs=new AttachmentStore(getTargetContext());String owner=fs.owner();
        if(phase.equals("verify")){
            JSONObject draft=fs.loadDraft(owner);check(draft.getString("text").equals("native persisted draft"),"separate-process text restore");
            JSONObject restored=fs.restore(owner,draft.getString("attachment"));
            String handle=restored.getString("handle");
            byte[] a=Base64.decode(fs.read(owner,handle,0,24576).getString("base64"),Base64.DEFAULT);
            byte[] b=Base64.decode(fs.read(owner,handle,24576,24576).getString("base64"),Base64.DEFAULT);
            check(a.length+b.length==30001,"separate-process size");
            for(int i=0;i<30001;i++)check((i<a.length?a[i]:b[i-a.length])==(byte)(i%251),"separate-process byte identity");
            fs.revoke(owner);result.putString("stream","Native Android separate-process draft+attachment restore PASS pid="+android.os.Process.myPid()+"\n");finish(-1,result);return;
        }
        byte[] original=new byte[30001];for(int i=0;i<original.length;i++)original[i]=(byte)(i%251);
        JSONObject file=fs.add(owner,original,"application/octet-stream","native-bytes");String handle=file.getString("handle");
        byte[] first=Base64.decode(fs.read(owner,handle,0,24576).getString("base64"),Base64.DEFAULT);
        byte[] last=Base64.decode(fs.read(owner,handle,24576,24576).getString("base64"),Base64.DEFAULT);
        byte[] actual=new byte[first.length+last.length];System.arraycopy(first,0,actual,0,first.length);System.arraycopy(last,0,actual,first.length,last.length);
        check(Arrays.equals(original,actual),"bounded byte identity");
        try{fs.read(owner,handle,0,24577);throw new AssertionError("unbounded bridge read");}catch(IllegalArgumentException expected){}
        try{fs.read(fs.owner(),handle,0,1);throw new AssertionError("cross owner");}catch(java.io.IOException expected){}
        String id=fs.persist(owner,handle);fs.saveDraft(owner,"native persisted draft",id);fs.revoke(owner);
        try{fs.read(owner,handle,0,1);throw new AssertionError("revoked read");}catch(java.io.IOException expected){}
        AttachmentStore reopened=new AttachmentStore(getTargetContext());String next=reopened.owner();
        check(reopened.loadDraft(next).getString("text").equals("native persisted draft"),"draft restore");
        JSONObject restored=reopened.restore(next,id);check(restored.getInt("byteLength")==original.length,"attachment restore");
        reopened.release(next,restored.getString("handle"));reopened.release(next,restored.getString("handle"));
        try{reopened.restore(next,"../../etc/passwd");throw new AssertionError("traversal");}catch(java.io.IOException expected){}
        reopened.revoke(next);
        result.putString("stream","Native Android filesystem PASS: bounded exact bytes, cross-owner/revoke, private persistence/reopen, draft restore, idempotent release, traversal rejection. Not Harbor UI acceptance. pid="+android.os.Process.myPid()+"\n");finish(-1,result);
    }catch(Throwable e){result.putString("stream","FAIL "+e);finish(0,result);}}
}
