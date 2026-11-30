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

    private static Wire2.Term linkProps(String href, int targetTag, String rel, String label, boolean enabled, boolean bindClick) {
        Wire2.Term content = CompleteElementTest.ctor(3, 7, CompleteElementTest.record(
                string(href), nat(targetTag), rel == null ? none() : some(string(rel))));
        Wire2.Term emptySeq = CompleteElementTest.ctor(1, 0, unit());
        Wire2.Term bindings = bindClick
                ? CompleteElementTest.ctor(1, 1, CompleteElementTest.record(nat(0), unit()))
                : emptySeq;
        return CompleteElementTest.ctor(4, 0, CompleteElementTest.record(
                content,
                string(label == null ? "" : label),
                bool(enabled),
                bindings,
                none(),
                none(),
                CompleteElementTest.record(string(""), emptySeq, emptySeq),
                none(),
                none()));
    }

    public static void createLink(LakeportSession session, long containerId, long linkId, long textId,
                                  String href, int targetTag, String rel, String text, boolean enabled, boolean bindClick) {
        createContainer(session, containerId, 4, "", true);
        Wire2.RawRecord rec = new Wire2.RawRecord(0x261a, new long[]{linkId}, new String[0]);
        rec.payload = linkProps(href, targetTag, rel, "", enabled, bindClick);
        installRecord(session, rec);
        createTextElement(session, textId, text);
        place(session, linkId, containerId, 0);
        place(session, textId, linkId, 0);
    }

    private static Wire2.Term routerContainerProps(String url, boolean canGoBack, String title) {
        Wire2.Term emptySeq = CompleteElementTest.ctor(1, 0, unit());
        Wire2.Term content = CompleteElementTest.ctor(3, 0, nat(4)); // container <main>
        Wire2.Term router = some(CompleteElementTest.record(
                string(url), bool(canGoBack), title == null ? none() : some(string(title))));
        return CompleteElementTest.ctor(4, 0, CompleteElementTest.record(
                content,
                string(""),
                bool(true),
                emptySeq,
                router,
                none(),
                CompleteElementTest.record(string(""), emptySeq, emptySeq),
                none(),
                none()));
    }

    public static void createRouterRoot(LakeportSession session, long rootId, String url, boolean canGoBack, String title) {
        Wire2.RawRecord rec = new Wire2.RawRecord(0x261a, new long[]{rootId}, new String[0]);
        rec.payload = routerContainerProps(url, canGoBack, title);
        installRecord(session, rec);
    }

    public static void updateRouterRoot(LakeportSession session, long rootId, String url, boolean canGoBack, String title) {
        Wire2.RawRecord rec = new Wire2.RawRecord(0x261b, new long[]{rootId}, new String[0]);
        rec.payload = pair(routerContainerProps(url, canGoBack, title), CompleteElementTest.ctor(5, 0, unit()));
        installRecord(session, rec);
    }

    private static Wire2.Term a11yTerm(Integer roleTag, String ariaLabel) {
        if (roleTag == null && ariaLabel == null) return none();
        Wire2.Term[] f = new Wire2.Term[17];
        java.util.Arrays.fill(f, none());
        if (roleTag != null) f[1] = some(nat(roleTag));
        if (ariaLabel != null) f[3] = some(string(ariaLabel));
        return some(CompleteElementTest.record(f));
    }

    private static Wire2.Term containerWithTestIdProps(int tag, String cls, String label, String testId, Integer roleTag, String ariaLabel) {
        Wire2.Term emptySeq = CompleteElementTest.ctor(1, 0, unit());
        Wire2.Term dataAttrs = (testId == null || testId.isEmpty())
                ? emptySeq
                : CompleteElementTest.ctor(1, 1, pair(string("testid"), string(testId)));
        return CompleteElementTest.ctor(4, 0, CompleteElementTest.record(
                CompleteElementTest.ctor(3, 0, nat(tag)),
                string(label == null ? "" : label),
                bool(true),
                emptySeq,
                none(),
                none(),
                CompleteElementTest.record(string(cls == null ? "" : cls), emptySeq, dataAttrs),
                none(),
                none(),
                a11yTerm(roleTag, ariaLabel)));
    }

    private static Wire2.Term textWithTestIdProps(int textTag, String value, String testId, String ariaLabel) {
        Wire2.Term emptySeq = CompleteElementTest.ctor(1, 0, unit());
        Wire2.Term dataAttrs = (testId == null || testId.isEmpty())
                ? emptySeq
                : CompleteElementTest.ctor(1, 1, pair(string("testid"), string(testId)));
        return CompleteElementTest.ctor(4, 0, CompleteElementTest.record(
                CompleteElementTest.ctor(3, 6, pair(nat(textTag), string(value))),
                string(""),
                bool(false),
                emptySeq,
                none(),
                none(),
                CompleteElementTest.record(string(""), emptySeq, dataAttrs),
                none(),
                none(),
                a11yTerm(null, ariaLabel)));
    }

    /** Creates <main><h2 data-testid="mobile-home-title">Welcome to Probe</h2><div data-testid="mobile-capability-1" class="scroller"><div class="content"/></div><footer data-testid="mobile-tab-bar" role="navigation" aria-label="Main tabs"/></main>. */
    public static void createTestIdProbeTree(LakeportSession session) {
        createContainer(session, 1, 4, "", true); // <main>

        Wire2.RawRecord h2 = new Wire2.RawRecord(0x261a, new long[]{2}, new String[0]);
        h2.payload = containerWithTestIdProps(9, "", "", "mobile-home-title", null, null);
        installRecord(session, h2);
        createTextElement(session, 3, "Welcome to Probe");

        Wire2.RawRecord card = new Wire2.RawRecord(0x261a, new long[]{4}, new String[0]);
        card.payload = containerWithTestIdProps(0, "scroller", "", "mobile-capability-1", null, null);
        installRecord(session, card);
        Wire2.RawRecord content = new Wire2.RawRecord(0x261a, new long[]{5}, new String[0]);
        content.payload = containerWithTestIdProps(0, "content", "", null, null, null);
        installRecord(session, content);

        Wire2.RawRecord footer = new Wire2.RawRecord(0x261a, new long[]{6}, new String[0]);
        footer.payload = containerWithTestIdProps(2, "", "Main tabs", "mobile-tab-bar", 5, "Main tabs");
        installRecord(session, footer);

        Wire2.RawRecord labelledText = new Wire2.RawRecord(0x261a, new long[]{7}, new String[0]);
        labelledText.payload = textWithTestIdProps(0, "Badge", "badge-text", "Unread badge");
        installRecord(session, labelledText);

        place(session, 2, 1, 0);
        place(session, 3, 2, 0);
        place(session, 4, 1, 1);
        place(session, 5, 4, 0);
        place(session, 6, 1, 2);
        place(session, 7, 1, 3);
    }

    public static void clearTextAriaLabel(LakeportSession session, long id, String value, String testId) {
        Wire2.RawRecord rec = new Wire2.RawRecord(0x261b, new long[]{id}, new String[0]);
        rec.payload = pair(textWithTestIdProps(0, value, testId, null), CompleteElementTest.ctor(5, 0, unit()));
        installRecord(session, rec);
    }
}
