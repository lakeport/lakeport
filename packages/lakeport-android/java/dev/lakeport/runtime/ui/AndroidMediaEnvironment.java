package dev.lakeport.runtime.ui;

import android.content.Context;
import android.content.res.Configuration;
import android.hardware.input.InputManager;
import android.provider.Settings;
import android.view.InputDevice;
import dev.lakeport.runtime.css.ViewportContext;

/** OS snapshot. Mouse/touchpad wins primary input; all attached pointer classes remain in any-pointer. */
final class AndroidMediaEnvironment {
    private AndroidMediaEnvironment() {}
    static ViewportContext snapshot(Context context) {
        Configuration c = context.getResources().getConfiguration();
        boolean coarse = false, fine = false;
        InputManager manager = (InputManager) context.getSystemService(Context.INPUT_SERVICE);
        if (manager != null) for (int id : manager.getInputDeviceIds()) {
            InputDevice device = manager.getInputDevice(id);
            if (device == null || device.isVirtual()) continue;
            fine |= device.supportsSource(InputDevice.SOURCE_MOUSE) || device.supportsSource(InputDevice.SOURCE_TOUCHPAD);
            coarse |= device.supportsSource(InputDevice.SOURCE_TOUCHSCREEN);
        }
        coarse |= c.touchscreen != Configuration.TOUCHSCREEN_NOTOUCH && c.touchscreen != Configuration.TOUCHSCREEN_UNDEFINED;
        boolean reduce = Settings.Global.getFloat(context.getContentResolver(), Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f;
        return new ViewportContext(c.screenWidthDp, c.screenHeightDp, context.getResources().getDisplayMetrics().density,
                (c.uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES, c.fontScale,
                false, reduce, fine, fine ? 2 : coarse ? 1 : 0, fine, (coarse ? 1 : 0) | (fine ? 2 : 0));
    }
}
