package dev.lakeport.runtime.session;

import com.sun.net.httpserver.HttpServer;
import dev.lakeport.runtime.Wire2;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;

/** Host JVM coverage of real HTTP reads and effect encoding; no JNI or device model. */
public final class EffectPayloadTest {
    private EffectPayloadTest() {}
    private static void check(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }
    public static void main(String[] args) throws Exception {
        String text = "🚀|%".repeat(20000);
        byte[] encoded = HostEffects.encodeTupleResponse(1, 42, 200, text);
        check(encoded.length > 65536, "exercise former input cap");
        check(text.equals(HostEffects.decodeTupleResponse(encoded).payload), "full UTF-8 response");
        boolean refused = false;
        try { HostEffects.encodeTupleResponse(1, 42, 200, "x".repeat(Wire2.EFFECT_LIMIT_MAX_BYTES)); }
        catch (Wire2.Wire2Error expected) { refused = expected.code.equals("tooLarge"); }
        check(refused, "codec limit must reject, never truncate");
        HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/large", exchange -> {
            byte[] bytes = text.getBytes(StandardCharsets.UTF_8);
            exchange.sendResponseHeaders(200, bytes.length);
            try (var output = exchange.getResponseBody()) { output.write(bytes); }
        });
        server.createContext("/oversize", exchange -> {
            byte[] bytes = new byte[Wire2.EFFECT_LIMIT_MAX_BYTES + 1];
            java.util.Arrays.fill(bytes, (byte)'x');
            exchange.sendResponseHeaders(200, bytes.length);
            try (var output = exchange.getResponseBody()) { output.write(bytes); }
        });
        server.start();
        try {
            String base = "http://127.0.0.1:" + server.getAddress().getPort();
            HostEffects.HttpResult result = HostEffects.performHttp("GET", base + "/large", "");
            check(result.statusCode == 200 && text.equals(result.body), "HTTP read preserves full body");
            refused = false;
            try { HostEffects.performHttp("GET", base + "/oversize", ""); }
            catch (IOException expected) { refused = expected.getMessage().contains("response_too_large"); }
            check(refused, "oversize HTTP read must fail explicitly");
        } finally { server.stop(0); }
        System.out.println("effect payload tests: PASS");
    }
}
