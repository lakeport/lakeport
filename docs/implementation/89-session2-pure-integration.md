# 89 — Session2 pure integration

Bounded pure implementation under handoff88, ready for parent review after checkpoint preservation. Delivery acceptance remains an explicit modeled `EncodeVerdict`. This report supplies no Wire2, ABI, measured-fit/copy, Wasm/browser, coordinator, memo-substitution or all-platform acceptance.

## Implementation and boundaries

The additive implementation is web-owned in `LakeportWeb.Session2`; accepted App/Core/Signals/producer/CommandBytes/DataCodec/Host/Session1/Raw sources and receipts remain unchanged. `Spec` uses the actual neutral producer, a single common command image, static named decoder, separate input/drain count and aggregate-byte bounds, fixed mode/descriptor and nominal `AppCommit`. Its batch traversal derives from the common image. Actual App mounting calls checked CommandBytes mount and descriptor encoding. Metadata is transient; generic parameter types receive no closed-retained-data guarantee.

Typed preparation preserves actual renderer errors, TextConsistent and Machine invariants. Public order is retired, host epoch, transport sequence, payload, phase, then admission/readiness/decoder/producer and renderer/batch checks. Accepted admin/skipped proposals still commit and require presentation ACK. Observation-only capture bypasses the producer, preserves App domain/commit and remains unconsumed. Readiness refusals never install NoCommit. ACK encodes actual held terms through the common image without selecting input/drain bounds again; corrective empty held batches are included.

Public preflight returns the exact prior before preparation. Post-preparation capacity/resource/fault verdicts are modeled. Actual command failures precede those post-preparation verdicts. No frame encoder or physical capacity/copy operation is implemented.

Consumed causes are the restricted enum denied/noHandler. Concrete App specification uses denied; the legacy wrapper preserves actual Consumer noHandler. ObservationOnly is framework-owned and absent from the producer enum. Failed publication is outer NotDelivered old/zero commands/unconsumed, independently preserving refusal reason. A consumed rejection cannot universally equal `applyHost old false`: frozen applyHost still consumes rejected input. The attempted diagnostic/report is only a transient proof witness.

## Public proof map

The reviewed checkpoint froze232 subjects in `full-audit-subjects-v2.json` and closures in `full-required-audits-v2.json`. Review105 adds21 subjects: the current253-subject inventories are `full-audit-subjects-v3.json` and `full-required-audits-v3.json`. The original232 closures are unchanged; the older two-subject `required-audits.json` remains signature-only history.

| Obligation | Actual exported boundary |
|---|---|
| Complete App reports | `App.public_named_full_report`, `App.public_drain_full_report`, `App.capture_step_live_report`; capture earns mounted admission and retained-route decoding |
| Consumption/readiness | `App.public_named_consumed`, `App.public_drain_unconsumed`, `App.capture_step_consumption`, `step_readiness`; public named/drain admission is derived internally |
| Exact-old failures | `step_rejected_prior`, `step_fault_prior`, `step_preflight_prior`, `actual_noninstalled_stutter` |
| Sequence and original-call metadata | `step_ready_sequence`, `pending_step_sequence`, `step_requestSeq`, `step_epoch` |
| Ordered command/snapshot images | `step_presented_images`, `step_committed_snapshot_original`, `step_public_snapshot_absent`, `runCalls_byteSafe` |
| Original ACK causality | `step_commands_matching_ack_full`, `runCalls_commands_matching_ack_full`: original epoch/seq/generation/cid/awaiting phase, actual held batch and release |
| Actual trace and IDs | `runCalls_projection`, `actual_projection_positions`, `runCalls_commandIds_nodup`; refusals remain indexed exact-old stutters |
| Trusted genesis/App offset | `App.pending_trace_commit_offset`, composed over actual requests/verdicts and actual pending genesis |
| Accepted drain progress | `App.public_drain_progress`, `App.drain_step_administrative`; successful installed drains only |

Helper laws remain labeled by their hypotheses: accepted/rejected decision report images, proposal offset seams, `ack_ordered_images` with supplied Images, and failed prepared publication. Public image/report/trace results discharge their own callers rather than assuming helper conclusions. A synthetic pre-machine boot seed proves initialization modeling, not pre-mount physical DOM. Generic accepted decisions carry arbitrary consumed Bool; sequence advance is not generic consumption equivalence.

## Fresh evidence

- Fresh build: `transition-attempts/20261110T164729847239Z`, all73 ordered modules/fixtures and56 true observations. Parent independently verified17,393 bindings/current sources/artifacts/logs.
- Exact audit: `audits/20261110T170121225542Z`, all232 exact ordered sets and17,728 checked bindings. Distribution:2 empty,6 P,66 PQ,158 PCQ (`P=propext`, `C=Classical.choice`, `Q=Quot.sound`). The private Render helper is mapped with stock `mkPrivateNameCore` and uses the same stock collectAxioms API as builtin printing; this is not an independent kernel implementation.
- Valid232-name theorem-kind/exact-name control compiles cleanly. The dotted-prefix collision changes only the intended theorem to the existing Spec structure and produces exactly its intended kind error. The strict complete-transcript parser has13 frozen negative canaries, including missing/extra axiom, missing/duplicate/reordered subject, truncation and unexpected data. Parent independently checked additional transcript controls.
- Semantic campaign: `campaigns/20261110T171118295919Z`, all13 variants with fresh passing unchanged56-observation derivative controls. Exact source edits, complete73-source generated trees, diffs,22 identical standalone theorem omissions, logs, imported/output artifacts and full observed false-name sets are retained. Required runtime/proof-bearing fields are preserved. Batch-bound omission has one explicit proof-maintenance edit using actual `commonImages_sound`.
- Structural control: `structural-controls/20261110T173309003635Z`, valid denied constructor compiles; observationOnly fails with the single intended type diagnostic. It earns zero semantic credit.

| Semantic variant | Executed false predicates | Unomitted full-proof run |
|---|---:|---|
| Busy becomes consumed NoCommit | 2 | Named proof stops |
| Admin/skipped become NoCommit | 2 | Named proof stop |
| Origin batch bounds omitted, common codec retained | 3 | Named proof stop |
| Capacity reports consumed | 2 | Named proof stops |
| Snapshot mode swapped | 9 | Named proof stop |
| Snapshot image order reversed | 3 | Named proof stop |
| Input/drain class bounds swapped | 13 | Compiles |
| Command error mislabeled capacity | 3 | Compiles |
| Module-epoch check dropped | 1 | Compiles |
| ACK re-prepares producer drain batch | 6 | Named proof stop |
| Reply readiness reuses prior domain | 2 | Named proof stop |
| Consumed cause always denied | 1 | Compiles |
| Consumed cause always noHandler | 3 | Named proof stop |

Proof stops never count as executable kills. Full-proof compilation for four wrong variants also makes the formal scope limit explicit: the finite independent executable discriminators are necessary evidence.

The56 observations are original48 plus separately preregistered count4 and delivery4. They exercise real App/row requests and actual observer/admin/zero-budget skipped work. Count thresholds use adequate512-byte caps. Delivery cases query actual public consumption flags and reply readiness. The legacy differential compares full outcomes, ordered Host.Op lists and ordered CommandId/Bytes across44 typed calls plus three new cause references and two literal decode checks; one malformed raw position remains a shared-decoder reference. Its cap92 position is a fixture-supplied modeled verdict, not Session2 size equivalence. `sameRetained` is a finite projection/Repr guard; actual theorems supply exact-old. `refusalMappings` and `drainClass` remain helper-only. Halted trusted genesis is defensive, not public reachability evidence.

## Preservation, failures and open gates

Accepted87 was preserved before work (`d533a77d4b6c5dc23efa025af8e82de5d9ea56a9d015a9c2bce040eae33593ef`), then accepted91 (`ab015b65e9eb1d3b489e34c770764d96c9e835e47a2f15c2e66b051514ef615b`). The pre-consumed-cause42 snapshot and earlier observer17 snapshot remain historical. Supplied Fable counsel is retained as a parent transcription; original thread retrieval returned thread_not_found. Handoff88 controls its corrections. Consumed-cause counsel/disposition is retained separately in parent evidence.

All work uses pinned stock Lean4.35, `-j1`, serialized by `/dev/shm/lakeport-pure-compile.lock`. Explicit canonical module/part selection avoids campaign libraries; source/artifact/seed-replacement relationships and missing suffixes are checked. Continuations rebuild dependency-invalidated proof modules and retain reused-prefix provenance; they are not called fresh whole rebuilds.

Failed proof elaborations, import/header/setup attempts, audit163513, seed-overlay audit165330, lexical inventoryv1, campaign170816 output-directory failure and earlier finisher setup/receipt revisions remain preserved and excluded from positive gates. No source contained sorry/new axioms/unsafe/partial/native_decide/implemented_by. No upstream source or accepted checker was edited.

Future work remains Wire2 packing/frame/Entry2 laws, measured dual-buffer preflight/copy/install and clearing both outputs, actual target runtime/stack/heap/client conformance, browser recovery, coordinator token/epoch/grant/descriptor mapping, memo substitution, reload offset across replacement and native/platform delivery. Image aggregate bounds are not Supervisor per-command grant bounds. A descriptor certifies schema configuration, not registry identity or authority. Deterministically unencodable queued work may remain parked; no unconditional host fairness/progress is claimed. No min92 policy or target-runtime receipt transfers into this milestone.

The historical reviewed owner receipt is `packages/lakeport-web/session2-pure/final-receipt.json`, SHA256 `a93d8ced09dd40b266e6de011af49e5294f03c5bcc34828ba5d45a82ca4a94bd`, with28,095 independently rehashed bindings. Its predecessor6a8375… is preserved in history; `final-receipt-revision.json` records the receipt-only checker-artifact binding correction. The original status pointer was preserved before replacement; current status now identifies the review105 successor below. The immutable owner checkpoint is preserved under `packages/lakeport-web/session2-pure/preserved/pure-final-20261110-v2/`; its manifest and archive-verification record identify exact regular-file members and archive digest. External pinned toolchain/dependencies remain hash-bound, rather than archived wholesale. Independent review105 requested the four additive repairs below; no Milestone A promotion is implied.


## Review105 additive formal-coverage repair

Independent review105 requested changes before promotion: no demonstrated executable defect, but four formal boundaries were insufficient. The reviewed v2 archive and receipt remain frozen. `review105-repair/review105-preservation-manifest.json` binds review sources/artifacts/report without duplicating the large review archive. The first focused repair checkpoint is `review105-repair/focused-checkpoint.json` (SHA256 `5711fe34db8069c0170d8ef65f089f4a65b0a385458585e2451a3d8770fa35bf`); all original73 source hashes are unchanged.

Four additive modules compile: `Review105Failure` earns deterministic command classification from successful actual renderer preparation and failed actual batch encoding, with named/drain/routed public lifts respecting earlier gates and preflight; `Review105Bounds` ties accepted producer decisions to actual installed held Terms and their ordered common images, bounded by literal input/drain profile fields independently of snapshot mode; `Review105Epoch` earns concrete LPDT module-epoch admission and gated wrong-epoch rejection; `Review105Legacy` fixes both constructor conversions and proves actual legacy decision/prepared/public named outcome preservation. The legacy result is bounded outcome correspondence, not general Session1 state equivalence. ACK continues to use held common images without originating bounds. Earlier full-proof survival remains historical; fresh sensitivity results are recorded below.

Fresh successor evidence: all77 modules/fixtures compile and all unchanged56 observations pass (`transition-attempts/20261110T180837701145Z`). The exact253 ordered theorem names/closures pass (`audits/20261110T181118926475Z`), including elaborated theorem-kind/name and opposite dotted-collision controls. Distribution:6 empty,6 propext,67 propext/Quot.sound,174 propext/Classical.choice/Quot.sound. The first copied audit summary retained232 despite253 actual records; that metadata error is preserved, corrected baseline181045 and exact audit181118 report253.

The targeted sensitivity campaign (`review105-sensitivity/20261110T181141356664Z`) first compiles an unchanged70-production-module control. It then applies four exact previously surviving source edits, with no theorem omissions or proof maintenance. Each first diagnostic lies inside the intended new theorem:

| Exact source variant | First intended subject and position | Diagnostic scope |
|---|---|---|
| input/drain fields swapped | `input_origin_bound`65:4 | Type mismatch against literal input field |
| command error mislabeled capacity | `accepted_command_failure`26:6 | rfl failure: capacity/command constructors differ |
| module-epoch comparison removed | `App.decodeNamed_success_epoch`14:6 | Tactic-level change-pattern failure after guard removal |
| noHandler mapped to denied | `noHandler_conversion`8:0 | Not a definitional equality |

These are fresh full-proof sensitivity stops, not fresh semantic execution kills. The original13 matched semantic runs/56 literals,22 derivative omissions and old four-surviving full-proof histories remain unchanged and explicitly inherited through exact source/receipt bindings. The earlier structural constructor control retains zero semantic credit. No new runtime or physical-capacity claim follows.

The coherent successor receipt is `review105-repair/final-receipt.json`, SHA256 `032e08ebf1986a066fa3dbb93136900127afe560e6fed091cca34dd080162f41`, with34,373 rehashed current/retained bindings. It includes exact generated sensitivity sources/diffs, first diagnostic positions, logs/artifacts, fresh build/audit evidence and historical receipt/review bindings. Immutable preservation is a delta over reviewed owner v2 at `preserved/review105-repair-v1/`; its manifest/archive-verification record supplies exact members and digest without duplicating the large prior archives. External toolchain/dependencies and original review artifacts remain retained and hash-bound. Current status is complete pending parent review, not accepted. Original failed elaboration attempts remain retained; executable bodies, old literals and resource budgets are unchanged.
