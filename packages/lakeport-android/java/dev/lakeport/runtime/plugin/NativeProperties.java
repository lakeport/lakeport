package dev.lakeport.runtime.plugin;

import java.util.*;

/** Ordered typed source delivered to plugins. Dictionary access is an explicit last-assignment projection. */
public final class NativeProperties {
    public static final class Entry {
        public final String key;
        public final NativeValue value;
        Entry(String key, NativeValue value) { this.key=key; this.value=value; }
        @Override public boolean equals(Object o) { return o instanceof Entry && key.equals(((Entry)o).key) && value.equals(((Entry)o).value); }
        @Override public int hashCode() { return Objects.hash(key,value); }
    }
    public static final class NativeObject {
        public final List<Entry> entries;
        NativeObject(List<Entry> entries) { this.entries=Collections.unmodifiableList(entries); }
        @Override public boolean equals(Object o) { return o instanceof NativeObject && entries.equals(((NativeObject)o).entries); }
        @Override public int hashCode() { return entries.hashCode(); }
    }
    public static final class NativeValue {
        public final int tag;
        /** null, Boolean, BigInteger, String, List<NativeValue>, or NativeObject, according to tag. */
        public final Object value;
        NativeValue(int tag,Object value) { this.tag=tag;this.value=value; }
        @Override public boolean equals(Object o) { return o instanceof NativeValue && tag==((NativeValue)o).tag && Objects.equals(value,((NativeValue)o).value); }
        @Override public int hashCode() { return Objects.hash(tag,value); }
    }
    private static final class Work {
        final Object[] source; final boolean object; final boolean finish;
        Work(Object[] source,boolean object,boolean finish) {this.source=source;this.object=object;this.finish=finish;}
    }
    public final NativeObject source;
    public NativeProperties(Object[] pairs) {
        // Iterative postorder: the platform projection must not add a Java stack depth limit.
        IdentityHashMap<Object[],Object> done=new IdentityHashMap<>();
        ArrayDeque<Work> pending=new ArrayDeque<>();pending.push(new Work(pairs,true,false));
        while(!pending.isEmpty()) {
            Work w=pending.pop();
            if(w.object) {
                if(!w.finish) {
                    pending.push(new Work(w.source,true,true));
                    for(int i=w.source.length-1;i>=0;i--)pending.push(new Work((Object[])((Object[])w.source[i])[1],false,false));
                } else {
                    List<Entry> entries=new ArrayList<>();
                    for(Object p:w.source) {Object[] e=(Object[])p;entries.add(new Entry((String)e[0],(NativeValue)done.get((Object[])e[1])));}
                    done.put(w.source,new NativeObject(entries));
                }
            } else {
                int tag=((Number)w.source[0]).intValue();
                if((tag==4||tag==5)&&!w.finish) {
                    Object[] children=(Object[])w.source[1];pending.push(new Work(w.source,false,true));
                    if(tag==5)pending.push(new Work(children,true,false));
                    else for(int i=children.length-1;i>=0;i--)pending.push(new Work((Object[])children[i],false,false));
                } else {
                    Object v=tag==0?null:w.source[1];
                    if(tag==5)v=done.get((Object[])v);
                    if(tag==4) {List<NativeValue> list=new ArrayList<>();for(Object x:(Object[])v)list.add((NativeValue)done.get((Object[])x));v=Collections.unmodifiableList(list);}
                    done.put(w.source,new NativeValue(tag,v));
                }
            }
        }
        source=(NativeObject)done.get(pairs);
    }
    public NativeValue typed(String key) { NativeValue out=null;for(Entry e:source.entries)if(e.key.equals(key))out=e.value;return out; }
    public Object opt(String key) { NativeValue v=typed(key);return v==null?null:v.value; }
    public boolean has(String key) { return typed(key)!=null; }
    public String getString(String key) { Object v=opt(key); if(!(v instanceof String))throw new IllegalArgumentException("String "+key+" required");return (String)v; }
    public String optString(String key,String fallback) { Object v=opt(key);return v instanceof String?(String)v:fallback; }
    /** Top-level dictionary projection only; ordered nested objects remain typed. */
    public Map<String,Object> values() { Map<String,Object> out=new LinkedHashMap<>();for(Entry e:source.entries)out.put(e.key,e.value.value);return Collections.unmodifiableMap(out); }
    @Override public boolean equals(Object other) { return other instanceof NativeProperties && source.equals(((NativeProperties)other).source); }
    @Override public int hashCode() { return source.hashCode(); }
}
