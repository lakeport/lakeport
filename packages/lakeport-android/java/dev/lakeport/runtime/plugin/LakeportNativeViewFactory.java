package dev.lakeport.runtime.plugin;

import android.content.Context;
import android.view.View;

/**
 * Factory for mounting and updating wrapped native {@link View} instances inside {@code <native-view>}.
 */
public interface LakeportNativeViewFactory {
    View createView(Context context, NativeProperties props);

    void updateView(View view, NativeProperties props);

    /** Called once when this native instance is released, never for a layout reparent. */
    default void disposeView(View view) {}
}
