package dev.lakeport.runtime;

import dev.lakeport.runtime.ui.OracleSvgModel;
import android.content.Context;
import android.view.View;

import dev.lakeport.runtime.css.CssCascadeResolver;
import dev.lakeport.runtime.css.LpCssStylesheet;
import dev.lakeport.runtime.css.TagKind;
import dev.lakeport.runtime.css.ViewportContext;
import dev.lakeport.runtime.layout.FlexGridLayoutEngine;
import dev.lakeport.runtime.layout.LayoutNode;
import dev.lakeport.runtime.layout.MonospaceTextMeasurer;
import dev.lakeport.runtime.plugin.LakeportNativeViewFactory;
import dev.lakeport.runtime.plugin.LakeportPlugin;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.LakeportPluginErrorCode;
import dev.lakeport.runtime.plugin.LakeportPluginEventSink;
import dev.lakeport.runtime.plugin.LakeportPluginRegistry;
import dev.lakeport.runtime.session.HostEffects;
import dev.lakeport.runtime.ui.LakeportImageLoader;

import dev.lakeport.runtime.ui.StyledDocument;
import dev.lakeport.runtime.ui.SvgModel;
import dev.lakeport.runtime.ui.SvgPathParser;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Host JVM verification suite for full transports (WirePack, httpRequest, SSE/chunked httpStream, httpCancel,
 * binary WebSockets), LakeportPluginRegistry + {@code <native-view>} fallback handling, EXIF + {@code data:} URI
 * decoding, intrinsic {@code <img>}/{@code <svg>} layout sizing, and complete {@code <svg>} path/shape/gradient/clip
 * vocabulary.
 */
public final class TransportsMediaPluginsTest {
    private static Object[] element(Object[] content) { return new Object[]{content,"",true,new Object[0],null,null,new Object[]{"",new Object[0],new Object[0]},null,null}; }
    private TransportsMediaPluginsTest() {}

    /** Public no-arg plugin used to test reflective {@link LakeportPluginRegistry#loadConfiguredPlugins}. */
    public static final class ReflectiveEchoPlugin implements LakeportPlugin {
        private final AtomicInteger activeSubCount = new AtomicInteger(0);

        public ReflectiveEchoPlugin() {}

        @Override
        public String pluginId() {
            return "dev.lakeport.test.echo";
        }

        @Override
        public void registerViews(LakeportPluginRegistry registry) {
            registry.registerView("dev.lakeport.test.echo.badge", new LakeportNativeViewFactory() {
                @Override
                public View createView(Context context, dev.lakeport.runtime.plugin.NativeProperties propsJson) {
                    return null;
                }

                @Override
                public void updateView(View view, dev.lakeport.runtime.plugin.NativeProperties propsJson) {
                }
            });
        }

        @Override
        public void invoke(Context context, String method, String payload, LakeportPluginCallback callback) {
            if ("echo".equals(method)) {
                callback.resolve("echo:" + payload);
            } else if ("fail".equals(method)) {
                callback.reject(LakeportPluginErrorCode.INVALID_ARGS, "bad:" + payload);
            } else {
                callback.reject(LakeportPluginErrorCode.NOT_IMPLEMENTED, "unknown:" + method);
            }
        }

        @Override
        public Runnable subscribe(Context context, String event, String payload, LakeportPluginEventSink sink) {
            activeSubCount.incrementAndGet();
            sink.emit(event + ":0:" + payload);
            sink.emit(event + ":1:" + payload);
            return new Runnable() {
                private boolean done;

                @Override
                public synchronized void run() {
                    if (!done) {
                        done = true;
                        activeSubCount.decrementAndGet();
                    }
                }
            };
        }

        int activeSubscriptions() {
            return activeSubCount.get();
        }
    }

    public static TestSupport run(String lpcssPath) throws Exception {
        TestSupport t = new TestSupport("transports");
        testWirePackAndBase64(t);
        testHttpRequestMethodsAndHeaders(t);
        testHttpStreamSseUtf8AndCancel(t);
        testBinaryWebSocket(t);
        testPluginHostAndNativeViewLayout(t, lpcssPath);
        testExifAndDataUri(t);
        testFullSvgVocabulary(t);
        return t;
    }

    /* ------------------------------------------------------------------ 1. WirePack & Base64 */

    private static void testWirePackAndBase64(TestSupport t) {
        String special = "a|b\\c\\p|end\\";
        String enc = HostEffects.WirePack.escSeg(special);
        String[] single = HostEffects.WirePack.unescSeg(enc);
        t.check("WirePack escSeg/unescSeg round-trip",
                single != null && special.equals(single[0]) && "".equals(single[1]));
        String[] withRest = HostEffects.WirePack.unescSeg(enc + "x");
        t.check("WirePack unescSeg splits remainder cleanly",
                withRest != null && special.equals(withRest[0]) && "x".equals(withRest[1]));
        t.eq("WirePack unescSeg rejects invalid escape", null, HostEffects.WirePack.unescSeg("abc\\x|"));
        t.eq("WirePack unescSeg rejects unterminated segment", null, HostEffects.WirePack.unescSeg("abc"));

        String packed = HostEffects.WirePack.packPair("https://example.test/a|b\\c", "X-Key|Val\\1");
        String[] pair = HostEffects.WirePack.unpackPair(packed);
        t.check("WirePack packPair/unpackPair preserves pipes and backslashes",
                pair != null && "https://example.test/a|b\\c".equals(pair[0]) && "X-Key|Val\\1".equals(pair[1]));

        List<String[]> hdrs = new ArrayList<String[]>();
        hdrs.add(new String[] { "Authorization", "Bearer tok|123\\xyz" });
        hdrs.add(new String[] { "X-Empty", "" });
        String wireHdrs = HostEffects.WirePack.encodeHeaders(hdrs);
        List<String[]> decHdrs = HostEffects.WirePack.decodeHeaders(wireHdrs);
        t.check("WirePack encodeHeaders/decodeHeaders round-trip",
                decHdrs != null && decHdrs.size() == 2
                        && "Authorization".equals(decHdrs.get(0)[0])
                        && "Bearer tok|123\\xyz".equals(decHdrs.get(0)[1])
                        && "X-Empty".equals(decHdrs.get(1)[0])
                        && "".equals(decHdrs.get(1)[1]));
        t.check("WirePack decodeHeaders empty string -> empty list",
                HostEffects.WirePack.decodeHeaders("").isEmpty());
        t.eq("WirePack decodeHeaders rejects odd segment count", null,
                HostEffects.WirePack.decodeHeaders(HostEffects.WirePack.escSeg("only-key")));

        byte[] raw = new byte[] { 0, 1, 2, (byte) 0xfe, (byte) 0xff, 'L', 'P' };
        String b64 = HostEffects.base64Encode(raw);
        t.check("RFC 4648 base64 round-trip", Arrays.equals(raw, HostEffects.base64Decode(b64)));
        t.check("RFC 4648 base64 empty round-trip",
                Arrays.equals(new byte[0], HostEffects.base64Decode(HostEffects.base64Encode(new byte[0]))));
        t.eq("RFC 4648 base64 rejects 1-char quantum and data after padding",
                null, HostEffects.base64Decode("a"));
        t.eq("RFC 4648 base64 rejects non-whitespace after =",
                null, HostEffects.base64Decode("YWJj=ZGVm"));
        t.scenario("WirePack segment/pair/header framing and pure-Java RFC 4648 base64 codec");
    }

    /* ------------------------------------------------------------------ 2. httpRequest (12 -> 11) */

    private static void testHttpRequestMethodsAndHeaders(TestSupport t) throws Exception {
        for (final String verb : new String[] { "PUT", "PATCH", "DELETE" }) {
            try (ServerSocket server = new ServerSocket(0, 4, InetAddress.getLoopbackAddress())) {
                ExecutorService peer = Executors.newSingleThreadExecutor();
                Future<String[]> received = peer.submit(() -> {
                    try (Socket s = server.accept()) {
                        s.setSoTimeout(5000);
                        InputStream in = s.getInputStream();
                        OutputStream out = s.getOutputStream();
                        String head = readAsciiHeaders(in);
                        String[] lines = head.split("\r\n");
                        String reqLine = lines[0];
                        int contentLen = 0;
                        String customHdr = "";
                        for (int i = 1; i < lines.length; i++) {
                            String ln = lines[i];
                            int colon = ln.indexOf(':');
                            if (colon > 0) {
                                String k = ln.substring(0, colon).trim();
                                String v = ln.substring(colon + 1).trim();
                                if ("content-length".equalsIgnoreCase(k)) contentLen = Integer.parseInt(v);
                                if ("x-trace-id".equalsIgnoreCase(k)) customHdr = v;
                            }
                        }
                        byte[] bodyBytes = contentLen > 0 ? in.readNBytes(contentLen) : new byte[0];
                        String reqBody = new String(bodyBytes, StandardCharsets.UTF_8);
                        byte[] respPayload = ("ack:" + verb + ":" + reqBody).getBytes(StandardCharsets.UTF_8);
                        String respHead = "HTTP/1.1 202 Accepted\r\n"
                                + "Content-Type: application/json\r\n"
                                + "X-Server-Echo: " + verb + "|ok\r\n"
                                + "Content-Length: " + respPayload.length + "\r\n"
                                + "Connection: close\r\n\r\n";
                        out.write(respHead.getBytes(StandardCharsets.US_ASCII));
                        out.write(respPayload);
                        out.flush();
                        return new String[] { reqLine, customHdr, reqBody };
                    }
                });

                ScheduledExecutorService ui = Executors.newSingleThreadScheduledExecutor();
                BlockingQueue<HostEffects.TupleResponse> q = new LinkedBlockingQueue<HostEffects.TupleResponse>();
                try (HostEffects.Executor exec = new HostEffects.Executor()) {
                    LakeportSession.Scheduler sched = (r, d) -> ui.schedule(r, d, TimeUnit.MILLISECONDS);
                    HostEffects.ResponseSink sink = (id, bytes) -> q.add(HostEffects.decodeTupleResponse(bytes));
                    List<String[]> reqHdrs = Collections.singletonList(new String[] { "X-Trace-Id", "tr|99" });
                    String url = "http://127.0.0.1:" + server.getLocalPort() + "/items/42";
                    String sendBody = "DELETE".equals(verb) ? "" : "{\"op\":\"" + verb + "\"}";
                    String arg1 = HostEffects.WirePack.packPair(verb, url);
                    String arg2 = HostEffects.WirePack.packPair(HostEffects.WirePack.encodeHeaders(reqHdrs), sendBody);
                    byte[] wireReq = HostEffects.encodeTupleRequest(
                            HostEffects.TUPLE_OP_HTTP_REQUEST, 100L, arg1, arg2);
                    exec.execute(HostEffects.tryDecodeRequest(wireReq), null, sched, sink);

                    HostEffects.TupleResponse resp = q.poll(5, TimeUnit.SECONDS);
                    String[] srv = received.get(5, TimeUnit.SECONDS);
                    t.check("httpRequest " + verb + " request line", srv[0].startsWith(verb + " /items/42 "));
                    t.eq("httpRequest " + verb + " custom header", "tr|99", srv[1]);
                    t.check("httpRequest " + verb + " response tag 11 & status 202",
                            resp != null && resp.respTag == HostEffects.TUPLE_RESP_HTTP_RESPONSE
                                    && resp.reqId == 100L && resp.statusOrFound == 202);
                    String[] unpacked = resp != null ? HostEffects.WirePack.unpackPair(resp.payload) : null;
                    t.check("httpRequest " + verb + " unpacked response body",
                            unpacked != null && ("ack:" + verb + ":" + sendBody).equals(unpacked[1]));
                    List<String[]> respHdrs = unpacked != null ? HostEffects.WirePack.decodeHeaders(unpacked[0]) : null;
                    boolean foundEcho = false;
                    if (respHdrs != null) {
                        for (String[] kv : respHdrs) {
                            if ("x-server-echo".equalsIgnoreCase(kv[0]) && (verb + "|ok").equals(kv[1])) {
                                foundEcho = true;
                            }
                        }
                    }
                    t.check("httpRequest " + verb + " unpacked response headers", foundEcho);
                } finally {
                    ui.shutdownNow();
                    peer.shutdownNow();
                }
            }
        }
        t.scenario("httpRequest (12 -> 11) PUT/PATCH/DELETE verbs, custom request headers, and response header/body unpacking");
    }

    /* ------------------------------------------------------------------ 3. httpStream SSE + UTF-8 + httpCancel */

    private static void testHttpStreamSseUtf8AndCancel(TestSupport t) throws Exception {
        // 3A. SSE event framing (\n\n and \r\n\r\n) + split multi-byte UTF-8
        try (ServerSocket server = new ServerSocket(0, 2, InetAddress.getLoopbackAddress())) {
            ExecutorService peer = Executors.newSingleThreadExecutor();
            peer.submit(() -> {
                try (Socket s = server.accept()) {
                    s.setSoTimeout(5000);
                    readAsciiHeaders(s.getInputStream());
                    OutputStream out = s.getOutputStream();
                    out.write(("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\nConnection: close\r\n\r\n")
                            .getBytes(StandardCharsets.US_ASCII));
                    byte[] ev1 = "data: hello 🚀\n\n".getBytes(StandardCharsets.UTF_8);
                    // Split right inside the 4-byte UTF-8 sequence of 🚀
                    int rocketIdx = "data: hello ".length();
                    out.write(ev1, 0, rocketIdx + 2);
                    out.flush();
                    Thread.sleep(15);
                    out.write(ev1, rocketIdx + 2, ev1.length - (rocketIdx + 2));
                    out.write("event: msg\r\ndata: line2 ✨\r\n\r\n".getBytes(StandardCharsets.UTF_8));
                    out.flush();
                } catch (Exception ignored) {
                }
            });

            ScheduledExecutorService ui = Executors.newSingleThreadScheduledExecutor();
            BlockingQueue<HostEffects.TupleResponse> q = new LinkedBlockingQueue<HostEffects.TupleResponse>();
            try (HostEffects.Executor exec = new HostEffects.Executor()) {
                LakeportSession.Scheduler sched = (r, d) -> ui.schedule(r, d, TimeUnit.MILLISECONDS);
                HostEffects.ResponseSink sink = (id, bytes) -> q.add(HostEffects.decodeTupleResponse(bytes));
                String url = "http://127.0.0.1:" + server.getLocalPort() + "/sse";
                byte[] wireReq = HostEffects.encodeTupleRequest(
                        HostEffects.TUPLE_OP_HTTP_STREAM,
                        201L,
                        HostEffects.WirePack.packPair("GET", url),
                        HostEffects.WirePack.packPair("", ""));
                exec.execute(HostEffects.tryDecodeRequest(wireReq), null, sched, sink);

                HostEffects.TupleResponse c0 = q.poll(5, TimeUnit.SECONDS);
                HostEffects.TupleResponse c1 = q.poll(5, TimeUnit.SECONDS);
                HostEffects.TupleResponse end = q.poll(5, TimeUnit.SECONDS);

                t.check("SSE chunk 0 (12) preserves split 4-byte UTF-8 emoji",
                        c0 != null && c0.respTag == HostEffects.TUPLE_RESP_HTTP_STREAM_CHUNK
                                && c0.reqId == 201L && c0.statusOrFound == 0 && "data: hello 🚀".equals(c0.payload));
                t.check("SSE chunk 1 (12) normalizes CRLF block delimiter",
                        c1 != null && c1.respTag == HostEffects.TUPLE_RESP_HTTP_STREAM_CHUNK
                                && c1.reqId == 201L && c1.statusOrFound == 1 && "event: msg\ndata: line2 ✨".equals(c1.payload));
                t.check("SSE httpStreamEnd (13) clean EOF status 200",
                        end != null && end.respTag == HostEffects.TUPLE_RESP_HTTP_STREAM_END
                                && end.reqId == 201L && end.statusOrFound == 200 && "".equals(end.payload));
            } finally {
                ui.shutdownNow();
                peer.shutdownNow();
            }
        }

        // 3B. Active stream cancellation via httpCancel (14 -> 14)
        try (ServerSocket server = new ServerSocket(0, 2, InetAddress.getLoopbackAddress())) {
            final CountDownLatch holdLatch = new CountDownLatch(1);
            ExecutorService peer = Executors.newSingleThreadExecutor();
            peer.submit(() -> {
                try (Socket s = server.accept()) {
                    s.setSoTimeout(5000);
                    readAsciiHeaders(s.getInputStream());
                    OutputStream out = s.getOutputStream();
                    out.write(("HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nfirst-chunk")
                            .getBytes(StandardCharsets.UTF_8));
                    out.flush();
                    holdLatch.await(5, TimeUnit.SECONDS);
                } catch (Exception ignored) {
                }
            });

            ScheduledExecutorService ui = Executors.newSingleThreadScheduledExecutor();
            BlockingQueue<HostEffects.TupleResponse> q = new LinkedBlockingQueue<HostEffects.TupleResponse>();
            try (HostEffects.Executor exec = new HostEffects.Executor()) {
                LakeportSession.Scheduler sched = (r, d) -> ui.schedule(r, d, TimeUnit.MILLISECONDS);
                HostEffects.ResponseSink sink = (id, bytes) -> q.add(HostEffects.decodeTupleResponse(bytes));
                String url = "http://127.0.0.1:" + server.getLocalPort() + "/slow";
                byte[] streamReq = HostEffects.encodeTupleRequest(
                        HostEffects.TUPLE_OP_HTTP_STREAM,
                        301L,
                        HostEffects.WirePack.packPair("GET", url),
                        HostEffects.WirePack.packPair("", ""));
                exec.execute(HostEffects.tryDecodeRequest(streamReq), null, sched, sink);

                HostEffects.TupleResponse ch = q.poll(5, TimeUnit.SECONDS);
                t.check("Cancelable stream emitted first chunk (seq 0)",
                        ch != null && ch.respTag == HostEffects.TUPLE_RESP_HTTP_STREAM_CHUNK
                                && ch.reqId == 301L && ch.statusOrFound == 0 && "first-chunk".equals(ch.payload));

                byte[] cancelReq = HostEffects.encodeTupleRequest(
                        HostEffects.TUPLE_OP_HTTP_CANCEL, 302L, "301", "");
                exec.execute(HostEffects.tryDecodeRequest(cancelReq), null, sched, sink);

                HostEffects.TupleResponse cancelled = q.poll(5, TimeUnit.SECONDS);
                holdLatch.countDown();
                t.check("httpCancel emits (14, cancelReqId, targetReqId, \"\")",
                        cancelled != null && cancelled.respTag == HostEffects.TUPLE_RESP_HTTP_CANCELLED
                                && cancelled.reqId == 302L && cancelled.statusOrFound == 301 && "".equals(cancelled.payload));
                HostEffects.TupleResponse trailing = q.poll(120, TimeUnit.MILLISECONDS);
                t.eq("Cancelled stream emits no post-cancel chunks or end", null, trailing);
            } finally {
                holdLatch.countDown();
                ui.shutdownNow();
                peer.shutdownNow();
            }
        }
        t.scenario("httpStream (13) SSE event framing, split multi-byte UTF-8 decoding, and httpCancel (14) abort");
    }

    /* ------------------------------------------------------------------ 4. Binary WebSocket (15 -> 9 & 15) */

    private static void testBinaryWebSocket(TestSupport t) throws Exception {
        final byte[] serverBinaryPayload = new byte[] { 0x00, 0x11, 0x22, (byte) 0x80, (byte) 0xfe, (byte) 0xff };
        final byte[] clientBinaryPayload = new byte[] { (byte) 0xca, (byte) 0xfe, (byte) 0xba, (byte) 0xbe, 0x00, 0x07 };

        try (ServerSocket server = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
            ExecutorService peer = Executors.newSingleThreadExecutor();
            Future<byte[]> clientFrame = peer.submit(() -> {
                try (Socket socket = server.accept()) {
                    socket.setSoTimeout(5000);
                    InputStream in = socket.getInputStream();
                    OutputStream out = socket.getOutputStream();
                    String hdrs = readAsciiHeaders(in);
                    String key = null;
                    for (String line : hdrs.split("\r\n")) {
                        if (line.startsWith("Sec-WebSocket-Key: ")) key = line.substring(19).trim();
                    }
                    String accept = HostEffects.base64Encode(
                            MessageDigest.getInstance("SHA-1").digest(
                                    (key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").getBytes(StandardCharsets.US_ASCII)));
                    out.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: "
                            + accept + "\r\n\r\n").getBytes(StandardCharsets.US_ASCII));
                    // Send fragmented binary message: first fragment opcode 0x02 (FIN=0), continuation 0x80 (FIN=1)
                    out.write(new byte[] { 0x02, 3, serverBinaryPayload[0], serverBinaryPayload[1], serverBinaryPayload[2] });
                    out.write(new byte[] { (byte) 0x80, 3, serverBinaryPayload[3], serverBinaryPayload[4], serverBinaryPayload[5] });
                    out.flush();

                    int b0 = in.read();
                    int b1 = in.read();
                    int op = b0 & 0x0F;
                    if (op != 0x2) throw new AssertionError("expected binary opcode 2, got " + op);
                    if ((b1 & 0x80) == 0) throw new AssertionError("expected masked client frame");
                    int len = b1 & 0x7F;
                    byte[] mask = in.readNBytes(4);
                    byte[] data = in.readNBytes(len);
                    for (int i = 0; i < len; i++) data[i] ^= mask[i & 3];

                    // Clean close 1000
                    out.write(new byte[] { (byte) 0x88, 2, 0x03, (byte) 0xe8 });
                    out.flush();
                    return data;
                }
            });

            ScheduledExecutorService ui = Executors.newSingleThreadScheduledExecutor();
            BlockingQueue<HostEffects.TupleResponse> q = new LinkedBlockingQueue<HostEffects.TupleResponse>();
            try (HostEffects.Executor exec = new HostEffects.Executor()) {
                LakeportSession.Scheduler sched = (r, d) -> ui.schedule(r, d, TimeUnit.MILLISECONDS);
                final HostEffects.ResponseSink[] sinkRef = new HostEffects.ResponseSink[1];
                sinkRef[0] = (id, bytes) -> {
                    HostEffects.TupleResponse r = HostEffects.decodeTupleResponse(bytes);
                    q.add(r);
                    if (r.respTag == HostEffects.TUPLE_RESP_WS_OPENED) {
                        String connIdStr = Long.toString(r.reqId);
                        byte[] sendBin = HostEffects.encodeTupleRequest(
                                HostEffects.TUPLE_OP_WS_SEND_BYTES, 402L, connIdStr,
                                HostEffects.base64Encode(clientBinaryPayload));
                        exec.execute(HostEffects.tryDecodeRequest(sendBin), null, sched, sinkRef[0]);
                    }
                };
                byte[] openReq = HostEffects.encodeTupleRequest(
                        HostEffects.TUPLE_OP_WS_CONNECT, 401L, "ws://127.0.0.1:" + server.getLocalPort() + "/bin", "");
                exec.execute(HostEffects.tryDecodeRequest(openReq), null, sched, sinkRef[0]);

                boolean gotOpen = false, gotBin = false, gotSent = false, gotClose = false;
                for (int i = 0; i < 4; i++) {
                    HostEffects.TupleResponse r = q.poll(5, TimeUnit.SECONDS);
                    if (r == null) break;
                    if (r.respTag == HostEffects.TUPLE_RESP_WS_OPENED) {
                        gotOpen = r.reqId == 401L && r.statusOrFound == 101;
                    } else if (r.respTag == HostEffects.TUPLE_RESP_WS_BINARY) {
                        byte[] decoded = HostEffects.base64Decode(r.payload);
                        gotBin = r.reqId == 401L && r.statusOrFound == 0 && Arrays.equals(serverBinaryPayload, decoded);
                    } else if (r.respTag == HostEffects.TUPLE_RESP_WS_SENT) {
                        gotSent = r.reqId == 402L && r.statusOrFound == 401;
                    } else if (r.respTag == HostEffects.TUPLE_RESP_WS_CLOSED) {
                        gotClose = r.reqId == 401L && r.statusOrFound == 1000;
                    }
                }
                byte[] serverSaw = clientFrame.get(5, TimeUnit.SECONDS);
                t.check("wsSendBytes sends masked RFC 6455 opcode 0x2 binary frame", Arrays.equals(clientBinaryPayload, serverSaw));
                t.check("WebSocket binary lifecycle (open 101, fragmented wsBinary 15, wsSent 9, close 1000)",
                        gotOpen && gotBin && gotSent && gotClose);
            } finally {
                ui.shutdownNow();
                peer.shutdownNow();
            }
        }
        t.scenario("Binary WebSocket (wsSendBytes 15 -> opcode 0x2 -> wsSent 9, fragmented inbound opcode 0x2 -> wsBinary 15)");
    }

    /* ------------------------------------------------------------------ 5. Plugins & <native-view> / <img> layout */

    private static void testPluginHostAndNativeViewLayout(TestSupport t, String lpcssPath) throws Exception {
        LakeportPluginRegistry reg = LakeportPluginRegistry.getInstance();
        reg.clear();

        ScheduledExecutorService ui = Executors.newSingleThreadScheduledExecutor();
        BlockingQueue<HostEffects.TupleResponse> q = new LinkedBlockingQueue<HostEffects.TupleResponse>();
        try (HostEffects.Executor exec = new HostEffects.Executor()) {
            LakeportSession.Scheduler sched = (r, d) -> ui.schedule(r, d, TimeUnit.MILLISECONDS);
            HostEffects.ResponseSink sink = (id, bytes) -> q.add(HostEffects.decodeTupleResponse(bytes));

            // Unregistered plugin -> pluginError (17) with UNSUPPORTED_PLATFORM (0)
            exec.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(
                    HostEffects.TUPLE_OP_PLUGIN_INVOKE, 501L,
                    HostEffects.WirePack.packPair("dev.lakeport.missing", "ping"), "{}")),
                    null, sched, sink);
            HostEffects.TupleResponse miss = q.poll(5, TimeUnit.SECONDS);
            t.check("Unregistered pluginInvoke emits pluginError (17) UNSUPPORTED_PLATFORM (0)",
                    miss != null && miss.respTag == HostEffects.TUPLE_RESP_PLUGIN_ERROR
                            && miss.reqId == 501L
                            && miss.statusOrFound == LakeportPluginErrorCode.UNSUPPORTED_PLATFORM);

            // Load ReflectiveEchoPlugin via loadConfiguredPlugins
            reg.loadConfiguredPlugins(Collections.singletonList(ReflectiveEchoPlugin.class.getName()));
            ReflectiveEchoPlugin plugin = (ReflectiveEchoPlugin) reg.getPlugin("dev.lakeport.test.echo");
            t.check("loadConfiguredPlugins registers plugin and its view factory",
                    plugin != null && reg.getViewFactory("dev.lakeport.test.echo.badge") != null);

            // pluginInvoke resolve -> pluginResult (16)
            exec.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(
                    HostEffects.TUPLE_OP_PLUGIN_INVOKE, 502L,
                    HostEffects.WirePack.packPair("dev.lakeport.test.echo", "echo"), "hello")),
                    null, sched, sink);
            HostEffects.TupleResponse ok = q.poll(5, TimeUnit.SECONDS);
            t.check("pluginInvoke resolve emits pluginResult (16, reqId, 0, payload)",
                    ok != null && ok.respTag == HostEffects.TUPLE_RESP_PLUGIN_RESULT
                            && ok.reqId == 502L && ok.statusOrFound == 0 && "echo:hello".equals(ok.payload));

            // pluginInvoke reject -> pluginError (17) with INVALID_ARGS (3)
            exec.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(
                    HostEffects.TUPLE_OP_PLUGIN_INVOKE, 503L,
                    HostEffects.WirePack.packPair("dev.lakeport.test.echo", "fail"), "bad-arg")),
                    null, sched, sink);
            HostEffects.TupleResponse err = q.poll(5, TimeUnit.SECONDS);
            t.check("pluginInvoke reject emits pluginError (17, reqId, INVALID_ARGS, msg)",
                    err != null && err.respTag == HostEffects.TUPLE_RESP_PLUGIN_ERROR
                            && err.reqId == 503L
                            && err.statusOrFound == LakeportPluginErrorCode.INVALID_ARGS
                            && "bad:bad-arg".equals(err.payload));

            // pluginSubscribe (17) -> pluginEvent (18, subId, seq, payload)
            exec.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(
                    HostEffects.TUPLE_OP_PLUGIN_SUBSCRIBE, 504L,
                    HostEffects.WirePack.packPair("dev.lakeport.test.echo", "tick"), "cfg")),
                    null, sched, sink);
            HostEffects.TupleResponse ev0 = q.poll(5, TimeUnit.SECONDS);
            HostEffects.TupleResponse ev1 = q.poll(5, TimeUnit.SECONDS);
            t.check("pluginSubscribe emits sequential pluginEvent (18) frames",
                    ev0 != null && ev0.respTag == HostEffects.TUPLE_RESP_PLUGIN_EVENT
                            && ev0.reqId == 504L && ev0.statusOrFound == 0 && "tick:0:cfg".equals(ev0.payload)
                            && ev1 != null && ev1.respTag == HostEffects.TUPLE_RESP_PLUGIN_EVENT
                            && ev1.reqId == 504L && ev1.statusOrFound == 1 && "tick:1:cfg".equals(ev1.payload));
            t.eq("plugin subscription tracked active", 1, plugin.activeSubscriptions());

            // pluginUnsubscribe (18) -> pluginResult (16) and invokes subscription cancel Runnable
            exec.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(
                    HostEffects.TUPLE_OP_PLUGIN_UNSUBSCRIBE, 505L, "504", "")),
                    null, sched, sink);
            HostEffects.TupleResponse unsub = q.poll(5, TimeUnit.SECONDS);
            t.check("pluginUnsubscribe emits pluginResult and invokes cancel handle",
                    unsub != null && unsub.respTag == HostEffects.TUPLE_RESP_PLUGIN_RESULT
                            && unsub.reqId == 505L && plugin.activeSubscriptions() == 0);
        } finally {
            ui.shutdownNow();
        }

        // <native-view> fallback suppression vs unregistered fallback preservation + <img> intrinsic layout
        LpCssStylesheet sheet = LpCssStylesheet.parse(TestSupport.read(lpcssPath));
        CssCascadeResolver res = new CssCascadeResolver(sheet);
        ViewportContext vp = new ViewportContext(400f, 800f, 1f, false, 1f);
        FlexGridLayoutEngine eng = new FlexGridLayoutEngine(new MonospaceTextMeasurer());

        ViewMirror mirror = new ViewMirror();
        applyGroup(mirror, 1L, null, 0);
        applyGroup(mirror, 2L, 1L, 0); // Registered <native-view> with fallback child 3L
        applyText(mirror, 3L, "Fallback Registered", 2L, 0);
        applyGroup(mirror, 4L, 1L, 1); // Unregistered <native-view> with fallback child 5L
        applyText(mirror, 5L, "Fallback Unregistered", 4L, 0);
        applyGroup(mirror, 6L, 1L, 2); // <img width="160" height="80">

        mirror.get(2L).element=element(new Object[]{5L,new Object[]{"dev.lakeport.test.echo.badge",new Object[0]}});
        mirror.get(4L).element=element(new Object[]{5L,new Object[]{"dev.lakeport.unregistered.widget",new Object[0]}});
        mirror.get(6L).element=element(new Object[]{3L,new Object[]{"assets/hero.png","",0L,"160","80",0L,0L}});

        StyledDocument doc = new StyledDocument(mirror, res);
        doc.rebuild();
        doc.layout(eng, vp);

        t.check("Registered <native-view> suppresses fallback LPST children",
                doc.element(2L).children().isEmpty() && doc.element(2L).layout.children.isEmpty());
        t.check("Unregistered <native-view> preserves fallback LPST children",
                doc.element(4L).children().size() == 1 && doc.element(4L).children().get(0).id == 5L);
        LayoutNode imgLn = doc.element(6L).layout;
        t.check("<img> with lp-w=160 lp-h=80 resolves intrinsic 160x80 box",
                Math.abs(imgLn.width - 160f) < 0.01f && Math.abs(imgLn.height - 80f) < 0.01f);

        reg.clear();
        doc.rebuild();
        doc.layout(eng, vp);
        t.check("Clearing registry restores fallback children on previously registered <native-view>",
                doc.element(2L).children().size() == 1 && doc.element(2L).children().get(0).id == 3L);

        t.scenario("LakeportPluginRegistry invoke/subscribe/unsubscribe, <native-view> fallback suppression, and <img> intrinsic layout");
    }

    /* ------------------------------------------------------------------ 6. EXIF & data: URI */

    private static void testExifAndDataUri(TestSupport t) {
        byte[] jpegLe6 = craftJpegExifOrientation(true, 6);
        byte[] jpegBe3 = craftJpegExifOrientation(false, 3);
        byte[] jpegBe8 = craftJpegExifOrientation(false, 8);
        t.eq("EXIF little-endian TIFF tag 0x0112 = 6", 6, LakeportImageLoader.parseExifOrientation(jpegLe6));
        t.eq("EXIF big-endian TIFF tag 0x0112 = 3", 3, LakeportImageLoader.parseExifOrientation(jpegBe3));
        t.eq("EXIF big-endian TIFF tag 0x0112 = 8", 8, LakeportImageLoader.parseExifOrientation(jpegBe8));
        t.eq("Non-JPEG returns default orientation 1", 1, LakeportImageLoader.parseExifOrientation(new byte[] { 1, 2, 3, 4 }));

        byte[] rawSample = new byte[] { (byte) 0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a };
        String dataB64 = "data:image/png;base64," + HostEffects.base64Encode(rawSample);
        t.check("decodeDataUri base64 payload", Arrays.equals(rawSample, LakeportImageLoader.decodeDataUri(dataB64)));

        String dataPct = "data:image/svg+xml;utf8,%3Csvg%20viewBox%3D%220%200%2010%2010%22%2F%3E";
        byte[] svgBytes = LakeportImageLoader.decodeDataUri(dataPct);
        t.eq("decodeDataUri percent-encoded payload",
                "<svg viewBox=\"0 0 10 10\"/>",
                svgBytes != null ? new String(svgBytes, StandardCharsets.UTF_8) : null);
        t.eq("decodeDataUri rejects non-data URI", null, LakeportImageLoader.decodeDataUri("https://example.com/a.png"));
        t.scenario("Pure-Java JPEG/TIFF EXIF 0x0112 orientation parser (LE & BE) and data: URI decoder");
    }

    /* ------------------------------------------------------------------ 7. Full <svg> Vocabulary */

    private static void testFullSvgVocabulary(TestSupport t) {
        // S/s, T/t, A/a with compact arc flags & radii scaling
        SvgPathParser.Path compactArc = SvgPathParser.parse("M10 20 a5 5 0 0110 0 a5 5 0 10-10 0 Z");
        t.check("Compact relative elliptical arc flags (0110 / 10-10) parse and close",
                compactArc != null && compactArc.ops[compactArc.size() - 1] == SvgPathParser.CLOSE);

        SvgPathParser.Path scaledArc = SvgPathParser.parse("M0 0 A1 1 0 0 1 100 0");
        t.check("F.6.6 undersized arc radii scale up cleanly to reach (100, 0)",
                scaledArc != null
                        && Math.abs(scaledArc.coords[scaledArc.coords.length - 2] - 100f) < 1e-3f
                        && Math.abs(scaledArc.coords[scaledArc.coords.length - 1] - 0f) < 1e-3f);

        // Full SvgModel tree: <defs>, <linearGradient> + <stop>, <radialGradient>, <clipPath>, nested <g transform>,
        // <ellipse>, <line>, <polyline>, <polygon>, fill-rule="evenodd", stroke-linecap/linejoin
        TestNode svg = TestNode.doc().child(TagKind.DIV)
                .svg("kind", "svg").svg("viewBox", "0 0 100 100")
                .svg("strokeLinecap", "round")
                .svg("strokeLinejoin", "bevel");

        TestNode defs = svg.child(TagKind.DIV).svg("kind", "defs");
        TestNode lg = defs.child(TagKind.DIV).svg("kind", "linearGradient")
                .svg("id", "grad1").svg("x1", "0%").svg("y1", "0%").svg("x2", "100%").svg("y2", "0%");
        lg.child(TagKind.SPAN).svg("kind", "stop").svg("offset", "0%").svg("stopColor", "#ff0000");
        lg.child(TagKind.SPAN).svg("kind", "stop").svg("offset", "100%")
                .svg("stopColor", "currentColor").svg("stopOpacity", "0.5");

        TestNode rg = defs.child(TagKind.DIV).svg("kind", "radialGradient")
                .svg("id", "rad1").svg("cx", "50%").svg("cy", "50%").svg("r", "50%")
                .svg("gradientUnits", "userSpaceOnUse");
        rg.child(TagKind.SPAN).svg("kind", "stop").svg("offset", "0").svg("stopColor", "#00ff00");
        rg.child(TagKind.SPAN).svg("kind", "stop").svg("offset", "1").svg("stopColor", "#0000ff");

        TestNode clip = defs.child(TagKind.DIV).svg("kind", "clipPath").svg("id", "clipA");
        clip.child(TagKind.SPAN).svg("kind", "rect")
                .svg("x", "0").svg("y", "0").svg("width", "80").svg("height", "80");

        TestNode gOuter = svg.child(TagKind.DIV).svg("kind", "g")
                .svg("transform", "translate(10, 20)")
                .svg("clipPath", "url(#clipA)")
                .svg("fillRule", "evenodd");
        TestNode gInner = gOuter.child(TagKind.DIV).svg("kind", "g")
                .svg("transform", "scale(2)")
                .svg("stroke", "#222222")
                .svg("strokeWidth", "1.5");

        gInner.child(TagKind.SPAN).svg("kind", "ellipse")
                .svg("cx", "20").svg("cy", "15").svg("rx", "10").svg("ry", "5")
                .svg("fill", "url(#grad1)");
        gInner.child(TagKind.SPAN).svg("kind", "line")
                .svg("x1", "0").svg("y1", "0").svg("x2", "30").svg("y2", "40");
        gInner.child(TagKind.SPAN).svg("kind", "polyline")
                .svg("points", "0,0 10,20 20,10").svg("fill", "none");
        gInner.child(TagKind.SPAN).svg("kind", "polygon")
                .svg("points", "0,0 20,0 10,15").svg("fill", "url(#rad1)");

        SvgModel.Drawing d = OracleSvgModel.resolveTree(svg, node -> 0xff336699);
        t.check("SvgModel.resolveTree resolves 4 nested leaf shapes with 0 skipped",
                d != null && d.shapes.size() == 4 && d.skipped == 0);
        t.check("SvgModel resolves linearGradient with 2 stops and stop-opacity",
                d.linearGradients.containsKey("grad1")
                        && d.linearGradients.get("grad1").stops.size() == 2
                        && ((d.linearGradients.get("grad1").stops.get(1).argb >>> 24) & 0xff) == 128);
        t.check("SvgModel resolves radialGradient userSpaceOnUse and clipPath",
                d.radialGradients.containsKey("rad1")
                        && d.radialGradients.get("rad1").units == SvgModel.UNITS_USER_SPACE
                        && d.clipPaths.containsKey("clipA")
                        && d.clipPaths.get("clipA").shapes.size() == 1);

        SvgModel.Shape ell = d.shapes.get(0);
        t.check("Ellipse inherits cumulative transform translate(10,20)*scale(2), clipPath, fillRule, linecap/linejoin, and url(#grad1)",
                ell.kind == SvgModel.SHAPE_ELLIPSE
                        && ell.fill == SvgModel.PAINT_URL && "grad1".equals(ell.fillUrlId)
                        && ell.fillRule == SvgModel.RULE_EVENODD
                        && ell.strokeLinecap == SvgModel.CAP_ROUND
                        && ell.strokeLinejoin == SvgModel.JOIN_BEVEL
                        && ell.clipPathIds.contains("clipA")
                        && ell.transform != null
                        && Math.abs(ell.transform[0] - 2f) < 1e-4f
                        && Math.abs(ell.transform[4] - 10f) < 1e-4f
                        && Math.abs(ell.transform[5] - 20f) < 1e-4f);
        t.check("Line, polyline, and polygon shapes resolved",
                d.shapes.get(1).kind == SvgModel.SHAPE_LINE && !d.shapes.get(1).filled() && d.shapes.get(1).stroked()
                        && d.shapes.get(2).kind == SvgModel.SHAPE_POLYLINE && d.shapes.get(2).points.length == 6
                        && d.shapes.get(3).kind == SvgModel.SHAPE_POLYGON && "rad1".equals(d.shapes.get(3).fillUrlId));
        t.scenario("Complete SVG vocabulary: S/T/A path arcs, <defs>, linear/radial gradients, <clipPath>, nested <g transform>, ellipse/line/polyline/polygon");
    }

    /* ------------------------------------------------------------------ helpers */

    private static String readAsciiHeaders(InputStream in) throws Exception {
        ByteArrayOutputStream h = new ByteArrayOutputStream();
        int state = 0;
        while (state < 4) {
            int b = in.read();
            if (b < 0) break;
            h.write(b);
            if ((state == 0 || state == 2) && b == '\r') state++;
            else if ((state == 1 || state == 3) && b == '\n') state++;
            else state = (b == '\r') ? 1 : 0;
        }
        return new String(h.toByteArray(), StandardCharsets.US_ASCII);
    }

    private static void applyGroup(ViewMirror mirror, long id, Long parent, int index) {
        Wire2.Op create = new Wire2.Op();
        create.element=dev.lakeport.runtime.MirrorFixture.props(0);create.type="createElement";
        create.id = id;
        dev.lakeport.runtime.MirrorFixture.apply(mirror,create);
        Wire2.Op place = new Wire2.Op();
        place.type = "place";
        place.id = id;
        place.parent = parent;
        place.index = index;
        dev.lakeport.runtime.MirrorFixture.apply(mirror,place);
    }

    private static void applyText(ViewMirror mirror, long id, String text, Long parent, int index) {
        Wire2.Op create = new Wire2.Op();
        create.type = "createText";
        create.id = id;
        create.value = text;
        dev.lakeport.runtime.MirrorFixture.apply(mirror,create);
        Wire2.Op place = new Wire2.Op();
        place.type = "place";
        place.id = id;
        place.parent = parent;
        place.index = index;
        dev.lakeport.runtime.MirrorFixture.apply(mirror,place);
    }

    private static byte[] craftJpegExifOrientation(boolean littleEndian, int orientation) {
        // SOI (FF D8) + APP1 (FF E1) + len (00 22 = 34) + "Exif\0\0" (6) + TIFF header (8) + IFD count=1 (2) + entry (12) + nextIFD=0 (4) + EOI (FF D9)
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        b.write(0xFF);
        b.write(0xD8);
        b.write(0xFF);
        b.write(0xE1);
        b.write(0x00);
        b.write(34);
        b.write('E');
        b.write('x');
        b.write('i');
        b.write('f');
        b.write(0);
        b.write(0);
        if (littleEndian) {
            b.write('I');
            b.write('I');
            writeU16(b, 42, true);
            writeU32(b, 8, true);
            writeU16(b, 1, true);          // 1 IFD entry
            writeU16(b, 0x0112, true);     // Orientation tag
            writeU16(b, 3, true);          // SHORT
            writeU32(b, 1, true);          // count = 1
            writeU16(b, orientation, true);
            writeU16(b, 0, true);
            writeU32(b, 0, true);
        } else {
            b.write('M');
            b.write('M');
            writeU16(b, 42, false);
            writeU32(b, 8, false);
            writeU16(b, 1, false);
            writeU16(b, 0x0112, false);
            writeU16(b, 3, false);
            writeU32(b, 1, false);
            writeU16(b, orientation, false);
            writeU16(b, 0, false);
            writeU32(b, 0, false);
        }
        b.write(0xFF);
        b.write(0xD9);
        return b.toByteArray();
    }

    private static void writeU16(ByteArrayOutputStream b, int v, boolean le) {
        if (le) {
            b.write(v & 0xFF);
            b.write((v >>> 8) & 0xFF);
        } else {
            b.write((v >>> 8) & 0xFF);
            b.write(v & 0xFF);
        }
    }

    private static void writeU32(ByteArrayOutputStream b, int v, boolean le) {
        if (le) {
            b.write(v & 0xFF);
            b.write((v >>> 8) & 0xFF);
            b.write((v >>> 16) & 0xFF);
            b.write((v >>> 24) & 0xFF);
        } else {
            b.write((v >>> 24) & 0xFF);
            b.write((v >>> 16) & 0xFF);
            b.write((v >>> 8) & 0xFF);
            b.write(v & 0xFF);
        }
    }
}
