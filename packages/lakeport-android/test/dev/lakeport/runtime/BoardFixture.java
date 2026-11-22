package dev.lakeport.runtime;

import dev.lakeport.runtime.css.TagKind;


import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * A Workspace-Board-shaped Reply2 op stream + complete props records, built through the same Wire2.Op / NodeStyle types the
 * session decodes (the layout suite applies them to a real ViewMirror). The JNI stub producer emits the same
 * structure from C.
 */
final class BoardFixture {
    final List<Wire2.Op> ops = new ArrayList<Wire2.Op>();
    final Map<Long, Object[]> props = new HashMap<Long, Object[]>();
    final Map<String, Long> ids = new HashMap<String, Long>();
    private final Map<Long, Integer> childCount = new HashMap<Long, Integer>();
    long next = 1;

    static Wire2.Op op(String type, long id) {
        Wire2.Op o = new Wire2.Op();
        o.type = type;
        o.id = id;
        return o;
    }

    private long place(long id, Long parent) {
        Wire2.Op p = op("place", id);
        p.parent = parent;
        if (parent != null) {
            int idx = childCount.getOrDefault(parent, 0);
            p.index = idx;
            childCount.put(parent, idx + 1);
        }
        ops.add(p);
        return id;
    }

    private void style(long id, int tag, String cls, int flags, long drag, long drop, String placeholder, String[][] vars, String[][] attrs) {
        List<String[]> v = new ArrayList<String[]>(), a = new ArrayList<String[]>();
        if (vars != null) for (String[] x : vars) v.add(x);
        if (attrs != null) for (String[] x : attrs) a.add(x);
        Object[] full=PresentationFixture.props(tag,cls,placeholder,v,a); full[7]=(flags&1)!=0?drag:null; full[8]=(flags&2)!=0?drop:null; props.put(id,full);
    }

    long group(String name, Long parent, int tag, String cls) {
        long id = next++;
        ops.add(op("createElement", id));
        place(id, parent);
        style(id, tag, cls, 0, 0, 0, "", null, null);
        if (name != null) ids.put(name, id);
        return id;
    }

    long text(String name, long parent, int tag, String cls, String value) {
        long id = next++;
        Wire2.Op o = op("createText", id);
        o.value = value;
        ops.add(o);
        place(id, parent);
        style(id, tag, cls, 0, 0, 0, "", null, null);
        if (name != null) ids.put(name, id);
        return id;
    }

    long button(String name, long parent, String cls, String label, boolean enabled) {
        long id = next++;
        Wire2.Op o = op("createElement", id);
        o.label = label;
        o.enabled = enabled;
        ops.add(o);
        place(id, parent);
        style(id, TagKind.BUTTON, cls, 0, 0, 0, "", null, null);
        long labelId=next++;Wire2.Op labelOp=op("createText",labelId);labelOp.value=label;ops.add(labelOp);place(labelId,id);
        if (name != null) ids.put(name, id);
        return id;
    }

    long input(String name, long parent, String cls, String label, String value, String error, String placeholder) {
        long id = next++;
        Wire2.Op o = op("createElement", id);
        o.label = label;
        o.value = value;
        o.error = error;
        o.enabled = true;
        ops.add(o);
        place(id, parent);
        style(id, TagKind.INPUT, cls, 0, 0, 0, placeholder, null, null);
        if (name != null) ids.put(name, id);
        return id;
    }

    long card(long column, long payload, String title, String meta, String priority) {
        long id = next++;
        ops.add(op("createElement", id));
        place(id, column);
        style(id, TagKind.DIV, "card", 1, payload, 0, "",
                "high".equals(priority) ? new String[][] {{"--badge", "#dc2626"}} : null, new String[][] {{"priority", priority}});
        ids.put("card" + payload, id);
        text(null, id, TagKind.P, "card-title", title);
        text(null, id, TagKind.SPAN, "card-meta", meta);
        return id;
    }

    long column(int zone, long board, String title) {
        long id = next++;
        ops.add(op("createElement", id));
        place(id, board);
        style(id, TagKind.SECTION, "column", 2, 0, zone, "", null, null);
        ids.put("column" + zone, id);
        text("columnTitle" + zone, id, TagKind.H2, "column-title", title);
        return id;
    }

    /** The board with 3/2/2 cards and (optionally) the details drawer + backdrop open. */
    static BoardFixture standard(boolean drawer) {
        BoardFixture f = new BoardFixture();
        long app = f.group("app", null, TagKind.DIV, "app");
        long top = f.group("topbar", app, TagKind.HEADER, "topbar");
        f.text("brand", top, TagKind.H1, "brand", "Workspace Board");
        f.text("summary", top, TagKind.SPAN, "summary", "3 To Do · 2 In Progress · 2 Done");
        long comp = f.group("composer", app, TagKind.SECTION, "composer");
        f.input("field", comp, "field", "New task title", "", null, "Add a new task…");
        f.button("add", comp, "btn", "Add Task", true);
        long board = f.group("board", app, TagKind.MAIN, "board");
        long c1 = f.column(1, board, "To Do"), c2 = f.column(2, board, "In Progress"), c3 = f.column(3, board, "Done");
        f.card(c1, 101, "Prepare customer demo", "High · due Friday", "high");
        f.card(c1, 102, "Book dentist", "Low", "low");
        f.card(c1, 103, "Water plants", "Medium", "medium");
        f.card(c2, 104, "Write release notes", "Medium", "medium");
        f.card(c2, 105, "Fix login bug", "High", "high");
        f.card(c3, 106, "Plan sprint", "Low", "low");
        f.card(c3, 107, "Update docs", "Low", "low");
        if (drawer) {
            f.group("backdrop", app, TagKind.DIV, "backdrop");
            long d = f.group("drawer", app, TagKind.ASIDE, "drawer");
            f.text("drawerTitle", d, TagKind.H2, "drawer-title", "Task details");
            f.input("drawerField", d, "field", "Task title", "Prepare customer demo", null, "Task title");
            f.button("close", d, "btn", "Close", true);
        }
        return f;
    }

    ViewMirror mirror() {
        List<Wire2.RawRecord> records=new ArrayList<>();
        records.add(new Wire2.RawRecord(Wire2.TAG_HEADER,new long[]{1,0,42,1,1,1,1,1,1,0,1,1,0,0,0,0,1,0},new String[0]));
        for(Wire2.Op op:ops){
            Wire2.RawRecord raw;
            if(op.type.equals("place"))raw=new Wire2.RawRecord(Wire2.TAG_PLACE,new long[]{op.id,op.parent==null?0:1,op.parent==null?0:op.parent,op.index},new String[0]);
            else if(op.type.equals("createText")&&!props.containsKey(op.id))raw=new Wire2.RawRecord(0x2610,new long[]{op.id},new String[]{op.value});
            else {Object[] full=props.get(op.id);if(full==null)full=PresentationFixture.props(TagKind.SPAN,"","",java.util.Collections.emptyList(),java.util.Collections.emptyList());raw=new Wire2.RawRecord(0x261a,new long[]{op.id},new String[0]);raw.payload=PresentationFixture.wire(op,full);}
            records.add(raw);
        }
        ViewMirror m=new ViewMirror();m.install(Wire2.encodeRawFrame(3,records),false);return m;
    }
}
