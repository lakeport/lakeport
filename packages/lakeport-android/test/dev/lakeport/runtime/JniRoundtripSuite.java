package dev.lakeport.runtime;

import dev.lakeport.runtime.css.ComputedStyle;
import dev.lakeport.runtime.css.CssCascadeResolver;
import dev.lakeport.runtime.css.LpCssStylesheet;
import dev.lakeport.runtime.css.StyledNode;
import dev.lakeport.runtime.css.ViewportContext;
import dev.lakeport.runtime.layout.FlexGridLayoutEngine;
import dev.lakeport.runtime.layout.LayoutNode;
import dev.lakeport.runtime.layout.MonospaceTextMeasurer;
import dev.lakeport.runtime.ui.DragDropController;
import dev.lakeport.runtime.ui.ElementPresentation;
import dev.lakeport.runtime.ui.StyledDocument;

import java.util.ArrayList;
import java.util.List;

/**
 * End-to-end over the real JNI bridge + per-instance runtime: LakeportSession (Wire2 Request2 encode, ABI v5 copy
 * discipline, Reply2 + complete props split/decode, atomic commit, Ack plumbing, capacity grow-and-retry, held save
 * commands -> storage -> named 1 ack) against the SYNTHETIC C-stubbed complete props producer (c/test/lpst_demo_root.c),
 * then StyledDocument + CssCascadeResolver + FlexGridLayoutEngine on the produced tree and native
 * drag-and-drop (named 2). The producer is a C stub, not compiled Lean.
 */
final class JniRoundtripSuite {
    private JniRoundtripSuite() {}

    static ElementPresentation presentation(LakeportSession s,long id) {StyledDocument d=new StyledDocument(s.mirror,new CssCascadeResolver(LpCssStylesheet.empty()));d.rebuild();return d.element(id)==null?null:d.element(id).record();}
    static long text(ViewMirror m, String value) {
        for (ViewMirror.Node r : m.roots()) for (ViewMirror.Node n : m.preorder(r.id)) if (n.isText() && value.equals(n.value)) return n.id;
        return -1;
    }

    static long byClass(LakeportSession s, String cls, int nth) {
        int k = 0;
        for (ViewMirror.Node r : s.mirror.roots())
            for (ViewMirror.Node n : s.mirror.preorder(r.id)) {
                ElementPresentation st = presentation(s,n.id);
                if (st != null && st.classes.contains(cls) && k++ == nth) return n.id;
            }
        return -1;
    }

    static long cardOf(LakeportSession s, long payload) {
        for (ViewMirror.Node r:s.mirror.roots()) for(ViewMirror.Node n:s.mirror.preorder(r.id)) { ElementPresentation st=presentation(s,n.id); if(st!=null && st.draggable() && st.dragPayloadId==payload)return n.id; }
        return -1;
    }

    static TestSupport run(String boardLpcss) throws Exception {
        TestSupport t = new TestSupport("jni-complete-session-roundtrip");
        if (System.getProperty("lp2.lib") == null) {
            t.check("-Dlp2.lib=<host JNI library> is set", false);
            return t;
        }
        Lp2Client client = new Lp2Client();
        t.facts.put("glue_abi", client.glueAbi);
        t.facts.put("wire_schema", client.wireSchema);
        t.facts.put("ptr_bytes", client.ptrBytes);
        t.facts.put("caps", client.inCap + "/" + client.publicCap + "/" + client.heldCap);
        t.check("ABI 5 / schema 3 / 64-bit / adapter input pointer", client.glueAbi == 5 && client.wireSchema == 3 && client.ptrBytes == 8
                && client.adapterInputPtr);
        final List<Runnable> queue = new ArrayList<Runnable>();
        final List<Long> stored = new ArrayList<Long>();
        LakeportSession s = new LakeportSession(client, new Wire2.Epoch(42, 1, 1), (r, d) -> queue.add(r), rev -> stored.add(rev));
        final List<LakeportSession.Commit> commits = new ArrayList<LakeportSession.Commit>();
        LpCssStylesheet sheet = LpCssStylesheet.parse(TestSupport.read(boardLpcss));
        CssCascadeResolver res = new CssCascadeResolver(sheet);
        StyledDocument doc = new StyledDocument(s.mirror, res);
        FlexGridLayoutEngine engine = new FlexGridLayoutEngine(new MonospaceTextMeasurer());
        ViewportContext desk = new ViewportContext(1280, 800, 2f, false), phone = new ViewportContext(390, 844, 3f, false);
        s.setListener(new LakeportSession.Listener() {
            @Override public void committed(LakeportSession x, LakeportSession.Commit c) {
                commits.add(c);
                doc.rebuild();
            }

            @Override public void changed(LakeportSession x) {}
        });

        /* ---------- boot with a too-small public capacity: RejectX capacity -> grow-and-retry ---------- */
        s.publicCap = 512;
        LakeportSession.Result boot = s.start();
        t.check("initialize: capacity RejectX (needPublic includes the complete props trailer) then installed on retry",
                boot.installed() && "refused".equals(boot.klass) && "capacity".equals(boot.reject.kind) && boot.reject.needPublic > 512
                        && s.stats.retries == 1);
        t.facts.put("boot_need_public", boot.reject.needPublic);
        s.publicCap = LakeportSession.DEFAULT_PUBLIC_CAP;
        t.check("Ack plumbing ran: phase idle after committed + presented", "idle".equals(s.state.phase) && commits.size() == 2);
        LakeportSession.Commit first = commits.get(0);
        t.check("boot carries complete props for every node", s.mirror.roots().stream().flatMap(r->s.mirror.preorder(r.id).stream()).allMatch(n->n.element!=null && n.element.length==10));
        t.facts.put("boot_nodes", s.mirror.size());
        t.check("every installed frame is canonical without trailer", commits.stream().flatMap(c->c.ops.stream()).filter(o->o.type.equals("createElement")||o.type.equals("setElement")).allMatch(o->o.element!=null && o.element.length==10));
        doc.rebuild();
        doc.layout(engine, desk);
        long[] colIds = {byClass(s, "column", 0), byClass(s, "column", 1), byClass(s, "column", 2)};
        LayoutNode c0 = doc.element(colIds[0]).layout, c2 = doc.element(colIds[2]).layout;
        float colW = (1240 - 32) / 3f;
        t.check("stub tree + board .lpcss at 1280dp: 3 columns side by side", Math.abs(c0.width - colW) < 0.01 && Math.abs(c2.x - (20 + 2 * (colW + 16))) < 0.01
                && c0.y == c2.y);
        doc.layout(engine, phone);
        t.check("same session at 390dp: one column stack", Math.abs(c0.width - 350) < 0.01 && Math.abs(c2.x - 20) < 0.01 && c2.y > c0.y);
        doc.layout(engine, desk);
        t.scenario("boot: capacity grow-and-retry, Ack plumbing, complete props patch for every node, cascade + layout at 1280dp and 390dp");

        /* ---------- validation error -> data-invalid styling ---------- */
        long add = s.mirror.findButton("Add Task").id;
        long field = byClass(s, "field", 0);
        s.press(add);
        t.eq("empty Add shows the field error", "Please enter a task title", s.mirror.get(field).error);
        doc.layout(engine, desk);
        t.color(".field[data-invalid] border from the Reply2 error", 0xffdc2626, doc.element(field).computed.borderTopColor);
        String typed = "";
        int beforeTyping = commits.size();
        for (char ch : "Ship it".toCharArray()) {
            typed += ch;
            s.input(field, typed);
        }
        t.check("typing clears the error, retains observed text and emits no physical field setter",
                s.mirror.get(field).error == null && "Ship it".equals(s.mirror.get(field).value)
                && commits.subList(beforeTyping, commits.size()).stream().flatMap(c -> c.ops.stream()).noneMatch(o ->
                    o.id == field && (o.type.equals("createElement")
                    || (o.type.equals("setElement") && ((Number)o.valueWrite[0]).intValue() == 1))));
        doc.layout(engine, desk);
        t.check("data-invalid cleared -> normal border", doc.element(field).computed.borderTopColor != 0xffdc2626);

        /* ---------- add -> held save command -> storage -> named 1 ack ---------- */
        int before = s.mirror.size();
        s.press(add);
        long newCard = cardOf(s, 108);
        t.check("Add created a draggable card (payload 108) with its complete props record", newCard > 0 && presentation(s,newCard).classes.contains("card")
                && s.mirror.size() == before + 4);
        t.check("Lean-side reset of the field reached the mirror (setElement write)", "".equals(s.mirror.get(field).value));
        long status = byClass(s, "muted", 0);
        t.eq("status while the save is pending", "Saving changes…", s.mirror.get(status).value);
        t.check("one save command queued", queue.size() == 1 && s.stats.saveCommands == 1 && s.savesInFlight());
        queue.remove(0).run();
        t.check("storage committed revision 1 and named 1 ack was accepted", stored.size() == 1 && stored.get(0) == 1L && s.stats.saveAcks == 1
                && s.lastAckedRevision() == 1);
        t.eq("status after the ack", "All changes saved", s.mirror.get(status).value);
        t.scenario("validation error + data-invalid, typing keeps the live field, add -> held save -> storage commit -> named 1 ack");

        /* ---------- native drag-and-drop: named 2 ---------- */
        DragDropController dnd = new DragDropController(doc, s::drop);
        long card101 = cardOf(s, 101);
        long card101Title = s.mirror.get(card101).children.get(0);
        long col3Title = text(s.mirror, "Done");
        DragDropController.Token tok = dnd.start(card101Title);
        t.check("long-press on a card's text starts a drag of its draggable ancestor", tok != null && tok.dragPayloadId == 101 && tok.sourceNodeId == card101);
        t.check("hover resolves the drop-target ancestor of the column title", dnd.hover(col3Title));
        doc.layout(engine, desk);
        t.color("[data-drop-active] column feedback", 0xff2563eb, doc.element(colIds[2]).computed.borderTopColor);
        t.near("[data-dragging] source feedback", 0.6, doc.element(card101).computed.opacity, 1e-6);
        t.eq("[data-drag-over] set on the hovered drop zone (cross-platform name)", "true", doc.element(colIds[2]).dataAttr("drag-over"));
        t.eq("hovered drop zone id", (Long) colIds[2], (Long) dnd.hovered());
        LakeportSession.Result dr = dnd.drop(col3Title);
        t.check("drop sends named 2 and installs the move", dr != null && dr.installed());
        t.eq("card moved under the Done column", (Long) colIds[2], s.mirror.get(card101).parent);
        t.eq("complete props status attribute updated", "done", doc.element(card101).dataAttr("status"));
        t.check("summary recomputed by the producer", text(s.mirror, "3 To Do · 2 In Progress · 3 Done") > 0);
        doc.layout(engine, desk);
        LayoutNode moved = doc.element(card101).layout;
        t.check("moved card is laid out inside the third column", moved.absX >= c2.absX && moved.absX + moved.width <= c2.absX + c2.width + 0.01
                && moved.hostParent == c2);
        t.check("drag feedback cleared after the drop", doc.element(colIds[2]).computed.borderTopColor != 0xff2563eb
                && doc.element(card101).computed.opacity == 1f && doc.element(colIds[2]).dataAttr("drag-over") == null
                && dnd.hovered() == -1);
        queue.remove(0).run();
        t.check("move saved", s.lastAckedRevision() == 2);
        dnd.start(card101Title);
        LakeportSession.Result same = dnd.drop(col3Title);
        t.check("drop onto the same column -> noCommit(observationOnly), no change", same.installed() && "noCommit".equals(same.message.header.outcome)
                && s.mirror.get(card101).parent == colIds[2]);
        t.check("drop outside any drop target is cancelled", dnd.start(card101Title) != null && dnd.drop(s.mirror.roots().get(0).id) == null
                && dnd.cancelled == 1);
        LakeportSession.Result bad = s.sendNamed(LakeportSession.NAMED_DRAG_DROP, LakeportSession.encodeSaveAck(3));
        t.check("malformed named 2 payload -> RejectX refused(routeWrongCode), state unchanged", "refused".equals(bad.klass)
                && "refused".equals(bad.reject.kind) && "routeWrongCode".equals(bad.reject.reason) && s.terminal == null);
        LakeportSession.Result unk = s.sendNamed(9, LakeportSession.encodeSaveAck(1));
        t.check("unknown named id -> refused(routeUnknownCode)", "refused".equals(unk.klass) && "routeUnknownCode".equals(unk.reject.reason));
        t.scenario("drag-and-drop: start on descendant, drop-active/dragging feedback, named 2 move, same-column noCommit, cancel, malformed/unknown named refusals");

        /* ---------- details drawer (position: fixed) + complete subtree removal ---------- */
        long details104 = s.mirror.get(cardOf(s, 104)).children.get(2);
        s.press(details104);
        long drawer = byClass(s, "drawer", 0), backdrop = byClass(s, "backdrop", 0);
        doc.layout(engine, desk);
        LayoutNode dl = doc.element(drawer).layout, bl = doc.element(backdrop).layout;
        t.check("drawer opened on the fixed overlay layer (x 900, 380 x 800) over a full-viewport backdrop",
                dl.fixedLayer && Math.abs(dl.x - 900) < 0.01 && Math.abs(dl.width - 380) < 0.01 && dl.height == 800 && bl.fixedLayer
                        && bl.width == 1280 && engine.fixedLayer.size() == 2 && engine.fixedLayer.get(1) == dl);
        long drawerField = byClass(s, "field", 1);
        s.input(drawerField, "Write release notes v2");
        t.check("drawer edit updates the card title through the producer", text(s.mirror, "Write release notes v2") > 0);
        int nodesBefore = s.mirror.size();
        s.press(s.mirror.findButton("Close").id);
        t.check("Close removed the drawer subtree and sent 5 complete subtree removal records",
                s.mirror.get(drawer) == null && doc.element(drawer) == null && nodesBefore - s.mirror.size() == 5);
        doc.layout(engine, desk);
        t.check("overlay layer empty after close", engine.fixedLayer.isEmpty());
        t.scenario("details drawer: position fixed + backdrop on the overlay layer, live edit, complete subtree removal on close");

        /* ---------- :active restyle on a real node ---------- */
        doc.setPseudo(add, StyledNode.ACTIVE, true);
        doc.restyle(desk);
        t.color(".btn:active restyle", 0xff1d4ed8, doc.element(add).computed.backgroundColor);
        doc.setPseudo(add, StyledNode.ACTIVE, false);
        doc.restyle(desk);
        t.color(".btn back to accent", 0xff2563eb, doc.element(add).computed.backgroundColor);

        /* ---------- churn: 40 add + move rounds ---------- */
        long t0 = System.nanoTime(), d0 = s.stats.dispatches, refusedBefore = s.stats.refused;
        for (int i = 0; i < 40; i++) {
            s.input(field, "Task " + i);
            s.press(add);
            long payload = 109 + i;
            dnd.start(cardOf(s, payload));
            dnd.drop(colIds[1 + (i % 2)]);
            while (!queue.isEmpty()) queue.remove(0).run();
        }
        long dispatches = s.stats.dispatches - d0;
        double ms = (System.nanoTime() - t0) / 1e6;
        doc.layout(engine, desk);
        t.check("40 rounds: no refusals, no terminal state, all cards present", s.stats.refused == refusedBefore && s.terminal == null
                && cardOf(s, 148) > 0);
        t.check("every save acknowledged", !s.savesInFlight() && s.lastAckedRevision() == s.stats.saveCommands);
        t.facts.put("churn_dispatches", dispatches);
        // Wall time per dispatch through JNI + instance runtime + synthetic C root, incl. Wire2/complete props decode and StyledDocument.rebuild.
        t.facts.put("churn_ms_per_dispatch_incl_decode_and_model_rebuild", Math.round(ms / dispatches * 1000) / 1000.0);
        t.facts.put("final_nodes", s.mirror.size());
        t.facts.put("stats", "dispatches " + s.stats.dispatches + ", installed " + s.stats.installed + ", refused " + s.stats.refused
                + ", retries " + s.stats.retries + ", styled " + s.stats.styledFrames + ", upserts " + s.stats.patchUpserts
                + ", removes " + s.stats.patchRemoves + ", saves " + s.stats.saveAcks + ", drops " + s.stats.dragDrops);
        ComputedStyle anyCard = doc.element(cardOf(s, 148)).computed;
        t.check("new cards are styled by the stylesheet", anyCard.borderTop == 1 && anyCard.backgroundColor == 0xffffffff);

        /* ---------- lifecycle ---------- */
        Lp2Client.Init disp = s.dispose("test");
        t.check("dispose -> LP2_DISPOSED", disp.ok && "LP2_DISPOSED".equals(disp.lifecycleName));
        LakeportSession.Result after = s.press(add);
        t.check("no dispatch after dispose (terminal)", "terminal".equals(after.klass));
        Lp2Client.Init again = client.init();
        t.check("disposed and released instance rejects re-init", !again.ok && client.lifecycle()!=Lp2Client.READY);
        Lp2Client fresh=new Lp2Client();
        t.check("new instance initializes after prior disposal",fresh.init().ok);
        t.check("fresh instance disposes independently",fresh.dispose().ok);
        t.scenario("pseudo-class restyle, 40-round add/move/save churn without refusals, dispose + fresh per-instance re-init");
        return t;
    }
}
