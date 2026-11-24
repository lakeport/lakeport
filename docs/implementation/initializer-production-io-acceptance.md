# Initializer production IO integration acceptance

The current `WasmCache` and `NativeOpt` library paths connect the executed Lean parser and planner to physical C/object observations. JSON descriptor bundles supply C input only. Their claimed recipes and verification booleans grant no authority. Framework-selected producers recompile the exact C and compare actual archive-member bytes, inspect object metadata and derive the planner receipt from those observations.

## Executed component evidence

Disk-backed evidence is retained under `/home/ubuntu/.cache/lakeport/tasks/initializer-production-io-20261123`. Every heavy launch records its command, source/tool snapshots, resource observations, bounded result and stdout/stderr under `commands/`. The admitted child RSS cap is 3072 MiB, with `-j1`, canonical nonblocking compile locks, a 16 GiB raw memory floor and a 10 GiB disk floor after remaining reservations. The consumer-only compilation stage was separately admitted with a 256 MiB proof-output bound; the preceding library stage used 64 MiB. This change reserves additional disk and does not lower a resource floor.

Actual native AMD64 and Wasm production API controls passed:

- Inert C/member fixtures admit one guarded stub. Cold and warm output object hashes match. Warm reports record both cache consistency and fresh compiler execution; this is not a zero-subprocess cache-speed claim.
- A changed graph with a recomputed valid footer and an effectful replacement stub with an updated valid object checksum both pass their standalone consistency controls. Production repairs the graph through fresh `nm` and replaces the stub through fresh compilation. Execution uses a private copy of that fresh output, never the mutable cache object.
- Mutating the application object after admission invalidates its retained input pins. Wasm and Linux linking callers retain and check app/archive/private-stub pins before and after the link.
- Actual effectful descriptors, pure-looking descriptors paired with effectful objects, and missing descriptors all select the compiled reference. The effectful case reports `no_prunable_inert_init`; the latter two report `missing_semantic_descriptor`.
- Eight linked production/reference pairs (four cases on each target) have identical stdout, stderr and exit status. Each effectful initializer prints `INITIALIZER_ASSOCIATION_EFFECT` once across two calls; inert cases print only `PROBE_INIT_OK`.
- The ar reader executes fourteen short-name/GNU/BSD/duplicate-member and malformed header/size/padding/name/trailing-byte controls. Duplicate names remain readable but cannot supply positive descriptor association.

`factory-negative-summary.json` and `factory-linked-differential.json` retain compact results. `factory_first.py`, `factory_negative.py`, `factory_link.py` and `ar_reader.py` retain the exact recorded entry points. The repository Lean test drivers are `initializer_production_io_test.lean`, `initializer_cache_consistency_control.lean` and `initializer_ar_reader_test.lean`.

Strict Lean 4.35 compilation with warnings as errors passed all CLI consumers through `Main`, including both changed link callers. The final admission suite audited 30 distinct theorem subjects with only `propext`, `Classical.choice` and `Quot.sound`. The model runtime suite and native target controls passed. This is kernel/typechecking evidence and does not replace C generation or a fresh linked CLI receipt.

## Repairs found during execution

The C emitter still special-cased empty stubs through unguarded `lp_ts_noop`; the model runtime test exposed this. Every emitted stub now has its own guard, sets it before executing direct ordered steps, and returns the initializer result without flattening call guards. The original borrowed planner olean remains unchanged.

A compile helper recreated a borrowed planner output symlink. Lean replaced that symlink with an owned regular output, and the controller refused the changed output custody. `borrowed-planner-custody.json` and `planner-output-custody-diagnostic.json` preserve the event and unchanged original target hash. The repaired helper and launcher refuse symlinked compiler output paths before launch. Fresh owned planner/library compilations subsequently passed.

Two test-driver syntax attempts and an incorrectly constructed odd-padding fixture failed before their corrected controls passed. Their original diagnostics remain retained.

## Scope and remaining gates

These are production library-path fixture results, not acceptance of a freshly linked CLI or the full framework. Fresh CLI C generation/linking and observed build receipt, the actual-planner twelve-case ordering/error/shared-guard/phase/bootstrap differential corpus, Setup final-binary acceptance, and current app/browser/cross-host acceptance remain open. Native producers other than the accepted Linux AMD64 recipe and LTO inputs select the compiled reference. Apple external checksum handoffs do not enable pruning. Native Windows build-script execution is unrun.

The linked Wasm fixtures use the explicitly pinned older runtime archives from the retained toolchain overlay, not a relabeled current SDK. Link logs retain pre-existing `lean_io_create_tempfile` and `lean_io_create_tempdir` signature warnings between `libInit.a` and `libleanrt.a`. Fixture runtime traces passed; no warning-free or full-runtime compatibility claim follows.

The semantic theorem is relative to `ProgramMatchesVerifiedObjs` and its finite-allocation/no-OOM boundary. Physical byte reproduction, metadata inspection, selected tool/header hashes, filesystem stability through linking, compilers, linkers and runtime glue remain explicit trusted boundaries. The controls do not establish a hostile-local-process sandbox or complete supply-chain attestation.

## Recorded source bindings and cleanup

`final-source-inventory.json` retains SHA-256 and sizes for the sixteen production/build/test inputs in this tranche. The accepted cold/warm/native forged-cache repair object is `687b19f1afdfd2223bfc971b6713428ed5ca7cd123e6d427de6f459b63f77fd6`; the Wasm object is `b6a8660688b33d6e4b47fe29ed962f763e68645c28e1157bedbfd8ca2843ab13`.

The final model runtime suite was executed again after consumer compilation and passed. Across retained recorded commands, the maximum observed child RSS was 1851.7 MiB, minimum sampled disk free was 10,908,921,856 bytes, and the ancestor OOM maximum remained 11. Earlier failed diagnostics remain part of the evidence, not passing gates.

A 48 MiB temporary reservation for a single relocation archive was refused before any original changed. A separate bounded per-file relocation subsequently stream-verified all 238 old rejected-CLI build artifacts before removal, retaining exact bytes and modes in content-addressed gzip blobs. Historical receipt bytes were unchanged. The restoration mapping is `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/rejected-cli-build-relocation-20261123/verified-relocations.jsonl` (SHA-256 `449457c369ead0e16d81ea907c134e1bccf9d0f1c4e1373e145e2a1317865d31`). The old build directory retains `RELOCATED-BUILD-ARTIFACTS.json`. This is a relocation of terminal unpromoted evidence; it does not promote the rejected CLI binary.

The subsequent full CLI capture halted and remains unadmitted; see [the watchdog and capture checkpoint](owned-descendant-watchdog-and-cli-capture-checkpoint.md). Its incomplete process-group RSS evidence does not establish a descendant cap. The earlier component gates above retain their own recorded scope.
