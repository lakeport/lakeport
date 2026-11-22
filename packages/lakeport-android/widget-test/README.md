# Actual Android widget regression (component harness)

Run from the repository: `packages/lakeport-android/widget-test/run.sh`.
All dependencies, Maven, native objects, source snapshots, fixtures and reports
live under `/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/android-widget-regression`
(or LAKEPORT_WIDGET_TASK). No production source edits or dependencies.

Uses Maven Central and Google's official Android Maven repository; Robolectric
4.14.1, JUnit 4.13.2, API 28 runtime and LEGACY graphics. API 35 android-all is
the compile dependency because the production Activity uses newer platform APIs.
Google test AAR classes are unpacked into the test-only runtime classpath.

One test method avoids reloading JNI into multiple Robolectric sandboxes.
The actual renderer, AndroidFrameMeasurements and C stylesheet/frame engine run.
Transport JNI is freshly built in stub mode: **synthetic transport, no actual
Lean application execution**. The test never starts the session.

## Current result: blocked, not passed

2026-11-17: compilation and dependency resolution succeeded. One test, zero
assertion failures, one error at initial renderer hydration:
`NativeStyleFrame.BuildException: paint typography unavailable`.

Direct production AndroidFrameMeasurements probes under Robolectric:
- font("sans-serif",16,400,false): [-0.0, 0.0]
- shape("populated", ... width 200): [9.0, 35.0, 9.0, 1.0]

The real checked C typography provider rejects ascent+descent <= 0 in
native_text.c. No synthetic metric replacement or production API change was
made. Root must decide whether a test-only synthetic font provider seam is
acceptable, or authorize a different graphics/runtime configuration. The widget
assertions have not executed; there is no demonstrated renderer bug.

Pending assertions cover populated input identity/text/selection and watcher
count through CSS hide/show/restyle; initially hidden and newly materialized
inputs without a value-op list; native longClickable selection; and direct
pointer-events:none touch dispatch rejection. No device, physical input, actual
C canvas painting, or platform conformance claim. No disabled-widget claim.

Evidence: run.log, native-build.log, java-inputs.sha256, native-inputs.sha256,
results.sha256, source/, native-source/, and target/surefire-reports/ under TASK.
Fresh JNI SHA256:
501d93762dab340ca74b4f635ac653f6ebb071a3bfabee3a0360a016e6c0899f
