# Native plugin context v1

Core hooks are native trusted glue over the existing plugin/LP2 plane. They add
no effect sum constructors and do not authorize application business decisions.
Native-view lifetime hooks are coordinated with media (151); general context,
resource shape and packaging are owned by foundations (154).

## Owner scopes

Swift `LakeportOwnerScope` and Java `LakeportOwnerScope` create a fresh UUID
`epoch`. `register(onCancel)` / `register(Runnable)` atomically installs cleanup;
registration after close invokes cancellation immediately. `Registration.finish()`
competes with revocation for one local terminal outcome and unregisters the
cancellation action. Unregister and close are idempotent. Closing is permanent;
create a new scope for a new owner generation. Scope callbacks execute outside
the lock on the closing thread. Platform context callbacks marshal to main.

Close scopes from actual plugin subscription/view/session disposal. Existing
unscoped `pluginInvoke` does not magically receive an owner token. A model or
native unit test cannot establish that every adapter binds its lifecycle properly.
Cancellation does not undo OS operations, purchases or remote writes. Abrupt
process death does not guarantee a cleanup callback.

A resource lease keeps its cancellation registration until EOF, error or release.
Each open/read operation uses a separate terminal registration and calls `finish`
only when admitting its callback. Finishing a read must not unregister the lease's
disposal cleanup. Adapters must bind the scope to actual native owner disposal.

## Android Activity broker

`dev.lakeport.runtime.plugin.LakeportActivityContext` is forwarded by the generic
`LakeportActivity`, preserving its previous router and superclass callbacks:

- `currentForegroundActivity()` returns only a weakly held, observed resumed
  Activity. Pause clears it; destroy cancels that Activity's pending requests.
- `startActivityForResult(scope, intent, callback)` and
  `requestPermissions(scope, permissions, callback)` return a request code or -1
  for rejected admission. Callbacks carry existing structured plugin error codes
  and run on main. Native registration/cancellation is thread-safe.
- `cancel(scope, requestCode)` cannot cancel another scope's request. Completion,
  cancellation, destruction and duplicate OS delivery settle at most once.
- Request codes 0x6000..0x7ffe are reserved and never reused in one process;
  exhaustion or 64 active requests rejects unavailable. Permissions are bounded
  to 32 names and checked against the installed manifest before prompting.
- `observeNewIntents(scope, callback)` returns an idempotent `AutoCloseable`.
  Delivery is native-only and main-threaded; unregister/revoke suppresses queued
  undelivered events. At most 32 listeners. `launchIntent()` retains a native copy
  of the current host's creation intent. No Intent extras are serialized to Lean
  by this hook. Existing router admission remains independent.

No resumed Activity is inferred from an application Context. Interrupted results
are cancelled; pending native requests are not reconstructed after process death.
Consumers own persistent restoration/reconciliation rather than guessing success.
Runtime permission grant/denial from the OS remains an adapter acceptance gate.

## Apple application context

`LakeportApplicationContext.shared` binds a weak, actually mounted
`LakeportViewController` on appearance and unbinds on disappearance. On main,
`foregroundPresenter(for: scope)` returns nil for revoked, absent, inactive or
unmounted contexts. It never picks the first UIApplication scene.

The existing AppShell forwards launch/open URL and foreground/background without
replacing router or app-owned push callbacks. Custom scene delegates forward
`sceneConnected`, `sceneDisconnected`, and `sceneOpenURLs` explicitly; the current
legacy AppShell does not invent UIScene delegate callbacks.

`observe(owner:receive:)` accepts native-thread registration and returns an
idempotent unsubscribe closure. Callbacks run on main and carry a context epoch,
monotonic sequence, and event kind. Each observer replays the latest 16 events;
sequence 0 marks explicit overflow and consumers can deduplicate `(epoch,sequence)`.
At most 32 observers; URLs are bounded to 8192 UTF-8 bytes. Native URL events are
never automatically logged or serialized to app state. Authentication callbacks
require a dedicated native handler/policy; this observer is not an auth bypass.

## Resource payload shape

`packages/lakeport-effects/schema/native-resource-v1.json` defines additive
`lakeport.resource/1` descriptors and bounded read/chunk/release/persist payloads.
A descriptor contains an opaque ID, native owner epoch, kind, MIME and optional
byte length (null for an unknown stream length). It exposes no path or pointer.

Host authorization binds each ID to the native scope, not to a caller-supplied
UUID alone. Revoked/foreign epochs reject; released handles cannot be read. Reads
are at most 24576 decoded bytes over the existing 64KiB codec, with one pending read
per handle. Decode canonical base64 and verify returned offset and byte count
against the admitted read; JSON shape validation alone cannot prove these facts.
Streams advance a cursor and terminate on end/error. A surface is not readable
through this byte API. Native view/surface interop uses owned mounts.

Negotiate actual backend limits (no more than 64 handles or 16MiB logical buffered
bytes per owner; a backend may advertise lower limits). Quotas do not measure
hidden OS/network/codec allocations. File length is not a promise to buffer the
whole file. Persistence copies into application-private storage and returns a
separate persistent opaque ID; restore binds a fresh live handle to a fresh epoch.
Release is idempotent within a valid owner generation; it never authorizes reads.

This is a shared wire shape, not a newly advertised runtime capability. Do not
reinterpret existing transport v1 UUID responses. Add a new negotiated method
version/capability before adopting scoped descriptors. Existing media stores and
transport handles keep their recorded limits/semantics until explicitly adapted
and tested; no unbounded JSON/base64 frames or universal resource proof is claimed.

## Required configuration

Native input schema1 accepts `ios.requiredInfoPlistKeys` and
`ios.requiredBackgroundModes` (and the corresponding Apple target table). They
must be satisfied by explicit merged configuration or packaging fails. Descriptions
remain nonempty, conflicting values reject, entitlement/resource files retain
locked hashes. Android packaging checks required plugin permissions in the actual
linked manifest, including complete reviewed manifests. Framework linkage does
not imply permission, entitlement, background eligibility or provisioning.

## Validation boundaries

Production owner scopes passed real concurrent JVM/macOS executions for
register/revoke, finish/revoke and idempotence. Android broker strict SDK compile
and DEX API24 check passed. A real Android OS probe passed actual activity-result
and onNewIntent callbacks, an already granted normal INTERNET permission callback,
manifest permission refusal, ActivityNotFound failure,
closed-owner and duplicate-result rejection. This probe uses its own UID; it is
not Harbor camera or runtime permission-dialog acceptance. Full Apple SDK + shell
typechecking passed with pre-existing warnings; live Apple lifecycle UI remains
unverified because the device runner was stopped under policy. Receipts live in
`evidence/native-package-foundations-20261115`; prior failed gates stay retained.

## Internal desktop effect-request byte spans

`LpEffectReq` retains its existing four fields and appends `size_t arg1_len`,
`size_t arg2_len`, and `bool arg_lengths_known`. The unchanged decoder entry sets
known metadata only after both owned byte copies succeed. Trailing NUL bytes are
provided for convenience; they do not define either span's length. Known-empty
is distinct from legacy initializers with unknown metadata. This is internal
native layout, not a wire/Lean API/cap change; all C/C++ consumers must rebuild
together. Mixing old and new object layouts is unsupported.

`lp_effect_req_clone(out, src)` deep-copies only known spans, preserves embedded
NUL/UTF-8/BOM bytes and appends a convenience terminator. Unknown metadata, null
nonempty spans, length overflow and allocation failure reject without an owned
partial result. `out` must not already own allocations or alias `src`; self-clone
rejects without modifying the source. Free resets both buffers and metadata.
Linux/Windows queues clone into a temporary, append only on complete success,
check growth arithmetic and enter their existing terminal failure path otherwise.
No `strlen` fallback or zero-length inference supplies missing metadata.

Known lengths do not establish UTF-8 validity, method admission or resource
authorization. Transport owns subsequent WS span/admission/dispatch integration
and response-span work; other char-pointer adapters remain explicit gaps. Focused
production codec/queue tests passed Linux C/C++ ASan/UBSan and actual Windows
C/C++ execution, including all 18 decoder allocation failures. Queue bodies are
extracted verbatim with source binding into a minimal host storage fixture; this
does not establish full-host or compiled-Lean WS execution. Source pins and limits
are in `evidence/native-effect-spans-20261116/verification.json`.
