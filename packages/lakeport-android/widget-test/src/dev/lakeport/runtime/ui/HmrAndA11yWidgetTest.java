package dev.lakeport.runtime.ui;

import android.app.Activity;
import android.content.Context;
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

            // Finish composition while text still diverges from committed "hello" -> pending draft deferral.
            ic.finishComposingText();
            assertFalse("composition ended", r1.hasActiveComposition());
            assertTrue("uncommitted native draft still defers HMR", r1.hasPendingInputDraft());
            assertTrue("combined deferral stays active for pending draft", r1.hasActiveInputDeferral());

            // Once canonical committed value matches native EditText, deferral clears.
            String committedNow = edit1.getText().toString();
            HmrA11yFixture.setInputCommittedValue(s1, 1, committedNow, "draft-input");
            r1.relayout();
            assertFalse("pending draft clears once committed matches", r1.hasPendingInputDraft());
            assertFalse("combined deferral clears", r1.hasActiveInputDeferral());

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
        AtomicBoolean failNextUpdate = new AtomicBoolean(false);
        reg.registerView("test-map", new LakeportNativeViewFactory() {
            @Override public View createView(Context context, NativeProperties props) {
                creates.incrementAndGet();
                FrameLayout v = new FrameLayout(context);
                v.setTag(props.optString("rev", ""));
                return v;
            }
            @Override public void updateView(View view, NativeProperties props) {
                updates.incrementAndGet();
                if (failNextUpdate.get()) throw new IllegalStateException("simulated native-view update failure");
                view.setTag(props.optString("rev", ""));
            }
            @Override public void disposeView(View view) {
                disposes.incrementAndGet();
            }
        });

        LakeportSession session = new LakeportSession(new Lp2Client(), new Wire2.Epoch(75, 1, 1), (r, d) -> {}, rev -> true, reg);
        HmrA11yFixture.createInput(session, 1, "keep", "edit-keep", true);
        HmrA11yFixture.createNativeView(session, 2, "test-map", "rev", "v1");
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
            View nativeView = node(r, 2).nativeView;
            assertNotNull(edit);
            assertNotNull(nativeView);
            assertEquals("v1", nativeView.getTag());
            assertEquals(1, creates.get());
            assertEquals(0, disposes.get());
            edit.requestFocus();
            edit.setSelection(1, 3);

            // 1. Invalid .lpcss bytes must throw BuildException and leave widgets/styles/native view intact.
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
            assertSame("native view preserved after rejected CSS", nativeView, node(r, 2).nativeView);
            assertEquals(0, disposes.get());

            // 2. CSS-only valid restyle preserves native view without recreating or disposing it.
            r.updateStylesheet(css("restyle"));
            layout(r.view(), 320, 240);
            assertSame("EditText preserved across CSS restyle", edit, node(r, 1).edit);
            assertSame("native view preserved across CSS restyle", nativeView, node(r, 2).nativeView);
            assertEquals(1, creates.get());
            assertEquals(0, disposes.get());

            // 3. Mid-relayout native-view updateView failure rolls back atomically.
            failNextUpdate.set(true);
            HmrA11yFixture.updateNativeView(session, 2, "test-map", "rev", "v2-bad");
            try {
                r.relayout();
                fail("expected simulated updateView failure");
            } catch (IllegalStateException expected) {
                assertTrue(expected.getMessage().contains("simulated native-view update failure"));
            }
            assertSame("EditText preserved after mid-relayout rollback", edit, node(r, 1).edit);
            assertEquals("keep", edit.getText().toString());
            assertSame("native view instance preserved after rollback", nativeView, node(r, 2).nativeView);
            assertEquals("v1", nativeView.getTag());
            assertEquals("existing native view must not be disposed on rollback", 0, disposes.get());

            // 4. Subsequent relayout recovers cleanly once factory stops throwing.
            failNextUpdate.set(false);
            HmrA11yFixture.updateNativeView(session, 2, "test-map", "rev", "v2-ok");
            r.relayout();
            assertSame(nativeView, node(r, 2).nativeView);
            assertEquals("v2-ok", nativeView.getTag());
            assertEquals(0, disposes.get());
        } finally {
            r.tearDown();
            session.dispose("test-finished");
            assertEquals("native view disposed exactly once on tearDown", 1, disposes.get());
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
}
