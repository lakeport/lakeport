# Windows runtime checks

```sh
packages/lakeport-desktop/windows/run_native_ws_test.sh
```

Runs from Linux over the existing `windows-dev` SSH alias. Uses installed Lean 4.35
Windows clang, MSVC headers and Windows SDK 10.0.26100.0, plus Node on that VM.
`LAKEPORT_WINDOWS_WS_TEST_DIR` selects local evidence storage under
`/home/ubuntu/.cache/lakeport/tasks`. Remote sources/builds stay in a unique directory
under `C:/Users/russell/Lakeport/wave2-win`; the runner reports its path. Compiler
temporary files use that directory. Sources and executable hashes accompany logs.

Production effect and wire units compile with warnings as errors. Both executables
run on Windows: `native_ws_test` checks text/binary fragmentation, binary send,
acknowledgements, ping/pong and close; `wave2_effects_test` checks POST bodies and
headers, SSE framing/order, cancellation of a live streaming read, and native plugin
resolve/reject/subscribe/unsubscribe/unsupported behavior. Loopback peers enforce
15/20-second deadlines.

The full application build remains `build_windows_app.sh`; its receipt records
production units, compiled runtime/input hashes and executable imports. A successful
build or these effect tests do not establish Direct2D/image pixel parity, package
autolinking, interactive input, TLS or full LP2 conformance.
