package dev.lakeport.runtime.plugin;

import java.util.ArrayList;
import java.util.LinkedHashSet;

/** Native owner lifetime. Registration/revocation and terminal admission are atomic.
 * Callbacks run outside the lock on the caller's executor; platform brokers marshal
 * their own callbacks to the UI executor. This is trusted glue, not a sandbox. */
public final class LakeportOwnerScope implements AutoCloseable {
    /** Fresh native generation identity; close permanently revokes this scope. */
    public final java.util.UUID epoch = java.util.UUID.randomUUID();
    private final Object lock = new Object();
    private final LinkedHashSet<Registration> registrations = new LinkedHashSet<>();
    private boolean closed;

    public final class Registration implements AutoCloseable {
        private Runnable cancel;
        private boolean terminal;
        private Registration(Runnable cancel) { this.cancel = cancel; }
        /** Win the single local terminal outcome and unregister; false after cancel/revoke. */
        public boolean finish() {
            synchronized (lock) {
                if (terminal) return false;
                terminal = true; cancel = null; registrations.remove(this); return true;
            }
        }
        /** Idempotent unregister, without invoking cancellation. */
        @Override public void close() { finish(); }
    }

    public Registration register(Runnable onCancel) {
        if (onCancel == null) throw new IllegalArgumentException("Cancellation callback required");
        Registration registration = new Registration(onCancel);
        synchronized (lock) {
            if (!closed) { registrations.add(registration); return registration; }
            registration.terminal = true; registration.cancel = null;
        }
        // Register-after-revoke cannot leave an orphan callback.
        onCancel.run();
        return registration;
    }
    public boolean isClosed() { synchronized (lock) { return closed; } }
    @Override public void close() {
        ArrayList<Runnable> callbacks = new ArrayList<>();
        synchronized (lock) {
            if (closed) return;
            closed = true;
            for (Registration registration : registrations) {
                registration.terminal = true;
                callbacks.add(registration.cancel); registration.cancel = null;
            }
            registrations.clear();
        }
        RuntimeException first = null;
        for (Runnable callback : callbacks) {
            try { callback.run(); }
            catch (RuntimeException error) { if (first == null) first = error; }
        }
        // One broken native cleanup must not prevent every other cleanup.
        if (first != null) throw first;
    }
}
