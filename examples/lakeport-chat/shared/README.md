# Harbor shared contracts

`HarborContract.Types` and `HarborContract.Wire` are the one source of the public
`Harbor` domain types and `Harbor.Wire` V2 codec. Client `Domain.ChatTypes` and
`Domain.WireLp1` remain import wrappers. Both client and backend depend on this
package; do not copy their definitions into either application.

`HarborContract.V1` freezes the actual legacy `format=lp1` records, including
legacy author metadata and guild icon kind. V2 uses `format=lp1v2` and the richer
message/thread/forum records. `HarborContract.Api` indexes request and response
types by the closed published `Version` inventory. The real frontend
`Domain.ContractClient.handler` implements each version without a wildcard:
adding a published version requires compiling and updating that handler. The
current UI uses V2; providing a V1 encoder/decoder does not make it a V1 UI.

`GET /api/capabilities` returns one escaped LP1 record:

```
CAPS\t1\tlp1,lp1v2\tthreads,forum,reactions,pins,solved,typing
```

The displayed `\t` represents actual tabs. `Versions.capabilitiesFields` is the
shared canonical advertisement. A backend may advertise fewer capabilities.
Unknown schema/version/capability names, missing fields and empty version lists
fail closed. No optional capability is inferred from a version number.

The frontend holds bootstrap and socket creation until negotiation succeeds.
Every outgoing HTTP/socket command, including restored outbox retries, passes
through the gate. Thread replies require `threads`; server event records cannot
be submitted as commands. Reconnecting or changing endpoint restarts discovery.
Failures appear in the app banner. Seeded/offline views may remain visible;
feature gating controls transport, not removal of every offline UI affordance.

For frontend-first rollout against the existing backend, only an explicit 404
from the capabilities route enables a legacy bootstrap probe. Every nonblank
record must decode as V2, including at least one V2-only USER record, before
baseline V2 messaging and socket connection are allowed. The probe grants **no**
optional capabilities. Malformed advertisements do not trigger this path.
Deploying the new backend later enables features through its advertisement.

Run the focused check with the existing compile-lock identities:

```sh
flock /dev/shm/lakeport-pure-compile.lock flock /tmp/lakeport-lean-build.lock \
  python3 examples/lakeport-chat/shared/tests/check-contracts.py
```

The existing `/dev/shm` path is a coordination-only lock, not artifact storage.
All compiler output and TMPDIR live under `/home/ubuntu/.cache/lakeport/tasks`.
Checks compile V1 request/response roundtrip proofs, existing V2 codec proofs,
the state invariants, and negotiation/feature rejection fixtures. A temporary
future V3 inventory plus updated API type families must fail compilation of the
unchanged actual client handler. These are Lean checks, not runtime backend or
browser conformance evidence.
