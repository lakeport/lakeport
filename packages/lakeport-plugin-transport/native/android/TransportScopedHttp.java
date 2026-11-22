// Resource policy: canonical effects admit 1048576 bytes; reserve 1024
// bytes for LPDT/plugin metadata. Scoped base64 reads reserve another 512
// bytes: wire permits 785280 decoded bytes; the 1MiB owner queue divided
// across four handles permits 262144, so advertised reads use their minimum.
// Owner/queue caps
// remain independent; exceeding a budget refuses the whole operation.
package dev.lakeport.plugins.transport;

import dev.lakeport.runtime.plugin.LakeportOwnerScope;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.json.JSONArray;
import org.json.JSONObject;
import org.json.JSONTokener;

/** Actual subscription owns each native scope. Descriptors never expose the
 * underlying unscoped handle; owner selection alone cannot authorize a resource. */
final class TransportScopedHttp {
    interface Events { void emit(String payload); void error(int code,String message); }
    private static final class Resource {String handle;long offset;boolean pending;}
    private static final class Owner {
        final LakeportOwnerScope scope=new LakeportOwnerScope();
        final Map<String,Resource> resources=new HashMap<>();
    }
    private final Map<String,Owner> owners=new HashMap<>();
    private final TransportPullHttp core;
    TransportScopedHttp(TransportPullHttp core){this.core=core;}
    private static TransportHttp.Rejection invalid(String message){return new TransportHttp.Rejection(3,message);}
    private static JSONObject json(String raw,String schema,String...keys)throws Exception {
        if(raw.getBytes(StandardCharsets.UTF_8).length>1047552)throw invalid("SCOPED_WIRE_LIMIT");
        JSONTokener parser=new JSONTokener(raw);Object parsed=parser.nextValue();
        if(!(parsed instanceof JSONObject) || parser.nextClean()!=0)throw invalid("INVALID_SCOPED_JSON");
        JSONObject value=(JSONObject)parsed;Set<String> expected=new HashSet<>();expected.add("schema");
        java.util.Collections.addAll(expected,keys);
        if(value.length()!=expected.size() || !schema.equals(value.opt("schema")))throw invalid("INVALID_SCOPED_SHAPE");
        Iterator<String> names=value.keys();while(names.hasNext())if(!expected.contains(names.next()))throw invalid("INVALID_SCOPED_SHAPE");
        return value;
    }
    private static String string(JSONObject object,String key)throws Exception {
        Object value=object.get(key);if(!(value instanceof String))throw invalid("INVALID_SCOPED_STRING");return (String)value;
    }
    private static long integer(JSONObject object,String key)throws Exception {
        Object value=object.get(key);
        if(!(value instanceof Number))throw invalid("INVALID_SCOPED_INTEGER");
        double number=((Number)value).doubleValue();
        if(!Double.isFinite(number)||number<0||number>9007199254740991d||number!=Math.floor(number))throw invalid("INVALID_SCOPED_INTEGER");
        return ((Number)value).longValue();
    }
    private synchronized Owner live(String epoch)throws TransportHttp.Rejection {
        Owner owner=owners.get(epoch);
        if(owner==null || owner.scope.isClosed())throw new TransportHttp.Rejection(5,"UNKNOWN_OR_REVOKED_OWNER");return owner;
    }
    private void closeHandle(String handle){if(handle!=null)core.invoke("close.stream.v1",handle,(r,c,m)->{});}
    private boolean retire(Owner owner,String id,Resource resource){
        String handle;
        synchronized(this){if(owner.resources.get(id)!=resource)return false;owner.resources.remove(id);handle=resource.handle;}
        closeHandle(handle);return true;
    }
    Runnable subscribe(String payload,Events events){
        if(!payload.isEmpty()){events.error(3,"OWNER_SESSION_EXPECTS_EMPTY_CONFIG");return ()->{};}
        if(!TransportHttp.available()){events.error(4,"SCOPED_STREAM_UNAVAILABLE");return ()->{};}
        Owner owner=new Owner();String epoch=owner.scope.epoch.toString();
        synchronized(this){if(owners.size()>=4){events.error(4,"OWNER_SESSION_LIMIT");return ()->{};}owners.put(epoch,owner);}
        try{events.emit(new JSONObject().put("schema","lakeport.http.owner/2").put("ownerEpoch",epoch).put("maxHandles",4).put("maxReadBytes",262144).put("maxBufferedBytes",1048576).toString());}
        catch(Exception e){synchronized(this){owners.remove(epoch);}owner.scope.close();events.error(6,"OWNER_ENCODING_FAILED");}
        return ()->{synchronized(this){owners.remove(epoch);owner.resources.clear();}owner.scope.close();};
    }
    boolean invoke(String method,String payload,TransportHttp.Callback complete){
        try{
            switch(method){
            case "capabilities.scoped.stream.v2":complete.complete(TransportHttp.available()?"http-pull-owned-get-head-post-put-delete-options.v2":"",0,"");break;
            case "open.scoped.stream.v2":{
                JSONObject input=json(payload,"lakeport.http.open/2","ownerEpoch","request");
                Owner owner=live(string(input,"ownerEpoch"));String request=string(input,"request"),id=UUID.randomUUID().toString();Resource resource=new Resource();
                synchronized(this){
                    if(owner.scope.isClosed())throw new TransportHttp.Rejection(5,"OWNER_REVOKED");
                    if(owner.resources.size()>=4)throw new TransportHttp.Rejection(4,"OWNER_RESOURCE_LIMIT");
                    owner.resources.put(id,resource);
                }
                LakeportOwnerScope.Registration terminal=owner.scope.register(()->complete.complete(null,5,"OWNER_REVOKED_UNKNOWN_OUTCOME"));
                core.openOwned(request,owner.scope,(result,code,message)->{
                    String output=result;int error=code;String detail=message;
                    try{
                        if(code==0){
                            String[] a=TransportHttp.take(result),b=TransportHttp.take(a[1]),c=TransportHttp.take(b[1]);
                            synchronized(this){resource.handle=a[0];if(owner.resources.get(id)!=resource||owner.scope.isClosed())throw new TransportHttp.Rejection(5,"OWNER_REVOKED");}
                            JSONArray headers=new JSONArray();String rest=c[1],mime="application/octet-stream";
                            while(!rest.isEmpty()){
                                String[] key=TransportHttp.take(rest),value=TransportHttp.take(key[1]);rest=value[1];headers.put(new JSONArray().put(key[0]).put(value[0]));
                                if(key[0].equalsIgnoreCase("content-type")&&!value[0].isEmpty()&&value[0].getBytes(StandardCharsets.UTF_8).length<=255&&!value[0].matches("(?s).*[\\r\\n\\x00].*"))mime=value[0];
                            }
                            JSONObject descriptor=new JSONObject().put("schema","lakeport.resource/1").put("ownerEpoch",owner.scope.epoch.toString()).put("id",id).put("kind","stream").put("mime",mime).put("byteLength",JSONObject.NULL);
                            output=new JSONObject().put("schema","lakeport.http.opened/2").put("resource",descriptor).put("status",Integer.parseInt(b[0])).put("url",c[0]).put("headers",headers).toString();
                            if(output.getBytes(StandardCharsets.UTF_8).length>1047552)throw new TransportHttp.Rejection(6,"RESPONSE_HEADERS_LIMIT");
                        }else retire(owner,id,resource);
                    }catch(TransportHttp.Rejection e){error=e.code;detail=e.getMessage();retire(owner,id,resource);}
                    catch(Exception e){error=6;detail="INVALID_CORE_RESPONSE";retire(owner,id,resource);}
                    if(terminal.finish())complete.complete(output,error,detail);else retire(owner,id,resource);
                });break;
            }
            case "read.scoped.stream.v2":{
                JSONObject input=json(payload,"lakeport.resource.read/1","ownerEpoch","id","offset","maxBytes");
                Owner owner=live(string(input,"ownerEpoch"));String id=string(input,"id");long offset=integer(input,"offset"),count=integer(input,"maxBytes");
                if(count<1||count>262144)throw invalid("INVALID_RESOURCE_READ");
                Resource resource;String handle;
                synchronized(this){
                    resource=owner.resources.get(id);if(resource==null||resource.handle==null)throw new TransportHttp.Rejection(4,"UNKNOWN_OR_RELEASED_RESOURCE");
                    if(resource.pending||offset!=resource.offset)throw invalid("INVALID_OFFSET_OR_PENDING_READ");resource.pending=true;handle=resource.handle;
                }
                LakeportOwnerScope.Registration terminal=owner.scope.register(()->complete.complete(null,5,"OWNER_REVOKED_UNKNOWN_OUTCOME"));
                core.invoke("read.stream.v1",TransportHttp.pack(handle,String.valueOf(count)),(result,code,message)->{
                    String output=result,detail=message;int error=code;boolean eof=false;
                    try{
                        if(code==0){
                            String[] a=TransportHttp.take(result),b=TransportHttp.take(a[1]);byte[] bytes=TransportHttp.decode64(b[1]);
                            if(Long.parseLong(a[0])!=offset||bytes.length>count)throw new TransportHttp.Rejection(6,"INVALID_CORE_CHUNK");
                            synchronized(this){if(owner.resources.get(id)!=resource||owner.scope.isClosed())throw new TransportHttp.Rejection(5,"OWNER_REVOKED_OR_RESOURCE_RELEASED");resource.offset+=bytes.length;}
                            eof=b[0].equals("1");output=new JSONObject().put("schema","lakeport.resource.chunk/1").put("ownerEpoch",owner.scope.epoch.toString()).put("id",id).put("offset",offset).put("dataBase64",b[1]).put("eof",eof).toString();
                        }
                    }catch(TransportHttp.Rejection e){error=e.code;detail=e.getMessage();}
                    catch(Exception e){error=6;detail="INVALID_CORE_CHUNK";}
                    boolean admitted;
                    synchronized(this){resource.pending=false;if(error==0&&owner.resources.get(id)!=resource){error=5;detail="RESOURCE_RELEASED";}admitted=terminal.finish();}
                    if(eof||error!=0)retire(owner,id,resource);
                    if(admitted)complete.complete(output,error,detail);
                });break;
            }
            case "release.scoped.stream.v2":{
                JSONObject input=json(payload,"lakeport.resource.release/1","ownerEpoch","id");Owner owner=live(string(input,"ownerEpoch"));String id=string(input,"id");Resource resource;
                synchronized(this){resource=owner.resources.get(id);}complete.complete(resource!=null&&retire(owner,id,resource)?"1":"0",0,"");break;
            }
            default:return false;
            }
        }catch(TransportHttp.Rejection e){complete.complete(null,e.code,e.getMessage());}
        catch(Exception e){complete.complete(null,3,"INVALID_SCOPED_JSON");}
        return true;
    }
}
