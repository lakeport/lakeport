package dev.lakeport.runtime.ui;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.view.View;
import android.view.ViewGroup;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.inputmethod.BaseInputConnection;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ScrollView;
import dev.lakeport.runtime.*;
import dev.lakeport.runtime.css.ViewportContext;
import dev.lakeport.runtime.plugin.LakeportNativeViewFactory;
import dev.lakeport.runtime.plugin.LakeportPluginRegistry;
import dev.lakeport.runtime.plugin.NativeProperties;
import dev.lakeport.runtime.session.HmrClient;
import java.lang.reflect.Field;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.*;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.android.controller.ActivityController;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import static org.junit.Assert.*;

/**
 * Production Android widgets and shared C/JNI frame engine under Robolectric.
 * Uses synthetic schema-3 mirror fixtures (not compiled Lean roots or hardware IME/TalkBack).
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 28, manifest = Config.NONE, qualifiers = "mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class HmrAndA11yWidgetTest {
    static byte[] css(String name) throws Exception {
        return Files.readAllBytes(Path.of(System.getProperty("widget.task"), "fixtures", name + ".lpcss"));
    }

    @SuppressWarnings("unchecked")
    static LakeportAndroidRenderer.NodeView node(LakeportAndroidRenderer r, long id) throws Exception {
        Field f = LakeportAndroidRenderer.class.getDeclaredField("views");
        f.setAccessible(true);
        return ((Map<Long, LakeportAndroidRenderer.NodeView>) f.get(r)).get(id);
    }

    static ScrollView docScroll(LakeportAndroidRenderer r) throws Exception {
        Field f = LakeportAndroidRenderer.class.getDeclaredField("docScroll");
        f.setAccessible(true);
        return (ScrollView) f.get(r);
    }

    static HorizontalScrollView docHorizontal(LakeportAndroidRenderer r) throws Exception {
        Field f = LakeportAndroidRenderer.class.getDeclaredField("docHorizontal");
        f.setAccessible(true);
        return (HorizontalScrollView) f.get(r);
    }

    static void layout(View v, int w, int h) {
        v.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY));
        v.layout(0, 0, w, h);
    }

    static void collectAccessibleTexts(View v, List<String> texts, Map<String, Boolean> enabledByText) {
        if (v == null || v.getVisibility() != View.VISIBLE) return;
        if (v.getImportantForAccessibility() != View.IMPORTANT_FOR_ACCESSIBILITY_NO) {
            AccessibilityNodeInfo info = v.createAccessibilityNodeInfo();
            try {
                CharSequence t = info.getText();
                if (t != null && t.length() > 0) {
                    String s = t.toString();
                    texts.add(s);
                    enabledByText.put(s, info.isEnabled());
                }
            } finally {
                info.recycle();
            }
        }
        if (v instanceof ViewGroup) {
            ViewGroup vg = (ViewGroup) v;
            for (int i = 0; i < vg.getChildCount(); i++) {
                collectAccessibleTexts(vg.getChildAt(i), texts, enabledByText);
            }
        }
    }

    @Test
    public void counterAccessibilityExposesAllTextAndHidesNonScrollableDocRoot() throws Exception {
        ActivityController<Activity> ac = Robolectric.buildActivity(Activity.class).setup();
        LakeportSession session = new LakeportSession(new Lp2Client(), new Wire2.Epoch(70, 1, 1), (r, d) -> {}, rev -> true);
        HmrA11yFixture.createCounter(session, "0", true);
        LakeportAndroidRenderer r = new LakeportAndroidRenderer(
                ac.get(), session, css("a11y-counter"),
                new ViewportContext(320, 480, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                });
        try {
            ac.get().setContentView(r.view());
            r.hydrate();
            layout(r.view(), 320, 480);

            // Non-scrollable document roots must not steal focus or collapse descendant labels.
            ScrollView vs = docScroll(r);
            HorizontalScrollView hs = docHorizontal(r);
            assertFalse("non-overflowing docScroll must not be focusable", vs.isFocusable());
            assertFalse("non-overflowing docHorizontal must not be focusable", hs.isFocusable());
            assertEquals("non-overflowing docScroll must be hidden from a11y",
                    View.IMPORTANT_FOR_ACCESSIBILITY_NO, vs.getImportantForAccessibility());
            assertEquals("non-overflowing docHorizontal must be hidden from a11y",
                    View.IMPORTANT_FOR_ACCESSIBILITY_NO, hs.getImportantForAccessibility());

            // Containers with empty semantic label must have null (not "") contentDescription.
            assertNull("<main> contentDescription must be null", node(r, 1).outer.getContentDescription());
            assertNull("<h1> contentDescription must be null", node(r, 2).outer.getContentDescription());
            assertNull("<p> contentDescription must be null", node(r, 4).outer.getContentDescription());

            // Text nodes inherit ancestor enabled=true even though LP_LN_TEXT el.enabled is false.
            for (long textId : new long[]{3, 5, 7}) {
                LakeportAndroidRenderer.NodeView tv = node(r, textId);
                assertFalse("raw LP_LN_TEXT el.enabled is false", tv.el.enabled);
                assertTrue("FrameTextView must inherit enabled=true", tv.outer.isEnabled());
            }

            List<String> texts = new ArrayList<>();
            Map<String, Boolean> enabledByText = new LinkedHashMap<>();
            collectAccessibleTexts(r.view(), texts, enabledByText);
            assertTrue("Counter heading exposed: " + texts, texts.contains("Counter"));
            assertTrue("Count text '0' exposed (doc 256 fix): " + texts, texts.contains("0"));
            assertTrue("Increment label exposed: " + texts, texts.contains("Increment"));
            assertEquals(Boolean.TRUE, enabledByText.get("Counter"));
            assertEquals(Boolean.TRUE, enabledByText.get("0"));
            assertEquals(Boolean.TRUE, enabledByText.get("Increment"));

            // Update count text 0 -> 1 -> 2 and verify accessibility tree updates.
            HmrA11yFixture.updateTextElement(session, 5, "1");
            r.relayout();
            layout(r.view(), 320, 480);
            HmrA11yFixture.updateTextElement(session, 5, "2");
            r.relayout();
            layout(r.view(), 320, 480);

            texts.clear();
            enabledByText.clear();
            collectAccessibleTexts(r.view(), texts, enabledByText);
            assertTrue("Updated count '2' exposed: " + texts, texts.contains("2"));
            assertFalse("Old count '0' removed: " + texts, texts.contains("0"));
            assertEquals(Boolean.TRUE, enabledByText.get("2"));
        } finally {
            r.tearDown();
            session.dispose("test-finished");
            ac.destroy();
        }

        // Disabled parent control propagates enabled=false to its child LP_LN_TEXT.
        ActivityController<Activity> acd = Robolectric.buildActivity(Activity.class).setup();
        LakeportSession disabledSession = new LakeportSession(new Lp2Client(), new Wire2.Epoch(71, 1, 1), (r2, d) -> {}, rev -> true);
        HmrA11yFixture.createCounter(disabledSession, "0", false);
        LakeportAndroidRenderer rd = new LakeportAndroidRenderer(
                acd.get(), disabledSession, css("a11y-counter"),
                new ViewportContext(320, 480, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                });
        try {
            acd.get().setContentView(rd.view());
            rd.hydrate();
            layout(rd.view(), 320, 480);
            assertFalse("disabled button view is disabled", node(rd, 6).outer.isEnabled());
            assertFalse("text inside disabled button inherits disabled", node(rd, 7).outer.isEnabled());
            assertTrue("sibling heading text remains enabled", node(rd, 3).outer.isEnabled());
            List<String> dTexts = new ArrayList<>();
            Map<String, Boolean> dEnabled = new LinkedHashMap<>();
            collectAccessibleTexts(rd.view(), dTexts, dEnabled);
            assertEquals(Boolean.FALSE, dEnabled.get("Increment"));
            assertEquals(Boolean.TRUE, dEnabled.get("Counter"));
        } finally {
            rd.tearDown();
            disabledSession.dispose("test-finished");
            acd.destroy();
        }
    }

    @Test
    public void tallDocumentKeepsDocScrollAccessibleAndFocusable() throws Exception {
        LakeportSession session = new LakeportSession(new Lp2Client(), new Wire2.Epoch(72, 1, 1), (r, d) -> {}, rev -> true);
        HmrA11yFixture.createTallDoc(session);
        LakeportAndroidRenderer r = new LakeportAndroidRenderer(
                RuntimeEnvironment.getApplication(), session, css("a11y-tall"),
                new ViewportContext(320, 240, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                });
        try {
            r.hydrate();
            layout(r.view(), 320, 240);
            ScrollView vs = docScroll(r);
            assertTrue("overflowing docScroll must remain focusable", vs.isFocusable());
            assertEquals("overflowing docScroll must remain accessible",
                    View.IMPORTANT_FOR_ACCESSIBILITY_AUTO, vs.getImportantForAccessibility());
        } finally {
            r.tearDown();
            session.dispose("test-finished");
        }
    }

    @Test
    public void imeCompositionAndPendingDraftDeferralAndFocusSelectionRestore() throws Exception {
        ActivityController<Activity> ac1 = Robolectric.buildActivity(Activity.class).setup();
        ActivityController<Activity> ac2 = Robolectric.buildActivity(Activity.class).setup();
        LakeportSession s1 = new LakeportSession(new Lp2Client(), new Wire2.Epoch(73, 1, 1), (r, d) -> {}, rev -> true);
        HmrA11yFixture.createInput(s1, 1, "hello", "draft-input", true);
        LakeportAndroidRenderer r1 = new LakeportAndroidRenderer(
                ac1.get(), s1, css("visible"),
                new ViewportContext(320, 240, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                });
        LakeportSession s2 = new LakeportSession(new Lp2Client(), new Wire2.Epoch(74, 1, 2), (r, d) -> {}, rev -> true);
        HmrA11yFixture.createInput(s2, 1, "hello", "draft-input", true);
        LakeportAndroidRenderer r2 = new LakeportAndroidRenderer(
                ac2.get(), s2, css("visible"),
                new ViewportContext(320, 240, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                });
        try {
            ac1.get().setContentView(r1.view());
            r1.hydrate();
            layout(r1.view(), 320, 240);
            EditText edit1 = node(r1, 1).edit;
            assertNotNull(edit1);
            assertFalse(r1.hasActiveComposition());
            assertFalse(r1.hasPendingInputDraft());
            assertFalse(r1.hasActiveInputDeferral());

            // Simulate IME composing span on EditText (software InputConnection path; not hardware IME).
            assertTrue("edit1 acquires focus", edit1.requestFocus());
            InputConnection ic = edit1.onCreateInputConnection(new EditorInfo());
            assertNotNull("EditText must expose InputConnection", ic);
            ic.setComposingText("nihon", 1);
            assertTrue("active composing span detected", r1.hasActiveComposition());
            assertTrue("HMR deferral active during composition", r1.hasActiveInputDeferral());
            assertTrue("composing span present in Editable", BaseInputConnection.getComposingSpanStart(edit1.getText()) >= 0);
            assertNull("provisional composing text must not fault session", s1.terminal);

            // Even on transient focus loss, write-sync must not clobber active composing text.
            edit1.clearFocus();
            r1.hydrate();
            assertTrue("composing text survives transient focus loss during hydrate",
                    edit1.getText().toString().contains("nihon"));
            assertTrue("composing span still active", r1.hasActiveComposition());

            // Finish composition via BaseInputConnection.removeComposingSpans (simulating uncommitted native draft
            // diverging from canonical mirror) -> pending draft deferral stays active until canonical mirror matches.
            android.view.inputmethod.BaseInputConnection.removeComposingSpans(edit1.getText());
            assertFalse("composition ended", r1.hasActiveComposition());
            assertTrue("uncommitted native draft still defers HMR", r1.hasPendingInputDraft());
            assertTrue("combined deferral stays active for pending draft", r1.hasActiveInputDeferral());

            // Once canonical committed value matches native EditText, deferral clears.
            String committedNow = edit1.getText().toString();
            HmrA11yFixture.setInputCommittedValue(s1, 1, committedNow, "draft-input");
            r1.relayout();
            assertFalse("pending draft clears once committed matches", r1.hasPendingInputDraft());
            assertFalse("combined deferral clears", r1.hasActiveInputDeferral());

            // On a real started session, InputConnection.finishComposingText() MUST auto-flush the composed
            // text into session.input() so input is not lost and HMR is not permanently deadlocked.
            LakeportSession sLive = new LakeportSession(new Lp2Client(), new Wire2.Epoch(42, 1, 1), (r, d) -> {}, rev -> true);
            assertTrue("live stub session starts", sLive.start().installed());
            ActivityController<Activity> acLive = Robolectric.buildActivity(Activity.class).setup();
            LakeportAndroidRenderer rLive = new LakeportAndroidRenderer(
                    acLive.get(), sLive, css("visible"),
                    new ViewportContext(320, 240, 1, false),
                    new LakeportAndroidRenderer.Host() {
                        public void failed(String m) { throw new AssertionError(m); }
                        public void documentBackground(int argb) {}
                    });
            sLive.setListener(rLive);
            try {
                acLive.get().setContentView(rLive.view());
                rLive.hydrate();
                layout(rLive.view(), 320, 240);
                // Locate the live input element exposed by lpst_demo_root.c.
                Field vf = LakeportAndroidRenderer.class.getDeclaredField("views");
                vf.setAccessible(true);
                @SuppressWarnings("unchecked")
                Map<Long, LakeportAndroidRenderer.NodeView> allLive = (Map<Long, LakeportAndroidRenderer.NodeView>) vf.get(rLive);
                LakeportAndroidRenderer.NodeView liveInputNode = null;
                for (LakeportAndroidRenderer.NodeView nv : allLive.values()) {
                    if (nv.edit != null) { liveInputNode = nv; break; }
                }
                assertNotNull("live stub exposes an EditText node", liveInputNode);
                EditText liveEdit = liveInputNode.edit;
                assertTrue("liveEdit acquires focus", liveEdit.requestFocus());
                InputConnection liveIc = liveEdit.onCreateInputConnection(new EditorInfo());
                assertNotNull("liveEdit exposes InputConnection", liveIc);
                long dispatchesBeforeCompose = sLive.stats.dispatches;
                liveIc.setComposingText("nihon", 1);
                assertTrue("live composition active", rLive.hasActiveComposition());
                assertTrue("live HMR deferral active", rLive.hasActiveInputDeferral());
                assertEquals("provisional composing text must not dispatch", dispatchesBeforeCompose, sLive.stats.dispatches);

                liveIc.finishComposingText();
                assertFalse("live composition ended", rLive.hasActiveComposition());
                assertTrue("finishComposingText() must auto-flush input() to session", sLive.stats.dispatches > dispatchesBeforeCompose);
                assertEquals("session committed finished composing text", "nihon", sLive.mirror.get(liveInputNode.id).value);
                assertFalse("pending draft cleared automatically after finishComposingText()", rLive.hasPendingInputDraft());
                assertFalse("HMR deferral cleared automatically (no deadlock)", rLive.hasActiveInputDeferral());
            } finally {
                rLive.tearDown();
                sLive.dispose("test-finished");
                acLive.destroy();
            }

            // Capture focus and selection and restore into candidate generation renderer r2.
            HmrA11yFixture.setInputCommittedValue(s1, 1, "hello", "draft-input");
            r1.hydrate();
            org.robolectric.Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
            assertTrue("edit1 re-acquires focus for snapshot", edit1.requestFocus());
            org.robolectric.Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
            edit1.setSelection(1, 4);
            LakeportAndroidRenderer.InteractiveSnapshot snap = r1.captureInteractiveState();
            LakeportAndroidRenderer.NodeView nv1 = node(r1, 1);
            String diag = "focusId=" + snap.focusId + " hasFocus=" + edit1.hasFocus()
                    + " sameEdit=" + (nv1.edit == edit1)
                    + " sem=" + (nv1.el.semantic == null ? "null" : (nv1.el.semantic.type + ":" + nv1.el.semantic.label));
            assertEquals("focus key captured (" + diag + ")", "label:element:draft-input", snap.focusKey);
            assertEquals(1, snap.selStart);
            assertEquals(4, snap.selEnd);

            ac2.get().setContentView(r2.view());
            r2.hydrate();
            layout(r2.view(), 320, 240);
            r2.restoreInteractiveState(snap);
            org.robolectric.Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
            EditText edit2 = node(r2, 1).edit;
            assertTrue("candidate renderer restored focus", edit2.hasFocus());
            assertEquals("candidate renderer restored selectionStart", 1, edit2.getSelectionStart());
            assertEquals("candidate renderer restored selectionEnd", 4, edit2.getSelectionEnd());
        } finally {
            r1.tearDown();
            r2.tearDown();
            s1.dispose("test-finished");
            s2.dispose("test-finished");
            ac1.destroy();
            ac2.destroy();
        }
    }

    @Test
    public void atomicRollbackPreservesWidgetsStylesAndNativeViews() throws Exception {
        LakeportPluginRegistry reg = new LakeportPluginRegistry();
        AtomicInteger creates = new AtomicInteger();
        AtomicInteger updates = new AtomicInteger();
        AtomicInteger disposes = new AtomicInteger();
        AtomicBoolean failOnRevBad = new AtomicBoolean(false);
        reg.registerView("test-map", new LakeportNativeViewFactory() {
            @Override public View createView(Context context, NativeProperties props) {
                creates.incrementAndGet();
                FrameLayout v = new FrameLayout(context);
                v.setTag(props.optString("rev", ""));
                return v;
            }
            @Override public void updateView(View view, NativeProperties props) {
                updates.incrementAndGet();
                String rev = props.optString("rev", "");
                if (failOnRevBad.get() && "v2-bad".equals(rev)) {
                    throw new IllegalStateException("simulated native-view update failure");
                }
                view.setTag(rev);
            }
            @Override public void disposeView(View view) {
                disposes.incrementAndGet();
            }
        });

        LakeportSession session = new LakeportSession(new Lp2Client(), new Wire2.Epoch(75, 1, 1), (r, d) -> {}, rev -> true, reg);
        HmrA11yFixture.createInput(session, 1, "keep", "edit-keep", true);
        HmrA11yFixture.createNativeView(session, 2, "test-map", "rev", "v1-a");
        HmrA11yFixture.createNativeView(session, 3, "test-map", "rev", "v1-b");
        LakeportAndroidRenderer r = new LakeportAndroidRenderer(
                RuntimeEnvironment.getApplication(), session, css("visible"),
                new ViewportContext(320, 240, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                },
                reg);
        try {
            r.hydrate();
            layout(r.view(), 320, 240);
            EditText edit = node(r, 1).edit;
            View nativeViewA = node(r, 2).nativeView;
            View nativeViewB = node(r, 3).nativeView;
            assertNotNull(edit);
            assertNotNull(nativeViewA);
            assertNotNull(nativeViewB);
            assertEquals("v1-a", nativeViewA.getTag());
            assertEquals("v1-b", nativeViewB.getTag());
            assertEquals(2, creates.get());
            assertEquals(0, disposes.get());
            edit.requestFocus();
            edit.setSelection(1, 3);

            // 1. Invalid .lpcss bytes must throw BuildException and leave widgets/styles/native views intact.
            byte[] corruptCss = "NOT_VALID_LPCSS".getBytes(StandardCharsets.UTF_8);
            try {
                r.updateStylesheet(corruptCss);
                fail("expected BuildException on corrupt stylesheet");
            } catch (NativeStyleFrame.BuildException expected) {
                // expected
            }
            assertSame("EditText instance preserved after rejected CSS", edit, node(r, 1).edit);
            assertEquals("keep", edit.getText().toString());
            assertEquals(1, edit.getSelectionStart());
            assertEquals(3, edit.getSelectionEnd());
            assertSame("native view A preserved after rejected CSS", nativeViewA, node(r, 2).nativeView);
            assertSame("native view B preserved after rejected CSS", nativeViewB, node(r, 3).nativeView);
            assertEquals(0, disposes.get());

            // 2. CSS-only valid restyle preserves native views without recreating or disposing them.
            r.updateStylesheet(css("restyle"));
            layout(r.view(), 320, 240);
            assertSame("EditText preserved across CSS restyle", edit, node(r, 1).edit);
            assertSame("native view A preserved across CSS restyle", nativeViewA, node(r, 2).nativeView);
            assertSame("native view B preserved across CSS restyle", nativeViewB, node(r, 3).nativeView);
            assertEquals(2, creates.get());
            assertEquals(0, disposes.get());

            // 3. Mid-relayout native-view updateView failure on view B AFTER view A was mutated
            // must roll back BOTH view A's Android View properties and view B atomically.
            failOnRevBad.set(true);
            HmrA11yFixture.updateNativeView(session, 2, "test-map", "rev", "v2-mutated-a");
            HmrA11yFixture.updateNativeView(session, 3, "test-map", "rev", "v2-bad");
            try {
                r.relayout();
                fail("expected simulated updateView failure");
            } catch (IllegalStateException expected) {
                assertTrue(expected.getMessage().contains("simulated native-view update failure"));
            }
            assertSame("EditText preserved after mid-relayout rollback", edit, node(r, 1).edit);
            assertEquals("keep", edit.getText().toString());
            assertSame("native view A instance preserved after rollback", nativeViewA, node(r, 2).nativeView);
            assertSame("native view B instance preserved after rollback", nativeViewB, node(r, 3).nativeView);
            assertEquals("native view A props reverted on Android View after rollback", "v1-a", nativeViewA.getTag());
            assertEquals("native view B props preserved after rollback", "v1-b", nativeViewB.getTag());
            assertEquals("existing native views must not be disposed on rollback", 0, disposes.get());

            // 4. Subsequent relayout recovers cleanly once factory stops throwing.
            failOnRevBad.set(false);
            HmrA11yFixture.updateNativeView(session, 2, "test-map", "rev", "v2-ok-a");
            HmrA11yFixture.updateNativeView(session, 3, "test-map", "rev", "v2-ok-b");
            r.relayout();
            assertSame(nativeViewA, node(r, 2).nativeView);
            assertSame(nativeViewB, node(r, 3).nativeView);
            assertEquals("v2-ok-a", nativeViewA.getTag());
            assertEquals("v2-ok-b", nativeViewB.getTag());
            assertEquals(0, disposes.get());
        } finally {
            r.tearDown();
            session.dispose("test-finished");
            assertEquals("native views disposed exactly once on tearDown", 2, disposes.get());
        }
    }

    @Test
    public void staleGenerationCallbacksNeverAdmit() throws Exception {
        LakeportSession session = new LakeportSession(new Lp2Client(), new Wire2.Epoch(76, 1, 1), (r, d) -> {}, rev -> true);
        HmrA11yFixture.createInput(session, 1, "initial", "stale-input", true);
        List<String> hostFailures = new ArrayList<>();
        LakeportAndroidRenderer r = new LakeportAndroidRenderer(
                RuntimeEnvironment.getApplication(), session, css("visible"),
                new ViewportContext(320, 240, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { hostFailures.add(m); }
                    public void documentBackground(int argb) {}
                });
        try {
            r.hydrate();
            layout(r.view(), 320, 240);
            EditText edit = node(r, 1).edit;
            long relayoutsBefore = r.relayouts;

            // Retire the session (simulating HMR cutover) while stale views/callbacks fire.
            session.dispose("hmr-superseded");
            assertTrue(session.isRetired());

            // Stale committed/changed/EditText callbacks must be ignored without mutating or failing.
            r.committed(session, null);
            r.changed(session);
            edit.setText("late-user-input");
            edit.performClick();

            assertEquals("retired session must not admit new relayouts", relayoutsBefore, r.relayouts);
            assertTrue("no host failures from stale callbacks: " + hostFailures, hostFailures.isEmpty());

            // Calling after tearDown must likewise be a clean no-op.
            r.tearDown();
            r.committed(session, null);
            r.changed(session);
            assertEquals(relayoutsBefore, r.relayouts);
            assertTrue("no host failures after tearDown: " + hostFailures, hostFailures.isEmpty());
        } finally {
            r.tearDown();
            session.dispose("test-finished");
        }
    }

    static NativeStyleFrame.Frame frame(LakeportAndroidRenderer r) throws Exception {
        Field f = LakeportAndroidRenderer.class.getDeclaredField("frame");
        f.setAccessible(true);
        return (NativeStyleFrame.Frame) f.get(r);
    }

    @Test
    public void styledInputValidationErrorFlowHitTestFocusAndScrollClip() throws Exception {
        // 1. Flow layout: explicit height:44px input + next input in flex column (gap:8px).
        LakeportSession session = new LakeportSession(new Lp2Client(), new Wire2.Epoch(77, 1, 1), (r, d) -> {}, rev -> true);
        HmrA11yFixture.createStyledInputForm(session, 1, "form", 2, null, 3);
        ActivityController<Activity> ac = Robolectric.buildActivity(Activity.class).setup();
        LakeportAndroidRenderer r = new LakeportAndroidRenderer(
                ac.get(), session, css("input-error-flow"),
                new ViewportContext(320, 400, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                });
        try {
            ac.get().setContentView(r.view());
            r.hydrate();
            layout(r.view(), 320, 400);

            LakeportAndroidRenderer.NodeView v1 = node(r, 2);
            LakeportAndroidRenderer.NodeView v2 = node(r, 3);
            assertNotNull(v1);
            assertNotNull(v2);
            assertEquals("no initial error height", 0.0, v1.el.error_height, 0.01);
            assertEquals("initial error TextView hidden", View.GONE, v1.error.getVisibility());
            assertEquals("initial control height preserved at 44px", 44, v1.edit.getHeight());
            assertEquals("initial outer height equals 44px", 44, v1.outer.getHeight());
            int initialV2Top = v2.outer.getTop();
            assertEquals("initial second input below first + 8px gap", 52, initialV2Top);

            // 2. Show wrapped multi-line styled validation error.
            String wrappedError = "Please enter a valid email address before submitting this form";
            HmrA11yFixture.setInputError(session, 2, "alice", "email", wrappedError);
            r.relayout();
            layout(r.view(), 320, 400);

            double errH = v1.el.error_height;
            assertTrue("validation error reserves positive flow height: " + errH, errH > 16.0);
            assertEquals("error TextView visible", View.VISIBLE, v1.error.getVisibility());
            assertEquals("error TextView text synced", wrappedError, v1.error.getText().toString());
            assertEquals("error TextView top gap aligned to 3px", 3, v1.error.getPaddingTop());
            assertEquals("error TextView font size is 0.8125 * 16px", 13.0f, v1.error.getTextSize(), 0.05f);
            android.graphics.Paint.FontMetrics efm = v1.error.getPaint().getFontMetrics();
            float expectedExtra = 13.0f * 1.3f - (efm.descent - efm.ascent);
            assertEquals("error TextView wrapped line-height multiplier is 1.0", 1.0f, v1.error.getLineSpacingMultiplier(), 0.001f);
            assertEquals("error TextView wrapped line-height matches 1.3x", expectedExtra, v1.error.getLineSpacingExtra(), 0.05f);

            int errPx = (int) Math.round(errH);
            assertEquals("CSS control box height NOT shrunk when error shown", 44, v1.edit.getHeight());
            assertEquals("InputBox total height equals field + error", 44 + errPx, v1.outer.getHeight());
            assertEquals("error TextView placed immediately below control box", 44, v1.error.getTop());
            assertEquals("error TextView bottom matches outer bottom", v1.outer.getHeight(), v1.error.getBottom());
            assertTrue("second input pushed down with zero overlap (v2.top=" + v2.outer.getTop() + " v1.bottom=" + v1.outer.getBottom() + ")",
                    v2.outer.getTop() >= v1.outer.getBottom() + 7);

            // 3. Shared C hit-test excludes error band; Android touch in error band does not focus edit1; next input focus works.
            NativeStyleFrame.Frame f = frame(r);
            float cx = (float) (v1.el.abs_x + 20.0);
            float fieldY = (float) (v1.el.abs_y + 22.0);
            float errorBandY = (float) (v1.el.abs_y + 44.0 + errH * 0.5);
            float nextInputY = (float) (v2.el.abs_y + 22.0);
            assertEquals("C hit-test inside control box hits input 1", 2L, f.hit(cx, fieldY, true));
            assertNotEquals("C hit-test in error band excludes input 1 (interactive)", 2L, f.hit(cx, errorBandY, true));
            assertNotEquals("C hit-test in error band excludes input 1 (all)", 2L, f.hit(cx, errorBandY, false));
            assertEquals("C hit-test inside next input hits input 2", 3L, f.hit(cx, nextInputY, true));

            assertFalse("error TextView is not clickable", v1.error.isClickable());
            assertFalse("error TextView is not focusable", v1.error.isFocusable());
            assertFalse("InputBox outer is not clickable", v1.outer.isClickable());
            android.view.MotionEvent errDown = android.view.MotionEvent.obtain(0, 0, android.view.MotionEvent.ACTION_DOWN, 20f, 44f + (errPx * 0.5f), 0);
            try {
                assertFalse("touch in error band does not consume on InputBox", v1.outer.dispatchTouchEvent(errDown));
            } finally {
                errDown.recycle();
            }
            assertTrue("next input acquires focus cleanly", v2.edit.requestFocus());
            assertTrue("next input holds focus", v2.edit.hasFocus());
            assertFalse("first input does not steal focus", v1.edit.hasFocus());

            // 4. Clear validation error: collapses flow height back cleanly.
            HmrA11yFixture.setInputError(session, 2, "alice", "email", null);
            r.relayout();
            layout(r.view(), 320, 400);
            assertEquals("cleared error height returns to 0", 0.0, v1.el.error_height, 0.01);
            assertEquals("cleared error TextView returns to GONE", View.GONE, v1.error.getVisibility());
            assertEquals("cleared control height stays 44px", 44, v1.edit.getHeight());
            assertEquals("cleared outer height returns to 44px", 44, v1.outer.getHeight());
            assertEquals("next input returns to original top", initialV2Top, v2.outer.getTop());
        } finally {
            r.tearDown();
            session.dispose("test-finished");
            ac.destroy();
        }

        // 5. Scroll container clipping: fixed 90px overflow-y:auto container clips overflowing error + second input.
        LakeportSession scrollSession = new LakeportSession(new Lp2Client(), new Wire2.Epoch(78, 1, 1), (r2, d) -> {}, rev -> true);
        HmrA11yFixture.createStyledInputForm(scrollSession, 1, "scroll-form", 2,
                "Long wrapped validation error inside bounded scroll container to verify vertical overflow and clipping", 3);
        ActivityController<Activity> acScroll = Robolectric.buildActivity(Activity.class).setup();
        LakeportAndroidRenderer rScroll = new LakeportAndroidRenderer(
                acScroll.get(), scrollSession, css("input-error-flow"),
                new ViewportContext(320, 400, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                });
        try {
            acScroll.get().setContentView(rScroll.view());
            rScroll.hydrate();
            layout(rScroll.view(), 320, 400);

            LakeportAndroidRenderer.NodeView sc = node(rScroll, 1);
            LakeportAndroidRenderer.NodeView sv1 = node(rScroll, 2);
            LakeportAndroidRenderer.NodeView sv2 = node(rScroll, 3);
            assertNotNull(sc);
            assertTrue("scroll container enables clip_y", sc.el.paint_facts.clip_y);
            assertTrue("scroll container enables user_scroll_y", sc.el.paint_facts.user_scroll_y);
            assertEquals("scroll container viewport height clamped to 90px", 90, sc.outer.getHeight());
            assertTrue("scroll_height includes input1 + wrapped error + gap + input2 (> 110px): " + sc.el.scroll_height,
                    sc.el.scroll_height > 110.0);
            assertEquals("input1 control box still 44px inside scroll container", 44, sv1.edit.getHeight());
            assertNotNull("scroll container creates vertical ScrollView wrapper", sc.vs);
            assertEquals("ScrollView wrapper viewport height clamped to 90px", 90, sc.vs.getHeight());
            assertTrue("input2 overflows below 90px clip viewport", sv2.outer.getBottom() > sc.vs.getHeight());
            // Draw into a 220x180 bitmap and verify overflowClip prevents pixels from leaking below y=90.
            android.graphics.Bitmap clipBmp = android.graphics.Bitmap.createBitmap(220, 180, android.graphics.Bitmap.Config.ARGB_8888);
            clipBmp.eraseColor(0x00000000);
            android.graphics.Canvas clipCanvas = new android.graphics.Canvas(clipBmp);
            sc.vs.draw(clipCanvas);
            boolean leakedBelowClip = false;
            for (int y = 92; y < 170 && !leakedBelowClip; y += 2) {
                for (int x = 2; x < 190; x += 4) {
                    if (clipBmp.getPixel(x, y) != 0) { leakedBelowClip = true; break; }
                }
            }
            clipBmp.recycle();
            assertFalse("FrameScrollView overflowClip must not draw overflowing input2 below 90px clip", leakedBelowClip);
            // Native C hit-test below the 90px scroll clip must NOT hit clipped input 2.
            NativeStyleFrame.Frame sf = frame(rScroll);
            float clippedY = (float) (sc.el.abs_y + 100.0);
            assertNotEquals("C hit-test outside scroll container clip excludes clipped input 2", 3L,
                    sf.hit((float) (sv2.el.abs_x + 20.0), clippedY, true));
            // Scrolling down brings input 2 into the 90px viewport and updates scroll_offset_y.
            sc.vs.scrollTo(0, 50);
            rScroll.relayout();
            layout(rScroll.view(), 320, 400);
            assertEquals("vertical scroll offset propagated to native layout", 50.0, node(rScroll, 1).el.scroll_offset_y, 0.5);
        } finally {
            rScroll.tearDown();
            scrollSession.dispose("test-finished");
            acScroll.destroy();
        }
    }

    @Test
    public void linkAccessibilityAndSafeExternalUriLaunch() throws Exception {
        // 1. Unbound https:// link exposes link a11y roleDescription and launches ACTION_VIEW Intent.
        ActivityController<Activity> acHttps = Robolectric.buildActivity(Activity.class).setup();
        LakeportSession sHttps = new LakeportSession(new Lp2Client(), new Wire2.Epoch(79, 1, 1), (r, d) -> {}, rev -> true);
        HmrA11yFixture.createLink(sHttps, 1, 2, 3, "https://lakeport.dev/docs", 1, "noopener", "Read Docs", true, false);
        LakeportAndroidRenderer rHttps = new LakeportAndroidRenderer(
                acHttps.get(), sHttps, css("a11y-counter"),
                new ViewportContext(320, 480, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                });
        try {
            acHttps.get().setContentView(rHttps.view());
            rHttps.hydrate();
            layout(rHttps.view(), 320, 480);

            View linkView = node(rHttps, 2).outer;
            assertTrue("unbound https link is clickable", linkView.isClickable());
            assertTrue("unbound https link is focusable", linkView.isFocusable());

            AccessibilityNodeInfo info = linkView.createAccessibilityNodeInfo();
            try {
                CharSequence roleDesc = info.getExtras().getCharSequence("AccessibilityNodeInfo.roleDescription");
                assertEquals("native Kind.LINK exposes TalkBack roleDescription=link", "link", roleDesc == null ? null : roleDesc.toString());
                assertTrue("link a11y node is clickable", info.isClickable());
            } finally {
                info.recycle();
            }

            assertTrue("clicking unbound https link succeeds", linkView.performClick());
            Intent launched = org.robolectric.Shadows.shadowOf(acHttps.get()).getNextStartedActivity();
            assertNotNull("ACTION_VIEW intent launched for https link", launched);
            assertEquals(Intent.ACTION_VIEW, launched.getAction());
            assertEquals(Uri.parse("https://lakeport.dev/docs"), launched.getData());
        } finally {
            rHttps.tearDown();
            sHttps.dispose("test-finished");
            acHttps.destroy();
        }

        // 2. Unbound mailto: link launches ACTION_VIEW Intent.
        ActivityController<Activity> acMail = Robolectric.buildActivity(Activity.class).setup();
        LakeportSession sMail = new LakeportSession(new Lp2Client(), new Wire2.Epoch(80, 1, 1), (r, d) -> {}, rev -> true);
        HmrA11yFixture.createLink(sMail, 1, 2, 3, "mailto:team@lakeport.dev", 0, null, "Email Us", true, false);
        LakeportAndroidRenderer rMail = new LakeportAndroidRenderer(
                acMail.get(), sMail, css("a11y-counter"),
                new ViewportContext(320, 480, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                });
        try {
            acMail.get().setContentView(rMail.view());
            rMail.hydrate();
            layout(rMail.view(), 320, 480);

            View mailView = node(rMail, 2).outer;
            assertTrue("unbound mailto link is clickable", mailView.isClickable());
            assertTrue("clicking unbound mailto link succeeds", mailView.performClick());
            Intent launched = org.robolectric.Shadows.shadowOf(acMail.get()).getNextStartedActivity();
            assertNotNull("ACTION_VIEW intent launched for mailto link", launched);
            assertEquals(Intent.ACTION_VIEW, launched.getAction());
            assertEquals(Uri.parse("mailto:team@lakeport.dev"), launched.getData());
        } finally {
            rMail.tearDown();
            sMail.dispose("test-finished");
            acMail.destroy();
        }

        // 3. Unsafe scheme (javascript:) MUST NOT become clickable or launch an Intent.
        ActivityController<Activity> acUnsafe = Robolectric.buildActivity(Activity.class).setup();
        LakeportSession sUnsafe = new LakeportSession(new Lp2Client(), new Wire2.Epoch(81, 1, 1), (r, d) -> {}, rev -> true);
        HmrA11yFixture.createLink(sUnsafe, 1, 2, 3, "javascript:alert(1)", 0, null, "Bad Link", true, false);
        LakeportAndroidRenderer rUnsafe = new LakeportAndroidRenderer(
                acUnsafe.get(), sUnsafe, css("a11y-counter"),
                new ViewportContext(320, 480, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                });
        try {
            acUnsafe.get().setContentView(rUnsafe.view());
            rUnsafe.hydrate();
            layout(rUnsafe.view(), 320, 480);

            View badView = node(rUnsafe, 2).outer;
            assertFalse("unsafe javascript: link must not be clickable", badView.isClickable());
            badView.performClick();
            assertNull("unsafe javascript: link must never start an Activity",
                    org.robolectric.Shadows.shadowOf(acUnsafe.get()).getNextStartedActivity());
        } finally {
            rUnsafe.tearDown();
            sUnsafe.dispose("test-finished");
            acUnsafe.destroy();
        }

        // 4. Bound link (with click event binding) stays owned by Lean session and does NOT launch external Intent.
        ActivityController<Activity> acBound = Robolectric.buildActivity(Activity.class).setup();
        LakeportSession sBound = new LakeportSession(new Lp2Client(), new Wire2.Epoch(82, 1, 1), (r, d) -> {}, rev -> true);
        HmrA11yFixture.createLink(sBound, 1, 2, 3, "https://lakeport.dev/internal", 0, null, "Bound Link", true, true);
        List<String> boundHostFailures = new ArrayList<>();
        LakeportAndroidRenderer rBound = new LakeportAndroidRenderer(
                acBound.get(), sBound, css("a11y-counter"),
                new ViewportContext(320, 480, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { boundHostFailures.add(m); }
                    public void documentBackground(int argb) {}
                });
        try {
            acBound.get().setContentView(rBound.view());
            rBound.hydrate();
            layout(rBound.view(), 320, 480);

            View boundView = node(rBound, 2).outer;
            assertTrue("bound link is clickable", boundView.isClickable());
            boundView.performClick();
            assertTrue("bound link click routes to Lean session dispatch",
                    boundHostFailures.stream().anyMatch(m -> m.contains("dispatch:LP2_E_NOT_READY")));
            assertNull("bound link must not bypass session with external ACTION_VIEW intent",
                    org.robolectric.Shadows.shadowOf(acBound.get()).getNextStartedActivity());
        } finally {
            rBound.tearDown();
            sBound.dispose("test-finished");
            acBound.destroy();
        }
    }

    @Test
    public void activityTitleSynchronizesFromRouterMetadataAndFallsBack() throws Exception {
        ActivityController<Activity> ac = Robolectric.buildActivity(Activity.class).setup();
        ac.get().setTitle("Default App");
        LakeportSession session = new LakeportSession(new Lp2Client(), new Wire2.Epoch(83, 1, 1), (r, d) -> {}, rev -> true);
        HmrA11yFixture.createRouterRoot(session, 1, "/inbox", false, "Inbox — Lakeport");
        List<String> reportedTitles = new ArrayList<>();
        LakeportAndroidRenderer r = new LakeportAndroidRenderer(
                ac.get(), session, css("a11y-counter"),
                new ViewportContext(320, 480, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                    @Override public void onTitleChanged(String title) {
                        reportedTitles.add(title);
                        ac.get().setTitle(title != null && !title.isEmpty() ? title : "Default App");
                    }
                });
        try {
            ac.get().setContentView(r.view());
            r.hydrate();
            layout(r.view(), 320, 480);
            assertEquals("Inbox — Lakeport", r.currentTitle());
            assertEquals("Inbox — Lakeport", ac.get().getTitle().toString());
            assertEquals(List.of("Inbox — Lakeport"), reportedTitles);

            // Redundant relayout with unchanged title does not spam onTitleChanged.
            r.relayout();
            assertEquals(1, reportedTitles.size());

            // Route update changes Activity title.
            HmrA11yFixture.updateRouterRoot(session, 1, "/settings", true, "Settings — Lakeport");
            r.relayout();
            assertEquals("Settings — Lakeport", r.currentTitle());
            assertEquals("Settings — Lakeport", ac.get().getTitle().toString());
            assertEquals(List.of("Inbox — Lakeport", "Settings — Lakeport"), reportedTitles);

            // Clearing route title falls back to configured default title.
            HmrA11yFixture.updateRouterRoot(session, 1, "/", false, null);
            r.relayout();
            assertNull(r.currentTitle());
            assertEquals("Default App", ac.get().getTitle().toString());
            assertEquals(3, reportedTitles.size());
            assertNull(reportedTitles.get(2));
        } finally {
            r.tearDown();
            session.dispose("test-finished");
            ac.destroy();
        }
    }

    @Test
    public void hmrClientEditTextComposingHelperMatchesInputConnection() throws Exception {
        ActivityController<Activity> ac = Robolectric.buildActivity(Activity.class).setup();
        EditText edit = new EditText(ac.get());
        ac.get().setContentView(edit);
        assertTrue(edit.requestFocus());
        assertFalse("idle EditText is not composing", HmrClient.isEditTextComposing(edit));

        InputConnection ic = edit.onCreateInputConnection(new EditorInfo());
        assertNotNull(ic);
        ic.setComposingText("kanji", 1);
        assertTrue("active composing span detected by HmrClient.isEditTextComposing", HmrClient.isEditTextComposing(edit));

        ic.finishComposingText();
        assertFalse("finished composing span clears HmrClient.isEditTextComposing", HmrClient.isEditTextComposing(edit));
        ac.destroy();
    }

    @Test
    public void testIdMapsToResourceIdNeverContentDescAndDeduplicatesScrollWrappers() throws Exception {
        // Also execute TestIdA11yTest under Robolectric's real AccessibilityNodeInfo implementation.
        TestIdA11yTest.main(new String[]{"--require-node-info"});

        ActivityController<Activity> ac = Robolectric.buildActivity(Activity.class).setup();
        String pkg = ac.get().getPackageName();
        LakeportSession session = new LakeportSession(new Lp2Client(), new Wire2.Epoch(84, 1, 1), (r, d) -> {}, rev -> true);
        HmrA11yFixture.createTestIdProbeTree(session);
        LakeportAndroidRenderer r = new LakeportAndroidRenderer(
                ac.get(), session, css("scroll-visible"),
                new ViewportContext(320, 480, 1, false),
                new LakeportAndroidRenderer.Host() {
                    public void failed(String m) { throw new AssertionError(m); }
                    public void documentBackground(int argb) {}
                });
        try {
            ac.get().setContentView(r.view());
            r.hydrate();
            layout(r.view(), 320, 480);

            // 1. Unlabelled h2 with data-testid="mobile-home-title".
            View h2View = node(r, 2).outer;
            assertEquals("mobile-home-title", h2View.getTag(LakeportAndroidRenderer.TAG_TEST_ID));
            assertNull("unlabelled h2 view contentDescription must be null", h2View.getContentDescription());
            AccessibilityNodeInfo h2Info = h2View.createAccessibilityNodeInfo();
            try {
                assertEquals(pkg + ":id/mobile-home-title", h2Info.getViewIdResourceName());
                assertNull("h2 testid must not leak to contentDescription", h2Info.getContentDescription());
            } finally {
                h2Info.recycle();
            }

            // 2. Footer with role="navigation", aria-label="Main tabs", data-testid="mobile-tab-bar".
            View footerView = node(r, 6).outer;
            assertEquals("mobile-tab-bar", footerView.getTag(LakeportAndroidRenderer.TAG_TEST_ID));
            assertEquals("Main tabs", String.valueOf(footerView.getContentDescription()));
            AccessibilityNodeInfo footerInfo = footerView.createAccessibilityNodeInfo();
            try {
                assertEquals(pkg + ":id/mobile-tab-bar", footerInfo.getViewIdResourceName());
                assertEquals("Main tabs", String.valueOf(footerInfo.getContentDescription()));
                assertNotEquals("mobile-tab-bar", String.valueOf(footerInfo.getContentDescription()));
            } finally {
                footerInfo.recycle();
            }

            // 3. Text node with aria-label + data-testid clears contentDescription when aria-label is removed.
            View textView = node(r, 7).outer;
            assertEquals("Unread badge", String.valueOf(textView.getContentDescription()));
            HmrA11yFixture.clearTextAriaLabel(session, 7, "Badge", "badge-text");
            r.relayout();
            assertNull("removed aria-label on text node must clear contentDescription", textView.getContentDescription());
            AccessibilityNodeInfo textInfo = textView.createAccessibilityNodeInfo();
            try {
                assertEquals(pkg + ":id/badge-text", textInfo.getViewIdResourceName());
                assertNull("text node testid must not leak to contentDescription", textInfo.getContentDescription());
            } finally {
                textInfo.recycle();
            }

            // 4. Scroll wrapper transition moves resource-id to outer ScrollView and clears inner FrameBox.
            r.updateStylesheet(css("scroll-dual"));
            layout(r.view(), 320, 480);
            LakeportAndroidRenderer.NodeView cardNode = node(r, 4);
            assertNotNull("card wrapped in ScrollView", cardNode.vs);
            assertSame("outer is ScrollView", cardNode.vs, cardNode.outer);
            assertEquals("mobile-capability-1", cardNode.outer.getTag(LakeportAndroidRenderer.TAG_TEST_ID));
            assertNull("inner FrameBox tag cleared", cardNode.box.getTag(LakeportAndroidRenderer.TAG_TEST_ID));
            assertEquals("inner FrameBox hidden from a11y (children remain accessible)",
                    View.IMPORTANT_FOR_ACCESSIBILITY_NO, cardNode.box.getImportantForAccessibility());
            AccessibilityNodeInfo outerInfo = cardNode.outer.createAccessibilityNodeInfo();
            AccessibilityNodeInfo innerInfo = cardNode.box.createAccessibilityNodeInfo();
            try {
                assertEquals(pkg + ":id/mobile-capability-1", outerInfo.getViewIdResourceName());
                assertNull("scroll wrapper contentDescription remains null", outerInfo.getContentDescription());
                assertNull("inner FrameBox must not duplicate resource-id", innerInfo.getViewIdResourceName());
            } finally {
                outerInfo.recycle();
                innerInfo.recycle();
            }

            // 5. Unwrapping scroll container restores resource-id on FrameBox without losing delegate.
            r.updateStylesheet(css("scroll-visible"));
            layout(r.view(), 320, 480);
            assertSame("outer returned to FrameBox", cardNode.box, cardNode.outer);
            assertEquals("mobile-capability-1", cardNode.box.getTag(LakeportAndroidRenderer.TAG_TEST_ID));
            AccessibilityNodeInfo unwrappedInfo = cardNode.box.createAccessibilityNodeInfo();
            try {
                assertEquals(pkg + ":id/mobile-capability-1", unwrappedInfo.getViewIdResourceName());
                assertNull("unwrapped card contentDescription remains null", unwrappedInfo.getContentDescription());
            } finally {
                unwrappedInfo.recycle();
            }
        } finally {
            r.tearDown();
            session.dispose("test-finished");
            ac.destroy();
        }
    }
}
