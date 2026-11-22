# Transitive compilation identity for native HMR

An actual empty-state HMR test exposed an unsafe cache hit on 2026-11-18.
Changing a Lean decoder from `b.size` to `b.data` changed its generated C input
ownership convention. Its intermediary importer `App.olean` remained identical.
The generated application root imported that intermediary, so a key containing
only direct `.olean` hashes reused a caller with the old ownership convention.
The incompatible decoder consumed the byte array and the stale caller released
it again. A subsequent request intermittently crashed in Lean's allocator.
No Lean object was transferred between module instances; this was stale compiled
code within the candidate.

`Build.stepCompileLean` now carries dependency compilation keys through the
topologically ordered import graph. Both local stamps and shared cache keys
include those dependency keys as well as direct `.olean` hashes. Cache schema3
selects fresh artifacts; the repair does not delete old shared caches or change
the active toolchain, compile locks, application proofs, or executed decisions.
The verified runtime-base inventory already participates in the key.

Evidence under `/home/ubuntu/.cache/lakeport/tasks/cross-hmr/empty-checkpoint`:

- `swift-session-fixed-run.log`, `swift-session-repeat.log` and
  `swift-session-debug-synchronous.log` retain the crash, repetition failure and
  debugger stack. The repetition passed once and then crashed; a lone pass was
  insufficient. `forensics` retains the identical App artifacts, different Hmr
  artifacts, old stamps and generated root C.
- `cache-fix/source-sha256.json` captures a full private CLI source build,
  including all consumers of the promoted Types/LpCss sources.
- `cache-fix/transitive-ownership-qdxk1sgh/receipt.json` records the repaired
  compilation regression: identical intermediary `.olean`, changed decoder,
  changed root C and dependency key, followed by twelve actual Linux native
  processes. Each process refuses an incompatible generation, continues using
  its old app, admits new code with an empty checkpoint, and rejects an old epoch.
- `cache-fix/swift-native-session-sCWIdUwt/repeat-receipt.json` records twelve
  successful Swift/C/Pango session executions with repaired real Lean modules.
  Empty save/restore, changed native view, incompatible decoder recovery and
  retired event rejection execute in each process. Apple UI/signing remain unrun.
- `cache-fix/full-suite/receipt.json` records the guarded private CLI40/40 pass
  with default private SSG and ten captured critical inputs unchanged during the
  run. That run's starter script invoked the then-shared9329 binary. The separate
  `published-starter-receipt.json` passes the actual starter check with e451 for
  both parent and nested builds after publication. Earlier receipts are unchanged.
- `cache-fix/publication/receipt.json` records atomic shared CLI publication of
  e451ac2d, with all compiled CLI sources unchanged, a read-only9329 backup and
  both original compile lock identities preserved.

The separate zero-byte checkpoint repair permits a valid empty application
encoding in the shared runtime and web adapter. Negative checkpoint lengths
still denote failure. Nonempty byte spans retain capacity and pointer checks;
the adapter serializes checkpoint/restore and checks copied heap bounds. The
Lean Unit fixture supplies a checked save/load roundtrip law. A different
decoder's own roundtrip law does not make it compatible with old bytes: it must
accept the checkpoint at admission. Cross-version semantic migration relations
remain a separate open contract.

Reusable regression commands:

```sh
python3 packages/lakeport-cli/tests/transitive_ownership_cache_test.py /absolute/path/to/fresh/lakeport
node packages/lakeport-cli/tests/hmr_empty_checkpoint.test.mjs /absolute/web-v1 /absolute/web-v2 /absolute/web-incompatible
```

The first command creates a disposable disk-backed app, compiles actual native
modules and runs the real Linux host. It requires the configured native toolchain
and host dependencies. Set `LAKEPORT_CACHE_REGRESSION_TASK_ROOT` to choose an
existing disk-backed task parent. The second command consumes real compiled Lean
Unit Wasm distributions with empty encodings in v1/v2 and a rejecting third
decoder. Neither command verifies Apple signing, Apple UI, Android devices or
Windows execution. Existing platform receipts remain tied to their own inputs.
