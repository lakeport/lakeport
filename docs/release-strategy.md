# Frontend-first contract releases

Lakeport releases the frontend before the backend. A frontend means every deployed
client family, including native clients with delayed adoption. This is the default
framework release policy and the Harbor Chat demo's policy.

Keep the application's wire contracts in a shared, versioned package imported by
both client and server. Preserve each supported version's types, codecs, errors
and semantics. Add a new version for an incompatible change; do not silently
reinterpret an existing wire tag. Database schema versions, application release
numbers and wire contract versions are separate identities.

An exhaustive client implementation over the shared version or event sum makes a
new constructor fail compilation until the consumer handles it. Check the server
and every client against the same updated package. A wildcard handler, untyped
JSON, an unchecked generated binding, or an omitted consumer can defeat that
check. Compilation does not update installed clients or prove that a changed
meaning still satisfies users' intent. Keep negative compilation fixtures that
demonstrate the intended failure.

## Rollout

1. Add the new contract alongside all retained versions. Implement the client
   decoder, transitions, errors and compatibility handling; check the relevant
   proofs and old/new contract fixtures together.
2. Release the frontend while the old backend still serves traffic. Exercise that
   combination. A capability-dependent action must remain unavailable when the
   old backend lacks an advertisement. Native rollout must account for clients
   that have not upgraded; publishing a binary does not establish adoption.
3. Release the backend with old and new contracts together. Advertise a capability
   only when that backend instance can actually serve it. Exercise both old and
   new clients against the new backend, including reconnects and retries.
4. Enable the feature through negotiated capabilities. Retire an old contract only
   under an explicit support/adoption policy, with an intelligible upgrade-required
   response for unsupported clients. Do not remove it merely because a new client
   has been published.

Prefer hiding controls for unavailable features so the frontend does not promise
functionality the backend cannot provide. Applications own the final UX: they may
show a disabled explanation where useful. In either case, guard the command path
as well as rendering. A hidden button alone does not prevent queued actions,
shortcuts, deep links or old event handlers from issuing unsupported requests.

Capabilities describe an operational instance, not permanent authority. Negotiate
on connection and after endpoint changes/reconnects; clear stale capabilities and
handle withdrawal or request rejection. Missing, malformed or unknown negotiation
must not enable a feature. Check the negotiated contract and advertised feature
together. Capability advertisement never substitutes for authentication,
authorization or server-side validation.

For rollback, withdraw the new backend capability and retain old contract service
before removing frontend support. New frontends must tolerate an older backend
again. Preserve uncertain writes and their original idempotency identities;
do not replay them under a different contract by guessing at conversions.

## Proof and runtime evidence

Use Lean for shared contracts and server business decisions. Prove acceptance and
rejection conditions, invariant preservation, frame laws and retry behavior of the
actual functions compiled into the server. Include productive success witnesses
so an implementation that rejects everything cannot satisfy the whole contract.

These proofs cover their precise statements under named assumptions. They do not
establish the adequacy of the specification, authentication, SQL transaction
semantics, a foreign adapter's fidelity, compiler correctness, network delivery,
resource availability or the absence of every possible fault. Bind proof checks
and executable tests to the same source and artifact; retain explicit unknown or
failed gates. Test serialization and effect execution through the actual host,
including malformed inputs, repeated commands, partial failures and old/new
client-server combinations. Keep all executable trust dependencies visible.

Harbor Chat's shared package is [here](../examples/lakeport-chat/shared/README.md).
Its Cloudflare adapter and runtime instructions are
[here](../examples/lakeport-chat/cloudflare-worker/README.md).

## Web SQLite Wasm 1.0 scope

Bundled Web SQLite Wasm is **out of scope for Lakeport 1.0**. Lakeport refuses to
ship unverified or opaque third-party Wasm blobs by default, and browser SQLite
durability, WAL semantics and locking depend on Dedicated Worker + Origin Private
File System (OPFS) deployment constraints rather than a universal browser runtime
guarantee.

On Web, [`lakeport-plugin-storage`](../packages/lakeport-plugin-storage/src/LakeportStorage/Sqlite.lean)
([`storage.mjs`](../packages/lakeport-plugin-storage/native/web/storage.mjs)) fails
closed when no audited `lakeport.sqlite.wasm-driver/2` provider is explicitly
registered:

- `sqlite.capabilities.v1` and `sqlite.capabilities.v2` report `available: false`,
  `backend: "unavailable"`, and `unavailabilityReason: "no_wasm_sqlite_driver"`.
- `sqlite.open.*`, `sqlite.query.*`, `sqlite.exec.*`, `sqlite.transaction.*` and
  `sqlite.migrate.*` reject deterministically with typed `UNAVAILABLE` (`4`), and
  hosts without a registered storage adapter reject with typed
  `UNSUPPORTED_PLATFORM` (`0`). Zero silent `localStorage`, `IndexedDB`, or
  in-memory SQLite emulation is permitted.

For Lakeport 1.0 web applications:

1. **Client-local key/value state:** use `LakeportStorage.SecureKV` (`SubtleCrypto`
   AES-256-GCM + `IndexedDB`, advertising `securityLevel: "webSubtleCryptoIndexedDB"`
   and `hardwareBacked: false`) or explicit browser KV/Web Storage APIs.
2. **Relational / transactional SQLite:** run SQLite on the backend or edge worker
   behind shared, versioned Lean wire contracts.
3. **Forward-compatible plugin contract:** retain the typed `LakeportStorage.Sqlite`
   interface and frontend-before-backend capability negotiation (`sqlite.capabilities.v2`
   checked on startup/reconnect, feature controls hidden or explained when
   `available == false`, and command paths guarded) so future audited Web SQLite
   Wasm support or application-supplied drivers can be enabled without breaking
   installed clients.
