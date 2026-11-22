package dev.lakeport.runtime;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Host JVM test entry point.
 *
 *   java -cp classes dev.lakeport.runtime.HostTests <fixtures-dir> <out.json> [suite ...]
 *
 * Suites: cascade, lpst, layout, jni (needs -Dlp2.lib=<stub host JNI library>), lean (needs -Dlp2.lib=<current Chat host
 * JNI library>; one JVM binds Lp2Native to one library, so jni and lean run in separate JVMs).
 */
public final class HostTests {
    private HostTests() {}

    public static void main(String[] args) throws Exception {
        String fx = args[0], out = args[1];
        List<String> want = new ArrayList<String>();
        for (int i = 2; i < args.length; i++) want.add(args[i]);
        if (want.isEmpty()) {
            want.add("cascade");
            want.add("lpst");
            want.add("layout");
            want.add("jni");
            want.add("transports");
        }
        List<Object> suites = new ArrayList<Object>();
        int checks = 0, failures = 0;
        for (String s : want) {
            System.out.println("== " + s);
            TestSupport t;
            long t0 = System.nanoTime();
            switch (s) {
                case "goldens": t=Schema3GoldenSuite.run(fx+"/schema3-lean-goldens.jsonl");break;
                case "selectors": t = SelectorPredicateSuite.run(fx); break;
                case "supports": t = SupportsSuite.run(); break;
                case "placeholder": t = PlaceholderSuite.run(fx + "/placeholder.lpcss"); break;
                case "cascade": t = CascadeSuite.run(fx + "/cascade.lpcss", fx + "/cascade.rules.json"); break;
                case "parity": t = ParitySuite.run(fx + "/parity.lpcss"); break;
                case "interaction": t=InteractionStateSuite.run(); break;
                case "media": t=new TestSupport("media-environment"); MediaEnvironmentSuite.run(t); break;
                case "presentation":
                case "lpst": t = CompletePresentationSuite.run(); break;
                case "layout": t = LayoutSuite.run(fx + "/workspace-board.lpcss"); break;
                case "jni": t = JniRoundtripSuite.run(fx + "/workspace-board.lpcss"); break;
                case "transports": t = TransportsMediaPluginsTest.run(fx + "/parity.lpcss"); break;
                case "lean":
                    CurrentLeanTest.main(new String[0]);
                    t=new TestSupport("jni-current-compiled-lean-chat");
                    t.check("actual current Chat root boots and handles a typed click through JNI/session",true);
                    break;
                default: throw new IllegalArgumentException("unknown suite " + s);
            }
            t.facts.put("millis", (System.nanoTime() - t0) / 1_000_000);
            System.out.println("   " + (t.ok() ? "PASS" : "FAIL") + " " + t.checks + " checks, " + t.failures.size() + " failures");
            checks += t.checks;
            failures += t.failures.size();
            suites.add(t.toMap());
        }
        Map<String, Object> m = new LinkedHashMap<String, Object>();
        m.put("schema", "lakeport.android-host-tests/1");
        m.put("java", System.getProperty("java.version"));
        m.put("checks", checks);
        m.put("failures", failures);
        m.put("pass", failures == 0);
        m.put("suites", suites);
        TestSupport.write(out, TestSupport.json(m) + "\n");
        System.out.println("TOTAL " + (failures == 0 ? "PASS" : "FAIL") + ": " + checks + " checks, " + failures + " failures -> " + out);
        if (failures != 0) System.exit(1);
    }
}
