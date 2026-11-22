# Desktop WS span regression

`bash packages/lakeport-desktop/tests/ws-spans/run-linux.sh` builds current native
sources in a disk-backed task directory and runs ASan/UBSan codec/admission tests
and eight real TCP frame cases. Override `LAKEPORT_WS_SPAN_TASK` to a fresh owned
path under `~/.cache/lakeport/tasks`. GTK development libraries are needed; these
console probes do not claim GTK window acceptance.

The fixed response golden is independently encoded LPDT, including BOM, NUL,
pipe, backslash and an emoji. Both the production request decoder and the exact
extracted production queue clone execute before the real WS adapter. Native
responses pass through the production span encoder and decoder. Cases cover
text/close NUL, 65000-byte boundaries, empty binary, malformed metadata and
canonical task-path isolation. GIO network probes disable leak checking only;
address/undefined behavior checks remain active.

`span-probe.c` and `test-admission.c` also compile as native Windows C or C++17
callers with current `effects_win.c`, `lp_native_pure.c` and `lp2_wire_native.c`;
extract that platform's queue body into `queue_under_test.inc`. Rebuild every
native user after the internal request/event layout change. The optional Windows
network driver expects the probe in the owned remote task shown in `network.py`;
all source, caller, compiler and remote hashes must be captured separately.

`SpanConsumer.lean` uses the production Effects.Codec, emits the actual requests
and checks complete decoded responses. Its `accepts_sound` theorem concerns the
executed Lean predicate, not trusted C queues, sockets or runtime conformance.
Recorded native compiled-Lean flows, baseline prefix failure and negative
verification are in `evidence/transport-desktop-ws-spans-20261116`.

`LAKEPORT_KV_DIR` is an explicit developer/test store base: precreate a private
0700 directory inside the caller's canonical task tree. The app filename is still
appended. Invalid overrides terminate admission without falling back to normal
storage. The default store location is unchanged. These checks do not repair KV
string spans or promise protection against concurrent changes by the owning user.
