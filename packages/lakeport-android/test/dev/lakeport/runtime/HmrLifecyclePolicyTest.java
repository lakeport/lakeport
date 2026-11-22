package dev.lakeport.runtime;

import android.content.Context;
import dev.lakeport.runtime.plugin.LakeportPlugin;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.LakeportPluginEventSink;
import dev.lakeport.runtime.plugin.LakeportPluginRegistry;
import dev.lakeport.runtime.session.HostEffects;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.math.BigInteger;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardCopyOption;
import java.security.MessageDigest;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Dev-mode JNI + HostEffects + LakeportSession HMR lifecycle policy verification
 * using explicitly synthetic C LpDevRuntimeApi modules (NOT compiled Lean roots).
 *
 * Covers:
 *  - JNI route safety: stale, released, foreign, and wrong-thread high-bit handles
 *    fail closed (LP_E_INVALID_HANDLE) and never fall back to builtin_api.
 *  - Safe module reclamation: clean modules dlclose to 0 mappings in /proc/self/maps;
 *    sticky modules whose handle stays live after release() detach their route handle
 *    and remain pinned instead of risking unsafe dlclose.
 *  - Pending-effect HMR policy: cancel-and-rebind for timers, local KV reads, and
 *    read-only HTTP GET; explicit quiescent refusal for HTTP POST/PUT/PATCH/DELETE
 *    remote writes, local KV writes/deletes, clipboard writes, haptics, active
 *    WebSockets, in-flight plugin invokes, active plugin subscriptions, and in-flight
 *    storage saves. Cooperative remote write cancellation on dispose without replay.
 *  - Superseded candidate disposal without executing staged init effects.
 *  - Native-view explicit unsupported refusal gate on both live and candidate trees.
 *  - Stale generation callbacks (save timers, effect responses, input/press/named)
 *    never admit after hot replacement or disposal.
 */
public final class HmrLifecyclePolicyTest {
    private HmrLifecyclePolicyTest() {}

    private static final int LP_E_INVALID_HANDLE = -14;

    private static void check(boolean cond, String msg) {
        if (!cond) throw new AssertionError(msg);
    }

    private static int countMapped(String marker) throws IOException {
        Set<String> paths = new HashSet<String>();
        for (String line : Files.readAllLines(Paths.get("/proc/self/maps"))) {
            if (line.contains(marker)) {
                int idx = line.indexOf('/');
                if (idx >= 0) paths.add(line.substring(idx).trim());
            }
        }
        return paths.size();
    }

    /** Manual single-threaded scheduler so tests control exact timer & callback firing order. */
    private static final class ManualScheduler implements LakeportSession.Scheduler {
        final Deque<Runnable> queue = new ArrayDeque<Runnable>();
        @Override public void schedule(Runnable r, long delayMs) {
            synchronized (queue) { queue.addLast(r); }
        }
        void drainAll() {
            while (true) {
                Runnable next;
                synchronized (queue) { next = queue.pollFirst(); }
                if (next == null) return;
                next.run();
            }
        }
        int pendingCount() { synchronized (queue) { return queue.size(); } }
    }

    private static byte[] encodeSaveCommand(long rev) {
        return Wire2.encodeDataPayload(BigInteger.ZERO, Wire2.Code.NAT, Wire2.Term.nat(rev), Wire2.EFFECT_LIMIT_MAX_BYTES);
    }

    private static Path copyUnique(Path src, Path staging, String name) throws IOException {
        Path dst = staging.resolve(name);
        Files.copy(src, dst, StandardCopyOption.REPLACE_EXISTING);
        return dst;
    }

    private static void triggerCommand(LakeportSession session, byte[] cmdBytes) {
        LakeportSession.Result r = session.named(99L, cmdBytes);
        check(r.installed(), "triggerCommand failed: " + r.klass + " " + r.detail);
    }

    private static void configureNextInitCommand(LakeportSession session, byte[] cmdBytes) {
        LakeportSession.Result r = session.named(98L, cmdBytes);
        check(r.installed(), "configureNextInitCommand failed: " + r.klass + " " + r.detail);
    }

    /* ---------------------- 1. JNI route fail-closed & sticky pin ---------------------- */

    private static void testJniRouteSafetyAndStickyPin(Path gen0, Path sticky, Path staging) throws Exception {
        // Foreign / never-opened high-bit handle must fail closed, NEVER falling back to builtin_api.
        int foreign = 0x8000007f;
        check(Lp2Native.glueAbi(foreign) == LP_E_INVALID_HANDLE, "foreign high-bit glueAbi must fail closed");
        check(Lp2Native.wireSchema(foreign) == LP_E_INVALID_HANDLE, "foreign high-bit wireSchema must fail closed");
        check(Lp2Native.lifecycle(foreign) == LP_E_INVALID_HANDLE, "foreign high-bit lifecycle must fail closed");
        check(Lp2Native.dispose(foreign) == LP_E_INVALID_HANDLE, "foreign high-bit dispose must fail closed");
        check(Lp2Native.release(foreign) == LP_E_INVALID_HANDLE, "foreign high-bit release must fail closed");

        // Open, use, and release a clean module; verify stale route fails closed and .so unloads.
        Path cleanCopy = copyUnique(gen0, staging, "route-clean.so");
        int h = Lp2Native.openModule(cleanCopy.toString());
        check((h & 0x80000000) != 0, "expected high-bit route handle");
        check(Lp2Native.glueAbi(h) == 5, "live module glueAbi");
        check(Lp2Native.wireSchema(h) == 3, "live module wireSchema");
        check(countMapped("route-clean.so") == 1, "clean module mapped while open");

        // Wrong-thread refusal must fail closed without mutating handle.
        AtomicReference<Throwable> threadErr = new AtomicReference<Throwable>();
        Thread other = new Thread(() -> {
            try {
                if (Lp2Native.glueAbi(h) != LP_E_INVALID_HANDLE)
                    threadErr.set(new AssertionError("wrong-thread glueAbi fell back to builtin"));
                if (Lp2Native.lifecycle(h) != LP_E_INVALID_HANDLE)
                    threadErr.set(new AssertionError("wrong-thread lifecycle fell back to builtin"));
                if (Lp2Native.release(h) != LP_E_INVALID_HANDLE)
                    threadErr.set(new AssertionError("wrong-thread release succeeded"));
            } catch (Throwable t) {
                threadErr.set(t);
            }
        });
        other.start();
        other.join();
        if (threadErr.get() != null) throw new AssertionError("wrong-thread check failed", threadErr.get());
        check(Lp2Native.glueAbi(h) == 5, "owner thread handle intact after foreign probe");

        check(Lp2Native.release(h) == 0, "clean module release");
        check(countMapped("route-clean.so") == 0, "clean module must dlclose on release");
        check(Lp2Native.glueAbi(h) == LP_E_INVALID_HANDLE, "released high-bit glueAbi must fail closed");
        check(Lp2Native.wireSchema(h) == LP_E_INVALID_HANDLE, "released high-bit wireSchema must fail closed");
        check(Lp2Native.lifecycle(h) == LP_E_INVALID_HANDLE, "released high-bit lifecycle must fail closed");
        Files.deleteIfExists(cleanCopy);

        // Sticky module: release() returns LP_OK while lifecycle() stays READY -> must detach route AND pin .so.
        Path stickyCopy = copyUnique(sticky, staging, "route-sticky-pinned.so");
        int sh = Lp2Native.openModule(stickyCopy.toString());
        check((sh & 0x80000000) != 0, "sticky high-bit route");
        check(Lp2Native.init(sh) == 0, "sticky init");
        check(countMapped("route-sticky-pinned.so") == 1, "sticky module mapped");
        check(Lp2Native.release(sh) == 0, "sticky release returns LP_OK");
        check(Lp2Native.lifecycle(sh) == LP_E_INVALID_HANDLE, "sticky route detached after release");
        check(Lp2Native.glueAbi(sh) == LP_E_INVALID_HANDLE, "sticky route fails closed after release");
        check(countMapped("route-sticky-pinned.so") == 1, "sticky module MUST remain pinned (no unsafe dlclose)");
        Files.deleteIfExists(stickyCopy);
    }

    /* ---------------------- 2. Cancel-and-rebind + stale callback suppression ---------------------- */

    private static void testCancelableEffectsAndRebind(Path gen0, Path gen1, Path staging) throws Exception {
        ManualScheduler sched = new ManualScheduler();
        AtomicInteger kvReads = new AtomicInteger();
        AtomicInteger kvWrites = new AtomicInteger();
        HostEffects.Platform platform = new HostEffects.Platform() {
            @Override public String kvGet(String key) { kvReads.incrementAndGet(); return "v:" + key; }
            @Override public void kvSet(String key, String value) { kvWrites.incrementAndGet(); }
            @Override public void kvDelete(String key) { kvWrites.incrementAndGet(); }
            @Override public void clipboardWrite(String text) {}
            @Override public void haptics(int style) {}
        };

        // Hold an HTTP GET open across the HMR cutover to verify cooperative cancellation and stale suppression.
        CountDownLatch serverSawGet = new CountDownLatch(1);
        CountDownLatch releaseServer = new CountDownLatch(1);
        try (ServerSocket ss = new ServerSocket(0, 8, InetAddress.getByName("127.0.0.1"))) {
            Thread srv = new Thread(() -> {
                try (Socket sock = ss.accept()) {
                    BufferedReader br = new BufferedReader(new InputStreamReader(sock.getInputStream(), StandardCharsets.US_ASCII));
                    String line;
                    while ((line = br.readLine()) != null && !line.isEmpty()) { /* drain headers */ }
                    serverSawGet.countDown();
                    releaseServer.await(5, TimeUnit.SECONDS);
                    OutputStream out = sock.getOutputStream();
                    out.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok".getBytes(StandardCharsets.US_ASCII));
                    out.flush();
                } catch (Throwable ignored) {}
            });
            srv.setDaemon(true);
            srv.start();

            Path f0 = copyUnique(gen0, staging, "rebind-gen0.so");
            Path f1 = copyUnique(gen1, staging, "rebind-gen1.so");
            LakeportSession old = new LakeportSession(Lp2Client.fromModule(f0.toString()),
                    new Wire2.Epoch(42, 1, 1), sched, rev -> true);
            old.setEffectPlatform(platform);
            LakeportSession.Result startRes = old.start();
            check(startRes.installed(), "gen0 start: " + startRes.klass + " " + startRes.detail);

            // Queue cancelable effects: sleepMs timer + kvGet read + read-only HTTP GET.
            triggerCommand(old, HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_SLEEP_MS, 101L, "5000", ""));
            triggerCommand(old, HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_KV_GET, 102L, "theme", ""));
            triggerCommand(old, HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_HTTP_GET, 103L,
                    "http://127.0.0.1:" + ss.getLocalPort() + "/slow-read", ""));
            check(serverSawGet.await(5, TimeUnit.SECONDS), "server received in-flight HTTP GET");
            check(old.hasInFlightEffects(), "old session must report in-flight cancelable effects");
            check(old.hotReplacementEffectBlocker() == null, "cancelable effects must not block reconciled HMR: " + old.hotReplacementEffectBlocker());

            // Configure a rebound KV read on gen1's init inside checkpoint.
            configureNextInitCommand(old, HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_KV_GET, 201L, "rebound-key", ""));

            // Strict mode (reconcileEffects=false) MUST refuse when effects are in flight.
            Path strictCopy = copyUnique(gen1, staging, "rebind-strict-refused.so");
            boolean strictRefused = false;
            try {
                old.prepareHotReplacement(Lp2Client.fromModule(strictCopy.toString()), false);
            } catch (IllegalStateException expected) {
                strictRefused = true;
            }
            check(strictRefused, "strict prepareHotReplacement must refuse in-flight effects");
            check(countMapped("rebind-strict-refused.so") == 0, "strict-refused candidate .so unloaded");
            Files.deleteIfExists(strictCopy);

            // Reconciled mode stages candidate WITHOUT firing candidate's rebound init effect before commit.
            int kvReadsBeforeStage = kvReads.get();
            LakeportSession adopted;
            try (LakeportSession.PreparedReplacement rep = old.prepareHotReplacement(Lp2Client.fromModule(f1.toString()), true)) {
                check(kvReads.get() == kvReadsBeforeStage, "staged candidate must not execute init effects before commit");
                adopted = rep.commit();
            }
            check(old.isRetired(), "old session must be retired after commit");
            check(countMapped("rebind-gen0.so") == 0, "old gen0 .so must unload on commit");
            Files.deleteIfExists(f0);

            // Release the slow HTTP GET response and drain ALL scheduled callbacks (both old cancelled and new rebound).
            releaseServer.countDown();
            srv.join(2000);
            long beforeDrainDispatchesOld = old.stats.dispatches;
            sched.drainAll();
            check(old.stats.dispatches == beforeDrainDispatchesOld, "stale timer/read/HTTP callbacks must never admit into retired session");
            check(kvReads.get() == kvReadsBeforeStage + 1, "exactly candidate rebound kvGet executed (old kvGet cancelled), got " + (kvReads.get() - kvReadsBeforeStage));
            check("terminal".equals(old.named(97L, new byte[0]).klass), "stale named call on retired session rejected");

            // Adopted gen1 is healthy with shifted input node 23.
            check(adopted.hostEpoch.reload == 2, "adopted reload epoch 2");
            check(adopted.mirror.get(23L) != null, "adopted shifted input 23");
            adopted.dispose("done");
            check(countMapped("rebind-gen1.so") == 0, "gen1 .so unloaded on dispose");
            Files.deleteIfExists(f1);
        }
    }

    /* ---------------------- 3. Explicit quiescent refusal for every non-cancelable class ---------------------- */

    private static void assertRefused(LakeportSession live, Path gen1, Path staging, String tag, String expectedSubstr) throws Exception {
        String blocker = live.hotReplacementEffectBlocker();
        if (expectedSubstr != null && !live.savesInFlight()) {
            check(blocker != null && blocker.contains(expectedSubstr),
                    tag + ": expected blocker containing '" + expectedSubstr + "', got '" + blocker + "'");
        }
        Path candCopy = copyUnique(gen1, staging, "refuse-" + tag + ".so");
        String error = null;
        try (LakeportSession.PreparedReplacement rep = live.prepareHotReplacement(Lp2Client.fromModule(candCopy.toString()), true)) {
            rep.commit();
        } catch (IllegalStateException expected) {
            error = expected.getMessage();
        }
        check(error != null, tag + ": expected explicit quiescent refusal");
        if (expectedSubstr != null) {
            check(error.contains(expectedSubstr), tag + ": expected message containing '" + expectedSubstr + "', got '" + error + "'");
        }
        check(!live.isRetired() && live.terminal == null, tag + ": live session must remain intact after refusal");
        check(countMapped("refuse-" + tag + ".so") == 0, tag + ": refused candidate .so must unload");
        Files.deleteIfExists(candCopy);
    }

    private static void testExplicitQuiescentRefusals(Path gen0, Path gen1, Path staging) throws Exception {
        // 3a. In-flight remote HTTP POST write + cooperative cancel on dispose without replay.
        CountDownLatch serverSawPost = new CountDownLatch(1);
        CountDownLatch releasePost = new CountDownLatch(1);
        AtomicInteger postCount = new AtomicInteger();
        try (ServerSocket ss = new ServerSocket(0, 8, InetAddress.getByName("127.0.0.1"))) {
            Thread srv = new Thread(() -> {
                try (Socket sock = ss.accept()) {
                    postCount.incrementAndGet();
                    BufferedReader br = new BufferedReader(new InputStreamReader(sock.getInputStream(), StandardCharsets.US_ASCII));
                    String line;
                    while ((line = br.readLine()) != null && !line.isEmpty()) {}
                    serverSawPost.countDown();
                    // Hold connection open while HMR refusal is verified, then exit when released or EOF.
                    releasePost.await(5, TimeUnit.SECONDS);
                } catch (Throwable ignored) {}
            });
            srv.setDaemon(true);
            srv.start();

            ManualScheduler sched = new ManualScheduler();
            Path f0 = copyUnique(gen0, staging, "quiesce-post.so");
            LakeportSession s = new LakeportSession(Lp2Client.fromModule(f0.toString()),
                    new Wire2.Epoch(42, 1, 1), sched, rev -> true);
            check(s.start().installed(), "start post");
            triggerCommand(s, HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_HTTP_POST, 301L,
                    "http://127.0.0.1:" + ss.getLocalPort() + "/write", "{\"x\":1}"));
            check(serverSawPost.await(5, TimeUnit.SECONDS), "server received HTTP POST");
            assertRefused(s, gen1, staging, "http-post", "in-flight remote HTTP write (POST)");
            s.dispose("cooperative-cancel");
            releasePost.countDown();
            srv.join(2000);
            check(postCount.get() == 1, "remote write must never be replayed");
            Files.deleteIfExists(f0);
        }

        // 3a-ii. Completed HTTP POST write whose response is queued on scheduler (background thread exited)
        // MUST still block HMR until delivered to Lean, and succeed once delivered.
        {
            CountDownLatch postSentResponse = new CountDownLatch(1);
            try (ServerSocket ss = new ServerSocket(0, 8, InetAddress.getByName("127.0.0.1"))) {
                Thread srv = new Thread(() -> {
                    try (Socket sock = ss.accept()) {
                        BufferedReader br = new BufferedReader(new InputStreamReader(sock.getInputStream(), StandardCharsets.US_ASCII));
                        String line;
                        while ((line = br.readLine()) != null && !line.isEmpty()) {}
                        OutputStream out = sock.getOutputStream();
                        out.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok".getBytes(StandardCharsets.US_ASCII));
                        out.flush();
                        postSentResponse.countDown();
                    } catch (Throwable ignored) {}
                });
                srv.setDaemon(true);
                srv.start();

                ManualScheduler sched = new ManualScheduler();
                Path f0 = copyUnique(gen0, staging, "quiesce-post-queued.so");
                LakeportSession s = new LakeportSession(Lp2Client.fromModule(f0.toString()),
                        new Wire2.Epoch(42, 1, 1), sched, rev -> true);
                check(s.start().installed(), "start post queued");
                triggerCommand(s, HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_HTTP_POST, 311L,
                        "http://127.0.0.1:" + ss.getLocalPort() + "/write-fast", "{\"x\":2}"));
                check(postSentResponse.await(5, TimeUnit.SECONDS), "server replied to HTTP POST");
                long waitEnd = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
                while (sched.pendingCount() == 0 && System.nanoTime() < waitEnd) Thread.sleep(5);
                check(sched.pendingCount() > 0, "HTTP POST response runnable queued on scheduler");
                // Give the HTTP worker thread time to exit its finally block.
                Thread.sleep(30);
                assertRefused(s, gen1, staging, "http-post-queued", "in-flight remote HTTP write (POST)");
                // Once scheduler delivers the completed write response, quiescence clears and HMR succeeds.
                sched.drainAll();
                check(s.hotReplacementEffectBlocker() == null, "POST blocker cleared after response delivery: " + s.hotReplacementEffectBlocker());
                Path f1 = copyUnique(gen1, staging, "quiesce-post-queued-gen1.so");
                LakeportSession adopted;
                try (LakeportSession.PreparedReplacement rep = s.prepareHotReplacement(Lp2Client.fromModule(f1.toString()), true)) {
                    adopted = rep.commit();
                }
                adopted.dispose("cleanup");
                srv.join(2000);
                Files.deleteIfExists(f0);
                Files.deleteIfExists(f1);
            }
        }

        // 3b. Local writes (KV_SET, KV_DELETE, CLIPBOARD_WRITE, HAPTICS) while scheduled/pending.
        byte[][] localWrites = new byte[][] {
            HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_KV_SET, 302L, "k", "v"),
            HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_KV_DELETE, 303L, "k", ""),
            HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_CLIPBOARD_WRITE, 304L, "secret", ""),
            HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_HAPTIC, 305L, "light", "")
        };
        String[] labels = new String[] {"kv-set", "kv-delete", "clipboard", "haptics"};
        for (int i = 0; i < localWrites.length; i++) {
            ManualScheduler sched = new ManualScheduler();
            Path f0 = copyUnique(gen0, staging, "quiesce-" + labels[i] + ".so");
            LakeportSession s = new LakeportSession(Lp2Client.fromModule(f0.toString()),
                    new Wire2.Epoch(42, 1, 1), sched, rev -> true);
            check(s.start().installed(), "start " + labels[i]);
            triggerCommand(s, localWrites[i]);
            assertRefused(s, gen1, staging, labels[i], "pending local side effect");
            s.dispose("cleanup");
            Files.deleteIfExists(f0);
        }

        // 3c. Active WebSocket connection.
        CountDownLatch wsOpened = new CountDownLatch(1);
        CountDownLatch releaseWs = new CountDownLatch(1);
        try (ServerSocket ss = new ServerSocket(0, 8, InetAddress.getByName("127.0.0.1"))) {
            Thread wsSrv = new Thread(() -> {
                try (Socket sock = ss.accept()) {
                    BufferedReader br = new BufferedReader(new InputStreamReader(sock.getInputStream(), StandardCharsets.US_ASCII));
                    String key = null, line;
                    while ((line = br.readLine()) != null && !line.isEmpty()) {
                        if (line.toLowerCase().startsWith("sec-websocket-key:")) key = line.substring(18).trim();
                    }
                    String accept = HostEffects.base64Encode(MessageDigest.getInstance("SHA-1")
                            .digest((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").getBytes(StandardCharsets.US_ASCII)));
                    String resp = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: "
                            + accept + "\r\n\r\n";
                    sock.getOutputStream().write(resp.getBytes(StandardCharsets.US_ASCII));
                    sock.getOutputStream().flush();
                    wsOpened.countDown();
                    releaseWs.await(5, TimeUnit.SECONDS);
                } catch (Throwable ignored) {}
            });
            wsSrv.setDaemon(true);
            wsSrv.start();

            ManualScheduler sched = new ManualScheduler();
            Path f0 = copyUnique(gen0, staging, "quiesce-ws.so");
            LakeportSession s = new LakeportSession(Lp2Client.fromModule(f0.toString()),
                    new Wire2.Epoch(42, 1, 1), sched, rev -> true);
            check(s.start().installed(), "start ws");
            triggerCommand(s, HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_WS_CONNECT, 306L,
                    "ws://127.0.0.1:" + ss.getLocalPort() + "/chat", ""));
            check(wsOpened.await(5, TimeUnit.SECONDS), "ws server accepted handshake");
            assertRefused(s, gen1, staging, "websocket", "active WebSocket");
            s.dispose("cleanup");
            releaseWs.countDown();
            wsSrv.join(2000);
            Files.deleteIfExists(f0);
        }

        // 3d. In-flight plugin invocation (including queued-for-delivery window) and active plugin subscription (scoped registry).
        {
            LakeportPluginRegistry reg = LakeportPluginRegistry.scoped();
            AtomicReference<LakeportPluginCallback> heldCb = new AtomicReference<LakeportPluginCallback>();
            AtomicInteger unsubscribed = new AtomicInteger();
            reg.registerPlugin(new LakeportPlugin() {
                @Override public String pluginId() { return "camera"; }
                @Override public void invoke(Context c, String method, String payload, LakeportPluginCallback cb) {
                    heldCb.set(cb);
                }
                @Override public Runnable subscribe(Context c, String event, String payload, LakeportPluginEventSink sink) {
                    return unsubscribed::incrementAndGet;
                }
            });

            ManualScheduler sched = new ManualScheduler();
            Path f0 = copyUnique(gen0, staging, "quiesce-plugin-invoke.so");
            LakeportSession s = new LakeportSession(Lp2Client.fromModule(f0.toString()),
                    new Wire2.Epoch(42, 1, 1), sched, rev -> true, reg);
            check(s.start().installed(), "start plugin invoke");
            triggerCommand(s, HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_PLUGIN_INVOKE, 307L,
                    HostEffects.WirePack.packPair("camera", "snap"), "{}"));
            long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
            while (heldCb.get() == null && System.nanoTime() < deadline) Thread.sleep(5);
            check(heldCb.get() != null, "plugin invoke reached handler");
            assertRefused(s, gen1, staging, "plugin-invoke", "in-flight plugin invocation");
            // Resolve callback (queues delivery on ManualScheduler); HMR MUST stay refused until drained.
            heldCb.get().resolve("captured-frame");
            assertRefused(s, gen1, staging, "plugin-invoke-queued", "in-flight plugin invocation");
            long dispatchesBeforeDrain = s.stats.dispatches;
            sched.drainAll();
            check(s.stats.dispatches > dispatchesBeforeDrain, "plugin result delivered on drain");
            check(s.hotReplacementEffectBlocker() == null, "plugin blocker cleared after delivery");
            s.dispose("cleanup");
            // Late duplicate plugin callback after dispose must NOT throw or admit into retired session.
            long beforeLate = s.stats.dispatches;
            heldCb.get().resolve("late-frame");
            sched.drainAll();
            check(s.stats.dispatches == beforeLate, "stale plugin callback must never admit");
            Files.deleteIfExists(f0);

            // Subscription
            Path f0s = copyUnique(gen0, staging, "quiesce-plugin-sub.so");
            LakeportSession ss2 = new LakeportSession(Lp2Client.fromModule(f0s.toString()),
                    new Wire2.Epoch(42, 1, 1), sched, rev -> true, reg);
            check(ss2.start().installed(), "start plugin sub");
            triggerCommand(ss2, HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_PLUGIN_SUBSCRIBE, 308L,
                    HostEffects.WirePack.packPair("camera", "frames"), "{}"));
            assertRefused(ss2, gen1, staging, "plugin-sub", "active plugin subscription");
            ss2.dispose("cleanup");
            check(unsubscribed.get() == 1, "plugin subscription cleaned up on dispose");
            Files.deleteIfExists(f0s);
        }

        // 3e. Storage saves in flight + stale save timer callback suppression.
        {
            ManualScheduler sched = new ManualScheduler();
            AtomicInteger storageCalls = new AtomicInteger();
            Path f0 = copyUnique(gen0, staging, "quiesce-save.so");
            LakeportSession s = new LakeportSession(Lp2Client.fromModule(f0.toString()),
                    new Wire2.Epoch(42, 1, 1), sched, rev -> { storageCalls.incrementAndGet(); return true; });
            check(s.start().installed(), "start save");
            triggerCommand(s, encodeSaveCommand(1L));
            check(s.savesInFlight(), "save must be in flight");
            assertRefused(s, gen1, staging, "save-in-flight", "idle, acknowledged session");
            s.dispose("retire-before-save-timer");
            sched.drainAll();
            check(storageCalls.get() == 0, "stale save timer callback must not execute storage after dispose");
            Files.deleteIfExists(f0);
        }

        // 3f. C runtime 29 unlinking NULL in_buf() safety: checkpoint/restore/dispatch0 fail closed without SIGSEGV.
        {
            ManualScheduler sched = new ManualScheduler();
            Path f0 = copyUnique(gen0, staging, "null-inbuf.so");
            int h = Lp2Native.openModule(f0.toString());
            check(Lp2Native.init(h) == 0, "null-inbuf init");
            // Arm null_in_buf via named(96) using a fresh session wrapper on a separate handle, or direct dispatch0.
            check(Lp2Native.release(h) == 0, "release probe handle");
            LakeportSession s = new LakeportSession(Lp2Client.fromModule(f0.toString()),
                    new Wire2.Epoch(42, 1, 1), sched, rev -> true);
            check(s.start().installed(), "start null-inbuf");
            LakeportSession.Result arm = s.named(96L, new byte[0]);
            check(arm.installed(), "arm null_in_buf");
            boolean checkpointFailed = false;
            try {
                // Force checkpoint through prepareHotReplacement -> must fail closed, not SIGSEGV.
                Path f1 = copyUnique(gen1, staging, "null-inbuf-cand.so");
                try (LakeportSession.PreparedReplacement rep = s.prepareHotReplacement(Lp2Client.fromModule(f1.toString()), true)) {
                    rep.commit();
                } finally {
                    Files.deleteIfExists(f1);
                }
            } catch (IllegalStateException expected) {
                checkpointFailed = true;
            }
            check(checkpointFailed, "NULL in_buf must fail closed during checkpoint");
            // Subsequent dispatch0 with non-empty request must also fail closed with LP_E_INVALID_HANDLE, not SIGSEGV.
            LakeportSession.Result afterNull = s.named(97L, new byte[0]);
            check(!afterNull.installed(), "NULL in_buf dispatch0 must fail closed");
            s.dispose("cleanup");
            Files.deleteIfExists(f0);
        }
    }

    /* ---------------------- 4. Superseded candidate disposal ---------------------- */

    private static void testSupersededCandidateDisposal(Path gen0, Path gen1, Path staging) throws Exception {
        ManualScheduler sched = new ManualScheduler();
        AtomicInteger kvReads = new AtomicInteger();
        HostEffects.Platform platform = new HostEffects.Platform() {
            @Override public String kvGet(String key) { kvReads.incrementAndGet(); return "x"; }
            @Override public void kvSet(String key, String value) {}
            @Override public void kvDelete(String key) {}
            @Override public void clipboardWrite(String text) {}
            @Override public void haptics(int style) {}
        };
        Path f0 = copyUnique(gen0, staging, "super-gen0.so");
        Path fA = copyUnique(gen1, staging, "super-candA.so");
        Path fB = copyUnique(gen1, staging, "super-candB.so");

        LakeportSession live = new LakeportSession(Lp2Client.fromModule(f0.toString()),
                new Wire2.Epoch(42, 1, 1), sched, rev -> true);
        live.setEffectPlatform(platform);
        check(live.start().installed(), "start super");
        configureNextInitCommand(live, HostEffects.encodeTupleRequest(HostEffects.TUPLE_OP_KV_GET, 401L, "k", ""));

        // Stage candidate A, then supersede it by closing without commit -> A disposes & unloads without running staged effect.
        LakeportSession.PreparedReplacement repA = live.prepareHotReplacement(Lp2Client.fromModule(fA.toString()), true);
        check(countMapped("super-candA.so") == 1, "candA mapped while staged");
        repA.close();
        check(countMapped("super-candA.so") == 0, "superseded candA must unload on close");
        sched.drainAll();
        check(kvReads.get() == 0, "superseded candA staged init effect must never execute");
        Files.deleteIfExists(fA);

        // Candidate B commits cleanly and executes its rebound init effect once.
        LakeportSession adopted;
        try (LakeportSession.PreparedReplacement repB = live.prepareHotReplacement(Lp2Client.fromModule(fB.toString()), true)) {
            adopted = repB.commit();
        }
        sched.drainAll();
        check(kvReads.get() == 1, "committed candB rebound init effect executed once");
        adopted.dispose("done");
        Files.deleteIfExists(f0);
        Files.deleteIfExists(fB);
    }

    /* ---------------------- 5. Native-view explicit unsupported gate ---------------------- */

    private static void testNativeViewUnsupportedGate(Path gen0, Path gen1, Path nativeViewSo, Path staging) throws Exception {
        ManualScheduler sched = new ManualScheduler();

        // Live session with <native-view> must refuse behavior HMR explicitly.
        Path liveNv = copyUnique(nativeViewSo, staging, "nv-live.so");
        Path cand = copyUnique(gen1, staging, "nv-cand1.so");
        LakeportSession sNv = new LakeportSession(Lp2Client.fromModule(liveNv.toString()),
                new Wire2.Epoch(42, 1, 1), sched, rev -> true);
        check(sNv.start().installed(), "start live native-view");
        String err1 = null;
        try (LakeportSession.PreparedReplacement rep = sNv.prepareHotReplacement(Lp2Client.fromModule(cand.toString()), true)) {
            rep.commit();
        } catch (IllegalStateException expected) {
            err1 = expected.getMessage();
        }
        check(err1 != null && err1.contains("native-view adoption requires reconciliation"),
                "live native-view must refuse with explicit gate, got: " + err1);
        check(!sNv.isRetired() && sNv.terminal == null, "live native-view session stays intact");
        check(countMapped("nv-cand1.so") == 0, "refused candidate unloaded");
        sNv.dispose("done");
        Files.deleteIfExists(liveNv);
        Files.deleteIfExists(cand);

        // Candidate introducing <native-view> must refuse explicitly without harming live session.
        Path liveClean = copyUnique(gen0, staging, "nv-live-clean.so");
        Path candNv = copyUnique(nativeViewSo, staging, "nv-cand-nv.so");
        LakeportSession sClean = new LakeportSession(Lp2Client.fromModule(liveClean.toString()),
                new Wire2.Epoch(42, 1, 1), sched, rev -> true);
        check(sClean.start().installed(), "start clean");
        String err2 = null;
        try (LakeportSession.PreparedReplacement rep = sClean.prepareHotReplacement(Lp2Client.fromModule(candNv.toString()), true)) {
            rep.commit();
        } catch (IllegalStateException expected) {
            err2 = expected.getMessage();
        }
        check(err2 != null && err2.contains("native-view adoption requires reconciliation"),
                "candidate native-view must refuse with explicit gate, got: " + err2);
        check(!sClean.isRetired() && sClean.terminal == null, "clean live session stays intact");
        check(countMapped("nv-cand-nv.so") == 0, "refused native-view candidate unloaded");
        sClean.dispose("done");
        Files.deleteIfExists(liveClean);
        Files.deleteIfExists(candNv);
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 5 || args.length > 6) {
            throw new IllegalArgumentException(
                    "usage: HmrLifecyclePolicyTest <gen0.so> <gen1.so> <bad.so> <sticky.so> <nativeview.so> [staging]");
        }
        Path gen0 = Paths.get(args[0]).toAbsolutePath();
        Path gen1 = Paths.get(args[1]).toAbsolutePath();
        Path bad = Paths.get(args[2]).toAbsolutePath();
        Path sticky = Paths.get(args[3]).toAbsolutePath();
        Path nativeView = Paths.get(args[4]).toAbsolutePath();
        Path staging = args.length == 6 ? Paths.get(args[5]).toAbsolutePath() : gen0.getParent().resolve("staging");
        Files.createDirectories(staging);
        check(Lp2Native.ensureLoaded(), "Lp2Native load failed: " + Lp2Native.loadError());

        testJniRouteSafetyAndStickyPin(gen0, sticky, staging);
        testCancelableEffectsAndRebind(gen0, gen1, staging);
        testExplicitQuiescentRefusals(gen0, gen1, staging);
        testSupersededCandidateDisposal(gen0, gen1, staging);
        testNativeViewUnsupportedGate(gen0, gen1, nativeView, staging);

        // Also run the 120-swap soak with our synthetic gen0/gen1/bad modules.
        HmrReclamationSoakTest.main(new String[] {
            gen0.toString(), gen1.toString(), bad.toString(), staging.resolve("soak").toString()
        });

        System.out.println("PASS HmrLifecyclePolicyTest (synthetic C LpDevRuntimeApi fixtures; JNI route fail-closed + sticky pin + cancel-and-rebind + quiescent refusals + superseded disposal + native-view gate + stale callbacks + 120-swap soak)");
    }
}
