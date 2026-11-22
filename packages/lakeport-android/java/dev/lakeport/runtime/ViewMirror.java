package dev.lakeport.runtime;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Pure (widget-free) mirror of the mounted view tree, driven only by decoded Reply2 ops. A line-by-line
 * port of experiments/taskboard-demo-v1/web/lib/view-mirror.mjs. Node ids are the Lean node serials
 * carried by the ops; {@code remove} removes the whole subtree; nodes never placed are roots, ordered by id.
 */
public final class ViewMirror implements AutoCloseable {
    public static final class MirrorInvariant extends RuntimeException {
        private static final long serialVersionUID = 1L;

        MirrorInvariant(String m) { super(m); }
    }

    public static final class Node {
        public final long id;
        public final String type; // element | text
        public Long parent;
        public final List<Long> children = new ArrayList<Long>();
        public boolean enabled;
        public String label, value, error;
        public Object[] element;

        Node(long id, String type) {
            this.id = id;
            this.type = type;
        }

        private int contentKind() { return element==null?-1:((Number)((Object[])element[0])[0]).intValue(); }
        public boolean isGroup() { return type.equals("element") && !isText() && !isButton() && !isInput(); }
        public boolean isText() { return type.equals("text") || contentKind()==6; }
        public boolean isButton() { return contentKind()==1; }
        public boolean isInput() { return contentKind()==2; }
    }

    private final Map<Long, Node> nodes = new HashMap<Long, Node>();

    public void reset() { close(); }
    public Node get(long id) { return nodes.get(id); }
    public int size() { return nodes.size(); }
    public long maxId() {
        long m = -1;
        for (Long k : nodes.keySet()) if (k > m) m = k;
        return m;
    }

    public void observeInput(long id,long generation,String text) {
        NativeWire.mirrorObserve(handle,id,generation,text);
        Node n=nodes.get(id);if(n==null)throw new MirrorInvariant("missing observed node");n.value=text;
    }
    /** Canonical native capability; never a pointer. Borrow only on the owning thread. */
    public long nativeHandle() { if (handle == 0) throw new IllegalStateException("mirror not installed"); return handle; }
    private long handle;
    private final List<Node> orderedRoots=new ArrayList<Node>();
    public List<Node> install(byte[] reply,boolean remount) {
        if(handle==0) { if(!Lp2Native.ensureLoaded()) throw new IllegalStateException(Lp2Native.loadError());handle=NativeWire.mirrorOpen(); }
        Node[] next=NativeWire.mirrorInstall(handle,reply,remount);
        return project(next);
    }
    private List<Node> project(Node[] next) {
        orderedRoots.clear();
        Map<Long,Node> projected=new HashMap<Long,Node>();for(Node n:next){projected.put(n.id,n);if(n.parent==null)orderedRoots.add(n);}
        List<Node> removed=new ArrayList<Node>();for(Node n:nodes.values())if(!projected.containsKey(n.id))removed.add(n);
        nodes.clear();nodes.putAll(projected);return removed;
    }
    @Override public void close() { if(handle!=0){NativeWire.mirrorClose(handle);handle=0;}nodes.clear();orderedRoots.clear(); }
    public List<Node> preorder(long id) {
        List<Node> out = new ArrayList<Node>();
        walk(id, out);
        return out;
    }

    private void walk(long id, List<Node> out) {
        Node n = nodes.get(id);
        out.add(n);
        for (Long c : n.children) walk(c, out);
    }

    public List<Node> roots() {
        return new ArrayList<Node>(orderedRoots);
    }

    public Node child(Node n, int i) {
        return n != null && i >= 0 && i < n.children.size() ? nodes.get(n.children.get(i)) : null;
    }

    public Node findButton(String label) {
        for (Node r : roots()) for (Node n : preorder(r.id)) if (n.isButton() && label.equals(n.label)) return n;
        return null;
    }
}
