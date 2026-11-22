package dev.lakeport.runtime.session;

import com.sun.net.httpserver.HttpServer;
import java.net.InetSocketAddress;
import java.util.ArrayList;
import java.util.concurrent.atomic.AtomicInteger;

/** Network bytes are test data; this verifies transport lifetime, not CSS admission. */
public final class HmrDeliveryTest {
    public static void main(String[] args) throws Exception {
        HttpServer server=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
        server.createContext("/bundle.lpcss", e->{byte[] b={1,2,3};e.sendResponseHeaders(200,b.length);e.getResponseBody().write(b);e.close();});
        server.start();
        try {
            String base="http://127.0.0.1:"+server.getAddress().getPort();
            if(!HmrClient.deriveBaseUrl(base+"/__lakeport_hmr").equals(base))throw new AssertionError("canonical endpoint");
            ArrayList<Runnable> pending=new ArrayList<>();AtomicInteger applied=new AtomicInteger();
            HmrClient client=new HmrClient(base+"/__lakeport_hmr",pending::add,b->applied.incrementAndGet());
            client.fetchAndApplyNow();client.stop();pending.remove(0).run();
            if(applied.get()!=0)throw new AssertionError("stopped delivery applied");
            client.fetchAndApplyNow();client.fetchAndApplyNow();pending.remove(0).run();pending.remove(0).run();
            if(applied.get()!=1)throw new AssertionError("superseded delivery applied");
            System.out.println("PASS canonical HMR endpoint; stopped and superseded stylesheet callbacks rejected");
        } finally {server.stop(0);}
    }
}
