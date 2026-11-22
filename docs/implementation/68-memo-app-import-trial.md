# Memo–App isolated two-import trial

2026-11-10. PASS for this isolated build/initializer-closure feasibility trial.
This is not acceptance of a narrowed Signals/App/Memo revision and does not
replace any accepted source, checker, oracle, import, artifact or receipt.
No native objects, Wasm build, download, host/device action or further build was
performed after the result. Parent acceptance66 of the original native corpus
remains a separate, unchanged subject.

## Exact trial source and checked behavior

The native verifier first rechecked its 14,024 bindings. Starting from that
byte-verified 84-module native source snapshot, the owned experiment preserved
an original copy and a separate trial copy of every module. The complete source
delta is `attempt-keptbktn/imports.diff`, SHA256
`7c61e8588761a301fdff851e6ad88f07b40b00456bbe8c5ad75ff02c5a52a846`:

```diff
--- original/LakeportSignals/Data.lean
+++ trial/LakeportSignals/Data.lean
@@ -1 +1 @@
-import Std
+import Init
--- original/AppEvidenceFixtures.lean
+++ trial/AppEvidenceFixtures.lean
@@ -7 +6,0 @@
-import Lean
```

These are the only two modified source locations. All proof definitions,
transaction/evaluator code, concrete fixture assertions and expected literals
remain byte-identical. Original/trial manifests independently record all 84
source hashes. The original fixture's sole Lean occurrence was its import;
no executable Lean API use was removed.

All 84 local modules successfully regenerated `.olean` and C coherently in one
fresh task-local library with the stock Lean4.35 compiler. Each invocation uses
`-j1 --root=<trial/sources>` under `/dev/shm/lakeport-pure-compile.lock`.
Stock installed artifacts supply fallback imports; no standard module was rebuilt.
No C-to-object compiler or linker was invoked. Initial available capacity was
27 GiB /dev/shm, 33 GiB workspace disk and approximately 21 GiB RAM.

The existing trial fixture main ran with `lean --run` and emitted exactly the
unchanged 24 PASS lines, SHA256
`999797c53fa0efdd26bcc8bb9ba2ff17d1dc7aa70fe1a8204091bf3ddbf7c38c`.
The accepted Audit.lean and frozen per-name expectations checked all 69 subjects:
41 C=`[propext,Classical.choice,Quot.sound]`, 27 Q=`[propext,Quot.sound]` and empty
for Work.add. No expected observation, axiom allowance or proof definition was
adjusted. This is interpreter/kernel evidence for the scratch subject, not new
compiled-native or compiled-Wasm conformance.

## Structural target imports and actual C initializer calls

The separately constructed target environment contains 737 modules: 84 fresh local
modules and 653 installed stock Init modules. There are zero Std/Lean modules in
that target import header. All 2,696 visible artifact parts are bound: 737 oleans
and 653 each of installed private/server/IR parts. Local generated artifacts are
monolithic. The tooling program imports Lean in its own environment, then creates
a distinct AppMemoFixtures target environment; its own import is not counted as
a target import.

The structural import call explicitly uses trustLevel 0, loadExts=false,
OLeanLevel.private, empty options and no plugins. Registered target initializers
are not enabled or run by this metadata import. Visible artifact parts are
recorded without claiming every part was consumed. This is neither safe
untrusted ingestion/sandboxing, independent kernel replay nor a proof of the
entire execution/FFI closure. Actual compiler elaboration, kernel checking,
interpreter execution and the trusted inspection process retain their ordinary
pinned toolchain assumptions.

A separate scan of the actual 84 emitted C files identifies 84 module initializer
definitions and 298 direct calls inside those bodies. The root main's own
initializer invocation is recorded separately as one additional call. There is
no initialize_Std or initialize_Lean call among the local initializer-body edges.
Data's Std edge becomes an Init edge; the fixture's Lean edge disappears. The
source, C and olean identities and exact initializer line sites are bound, rather
than inferred from source import text alone.

C symbol spelling is not module provenance. Trial output still contains
Std.Format- and Lean.Syntax-named formatting helpers; for example
Lean.Syntax.formatStxAux is defined in installed
`Init/Data/Format/Syntax.lean`. Their names do not by themselves identify a Std
or Lean module initializer. Conversely, the absence of those initializer edges
does not establish every executable symbol, native/Wasm ABI or foreign runtime
obligation.

## Eight generated-C differences

Compared with the accepted native 84-module C snapshot, 76 C files are identical
and 8 differ. `C-differences.json` binds every original/trial C hash, exact unified
diff and source-inspected classification. The complete diffs are in `C-diffs/`.
Unchanged Lean source bodies do not establish equality of these generated programs.

| Module | Initializer/startup change | Ordinary code and generated/private naming changes |
|---|---|---|
| LakeportSignals.Data | Std initializer edge replaced by Init. | Local list/array Repr formatting helpers replace an external Std.Time/TZif-named joinSep specialization; new helper bodies and generated temporary numbering appear. |
| LakeportSignals.Witness | No edge change. | Three RC-decrement ordering changes in Witness.Tree.ofTerm; function names remain stable in those hunks. |
| Lakeport.App.SettleTypes | No edge change. | Repr ObserverState list/fold/joinSep helper bodies are emitted locally instead of referencing a Std.Http/IndexMultiMap-named formatter; generated temporaries shift. |
| ConsumerWitnesses | No edge change. | Option/String Repr and equality providers move from Std.Http-named specializations to AppSlice/ReactiveApp helpers. A local nested Option-equality helper/wrapper and RC-decrement ordering changes appear. |
| SignalConsumers | No edge change. | One pair of decrement statements is reordered in root_trace_empty's initialization function. |
| RowSchema | No edge change. | One pair of decrement statements is reordered in Rows.commandDecode. |
| AppEvidenceFixtures | Lean initializer edge removed; runtime hook changes from lean_initialize to lean_initialize_runtime_module. | List/Option equality and Repr call targets change from Lean MacroScopes/Lsp/Meta/private-Structure providers to RuntimeSmoke/AppSlice/ReactiveApp or Init-resident Lean.Syntax formatting providers. Private-origin names participate in real executable references. |
| AppMemoFixtures | Direct module edges unchanged; same runtime-hook change as the fixture. | IO.println's private Lean.Shell specialization is replaced by emitted local IO.print/println helpers and direct stdout/string-push calls. Equality providers change, and the generated main loop changes spec0→spec1 numbering. |

These classifications distinguish initializer edges, ordinary executable code,
RC scheduling and generated/private naming. None of the 8 files is promoted as
semantically equal merely because part of its diff involves names or numbering.
The unchanged 69 axiom assignments and 24 interpreted observations do not validate
these new C bodies, RC schedules, startup hooks or IO paths on another runtime.

## Preserved tooling failure and exact result

The original `attempt-keptbktn` completed all 84 Lean/C generations, the corpus and
the exact audit. Its inventory helper then failed because loadExts=true requires
enableInitializersExecution first. This is preserved in failure.json and the raw
log; no target source correction was needed or made. Parent authorized a
structural-only repair with loadExts=false and explicit private visibility.
`completion-ftev_0jj` verifies the already generated artifacts and prior outputs,
then runs only that repaired tooling inventory. The successful84-module build,
corpus and axiom checks were not repeated or silently relabeled a clean first
campaign. The original and repaired tooling bytes/diff and initializer flags are
preserved.

`experiments/app-memo-import-trial/RESULT.json` has SHA256
`496ba0d7d5aa056534b6c311fab5f331546f65bf68282b4b3b7de9c68cee73d7`.
Its completion result SHA256 is
`131e98a8863ac4d7ab07d4eeebdae3e5091be3f6a7a2c299df863d7cc0d8c2dd`.
The original build's 90 commands and the completion's one command are recorded;
all Lean invocations use the shared lock and one job. `verify.py` rechecked 7,285
combined receipt/source/C/olean/stock-part/accepted-input/diff bindings and exact
corpus output with zero drift. Accepted pure/native markers remained identical.

The checked scratch source root is
`experiments/app-memo-import-trial/attempt-keptbktn/trial/sources/`.
The matching C/olean library is
`/dev/shm/lakeport-app-memo-import-trial-i6vfqyb0/`.
These are exact experiment subjects for a separately labeled future conformance
experiment, not replacement accepted imports. The recorded commands and exact
source snapshots preserve the build; `finish.py <original-attempt>` and
`verify.py` reproduce/check its structural completion without a new 84-module
build.

## Gates deliberately left open

Adopting a narrowed production revision still requires affected upstream Signals,
App and Memo checkers, semantic mutation campaigns, exact source/artifact
correspondence and independent reacceptance. No existing accepted receipt is
transferred across the two source changes. The parent may separately test Wasm
conformance on this exact unaccepted scratch revision; nothing here builds Wasm
or establishes that existing 653 Init-only Wasm archives implement its C symbols,
ABI, runtime calls or target behavior. Narrowed native execution, full executable
closure, physical publication/UI, HMR, performance/heap bounds and framework
release remain separate gates. No further build was performed after this handoff.
