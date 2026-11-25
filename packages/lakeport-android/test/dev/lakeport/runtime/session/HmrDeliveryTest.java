package dev.lakeport.runtime.session;

import com.sun.net.httpserver.HttpServer;
import java.net.InetSocketAddress;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;

/** Network bytes are test data; this verifies transport lifetime, code/module SSE routing, IME deferral, and effect hooks. */
public final class HmrDeliveryTest {
    private static void check(boolean ok, String msg) {
        if (!ok) throw new AssertionError(msg);
    }

    public static void main(String[] args) throws Exception {
        HttpServer server=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
        server.createContext("/bundle.lpcss", e->{byte[] b={1,2,3};e.sendResponseHeaders(200,b.length);e.getResponseBody().write(b);e.close();});
        server.start();
        try {
            String base="http://127.0.0.1:"+server.getAddress().getPort();
            check(HmrClient.deriveBaseUrl(base+"/__lakeport_hmr").equals(base), "canonical endpoint");
            ArrayList<Runnable> pending=new ArrayList<>();AtomicInteger applied=new AtomicInteger();
            HmrClient client=new HmrClient(base+"/__lakeport_hmr",pending::add,b->applied.incrementAndGet());
            client.fetchAndApplyNow();client.stop();pending.remove(0).run();
            check(applied.get()==0, "stopped delivery applied");
            client.fetchAndApplyNow();client.fetchAndApplyNow();pending.remove(0).run();pending.remove(0).run();
            check(applied.get()==1, "superseded delivery applied");

            // 2. Code/module SSE event routing + EffectLifecycleHook cancel/rebind ordering.
            List<Runnable> mainQueue = new ArrayList<>();
            List<Runnable> delayedQueue = new ArrayList<>();
            List<String> trace = new ArrayList<>();
            AtomicInteger cssReloads = new AtomicInteger();
            AtomicBoolean composing = new AtomicBoolean(false);
            HmrClient.DelayedDispatcher dispatcher = new HmrClient.DelayedDispatcher() {
                @Override public void post(Runnable action) { mainQueue.add(action); }
                @Override public void postDelayed(Runnable action, long delayMs) { delayedQueue.add(action); }
            };
            HmrClient codeClient = new HmrClient(base + "/__lakeport_hmr", dispatcher, b -> cssReloads.incrementAndGet())
                    .setComposingStateProvider(composing::get)
                    .setEffectLifecycleHook(new HmrClient.EffectLifecycleHook() {
                        @Override public void cancelEffects() { trace.add("cancel"); }
                        @Override public void rebindEffects() { trace.add("rebind"); }
                    })
                    .setCodeReloadListener(ev -> trace.add("reload:" + ev.kind + ":" + ev.sha256 + ":" + ev.url));

            // CSS SSE event routes only to stylesheet listener (never code reload).
            codeClient.processSseEvent("", "{\"type\":\"css\",\"sha256\":\"css1\"}");
            check(mainQueue.size() == 1, "css SSE posted once");
            mainQueue.remove(0).run();
            check(cssReloads.get() == 1, "css listener invoked");
            check(trace.isEmpty(), "css event must not trigger code reload");

            // Module SSE event when not composing invokes cancel -> reload -> rebind.
            codeClient.processSseEvent("", "{\"type\":\"module\",\"sha256\":\"sha-v1\",\"url\":\"/mod-v1.so\"}");
            check(mainQueue.size() == 1, "module SSE posted once");
            mainQueue.remove(0).run();
            check(List.of("cancel", "reload:module:sha-v1:/mod-v1.so", "rebind").equals(trace),
                    "unexpected effect hook trace: " + trace);
            trace.clear();

            // 3. IME composing deferral: reloads queued while composing, latest supersedes stale, flushed after composition ends.
            composing.set(true);
            codeClient.processSseEvent("", "{\"type\":\"code\",\"sha256\":\"sha-stale\",\"url\":\"/mod-stale.so\"}");
            mainQueue.remove(0).run();
            check(trace.isEmpty(), "reload must defer while IME is composing");
            check(codeClient.hasDeferredCodeReload(), "deferred reload queued");
            check(delayedQueue.size() == 1, "delayed retry scheduled");

            // Newer code reload arrives while still composing -> supersedes stale candidate.
            codeClient.processSseEvent("reload", "{\"type\":\"reload\",\"sha256\":\"sha-fresh\",\"url\":\"/mod-fresh.so\"}");
            mainQueue.remove(0).run();
            check(trace.isEmpty(), "superseded reload still deferred while composing");
            check(codeClient.hasDeferredCodeReload(), "fresh reload remains queued");

            // Flushing while still composing is a no-op.
            check(!codeClient.flushDeferredCodeReload(), "flush must not apply while still composing");
            check(trace.isEmpty(), "still no reload while composing");

            // Composition ends -> delayed retry / flush delivers ONLY the latest reload with cancel/rebind hooks.
            composing.set(false);
            check(!delayedQueue.isEmpty(), "delayed retry callback present");
            delayedQueue.remove(0).run();
            check(!codeClient.hasDeferredCodeReload(), "deferred queue cleared after flush");
            check(List.of("cancel", "reload:reload:sha-fresh:/mod-fresh.so", "rebind").equals(trace),
                    "expected only latest superseded reload after composition end, got: " + trace);
            trace.clear();

            // 4. Effect hook rebindEffects() still executes even if onCodeReload throws.
            HmrClient throwingClient = new HmrClient(base + "/__lakeport_hmr", mainQueue::add, b -> {})
                    .setEffectLifecycleHook(new HmrClient.EffectLifecycleHook() {
                        @Override public void cancelEffects() { trace.add("cancel-err"); }
                        @Override public void rebindEffects() { trace.add("rebind-err"); }
                    })
                    .setCodeReloadListener(ev -> {
                        trace.add("reload-throw");
                        throw new IllegalStateException("candidate failure");
                    });
            throwingClient.processSseEvent("", "{\"type\":\"module\",\"sha256\":\"bad\"}");
            boolean caught = false;
            try {
                mainQueue.remove(0).run();
            } catch (IllegalStateException expected) {
                caught = true;
            }
            check(caught, "expected exception propagated");
            check(List.of("cancel-err", "reload-throw", "rebind-err").equals(trace),
                    "rebindEffects must run in finally on failure: " + trace);
            trace.clear();

            // 5. stop() clears deferred code reload so late flush never delivers.
            composing.set(true);
            codeClient.processSseEvent("", "{\"type\":\"module\",\"sha256\":\"sha-after-stop\"}");
            mainQueue.remove(0).run();
            check(codeClient.hasDeferredCodeReload(), "queued before stop");
            codeClient.stop();
            composing.set(false);
            check(!codeClient.hasDeferredCodeReload(), "stop clears deferred reload");
            check(!codeClient.flushDeferredCodeReload(), "flush after stop must not deliver");
            check(trace.isEmpty(), "stopped code reload must not execute");

            System.out.println("PASS canonical HMR endpoint; CSS + code/module SSE routing, IME composing deferral/superseding, and effect cancel/rebind hooks verified");
        } finally {server.stop(0);}
    }
}
