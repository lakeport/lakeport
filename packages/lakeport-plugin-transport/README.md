# Versioned transport and full parity adapters

Work in progress under the ORIGINAL full transport parity assignment: all HTTP,
streaming/EventSource, socket, TLS, background transfer and supported advanced
transport adapters remain in scope. Harbor Chat's attachment state machine is a
concrete consumer, not the scope ceiling. The common-library shortlist applies
only to the separate new-package effort.
This is not a completed networking parity package or production support claim.

`LakeportTransport` defines typed methods `capabilities.v1`, `request.v1` and
`cancel.v1` through existing plugin effects. LP2 and old HTTP/WS tags are unchanged.
Probe capabilities per host generation; use `admitsMethod` before issuing.
Unknown/missing hosts reject through PluginError. Android targets API24+ and excludes PATCH;
web/Apple use the full v1 token. No new backend is enabled by installing a host.

Request wire uses nine nested WirePack fields: operation ID, method, HTTP(S) URL,
WirePack header pairs, canonical base64 body, absolute deadline milliseconds,
response byte limit, redirect (`error` or `follow`), credentials (`omit`). v1
isolates cookies and rejects sensitive credential headers. It does not implement
cookie jar management, authentication, manual redirects or connect/read deadlines.
Platform TLS trust remains enabled; there is no insecure bypass. Native stacks,
UTF8/base64 translation and effect dispatch remain trusted glue.

Response has four WirePack fields: status, final URL, headers, canonical base64.
HTTP errors remain responses. Network/TLS errors and local timeout/cancel are
structured plugin failures, with unknown remote write outcome retained. Four
concurrent operations are allowed per instance; Android also bounds worker queue.
The 60000-byte UTF8 wire bound fits the fixed 65536-byte effect codec. Internal
8MiB allocation guards are not a promise that an 8MiB body crosses LP2. Harbor
Chat's current shared contract admits **32768 decoded bytes**. Larger files need
chunked upload and consumer integration remain gaps. Buffered request.v1 does
not advertise streaming; the separate pull protocol below is now implemented.

`LakeportTransport.Binary` contains the actual Lean base64 functions used by chat.
`Multipart` is a bounded in-memory FormData helper preserving field order and
binary data, rejecting boundary collisions; file-backed streaming is unfinished.
EventSource's bounded compiled Lean client is described below; it does not
advertise universal or complete native EventSource equivalence.

Explicit cancellation and deadlines work independently of owner lifetime. Unscoped
v1 has no automatic owner-disposal cancellation. The separately negotiated scoped
v2 protocol below binds cancellation to an actual subscription. Cancellation does
not prove the remote write did not occur. See the scope/evidence/gap ledger in
`docs/implementation/152-http-sockets-parity.md`.


## Bounded pull protocol (separate capability)

`LakeportTransport.Stream` describes `capabilities.stream.v1`, `open.stream.v1`,
`read.stream.v1`, `close.stream.v1`. Old `capabilities.v1` is unchanged. Web and
Apple, Windows and eligible Linux libcurl hosts return `http-pull.v1`; Android returns the method-specific
`http-pull-get-head-post-put-delete-options.v1`. Use `Stream.admittedOpen` or
`Stream.admitsMethod`, not a guessed capability. Apple requires macOS12/iOS15;
older hosts report the stream feature unavailable without changing buffered HTTP.

Open uses the existing bounded Request encoding, returning handle/status/URL/
headers. Read is WirePack(handle,maxBytes), with1...24576 bytes requested; response
is WirePack(offset,eof,canonicalBase64). EOF has empty data. The consumer executes
`Stream.accept` before appending bytes: it checks canonical binary, exact offset,
per-chunk and total bounds and terminal state. `accept_bounded` proves the actual
function preserves its cumulative bound; it does not prove native socket fidelity.

There are at most4 handles per host instance and16 terminal-error diagnostics.
Explicit close retires locally and is idempotent; an active pending read is rejected
on cancellation. Opening is bounded by an absolute deadline; explicit abort before
open returns its handle remains a gap pending invocation context work. Expired or
failed handles retain one bounded error diagnostic, subject to16-entry eviction.
No physical owner-disposal cancellation/generation enforcement is claimed for v1.

Web consumes reader demand and keeps at most one platform chunk/backing buffer
of131072 bytes; larger chunks reject explicitly. Apple pulls AsyncBytes only when
asked and buffers at most the requested bytes in adapter code; its OS iterator
buffering remains trusted. Apple reads may wait for the requested count or EOF.
Java reads the InputStream on demand, protects four physical leases until cleanup
finishes, and detects truncated identity Content-Length bodies. Cooperative close
can delay physical slot reclamation; local retirement is immediate. Metadata and
encoded responses remain below the existing LPDT payload ceiling. Responses may
exceed a single effect payload by repeated reads, up to the declared total bound.
This does not yet enable large uploads or raise Harbor Chat's32KiB file contract.

Real524291-byte HTTP fixtures and a compiled Lean client ran through Node fetch,
macOS URLSession and the JVM core, including failure/resource cases. iOS has SDK
typecheck evidence for these stream sources; Android has strict compile and actual
min-api24 DEX checks. Neither is a device UI receipt. Linux now also passes the
real524291-byte compiled Lean consumer, HTTP/failure corpus and read-only native
buffer/demand/cleanup observations. Windows WinHTTP passed the same real transfer
and compiled Lean cursor, plus native read-demand and shared-slot observations.
Desktop scoped ownership,
full EventSource host integration, upload progress/background transfer and advanced
transports remain REQUIRED original-scope work, not deferred for lack of an app.

## Subscription-owned pull v2

`LakeportTransport.ScopedStream` uses `owner.stream.v2` to establish a fresh live
owner. Negotiate `capabilities.scoped.stream.v2`: web/Apple return
`http-pull-owned.v2`; Android excludes PATCH with
`http-pull-owned-get-head-post-put-delete-options.v2`. JSON open/read/release
methods use foundations' resource shape1, correlated epoch+ID+offset, canonical
base64,24576-byte reads and60000-byte UTF8 frames. Resource IDs differ from the
internal v1 handles. Each host looks up a real live owner and its resource map.

Unsubscribe revokes that owner and cancels an opening request before headers or
an active read; stale/foreign/released IDs reject. Native Apple/Android use the
SDK owner scope's registration/finish race for one local terminal callback.
Resource leases remain registered between reads until EOF/error/release. Four
owners and four resources per owner are admitted, subject to a shared four-stream
core limit; negotiated logical buffer quota is1MiB, excluding hidden OS buffers
and encoded frame copies. Cleanup slots are retained while adapter operations
settle; cancellation does not guarantee immediate socket reclamation or rollback.

Real524291-byte HTTP and failure/disposal tests passed in Node fetch, macOS and
the production JVM core. The actual C-compiled Lean JSON codecs/cursor consumed
each of these hosts, including post-unsubscribe rejection. Android production
sources passed strict SDK compile and DEX API24 verification; iOS sources passed
SDK typecheck. Scopedv2 is not yet exercised in a complete app artifact/device
or browser/Wasm consumer. Old accepted v1 app receipts are separate evidence.

## Desktop buffered v1

Linux now loads system libcurl.so.4 dynamically, checks HTTP+HTTPS/TLS/thread
safety/version, and reports empty capability/unavailable when the dependency is
missing. Only unmodified pinned public SDK headers/copyright are vendored.
Windows uses WinHTTP/SChannel and CryptoAPI with native UTF8 conversion; its
capability probe checks required security/decoder options. Automatic cookies,
authentication and ambient proxies are disabled. Both retain four physical slots
until underlying cleanup settles. Windows uses async handles and retains callback
context through HANDLE_CLOSING; local completion frees the logical request ID.
Linux additionally advertises bounded `http-pull.v1`, with one owning curl worker
waiting for read demand and at most131072 bytes in its adapter buffer. Buffered
and pull operations share four physical leases; one pending read is admitted per
handle. Windows issues async QueryDataAvailable/ReadData only for pending demand
and uses a16384-byte adapter buffer; its context/physical lease survives until
HANDLE_CLOSING. Both desktops advertise pullv1 separately from bufferedv1;
Both desktops now have scopedv2 native and consumer-package phases below;
interactive GUI networking flow remains open.

Actual Linux and Windows HTTP/TLS/failure/concurrency corpora passed. Actual
C-compiled Lean AttachmentTransfer consumed each host against the real local
Harbor service with27741 exact bytes. These are native adapter/consumer checks,
not complete GTK/Windows GUI app acceptance. See the per-target receipts in
`evidence/transport-linux-http-20261115` and `evidence/transport-windows-http-20261116`.
Linux pull's separately pinned sources and observations are in
`evidence/transport-linux-pull-20261116`; Windows pull's in
`evidence/transport-windows-pull-20261116`. Both also passed all7 pull methods,
binary bodies, duplicate/hidden headers, native gzip/decoded-byte quota,
redirect/cookie/userinfo policies and real untrusted-CA rejection. None closes
desktop GUI or the remaining TLS trust/hostname/expiry cases.

The Binary helper now uses tail accumulators. Both old/new native versions pass
943 independent canonical fixture checks; new actual compiled Wasm passes943 at
the existing1MiB stack, while the old version traps on all9 large encode/decode/
round-trip cases. Binary-only and Binary+WirePack app artifacts still failed;
the subsequent parent Pack closure fix completes the concrete browser Upload
regression in artifact f877a900. Actual app PUT/GET and independent message/object
receipts are separate from codec tests; see `evidence/transport-browser-app-20261116`.
Full parity, heap growth and remote production gates remain open.

## Bounded EventSource client phase

`LakeportTransport.EventSource.Client.step state input nextId` returns state,
effects, notices and the next shared effect ID. Inputs are start/config, close
and actual effect responses; notices are opened, message and structured error
with reconnect ownership. The client probes scoped pull support, subscribes a
native owner, validates MIME/status and decoded chunks, carries dispatched IDs,
executes retry timers and disposes its owner on terminal status/close. An app
must execute the returned effects and feed their responses through this function.

Incremental replacement UTF8 decoding and field/reconnect decisions execute in
Lean. Independent85507 UTF8 vectors and fixed SSE vectors at every byte cut pass
native and compiled-Wasm tests at1MiB stack, including1MiB fields/overflow.
Actual C-compiled client tests through Node fetch, macOS URLSession and JVM HTTP
observed live events before EOF, Last-Event-ID carry/reset, retry/204 stop,
bad-MIME termination, and connection-loss recovery. macOS declared-length
truncation reports a native error; the incomplete chunked fixture instead became
clean EOF. That error-classification gap and failed test remain preserved.

This phase uses isolated omit cookies; credentials requests reject unavailable.
NonASCII reconnect IDs and timer delays above2147483647ms also reject explicitly.
One-byte reads preserve prompt delivery on Apple's requested-count iterator;
efficient batching remains open. Linux/Windows native scoped/EventSource and
package checks pass; interactive GUI networking flow remains unaccepted.
Full app/device and browser/Wasm network receipts,
explicit-close race validation, credential/header equivalence and complete
EventSource semantics remain open. See `evidence/transport-eventsource-20261116`.

## Windows scoped native phase and package gate

Windows now implements the existing scopedv2 contract using a real subscription
registry, private resource IDs and native Windows.Data.Json parsing. Revocation
atomically prevents new work, cancels opening/pending operations once and keeps
physical leases until HANDLE_CLOSING. Four owners/resources are admitted subject
to four shared buffered/pull/scoped physical slots. Sixteen bounded one-use
terminal diagnostics preserve idle-timeout errors after retirement.

Actual Windows tests passed transfer524291, cancellation before headers/during
read, stale/foreign IDs, requestID0, strict JSON/safe integers and20 expiries with
oldest-four diagnostic eviction. Actual compiled Lean scoped cursor and
EventSource normal/network/MIME flows passed, as did buffered/pull regressions.
MSVC execution and exact-packager-flags Clang compilation are separate receipts.

The initial package-style GNU/static link failed on missing `liblibcpmt.a` from
MSVC C++runtime directives. Foundations subsequently fixed the general runtime
link and staged/audited three app-local VC DLLs with zero unresolved imports.
Normal CLI packaging of existing workspace-board plus frozen transport passed;
exact Clang native/compiled-cursor and headless-render checks passed. Interactive
SSH window paint failed (visible0/frames0); no GUI flow is accepted. Adapter and
manifest stayed unchanged, with no default-library suppression or Lean runtime
archive change. Frozen source, historical failure and final package handoff:
`evidence/transport-windows-scoped-20261116`; general runtime evidence:
`evidence/windows-package-runtime-20261116`.

## Linux scoped native and package phase

Linux binds the same owner/resource contract to its curl worker and optionally
loads system `libjson-c.so.5` (version and symbols checked). Missing JSON support
hides only scoped capability and rejects scoped methods as unavailable; actual
legacy buffered/pull HTTP remains usable. Public SDK headers/copyright are
vendored unchanged; no runtime binary or global development package is installed.

Native scope/cancel/strict-JSON/quota/diagnostic tests, compiled Lean524291 cursor,
operational SSE cases and legacy regressions pass. ASan/UBSan passes with leak
detection disabled. Normal CLI built an isolated copy of existing workspace-board
plus full current transport in48.9s using the GTK4 host. Native headless smoke
and Cairo render pass; root App files were untouched. Interactive GTK networking
flow and heap-growth acceptance remain open. Exact source, consumer and negative
dependency receipts: `evidence/transport-linux-scoped-20261116`.
