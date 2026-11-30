package dev.lakeport.runtime;

/** Test-only factory for constructing pure {@link ViewMirror.Node} fixtures across test packages. */
public final class MirrorNodeTestHelper {
    private MirrorNodeTestHelper() {}
    public static ViewMirror.Node create(long id, String type) {
        return new ViewMirror.Node(id, type);
    }
}
