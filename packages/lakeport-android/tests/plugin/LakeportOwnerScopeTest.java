package dev.lakeport.runtime.plugin;

import java.util.concurrent.CyclicBarrier;
import java.util.concurrent.atomic.AtomicInteger;

/** Real concurrent executions of the production owner primitive, not OS prompt evidence. */
public final class LakeportOwnerScopeTest {
    private static void check(boolean condition, String label) { if (!condition) throw new AssertionError(label); }
    public static void main(String[] args) throws Exception {
        LakeportOwnerScope closed = new LakeportOwnerScope();
        closed.close();
        AtomicInteger cancelled = new AtomicInteger();
        LakeportOwnerScope.Registration late = closed.register(cancelled::incrementAndGet);
        check(cancelled.get() == 1 && !late.finish(), "register after revoke");
        late.close(); closed.close();
        check(cancelled.get() == 1, "repeated cleanup");
        for (int i = 0; i < 1000; i++) {
            LakeportOwnerScope scope = new LakeportOwnerScope();
            AtomicInteger outcomes = new AtomicInteger();
            LakeportOwnerScope.Registration registration = scope.register(outcomes::incrementAndGet);
            CyclicBarrier gate = new CyclicBarrier(2);
            Thread completion = new Thread(() -> {
                try { gate.await(); } catch (Exception error) { throw new AssertionError(error); }
                if (registration.finish()) outcomes.incrementAndGet();
            });
            completion.start(); gate.await(); scope.close(); completion.join();
            check(outcomes.get() == 1, "completion vs revoke must have one terminal outcome");
        }
        for (int i = 0; i < 1000; i++) {
            LakeportOwnerScope scope = new LakeportOwnerScope();
            AtomicInteger outcomes = new AtomicInteger();
            CyclicBarrier gate = new CyclicBarrier(2);
            Thread registration = new Thread(() -> {
                try { gate.await(); } catch (Exception error) { throw new AssertionError(error); }
                scope.register(outcomes::incrementAndGet);
            });
            registration.start(); gate.await(); scope.close(); registration.join(); scope.close();
            check(outcomes.get() == 1, "register vs revoke cannot orphan or duplicate cancellation");
        }
        LakeportOwnerScope broken = new LakeportOwnerScope();
        AtomicInteger remaining = new AtomicInteger();
        broken.register(() -> { throw new IllegalStateException("fixture"); });
        broken.register(remaining::incrementAndGet);
        boolean rejected = false;
        try { broken.close(); } catch (IllegalStateException expected) { rejected = true; }
        check(rejected && remaining.get() == 1, "one throwing cleanup must not skip the rest");
        LakeportOwnerScope unregistered = new LakeportOwnerScope();
        unregistered.register(() -> { throw new AssertionError("unregistered callback ran"); }).close();
        unregistered.close();
        System.out.println("PASS production owner scope: register/revoke and terminal races, idempotence, cleanup isolation");
    }
}
