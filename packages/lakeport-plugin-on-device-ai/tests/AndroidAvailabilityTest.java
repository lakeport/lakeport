import dev.lakeport.plugins.ai.OnDeviceAiPlugin;
import dev.lakeport.runtime.plugin.*;

public final class AndroidAvailabilityTest {
    public static void main(String[] args) {
        OnDeviceAiPlugin plugin = new OnDeviceAiPlugin();
        final int[] calls = {0};
        plugin.invoke(null, "availability", "", new LakeportPluginCallback() {
            public void resolve(String payload) {
                if (!payload.startsWith("0|unavailable|0|")) throw new AssertionError(payload);
                calls[0]++;
            }
            public void reject(int code, String message) { throw new AssertionError(message); }
        });
        for (String method : new String[]{"summarize", "rewrite"}) {
            plugin.invoke(null, method, "2|Text", new LakeportPluginCallback() {
                public void resolve(String payload) { throw new AssertionError("Pretend AI result"); }
                public void reject(int code, String message) {
                    if (code != LakeportPluginErrorCode.UNAVAILABLE) throw new AssertionError(code);
                    calls[0]++;
                }
            });
        }
        plugin.subscribe(null, "streamPrompt", "Text", new LakeportPluginEventSink() {
            public void emit(String payload) { throw new AssertionError("Pretend streamed AI"); }
            public void error(int code, String message) {
                if (code != LakeportPluginErrorCode.UNAVAILABLE) throw new AssertionError(code);
                calls[0]++;
            }
        }).run();
        if (calls[0] != 4) throw new AssertionError("Missing settlement");
        System.out.println("Android capability/rejection tests passed (SDK classes; no device inference)");
    }
}
