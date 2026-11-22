Independent legacy Java oracle
==============================

This tree preserves the previous Java cascade, length evaluation, flex/grid/layout,
animation, presentation and drag state machines for independent test comparisons.
Packages are retained to preserve assertions and package-private test access.
These sources are compiled only alongside tests, never into the production APK.
A passing legacy oracle assertion does not prove the shared C engine conforms.

SvgModel/SvgPathParser remain the single production SVG paint/path implementation.
OracleSvgModel only adapts legacy semantic nodes and computed color/display facts
to SvgModel.PaintSource; it does not duplicate SVG paint or path algorithms.
CssColor and CssParse retain authored paint syntax; OracleCssParse contains the
removed legacy length evaluator and reuses production syntax tokenization.
ViewportContext is an environment DTO. CssBoxViewGroup consumes supplied geometry.
AndroidFrameMeasurements/AndroidFontEnvironment are platform font facts.

relocation-manifest.json records old/new paths and SHA-256 hashes, including
changed oracle seams. Historical receipts are not rewritten. Re-run with:

  LAKEPORT_ANDROID_TASK=/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/android-remove-java-engines bash packages/lakeport-android/run-host-tests.sh unit

The host compiler discovers all test/**/*.java (including oracle sources); the
production compiler/D8 use only java/**/*.java. API24 checks apply to that output.
Physical UI, lifecycle integration and actual application frame tests are separate gates.
