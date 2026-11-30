package dev.lakeport.runtime;

import dev.lakeport.runtime.session.HostEffects;

import java.math.BigInteger;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Deque;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Generic per-instance (glue ABI 5 / wire schema 3) session host for any Lakeport root, styled or not. Generalised from
 * experiments/taskboard-android-v1 HostBoard: the host epoch is configuration, nothing is keyed on app text, and
 * every installed public frame is split per docs 136 §1 so Reply2 ops and the `LPST` style patch are decoded
 * completely before either is applied, then applied together as one atomic commit.
 *
 * <p>Authority split: the compiled root owns all state, validation, view tree and styling decisions. This class
 * only encodes requests with the transport values the root last reported, copies outputs through
 * {@link Lp2Client}, mirrors the tree ({@link ViewMirror}) and the per-node style records, runs Ack/drain plumbing
 * and capacity grow-and-retry, forwards clicks / text / drag-and-drop ({@code named 2}) and answers released
 * save commands through a {@link StorageHook} ({@code named 1} ack) as well as typed host effects
 * ({@code moduleEpoch = 1} -> {@code named 5}). Any broken host invariant stops the session
 * (fail closed): no reply is ever synthesised and there is no Java fallback.
 * Not thread-safe: one thread (the Android main thread) drives it.
 */
public final class LakeportSession {
    public static final int DEFAULT_PUBLIC_CAP = 262144, DEFAULT_HELD_CAP = 262144;
    /** Standard inbound named messages. */
    public static final long NAMED_SAVE_ACK = 1, NAMED_DRAG_DROP = 2, NAMED_NAVIGATE = 3, NAMED_BACK = 4,
            NAMED_EFFECT_RESPONSE = 5, EFFECT_RESPONSE_ID = 5;
    public static final long SAVE_DELAY_MS = 120;
    private static final int KIND_CLICK = 0, KIND_INPUT = 1, ORIGIN_CAPTURED = 0;

    /** One atomic UI commit: the decoded Reply2 ops and the LPST patch of one installed frame. */
    public static final class Commit {
        public final List<Wire2.Op> ops;
        public final List<ViewMirror.Node> removed;
        public final boolean remount;

        Commit(List<Wire2.Op> ops, List<ViewMirror.Node> removed, boolean remount) {

            this.ops = ops;
            this.removed = removed;
            this.remount = remount;
        }
    }

    public interface Listener {
        /** After the mirror and style table reflect a whole installed frame. */
        void committed(LakeportSession s, Commit c);

        /** Any status change (terminal, refusal, saves). */
        void changed(LakeportSession s);
    }

    public interface Scheduler {
        void schedule(Runnable r, long delayMs);
    }

    /** Durable storage for released save commands; returns true once the revision is committed. */
    public interface StorageHook {
        boolean commitRevision(long revision);
    }

    public static final class Result {
        public String klass; // installed | refused | terminal | hostInvariant | error | initFailed | preflight
        public Wire2.Message message;
        public Wire2.Snapshot snapshot;
        public Wire2.Reject reject;
        public Result retry;
        public String detail;
        Commit commit; // delivered to the listener after the dispatch returns (never while busy)

        Result(String k) { klass = k; }

        public boolean installed() { return "installed".equals(klass) || (retry != null && retry.installed()); }
    }

    public static final class Stats {
        public long dispatches, installed, refused, retries, styledFrames, plainFrames, patchUpserts, patchRemoves,
                orphanStyleRecords, saveCommands, saveAcks, dragDrops, coincidentalTails,
                effectRequests, effectResponses;
    }

    public static final class State {
        public boolean started;
        public long generation, commit, nextSeq;
        public String phase, readiness, outcome;
    }

    public final Lp2Client client;
    public final Wire2.Epoch hostEpoch;
    public final ViewMirror mirror = new ViewMirror();
    public final State state = new State();
    public final Stats stats = new Stats();
    private final Deque<HostEffects.Request> pendingEffects = new ArrayDeque<HostEffects.Request>();
    public String terminal;
    public Wire2.Reject lastRefusal;
    public int maxPlumbing = 16;
    public boolean autoCapacityRetry = true;
    public int publicCap = DEFAULT_PUBLIC_CAP, heldCap = DEFAULT_HELD_CAP;

    private final Scheduler scheduler;
    private final dev.lakeport.runtime.plugin.LakeportPluginRegistry pluginRegistry;
    private final HostEffects.Executor effectsExecutor;
    private final StorageHook storage;
    private HostEffects.Platform effectPlatform;
    private Listener listener;
    private boolean busy;
    private volatile boolean retired;
    private boolean staged, stagingBoot, stagingAllowCommands;
    private final List<Long> stagedSaves = new ArrayList<Long>();
    private final List<HostEffects.Request> stagedEffects = new ArrayList<HostEffects.Request>();
    private long pendingRev, lastAcked;
    private boolean saveScheduled;

    public LakeportSession(Lp2Client client, Wire2.Epoch hostEpoch, Scheduler scheduler, StorageHook storage) {
        this(client, hostEpoch, scheduler, storage, dev.lakeport.runtime.plugin.LakeportPluginRegistry.getInstance());
    }

    public LakeportSession(Lp2Client client, Wire2.Epoch hostEpoch, Scheduler scheduler, StorageHook storage,
            dev.lakeport.runtime.plugin.LakeportPluginRegistry pluginRegistry) {
        if (client == null || hostEpoch == null || scheduler == null || storage == null)
            throw new IllegalArgumentException("client, epoch, scheduler and storage are required");
        this.client = client;
        this.hostEpoch = hostEpoch;
        this.scheduler = scheduler;
        this.storage = storage;
        this.pluginRegistry = pluginRegistry != null
                ? pluginRegistry
                : dev.lakeport.runtime.plugin.LakeportPluginRegistry.getInstance();
        this.effectsExecutor = new HostEffects.Executor(this.pluginRegistry);
    }

    public void setListener(Listener l) { listener = l; }

    public void setEffectPlatform(HostEffects.Platform platform) {
        this.effectPlatform = platform;
    }

    public HostEffects.Platform effectPlatform() { return effectPlatform; }

    /** True if this session has been retired or disposed. */
    public boolean isRetired() { return retired; }

    /** True if any queued or in-flight effect exists on this session's executor. */
    public boolean hasInFlightEffects() { return !pendingEffects.isEmpty() || effectsExecutor.hasInFlightEffects(); }

    /**
     * Returns {@code null} if all pending/in-flight effects are safe to cancel cooperatively
     * on HMR cutover (timers, local KV reads, read-only HTTP GET/HEAD/OPTIONS), or an explicit
     * quiescent refusal reason otherwise.
     */
    public String hotReplacementEffectBlocker() {
        for (HostEffects.Request eff : pendingEffects) {
            if (!eff.isCancelableForHmr()) {
                return "pending " + eff.hmrCategory() + " requires quiescence before HMR";
            }
        }
        return effectsExecutor.hotReplacementBlocker();
    }

    private static boolean isNativeViewElement(ViewMirror.Node node) {
        if (node == null || node.element == null || node.element.length == 0) return false;
        Object content = node.element[0];
        if (!(content instanceof Object[])) return false;
        Object[] arr = (Object[]) content;
        return arr.length > 0 && arr[0] instanceof Number && ((Number) arr[0]).intValue() == 5;
    }

    /** Current style record of a node, or null (unstyled). */


    /* ------------------------------ lifecycle ------------------------------ */

    public Result start() {
        if (state.started) throw new IllegalStateException("already started");
        Lp2Client.Init r = client.init();
        if (!r.ok) {
            stop("init:" + r.statusName);
            changed();
            Result res = new Result("initFailed");
            res.detail = r.statusName;
            return res;
        }
        state.started = true;
        return send(Wire2.Payload.of("initialize"), false);
    }

    /** A staged replacement has no listener, executes no commands and cannot accept
     * user input. The owner must build its private frame before commit(). All work
     * stays on the session thread. Any intervening old dispatch invalidates the cut. */
    public final class PreparedReplacement implements AutoCloseable {
        public final LakeportSession candidate;
        private final Thread owner = Thread.currentThread();
        private final int oldToken, candidateToken;
        private final boolean reconcileEffects;
        private boolean finished;
        private PreparedReplacement(LakeportSession candidate, int oldToken, boolean reconcileEffects) {
            this.candidate = candidate; this.oldToken = oldToken;
            this.reconcileEffects = reconcileEffects;
            candidateToken = candidate.client.token();
        }
        public LakeportSession commit() {
            if (finished || owner != Thread.currentThread()) throw new IllegalStateException("stale replacement owner");
            requireHotQuiescence(reconcileEffects);
            if (client.token() != oldToken || candidate.client.token() != candidateToken || candidate.terminal != null)
                throw new IllegalStateException("replacement cut changed during frame preparation");
            finished = true;
            candidate.staged = false;
            candidate.stagingAllowCommands = false;
            // Retire the old callback target and cooperatively cancel superseded
            // cancelable timers/reads/read-only HTTP before closing native owners
            // and unloading the superseded .so.
            listener = null;
            pendingEffects.clear();
            dispose("hot replacement");
            if (reconcileEffects) {
                for (long rev : candidate.stagedSaves) candidate.queueSave(rev);
                candidate.stagedSaves.clear();
                for (HostEffects.Request eff : candidate.stagedEffects) candidate.pendingEffects.addLast(eff);
                candidate.stagedEffects.clear();
                candidate.drainPendingEffects();
            }
            return candidate;
        }
        @Override public void close() {
            if (owner != Thread.currentThread()) throw new IllegalStateException("wrong replacement owner");
            if (!finished) { finished = true; candidate.dispose("candidate rejected"); }
        }
    }

    private void requireHotQuiescence(boolean reconcileEffects) {
        if (!state.started || retired || terminal != null || staged || busy || pendingPlumbing() != null
                || !"idle".equals(state.phase) || savesInFlight()
                || (!reconcileEffects && (!pendingEffects.isEmpty() || effectsExecutor.hasInFlightEffects())))
            throw new IllegalStateException("hot replacement requires an idle, acknowledged session");
        // Until native-view adoption has generation-independent reconciliation, refusal
        // is safer than discarding an external native view owner.
        for (ViewMirror.Node root : mirror.roots()) for (ViewMirror.Node node : mirror.preorder(root.id))
            if (isNativeViewElement(node))
                throw new IllegalStateException("native-view adoption requires reconciliation");
        if (!reconcileEffects && stats.effectRequests != 0)
            throw new IllegalStateException("effect reconciliation is required before replacing this session");
        if (reconcileEffects) {
            String blocker = hotReplacementEffectBlocker();
            if (blocker != null) throw new IllegalStateException(blocker);
        }
    }

    /** Takes ownership of a freshly allocated, uninitialized module client even on
     * failure. Strict mode refuses sessions with prior/in-flight effects or candidate
     * initialization commands. */
    public PreparedReplacement prepareHotReplacement(Lp2Client freshClient) {
        return prepareHotReplacement(freshClient, false);
    }

    /** Takes ownership of a freshly allocated, uninitialized module client even on
     * failure. When reconcileEffects is true, cancelable superseded effects (timers,
     * local KV reads, read-only HTTP GET/HEAD/OPTIONS) are cooperatively cancelled at
     * commit() and candidate initialization effects are rebound on the adopted
     * generation after cutover; non-cancelable effects (remote HTTP writes, local
     * writes, WebSockets, plugins, saves) fail closed with an explicit quiescent refusal. */
    public PreparedReplacement prepareHotReplacement(Lp2Client freshClient, boolean reconcileEffects) {
        if (freshClient == null) throw new NullPointerException("fresh client");
        if (freshClient == client) throw new IllegalArgumentException("a fresh instance is required");
        LakeportSession next = null;
        try {
            requireHotQuiescence(reconcileEffects);
            if (hostEpoch.reload < 1 || hostEpoch.reload >= 0xffffffffL)
                throw new IllegalStateException("reload epoch exhausted");
            byte[] canonical = client.checkpoint();
            int token = client.token();
            next = new LakeportSession(freshClient,
                    new Wire2.Epoch(hostEpoch.owner,hostEpoch.lifetime,hostEpoch.reload+1),
                    scheduler,storage,pluginRegistry);
            next.effectPlatform = effectPlatform;
            next.staged = true;
            next.stagingAllowCommands = reconcileEffects;
            Lp2Client.Init initialized = freshClient.init();
            if (!initialized.ok || freshClient.restore(canonical,next.hostEpoch.reload) != Lp2Client.OK)
                throw new IllegalStateException("candidate cannot restore canonical state");
            next.state.started = true;
            next.stagingBoot = true;
            Result boot;
            try { boot = next.send(Wire2.Payload.of("initialize"), false); }
            finally { next.stagingBoot = false; }
            if (!boot.installed() || next.terminal != null || next.pendingPlumbing() != null
                    || !"idle".equals(next.state.phase) || next.savesInFlight()
                    || (!reconcileEffects && !next.pendingEffects.isEmpty()))
                throw new IllegalStateException("candidate initialization refused: " + next.terminal);
            return new PreparedReplacement(next, token, reconcileEffects);
        } catch (RuntimeException | Error failure) {
            if (next != null) next.dispose("candidate rejected");
            else { freshClient.dispose(); freshClient.release(); }
            throw failure;
        }
    }

    private Lp2Client.Init disposedResult;
    public Lp2Client.Init dispose(String reason) {
        if (disposedResult != null) return disposedResult;
        retired = true;
        saveScheduled = false;
        if (terminal == null) terminal = "disposed:" + reason;
        effectsExecutor.close();
        pendingEffects.clear();
        stagedSaves.clear();
        stagedEffects.clear();
        Lp2Client.Init r = client.dispose();
        client.release();
        mirror.close();
        disposedResult = r;
        if (terminal == null) terminal = "disposed:" + reason;
        changed();
        return r;
    }

    /* ------------------------------ user actions ------------------------------ */

    public Result event(long serial,NativeWire.Event event) {
        Wire2.Payload p=Wire2.Payload.capture(serial,state.generation);p.event=event;return send(p,false);
    }

    public Result press(long serial) {
        Wire2.Payload p = Wire2.Payload.capture(serial, state.generation);
        p.kind = KIND_CLICK;
        p.origin = ORIGIN_CAPTURED;
        p.text = "";
        return send(p, false);
    }

    public Result input(long serial, String text) {
        if(terminal!=null){Result r=new Result("terminal");r.detail=terminal;return r;}
        try { mirror.observeInput(serial,state.generation,text); }
        catch(RuntimeException e) { return invariant("inputObservation",e); }
        Wire2.Payload p = Wire2.Payload.capture(serial, state.generation);
        p.kind = KIND_INPUT;
        p.origin = ORIGIN_CAPTURED;
        p.text = text;
        return send(p, false);
    }

    public Result sendNamed(long messageId, byte[] payload) { return send(Wire2.Payload.named(messageId, payload), false); }

    public Result named(long messageId, byte[] payload) { return sendNamed(messageId, payload); }

    /** docs 136 §1.2: {@code named 2}, DataCodec {@code (prod nat nat, pair (nat drag) (nat drop))}, module epoch 0. */
    public static byte[] encodeDragDrop(long dragPayloadId, long dropZoneId) {
        return Wire2.encodeDataPayload(BigInteger.ZERO, Wire2.Code.prod(Wire2.Code.NAT, Wire2.Code.NAT),
                Wire2.Term.pair(Wire2.Term.nat(dragPayloadId), Wire2.Term.nat(dropZoneId)));
    }

    /** Inverse of {@link #encodeDragDrop} (tests / telemetry); throws on any other shape. */
    public static long[] decodeDragDrop(byte[] bytes) {
        Wire2.DataPayload p = Wire2.decodeDataPayload(bytes);
        if (p.moduleEpoch.signum() != 0 || !p.code.eq(Wire2.Code.prod(Wire2.Code.NAT, Wire2.Code.NAT)) || !p.term.tag.equals("pair")
                || !p.term.a.tag.equals("nat") || !p.term.b.tag.equals("nat"))
            throw new IllegalStateException("not a drag-and-drop payload");
        return new long[] {p.term.a.n.longValue(), p.term.b.n.longValue()};
    }

    public Result drop(long dragPayloadId, long dropZoneId) {
        stats.dragDrops++;
        return sendNamed(NAMED_DRAG_DROP, encodeDragDrop(dragPayloadId, dropZoneId));
    }

    /** Router deep-link / URL navigation ({@code named 3}): DataCodec {@code (.string, .string url)}, module epoch 0. */
    public static byte[] encodeNavigate(String url) {
        return Wire2.encodeDataPayload(BigInteger.ZERO, Wire2.Code.STRING, Wire2.Term.string(url == null ? "/" : url));
    }

    public static String decodeNavigate(byte[] bytes) {
        Wire2.DataPayload p = Wire2.decodeDataPayload(bytes);
        if (p.moduleEpoch.signum() != 0 || !p.code.tag.equals("string") || !p.term.tag.equals("string"))
            throw new IllegalStateException("not a router navigate payload");
        return p.term.s;
    }

    /** Router back action ({@code named 4}): DataCodec {@code (.unit, .unit)}, module epoch 0. */
    public static byte[] encodeBack() {
        return Wire2.encodeDataPayload(BigInteger.ZERO, Wire2.Code.UNIT, Wire2.Term.unit());
    }

    public Result navigate(String url) {
        return sendNamed(NAMED_NAVIGATE, encodeNavigate(url));
    }

    public Result back() {
        return sendNamed(NAMED_BACK, encodeBack());
    }

    /* ------------------------------ saves ------------------------------ */

    /** Released save command: DataCodec {@code (.nat, .nat rev)} under module epoch 0. Throws for anything else. */
    public static long decodeSaveCommand(byte[] bytes) {
        Wire2.DataPayload p = Wire2.decodeDataPayload(bytes);
        if (p.moduleEpoch.signum() != 0 || !p.code.tag.equals("nat") || !p.term.tag.equals("nat"))
            throw new IllegalStateException("unsupported held command (only (.nat, .nat rev) save commands are standard)");
        if (p.term.n.signum() < 0 || p.term.n.bitLength() > 63) throw new IllegalStateException("save revision out of range");
        return p.term.n.longValue();
    }

    public static byte[] encodeSaveAck(long rev) {
        return Wire2.encodeDataPayload(BigInteger.ZERO, Wire2.Code.NAT, Wire2.Term.nat(rev));
    }

    private void queueSave(long rev) {
        if (retired || terminal != null) return;
        stats.saveCommands++;
        if (rev > pendingRev) pendingRev = rev;
        if (saveScheduled) return;
        saveScheduled = true;
        scheduler.schedule(this::saveTimerFired, SAVE_DELAY_MS);
    }

    private void saveTimerFired() {
        saveScheduled = false;
        if (retired || terminal != null) return;
        try {
            sendSaveAck();
        } catch (RuntimeException e) {
            stop("host:" + e.getMessage());
            changed();
        }
    }

    private Result sendSaveAck() {
        if (retired || terminal != null) return null;
        long rev = pendingRev;
        if (rev <= lastAcked) return null;
        if (!storage.commitRevision(rev)) {
            // Not durable yet: do not acknowledge; try again shortly.
            if (!retired && terminal == null && !saveScheduled) {
                saveScheduled = true;
                scheduler.schedule(this::saveTimerFired, SAVE_DELAY_MS);
            }
            return null;
        }
        if (retired || terminal != null) return null;
        Result r = send(Wire2.Payload.named(NAMED_SAVE_ACK, encodeSaveAck(rev)), false);
        if (r.installed()) {
            lastAcked = rev;
            stats.saveAcks++;
        } else if ("refused".equals(r.klass) && !retired && terminal == null && !saveScheduled) {
            saveScheduled = true;
            scheduler.schedule(this::saveTimerFired, SAVE_DELAY_MS);
        }
        return r;
    }

    public boolean savesInFlight() { return saveScheduled || pendingRev > lastAcked; }

    public long lastAckedRevision() { return lastAcked; }

    /* ------------------------------ plumbing ------------------------------ */

    public String pendingPlumbing() {
        if (retired || terminal != null || !state.started) return null;
        String p = state.phase;
        if ("awaitAck".equals(p) || "awaitRemountAck".equals(p)) return "ack";
        if ("idle".equals(p) && "drainObserver".equals(state.readiness)) return "drain";
        return null;
    }

    private void runPlumbing() {
        for (int i = 0; i < maxPlumbing; i++) {
            String p = pendingPlumbing();
            if (p == null) return;
            Result r = p.equals("ack") ? send(Wire2.Payload.ack(state.generation, state.commit), true)
                    : send(Wire2.Payload.of("drain"), true);
            if (!"installed".equals(r.klass)) return;
        }
    }

    /* ------------------------------ dispatch ------------------------------ */

    private Result send(Wire2.Payload payload, boolean plumbing) {
        if (staged && !stagingBoot) throw new IllegalStateException("candidate is not admitted");
        if (retired || terminal != null) {
            Result t = new Result("terminal");
            t.detail = terminal != null ? terminal : "retired";
            return t;
        }
        byte[] request = Wire2.encodeRequest2(new Wire2.Request(hostEpoch, state.nextSeq, payload));
        return dispatch(request, payload != null ? payload.type : null, publicCap, heldCap, plumbing, false);
    }

    private Result dispatch(byte[] request, String payloadType, int pubCap, int hCap, boolean plumbing, boolean retry) {
        if (retired || terminal != null) {
            Result t = new Result("terminal");
            t.detail = terminal != null ? terminal : "retired";
            return t;
        }
        if (busy) throw new IllegalStateException("dispatch is not reentrant");
        long seq = state.nextSeq;
        busy = true;
        Result result;
        try {
            stats.dispatches++;
            Lp2Client.Dispatch d = client.dispatch(request, pubCap, hCap);
            if ("installed".equals(d.klass)) result = installed(d, seq);
            else if ("refused".equals(d.klass)) result = refused(d, payloadType);
            else {
                if ("preflight".equals(d.klass)) {
                    result = new Result("preflight");
                } else {
                    stop("dispatch:" + d.statusName + (d.hostContract != null ? ":" + d.hostContract : ""));
                    result = new Result(d.klass == null ? "error" : d.klass);
                }
                result.detail = d.statusName;
            }
        } finally {
            busy = false;
        }
        if (result.commit != null) deliver(result);
        if ("installed".equals(result.klass) && !plumbing && !retired && terminal == null) {
            runPlumbing();
            drainPendingEffects();
        }
        if ("refused".equals(result.klass) && result.reject != null && "capacity".equals(result.reject.kind) && autoCapacityRetry
                && !retry && !retired && terminal == null) {
            stats.retries++;
            if (result.reject.needPublic > Wire2.RAW_MAX_BYTES || result.reject.needHeld > Wire2.RAW_MAX_BYTES) return result;
            int np = (int) Math.max(pubCap, result.reject.needPublic);
            int nh = (int) Math.max(hCap, result.reject.needHeld);
            publicCap = np;
            heldCap = nh;
            result.retry = dispatch(request, payloadType, np, nh, plumbing, true);
            if ("installed".equals(result.retry.klass) && !plumbing && !retired && terminal == null) {
                runPlumbing();
                drainPendingEffects();
            }
        }
        if (!plumbing) changed();
        return result;
    }

    private void drainPendingEffects() {
        while (!pendingEffects.isEmpty() && !retired && terminal == null) {
            HostEffects.Request eff = pendingEffects.pollFirst();
            if (eff == null) break;
            stats.effectRequests++;
            effectsExecutor.execute(eff, effectPlatform, scheduler, this::deliverEffectResponse);
        }
    }

    private void deliverEffectResponse(int messageId, byte[] responseBytes) {
        deliverEffectResponse(messageId, responseBytes, 64);
    }

    private void deliverEffectResponse(int messageId, byte[] responseBytes, int attempts) {
        if (retired || terminal != null) return;
        if (busy) {
            if (attempts == 0) {
                stop("host:terminal effect response delivery exhausted");
                changed();
                return;
            }
            scheduler.schedule(() -> deliverEffectResponse(messageId, responseBytes, attempts - 1), 8L);
            return;
        }
        try {
            Result r = send(Wire2.Payload.named(messageId, responseBytes), false);
            if (r.installed()) {
                stats.effectResponses++;
            } else if (!retired && terminal == null) {
                stop("host:terminal effect response refused");
                changed();
            }
        } catch (RuntimeException e) {
            if (!retired) {
                stop("host:" + e.getMessage());
                changed();
            }
        }
    }

    private Result installed(Lp2Client.Dispatch d, long seq) {
        Wire2.Message message;
        Wire2.Snapshot snapshot;
        try {
            message = Wire2.decodeReply2(d.publicBytes);
            snapshot = Wire2.decodeSnapshotOptional(d.heldBytes);
        } catch (RuntimeException e) {
            return invariant("decode", e);
        }
        Wire2.Header h = message.header;
        if (!h.epoch.same(hostEpoch)) return invariant("epoch", new IllegalStateException("reply epoch differs"));
        if (h.nextTransportSeq != ((seq + 1) & 0xffffffffL))
            return invariant("sequence", new IllegalStateException("nextTransportSeq " + h.nextTransportSeq + " after " + seq));
        if (!heldBinds(h, snapshot, seq, hostEpoch))
            return invariant("heldBinding", new IllegalStateException("held snapshot does not bind to the reply header"));
        // Decode every released command before mutating anything (atomic commit).
        List<Long> saves = new ArrayList<Long>();
        List<HostEffects.Request> effects = new ArrayList<HostEffects.Request>();
        for (Wire2.Presented img : message.presented) {
            try {
                HostEffects.Request eff = HostEffects.tryDecodeRequest(img.bytes);
                if (eff != null) {
                    effects.add(eff);
                } else {
                    saves.add(decodeSaveCommand(img.bytes));
                }
            } catch (RuntimeException e) {
                return invariant("command", e);
            }
        }
        if (staged && (!saves.isEmpty() || !effects.isEmpty())) {
            if (!stagingAllowCommands)
                return invariant("candidateCommands", new IllegalStateException("staged commands require reconciliation"));
        }
        boolean remount = "remounting".equals(h.outcome);
        List<ViewMirror.Node> removed = new ArrayList<ViewMirror.Node>();
        try {
            removed.addAll(mirror.install(d.publicBytes,remount));
        } catch (RuntimeException e) {
            return invariant("tree", e);
        }
        if (staged) {
            for (ViewMirror.Node root : mirror.roots()) for (ViewMirror.Node node : mirror.preorder(root.id))
                if (isNativeViewElement(node))
                    return invariant("candidateNativeView", new IllegalStateException("native-view adoption requires reconciliation"));
        }
        state.generation = h.generation;
        state.commit = h.hostDeliveryCommit;
        state.nextSeq = h.nextTransportSeq;
        state.phase = h.phase;
        state.readiness = h.readiness;
        state.outcome = h.outcome;
        stats.installed++;
        if (staged && stagingAllowCommands) {
            stagedSaves.addAll(saves);
            stagedEffects.addAll(effects);
        } else {
            for (long rev : saves) queueSave(rev);
            for (HostEffects.Request eff : effects) pendingEffects.addLast(eff);
        }
        if ("retired".equals(h.outcome) || "retired".equals(h.phase)) {
            stop("retired");
            dispose("retired");
        }
        Result r = new Result("installed");
        r.message = message;
        r.snapshot = snapshot;
        r.commit = new Commit(message.ops, removed, remount);
        return r;
    }

    static boolean heldBinds(Wire2.Header h, Wire2.Snapshot snapshot, long seq, Wire2.Epoch epoch) {
        if (snapshot == null) return h.held == null;
        if (h.held == null) return false;
        Wire2.Binding b = snapshot.binding;
        // The application clock is independent of the presentation/held clock.
        return b.count == h.held.count && b.requestSeq == seq && b.generation == h.generation
                && b.presentationCommit == h.hostDeliveryCommit && b.presentationCommit == h.held.commitId
                && b.hostEpoch.same(epoch);
    }

    /**
     * Hands one committed frame to the renderer after the dispatch returned, so a widget callback fired while
     * applying it (e.g. a text watcher) can dispatch again instead of tripping the non-reentrancy guard.
     */
    private void deliver(Result r) {
        Commit c = r.commit;
        r.commit = null;
        if (listener == null) return;
        try {
            listener.committed(this, c);
        } catch (RuntimeException e) {
            Result inv = invariant("render", e);
            r.klass = inv.klass;
            r.detail = inv.detail;
        }
    }

    private Result refused(Lp2Client.Dispatch d, String payloadType) {
        Wire2.Reject reason;
        try {
            reason = Wire2.decodeRejectX(d.publicBytes);
        } catch (RuntimeException e) {
            return invariant("rejectDecode", e);
        }
        stats.refused++;
        lastRefusal = reason;
        Result r = new Result("refused");
        r.reject = reason;
        if ("commandTooMany".equals(reason.kind) || "commandTotalTooLarge".equals(reason.kind)) {
            r.detail = reason.describe(payloadType);
            System.err.println("[lakeport-android] " + r.detail);
        }
        return r;
    }

    private Result invariant(String kind, RuntimeException e) {
        stop("hostInvariant:" + kind + ":" + e.getMessage());
        if (client.lifecycle() == Lp2Client.READY) dispose("hostInvariant:" + kind);
        Result r = new Result("hostInvariant");
        r.detail = kind + ": " + e.getMessage();
        return r;
    }

    private void stop(String reason) {
        if (terminal == null) terminal = reason;
    }

    private void changed() {
        if (listener == null) return;
        try {
            listener.changed(this);
        } catch (RuntimeException ignored) {
            // UI status callbacks never affect session state.
        }
    }
}
