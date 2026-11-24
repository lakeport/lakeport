# Android canvas raster regression repair

The Android review reproduced the old `RasterUploadTest` null dereference on
baseline `549b9516`. The test read `doc.root.paint.precise_gradient`, although the
synthetic viewport root is not CSS-styled. Shared C selects the html/body canvas
background separately through `doc.canvas.source` and its positioning box.

The repaired [test](../../packages/lakeport-android/widget-test/src/dev/lakeport/runtime/ui/RasterUploadTest.java)
uses that canonical source and the production `NativeCanvasDrawable`. It checks
opaque and translucent gradients, unchanged premultiplied C source pixels, exact
uploaded alpha, channel order and one premultiplication, and source-over painting
on the native drawable's explicit opaque-white surface. It uses C-selected
positioning geometry rather than assuming the viewport equals the laid-out box.
No production layout or renderer behavior was changed to satisfy the test.

A fresh current-source host JNI build passed with warning-as-error compilation
and one compiler at a time (peak child RSS 209.6 MiB). The focused native-Skia
Robolectric test passed with both CSS fixtures, zero skipped tests, peak process
tree RSS 741.4 MiB and bounded JVM heaps (384 MiB Maven, 768 MiB test fork).
The existing Maven dependencies and compiled CSS fixture bytes were reused;
Java sources and the C/JNI library were fresh. Each launch required both host
available memory and raw cgroup headroom of at least 16 GiB.

This is synthetic-mirror C/JNI/Android graphics evidence, not compiled-Lean app,
emulator, physical GPU or hardware color-profile evidence. The independent
[Android HMR review](android-hmr-independent-review.md) retains its historical
nine-pass/one-error result; this focused repair does not relabel that earlier run
as an all-tests pass. Receipts, source hashes, logs and JUnit XML remain under
`/home/ubuntu/.cache/lakeport/tasks/root-android-raster-acceptance-20261122/`.
Owned staging, binaries and JVM build output were removed after recording hashes;
shared dependencies and other owners' artifacts were preserved.
