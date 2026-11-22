package dev.lakeport.runtime;
/** Production JNI has no loader capability even when Java receives a module path. */
public final class ProductionLoaderRefusalTest {
    private ProductionLoaderRefusalTest() {}
    public static void main(String[] args) {
        try {Lp2Client.fromModule("/untrusted/native-generation.so");throw new AssertionError("production loader enabled");}
        catch(UnsupportedOperationException expected) {
            if(!expected.getMessage().contains("development host"))throw expected;
        }
        Lp2Client ordinary=new Lp2Client();
        try {if(!ordinary.init().ok)throw new AssertionError("ordinary runtime affected by loader refusal");}
        finally {ordinary.dispose();ordinary.release();}
        System.out.println("ProductionLoaderRefusalTest: PASS (native loading absent; ordinary runtime remains usable)");
    }
}
