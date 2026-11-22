package dev.lakeport.runtime.ui;

import dev.lakeport.runtime.ViewMirror;
import java.util.Arrays;
import java.util.List;

/** SDK property consumers must never acquire a mutable alias into pinned semantics. */
public final class NativeSemanticOwnershipTest {
    private NativeSemanticOwnershipTest() {}
    private static void require(boolean value) { if (!value) throw new AssertionError("semantic ownership"); }
    public static void main(String[] args) {
        ViewMirror mirror = new ViewMirror();
        dev.lakeport.runtime.Wire2.Op op = new dev.lakeport.runtime.Wire2.Op();
        op.type="createText";op.id=1;op.value="ownership";dev.lakeport.runtime.MirrorFixture.apply(mirror,op);
        ViewMirror.Node node = mirror.get(1);
        byte[] bytes = new byte[]{1, 2, 3};
        Object[] nested = new Object[]{bytes};
        node.element = new Object[]{nested, Arrays.asList(bytes)};
        NativeDocument.Semantic semantic = new NativeDocument.Semantic(node);
        bytes[0] = 9;
        nested[0] = "replaced";
        for (Object branch : semantic.element) {
            List<?> list = (List<?>)branch;
            byte[] first = ((NativeDocument.Semantic.Bytes)list.get(0)).copyBytes();
            require(first[0] == 1);
            first[0] = 8;
            require((((NativeDocument.Semantic.Bytes)list.get(0)).copyBytes())[0] == 1);
            byte[] fromArray = ((NativeDocument.Semantic.Bytes)list.toArray()[0]).copyBytes();
            fromArray[0] = 7;
            require((((NativeDocument.Semantic.Bytes)list.iterator().next()).copyBytes())[0] == 1);
            try { list.clear(); throw new AssertionError("mutable list"); }
            catch (UnsupportedOperationException expected) { }
        }
        Object[] consumer = semantic.copyCanonical();
        ((byte[])((Object[])consumer[0])[0])[0] = 6;
        Object[] second = semantic.copyCanonical();
        require(((byte[])((Object[])second[0])[0])[0] == 1);
        mirror.close();
        System.out.println("NativeSemanticOwnershipTest PASS");
    }
}
