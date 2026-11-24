package dev.lakeport.runtime;

import java.util.List;
import static dev.lakeport.runtime.Wire2.Term.*;

/** Synthetic schema-3 mirror fixtures for Android widget accessibility, IME deferral, and rollback tests. */
public final class HmrA11yFixture {
    private HmrA11yFixture() {}

    private static void installRecord(LakeportSession session, Wire2.RawRecord record) {
        Wire2.Epoch e = session.hostEpoch;
        long nextGen = session.state.generation + 1;
        long nextCommit = session.state.commit + 1;
        long nextSeq = session.state.nextSeq + 1;
        byte[] bytes = Wire2.encodeRawFrame(3, List.of(
                new Wire2.RawRecord(Wire2.TAG_HEADER,
                        new long[]{1, 0, e.owner, e.lifetime, e.reload, nextGen, 0, nextSeq, 1, 0, 1, 0, 0, 0, 0, 0, 1, 0},
                        new String[0]),
                record));
        Wire2.Header h = Wire2.decodeReply2(bytes).header;
        session.mirror.install(bytes, false);
        session.state.generation = h.generation;
        session.state.commit = h.hostDeliveryCommit;
        session.state.nextSeq = h.nextTransportSeq;
    }

    private static void createContainer(LakeportSession session, long id, int tag, String label, boolean enabled) {
        Wire2.Op op = new Wire2.Op();
        op.type = "createElement";
        op.id = id;
        op.value = "";
        op.label = label;
        op.enabled = enabled;
        Wire2.RawRecord rec = new Wire2.RawRecord(0x261a, new long[]{id}, new String[0]);
        rec.payload = PresentationFixture.wire(op, PresentationFixture.props(tag, "", "", List.of(), List.of()));
        installRecord(session, rec);
    }

    private static void createTextElement(LakeportSession session, long id, String text) {
        Wire2.Op op = new Wire2.Op();
        op.type = "createText";
        op.id = id;
        op.value = text;
        op.label = "";
        op.enabled = false; // matches actual Lean text nodes (device view flags V..D)
        Wire2.RawRecord rec = new Wire2.RawRecord(0x261a, new long[]{id}, new String[0]);
        rec.payload = PresentationFixture.wire(op, PresentationFixture.props(0, "", "", List.of(), List.of()));
        installRecord(session, rec);
    }

    public static void updateTextElement(LakeportSession session, long id, String text) {
        Wire2.Op op = new Wire2.Op();
        op.type = "createText";
        op.id = id;
        op.value = text;
        op.label = "";
        op.enabled = false;
        Wire2.RawRecord rec = new Wire2.RawRecord(0x261b, new long[]{id}, new String[0]);
        rec.payload = pair(
                PresentationFixture.wire(op, PresentationFixture.props(0, "", "", List.of(), List.of())),
                CompleteElementTest.ctor(5, 0, unit()));
        installRecord(session, rec);
    }

    private static void place(LakeportSession session, long id, long parent, int index) {
        installRecord(session, new Wire2.RawRecord(0x2615, new long[]{id, 1, parent, index}, new String[0]));
    }

    /** Creates <main><h1>Counter</h1><p>{count}</p><button>Increment</button></main>. */
    public static void createCounter(LakeportSession session, String count, boolean buttonEnabled) {
        createContainer(session, 1, 4, "", true);            // <main>
        createContainer(session, 2, 8, "", true);            // <h1>
        createTextElement(session, 3, "Counter");
        createContainer(session, 4, 11, "", true);           // <p>
        createTextElement(session, 5, count);
        createContainer(session, 6, 12, "", buttonEnabled);  // <button>
        createTextElement(session, 7, "Increment");
        place(session, 2, 1, 0);
        place(session, 3, 2, 0);
        place(session, 4, 1, 1);
        place(session, 5, 4, 0);
        place(session, 6, 1, 2);
        place(session, 7, 6, 0);
    }

    public static void createTallDoc(LakeportSession session) {
        createContainer(session, 1, 4, "", true);   // <main>
        createContainer(session, 2, 11, "", true);  // <p>
        createTextElement(session, 3, "Tall document content");
        place(session, 2, 1, 0);
        place(session, 3, 2, 0);
    }

    public static void createInput(LakeportSession session, long id, String value, String label, boolean enabled) {
        Wire2.Op op = new Wire2.Op();
        op.type = "createElement";
        op.id = id;
        op.value = value;
        op.label = label;
        op.enabled = enabled;
        Wire2.RawRecord rec = new Wire2.RawRecord(0x261a, new long[]{id}, new String[0]);
        rec.payload = PresentationFixture.wire(op, PresentationFixture.props(13, "", "", List.of(), List.of()));
        installRecord(session, rec);
    }

    public static void setInputCommittedValue(LakeportSession session, long id, String value, String label) {
        Wire2.Op op = new Wire2.Op();
        op.type = "createElement";
        op.id = id;
        op.value = value;
        op.label = label;
        op.enabled = true;
        Wire2.RawRecord rec = new Wire2.RawRecord(0x261b, new long[]{id}, new String[0]);
        rec.payload = pair(
                PresentationFixture.wire(op, PresentationFixture.props(13, "", "", List.of(), List.of())),
                CompleteElementTest.ctor(5, 1, string(value)));
        installRecord(session, rec);
    }

    private static Wire2.Term nativeViewProps(String viewType, String propKey, String propVal) {
        Wire2.Term propPair = pair(string(propKey), CompleteElementTest.ctor(0, 3, CompleteElementTest.record(string(propVal))));
        Wire2.Term propsSeq = CompleteElementTest.ctor(1, 1, propPair);
        Wire2.Term content = CompleteElementTest.ctor(3, 5, CompleteElementTest.record(string(viewType), propsSeq));
        Wire2.Term emptySeq = CompleteElementTest.ctor(1, 0, unit());
        return CompleteElementTest.ctor(4, 0, CompleteElementTest.record(
                content,
                string(""),
                bool(true),
                emptySeq,
                none(),
                none(),
                CompleteElementTest.record(string(""), emptySeq, emptySeq),
                none(),
                none()));
    }

    public static void createNativeView(LakeportSession session, long id, String viewType, String propKey, String propVal) {
        Wire2.RawRecord rec = new Wire2.RawRecord(0x261a, new long[]{id}, new String[0]);
        rec.payload = nativeViewProps(viewType, propKey, propVal);
        installRecord(session, rec);
    }

    public static void updateNativeView(LakeportSession session, long id, String viewType, String propKey, String propVal) {
        Wire2.RawRecord rec = new Wire2.RawRecord(0x261b, new long[]{id}, new String[0]);
        rec.payload = pair(nativeViewProps(viewType, propKey, propVal), CompleteElementTest.ctor(5, 0, unit()));
        installRecord(session, rec);
    }

    public static void createStyledInputForm(LakeportSession session, long containerId, String containerCls,
                                             long input1Id, String error1, long input2Id) {
        Wire2.Op cop = new Wire2.Op();
        cop.type = "createElement";
        cop.id = containerId;
        cop.value = "";
        cop.label = "";
        cop.enabled = true;
        Wire2.RawRecord crec = new Wire2.RawRecord(0x261a, new long[]{containerId}, new String[0]);
        crec.payload = PresentationFixture.wire(cop, PresentationFixture.props(4, containerCls, "", List.of(), List.of()));
        installRecord(session, crec);

        Wire2.Op op1 = new Wire2.Op();
        op1.type = "createElement";
        op1.id = input1Id;
        op1.value = "alice";
        op1.label = "email";
        op1.error = error1;
        op1.enabled = true;
        Wire2.RawRecord rec1 = new Wire2.RawRecord(0x261a, new long[]{input1Id}, new String[0]);
        rec1.payload = PresentationFixture.wire(op1, PresentationFixture.props(13, "", "Email", List.of(), List.of()));
        installRecord(session, rec1);

        Wire2.Op op2 = new Wire2.Op();
        op2.type = "createElement";
        op2.id = input2Id;
        op2.value = "next";
        op2.label = "next-field";
        op2.error = null;
        op2.enabled = true;
        Wire2.RawRecord rec2 = new Wire2.RawRecord(0x261a, new long[]{input2Id}, new String[0]);
        rec2.payload = PresentationFixture.wire(op2, PresentationFixture.props(13, "", "Next", List.of(), List.of()));
        installRecord(session, rec2);

        place(session, input1Id, containerId, 0);
        place(session, input2Id, containerId, 1);
    }

    public static void setInputError(LakeportSession session, long id, String value, String label, String error) {
        Wire2.Op op = new Wire2.Op();
        op.type = "createElement";
        op.id = id;
        op.value = value;
        op.label = label;
        op.error = error;
        op.enabled = true;
        Wire2.RawRecord rec = new Wire2.RawRecord(0x261b, new long[]{id}, new String[0]);
        rec.payload = pair(
                PresentationFixture.wire(op, PresentationFixture.props(13, "", "Email", List.of(), List.of())),
                CompleteElementTest.ctor(5, 0, unit()));
        installRecord(session, rec);
    }
}
