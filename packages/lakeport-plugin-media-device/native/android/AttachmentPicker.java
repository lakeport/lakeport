package dev.lakeport.plugins.media;
import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.graphics.*;
import android.os.Bundle;
import android.provider.MediaStore;
import java.io.*;

/** Activity-owned permission/result routing, no global host request interception. */
@SuppressWarnings("deprecation")
public final class AttachmentPicker extends Fragment {
    interface Completion {void done(byte[] data,String mime,String name,Exception error);}
    private Completion completion;
    private boolean camera;
    static AttachmentPicker open(Activity activity,boolean camera,Completion completion){
        AttachmentPicker p=new AttachmentPicker();p.camera=camera;p.completion=completion;
        Bundle arguments=new Bundle();arguments.putBoolean("camera",camera);p.setArguments(arguments);
        activity.getFragmentManager().beginTransaction().add(p,"harbor-media-"+java.util.UUID.randomUUID()).commitNow();return p;
    }
    public void onCreate(Bundle state){super.onCreate(state);
        // FragmentManager can restore a fragment with null saved state. Its
        // callback belongs to the previous process/owner and cannot be revived.
        if(completion==null||state!=null){complete(null,null,null,new IOException("Picker interrupted by Activity recreation"));return;}
        Bundle arguments=getArguments();
        if(arguments==null||!arguments.containsKey("camera")){complete(null,null,null,new IOException("Picker source unavailable"));return;}
        camera=arguments.getBoolean("camera");
        if(camera&&getActivity().checkSelfPermission(Manifest.permission.CAMERA)!=PackageManager.PERMISSION_GRANTED)requestPermissions(new String[]{Manifest.permission.CAMERA},22);
        else launch();
    }
    private void launch(){
        if(completion==null)return;
        try{
            Intent intent=camera?new Intent(MediaStore.ACTION_IMAGE_CAPTURE):new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE);
            startActivityForResult(intent,21);
        }catch(RuntimeException e){complete(null,null,null,e);}
    }
    public void onRequestPermissionsResult(int request,String[] permissions,int[] results){
        if(request!=22||completion==null)return;if(results.length==0||results[0]!=PackageManager.PERMISSION_GRANTED)complete(null,null,null,new SecurityException("Camera permission denied"));else launch();
    }
    public void onActivityResult(int request,int result,Intent intent){
        if(request!=21||completion==null)return;
        try{
            if(result!=Activity.RESULT_OK||intent==null)throw new java.util.concurrent.CancellationException("Selection cancelled");
            if(camera){
                Object image=intent.getExtras()==null?null:intent.getExtras().get("data");if(!(image instanceof Bitmap))throw new IOException("Camera returned no thumbnail");
                Bitmap b=(Bitmap)image;float scale=Math.min(1,160f/Math.max(b.getWidth(),b.getHeight()));
                Bitmap small=Bitmap.createScaledBitmap(b,Math.max(1,Math.round(b.getWidth()*scale)),Math.max(1,Math.round(b.getHeight()*scale)),true);
                ByteArrayOutputStream out=new ByteArrayOutputStream();if(!small.compress(Bitmap.CompressFormat.JPEG,70,out)||out.size()>32768)throw new IOException("Thumbnail exceeds 32KiB");
                complete(out.toByteArray(),"image/jpeg","camera-thumbnail-160px.jpg",null);
            }else{
                if(intent.getData()==null)throw new IOException("Picker returned no content");
                String mime=getActivity().getContentResolver().getType(intent.getData());
                if(mime==null||!mime.startsWith("image/"))throw new IOException("Not an image");
                InputStream in=getActivity().getContentResolver().openInputStream(intent.getData());if(in==null)throw new IOException("Photo unavailable");
                byte[] bytes=AttachmentStore.bounded(in,32768);
                if(BitmapFactory.decodeByteArray(bytes,0,bytes.length)==null)throw new IOException("Image decode failed");
                complete(bytes,mime,"selected-photo",null);
            }
        }catch(Exception e){complete(null,null,null,e);}
    }
    void cancel(){complete(null,null,null,new java.util.concurrent.CancellationException("Media owner cancelled"));}
    public void onDestroy(){
        Completion cb=completion;completion=null;
        try{if(cb!=null)cb.done(null,null,null,new java.util.concurrent.CancellationException("Picker Activity destroyed"));}
        finally{super.onDestroy();}
    }
    private void complete(byte[] data,String mime,String name,Exception error){
        Completion cb=completion;completion=null;if(cb!=null)cb.done(data,mime,name,error);
        Activity a=getActivity();if(a!=null&&!a.isDestroyed())a.getFragmentManager().beginTransaction().remove(this).commitAllowingStateLoss();
    }
}
