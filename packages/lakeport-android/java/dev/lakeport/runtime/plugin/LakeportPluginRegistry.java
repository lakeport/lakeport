package dev.lakeport.runtime.plugin;

import java.util.Collection;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Thread-safe registry of {@link LakeportPlugin} modules and {@link LakeportNativeViewFactory} wrapped views.
 */
public final class LakeportPluginRegistry {
    private static final LakeportPluginRegistry INSTANCE = new LakeportPluginRegistry(null);

    private final LakeportPluginRegistry fallback;
    private final Map<String, LakeportPlugin> plugins = new ConcurrentHashMap<String, LakeportPlugin>();
    private final Map<String, LakeportNativeViewFactory> views = new ConcurrentHashMap<String, LakeportNativeViewFactory>();

    public LakeportPluginRegistry() {
        this(null);
    }

    public LakeportPluginRegistry(LakeportPluginRegistry fallback) {
        this.fallback = fallback;
    }

    public static LakeportPluginRegistry getInstance() {
        return INSTANCE;
    }

    public static LakeportPluginRegistry scoped() {
        return new LakeportPluginRegistry(INSTANCE);
    }

    public void registerPlugin(LakeportPlugin plugin) {
        if (plugin == null) return;
        String id = plugin.pluginId();
        if (id == null || id.isEmpty()) return;
        plugins.put(id, plugin);
        plugin.registerViews(this);
    }

    public void unregisterPlugin(String id) {
        if (id == null || id.isEmpty()) return;
        plugins.remove(id);
    }

    public void registerView(String viewType, LakeportNativeViewFactory factory) {
        if (viewType == null || viewType.isEmpty() || factory == null) return;
        views.put(viewType, factory);
    }

    public void unregisterView(String viewType) {
        if (viewType == null || viewType.isEmpty()) return;
        views.remove(viewType);
    }

    public LakeportPlugin getPlugin(String id) {
        if (id == null || id.isEmpty()) return null;
        LakeportPlugin local = plugins.get(id);
        return local != null ? local : (fallback != null ? fallback.getPlugin(id) : null);
    }

    public LakeportNativeViewFactory getViewFactory(String viewType) {
        if (viewType == null || viewType.isEmpty()) return null;
        LakeportNativeViewFactory local = views.get(viewType);
        return local != null ? local : (fallback != null ? fallback.getViewFactory(viewType) : null);
    }

    public void loadConfiguredPlugins(Collection<String> classNames) {
        if (classNames == null) return;
        for (String raw : classNames) {
            if (raw == null) continue;
            String cn = raw.trim();
            if (cn.isEmpty()) continue;
            try {
                Object inst = Class.forName(cn).getDeclaredConstructor().newInstance();
                if (inst instanceof LakeportPlugin) {
                    registerPlugin((LakeportPlugin) inst);
                }
            } catch (ReflectiveOperationException | LinkageError | RuntimeException e) {
                throw new IllegalStateException("Failed to load configured plugin class '" + cn + "'", e);
            }
        }
    }

    public void clear() {
        plugins.clear();
        views.clear();
    }
}
