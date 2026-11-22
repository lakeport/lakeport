// Resource policy: canonical effects admit 1048576 bytes; reserve 1024
// bytes for LPDT/plugin metadata. Scoped base64 reads reserve another 512
// bytes: wire permits 785280 decoded bytes; the 1MiB owner queue divided
// across four handles permits 262144, so advertised reads use their minimum.
// Owner/queue caps
// remain independent; exceeding a budget refuses the whole operation.
package dev.lakeport.plugins.transport;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.CookieHandler;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;

/** Trusted API24-compatible URLConnection glue; base64 uses bounded pure Java.
 * Never installs global cookie/trust managers or disables certificate checking. */
public final class TransportHttp {
    public interface Callback { void complete(String result, int code, String message); }
    private static final ExecutorService WORKERS = new java.util.concurrent.ThreadPoolExecutor(4, 4, 0L, TimeUnit.MILLISECONDS, new java.util.concurrent.ArrayBlockingQueue<Runnable>(4), r -> { Thread t = new Thread(r, "lakeport-http"); t.setDaemon(true); return t; });
    private static final ScheduledExecutorService TIMER = Executors.newSingleThreadScheduledExecutor(r -> { Thread t = new Thread(r, "lakeport-http-deadline"); t.setDaemon(true); return t; });
    private final Map<String, Operation> active = new HashMap<>();
    static final class Rejection extends Exception {
        private static final long serialVersionUID = 1L;
        final int code;
        Rejection(int code, String message) { super(message); this.code = code; }
    }
    static String pack(String a, String b) { return a.replace("\\", "\\\\").replace("|", "\\p") + "|" + b; }
    static String[] take(String s) throws Rejection {
        StringBuilder out = new StringBuilder();
        for (int i=0;i<s.length();i++) {
            char c=s.charAt(i);
            if(c=='|') return new String[]{out.toString(),s.substring(i+1)};
            if(c=='\\') {
                if(++i==s.length() || (s.charAt(i)!='p' && s.charAt(i)!='\\')) throw new Rejection(3,"wire escape");
                out.append(s.charAt(i)=='p'?'|':'\\');
            } else out.append(c);
        }
        throw new Rejection(3,"missing field");
    }
    // No java.util.Base64 (API26). These canonical codecs only use API1 primitives.
    private static final char[] ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".toCharArray();
    static String encode64(byte[] bytes) {
        char[] out=new char[((bytes.length+2)/3)*4]; int offset=0;
        for(int i=0;i<bytes.length;i+=3) {
            int a=bytes[i]&255, b=i+1<bytes.length?bytes[i+1]&255:0, c=i+2<bytes.length?bytes[i+2]&255:0;
            out[offset++]=ALPHABET[a>>>2]; out[offset++]=ALPHABET[((a&3)<<4)|(b>>>4)];
            out[offset++]=i+1<bytes.length?ALPHABET[((b&15)<<2)|(c>>>6)]:'=';
            out[offset++]=i+2<bytes.length?ALPHABET[c&63]:'=';
        }
        return new String(out);
    }
    private static int digit64(char c) {
        if(c>='A' && c<='Z')return c-'A';
        if(c>='a' && c<='z')return c-'a'+26;
        if(c>='0' && c<='9')return c-'0'+52;
        if(c=='+')return 62; if(c=='/')return 63; return -1;
    }
    static byte[] decode64(String text) {
        int length=text.length();
        if(length==0)return new byte[0];
        if(length>1047552 || length%4!=0)throw new IllegalArgumentException("base64 length");
        int padding=text.charAt(length-1)=='='?(text.charAt(length-2)=='='?2:1):0;
        byte[] out=new byte[length/4*3-padding]; int offset=0;
        for(int i=0;i<length;i+=4) {
            int a=digit64(text.charAt(i)),b=digit64(text.charAt(i+1));
            char rawC=text.charAt(i+2),rawD=text.charAt(i+3); boolean last=i+4==length;
            if(a<0 || b<0)throw new IllegalArgumentException("base64 digit");
            if(rawC=='=') {
                if(!last || rawD!='=' || (b&15)!=0)throw new IllegalArgumentException("base64 padding");
                out[offset++]=(byte)((a<<2)|(b>>>4));
            } else {
                int c=digit64(rawC); if(c<0)throw new IllegalArgumentException("base64 digit");
                out[offset++]=(byte)((a<<2)|(b>>>4));
                if(rawD=='=') {
                    if(!last || (c&3)!=0)throw new IllegalArgumentException("base64 padding");
                    out[offset++]=(byte)((b<<4)|(c>>>2));
                } else {
                    int d=digit64(rawD);if(d<0)throw new IllegalArgumentException("base64 digit");
                    out[offset++]=(byte)((b<<4)|(c>>>2));out[offset++]=(byte)((c<<6)|d);
                }
            }
        }
        if(offset!=out.length)throw new IllegalArgumentException("base64 size");
        return out;
    }
    static long expectedLength(HttpURLConnection c,String method,int status)throws Rejection {
        if(method.equals("HEAD")||status==204||status==304)return 0;
        String encoding=c.getHeaderField("Content-Encoding"),declared=c.getHeaderField("Content-Length");
        if(declared==null||(encoding!=null&&!encoding.equalsIgnoreCase("identity")))return -1;
        if(!declared.matches("[0-9]+"))throw new Rejection(6,"INVALID_CONTENT_LENGTH");
        try{return Long.parseLong(declared);}catch(NumberFormatException e){throw new Rejection(6,"INVALID_CONTENT_LENGTH");}
    }
    public static boolean available() { return CookieHandler.getDefault()==null; }
    public String cancel(String id) {
        Operation op; synchronized(active) { op=active.get(id); }
        if(op==null) return "0";
        op.finish(null,5,"CANCELLED_UNKNOWN_OUTCOME"); return "1";
    }
    static final class Parsed {
        final String id,method; final URL url; final Map<String,String> headers; final byte[] body;
        final int timeout,limit; final boolean follow;
        Parsed(String id,URL url,String method,Map<String,String> headers,byte[] body,int timeout,int limit,boolean follow) {
            this.id=id;this.url=url;this.method=method;this.headers=headers;this.body=body;this.timeout=timeout;this.limit=limit;this.follow=follow;
        }
    }
    static Parsed parse(String raw) throws Exception {
            if(!available()) throw new Rejection(4,"ambient CookieHandler not isolated");
            if(raw.getBytes(StandardCharsets.UTF_8).length>1047552) throw new Rejection(3,"request wire limit");
            String[] f=new String[9]; String rest=raw;
            for(int i=0;i<8;i++) { String[] p=take(rest); f[i]=p[0]; rest=p[1]; } f[8]=rest;
            if(!f[0].matches("[A-Za-z0-9_-]{1,64}") || !f[1].matches("GET|HEAD|POST|PUT|PATCH|DELETE|OPTIONS")) throw new Rejection(3,"id or method");
            URL url=new URL(f[2]);
            if(!(url.getProtocol().equals("https") || url.getProtocol().equals("http")) || url.getUserInfo()!=null || url.getHost().isEmpty()) throw new Rejection(3,"HTTP URL required");
            if(!f[5].matches("[1-9][0-9]{0,5}") || !f[6].matches("[1-9][0-9]{0,6}")) throw new Rejection(3,"bounds");
            int timeout=Integer.parseInt(f[5]),limit=Integer.parseInt(f[6]);
            if(timeout>300000 || limit>8388608) throw new Rejection(3,"bounds");
            if(!f[7].matches("follow|error") || !f[8].equals("omit")) throw new Rejection(4,"v1 supports follow/error and isolated omit cookies only");
            byte[] body=decode64(f[4]);
            if(!encode64(body).equals(f[4]) || body.length>limit || ((f[1].equals("GET")||f[1].equals("HEAD")) && body.length!=0)) throw new Rejection(3,"body limit or canonical encoding");
            if(f[3].length()>65536) throw new Rejection(3,"headers limit");
            Map<String,String> headers=new HashMap<>(); rest=f[3]; int count=0;
            while(!rest.isEmpty()) {
                String[] a=take(rest),b=take(a[1]); rest=b[1]; count++;
                if(count>128 || !a[0].matches("[!#$%&'*+.^_`|~0-9A-Za-z-]+") || b[0].indexOf('\r')>=0 || b[0].indexOf('\n')>=0 || b[0].indexOf('\0')>=0) throw new Rejection(3,"invalid header");
                String key=a[0].toLowerCase(java.util.Locale.ROOT);
                if(key.matches("cookie|cookie2|host|content-length|connection|transfer-encoding|authorization|proxy-authorization")) throw new Rejection(4,"security-sensitive header");
                headers.merge(key,b[0],(a1,b1)->a1+", "+b1);
            }
            // URLConnection PATCH is not portable; never advertise a successful substitute.
            if(f[1].equals("PATCH")) throw new Rejection(4,"PATCH unavailable in URLConnection adapter");
        return new Parsed(f[0],url,f[1],headers,body,timeout,limit,f[7].equals("follow"));
    }
    public void request(String raw, Callback callback) {
        try {
            Parsed p=parse(raw);
            Operation op=new Operation(p.id,p.url,p.method,p.headers,p.body,p.timeout,p.limit,p.follow,callback);
            synchronized(active) {
                if(active.containsKey(p.id)) throw new Rejection(3,"duplicate active request id");
                if(active.size()>=4) throw new Rejection(4,"HTTP concurrency limit");
                active.put(p.id,op);
            }
            synchronized(op) { op.deadline=TIMER.schedule(()->op.finish(null,6,"TIMEOUT_UNKNOWN_OUTCOME"),p.timeout,TimeUnit.MILLISECONDS); }
            try { WORKERS.execute(op); } catch(java.util.concurrent.RejectedExecutionException e) { op.finish(null,4,"HTTP worker limit"); }
        } catch(Rejection e) { callback.complete(null,e.code,e.getMessage()); }
        catch(Exception e) { callback.complete(null,3,"invalid transport request"); }
    }
    private final class Operation implements Runnable {
        final String id,method; final URL url; final Map<String,String> headers; final byte[] body;
        final int timeout,limit; final boolean follow; final Callback callback;
        boolean ended; HttpURLConnection connection; ScheduledFuture<?> deadline;
        Operation(String id,URL url,String method,Map<String,String> headers,byte[] body,int timeout,int limit,boolean follow,Callback callback) {
            this.id=id;this.url=url;this.method=method;this.headers=headers;this.body=body;this.timeout=timeout;this.limit=limit;this.follow=follow;this.callback=callback;
        }
        void finish(String result,int code,String message) {
            synchronized(this) { if(ended)return; ended=true; if(deadline!=null)deadline.cancel(false); }
            synchronized(active) { active.remove(id); }
            // Deliver terminal independently of disconnect potentially waiting for socket IO.
            callback.complete(result,code,message);
            // URLConnection interruption is cooperative: worker finally disconnects.
            // Keep bounded workers even if physical cancellation takes read-timeout.
        }
        @Override public void run() {
            try {
                URL target=url;
                for(int redirects=0;;redirects++) {
                    if(!available()) throw new Rejection(4,"ambient CookieHandler not isolated");
                    HttpURLConnection c=(HttpURLConnection)target.openConnection();
                    synchronized(this) { if(ended){c.disconnect();return;} connection=c; }
                    c.setInstanceFollowRedirects(false); c.setConnectTimeout(timeout); c.setReadTimeout(timeout); c.setRequestMethod(method);
                    c.setUseCaches(false); headers.forEach(c::setRequestProperty);
                    if(!method.equals("GET") && !method.equals("HEAD")) { c.setDoOutput(true); c.setFixedLengthStreamingMode(body.length); try(java.io.OutputStream out=c.getOutputStream()){out.write(body);} }
                    int status=c.getResponseCode();
                    if(status>=300 && status<=399 && c.getHeaderField("Location")!=null) {
                        if(!follow) throw new Rejection(6,"REDIRECT_DISALLOWED_UNKNOWN_OUTCOME");
                        // v1 only follows safe GET/HEAD; mutation redirects require explicit semantics.
                        if(!method.equals("GET") && !method.equals("HEAD")) throw new Rejection(4,"mutation redirect unavailable");
                        if(redirects>=10) throw new Rejection(6,"REDIRECT_LIMIT");
                        URL next=new URL(target,c.getHeaderField("Location"));
                        if(!next.getProtocol().matches("https|http") || next.getUserInfo()!=null || (target.getProtocol().equals("https") && !next.getProtocol().equals("https"))) throw new Rejection(4,"unsafe redirect");
                        c.disconnect(); target=next; continue;
                    }
                    StringBuilder hs=new StringBuilder();
                    for(Map.Entry<String,List<String>> h:c.getHeaderFields().entrySet()) {
                        if(h.getKey()==null || h.getKey().equalsIgnoreCase("set-cookie"))continue;
                        for(String v:h.getValue())hs.append(pack(h.getKey(),pack(v,"")));
                        if(hs.length()>65536)throw new Rejection(6,"RESPONSE_HEADERS_LIMIT");
                    }
                    long expected=expectedLength(c,method,status);
                    ByteArrayOutputStream out=new ByteArrayOutputStream();
                    InputStream stream=status>=400?c.getErrorStream():c.getInputStream();
                    if(stream!=null)try(InputStream in=stream){
                        byte[] chunk=new byte[16384]; int n;
                        while((n=in.read(chunk))!=-1) {
                            synchronized(this){if(ended)return;}
                            if(n>limit-out.size())throw new Rejection(6,"RESPONSE_LIMIT"); out.write(chunk,0,n);
                        }
                    }
                    if(expected>=0&&out.size()!=expected)throw new Rejection(6,"TRUNCATED_HTTP_BODY");
                    String wire=pack(String.valueOf(status),pack(target.toString(),pack(hs.toString(),encode64(out.toByteArray()))));
                    if(wire.getBytes(StandardCharsets.UTF_8).length>1047552)throw new Rejection(6,"RESPONSE_WIRE_LIMIT");
                    finish(wire,0,""); return;
                }
            } catch(Rejection e){finish(null,e.code,e.getMessage());}
            catch(java.net.SocketTimeoutException e){finish(null,6,"TIMEOUT_UNKNOWN_OUTCOME");}
            catch(Exception e){finish(null,6,"NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME");}
            finally { HttpURLConnection c; synchronized(this){c=connection;connection=null;} if(c!=null)c.disconnect(); }
        }
    }
}
