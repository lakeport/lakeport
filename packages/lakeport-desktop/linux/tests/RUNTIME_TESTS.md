# Linux runtime checks

Run from any directory:

```sh
packages/lakeport-desktop/linux/tests/run_runtime_tests.sh
packages/lakeport-desktop/linux/tests/run_layout_native_tests.sh
```

Requires GCC, GTK4, PangoCairo, Cairo and Fontconfig development packages and `timeout`.
`LAKEPORT_LINUX_RUNTIME_TEST_DIR` chooses an isolated directory under
`/home/ubuntu/.cache/lakeport/tasks`; the runner sets `TMPDIR`, records logs and hashes,
and imposes a 30-second limit on each executable. No display server is required.

`native_ws_test` checks an actual loopback connection, text and binary fragmentation,
binary send, acknowledgements, ping/pong and close. `wave2_features_test` includes the
production host with an effect-response capture hook and frozen-interface LP2 stubs;
it checks WirePack/Base64, HTTP POST/headers, SSE framing/order, cancellation after an
accepted stream, plugin resolve/reject/subscribe/unsubscribe, unsupported plugins,
JPEG EXIF rotation, GIF frames, disk-cache reuse and Cairo renderer pixels for native
view fallback, gradient/clip and SVG arcs. Renderer geometry is supplied explicitly.
The separate layout runner compiles production units with warnings as errors and
executes layout checks.

These are native host integration checks. The stubbed test does not execute Lean,
prove runtime conformance, validate package autolinking, or exercise real GTK input,
TLS, remote servers, every SVG shape or every image disposal mode.
