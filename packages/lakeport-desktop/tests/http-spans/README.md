# Legacy HTTP span regressions

Run `bash packages/lakeport-desktop/tests/http-spans/run-linux.sh` with GTK4 and
Pango/Cairo development libraries installed. `LAKEPORT_HTTP_TEST_TASK` selects a
fresh owned task directory. ASan/UBSan stay enabled. GIO network integration
probes disable leak detection only; no native leak-freedom claim follows.

These are actual production native helpers, decoder/response codecs and real
loopback HTTP peers. Host/session entry points are stubbed in the console probes;
these tests do not establish LP2 session conformance or full app acceptance.
Independent vectors include NUL/BOM, all ASCII bytes, multibyte UTF8, empty,
non-2xx, body limits, malformed/incomplete UTF8, file IO and network failures.
The stream peer withholds the terminal HTTP chunk until it observes delivery.
URI cases preserve encoded separators and omit literal fragments.

`HttpSpanConsumer.lean` emits typed requests and verifies native response
id/status/body through the production Effects.Codec. Its theorem covers the
actual executed acceptance predicate. Native allocations, queues and sockets are
trusted glue with runtime tests, not a kernel proof of their conformance. Headers
are a separately stated policy; the predicate does not claim header equivalence.
The C request relay uses the production decoder and exact queue clone before IO.

Windows probes compile against current effects_win.c, lp_native_pure.c and
lp2_wire_native.c, using one dynamic CRT. The C++ caller uses the C-compiled
backend objects. Copy the exact production queue body into queue_under_test.inc
for windows-lean-probe.c. Rebuild every native user after internal event layout
changes. The optional Windows test routes in these scripts assume the owned
remote task used by the recorded run; capture new sources/paths separately.

The sync text path has a65000-byte body ceiling. Buffered async reply metadata
and text have a60000-byte budget and final64000-byte event ceiling; oversize and
invalid UTF8 are client errors, not successful prefixes. These text interfaces
are distinct from negotiated binary plugin methods. Native OS buffers and legacy
push queues are not thereby proven bounded; backpressure/quotas and the existing
failed heap gate remain separate work.

Existing Windows explicit offline fixture mode is not a real HTTP receipt and
must not be counted as successful networking. Normal network/scheme failures use
client-error status0. The deprecated native C-string entries reject unknown
lengths; installed LP2 clients keep their wire shape and get decoded byte counts.

Legacy HTTP flow control additionally pauses the real native consumer at the
64-event / 262144-payload-byte pending queue ceiling, resumes and verifies every
chunk through the production span codec, then cancels/disposes blocked workers.
SSE60000/60001/70000 boundaries cover delimiters and EOF. Linux uses the actual
consumer handoff; Windows C uses the native unit and a C++17 caller separately
links its C backend. `windows-ui-probe.c` checks nonblocking UI overflow and
separate plugin policy. Compile Windows with the existing SDK's /MD, WinHTTP and
user32 inputs; run `flow.py windows` / `windows-cpp` from Linux with
`LAKEPORT_HTTP_FLOW_REMOTE_DIR` pointing to the private Windows task directory
containing flow-probe.exe/public-probe.exe (optional SSH host override). The peer
uses an owned ephemeral SSH reverse port; it does not use the Harbor port.
Only pending HTTP queue payload/counts are bounded here. Detached consumer lists,
per-producer allocations, job/history counts and OS buffers have separate limits
or open gates; this does not establish whole-process heap boundedness.

Request-resource cases now additionally hold four real sockets, reject a fresh
HTTP request, fresh stream and duplicate active ID before peer I/O, physically
cancel then reuse a slot, complete64 sequential requests with bounded retained
job counts, and exercise full/repeated/exhausted/active-target/reset cancellation
history. The256-ID ledger never evicts; saturation fails owner admission rather
than ACKing an unremembered cancellation. Fault probes inject thread-creation
failure into actual production admission; normal HTTP paths use actual OS I/O.
Compile `windows-resource-probe.c` as resource-probe.exe (C) and run
`admission.py windows` with the same remote-task environment settings.
`windows-history-causal-probe.c` compares preserved native subjects; it sends
only an isolated fixture POST when reproducing the old ring's unsafe reopening.

`framing.py linux|windows` sends fixed raw response bytes through both synchronous
and asynchronous effects, then checks the production response span codec.
`stream-framing.py` checks incomplete-body failure, retained partial chunks,
non-2xx responses, interim responses, chunk extensions/trailers, HEAD and bodyless
204/304. Windows requires `LAKEPORT_HTTP_WINDOWS_TASK` to name the private remote
directory containing sync-probe.exe and stream-probe.exe. Rebuild those callers
against the current production C backend; the stream caller also builds as C++17.

The desktop clients apply a 32768-byte response-header and 128-field policy.
GIO counts interim/status/blank-line bytes and fields cumulatively and bounds
trailers separately; WinHTTP uses native header/interim limits before validating
its returned metadata. Conflicting Content-Length, unsupported transfer coding
and TE+CL are rejected. This is a stated client policy, not full RFC conformance.
A truncated declared body must end with client status 0; already delivered stream
chunks do not establish successful completion. The OS HTTP/TLS implementations
remain trusted, and these limits do not establish whole-process heap bounds.

The HTTP request path uses `native_http_request_codec.h` to validate header shape
and quotas before heap allocation, then allocate the field array and strings at
their decoded sizes. The general WirePack codec remains unchanged.
`header-codec-unit.c` compares against that general decoder and exercises every
allocation failure in the large valid fixture. The evidence archive preserves
the exact reference source. `header-codec-cpp.cpp` links a C++17 caller to the C
backend. The Linux runner includes the C unit; Windows uses the same source and
its existing dynamic CRT configuration.

For the measured 128-field, 32768-byte logical-header fixture, requested decoded
heap storage falls from 8276352 to 34560 bytes on the tested x64 platforms.
This excludes allocator overhead, encoded input, other bridge allocations and OS
buffers. An integrated decoder allocation failure returns client status 0 with
`request_header_unavailable` before peer connection; it emits no partial list.


`redirect.py` exercises real buffered and streaming redirect peers: method/body
rewrites, same/cross/return-to-origin headers, relative/query/fragment/network
locations, five-hop success/six-hop rejection, invalid/userinfo/non-HTTP targets.
The fixtures deliberately close each connection and send `Connection: close`;
silently closing a supposedly persistent fixture can manufacture intermittent
WinHTTP receive failures. Run with `REDIRECT_STREAM=1` for streaming. Windows
uses `LAKEPORT_HTTP_REDIRECT_REMOTE_DIR` containing redirect-probe.exe compiled
from windows-redirect-probe.c and the C backend. `redirect-fault.py` additionally
uses redirect-fault.exe built from windows-redirect-fault.c (which includes the
production backend); do not link another effects_win.c into that fault executable.
The fault probe covers native option/context/event/callback/removal failures and
tracks the newly introduced callback events through shutdown. No normal network
response is fabricated by those supplemental failure injections.

`redirect-admission.py` sends every resource-test request through an actual307
before the held connection or response. It checks active cancellation, physical
slot recovery, history exhaustion and64 sequential jobs. Native WinHTTP redirect
callbacks have a final HANDLE_CLOSING event barrier before job storage is reaped.
The event barrier is not a new remote-write rollback or exactly-once guarantee.

The origin-change rule strips only explicitly supplied Authorization, Cookie and
Proxy-Authorization, and regenerates Host. Stripping persists on a chain returning
to its first origin. This does not classify arbitrary custom credential headers
or implement automatic cookie-jar management/isolation. Body-changing redirects
remove Content-Encoding/Language/Location/Type/Length, Digest and Last-Modified.
WinHTTP also removes body metadata on GET303, while GIO retains it. A missing
Location returns the actual307 on GIO but client0 on the tested WinHTTP. These
remain explicit platform differences, not universal fetch equivalence.

Optional `REDIRECT_TLS=1` expects task-local cert.pem/key.pem. The Linux test
caller installs cert.pem only as its own process-local GTlsDatabase; production
trust code is unchanged. `REDIRECT_UNTRUSTED=1` omits that test database. The
recorded Linux TLS corpus covers same/cross HTTPS, rejected downgrade before
cleartext target I/O, and untrusted certificate rejection. This run provides no
new Windows trusted-local-TLS/downgrade runtime receipt, Apple, Android or web
redirect receipt. Full transport parity and the existing heap gate remain open.
