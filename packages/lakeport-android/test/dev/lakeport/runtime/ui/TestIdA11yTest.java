package dev.lakeport.runtime.ui;

import android.view.accessibility.AccessibilityNodeInfo;
import dev.lakeport.runtime.ViewMirror;
import java.util.Arrays;

/**
 * Renderer-level JVM test verifying `data-testid` -> `AccessibilityNodeInfo.setViewIdResourceName`
 * without altering spoken `contentDescription`, `className`, or ARIA semantics.
 */
public final class TestIdA11yTest {
    private TestIdA11yTest() {}

    private static void require(boolean cond, String msg) {
        if (!cond) throw new AssertionError("TestIdA11yTest failed: " + msg);
    }

    private static NativeDocument.Semantic makeSemantic(long id, String type, String label, Object[] content, Object[] dataAttrs, Object[] a11y) {
        ViewMirror.Node node = dev.lakeport.runtime.MirrorNodeTestHelper.create(id, type);
        node.label = label;
        node.value = "text".equals(type) ? "Welcome to Probe" : "";
        node.enabled = true;
        node.element = new Object[]{
            content,
            label,
            Boolean.TRUE,
            new Object[0],
            null,
            null,
            new Object[]{"", new Object[0], dataAttrs},
            null,
            null,
            a11y
        };
        return new NativeDocument.Semantic(node);
    }

    private static NativeDocument.Semantic makeSemantic(long id, Object[] content, Object[] dataAttrs, Object[] a11y) {
        return makeSemantic(id, "text", "", content, dataAttrs, a11y);
    }

    @SuppressWarnings("deprecation")
    private static AccessibilityNodeInfo obtainNodeInfo() {
        return AccessibilityNodeInfo.obtain();
    }

    public static void main(String[] args) {
        // 1. TAG_TEST_ID must sit in Android's valid application resource ID namespace (>= 0x02000000).
        require((LakeportAndroidRenderer.TAG_TEST_ID >>> 24) >= 2, "TAG_TEST_ID must be a valid View.setTag key");

        // 2. Resource-name formatting helper.
        require("dev.lakeport.probe:id/mobile-home-title".equals(
                LakeportAndroidRenderer.formatViewIdResourceName("dev.lakeport.probe", "mobile-home-title")),
                "qualifies bare testId with packageName:id/");
        require("custom.pkg:id/already-qualified".equals(
                LakeportAndroidRenderer.formatViewIdResourceName("dev.lakeport.probe", "custom.pkg:id/already-qualified")),
                "preserves already-qualified :id/ testId");
        require("id/no-pkg".equals(
                LakeportAndroidRenderer.formatViewIdResourceName(null, "no-pkg")),
                "falls back to id/<testId> when packageName is null");
        require(LakeportAndroidRenderer.formatViewIdResourceName("dev.lakeport.probe", "") == null,
                "empty testId yields null");

        // 3. Heading with data-testid="mobile-home-title" and NO aria-label.
        NativeDocument.Semantic heading = makeSemantic(
            1L,
            new Object[]{6L, 1L, "Welcome to Probe"},
            new Object[]{new Object[]{"testid", "mobile-home-title"}},
            null
        );
        require("mobile-home-title".equals(NativeSemantic.testId(heading)), "NativeSemantic.testId extracts testid");

        // 4. Duplicate data-testid pairs: last authored pair wins (matching C and Web).
        NativeDocument.Semantic dup = makeSemantic(
            2L,
            new Object[]{0L, 0L},
            new Object[]{new Object[]{"testid", "old-id"}, new Object[]{"testid", "new-id"}},
            null
        );
        require("new-id".equals(NativeSemantic.testId(dup)), "last duplicate testid wins");

        // 5. Button with data-testid="save-btn" and explicit aria-label="Save changes".
        Object[] btnA11y = new Object[17];
        btnA11y[1] = 10L; // AriaRole.button
        btnA11y[3] = "Save changes";
        NativeDocument.Semantic btn = makeSemantic(
            3L,
            new Object[]{1L},
            new Object[]{new Object[]{"testid", "save-btn"}},
            btnA11y
        );

        // 6. Element with empty or absent data-testid.
        NativeDocument.Semantic emptyTid = makeSemantic(
            4L,
            new Object[]{0L, 0L},
            new Object[]{new Object[]{"testid", ""}},
            null
        );
        require(NativeSemantic.testId(emptyTid) == null, "empty testid returns null");

        // 6b. Unlabelled container card with data-testid="mobile-capability-1" and NO aria-label.
        NativeDocument.Semantic card = makeSemantic(
            5L,
            "element",
            "",
            new Object[]{0L, 0L},
            new Object[]{new Object[]{"testid", "mobile-capability-1"}},
            null
        );
        require("mobile-capability-1".equals(NativeSemantic.testId(card)), "card extracts testid");
        require(NativeSemantic.a11y(card) == null, "unlabelled card has no a11y record");

        // 6c. Footer with role="navigation" (index 5) + aria-label="Main tabs" + data-testid="mobile-tab-bar".
        Object[] footerA11y = new Object[17];
        footerA11y[1] = 5L; // AriaRole.navigation
        footerA11y[3] = "Main tabs";
        NativeDocument.Semantic footer = makeSemantic(
            6L,
            "element",
            "Main tabs",
            new Object[]{0L, 2L}, // ContainerTag.footer
            new Object[]{new Object[]{"testid", "mobile-tab-bar"}},
            footerA11y
        );
        require("mobile-tab-bar".equals(NativeSemantic.testId(footer)), "footer extracts testid");
        NativeSemantic.A11y parsedFooterA11y = NativeSemantic.a11y(footer);
        require(parsedFooterA11y != null && "navigation".equals(parsedFooterA11y.role),
                "footer role=navigation");
        require("Main tabs".equals(parsedFooterA11y.ariaLabel), "footer aria-label=Main tabs");

        // 7. Execute actual LakeportAndroidRenderer.populateA11yInfo when AccessibilityNodeInfo is runnable
        //    (e.g. via JVM test stub or Android instrumentation).
        boolean ranNodeInfo = false;
        try {
            AccessibilityNodeInfo info1 = obtainNodeInfo();
            if (info1 != null) {
                LakeportAndroidRenderer.populateA11yInfo(info1, heading, false, "dev.lakeport.probe");
                require("dev.lakeport.probe:id/mobile-home-title".equals(info1.getViewIdResourceName()),
                        "heading viewIdResourceName=" + info1.getViewIdResourceName());
                require(info1.getContentDescription() == null,
                        "data-testid must NOT populate contentDescription (got " + info1.getContentDescription() + ")");

                AccessibilityNodeInfo info2 = obtainNodeInfo();
                LakeportAndroidRenderer.populateA11yInfo(info2, btn, false, "dev.lakeport.probe");
                require("dev.lakeport.probe:id/save-btn".equals(info2.getViewIdResourceName()),
                        "btn viewIdResourceName=" + info2.getViewIdResourceName());
                require("Save changes".equals(String.valueOf(info2.getContentDescription())),
                        "btn contentDescription preserved");
                require("android.widget.Button".equals(String.valueOf(info2.getClassName())),
                        "btn className preserved");

                AccessibilityNodeInfo info3 = obtainNodeInfo();
                LakeportAndroidRenderer.populateA11yInfo(info3, emptyTid, false, "dev.lakeport.probe");
                require(info3.getViewIdResourceName() == null,
                        "empty testid leaves viewIdResourceName null");

                AccessibilityNodeInfo infoCard = obtainNodeInfo();
                LakeportAndroidRenderer.populateA11yInfo(infoCard, card, false, "dev.lakeport.probe");
                require("dev.lakeport.probe:id/mobile-capability-1".equals(infoCard.getViewIdResourceName()),
                        "card viewIdResourceName=" + infoCard.getViewIdResourceName());
                require(infoCard.getContentDescription() == null,
                        "unlabelled card must have null contentDescription (got " + infoCard.getContentDescription() + ")");

                AccessibilityNodeInfo infoFooter = obtainNodeInfo();
                LakeportAndroidRenderer.populateA11yInfo(infoFooter, footer, false, "dev.lakeport.probe");
                require("dev.lakeport.probe:id/mobile-tab-bar".equals(infoFooter.getViewIdResourceName()),
                        "footer viewIdResourceName=" + infoFooter.getViewIdResourceName());
                require("Main tabs".equals(String.valueOf(infoFooter.getContentDescription())),
                        "footer contentDescription must be aria-label 'Main tabs' (got " + infoFooter.getContentDescription() + ")");
                require(!"mobile-tab-bar".equals(String.valueOf(infoFooter.getContentDescription())),
                        "footer contentDescription must never equal testid");
                require(infoFooter.getClassName() == null,
                        "role=navigation does not coerce footer className to Button (got " + infoFooter.getClassName() + ")");
                ranNodeInfo = true;
            }
        } catch (RuntimeException stubEx) {
            if (!"Stub!".equals(stubEx.getMessage())) throw stubEx;
        }

        if (!ranNodeInfo && Arrays.asList(args).contains("--require-node-info")) {
            throw new AssertionError("Expected runnable AccessibilityNodeInfo for --require-node-info");
        }
        System.out.println("PASS [android] TestIdA11yTest (populateA11yInfo=" + (ranNodeInfo ? "verified" : "stub-skipped") + ")");
    }
}
