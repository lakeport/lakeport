package android.view.accessibility;

import android.os.Bundle;
import java.util.ArrayList;
import java.util.List;

/**
 * Minimal pure-JVM test stub for {@link AccessibilityNodeInfo} used only by
 * {@code TestIdA11yTest --require-node-info} under {@code run-host-tests.sh}
 * so {@code LakeportAndroidRenderer.populateA11yInfo} executes without android.jar's "Stub!" throw.
 */
public class AccessibilityNodeInfo {
    public static final class AccessibilityAction {
        public static final AccessibilityAction ACTION_EXPAND = new AccessibilityAction(0x00040000, null);
        public static final AccessibilityAction ACTION_COLLAPSE = new AccessibilityAction(0x00080000, null);
        private final int id;
        private final CharSequence label;
        public AccessibilityAction(int actionId, CharSequence label) {
            this.id = actionId;
            this.label = label;
        }
        public int getId() { return id; }
        public CharSequence getLabel() { return label; }
    }

    private String viewIdResourceName;
    private CharSequence className;
    private CharSequence contentDescription;
    private CharSequence stateDescription;
    private CharSequence paneTitle;
    private CharSequence error;
    private CharSequence hintText;
    private boolean heading;
    private boolean enabled = true;
    private boolean selected;
    private boolean checkable;
    private boolean checked;
    private boolean contentInvalid;
    private final List<AccessibilityAction> actions = new ArrayList<>();
    private Bundle extras;

    public static AccessibilityNodeInfo obtain() { return new AccessibilityNodeInfo(); }

    public void setViewIdResourceName(String viewIdResName) { this.viewIdResourceName = viewIdResName; }
    public String getViewIdResourceName() { return viewIdResourceName; }

    public void setClassName(CharSequence className) { this.className = className; }
    public CharSequence getClassName() { return className; }

    public void setContentDescription(CharSequence contentDescription) { this.contentDescription = contentDescription; }
    public CharSequence getContentDescription() { return contentDescription; }

    public void setStateDescription(CharSequence stateDescription) { this.stateDescription = stateDescription; }
    public CharSequence getStateDescription() { return stateDescription; }

    public void setPaneTitle(CharSequence paneTitle) { this.paneTitle = paneTitle; }
    public CharSequence getPaneTitle() { return paneTitle; }

    public void setHeading(boolean isHeading) { this.heading = isHeading; }
    public boolean isHeading() { return heading; }

    public void setEnabled(boolean enabled) { this.enabled = enabled; }
    public boolean isEnabled() { return enabled; }

    public void setSelected(boolean selected) { this.selected = selected; }
    public boolean isSelected() { return selected; }

    public void setCheckable(boolean checkable) { this.checkable = checkable; }
    public boolean isCheckable() { return checkable; }

    public void setChecked(boolean checked) { this.checked = checked; }
    public boolean isChecked() { return checked; }

    public void setContentInvalid(boolean contentInvalid) { this.contentInvalid = contentInvalid; }
    public boolean isContentInvalid() { return contentInvalid; }

    public void setError(CharSequence error) { this.error = error; }
    public CharSequence getError() { return error; }

    public void setHintText(CharSequence hintText) { this.hintText = hintText; }
    public CharSequence getHintText() { return hintText; }

    public void addAction(AccessibilityAction action) { actions.add(action); }
    public List<AccessibilityAction> getActionList() { return actions; }

    public Bundle getExtras() {
        if (extras == null) extras = new Bundle();
        return extras;
    }
}
