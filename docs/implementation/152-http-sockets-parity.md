# HTTP and sockets parity workstream

2026-11-15; active implementation. Owner: transport thread. This note reserves
transport code before edits. Parent confirmed transport sections reserved; parent
owns catalog (`153`), foundations owns general packaging/schema. Media/device owns capture,
playback, permissions, lifecycle, BLE and reachability. Transport owns HTTP,
background transfers, sockets, WebRTC/WebTransport, gRPC/Connect and generic IPC.

New code lives in `packages/lakeport-plugin-transport/`, using versioned
PluginMethod/PluginStream descriptors and the existing LP2 payload plane. No
Types.lean sum additions, boot rewrites or general plugin manifest changes.
Shared native/boot insertions require narrow section coordination. New methods
are opt-in after a versioned capability probe; missing/old hosts reject through
existing structured plugin errors. No backend capability is enabled by this note.

## Original full parity scope restored

Russell clarified that the earlier common-library narrowing was mistaken for
this workstream. It applied to the NEW package effort only. The ORIGINAL full
transport parity assignment is active: binary HTTP, FormData/multipart, progress,
timeout/abort, redirect/cookie/header/error policy, bounded streaming/backpressure,
complete EventSource, WebSocket binary/fragmentation/network failures and app-owned
reconnect, TLS, uploads/downloads/background transfer, and supported-platform
WebRTC/WebTransport/gRPC/Connect/IPC socket adapters. All host adapters and shared
transport contracts/codecs remain transport ownership. These are implementation
and runtime-validation obligations, not deferred until an app requests them.

Keep Harbor Chat integrations, concrete consumers and actual-platform evidence;
they supplement the per-platform matrix rather than defining a scope ceiling.
Coordinate camera/filesystem attachment acquisition with media/device, credentials
with foundations, and all shared host sections before editing. Object upload alone
is not a delivered chat-message attachment: confirmed-upload plaintext-link
association through the existing send/outbox remains a separately tested app step.

Shared JSON proof rewrites previously blocked Android consumer validation. The
single-owner stabilization and subsequent accepted combined APK are recorded
below. No shared JSON was reset or edited by transport, and compile lock identity
was preserved. Historical accepted iOS/Android receipts stay unchanged.

## Behavioral denominator

Official references inspected 2026-11-15: [RN 0.88 networking](https://reactnative.dev/docs/network),
[Capacitor v8 HTTP](https://capacitorjs.com/docs/apis/http),
[NSH 0.5.1 networking](https://nsh.dev/docs/networking/), and
[NSH standard modules](https://nsh.dev/modules/standard-modules/).
RN documents fetch, XHR and WebSocket, with native security/cookie caveats.
Capacitor distinguishes web fetch from native HTTP and native timeouts/redirects.
NSH's networking guide and globals/module pages disagree on WebSocket globals;
compare its explicit `websocket` module separately. No ecosystem-wide equivalence
or percentage follows from these API descriptions.

The following is the initial2026-11-15 full-behavior gap snapshot. A G can remain
valid after a narrower phase passes; the current bounded-evidence table below
identifies those executed subsets.

W/I/A/M/L/D = web/iOS/Android/macOS/Linux/Windows. E = existing partial host
implementation described in 150, G = implementation/evidence gap, T = new adapter
tested only in the named evidence below. G does not mean OS unsupported.
Each row needs positive and malformed inputs, unavailable, denied where relevant,
timeout/cancel, stale owner, resource limits and real network failures.

| Behavior | W | I | A | M | L | D |
| --- | --- | --- | --- | --- | --- | --- |
| RN fetch/Cap HTTP methods, text, headers and non-2xx response | E | E | E | E | E | E |
| Binary request/response, empty body/HEAD, octet preservation | G | G | G | G | G | G |
| NSH FormData duplicate fields/files, generated boundary, escaping, binary upload | G | G | G | G | G | G |
| XHR-style progress; unknown totals, terminal-once and cancellation | G | G | G | G | G | G |
| Absolute timeout vs connect/read timeout; abort after write => unknown remote outcome | G | G | G | G | G | G |
| Redirect follow/error/manual, cross-origin auth stripping, cookie credentials/isolation | G | G | G | G | G | G |
| Duplicate/request forbidden/response hidden headers, HTTP vs TLS/DNS/connection errors | G | G | G | G | G | G |
| Bounded stream, backpressure and bounded metadata, disposal/slow-consumer | G | G | G | G | G | G |
| EventSource UTF-8/BOM/CR/LF, data/event/id/retry, Last-Event-ID, reconnect, 204 stop | G | G | G | G | G | G |
| WS text/base64 binary | E | E | E | E | E | E |
| WS fragmented messages/control interleave/limits, network close, buffered sends | G | G | G | G | G | G |
| Explicit app-owned WS reconnect and capability reset, no automatic write replay | G | G | G | G | G | G |
| TLS valid/invalid CA/hostname/expiry, platform trust, no insecure bypass | G | G | G | G | G | G |
| File upload/download, resume/range/integrity, progress, file ownership | G | G | G | G | G | G |
| Background transfer persistence/relaunch, cancellation and entitlement denial | G | G | G | G | G | G |
| WebRTC signaling/session/datachannel ordering/binary/backpressure/ICE failures | G | G | G | G | G | G |
| WebTransport streams/datagrams/close/congestion/TLS unavailable | G | G | G | G | G | G |
| gRPC/Connect framing/trailers/status/cancel/deadline, streaming modes | G | G | G | G | G | G |
| NSH net TCP/Unix/IPC connect/listen/read/write/half-close/quotas/permission | G | G | G | G | G | G |

## Trust and verification

Compiled Lean remains application execution. Native networking, TLS stacks,
platform permissions and codecs are trusted glue. Pure codec/admission proofs
cover their stated functions, not delivery or remote exactly-once execution.
Timeout and abort never establish that a remote write did not happen.

macos-vm is linked/reachable; SSH succeeds; Xcode 26.6 (17F113). No bare-metal
access. Device interaction uses device tools. Disk checked: 103 GiB free.
Task/TMPDIR: `/home/ubuntu/.cache/lakeport/tasks/transport-20261115`.
Compile lock identities/order retained: `/dev/shm/lakeport-pure-compile.lock`
(coordination only), then `/tmp/lakeport-lean-build.lock`; inspect lslocks and
acquire both, never replace/bypass them. Parent has no current compile ownership.

Historical heap criterion remains FAILED (179552 vs 155088 bytes). Whole CLI
remains 23/24, live MCP readiness timed out under compiler lock contention.
Neither is changed by transport-only checks. Full parity remains open.

## Concrete consumer handoff (in progress)

Media owns `App.lp` composer, attachment helper/import, media state/press/effect
sections and manifest requires. Transport owns `Domain/AttachmentTransfer.lean`
and new shared `HarborContract/AttachmentsV1.lean`; exact API sent to media owner.
No transport edits to App.lp. Secure-storage owner retains credential/settings.

New worker attachment route is modular (`src/attachments.ts`), with narrow imports
and routing in index.ts/types.ts and optional R2 binding in wrangler.toml. New
`Harbor/AttachmentPolicy.lean` dispatch is additive; existing message versions and
LP2 ABI unchanged. Backend policy build includes both shared attachment contracts
and executed Lean decisions. `ATTACHMENTS_V1` defaults to `disabled`; no deployed
server may advertise before frontend integration/validation. No remote resource
creation or deployment is performed by local tests. Demo identity/public storage
limitations follow existing public chat, not a production authorization claim.

Current adapter fixtures: URLSession macOS real local HTTP (10 case groups), iOS
simulator SDK typecheck only; web host via Node fetch (6 groups); Java core real
URLConnection sockets (10 groups), Android strict API35 compile. None alone closes
native app acceptance. Cookie credentials, owner-disposal physical cancellation,
stream backpressure/progress, Linux/Windows binary adapters and full TLS failure
corpus remain gaps. Android v1 rejects PATCH and advertises a narrower token.
App integration/native device flow and real storage tests are still pending.

### App payload ceiling correction

`LakeportEffects.Codec.effectLimits.maxBytes = 65536` is tighter than the app's
public/held capacities. AttachmentV1 therefore admits **32768 decoded bytes**,
not 8 MiB. Adapter request/response wire is bounded to 60000 UTF8 bytes and larger
responses reject with RESPONSE_WIRE_LIMIT. Adapter internal response allocation
limits are not a promise that an 8 MiB body crosses LP2. Media read chunk must be
small enough for base64 plus metadata (16384/24576 bytes), even though native FS
handles permit larger reads. Existing avatar walter.png is 27741 bytes and fits.
Larger photos need chunked transfer and remain unfinished; no silent downscaling.

## Verified service and adapter integration (2026-11-15)

Evidence: `evidence/transport-app-20261115/verification.json` and raw logs.
The local workerd/R2 service executes the new shared Lean admission policy from
the bound backend Wasm receipt. Upload/download of the real 27741-byte chat PNG
preserves SHA256 `f50e34bcf51f6dc5a2ce67d7c9a34ed05d0755533c047e2dc682348cfc8d85b0`.
Same-ID/same-byte retry reuses; conflicting bytes reject409; missing file404;
32769 bytes reject413; restart preserves stored bytes; disabled capability503.
The default configuration remains disabled, and no remote deployment occurred.

The same service flow passed through actual macOS URLSession and JVM
URLConnection adapters, with cancellation and unreachable-endpoint errors.
This is a real chat service integration, not simulator UI evidence or an Android
device test. Existing compiled policy/codec/workerd/D1/WebSocket regression12/12
passed after the additive backend change. Host Node fetch tests7/7 passed,
including an actual effect-codec32768-byte budget fixture in both directions.
Isolated Lean helper codecs/admission/terminal guards passed. Compiled Lean
client relay is in progress; real app UI remains media owner's acceptance gate.

Old ChatState HTTP replies could previously mutate after reconnect. With source
hold released, the transport section now ignores `req < conn`; connection IDs
come from the monotonic allocator. HTTP key preservation and state preservation
proof branches were updated; stale/current response theorems describe the actual
reducer. Next combined app check must validate this source update. Earlier iOS
artifacts retain their earlier snapshot identity; no new fix is attributed to them.

Compiled client relay subsequently passed on both native adapter routes: generated
C from the actual `Domain.AttachmentTransfer` functions negotiates the two
capabilities, uploads the real PNG, downloads identical bytes with the same
persisted ID, and rejects a late success after local cancellation. No JavaScript
client reducer or remote Lean fallback is used. The relay is explicitly not
simulator interaction or an iOS/Android UI receipt. See
`compiled-client-apple-service.log`, `compiled-client-java-service.log` and the
native client executable hash/build script in verification.json.

### Native app UI acceptance — concrete tool blocker

Media owner reported actual Harbor Chat Photos picker and preview success on
macos-vm iPhone17e `9DB68F25-E924-4093-8BEE-B20493AA16A3`: selected27741-byte
seeded PNG, status `Photo ready. Save draft or upload`, accessibility label
`attachment-27741.png`. This report is attributed to the media owner; its device
receipts/screenshots remain in that workstream's evidence, not fabricated here.

Further interaction stopped after agent-device main-thread watchdog timeout and
one advised screenshot-coordinate retry failed with `runner still finishing
previous command`. Device policy requires stopping; no SSH/simctl interaction
workaround was used. **UI upload/download/restart are not verified.** The latest
Download/import/exact-byte-indicator/endpoint-reset UI sources require a new
combined build/check; earlier captured native artifact evidence cannot cover them.
The successful compiled client/native adapter/chat service tests above remain
separate evidence. Local worker18789 and Mac loopback forward are retained for a
future permitted device session. No background transfer or full-size photo claim.


### Android API24 gate correction

The first real combined APK build rejected production java.util.Base64 as API26
against chat minSdk24. This was an actual failed gate, not successful Android
runtime evidence. The transport now uses a bounded canonical pure-Java codec
built from API1 primitives; no minimum SDK was raised. Oracle checks cover all
65536 two-byte inputs, all padding lengths/app bounds and malformed/noncanonical
rejection. Real JVM HTTP/TLS and compiled client-to-chat service checks passed
again after the change. The full APK/static API gate is owned by foundations and
must be rerun before reporting Android APK success. The Java oracle's use of
java.util.Base64 is test-only and is not in the plugin manifest or APK sources.

The stale HTTP fix subsequently passed a fresh narrow check through all relevant
Domain modules and current StyledView/Memo, followed by an explicit axiom audit
of stale/current processing, outbox-key preservation and state preservation.
Axioms are the existing standard `propext`, `Classical.choice`, `Quot.sound`;
there is no sorryAx. This remains distinct from a new complete app artifact.

After the Android codec correction, actual production transport classes were
compiled to DEX with d8 min-api24 and checked using Lakeport's real API checker:
**pass:true,95 framework references, above_min_sdk:[],problems:[]**. This is the
transport DEX gate, not the full combined APK or Android UI gate. Foundations
retains the combined APK build. No app minimum SDK was changed.

Foundations subsequently reported the latest combined iOS app build **passed
(401.3 seconds)**, including the stale/current HTTP fix in the real root consumer.
Its accepted receipt and source snapshot remain under
`evidence/native-package-foundations-20261115/` as `latest-ios-app-receipt` and
`latest-ios-source-snapshot` artifacts; do not rewrite prior receipts. This is a
build result only: no latest install or UI success is asserted while the device
runner is blocked. The final combined Android APK retry remains foundations'
ongoing gate, including the corrected API24 codec without raising minSdk.


### Combined Android gate passed

The subsequent full Android debug APK packaging and minSdk24 API gate passed
(141.2 seconds,13022689 bytes), including the API1 base64 codec and early
Application lifecycle hook. minSdk remains24. The accepted build log is
`evidence/native-package-foundations-20261115/chat-android-build-context-api24.log`;
its receipt is `latest-android-app-receipt.json` in the same directory. Their
hashes are recorded in the transport verification record without rewriting those
receipts. This supersedes the pending combined APK disposition above; the initial
API26 failure remains historical evidence. Installation/account-device work is
owned by foundations. **No Android UI success is asserted.**


## Resumed full-scope implementation: bounded pull

New versioned stream descriptors/Lean cursor and web/Apple/Android adapters live
in the existing transport package; old buffered request/capability meanings and
LP2 are unchanged. Owned manifest source lists declare the new Swift/Java files;
no general manifest schema or shared host runtime was rewritten. Auth-header
restrictions are preserved. Live Access auth remains disabled; no secrets are
routed through Lean, generic headers or logs as a workaround.

| Executed path | Evidence and limits | Still open |
| --- | --- | --- |
| Web host via Node fetch | Real524291-byte HTTP;24576-byte bounded reads; exact offsets/EOF; one pending read;4 handles; deadlines/cancel/network/quota/trace tests; compiled Lean cursor consumes actual chunks | Browser/Wasm consumer execution, owner context, OS buffer conformance |
| macOS26.7.2 URLSession AsyncBytes | Real524291 bytes including delayed consumer; same read/error/resource corpus; compiled Lean cursor relay; old buffered HTTP/TLS corpus passes | Complete app integration, native OS buffer measurement, older-OS runtime denial fixture |
| iOS | New stream sources typechecked against iOS17 simulator SDK | New app build/device execution and blocked UI runner; no extrapolated macOS success |
| JVM URLConnection core / Android glue | Real524291 bytes and failures via JVM; compiled Lean cursor relay; API24 DEX gate109 framework refs, above_min_sdk[]; old buffered corpus passes | Android device runtime/consumer build affected by shared JSON; not a JVM-to-device conformance claim |
| Linux / Windows | Structured missing/unimplemented capability paths retained | REQUIRED binary/pull native adapters and per-platform runtime corpus |

Evidence is recorded separately in `evidence/transport-pull-stream-20261115/`;
earlier accepted artifacts/receipts are retained. The first Apple push/suspend
prototype FAILED the slow-consumer buffer test and was replaced by demand-driven
AsyncBytes. A JVM InputStream accepted premature identity-body EOF; the adapter
now checks advertised identity Content-Length and reports truncation. Failed
attempt logs are preserved rather than hidden by later passing runs.

`Stream.accept_bounded` proves the actual consumer admission bound; the compiled
native Lean test executes that function on each real host chunk. It does not
prove native TLS, scheduling, buffer internals or platform resource availability.
This phase does not close full streaming parity: open-before-handle abort,
owner-generation enforcement, large uploads, progress/background behavior,
EventSource integration, all advanced transports and Linux/Windows remain open.
The32KiB app contract remains unchanged. JSON Swar/Parser/Serializer stabilization
is parent-owned; no shared JSON source was reset or edited by transport.


### Actual accepted Android app attachment flow

Media owner subsequently executed accepted combined APK
`bc93158ed498f6cd37489ef74c0985936e89b6823b3f9116ab9219fe9a57ba87`
on5554: actual OS DocumentsUI selection of27741-byte PNG, photo+text draft save,
process relaunch restore, support probe, upload, download and the exact-byte UI
indicator passed. This is the existing buffered attachmentv1 consumer path; it
does not establish pullstreamOSUI or scopedv2 behavior. No message Send occurred
in that initial run, so object storage alone is not labeled message delivery.

Transport independently read the actual service object
`1e62ce29-eeaa-47ac-87bd-f2d90970fa25` after captured PUT201/GET200. It is27741
bytes, image/png, SHA256
`f50e34bcf51f6dc5a2ce67d7c9a34ed05d0755533c047e2dc682348cfc8d85b0`,
matching the seeded PNG exactly. The receipt and pre-verifier worker excerpt are
in `evidence/transport-pull-stream-20261115/android-app-object-receipt.json`.
No private app FS or run-as bypass was used. The worker text log lacks UTC
timestamps;22:53 correlation is attributed to the media owner's execution report.

Subsequently the real app sent an attachment-only message. Independent read-only
LP1v2 history as recipient maya observed exactly one stored record, sequence112,
id/client_msg_id `c-walter-1044`, channel `compiler-internals`, author walter.
Its body is exactly `selected-photo: http://127.0.0.1:18789/api/attachments/v1/1e62ce29-eeaa-47ac-87bd-f2d90970fa25`.
The earlier draft caption is absent and is not asserted. Following that observed
link returned200 and the same27741-byte/hash PNG. Raw LP1 and receipt are in
`android-app-message-recipient.lp1` and `android-app-message-recipient-receipt.json`
under the pull evidence directory. This is second HTTP protocol-client receipt,
not a second GUI or personal sender-ACK observation. Baseline stored count1 was
read before a UI retry; transport made no message write/retry. Loopback local-test
recipient-origin consent does not establish production reachability.

### Scoped pull v2 implementation ownership

The next additive scope uses existing plugin subscriptions to own a native scope;
subscription disposal cancels open/read/resource leases. New JSON descriptors
consume foundations' resource shape without reinterpreting v1 IDs. Public v2 IDs
must differ from internal v1 handles, and native scope lookup authorizes them.
Transport owns new scoped codec/adapter modules and narrow integration in its own
plugin entrypoints, not shared host lifecycle code. No v2 capability may be
advertised by a platform until its disposal/pre-handle cancellation path is real
and tested. Existing accepted v1 source pins/artifacts are retained separately.

### Scoped v2 executed host phase

Web, Apple and Android now implement the separately negotiated owner subscription,
JSON descriptor/open/read/release methods. Each binds ID lookup to a real live
owner object and keeps resource leases between reads. Native Apple/Java use the
stable SDK `LakeportOwnerScope`; invocation terminal registrations are separate
from lifetime cancellation. Public resource IDs differ from internal v1 handles.
No shared host runtime, core context, JSON implementation or LP2 fields changed.

| Target | Executed evidence | Gate still open |
| --- | --- | --- |
| Web via Node fetch |17 current HTTP/pull/scoped/budget tests; real524291 bytes; pre-header abort, pending read disposal, stale/foreign IDs, idempotent release, quotas, deadlines, network failure; synthetic noncooperative-fetch cleanup bound | Browser/Wasm app consumer and browser-owned subscription teardown |
| macOS26.7.2 | Real URLSession:4 scoped groups,5 old pull groups,12 buffered HTTP/TLS groups; actual SDK owner scope/registry compiled | Complete native app scoped consumer and lifecycle UI |
| iOS | Current scoped/pull/buffered sources plus actual registry/scope typecheck against simulator SDK17 | New combined app build/device scoped execution; stopped runner is not bypassed |
| JVM core | Production Java transport + native owner scope + API24 AOSP JSON implementation execute real HTTP scoped4/pull5/buffered12 groups | Not an Android OS runtime claim |
| Android | Strict SDK35 compile; actual production classes+Scope DEX API24 gate passes153 refs,problems[],above_min_sdk[] | New scopedv2 app artifact, device runtime/lifecycle |
| Linux/Windows | No new scoped/binary/pull runtime claim | Required host adapters and runtime corpus remain open |

The actual C-compiled Lean `ScopedStream` JSON codecs, admission and cursor consumed
524291 exact bytes separately through web/macOS/JVM, including real owner
subscription and post-disposal open rejection. Kernel checks for `revoked_rejects`
and `accept_bounded` use standard propext/Classical.choice/Quot.sound, no sorryAx.
They prove executed client admission, not native authority, TLS or scheduling.
New evidence/source hashes are in `evidence/transport-scoped-stream-20261115/`;
the accepted Android v1 artifact/pins are unchanged and do not cover this phase.

Failed attempts remain: idle HTTP/1.0 header-only fixtures did not establish an
open response before deadline; an initial Java fixture incorrectly assumed a read
fills its requested count. More materially, Apple idle AsyncBytes disposal
stranded cleanup slots. Explicit task cancellation, terminal iterator drain and
worker accounting now retain slots until outstanding adapter work settles, and
the current runtime corpus passes without increasing four-slot limits. Hidden
OS networking/buffering remains trusted; immediate socket reclamation or remote
rollback is not claimed. Metadata/read frames are bounded60000 UTF8 bytes;
reads24576; four owners/four resources per owner subject to shared four-stream
core quotas; negotiated1MiB logical buffering excludes hidden OS/encoded copies.

The actual UI Retry subsequently completed on an empty outbox. One final
independent history GET was issued after receiving that completion message:
matching `c-walter-1044` count1, full MSG row byte-identical. Receipt
`android-app-message-after-confirmed-retry-receipt.json` under the pull evidence
directory records causal ordering; no exact UI completion time, personal ACK
frame, duplicate wire SEND or production-origin claim is inferred.

### Desktop implementation reservation

Linux adapter work stays inside transport's `native/linux/`: system libcurl.so.4
is loaded dynamically with version/TLS/thread-safety checks, using pinned,
unmodified public SDK headers and original copyright under `vendor/curl`.
No binary dependency or global SDK installation is introduced. Missing/ineligible
libcurl must yield an empty capability/structured unavailable result. Existing
manifest linuxC/linuxLibs fields suffice; no general packager changes are owned
here. Windows is linked and existing SSH access succeeds; MSVC and Python are
installed. Windows runtime validation is available, not presumed blocked by Linux.
Desktop adapters remain unadvertised until their actual paths/tests pass.

Linux bufferedv1 now passes strict C11 compilation,12 real HTTP/TLS groups,
same-process method/binary/header/quota/cancel/failure tests, and the actual
C-compiled Lean AttachmentTransfer against the local Harbor service (27741 exact
bytes and durable identity). ASan/UBSan corpus passes with leak detection disabled;
no heap-growth or full GTK app claim. Manifest integration uses only existing
linuxC/init/libs fields. Missing library negative injection returns empty
capability/unavailable4; no synthetic successful transfer is used. Linux pull and
scoped capability responses remain empty. Source hashes, original SDK header
provenance, binaries and logs: `evidence/transport-linux-http-20261115/`.

Windows HTTP implementation uses asynchronous WinHTTP request handles, callbacks
and owned executor cleanup. Microsoft's [CloseHandle contract](https://learn.microsoft.com/en-us/windows/win32/api/winhttp/nf-winhttp-winhttpclosehandle)
warns against closing an in-progress synchronous request and requires retaining
context until HANDLE_CLOSING. Accordingly local cancellation wakes the worker;
it closes an async request and retains the physical slot/context until its last
callback. Automatic cookies/authentication are disabled with the documented
[request options](https://learn.microsoft.com/en-us/windows/win32/winhttp/option-flags).
No Windows implementation/runtime success is recorded by this design note.

The subsequent Windows native implementation passed MSVC C++17 W4/WX with
exceptions/RTTI disabled,12 HTTP/TLS groups and the shared same-process desktop
corpus. Actual C-compiled AttachmentTransfer reached the real local Harbor service
through WinHTTP with27741 exact bytes/durable identity. Default system-trusted
HTTPS HEAD example.com returned200 on both Windows and Linux. Windows source and
binary hashes were compared on the remote machine to the current owned sources.
Only existing windowsCpp/initSymbols/libs fields were added; the production unit
is self-contained for the packager's flattened staging. Exact receipts and failed
attempts are in `evidence/transport-windows-http-20261116/`.

Windows failures found and fixed: logical request ID reservation outlived local
completion while native cleanup continued; redirect-policy application re-enabled
follow despite the disable flag; unsafe userinfo redirect was blocked by the OS
but incorrectly returned302success. Physical cleanup remains separately bounded;
error/mutation redirects use NEVER policy, and remaining unsafe redirects reject
explicitly. Both desktop adapters now test redirect cookie isolation and userinfo
denial before any target request; invalid900 statuses reject. Linux exact-policy
follow-up is `verification-policy.json` in its evidence directory. No complete
desktop GUI/pull/scoped acceptance or whole-framework all-green claim follows.

## Browser stack failures and narrow codec release (2026-11-16)

Actual web-consumer testing is media-owned and uses the accepted frozen v1
package, not current scoped/desktop transport sources. A routed static-document
fixture produced Chromium Local Network Access denial for WS despite HTTP200;
a real localhost static server removed that admission failure and established
real HTTP/WS/Attachmentready. Upload then trapped before PUT. Parent preserved
the exact original `b9fbf9ec…` artifact and replayed all81 calls identically;
order80 was a Maximum-call-stack failure in non-tail `decode64List`.

Transport's narrowly authorized replacement changes only Binary.lean private
encoding/decoding to reversed accumulators and a final tail reverse, with public
functions/canonical rules unchanged. Original source SHA
`ab4424588742bdbed4a9c9c8bf246cc2086de12d0d713dffeb6ba82c6d0abaf8`
is preserved. Candidate SHA
`890920576664d737bd2ff43bfecc02f9bc9d841904592ff1acf20428820c5a81`
passed943 independent native checks, including a1MiB native stack, and943 actual
compiled-Wasm checks at the unchanged1MiB stack/32MiB initial heap. Fixtures cover
RFC4648 literals, every byte singleton and ordered256 bytes, exact27741-byte PNG,
27741/32768 patterns, canonical padding/unused bits, malformed/nonASCII/truncated
inputs. Both old/new native versions agree with independent expected values;
the old standalone Wasm passes934 small/invalid cases but traps on all9 large
encode/decode/round-trip cases. Generated candidate C has loop jumps, no worker
self-call. Evidence: `evidence/transport-base64-stack-20261116/`.

The shared Binary source was updated only after this task-local validation and
explicit handoff. Media then built ONE normal CLI candidate from its SAME frozen
consumer, overlaying only Binary:57.3s,44 hits/1 miss, Wasm
`e47284ce5097953d615536f064964fe4d09dfe469c4b1c1564096abeca31ffe6`.
Factory/wrapper/runtime/SDK remained unchanged. This candidate is a **second
failing app artifact**: exact81-call replay and actual browser both still trap
before PUT, now in `WirePack.escSeg` (function360). Parent owns the narrow Types
WirePack escape/inverse optimization/proofs; transport holds those sections and
consumer rebuilds. Neither codec standalone success nor build/network success
is app upload acceptance. Original and Binary-only failures remain preserved;
heap growth and historical CLI23/24 gates are not upgraded by this work.

Parent then released proved WirePack csimp replacements (Types SHA
`c9456a3276fd7c1b3754724e2576d0f4c0ac8412b415a3e18e5feef998e37589`),
with69 native/Wasm checks separately recorded. Media's two-file Binary+Types
normal CLI build passed73.6s,44 hits/1 miss; Wasm
`5db975c8696d2840040a0cc15a7bd0a7fabe61c32e5a5a83938ab65a5d00016b`.
Its actual browser and parent exact replay still FAIL before PUT, now in another
recursive function2560 pending parent mapping. This is a third distinct failing
app artifact. No service object/durable ID or upload acceptance exists for these
browser candidates. No extra consumer build or LP2/cap change is made by transport.

### Actual browser transfer and independent message receipt accepted

The next parent/media candidate `f877a900e8512e8152cc9d4637f30f3406dc37fccabf434c984d87bb9d7863b1`
closes this concrete stack/consumer regression: original replay first80 calls
match exactly, final Upload installs READY/no trap with held37332. Required fixes
are Binary890920, Typesc9456a and parent-owned Pack0b458ded through versioned
closurea04f86f5/CLIcc4e9307. See `evidence/lp2-upload-stack-20261116/` and doc155.
Original three failing artifacts remain distinct and preserved.

Media executed the actual compiled-Wasm app in Chromium158 from a real localhost
HTTP static fixture, with direct real HTTP/WS worker connections. File selection,
private IndexedDB persistence/preview, browser-process draft/photo restore,
negotiation, PUT201, GET200/exact-byte UI, and actual named-link Send passed;
125 dispatches ended with terminalnull. No disabled browser security, mocked API
response or JavaScript application-decision fallback was used. The actual browser
receipt also retains incidental404 console errors and boundaries, including
unverified OS-dialog Cancel/camera behavior. No general browser/heap gate is closed.

Transport independently fetched object `bc806b9b-1425-465b-ba76-92482ab02eaa`:
200,image/png,27741 bytes, SHA256
`f50e34bcf51f6dc5a2ce67d7c9a34ed05d0755533c047e2dc682348cfc8d85b0`,
exact seeded PNG. A separate read-only LP1v2 HTTP client as maya observed one
stored MSG, seq113, id/client_msg_id `c-walter-1052`, channelgeneral, authorwalter.
Unlike the earlier Android attachment-only message, this observed body is
`Compiled Wasm media draft fixture` plus newline and
`walter.png: http://127.0.0.1:18789/api/attachments/v1/bc806b9b-1425-465b-ba76-92482ab02eaa`.
Following that message's actual URL returned the same exact bytes/hash. A D1
SQLite URI mode=ro SELECT-only global audit found one matching ID/client-ID row
and one object-URL message row; no stored restart-ID collision was observed.

Raw LP1, independent receipt, browser receipt and service PUT/GET excerpt are in
`evidence/transport-browser-app-20261116/`. Verifier made no write or retry.
Sender personal ACK, second GUI recipient, remote reachable-origin/deployment,
heap growth and original full networking parity remain separate open gates.


## Linux pull runtime closure and Windows pull ownership (2026-11-16)

Transport owns the additive Linux pull module and narrow shared curl request/
physical-slot helpers in its existing HTTP module. Linux now advertises
`http-pull.v1` only after strict C/runtime validation: actual C-compiled Lean
cursor consumed524291 exact bytes, HTTP/failure/timeout/cancel/HEAD/quota corpus
passed, and read-only native counters observed no body callback/buffer before
read demand, leftover draining without a new callback, and131072-byte adapter
buffer bound. RequestID0, one pending read, terminal-once cancellation and shared
four physical leases across buffered+pull passed. ASan/UBSan passed with leak
checking disabled. Missing-libcurl negative test keeps all capabilities empty.
Pinned source snapshot and logs: `evidence/transport-linux-pull-20261116/`.
No GTK full-app, Linux scopedv2, physical owner-disposal cancellation, heap-growth,
large upload/background/SSE/WS/advanced transport acceptance follows.

Next owned narrow section is Windows transport_http.cpp: add separately negotiated
pullv1 using its existing async WinHTTP callbacks/owning worker, shared four
physical leases, read demand and bounded chunks. Keep bufferedv1 wire/caps/policy
unchanged; no SDK/CLI/shared-core edits. Windows scopedv2 remains unavailable.
This reservation records implementation intent, not runtime success.

Actual old accepted Android bc931 camera flow is separate evidence: media reports
OS camera checkerboard -> explicit160px JPEG -> Save/process restart/Restore ->
Upload/Download with exact-byte UI. Independent read-only service GET observed
object25e2bc70-ac03-489f-ad45-72e0820a6018, image/jpeg2505bytes, SOF120x160,
SHA2563d29d05dbbfe474ab318b22e94424ebf919cb8a648e76b823a107786136e0ff6.
ID correlation is via next worker PUT201 order after media announcement; UI did
not expose the ID. No fixture hash substitution, chat Send, verifier writes or
remote production claim. `evidence/transport-camera-app-20261116/verification.json`.


### Windows bounded pull runtime phase accepted

Actual Windows WinHTTP pullv1 now passes MSVC C++17 W4/WX with exceptions/RTTI
disabled, real524291-byte transfer through the actual C-compiled Lean cursor,
HTTP/failure/timeout/cancel/HEAD/quota corpus and read-only native observations.
No QueryDataAvailable/ReadData is issued before demand or between reads;
16384-byte adapter buffer and requested24576 maximum remain distinct. RequestID0,
one pending read, cancellation terminal-once and shared four physical leases
across buffered+pull passed; context/slot remain until HANDLE_CLOSING. Both desktop
pull paths additionally passed all7 methods/binary bodies, duplicate/hidden
headers, native gzip/decoded quotas, redirect/cookie/userinfo policies and real
untrusted-CA matching-hostname rejection. Buffered12group and shared4group
regressions pass. No production worker/ABI/CLI/SDK change was needed.

Exact remote/local source pins, binary hashes, compiled consumer log and failed
attempts are preserved in `evidence/transport-windows-pull-20261116/`.
The first test ran before the remote executable existed; a later idle fixture
incorrectly assumed native header setup completed in25ms. Its failed receipt is
retained; the idle test now admits1000ms total lifetime and waits1100ms before
reading, without a production timeout change. Expected server reset/abort
tracebacks from cancellation/TLS rejection remain in successful-exit logs.
Linux's additional policy corpus is `verification-policy.json` in its pull evidence.
Neither desktop scopedv2, full GUI app, full TLS failure matrix, background,
EventSource/WS/advanced transports nor heap growth is accepted by this phase.


## EventSource frontend integration reservation

Transport next owns EventSource.lean parser implementation and new modular
EventSource client/UTF8 modules. Compose the already negotiated pull contract;
no LP2/native shared-host/SDK changes or new universal capability claim. Preserve
actual interpreted fields/reconnect decisions in compiled Lean, incremental
replacement UTF8 decoding across arbitrary byte cuts, explicit close and stale
response guards. Native network/TLS remains trusted glue. Existing parser-only
examples do not establish an operational EventSource implementation. Validate
independent byte/field vectors and compiled consumer over actual HTTP host paths;
full app/withCredentials/owner-disposal and per-host limitations remain explicit.
References rechecked2026-11-16: [WHATWG EventSource](https://html.spec.whatwg.org/multipage/server-sent-events.html)
and [UTF8 decoder](https://encoding.spec.whatwg.org/#utf-8-decoder).


### EventSource bounded client phase and retained gaps

Added `Utf8.lean`, stack-safe EventSource field splitting and incremental byte
parser, plus `EventSourceClient.lean`. `EventSource.Client.step state input next`
returns `(state,effects,notices,next)`; Inputs start/config,close,effect; Notices
opened,message,structured error with reconnect flag. Shared monotonic effect IDs
correlate probe/owner/open/read/retry. Closing clears pending state and revokes
the actual subscribed owner; late responses/timers are ignored. Kernel witnesses
cover the actual close/closed guards, not network correctness. No host/ABI/core
edit or capability reinterpretation was needed for this frontend phase.

Native and actual compiled-Wasm tests pass85507 independent UTF8 vectors,
including every two-byte combination, fixed SSE vectors across every byte cut,
and32768/1048576-byte fields/overflow at1MiB stack. C-compiled Lean client then
ran real HTTP through Nodefetch/macOSURLSession/JVM: fixture kept the first
response open until Lean actually emitted a message, proving delivery before
EOF; observed Last-Event-ID carry/reset, retry,204stop and owner unsubscribe.
Bad-MIME200 stops after one connection/no messages. Node/JVM forced connection
loss and macOS declared-length truncation execute native error/reconnect paths.
Apple's incomplete chunked fixture instead reports cleanEOF; reconnection works
but the stronger error-classification test FAILS and remains preserved.

Current explicit limitations: scoped support is unavailable on Linux/Windows;
withCredentials/defaultsameorigin-cookie equivalence and nonASCII Last-Event-ID
header behavior are unimplemented (requested unsupported values reject);
retry timers above2147483647ms reject; one-byte reads ensure prompt Apple delivery
but efficient batching remains open; no dedicated actual client-close race,
full app/device or browser/Wasm network receipt yet. Full EventSource is NOT
closed. `evidence/transport-eventsource-20261116/verification.json` and separate
`verification-failures.json` pin each artifact/mode and retained failures.


## Current bounded evidence by platform (2026-11-16)

These cells describe concrete tested subsets, not a universal/full-row parity
claim. Original denominator rows above remain open wherever behavior is missing.

| Subset | Web | iOS | Android | macOS | Linux | Windows |
| --- | --- | --- | --- | --- | --- | --- |
| Chat32768-byte binary HTTP contract | Actual f877 Wasm app27741PNG PUT/GET+independent recipient | SDK/build; no upload UI receipt | Actual bc931app27741PNG and2505cameraJPEG PUT/GET+exactUI | Compiled Lean consumer->URLSession->real service | Compiled Lean consumer->libcurl->real service | Compiled Lean consumer->WinHTTP->real service |
| Pullv1 repeated bounded reads | Nodefetch real524291bytes+compiled Lean cursor; browser/Wasm stream not executed | SDKtypecheck only | JVM core524291bytes+compiled Lean cursor; API24DEX+f3APK packaging, no OS stream UI | Actual URLSession524291bytes+compiled Lean cursor | Actual libcurl524291bytes+compiled Lean cursor+demand/cleanup counters | Actual WinHTTP524291bytes+compiled Lean cursor+demand/cleanup counters |
| Subscription-owned pullv2 | Node actual owner/open/read/revoke | SDKtypecheck only | Actual JVM scope races/JSON/cursor; API24+APK packaging, no scoped OS UI | Native actual owner/open/read/revoke | Actual native JSON/owner/revoke/cursor; GTK package/headless only | Actual native JSON/owner/revoke/cursor; package/headless only |
| Bounded EventSource client | C-compiled Lean->Nodefetch, live-beforeEOF/retry/ID/MIME/network; Wasm codec only | No client runtime receipt | C-compiled Lean->actual JVM HTTP; no Android OS receipt | C-compiled Lean->URLSession, live-beforeEOF/retry/ID/MIME/declared-length loss | C-compiled Lean->libcurl normal/network/MIME; no GTK SSE UI | C-compiled Lean->WinHTTP normal/network/MIME; no Windows SSE UI |
| Concrete attachment lifecycle | Actual browser-process restart restores private photo/draft | Picker/preview only; runner watchdog stopped further input | Actual oldAPK save/process relaunch/restore; current picker-permission process-death fix acceptance separate | No GUI lifecycle receipt | No GUI lifecycle receipt | No GUI lifecycle receipt |

Evidence directories: transport-browser-app-20261116, transport-camera-app-20261116,
transport-pull-stream-20261115, transport-scoped-stream-20261115,
transport-linux-pull-20261116, transport-windows-pull-20261116 and
transport-eventsource-20261116. SDKtypecheck/DEX/package builds do not stand in
for OS/UI execution. Existing failed heap-growth and historical CLI23/24 remain
unchanged. No new consumer snapshot is required merely to close an adapter unit
phase; actual app receipts stay separately attributable to their pinned artifact.

Desktop scoped work is task-local next. Windows' installed Windows.Data.Json
SDK API is being probed without exceptions/RTTI; no SDK or production manifest
change is made by that probe. Linux system libjson-c.so.5 exists, but public dev
headers are absent; an uninstalled Ubuntu dev SDK archive was downloaded under
the transport task for inspection, not a global package install or a support claim.


## Windows scopedv2 narrow release reservation

Transport's task-local Windows adapter now passes actual native subscription/
resource/cancel/timeout/quota tests, strict Windows.Data.Json shapes and safe
integers, requestID0,20 idle expiries with16 one-use diagnostics, actual compiled
Lean scoped524291-byte cursor and EventSource normal/network/MIME flows. Legacy
buffered/pull regressions pass. The first candidate lost idle-timeout diagnostics;
that failure is preserved and fixed before publication. Native parser activation
uses installed Windows SDK WinRT JSON interfaces, HRESULT-only under disabled
exceptions/RTTI; each COM apartment initialization is balanced. No global package
installation or generic SDK/context modification is needed.

Next publication is restricted to owned Windows transport_http.cpp, corresponding
probe/tests and the existing transport manifest windowsLibs entry for
`-lruntimeobject`. Own owner/subscription/resource registry is atomic against
revocation, physical WinHTTP cleanup still owns its four shared leases through
HANDLE_CLOSING, and private core IDs never enter the public scoped descriptor.
No broad shared host rewrite. All desktop GUI/full app gates remain separate.

Separately, the compiled frontend EventSource request admission now proves the
encoded scoped request remains<=60000 UTF8 bytes before constructing an effect.
A real server's16000-backslash ID was parsed and then rejected locally before
reconnect; no LP2 capacity increase. Unsupported nonASCII/control reconnect ID
values reject explicitly. This frontend guard is a narrow follow-up to its
already recorded phase; it does not make parser/Wasm unit checks a full app claim.


### Actual Windows package-style link blocker

Clang23.1 compiles the current adapter using the exact desktop packager host
flags (MSVC target,exceptions/RTTI disabled,installed SDK paths); SDK WinRT header
discovery works without a general include change. A subsequent minimal real SDK
shim link using the script's GNU-target/static/libc++ strategy FAILS:
`ld.lld: error: could not open 'liblibcpmt.a': No such file or directory`.
MSVC STL runtime directives require general C++runtime/library ABI packaging
support that the current link path does not provide. Foundations was sent this
precise dependency; transport owns adapters and has made no shared SDK/script
edit or library-suppression bypass. Native MSVC/runtime/compiled-consumer results
remain valid separately; full Windows consumer packaging/GUI acceptance is FAILED
pending that general runtime-link fix. Exact task log is under
transport-20261115/desktop-scoped-v2/windows/packager-link-probe.log.


### Windows general package gate subsequently resolved

Foundations released final `evidence/windows-package-runtime-20261116/verification.json`
and package-receipt.json. Exact frozen transport9611de6a/manifest68c6458f pins still
match current source. Normal CLI56fb07ca packaged the existing workspace-board
consumer with transport in88.6s; three recognized VC DLLs were copied and audited
app-local,zero unresolved imports, single sharedUCRT confirmed. Missing-required
VC and actual undeclared-PE dependency negatives pass. Exact Clang native owner/
JSON/expiry and actual compiled Lean524291-byte relay pass under that runtime.
Headless native frame passes; interactive SSH window remains FAILED visible0/
frames0. No GUI flow claim. Parent changed general runtime/link/stager only;
transport retained adapters, no default-library suppression/staticMSVCCRT or Lean
archive change. Windows source hold released. Original failed link is historical
and preserved; final handoff is transport-windows-scoped-20261116/
verification-package-handoff.json, not a rewrite of its earlier failed attempt.
Linux scoped implementation is still task-local; original full parity stays open.


## Linux scopedv2 narrow release reservation

Task-local Linux scoped adapter now passes strictC11,actual HTTP/owner/open/read/
release/timeout/quota/failure tests,20 expiries with16 diagnostic eviction, actual
compiled Lean524291 cursor and operational EventSource normal/network/MIME cases.
ASan/UBSan passes with leak detection disabled. Missing-json-c negative dependency
injection preserves legacy buffered/pull use, returns empty scoped capability and
structured unavailable4; no fallback or global SDK installation is involved.

Next publication touches only owned native/linux/transport_pull.c, narrow
transport_http.c registration, private transport_curl.h declarations, new private
transport_json.h and unmodified public json-c SDK headers/copyright/provenance.
System libjson-c.so.5 is loaded optionally, version/symbol checked; no extra
manifest/runtime binary is bundled. Existing linuxC/linuxLibs fields remain
unchanged, including held/released Windows fields. Physical buffered/pull/scoped
leases share the same4-slot counter. No general SDK/CLI/boot/ABI/App edit.
Linux GTK package/UI acceptance remains separate from native probes.


## Desktop scoped release and WebSocket integrity reservation (2026-11-16)

Linux scopedv2 is now published and passed native cancellation/JSON/expiry/quota
failures, the actual compiled Lean524291-byte consumer and operational EventSource
normal/network/MIME tests. Optional missing-json-c returns structured unavailable
while legacy v1 stays usable. Normal CLI Linux workspace-board+full current plugin
packaging and native headless smoke/render passed; no interactive networking UI
claim. See evidence/transport-linux-scoped-20261116/verification.json. Windows'
final general runtime package receipt is linked in verification-package-handoff.json;
its interactive SSH paint gate remains FAILED. Historical failures remain recorded.

Transport next reserves only existing legacy WebSocket adapter sections:
Linux native_ws.h; Windows effects_win.c lpw_ws_*; Android HostEffects.SocketConnection;
Apple NativeWebSockets.swift and the web host WS branch after inspection. No general
context/CLI/App/ABI changes. Foundations and media were notified before edits;
media confirms no active shared HostEffects capture. Task-local candidates precede
publication. Current native implementations silently truncate oversize fragmented
messages; acceptance requires whole-message success or explicit failure, strict
UTF8/control/fragment handling, bounded admission and actual network failures.
Reconnect remains application-owned. RFC6455 and official WinHTTP concurrency
rules are the comparison sources, not proof of native implementation correctness.
Full original transport scope stays open.


### Legacy WebSocket integrity: Linux/native JVM phase released

Actual original-source fixtures reproduced truncated successful text/binary and
replacement/truncation of invalid UTF8. The narrow Linux and Android WS sections
now deliver whole bounded messages or explicit1009 closure; malformed frames
(nonminimal lengths,server masking,RSV,continuation/control/close errors) reject
1002, invalid text rejects1007. Interleaved ping/pong and fragmented UTF8/binary,
empty/boundary messages, actual TCP loss, local close and12 reconnects pass.
Four physical connections admit/fifth rejects1013; bounded queued events/sends
fail1013 rather than silently drop. Linux finished records are reaped; JVM sends
are serialized in invocation order. Reconnect remains app-owned.

Both native GLib and JVM SSLSocket paths passed actual untrusted-root and hostname
negatives plus exact bytes with a valid task-only test CA/SAN. No production trust
bypass. Full current Android Java runtime DEX/API gate passes minSdk24,958 refs,
problems[]. JVM is not Android OS/UI acceptance; Linux native is not GTK app flow.
Linux C-string text containing NUL explicitly fails1003 while JVM can preserve it.
Evidence transport-websocket-integrity-20261116 records exact pins,original
failures,case lists/API receipt and sanitizer limits (leak detection disabled).
Apple/web/Windows WS and all remaining parity gates stay open.


### Apple and web WebSocket bounded adapters (2026-11-16)

NativeWebSockets.swift now uses65000-byte URLSession admission, explicit binary
48750/oversize1009 rejection, four retained tasks, stale send suppression and
receive/delegate terminal ordering. Actual macOS39 fixture cases pass (protocol
errors may normalize to1006/1009 through Foundation), native four-slot admission
and real untrusted-root/valid CA+SAN/hostname TLS checks pass. iOS17 simulator SDK
typecheck passes; no iOS UI claim. Foreground ping30s/timeout10s detects stalled
connections without automatic reconnect; background main-queue suspension is an
explicit limitation. The original a46c audio SDK snapshot remains historical.

The additive legacy-websockets.mjs helper is published first with exact source
cb858eadd056cdf4edd2312da4ccda157a2428fd5dc7b64e6f7c553fda12dfd5. Actual native
Chromium41-case TCP corpus, quota and sendpressure checks plus5 Blob/order/stale/
timeout/canonical/queue unit tests pass. Browser protocol failures expose1006;
unknown extension close2000 is preserved. Local oversize/queue1009/1013 use allowed
WebAPI wire4009/4013. Adapter queues are bounded, not a hard bound on OS buffers.
Node's native WebSocket accepted2 nonminimal length negatives that Chromium
rejected; preserve them separately. CFNetwork and nativeNode reject a valid
Connection token list; the normal corpus uses bare Upgrade, retaining the
interoperability failure rather than labelling full conformance.

Boot wiring remains task-local pending foundations' explicit Build.runtimeFiles
entry and CLI stager release. The old boot still operates without importing the
new helper, so there is no missing-module consumer capture. This is native adapter
evidence, not a new compiled Lean fullapp receipt or universal WebSocket parity.
See transport-websocket-integrity-20261116/verification-apple-web.json. Windows
legacy WS async cancellation/lifecycle and remaining original scope stay open.


#### Web effect codec admission correction

Boot integration found the web effect encoder's existing64000-byte truncation
ceiling below the raw adapter's standalone65000 tests. Production helper admission
now uses text64000/binary48000 BEFORE encoding; the64000/48000 contract is distinct
from native65000/48750. Bounds/ABI are not increased. The shared Wire2 String
decoder already preserves BOM; a narrow lpst.truncateEffectText decoder option now
preserves leadingU+FEFF too. This fixes real message data loss with fixed literal
BOM/boundary regressions and native browser+actual effectcodec checks. General
LPST style decoding/Lean/shared types remain untouched.

Foundations' new CLI625bec67 stages exactly one additive helper filename. Boot
WS wiring is published after that release, retaining synchronous end-of-dispatch
WS_SENT timing through existing deferred replies and one WS drain hook after HMR
flush. Original two failed host integration tests are preserved; corrected36/36
pass. Current source pins supersede raw helpercb858 standalone receipts only for
this newer integration; historical native data is not relabelled.


### Actual old-client Harbor consumer with current web WS host

ONE normal CLI625bec build of an OWN copy of the immutable acceptedf877 app/plugin
snapshot passed69.7s (45hit/0miss,9SSG routes), reproducing the identicalf877 Wasm.
Current staged helperfa17/bootd773/lpst0d35 served with unchanged generated index
and real HTTP static origin. Actual native Chromium fetch/WS (no custom adapters)
reached compiledLean UI Live LP1v2, GETcapabilities/bootstrap200, and rendered the
existingbc806b attachment message. Actual SimulateDrop went Offline and explicit
ApplyConnect restored Live with empty outbox. Browser CSP denial of18790 then
restore18789 recovered Live. This is an explicit fixture security policy, not a
TCP-refusal claim. Public session disposal suppressed delayed native responses.

No messageSend/Retry/objectPUT/POST action, no new attachment-transfer acceptance,
no process-restart claim. Existing9 inbound refusals and lastbadTag response are
retained; no zero-refusal or all-green assertion. Source/runtime/SDK pins matched
before/after; tests use compiledLean Wasm with frozen caps, no semantic fallback.
Loopback-only app evidence: evidence/transport-web-old-client-20261116/verification.json.
Old business client/v1 package is intentionally distinct from current scopedv2
and audio consumers. Other transport and historical failed gates remain open.


### Remaining legacy WS send work reservation

The bounded incoming-message receipts do not establish all send-side behavior.
Linux's current GIO sends still run synchronously on the caller and need a
separate bounded native writer; Apple needs an explicit bounded serialized send
queue/deadline; native legacy base64 send admission must be checked independently
of the compiledLean Binary codec. Android has a bounded serialized queue already,
but write deadline/canonical admission remain open. These are implementation
gaps, not reasons to relabel existing receive/TLS/app receipts as full WS parity.
Transport reserves only the existing per-host WS sections for task-local next
candidates; current stable root sources stay pinned until a tested narrow release.


## Current legacy WebSocket behavioral matrix (2026-11-16)

Each bound is decoded message bytes (text UTF8, binary raw); complete messages
above it reject, not successful prefixes. Protocol-code differences are explicit.

| Platform | Admission and received data | Executed failure/lifecycle evidence | Remaining gate |
| --- | --- | --- | --- |
| Web Chromium | text64000,binary48000,actual effectcodec preserves BOM |43 actual rawTCP cases; nativebuffer262144 fence;43codec cases plus38host/HMR tests; actual f877HarborLive/drop/reconnect/CSPdenial/recovery/dispose | OS/browser buffers remain trusted; Node2 nonminimal-frame failures preserved; no newmessage/attachment write acceptance |
| iOS | Apple implementation65000/48750 | iOS17simulator SDKtypecheck; historical appbuild/picker only | Current WS OS/UI execution pending; device runner stopped afterwatchdog, noSSH interaction workaround |
| Android | Nativeimplementation65000/48750 | JVM41 framing+12send,actual10s unread-peer deadline/cancel/dispose; fullruntime DEX/API24 pass965refs; new combined APK1244refs pass | Current WS AndroidOS app acceptance running separately; historical app receipts remain pinned |
| macOS | Actual URLSession65000/48750 |39 TCP cases;TLSroot/SAN/hostname;4slotquota;defaultforeground heartbeat40.35s;receive-vs-close race fixed | 16 retained serial sends/canonical input and real10.5s deadline pass; foreground mainqueue/background limits, nativeAPI code normalization and validConnection-list rejection retained |
| Linux | Actual GIO65000/48750;NULtext1003 |41TCP cases,TLSpositive/negative,4slotquota,ASan8cases(no leaks acceptance),12reconnects | Bounded native writer/10s deadline/cancel/dispose+reentrant ASan pass; noGTK networkUI receipt |
| Windows | Published asynchronous WinHTTP65000/48750;NULtext1003 |41TCP cases;causal pendingheaders/idle-read cancellation withzero trackedhandles;6 ordered sends+peerclose;4slotquota;validpublicTLS+untrusted-root/hostname diagnostics | NormalCLI package51.8s/headless native render pass;interactiveGUI visible0/frames0 remains failed |

Web uses local1009/1013 and WebAPI-permitted wire4009/4013; native browser protocol
failures expose1006,unknown extension close2000 preserved. macOS/Windows system
parsers can normalize native protocol failures to1006/1009; Linux/JVM manual
parsers reject tested structural errors1002 and invalidUTF8 1007. These are tested
subsets, not uniform native-stack conformance or full-parity claims. Successful
WS_SENT is native send acceptance, never a remote-write rollback/peerACK proof.
All original advanced/background/multipart/progress/header/cookie/TLS gates above
remain required wherever not covered by an exact executed receipt.


### Native legacy WS send and cancellation release (2026-11-16)

Published narrow SDK changes preserve the existing LP2 operation/response shapes,
compiled Lean execution and capability bounds. Apple now serializes at most16
retained sends including the active message; Java/Linux retain at most16 queued
data messages plus one active. Linux uses a dedicated native writer with private
GIO context, async IO and cancellation-safe buffer lifetime, removing caller
network writes. Canonical binary admission rejects unused bits/raw tails/garbage,
while preserving the four established ASCII whitespace characters and empty data.
Text65000/binary48750 bounds apply before native send. Web retains64000/48000.

Actual unread TCP receive windows triggered production10s deadlines on macOS,
JVM and Linux. Explicit cancellation and owner disposal returned promptly; late
callbacks are suppressed. Linux reentrant callback disposal is covered by actual
native ASan/UBSan (detect_leaks0, no leak acceptance). Foundation accepted about
4MiB before it blocked, illustrating why native/OS buffers are not bounded by the
adapter queue. Apple main-queue deadlines remain subject to OS background
suspension. Native12-case send/39-or41-case framing/TLS/admission receipts are
separate from iOS SDK typecheck and Android device UI acceptance.

Current source pins and full scope limits:
`evidence/transport-websocket-send-20261116/verification.json`.
No general invocation-context disposal magic, remote-write rollback/ACK, heap
criterion, whole CLI or full-parity claim follows from these native checks.
Outgoing NUL text through the C-string Linux/Windows host boundary stays open;
binary preserves NUL. Existing app writes and advanced/background transport gates
retain their earlier status.

Windows async WS is published separately. NormalCLI625bec existing board/frozen
transport9611 consumer passed51.8s, produced7087616-byte PE1808070d and native
headless PNG122382bytes; shared pins unchanged. First actual Clang package failed
on new wmemchr inline SIMD symbols; a WS-only original-URL fragment check fixed
that without changing libraries or linker checks. Current16c891 source compiles
under strict MSVC and normal Clang packaging, plus targeted native framing,
canonical/empty send and system TLS cases. The prior41-case/causal cancellation
receipt binds the equivalent earlier URL check and is retained as such.
`evidence/transport-websocket-windows-20261116/verification.json`.
Interactive Windows paint remains FAILED visible0/frames0, no chat GUI claim.

A new normal Android CLI build uses an immutable copy of the accepted8d977
app/media/full transport source, current HostEffectsa543e888 and unchanged
minSdk24. Build154.1s, APK0e928672, both ABIs/full API gate1244refs pass;
matching public signing certificate permits update without uninstall/data clear.
Actual handed-off5554 networking UI acceptance is in progress and will have its
own receipt. This does not relabel the historical audio artifact or adopt new
scoped-stream APIs in the old app.


### Desktop String length coordination

A concrete remaining admission fault was isolated: the shared native decoder has
valid String blob lengths but discards them into `LpEffectReq` char pointers;
the queued host copies discard NUL suffixes again. Successful prefixes are not
an accepted behavior. Foundations owns the narrow internal request-length fields,
strict known-metadata clone and Linux/Windows queue clone changes. Transport owns
WS length-aware admission/dispatch and fixtures. Shared edits are coordinated;
all native C/C++ consumers require a fresh rebuild because the internal struct
layout changes. The frozen LP2 wire/Lean API/caps do not change. Unknown lengths
must never masquerade as empty or fall back to strlen at span admission. Other
char-pointer effect adapters remain separate explicit gaps until implemented.

The latest current-source Windows public hostname probe ended at the test
client's5s budget with no TLS diagnostic (exit3). This is FAILED/incomplete,
separate from prior successful12175/flags16 hostname evidence. A test-only budget
check is pending; no native trust policy or adapter timeout was relaxed.


The old-struct Windows TLS probe retry used a test-only15s wall budget (production
WinHTTP settings unchanged) and actually observed hostname12175/secure16, valid
public TLS echo, untrusted-root12175/secure8 and four-slot admission. The5s
exit3/no-diagnostic failed observation is retained separately. This does not
recertify the in-progress internal request-span layout or any new desktop build.


Span continuation is task-local until foundations releases its shared clone
implementation. Transport plans the actual WS text/close-reason byte-span path
(including NUL), plus an additive response encoder sibling, native event lengths
and narrow host calls. Existing generic char-pointer adapters are not implicitly
fixed. Until executed through native codecs/queues and compiledLean consumers,
NUL fidelity remains an open gate; prior unsupported/failed receipts stay as-is.


### Actual Android updated-SDK Harbor network flow

New APK0e928672 (same immutable8d977 app/media/full transport source, current
HostEffectsa543, normalCLI625bec) passed actual handed-off Android15 emulator5554
UI: Live LP1v2+empty outbox, SimulateDrop Offline, explicit ApplyConnect recovery,
closed18790 Offline, restored18789 Live, background/foreground retaining same
process, and explicit process restart (different PID) recovering Live with stored
endpoint and empty outbox. No Send/Retry/Upload/Download/account action was used;
these are named network/lifecycle behaviors, not new message ACK or attachment
acceptance. Existing message rendering and worker loopback are the consumer.

Matching public signing certificate allowed update installation with no uninstall
or data clear. Saved voice-note metadata5513bytes/1464ms restored after update;
no recording/playback/save/delete or permission mutation. RECORD_AUDIO remains
denied. This preserves scope separation from the historical accepted audio
artifact; no new audio capability claim. Complete raw device/build/source logs
are retained in task/transport-20261115/android-ws-consumer-20261116; final linked
receipt follows device handback. General plugin physical invocation disposal,
Android OS binary/framing/pressure and all advanced transport rows remain
separate gates; JVM and actual app evidence are not interchangeable.

The actual Android app flow above is complete and emulator5554 returned booted
with own session closed. Final saved-note restore after the new-PID relaunch again
showed5513bytes/1464ms; microphone remains denied. Final named-case receipt:
`evidence/transport-android-ws-app-20261116/verification.json`. Actual process
restart is distinct from the native owner-disposal callback tests. The existing
worker/reverse and all historical audio receipts remain intact.

### Desktop legacy WS authoritative byte spans (2026-11-16)

The shared request-span release is integrated into transport's narrow WS sections.
`LpEffectReq` is the agreed internal56-byte x64 layout; every native user must be
rebuilt. Decoder/clone and both queue bodies remain unchanged from foundations'
release. Unknown lengths, null nonempty spans, overflows and malformed/NUL
connection identifiers fail admission before IO. Known empty is distinct. No
strlen fallback exists at WS span admission. The old Windows C-string entry
explicitly rejects; the host calls the new checked request entry.

WS native events now carry byte counts. An additive response-span encoder keeps
the frozen LPDT shape and permits valid UTF8 NUL/BOM. Message and close-reason
bytes use those counts through actual sockets and back to the Lean decoder.
The existing generic response encoder remains unchanged. This does not repair
legacy HTTP, KV, UI strings or generic plugin char-pointer paths automatically.

| Executed path | Linux | Windows |
| --- | --- | --- |
| Real TCP receive/send NUL, BOM, escaped punctuation, emoji,65000-byte boundary, close reason and empty binary | Eight cases, production request decode/queue/response codec | Eight C and eight C++17 caller cases, actual WinHTTP |
| Compiled Lean production Effects.Codec requests and complete native response acceptance | Actual C-compiled Lean -> native socket -> exact decode | Same Lean request files -> actual Windows C++/C -> exact decode |
| Malformed/unknown span admission | ASan/UBSan, no IO | Native C/C++ checked rejection |
| Fresh framing/TLS/send regression |41framing,4TLS/quota,12send,4pressure/cancel/dispose cases and legacy test |41framing,4TLS/quota,10canonical binary cases, ordered send and causal opening/idle cancel |
| Fresh normal CLI consumer with new layouts | Harbor GTK executable rebuilt; runtime evidence below remains separate | Workspace-board PE rebuilt,3app-local runtime DLLs/0unresolved imports; native headless frame passed |

The baseline actually acknowledged only the four-byte BOM+A prefix of a twelve-
byte typed Lean payload. That failure and truncated-response rejection are
preserved. New Linux/Windows message and close response bytes have identical
hashes. The Lean `accepts_sound` theorem proves its actual executed acceptance
predicate; native allocations, OS APIs and IO remain trusted glue with runtime
tests, not a kernel proof of conformance. Standard proof axioms are inventoried.

Focused permanent regressions live in
`packages/lakeport-desktop/tests/ws-spans`. Raw source/build/runtime receipts are
under task/transport-20261115/desktop-ws-spans-20261116. Harness failures (fixture
length, startup timing, copied helper and warnings) remain separate from passes.
The previous Windows interactive GUI failure remains open; rebuilding and a
headless frame do not close it.

For isolated real GTK testing, the agreed `LAKEPORT_KV_DIR` override selects a
precreated private0700 canonical task directory, retaining the app filename.
Relative/traversal/length/symlink escape paths reject without fallback. Normal
storage is unchanged. The startup terminal guard prevents success output after
an executed startup-effect failure. Plain smoke rendering does not release all
app effects: the actual compiled Settings press is required to exercise this KV
failure route. No KV string-span guarantee follows.

An actual GTK keyboard gap was discovered and preserved: the pre-fix app derived
successive characters from stale mirror state and persisted only the previous
endpoint plus the last character. Parent owns the separate input correction;
its unit/strict-C compile release does not establish GTK typing acceptance.
The separate preconfigured endpoint app already reaches real loopback capabilities/
bootstrap200 and WS101, Live LP1v2/empty outbox; drop/recovery/restart and the new
keyboard-fix consumer are being verified separately. No message send, retry,
upload/download, account operation or new attachment receipt is claimed here.
Full original transport parity, the failed heap criterion and all other matrix
rows remain open under their specific gates.

Actual GTK continuation is now accepted for the named networking/input flow:
normal CLI140.5s produced62d0f952 with parent input fixab1ff0 and the span SDK.
From an empty private KV directory, actual keyboard erase/retype produced the
complete127.0.0.1:18789 URL; actual Apply persisted that exact URL and reached Live
LP1v2/Outbox clear. Typed18790 (no listener) + Apply reached Offline and persisted
that exact endpoint. Typed restoration + Apply recovered Live; an actual process
relaunch with a different PID restored18789 and reached Live/Outbox clear again.
Screenshots, OCR observations, actual input transcript and exact private-state
bytes are preserved; own app/Xvfb are closed. No Send/Retry/Upload/Download/account
operation was used. This is a virtual X display with native GTK, not physical
hardware or Windows GUI acceptance.

The earlier preconfigured app accepted Live and SimulateDrop Offline only: its
last Apply screenshot remained Offline before closure, so recovery was not
accepted there. The original typed-input failure remains preserved as well.
Plain headless smoke without an app event did not execute startup KV admission;
with an actual compiled Settings press, malformed override cases fail nonzero
before success output and valid private initialization passes. These distinctions
remain explicit in `evidence/transport-desktop-ws-spans-20261116/closure.json` and
its separate bounded regression/actual GTK receipts. Parent's57capture callback
suite supports the input fix separately; no universal String/GUI claim follows.

### Next reserved transport section: legacy desktop HTTP integrity

The WS span release is stable; subsequent work is separate. Transport reserves
native HTTP structs/functions/event drain and only HTTP dispatch arms in the
Linux/Windows hosts and `effects_win.c/h`. No WS, queue, input, startup, KV, core,
CLI or schema edits are included. Existing `lp_wire_*_n` helpers can preserve
body lengths. Current legacy HTTP request/event/response string truncation is
an explicit remaining gap despite the modern binary plugin receipts.

Concrete truthful-error defect: Linux's legacy sync helper still synthesizes
status200/`ok:true,offline:true` on real network or scheme failure. This is not
acceptable runtime success and will be removed from the normal path, retaining
any explicit test-mode behavior separately. Task-local causal failure tests and
span implementation precede publication; the just-released WS and GTK receipts
remain bound to their exact earlier host hashes. No new HTTP acceptance is
claimed by this reservation.

### Legacy desktop HTTP span and truthful-error implementation

Published narrow HTTP sections now carry decoded request lengths into actual
GIO/WinHTTP writes and explicit response/event lengths back to the existing
LPDT encoder. Valid UTF8 NUL/BOM, escaped punctuation and multibyte text retain
all bytes. This is the legacy text API; negotiated binary plugin methods remain
separate. Sync replies admit65000 body bytes; buffered async metadata+text have a
60000-byte budget and final64000-byte event ceiling. Invalid UTF8 and excess
payload produce client errors rather than successful prefixes. Native C-string
Windows entry points explicitly reject unknown lengths; installed LP2 clients
retain their wire shape and receive decoder-derived lengths.

Real baseline peers observed only four bytes of a twelve-byte NUL body in both
sync POST and async request, with success reported. Linux also fabricated200 on
a closed TCP port. The normal path now uses client-error status0. Existing
Windows explicit offline fixture behavior is not real HTTP evidence and is not
counted as networking success. A further real URI test found Windows forwarding
literal fragments as escaped target bytes; sync and async paths now omit literal
fragments while retaining encoded separators/query/%23. No redirect/cookie/
credential/header-universe equivalence is inferred from these cases.

Named runtime corpus: sync, async, file, raw chunked stream and SSE frame NUL;
all ASCII response bytes, non2xx and empty, large/limit, invalid and incomplete
UTF8, closed endpoints, malformed/unknown spans and cancelled-ID overflow/NUL.
SSE delivery is observed before the peer sends the terminating HTTP chunk;
invalid/truncated text produces one terminal error. Actual Windows C/C++17
callers and both existing wave2 HTTP/SSE/cancel/plugin regressions pass. Compiled
Lean emits actual requests consumed through the production decoder/queue clone,
actual OS HTTP and response codec, then checks id/status/body. The proved
acceptance predicate is executed; it does not prove native glue, header policy
or LP2 session conformance. Console session hooks are explicitly stubbed.

New modules are `linux/native_http_buffered.h` and
`windows/native_http_buffered_win.h`; foundations staged the latter with one
explicit filename append, receipt `windows-http-header-stager-20261116`.
The internal async-event layout adds payload_len/http_span, so all native C/C++
users require fresh rebuilds. Shared decoder/clone/queue, WS algorithms, input,
KV and startup bodies remain unchanged; an optional length-aware test hook is
absent from normal builds. Frozen LP2/Lean APIs/caps are unchanged.

Evidence: `evidence/transport-http-spans-20261116/verification.json`. Fresh normal
CLI Linux Harbor passed122.5s and Windows board passed68.1s with source pins
unchanged; actual new-SDK app flow remains pending separately. Permanent native tests are
under `packages/lakeport-desktop/tests/http-spans`. Failed harness budgets,
compiler invocations and the original defects are retained separately.
Legacy push-queue/backpressure/absolute resource limits, general char-pointer
plugin/KV/UI paths, Windows interactive GUI, heap growth and the original advanced
transport/background rows remain open. This phase does not close full parity.

### Fresh HTTP SDK consumer closure and next flow-control reservation

The new HTTP-span SDK is now accepted by a fresh normal CLI Linux Harbor build
(122.5s, executable7a85814a) and Windows board build (68.1s, headless frame).
Actual native GTK on an empty private task KV store accepted full typed18789
Apply/Live, typed closed18790 Apply/Offline, restored18789 Apply/Live, and a
different-PID restart restoring18789/Live/Outbox clear. Settled screenshots and
exact private KV bytes support these observations; the initial20s observation
timeout remains recorded and establishes no latency claim. Own app/Xvfb closed.
No Send, Retry Outbox, Upload, Download, account or purchase operation was used.
See `evidence/transport-http-spans-20261116/closure.json` and its GTK receipt.
Historical phase receipts remain unchanged; Windows interactive GUI, heap and
full parity gates remain open. All capture/build holds are released.

Transport next reserves ONLY legacy HTTP producer flow-control fields, HTTP
enqueue/drain accounting, cancellation/shutdown wakeups and stream framing in
the Linux host and Windows effects unit. Prototype task-local before publication.
Generic plugin queues, WS, input, KV, core, CLI and wire contracts are excluded.
First gate is a bounded pending HTTP response queue with producer waiting and
consumer release/cancel/disposal wakeup, plus bounded SSE record accumulation.
Active-request/history quotas and whole OS buffering remain separate gaps until
implemented and tested; an output-size limit is not backpressure evidence.

### Legacy desktop HTTP pending-queue and SSE frame gate

Published Linux hostfc53a62b and Windows effects40e2e6a now bound pending legacy
HTTP events to64 and their payload bytes to262144. Worker producers wait on the
existing manager condition variable; real consumer detach, explicit cancellation
and shutdown wake them. Windows UI-side file/error/cancel-ACK producers reject
queue overflow through the existing admission failure path instead of waiting
on their own consumer. Generic plugin events retain their separate existing
policy. One normally detached consumer batch and per-worker pending allocations
remain outside the pending-queue counts; this is not whole-process heap proof.

SSE record accumulation admits60000 payload bytes, including delimiter/EOF cases,
and rejects60001/70000 with one status0 `sse_frame_limit` terminal event. It no
longer accumulates arbitrary delimiter-free input. Raw legacy framing still is
not the separate structured EventSource contract. Windows cancellation checks
also retain active-job cancellation after its old compatibility ring wraps.

Actual GIO/WinHTTP peers: ten Linux and ten Windows C cases pause at64small or
five48000-byte records, resume with exact ordered bytes through the span codec,
then cancel/dispose blocked workers. Six Windows C++17 caller cases link the
rebuilt C backend. UI overflow/cancelled-ACK cap/plugin separation pass. The
unchanged baseline fails the paused-consumer gate. Linux ASan/UBSan and the
permanent full HTTP corpus pass. One runner source-edit invalidated an earlier
task-local shell run; its exit127 and cause are retained, and a frozen rerun
passed. Evidence: `evidence/transport-http-flow-20261116/verification.json`.
No new compiled app/GUI acceptance follows from these native tests; prior app
receipts remain bound to their older SDK hashes. Native glue is runtime-tested,
not kernel-proved. LP2 ABI/wire/caps, Lean API, WS, input, KV and CLI are unchanged.

Next transport reservation remains narrow HTTP request admission/reaping and
cancellation-history resources in these same private structs/start/cancel/worker
sections. Active request count, retained tombstones, buffered OS/file allocations
and whole-process lifecycle bounds remain open. No package/full-parity or heap
success follows from this pending-queue gate.

Admission candidate policy (not yet published/tested): at most four live legacy
HTTP worker jobs; cancelled workers count until they physically finish. Reclaim
finished job payloads/threads, preserving compact cancellation IDs. Retain at most
256 distinct cancelled IDs without eviction for an owner/session lifetime. An
additional distinct cancellation sets admission closed and returns failure through
the existing host terminal path (no successful cancel ACK); all subsequent new
legacy async HTTP starts reject before I/O until owner teardown/reset. Existing
active target cancellation still runs. This explicit fail-closed quota avoids
pretending that dropping a tombstone preserves arbitrary cancel-before-start.
Normal concurrency excess uses existing status0 HTTP/stream error responses.
No new wire tags, caps, owner ABI, plugin policy or remote rollback promise.

### Legacy desktop HTTP request lifecycle/resource gate

Published Linux0974a34f and Windows9c954ee5 cap live legacy HTTP worker jobs at4;
a cancelled worker retains its slot until it physically finishes. Linux reaps
finished request bodies/header storage/threads instead of retaining them until
app exit. Both retain compact256 add-only cancellation IDs without eviction.
Repeated IDs consume no slot. On a257th distinct cancellation, the adapter still
physically cancels an active target, refuses the successful cancel ACK, and fails
new async HTTP admission before I/O until teardown/reset. The existing host
terminal failure path reports exhaustion; no remote-write rollback is promised.
Normal concurrency excess uses the existing status0 HTTP/stream-end error shape.
If the Windows UI reply queue is already full, its existing admission failure
path applies. Duplicate active IDs fail admission without a second response for
the original ID; the private earlier duplicate-error candidate is superseded.

Native GIO and WinHTTP tests keep4actual requests open, reject request5 and
stream7/duplicate without reaching the peer, physically cancel1, then execute6.
Each platform completes64sequential real responses with at most2retained job
objects in the named single-caller test. History full/repeated/exhausted/active-
target/reset gates pass. Actual Windows baseline reopened cancelledID0 after257
cancellations and sent the isolated fixture POST; the preserved causal candidate
sent nothing. Final V2 repeats history admission with the duplicate policy fix.
Linux ASan/UBSan full HTTP corpus and Windows C++17 callers pass. OS-thread
allocation failure is separately injected into production admission and yields
status0 rather than a server500 or missing completion; these fault fixtures are
not physical OS allocation-failure claims. Source-bound V1/V2 receipts remain
distinct. Evidence: `evidence/transport-http-resources-20261116/verification.json`.

No new app/package acceptance yet; next coordinated normal CLI Linux Harbor +
Windows board captures will bind these source hashes. Existing app receipts stay
historical. Whole OS/HTTP header/file/buffer allocations, remaining platform rows,
Windows interactive GUI, heap growth and full original parity remain open.

Resource/flow consumers are now independently closed for their named paths:
normal CLI LinuxHarbor127.3s (a1d6d683) and Windowsboard67.5s (7db7d597) passed
with shared pins unchanged; current Windows native headless frame passed. Actual
new-SDK GTK on a new private KV store accepted typed18789Apply/Live, typed closed
18790Apply/Offline, restore18789Apply/Live, then a distinct-PID relaunch and opening
Settings showed restored18789/Live/Outbox clear. The first restart observer timed
out before Settings appeared; a later separately named confirmed observation
passed. Initial black startup frames/slow typing observation remain preserved,
with no latency-performance claim. Own app/Xvfb closed. No Send/Retry/upload/
download/media/account/store action was invoked. The native exhaustion/pressure
corpus is separate from this ordinary app flow, not a257-cancel UI claim.
See `evidence/transport-http-resources-20261116/closure.json`. Windows interactive
GUI, heap growth, physical total memory and full original parity remain open.

Next reserved transport-only gate: bound legacy HTTP response-body/file I/O
allocations at their existing wire budgets before reading complete bodies. New
task-local limited GIO entry, retaining the old image-fetch signature/budget,
and bounded HTTP-only file readers; general FS/KV readers, WS, input, core, CLI
and plugin packaging are excluded. HTTP header/framing and timeout-policy gaps
remain explicit until separate primary-source/failure tests close them. No new
shared dependency/library migration is selected by this reservation.

### Legacy desktop HTTP allocation/read budget gate

Published Linux hostf1b55b35/helper98f452a1 and Windows effects420423ef/helpera8d18ac3
enforce the existing legacy body ceilings during reads. Sync text remains65000;
buffered network async remains60000 (combined metadata/wire checks still apply).
Linux local-file payload spans retain64000, with packed-header overhead checked
by the existing codec; Windows local-file bodies retain60000. These platform
differences are explicit, not a universal limit or binary-transfer parity claim.
An HTTP-only descriptor/handle reader checks the opened regular file and bounded
lookahead; file growth beyond the budget fails without a successful prefix.
General filesystem/KV helpers remain unchanged. The Linux image caller keeps its
old signature and64MiB ceiling through a wrapper; no image UI acceptance follows.

Actual native read counters show old GIO accumulating1MiB and old Windows sync
network/file paths reading1MiB before the eventual wire-size error. The candidate
stops managed reads at the applicable budget and rejects oversized regular files
before reading their bodies. Existing Windows async network bounds were already
present and are not counted as new. Exact boundaries, NUL/BOM/Unicode/non2xx,
chunked/close-delimited overflow, retained Linux64k/Windows60k file stream ceilings,
C++17 callers and real file growth after actual size metadata pass. Linux full
permanent ASan/UBSan corpus passes; GLib SHA256 and Python hashlib compare exact
successful response bytes. These counters measure native application read API
bytes, not TCP/OS buffers, allocator rounding or whole-process heap.

One test-only .NET-relative fixture was newly created in Windows home; creation
metadata and its all-zero fixture SHA were verified, it was moved into the owned
absolute task path and the original is absent. The failed run/relocation remain
recorded. A report filename collision between budget and ordinary file tests was
corrected with a unique name and the unchanged native budget probe rerun; both
original full-run checks passed. Evidence and exact source/test archive:
`evidence/transport-http-body-budget-20261116/verification.json`.
LP2 ABI/caps/Lean API, WS, input, KV, general FS and CLI/stager are unchanged.
The existing Windows helper filename is retained; no new staging entry is needed.
Fresh normal consumer builds/app acceptance follow separately. Protocol header/
framing validation, absolute deadlines, background transfer, other original
platform/advanced rows, Windows interactive GUI and failed heap remain open.

Body-budget consumers are now accepted separately from protocol framing: normal
CLI LinuxHarbor129.8s (ff5c8f9d) and Windowsboard94.3s (e567a0fa) passed with shared
pins unchanged; Windows native headless frame passed. Actual new-SDK GTK on an
empty task KV store accepted typed18789Apply/Live, typed closed18790Apply/Offline,
restore18789Apply/Live, and a distinct-PID restart followed by opening Settings
showed saved18789/Live/Outbox clear. No Send/Retry/Upload/Download/account/media
action was used; own app/Xvfb closed. Settled observations are recorded without
a latency claim. See `evidence/transport-http-body-budget-20261116/closure.json`.
All holds are released; earlier receipts retain their original subject hashes.

Next transport-only reservation: strict/bounded legacy HTTP response framing and
metadata in GIO and WinHTTP adapters. Actual baseline peers confirmed GIO accepted
malformed statuses/fields/lengths and incomplete chunks as success. WinHTTP rejects
some of these but accepts conflicting length/unsupported-coding metadata. These
are FAILED/open gates, separate from body-allocation success. Task-local candidate
and standalone syntax helper cover rejection plus valid interim/chunk-extension/
exact-boundary cases. New shared pure header `linux/native_http_framing.h` has no
API/ABI/schema/dependency change; Windows will include the sibling header through
its existing SDK layout. Coordinate the one common-header staging entry with
foundations after helper publication, before root host wiring. No WS, generic
plugin queues, input, KV/general FS, core, CLI/packaging or App edits are reserved.
Native IO is trusted/runtime-tested, not a new Lean protocol proof.


Legacy desktop HTTP framing publication (2026-11-16): Linuxhost f9f18cbc and
Windows effects fff01b7c now consume the shared62b952 helper, staged by
foundations a4ec75f5. Actual GIO and WinHTTP sync+async each passed52 named
response cases: malformed/incomplete status/header/length/chunks, unsupported
transfer coding and ambiguous TE+CL, over-policy metadata, plus valid HTTP1.0,
close framing, repeated equal lengths, interim100/103, chunk extensions,
exact128fields/32768header bytes and bodyless204/304. Eight actual stream cases
per platform include HEAD with nonzero representation length, truncated bodies,
non2xx and valid interim/chunk/trailer. Already delivered partial stream chunks
remain history; incomplete bodies end once with status0, not server200. The
first Windows native probe exposed WinHTTP returning clean EOF after2/10 bytes;
its failed output is retained and the explicit length check passes separately.

Header bounds are client policy, not a universal RFC support claim. GIO counts
interim/status/blank-line bytes and fields cumulatively, caps16interims, and
bounds128trailer fields/32768trailer bytes; WinHTTP applies its native32KiB/16
options then validates the returned metadata/128fields. TE+CL is rejected by
chosen client policy. Native OS IO remains trusted; helper45 fixed vectors and
200000 bounded random safety inputs, plus exact-parser9 allocation-failure
sanitizer tests, do not establish whole-protocol conformance. Full Linux native
HTTP sanitizer regressions and Windows binary/file span regressions passed.
See `evidence/transport-http-framing-20261116/verification.json` and the two
narrow host diffs. LP2, Lean API/caps, WS, input, KV, generic FS and App are
unchanged. Fresh normal CLI consumers and actual GTK acceptance are pending
separate receipts; all original full-parity/advanced rows and failed heap remain.


Framing consumer closure: Linux normal CLI132.1s/75138758 passed with unchanged
shared inputs. Actual empty-KV GTK typed18789Apply/Live, typed closed18790Apply/
Offline, restored18789Apply/Live, and a distinct-PID relaunch followed by opening
Settings showed saved18789/Live/Outbox clear. Worker cap/bootstrap200+WS101 are
retained; no Send/Retry/upload/download/account/media action. Own GTK/Xvfb closed.
The first settings observer searched for a nonexistent label and timed out;
actual User Settings capture and a correctly named observer passed separately.
Black startup frames/slow observations remain, without a latency claim.

The first Windows normal CLI70.2s failed linking wmemchr's header-generated SIMD
references under production Clang, despite MSVC probe success. Preserved failure
source/log/pins remain separate. Replaced only the UTF16 embedded-NUL check with
a scalar scan; current Windows effects dd149de0 passed fresh8 native stream and2
embedded-NUL-header cases, then normal CLI78.0s/be668d14 and native headless render
passed with shared pins unchanged. No compiler/default-library/runtime-archive
change was used. Original fff01b7c native receipt stays historical; see the additive
scalar-correction-verification.json and current-source-pins.json. Stager a4ec75f5
and helper62b952 remain unchanged. Closure:
`evidence/transport-http-framing-20261116/closure.json`.
All build/source holds released; worker/reverse forwards intentionally retained.
Full original parity, absolute deadlines/background/advanced rows, Windows
interactive GUI and the existing failed heap criterion remain open.


Next reserved transport section: request metadata admission in the same desktop
HTTP adapters, prepared in a private task first. The current GIO serializer skips
some malformed fields and forwards others; WinHTTP header-add failures are
ignored. A successful response must not hide an omitted invalid request header.
Target: explicit client-error completion before peer I/O for malformed names,
controls, invalid method token, conflicting request Content-Length/unsupported
Transfer-Encoding and bounded caller-supplied metadata. Preserve legitimate
header overrides/duplicate ordinary fields under an explicit platform policy;
no generic auth workaround, no backend auth enablement. Response framing,
WS/input/KV/general FS and public ABI stay separate. This is an open gate until
actual native negative/positive cases and fresh consumer receipts pass.


Request-metadata publication: Linuxhost9bc3a3e7, Windows65e665a3 and shared
header3208f83d. The existing filename/stager is unchanged; old response-syntax
helper prefix is identical. Actual native22 request cases and14 stream rejection
cases pass per platform:14 malformed/over-policy cases settle client status0
before peer connection, while8 valid cases preserve custom singleHost, empty
field, repeated ordinary fields, equal CL and exact128fields/32768 supplied-field
bytes. Matching CL repeats normalize to actual current body length once;
request Transfer-Encoding has no encoder in this legacy interface and is rejected.
GIO keeps separate ordinary duplicates; WinHTTP coalesces with comma. Its cookie
semicolon branch is explicit but dedicated cookie/lifecycle coverage remains open.
The supplied-field byte budget excludes generated headers. No browser-forbidden-
header equivalence or cookie/auth/redirect parity follows.

Both actual4held-connection resource tests reject malformed-metadata and malformed-
wire duplicates before they can complete a live ID; full history/cancel/64sequential
checks pass. Full Linux sanitizer HTTP suite passes. Independent pure predicate
checks run on Linux sanitizer and native Windows. Controlled WinHTTP header-add
failure reproduces old ignored-error+real peer IO; candidate returns0/no peer IO.
The fault injection is supplemental to actual normal OS peer execution, not a
replacement. Harness fixture/compiler/staging failures are retained separately.
See `evidence/transport-http-request-policy-20261116/verification.json`.
Fresh normalCLI consumers and app acceptance follow separately. No App/backend
advertisement/ABI/caps/Lean/core/WS/input/KV/generalFS changes; original full scope
and failed heap criterion remain open.


Request-metadata consumer closure: normalCLI Linux125.5s/9cb9ecca and
Windows61.0s/29b43231 passed, shared inputs unchanged. Windows native headless
render passed. Actual empty-private-KV GTK typed18789Apply/Live -> typed closed
18790Apply/Offline -> restored18789Apply/Live -> distinct-PID relaunch and opening
Settings showed saved18789/Live/Outbox clear. Worker cap/bootstrap200+WS101 and
screenshots/private KV receipts bind those observations. No failed observer in
this run; black startup frames/typing settle delays retain no latency claim.
No Send/Retry/upload/download/account/media actions; own app/Xvfb closed. See
`evidence/transport-http-request-policy-20261116/closure.json`. All holds released.
The accepted-field budget does not establish compact generic WirePack decoder
allocation or a whole-process heap bound; the original failed heap gate remains.
No new cookie/redirect/deadline/background/advanced/other-platform parity claim.


Apple Connection-list investigation remains PRIVATE (root NativeWebSockets0c2426
unchanged). Actual macOS26.7.2/Xcode26.6/Swift6.3.3: both production URLSession
adapter with an isolated test session and direct NWProtocolWebSocket fail three
valid Connection comma-list variants; simple Upgrade receives the same fixture.
A bounded NWProtocolFramer normalization prototype receives all four valid forms,
including a pipelined message+close after posting receive before ready. The first
shim lost that pipelined message; a keep-open comparison and the separately named
pre-read candidate preserve the causal distinction. Three invalid variants did
not deliver the fixture, but Network waiting/abort plus the probe's8s cancel does
NOT establish prompt native terminal rejection or app-owned reconnect.

No backend swap/cap/manifest/App/TLS change is published. Foundations confirms
there is no established network-policy schema/broker: internal sessionFactory
only, ATS keys rejected from nativeInputs.infoPlist, and generated
NSAllowsArbitraryLoads=true is not a compatibility policy. A production
integration must preserve TLS/trust/pinning/domain/cookie/credential semantics;
prototype success alone does not authorize weakening them. Existing production
validConnection-list gate stays FAILED/open. Exact artifacts, three prototype
variants, initial shell-quoting setup failure, source hashes and primary sources:
`evidence/transport-apple-ws-handshake-20261116/verification.json`.


Next transport-only reservation: request-header decoding allocation. A native
allocator probe against current accepted sources measured8276352 retained decoded
bytes for a valid128-field/32768logical-byte header list (32512encoded bytes).
The generic WirePack decoder allocates the remaining encoded input for every
segment. This is a decoder allocation gate, separate from accepted-field bounds
and the unchanged failed framework heap criterion. Prepare a local bounded exact-
size request decoder in new `linux/native_http_request_codec.h`, used only by
owned HTTP sections; do not modify shared `lp_native_pure.c` or general codecs.
Coordinate its one common-header staging entry with foundations after helper
validation/publication, before host wiring/consumer capture. No source hold yet;
all preparation remains under the owned disk task directory.


HTTP request-codec host publication: Linuxcf605f06/Windows4fd0743b consume helper
1ac86051, staged by foundations6659fa44. Only HTTP includes/admission/error paths
and permanent tests changed; general codec, response framing, WS, input, KV,
general FS, core, ABI/caps and App remain unchanged. Valid supported header
inputs retain their bytes/shape. Malformed/over-quota/unavailable decode now
settles a client-status0 error, with no partial header list. Existing live-ID
suppression precedes these completions. Controlled helper allocation failure in
both real host admission paths yields request_header_unavailable/no peer connect.

Final helper checks on Linux ASan/UBSan and native Windows C:330318 preserved-
reference comparisons plus257 allocation-failure positions. C++17 callers link
the C backend on both targets. Exact-count arrays also avoid over-allocation on
small lists. Full Linux native HTTP sanitizer corpus and Windows22 request,
14 stream rejection and4 resource groups passed with the wired helper. The
large valid fixture uses34560 requested decoded heap bytes rather than8276352;
a fixed128-entry offset table is on the stack. Allocator overhead, other bridge
allocations/RSS/OS buffers and the failed framework heap gate are separate.
`evidence/transport-http-header-allocation-20261116/verification.json` binds the
narrow diffs/source archive; helper-only evidence and staging stay separate.
Fresh normalCLI/app consumer acceptance follows separately under unchanged locks.


Request-codec consumer closure: normalCLI Linux122.4s/7da000e9 and
Windows65.3s/4cc22780 passed with shared inputs unchanged; Windows native headless
render passed. First same-binary GTK flow's early Live capture was refused by
the collector because its worker snapshot preceded the handshake. Its original
screenshots/logs remain separate. A fresh private-store rerun adds a newly
appended worker cap/bootstrap200+WS101 barrier before EACH accepted Live screen.
It passed typed18789Apply/Live -> typed closed18790Apply/Offline -> restored18789
Apply/Live -> distinct-PID relaunch/openSettings saved18789/Live/Outbox clear.
Own app/Xvfb closed. No Send/Retry/upload/download/account/media actions; black
startup/typing delays do not establish a latency result. See
`evidence/transport-http-header-allocation-20261116/closure.json` and
`gtk/verification.json`; helper/native/staging/build/UI evidence remain separate.
All source/build holds released; worker18789/forwards retained intentionally.
The generic codec, other bridge/OS allocations and existing failed framework heap
criterion are unchanged. Full original transport scope and Windows GUI stay open.


Next owned HTTP reservation: actual redirect-chain policy tests in private
http-redirect-20261116. Current GIO copies caller headers across origins, changes
HEAD303 to GET, retains obsolete body metadata on rewrite, and returns the final
redirect at its hop ceiling. Compare actual GIO and WinHTTP wire requests before
any publication. Reserve ONLY GIO HTTP redirect/serialization sections and new
transport tests; no shared core/ABI/caps/App/packaging edits or current source hold.
Windows automatic redirect behavior will be reported separately, never inferred
from Linux. Existing valid no-redirect consumers and failed heap gate stay bound
to their existing receipts.

The actual Windows baseline also carries all three explicit credential fixture
headers across origins and back. Extend reservation narrowly to its HTTP job
redirect callback/context cleanup: native WinHTTP retains URL resolution/method
handling, while checked redirect notifications strip caller credentials after an
origin change and reject disallowed targets. Callback lifetime must settle before
job reaping; preserve existing cancel/queue semantics. Private validation precedes
root publication. No root source hold yet.


Desktop redirect publication: Linux6a4a5a9c / Windowscf66451c. Only ownedHTTP
serialization/redirect handling and internal WindowsHTTP job callback lifetime
changed. Both actual native hosts pass24 buffered +24 streaming chain cases,
including same/cross/return-to-origin headers, HEAD303, method/body preservation
and rewrite metadata, relative/query/fragment/network-path references, five-hop
success/six-hop client error, userinfo/nonHTTP/malformed targets. Explicit three
credential fields stay removed after leaving an origin; custom credential names
and automatic cookie jars are separate open policies. Normal header codec, LP2,
shared core, caps, App, WS, KV, input, FS and packaging remain unchanged.

Both actual redirected resource suites pass4 held/cancel/history groups and64
sequential jobs. Windows5 policy failures+normal control have0 callback events
after shutdown; the HANDLE_CLOSING barrier precedes reaping. Linux fullHTTP
ASan/UBSan and Windows22 request +14 stream metadata +4 prior resource groups
pass. These are trusted IO runtime checks, not new kernel IO proofs.

| New executed redirect subset | Linux GIO | Windows WinHTTP | Other hosts |
|---|---|---|---|
|24 buffered +24 streaming method/header/chain cases|Actual native pass|Actual native pass|No new receipt|
|307 redirected active cancel/history/reaping|Actual native pass|Actual native pass|No new receipt|
|Trusted same/cross HTTPS, downgrade/no HTTP target, untrusted CA|Actual native pass with process-local test trust DB|Explicit native downgrade policy configured; no new trusted-local TLS runtime receipt|No new receipt|
|Missing Location / GET303 metadata|Returns307 / retains metadata|Client0 / removes metadata|Not inferred|

An initial peer failed to advertise Connection:close, manufacturing intermittent
OPTIONS/DELETE receive failures. Original failures and the mistaken method-gap
classification are retained; corrected peers reran full baseline and candidate
corpora. Baseline DELETE301 and candidate both pass; no native method gap was
closed by changing an assertion. The earlier first candidate also exposed native
body metadata retained after a rewrite, and malformed Location bypassing redirect
notification; fixes and failures are separate receipts. See
`evidence/transport-http-redirect-20261116/verification.json`. Fresh normalCLI
consumers and app/headless regression acceptance follow separately. Full original
parity, cookie/timeout/background/advanced gaps and failed heap gate remain open.

Redirect consumer closure: normalCLI Linux130.9s/2d8a343c and Windows68.6s/
bee9a9e9 passed with all shared inputs unchanged. Windows packaged native headless
render passed. Actual empty-private-KV GTK typed18789Apply/Live -> typed closed
18790Apply/Offline -> restored18789Apply/Live -> distinct-PID relaunch/openSettings
saved18789/Live/Outbox clear passed. Each accepted Live screenshot followed newly
appended worker capabilities200/bootstrap200/WS101 receipts; final screenshot was
also visually inspected. No failed observer in this run; black startup/typing
settle times retain no latency claim. No Send/Retry/upload/download/account/media
operations. Own app/Xvfb closed; all source/build holds released, worker/forwards
retained. See `evidence/transport-http-redirect-20261116/closure.json` and
`gtk/verification.json`. This app regression does not claim an app redirect UI
flow; native redirect/fault/resource/TLS receipts remain separately scoped.
Full original transport scope, Windows interactive GUI, other-platform redirect
coverage, cookie/absolute-deadline/background/advanced gaps and original failed
framework heap criterion remain open. The prior whole CLI23/24 and contention
readiness failure are unchanged historical gates, not rerun or all-green claims.
