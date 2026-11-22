# Harbor Chat: Lean policy and versioned contracts

2026-11-15. This change moves mutation admission and normalization into
`examples/lakeport-chat/backend/Harbor/Backend.lean`, executed as compiled Lean
Wasm by the Cloudflare Worker. It is not a claim that every backend layer is
written in Lean or proved correct. The [backend inventory](../../examples/lakeport-chat/backend/README.md)
identifies remaining TypeScript, SQL and runtime assumptions.

The shared `HarborContract` package contains the actual legacy LP1 and current
LP1 v2 types and codecs, plus version-indexed request/response families and the
capability vocabulary. Client import wrappers preserve existing declaration
names. Both sides consume shared request constructors. The actual client's
exhaustive handler rejects a future version during compilation; the focused
negative fixture adds V3 to the inventory and type families and requires the
unchanged client to report `Missing cases: Version.v3`.

The frontend negotiates before releasing bootstrap/socket creation and gates
outgoing commands, including durable outbox retries. Unknown advertisements fail
closed. A capabilities 404 permits a fully validated legacy V2 bootstrap probe,
granting baseline messaging without optional capabilities. Existing offline
views remain visible; capability gating protects transport. UI hiding is the
application developer's choice under the [frontend-first release policy](../release-strategy.md).

## Verification

- The focused `shared/tests/check-contracts.py` check passes the V1 request and
  response roundtrip proofs, V2 codec proofs, client state invariants,
  negotiation/feature fixtures, and the negative future-version fixture.
  Retained diagnostic: `/home/ubuntu/.cache/lakeport/tasks/harbor-contract-_egj4uzu/future-version-client.log`.
- The full Lakeport frontend check passes 41 modules. The final check includes
  the additional negotiation fixtures added after the release build.
- The release web build passes and executes nine SSG routes with the compiled
  app. Wasm: 2,525,940 bytes; gzip: 505,181 bytes. Its runtime sources match the
  final frontend sources; the subsequent change was to proof-only fixtures.
  Check/build logs and artifacts are retained under
  `/home/ubuntu/.cache/lakeport/tasks/harbor-contract-integration/`.
- Backend `Harbor/Audit.lean` requests actual axiom closure for eleven named
  theorems: admission, send/thread/post/reaction/pin/solved authority,
  unknown-thread and thread-collision rejection, productive send, and allowed
  normalized tag membership. The generated receipt carries checker output,
  source/compiler/runtime hashes and the Wasm digest.
- The compiled policy and LP1 adapter suites pass, as does the real
  workerd/D1/Durable Object REST and WebSocket integration test. The runtime
  checks exposed and fixed the bundled loader URL and Cloudflare global-init IO
  restrictions. Parent verification confirms current backend source, ABI,
  audit and Wasm hashes match the checked receipt.
  Final combined run: `npm run test --ignore-scripts` passes 12/12 tests;
  `npm run typecheck` passes. The build and audit had already passed with current
  source hashes, so this run avoids a redundant rebuild queued behind unrelated
  compiler work. Normal npm test/dev/deploy retain their automatic rebuild hooks.
  Logs: `/home/ubuntu/.cache/lakeport/tasks/harbor-backend/test.log` and
  `typecheck.log` in the same directory.

The check/build commands used a source snapshot under disk-backed task storage,
with `TMPDIR` there. Existing compile locks retained their original identities;
no host access or deployment was performed. These checks establish their named
subjects, not browser interaction, remote Cloudflare deployment, authentication,
database transaction refinement, universal idempotency or absence of every fault.
