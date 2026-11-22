package dev.lakeport.plugins.media;
import android.content.Context;
import android.util.AtomicFile;
import org.json.*;
import java.io.*;
import java.util.*;
import android.util.Base64;

/** App-private opaque files; no app/remote path is used. All entry points synchronized. */
final class AttachmentStore {
    static final int QUOTA=16*1024*1024;
    private final File root;
    private final Map<String,Map<String,Entry>> owners=new HashMap<>();
    static final class Entry {
        File file;String mime,name;int size;
        Entry(File f,String m,String n,int s){file=f;mime=m;name=n;size=s;}
    }
    AttachmentStore(Context c)throws IOException{
        root=new File(c.getFilesDir().getCanonicalFile(),"attachments-v1");
        if(!root.isDirectory()&&!root.mkdirs())throw new IOException("Private attachment root unavailable");
        if(!root.getCanonicalPath().equals(root.getAbsolutePath()))throw new IOException("Symlink attachment root");
    }
    synchronized String owner(){String id=UUID.randomUUID().toString();owners.put(id,new HashMap<>());return id;}
    synchronized void revoke(String owner){Map<String,Entry> entries=owners.remove(owner);if(entries!=null)for(Entry e:entries.values())e.file.delete();}
    synchronized Map<String,Entry> owned(String owner)throws IOException{Map<String,Entry> o=owners.get(owner);if(o==null)throw new IOException("Owner revoked");return o;}
    private File saved(String prefix,String id)throws IOException{
        try{if(!UUID.fromString(id).toString().equalsIgnoreCase(id))throw new IllegalArgumentException();}
        catch(IllegalArgumentException e){throw new IOException("Invalid opaque ID");}
        File f=new File(root,prefix+id);
        if(!f.getCanonicalPath().equals(f.getAbsolutePath()))throw new IOException("Symlink attachment rejected");return f;
    }
    static byte[] bounded(InputStream stream,int max)throws IOException{
        try(InputStream in=stream;ByteArrayOutputStream out=new ByteArrayOutputStream()){
            byte[] block=new byte[4096];int n;
            while((n=in.read(block))!=-1){if(out.size()+n>max)throw new IOException("Harbor Chat photo exceeds 32KiB limit");out.write(block,0,n);}return out.toByteArray();
        }
    }
    private void atomic(File f,byte[] data)throws IOException{
        AtomicFile a=new AtomicFile(f);FileOutputStream out=null;
        try{out=a.startWrite();out.write(data);a.finishWrite(out);}
        catch(IOException e){if(out!=null)a.failWrite(out);throw e;}
    }
    synchronized JSONObject add(String owner,byte[] bytes,String mime,String name)throws IOException,JSONException{
        Map<String,Entry> o=owned(owner);int sum=0;for(Entry e:o.values())sum+=e.size;
        if(bytes.length==0||bytes.length>QUOTA-sum||mime.length()>128||name.length()>255)throw new IOException("Attachment quota exceeded");
        String id=UUID.randomUUID().toString();File f=saved("live-",id);atomic(f,bytes);Entry e=new Entry(f,mime,name,bytes.length);o.put(id,e);
        return new JSONObject().put("handle",id).put("mime",mime).put("name",name).put("byteLength",bytes.length);
    }
    synchronized Entry entry(String owner,String handle)throws IOException{Entry e=owned(owner).get(handle);if(e==null)throw new IOException("Attachment handle unavailable");return e;}
    synchronized JSONObject read(String owner,String handle,int offset,int max)throws IOException,JSONException{
        Entry e=entry(owner,handle);
        if(offset<0||offset>e.size||max<1||max>24576)throw new IllegalArgumentException("Read bound is 1..24576");
        byte[] data=new byte[Math.min(max,e.size-offset)];
        try(RandomAccessFile in=new RandomAccessFile(e.file,"r")){in.seek(offset);in.readFully(data);}
        return new JSONObject().put("offset",offset).put("byteLength",data.length).put("eof",offset+data.length==e.size).put("base64",Base64.encodeToString(data,Base64.NO_WRAP));
    }
    synchronized void release(String owner,String handle)throws IOException{Entry e=owned(owner).remove(handle);if(e!=null&&!e.file.delete())throw new IOException("Attachment cleanup failed");}
    synchronized String persist(String owner,String handle)throws IOException,JSONException{
        Entry e=entry(owner,handle);String id=UUID.randomUUID().toString();
        atomic(saved("saved-",id),bounded(new FileInputStream(e.file),QUOTA));
        atomic(saved("meta-",id),new JSONObject().put("mime",e.mime).put("name",e.name).put("byteLength",e.size).toString().getBytes(java.nio.charset.StandardCharsets.UTF_8));return id;
    }
    synchronized JSONObject restore(String owner,String id)throws IOException,JSONException{
        owned(owner);File file=saved("saved-",id);
        JSONObject meta=new JSONObject(new String(bounded(new FileInputStream(saved("meta-",id)),4096),java.nio.charset.StandardCharsets.UTF_8));
        byte[] data=bounded(new FileInputStream(file),32768);
        if(data.length!=meta.getInt("byteLength"))throw new IOException("Corrupt attachment");return add(owner,data,meta.getString("mime"),meta.getString("name"));
    }
    synchronized void saveDraft(String owner,String text,String id)throws IOException,JSONException{
        owned(owner);if(text.getBytes(java.nio.charset.StandardCharsets.UTF_8).length>32768)throw new IllegalArgumentException("Draft too large");
        if(id!=null)saved("saved-",id);
        atomic(new File(root,"draft-v1.json"),new JSONObject().put("text",text).put("attachment",id==null?JSONObject.NULL:id).toString().getBytes(java.nio.charset.StandardCharsets.UTF_8));
    }
    synchronized JSONObject loadDraft(String owner)throws IOException,JSONException{
        owned(owner);File f=new File(root,"draft-v1.json");if(!f.exists())return new JSONObject().put("text","").put("attachment",JSONObject.NULL);
        if(!f.getCanonicalPath().equals(f.getAbsolutePath()))throw new IOException("Symlink draft");
        JSONObject result=new JSONObject(new String(bounded(new FileInputStream(f),131072),java.nio.charset.StandardCharsets.UTF_8));result.getString("text");return result;
    }
}
