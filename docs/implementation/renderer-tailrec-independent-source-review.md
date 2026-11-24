# Independent Source-Only Review: Queued Renderer Tail-Recursion Repair

- **Review Mode:** Independent, source-only / lightweight Python verification (ZERO Lean, C, `emcc`, Node/Wasm, browser, GUI, device, or remote execution; ZERO compiler locks; ZERO full-archive `nm` scans; ZERO `/dev/shm` usage).
- **Repository Baseline:** `HEAD = 9c7d690ba2649f7272763e12f99267023d8ceecf` (worktree branch `t3/review-renderer-tailrec-repair`, checkout `.lean`/C/script sources untouched).
- **Read-Only Subject:** `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-prep-20261123/renderer_tailrec_repair.patch` (1,426 lines; unmodified).
- **Date:** 2026-11-23.

---

## 1. Verdict & Status Separation

| Category | Status | Scope / Meaning |
| --- | --- | --- |
| **Confirmed Source Findings** | **7 bounded findings (1 P0, 3 P1, 3 P2)** | Directly verified from the unapplied patch, committed Lean/Python sources, retained baseline C/receipt artifacts, and lightweight Python differential models. |
| **Source Approval** | **BLOCKED (Conditional on P0 Fix #1; P1 Fixes #2–#4 strongly recommended before compiled wave)** | The explicit-workstack zipper algorithms, well-founded measure decreases, public/private theorem signature preservation, and `CompleteDiff.lean` zero-diff are sound at source level, **but the queued patch contains a confirmed P0 compile blocker** (`trimCheckedIndexedRef` calling well-founded `allAbsentIndexed`, breaking kernel `rfl` in `witness_tailrec_trim_allAbsent_branching`). |
| **Proposed Policy** | **Actionable guardrails** | Fix P0 + P1 harness/runner defects via companion patch before spending compiler-wave time; enforce linked Wasm stack/symbol inspection and explicit proof-audit scope expansion. |
| **Compiled / Proof / Runtime / SDK / Browser Gates** | **ALL UNRUN** | Zero Lean 4.35.0 compilation, zero C codegen/erasure verification, zero 6-kernel NDJSON replay, zero 84/221 closure rebuild, zero native/1 MiB Wasm execution, and zero consumer/browser reacceptance have been executed for this patch. **Source approval never substitutes for compiled proof replay or real 1 MiB Wasm execution.** |

---

## 2. SHA-256 Provenance Binding

All baseline artifacts and the author's queued patch were inspected read-only and verified unchanged. Scratch reconstructions and the optional companion fix patch live strictly under owned disk scratch `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-review-20261123/`.

| Artifact | Role | SHA-256 |
| --- | --- | --- |
| `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-prep-20261123/renderer_tailrec_repair.patch` | Author's unapplied patch (read-only, untouched, 1,426 lines) | `ead4b8fe3dd7715bddf6263f3882891b0b9e6dd982024a76ca354966d24923a8` |
| `packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean` (committed `9c7d690b`) | Baseline source | `ba952ea4f786f513f2f6f5d49a2a9fe842e4e079fba9a2f1498c7cf980bcf36d` |
| `packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean` (committed `9c7d690b`) | Baseline & patched source (intentional 0 diff) | `6cb3940bc78974af42a8fc785804f9d6010e25bd00b72372ecec43ce987e173a` |
| `packages/lakeport-host/tests/FastInitialRegression.lean` (committed `9c7d690b`) | Baseline source | `8aaa762f63118ccaddd74229b0be1e1fccb153fa03bd0890960a2e142d05f6eb` |
| Reconstructed patched `BaseIndex.lean` (1,255 lines, scratch) | Author patch applied | `3b587abb65f9cd6763b628801d1e7e5121d967d4da6f4c1173e39738fdf6cb8f` |
| Reconstructed patched `FastInitialRegression.lean` (908 lines, scratch) | Author patch applied | `798656acfec3d29ce212d588a39373b5bcc08f954bc5a5b3f60290328fc51d7b` |
| Reconstructed patched `RendererTailRecStress.lean` (531 lines, scratch) | Author patch applied | `827e97ddcd35331e925c5443fb864760a08a8edb6981d0071314bed82e608752` |
| `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/receipt.json` | Historical baseline 221-module closure receipt (read-only) | `7c1c9858ac3733be7618f75ea1ada8f9a3fd211770c0c1638cf3778d395d32cd` |
| `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-review-20261123/renderer_tailrec_review_fixes.patch` | **Separate companion fix patch** (180 lines, verified `patch --dry-run` on top of author patch) | `ec2c566b1380528f862af76b880d69808721048841eccc7fe8e3e21346ad6b5c` |
| Post-companion `BaseIndex.lean` (scratch) | Author patch + companion fix | `ba011905be692ed79326e7a0718f350d38a29faf1d196c282fc868229aa07c63` |
| Post-companion `RendererTailRecStress.lean` (scratch) | Author patch + companion fix | `ad7321884c3aa3dd933891b93dbf64be1a28bcd3619b86875a08f75cb5dd9004` |

---

## 3. Prioritized Bounded Findings (7 Main Findings)

### Finding 1 [P0 — CONFIRMED COMPILE BLOCKER & ORACLE CONTAMINATION]: `trimCheckedIndexedRef` calls well-founded `allAbsentIndexed` instead of structural `allAbsentIndexedRef`, breaking kernel `rfl` in `witness_tailrec_trim_allAbsent_branching`

- **Status:** Confirmed source finding (Challenges 2 & 3).
- **Locations:**
  - Author patch lines 124–131 → patched `BaseIndex.lean:586–595` (`trimCheckedIndexedRef` `else` branch calls `allAbsentIndexed newIdx kids && rRest.2`), plus `trimCheckedLoop_eq` (`BaseIndex.lean:687, 702, 718, 732`) and `trimCheckedIndexed_snd` (`BaseIndex.lean:800`).
  - Author patch lines 795–806 → patched `FastInitialRegression.lean:473–484` (`witness_tailrec_trim_allAbsent_branching`).
- **Concrete smallest counterexample:**
  Consider the witness already included in the patch at `FastInitialRegression.lean:473–484`:
  - `okIdx = indexForest wBranchUpdateTarget` omits leaf `n3`; `badIdx = indexForest wBranchBrokenTarget` omits container `n1` whose children are `[n2, n3]`.
  - Line 481 proves `trimCheckedIndexed okIdx wBranchTree = (wBranchTrimOkExpected, true)` via `rewrite [trimCheckedIndexed_eq_ref]; rfl`.
  - Line 482 proves `trimCheckedIndexed badIdx wBranchTree = (wBranchTrimBrokenExpected, false)` via `rewrite [trimCheckedIndexed_eq_ref]; rfl`.
  - Both goals enter `trimCheckedIndexedRef`'s `else` branch and reduce to a term containing `allAbsentIndexed okIdx .nil` (goal 1) and `allAbsentIndexed badIdx (.node (n2, ...) .nil (.node (n3, ...) .nil .nil))` (goal 2).
  - Because `allAbsentIndexed` unfolds to `allAbsentLoop`, which is defined by well-founded recursion (`termination_by` + `omega`), `WellFounded.fix` is opaque to Lean 4.35.0 kernel definitional reduction (`rfl`). Notice that lines 483–484 immediately below had to rewrite `[allAbsentIndexed_eq_ref]` before `rfl` for this exact reason. Thus goals 1 and 2 will fail to typecheck at Lean compile time.
  - Independently of the compile error, a reference specification (`trimCheckedIndexedRef`) must not call the optimized well-founded implementation (`allAbsentIndexed`); it must depend only on the pure structural spec (`allAbsentIndexedRef`).
- **Repair (included in companion patch `ec2c566b...`):**
  1. Change `BaseIndex.lean:594` from `allAbsentIndexed newIdx kids && rRest.2` to `allAbsentIndexedRef newIdx kids && rRest.2`.
  2. Update the `change` target terms in `trimCheckedLoop_eq` (`BaseIndex.lean:687, 702, 718, 732`), deriving `have haRef : allAbsentIndexedRef newIdx kids = true/false := by rw [← allAbsentIndexed_eq_ref]; exact ha` in the `hc = false` arms (`BaseIndex.lean:707–735`).
  3. Rewrite `allAbsentIndexed_eq_ref` at `trimCheckedIndexed_snd` (`BaseIndex.lean:800`): `allAbsentIndexed_sound newIdx kids new hIdx (by rw [allAbsentIndexed_eq_ref]; exact h.1)`.
- **Acceptance criteria:** `BaseIndex.lean` and `FastInitialRegression.lean` compile cleanly under pinned Lean 4.35.0 `-j1`, `trimCheckedIndexedRef` contains zero calls to any `*Loop` or well-founded helper, and all 4 goals of `witness_tailrec_trim_allAbsent_branching` close with standard axioms only.

---

### Finding 2 [P1 — CONFIRMED HARNESS SEMANTIC BUGS]: `RendererTailRecStress.lean` Mode 2 `drop-tail-deep` constructs an incompatible kind-changing target and only drops 5 nodes; Mode 3 `newMix` mutates `capacity`

- **Status:** Confirmed source finding (Challenge 5).
- **Locations:**
  - Author patch lines 1220–1235 → patched `RendererTailRecStress.lean:325–340` (`runMode2DeepStress`).
  - Author patch line 1247 → patched `RendererTailRecStress.lean:352` (`runMode3BranchStress`, `newMix`).
- **Concrete smallest counterexample (`depth = 6`):**
  1. `old := mkDeepChainState 6 "leaf-old" 0` constructs container nodes `0..5` with `props = .element { enabled := true }` and leaf `6` with `props = .text "leaf-old"`.
  2. `dropDepth := 6 - 5 = 1`, and `newDropTail := mkDeepChainState 1 "leaf-trimmed" 0 (some 8)` constructs container node `0` and **text leaf `1`** (`.text "leaf-trimmed"`).
  3. Node `1` changed kind from `.element` (in `old`) to `.text` (in `newDropTail`), violating `Compatible old newDropTail`. Because `propsDiff` (`Setters.lean:8–12`) returns `[]` on `(.element _, .text _)`, `Complete.emit` returns `.ok [.remove 2]` without error, and `runBatch old [.remove 2]` leaves node `1` as `.element { enabled := true }` `≠ newDropTail`!
  4. Moreover, `runMode2DeepStress` never asserts `ops.length` or `stateEq`, and `dropDepth = depth - 5` only removes 5 nodes (`depth-4..depth`) — so at `depth = 5000`, `allAbsentIndexed` only traverses depth 4 instead of deep recursion!
  5. Separately, in `runMode3BranchStress` (`RendererTailRecStress.lean:352`), `newMix` sets `capacity := cap + g * 2` while `old.capacity = cap`, breaking `Compatible old newMix` (`old.capacity = new.capacity`).
- **Repair (included in companion patch `ec2c566b...`):**
  - Add `mkDeepContainerPrefixState (keepCount : Nat) (nextId : Nat)` producing container nodes `0..keepCount-1` with `.nil` children (preserving `.element` kind on every kept node), set `keepDepth := if depth > 1 then depth / 2 else 0` so `allAbsentIndexed` is genuinely stressed at depth `depth / 2` (`2500` at `depth = 5000`), and assert expected `ops.length` for every Mode 2 sub-case (`0`, `1`, `editCnt + 1`, `1`).
  - Set `newMix`'s capacity to `cap` (`cap = oldNext * 2 + 1000` already accommodates `mixNext`).
- **Acceptance criteria:** Mode 2 `drop-tail-deep` satisfies `Compatible old newDropTail`, `runBatch old ops == .ok newDropTail` (spot-checked on small depth), `ops.length == 1`, and `allAbsentIndexed` traverses `depth / 2` nodes; Mode 3 `newMix` satisfies `old.capacity == newMix.capacity`.

---

### Finding 3 [P1 — CONFIRMED BENCHMARK METHODOLOGY REGRESSION]: Mode 0 `runCompareOne` drops Gate 4 anti-DCE/hoisting guards and raw sample output; Mode 5 times tree/index construction inside helper buckets

- **Status:** Confirmed source finding (Challenge 5).
- **Locations:**
  - Author patch lines 1059–1063, 1088–1121 → patched `RendererTailRecStress.lean:164–168` (`timeNs`), `193–226` (`runCompareOne`).
  - Author patch lines 1365–1370 → patched `RendererTailRecStress.lean:471–475` (`runMode5BaseIndexFlat`).
- **Technical detail:**
  - Baseline Gate 4 (`bench/RendererBenchStress.lean`) guarded pure timing loops with `@[noinline]` evaluators (`evalNewCount`/`evalOldCount`), mutable `IO.Ref` input/accumulator sinks, a printed checksum, and raw per-sample timings.
  - In patched `RendererTailRecStress.lean:213–222`, `runCompareOne` executes loop-invariant pure calls inside `for _ in [0:warmup]` (`let _ := ...`) and `for _ in [0:samples]` (`let (tp, _) ← timeNs fun () => ...`) and discards the result without any `@[noinline]` barrier or `IO.Ref` sink. Under Lean LCNF inlining + DCE or C/Emscripten `-O2`/`-O3`, the pure expressions can be hoisted out of the loop or eliminated entirely, producing meaningless or artificially skewed `prior_med_us` vs `opt_med_us` comparisons.
  - Additionally, in Mode 5 (`RendererTailRecStress.lean:472–474`), `tTrim` includes `indexForest rNew.forest`, `tAbs` includes `indexForest rNew.forest` and `mkLeafForestArr (mkTextItems ...)`, and `tLeaf` includes `mkTextItems ... .toList`, whereas `tUpd` hoists `idxNew` outside `timeNs`. The reported `trim_us`, `abs_us`, and `leaf_us` therefore mix setup cost into helper timings.
- **Repair:** Mode 0 `@[noinline]` + `IO.Ref` + checksum + raw sample reporting is included in companion patch `ec2c566b...`. Mode 5 setup hoisting (`idxRNew`, `absTarget`, `leafInput` bound before `timeNs`) is a clean 3-line follow-up if Mode 5 micro-timings are cited in reports.
- **Acceptance criteria:** Mode 0 prints nonzero checksum + raw sample arrays (`prior_us=[...]`, `opt_us=[...]`) and calls `@[noinline]` wrappers fed from an `IO.Ref`; compiled C shows non-elided calls inside the timed loop.

---

### Finding 4 [P1 — CONFIRMED RUNNER ISOLATION & PROVENANCE GAPS]: `run-renderer-tailrec-stress.py` mutates shared `emCacheSource`, reports `one_mib_wasm_stack` from CLI flags without binary/symbol inspection, and omits key provenance hashes

- **Status:** Confirmed source finding + proposed policy (Challenge 6).
- **Locations:** `tools/benchmarks/run-renderer-tailrec-stress.py`:
  - Line 455: `env["EM_CACHE"] = str(cfg["emCacheSource"])` points Emscripten directly at the shared cache rather than copying into `out_dir / "em-cache"` (compare `build_closure_221.py:91–94`, which isolates `EM_CACHE` per task dir). Concurrent or later runs risk cache mutation/lock contention.
  - Line 532: `"one_mib_wasm_stack": not args.skip_wasm and args.stack_size == 1048576` echoes the CLI flag without inspecting the emitted `tailrec_stress_wasm.wasm` / `tailrec_stress_wasm.mjs` stack global or `tailrec_stress_wasm.mjs.symbols` (even though `--emit-symbol-map` is already passed at line 309!). It neither verifies that the linked Wasm binary actually has a 1 MiB stack nor confirms that patched symbols (`updatePropsLoop`, `trimCheckedLoop`, `allAbsentLoop`, `ofLeafListRevAux`, `collectSiblingsRev`, `rebuildSiblings`) survived `-Wl,--gc-sections`.
  - Lines 134–176 & 528–541: `validate_closure` verifies the 221 closure sources/oleans/archives/receipt tools, **but does not record or hash-bind** `closure/Lower.lean`, `cli_olean_dir` (`WasmNatLit`), `toolchain_config`, `webrt` archives (`libInit.a`, `libleanrt.a`, `libuv.a`, `cflags.txt`), `stdArchive`, or the compiled output binaries (`tailrec_stress_native`, `tailrec_stress_wasm.wasm`, `tailrec_stress_wasm.mjs.symbols`).
  - Line 130 (`run_completed`): checks only that `expected_marker(label)` appears once in `stdout`; it does not assert the expected count of `STRESS_*` / `COMPARE` lines per mode. Also note that `tools/proof-audit/audit.py:420–421` sets native `RLIMIT_STACK = 64 MiB`, so `native:*` PASS is **not** evidence of 1 MiB stack safety.
- **Proposed policy / acceptance criteria:**
  1. Copy `cfg["emCacheSource"]` into `out_dir / "em-cache"` and set `env["EM_CACHE"] = str(out_dir / "em-cache")`.
  2. Parse `tailrec_stress_wasm.mjs.symbols` (recording presence of all 6 patched `BaseIndex` symbols) and verify the Wasm stack-size constant/global in `tailrec_stress_wasm.mjs`/`.wasm` before setting `one_mib_wasm_stack = true`.
  3. Record SHA-256 digests of `Lower.lean`, `webrt` libs + `cflags.txt`, `stdArchive`, `cli_olean_dir` oleans, `tailrec_stress_native`, `tailrec_stress_wasm.wasm`, and `tailrec_stress_wasm.mjs.symbols` in `tailrec-stress-results.json`.
  4. Validate expected per-mode `STRESS_*` / `COMPARE` line counts in `run_completed`.

---

### Finding 5 [P2 — CONFIRMED DYNAMIC PARITY COVERAGE GAPS]: Direct `allAbsentIndexed` parity tests short-circuit on node 0 in 6 of 7 calls, and `FastInitialRegression.lean` lacks deep/branching end-to-end `Complete.emit` parity

- **Status:** Confirmed source finding (Challenges 2 & 5).
- **Locations:**
  - Author patch lines 832–885 → patched `FastInitialRegression.lean:674, 683, 684, 702` (`checkHelperParity`).
  - Author patch lines 1073–1137 → patched `RendererTailRecStress.lean:178–192, 234–245` (`checkDirectHelperParity`).
- **Concrete detail:**
  - In `FastInitialRegression.lean` (`tailrec-flat-500`, `tailrec-deep-200`, `tailrec-branch-3level`) and in **all three** `RendererTailRecStress.lean` Mode 0 calls (`helper-flat-500`, `helper-deep-200`, `helper-branch-4x4x4`), the root node (`id = 0`) of `oldF` is present in `newIdx`. Consequently, `allAbsentIndexed newIdx oldF` returns `false` on the very first node without pushing `kids` or advancing to `rest`.
  - Only `tailrec-deep-200-broken` traverses before returning `false`; **zero** direct parity calls test `allAbsentIndexed newIdx f == allAbsentIndexedRef newIdx f == true` on a non-trivial deep or branching forest (Mode 5 only tests flat `n / 10` without comparing against `allAbsentIndexedRef`).
  - End-to-end `Complete.emit` `>4` parity IS covered on flat containers (`FastInitialRegression.lean` Sections 3 & 4d, `RendererTailRecStress.lean` Mode 0 `n = 100..1000` and Mode 4), but `FastInitialRegression.lean` does not run end-to-end `Complete.emit` parity against `emitReference` on deep chains or 3-level branching trees with `>4` edits.
- **Acceptance criteria:** Add at least one deep and one branching disjoint-index forest to `checkHelperParity` / `checkDirectHelperParity` (asserting `allAbsentIndexed == true`), plus one small deep (`depth = 20`) and one branching (`3×3×3`) `>4`-edit end-to-end `Complete.emit` vs `emitReference` parity check in `FastInitialRegression.lean`.

---

### Finding 6 [P2 — CONFIRMED ARCHITECTURAL BOUNDARY & UNVERIFIED CODEGEN / RC RISKS]: `O(1)` C-stack applies strictly to the 5 patched helpers — remaining `BaseIndex`/`FastPlacement`/`Operations` traversals, RC destruction, and C codegen remain bounded/unverified

- **Status:** Confirmed source & baseline-C finding (Challenges 1, 4 & 6).
- **Locations:**
  - Baseline retained C: `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/c/LakeportHost.Renderer.Diff.BaseIndex.c`, `LakeportHost.Renderer.FastPlacement.c`, `LakeportHost.Renderer.CompleteDiff.c`, `LakeportHost.Renderer.Operations.c`.
  - Patched `BaseIndex.lean:466–468` (`forestWeight`), `480–495` (`allAbsentLoop`), `615–645` (`trimCheckedLoop`), `922–931` (`ofLeafListRevAux`), `954–970` (`collectSiblingsRev`/`rebuildSiblings`), `1034–1060` (`updatePropsLoop`).
- **Verified architectural facts from baseline C audit:**
  1. **Remaining `O(depth)` C-stack helpers in `BaseIndex.lean` (7 functions) & `FastPlacement.lean` (3 functions):** Static audit of retained baseline `BaseIndex.c` confirms that `labelsRev`, `forestEq`, `indexForestAcc`, `indexForestCountAcc`, `indexAndLabelsAcc`, `checkSerialsAndLegal`, and `removeAbsentRev` compile to hybrid loops (`goto _start` on `rest`, **direct non-tail C recursion on `kids`**). Likewise `FastPlacement.c` (`skeletonEq`, `indexSiblings`, `planChildren`) recurses on `kids` (`O(depth)` C stack), and `Std.DTreeMap.Internal.Impl.insert` recurses `O(log N)` on tree height. Therefore:
     - On **flat sibling chains** (`depth ≤ 2`, `n = 10k..50k`), these untouched helpers use `O(1)` C stack via `goto _start` on `rest` — which is why patching `updatePropsIndexed`/`trimCheckedIndexed`/`allAbsentIndexed`/`ofLeafList`/`concatSiblings` specifically unblocks flat `n = 10000` `text-edit-10pct`!
     - On **deep chains** (`depth = 5000`), `Complete.emit` STILL calls `indexForestCount` / `indexAndLabels` / `forestEq` / `skeletonEq` with `O(depth)` C stack — so **deep chains do NOT get an all-depth `O(1)` C-stack guarantee from this patch** (Mode 2 `depth = 5000` must be empirically measured under 1 MiB Wasm stack; baseline Gate 4 passed `depth = 5000` only because those small frames fit within 1 MiB).
  2. **Unowned `Operations.c` recursion:** `changeProps`, `detach`, `insertBelow`, `insertSibling`, `rootIds`, `append`, and `prune` remain non-tail recursive in C on `rest` and/or `kids`. Workloads invoking `placeFast` moves (`head-to-tail`, `del+prepend-10pct`) or `runBatch` fallback at `n ≥ 25000` can still trap in `Operations.c` even after this patch.
  3. **Confirmed baseline double-traversal in `CompleteDiff.c` (lines 1331–1347 & 1427–1447):** When `fresh ≠ [] ∧ setOps.length > 4` and all guards hold, `emitFastCore` eagerly constructs `afterCreate` via `ofLeafList` + `concatSiblings` (lines 1431–1433), immediately discards `afterCreate` (`lean_dec_ref_known`, line 1332), runs `updatePropsIndexed`, and calls `ofLeafList` + `concatSiblings` a **second time** (lines 1339–1341). Not introduced by the patch (`CompleteDiff.lean` has 0 diff), but relevant to heap/latency budgeting on mixed workloads.
  4. **Logical well-founded termination ≠ C/Wasm stack safety (UNRUN):**
     - `termination_by` + `decreasing_by` proves logical totality, not C tail-call codegen. In the compiled wave, generated `BaseIndex.c` MUST be audited to verify: (a) `goto _start;` with **0 direct self-calls** in `allAbsentLoop`, `trimCheckedLoop`, `updatePropsLoop`, `ofLeafListRevAux`, `collectSiblingsRev`, `rebuildSiblings`; (b) **0 runtime references** to `forestWeight`, `forestListWeight`, `trimMeasure`, `updateMeasure`, or `sizeOf` (note: if `forestWeight` ever failed to erase, it is doubly non-tail recursive!).
     - **Heap-frame & RC destruction risk:** On a flat `n = 50,000` chain, `updatePropsLoop` pushes one `.doneKids` frame (`UpdateFrame` ctor + `List.cons`) per node (~100k heap allocations) and then unwinds. Similarly `ofLeafList` allocates a reversed temp list, and `concatSiblings` allocates `(a, kids)` + `List.cons` per top-level sibling. When those 50k-element `HostForest` / `List` chains are freed via `lean_dec` / `lean_del_object` in `libleanrt.a` under Emscripten `-sSTACK_SIZE=1048576`, RC teardown recursion (if not iterative for `HostForest` / `List` in `lean_dec_ref_cold`) must be empirically verified not to overflow the 1 MiB Wasm stack.

---

### Finding 7 [P2 — CONFIRMED PROOF-AUDIT BUNDLE SCOPE]: `tools/proof-audit/audit.py` rejects `--bundle renderer_indexed_base_diff`, and `renderer_fast_placement` omits `BaseIndex`, `Correctness`, and `FastInitialRegression`

- **Status:** Confirmed source finding + proposed policy (Challenge 7).
- **Locations:**
  - `tools/proof-audit/audit.py:69`: `SUPPORTED_BUNDLES = ("scheduler", "renderer_fast_placement")` (any `--bundle renderer_indexed_base_diff` fails argument parsing).
  - `tools/proof-audit/audit.py:1516–1585`: `renderer_fast_placement` hardcodes only 4 modules (`FastPlacement`, `FastPlacementProof`, `Placement`, `CompleteDiff`) and 48 `FastPlacementRegression` axiom subjects. It completely omits `BaseIndex.lean`, `Correctness.lean`, `FastInitialRegression.lean` (62 unique `#print axioms` subjects after the patch), and `RendererTailRecStress.lean`.
- **Proposed policy / acceptance criteria:** Do **not** assume `--bundle renderer_fast_placement` covers the repaired `BaseIndex.lean` proofs. In the compiled wave, either (a) run an updated standalone 6-kernel delta replay script (modeled on baseline `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/run_renderer_proof_delta.py` updated for the new `BaseIndex.lean` decl count, 62 `FastInitialRegression` + 48 `FastPlacementRegression` axiom subjects, and `RendererTailRecStress`), or (b) explicitly extend `audit.py` with a deliberately scoped renderer bundle covering `BaseIndex`, `FastPlacement`, `FastPlacementProof`, `Placement`, `CompleteDiff`, `Correctness`, `FastInitialRegression`, and `FastPlacementRegression`.

---

## 4. Challenge-by-Challenge Audit Summary (Challenges 1–7)

| Challenge | Verdict | Verified Source Evidence |
| --- | --- | --- |
| **1. Zipper traversal, order, lookup count, malformed/fail-closed semantics** | **PASS (source-level)** | Modeled `allAbsentLoop`, `trimCheckedLoop`, `updatePropsLoop`, `ofLeafList`, `concatSiblings` in Python against `*Ref` specs across **3,000 randomized trials** (flat, deep, branching, empty `kids`/`rest`, duplicate IDs, broken `KeptClosed`, missing targets) → **0 mismatches**. Verified exact **1 `TreeMap` lookup per node** in `updatePropsLoop`, exact first-lookup duplicate preservation, and strict termination-measure decrease on every loop edge. |
| **2. Unconditional reference/equality lemmas & theorem preservation** | **FAIL → BLOCKED ON P0 FINDING #1** | All **56 public (+1 private) `BaseIndex.lean`** and **17 `FastInitialRegression.lean`** original theorem signatures are preserved byte-for-byte (0 missing, 0 renamed/weakened). `CompleteDiff.lean` has 0 diff (`ofLeafList [] = .nil` stays definitional for line 1237). `emitReference` and `initialReference` remain independent unoptimized oracles. **However**, `trimCheckedIndexedRef` calls well-founded `allAbsentIndexed` instead of `allAbsentIndexedRef` (Finding #1). |
| **3. Kernel `rfl` rewrites & zero forbidden tokens** | **FAIL → BLOCKED ON P0 FINDING #1** | Zero forbidden tokens (`sorry`, `admit`, `axiom `, `unsafe`, `implemented_by`, `extern`, `partial`, `native_decide`, `dbg_trace`) across all 3 patched Lean files. The 6 rewritten `FastInitialRegression.lean` witnesses preserve exact original theorem statements (via `emit_eq_unoptimized`/`emitFastCore_{fst,snd}` + `rfl` on the unoptimized RHS; note `witness_malformed_broken_keptClosed` asserts equality to `initialReference`, while `.error .missingTarget` is asserted by `witness_gt4_guard_refusal_keptClosed_false`). **However**, new `witness_tailrec_trim_allAbsent_branching` fails kernel `rfl` on goals 1–2 due to Finding #1. |
| **4. C codegen, measure erasure, RC teardown, non-tail siblings** | **UNRUN (static risks documented in Finding #6)** | Baseline C audit confirmed 7 untouched `BaseIndex.c` helpers + 3 `FastPlacement.c` helpers are hybrid (`goto _start` on `rest`, `O(depth)` C recursion on `kids`), unowned `Operations.c` is recursive, and `CompleteDiff.c` runs `ofLeafList`+`concatSiblings` twice on `fresh ≠ [] ∧ setOps > 4`. Compiled C `goto _start`, measure erasure, and Wasm RC teardown remain **UNRUN**. |
| **5. Stress harness builders, workloads & Mode 0 methodology** | **FAIL → P1 FINDINGS #2 & #3 (+ P2 #5)** | All `RendererTailRecStress.lean` tree builders (`mkLeafForestArr` via `Array.foldr`, `mkTextItems`, `mkDeepChainForest`, `mkBranch3Forest`) are `O(1)` C-stack (unlike `FastInitialRegression.lean`'s `buildSiblings` which uses `List.foldr`, safe only for its `≤ 20`-node inputs). Confirmed semantic bugs in Mode 2 `drop-tail-deep` and Mode 3 `newMix` capacity (Finding #2), anti-DCE regression in Mode 0 (Finding #3), and `allAbsentIndexed` short-circuiting parity gap (Finding #5). |
| **6. Runner safety, provenance & Wasm stack claims** | **PARTIAL → P1 FINDING #4** | `python3 tools/benchmarks/test_renderer_tailrec_runner.py` passed 4/4 unit tests; `--dry-run` produced clean JSON without side effects. Disk-only `/dev/shm` refusal, `-j1`/`EMCC_CORES=1`/`LEAN_NUM_THREADS=1`, nonblocking flock, and `runner_safety.py` admission are properly wired. Confirmed gaps: shared `EM_CACHE`, unverified `one_mib_wasm_stack`/symbol map, unbound `Lower.lean`/`webrt`/binaries (Finding #4). |
| **7. Dirty closure & compiled-wave gate design** | **VERIFIED CLOSURE (84/221); BUNDLE GAP (Finding #7)** | Recomputed reverse-dependency closure from baseline `closure/receipt.json`: **exactly 84/221 dirty modules** (starting at `LakeportHost.Renderer.Diff.BaseIndex`), **137/221 unchanged reusable modules**. Confirmed `audit.py` bundle limitation (Finding #7). |

---

## 5. Smallest Serialized Compiled-Wave Acceptance Plan (ALL UNRUN)

Execute sequentially in a single exclusive compiler wave (after active waves complete, under nonblocking compile lock, `-j1`, `LEAN_NUM_THREADS=1`, `EMCC_CORES=1`, disk-only `TMPDIR` under `/home/ubuntu/.cache/lakeport/tasks/<new-task-dir>`, isolated `EM_CACHE` copy, never touching `/dev/shm` or earlier receipts):

1. **Apply author patch + companion repair patch (`ec2c566b...`) + runner fixes (Finding #4) on a clean branch.** Verify SHA-256 of modified sources and confirm `CompleteDiff.lean` remains `6cb3940b...`.
2. **Gate A — Pinned Lean 4.35.0 `-j1` compile & generated C audit:**
   - Compile `BaseIndex.lean`, `CompleteDiff.lean`, `FastInitialRegression.lean`, `FastPlacementRegression.lean`, and `RendererTailRecStress.lean` under pinned Lean 4.35.0 (`-j1`).
   - Audit generated `LakeportHost.Renderer.Diff.BaseIndex.c`: assert `goto _start;` and **0 direct self-calls** in `allAbsentLoop`, `trimCheckedLoop`, `updatePropsLoop`, `ofLeafListRevAux`, `collectSiblingsRev`, `rebuildSiblings`; assert **0 occurrences** of `forestWeight`, `forestListWeight`, `trimMeasure`, `updateMeasure`, or `sizeOf` in emitted C.
3. **Gate B — Proof replay & axiom verification (6 independent kernels):**
   - Run 6-kernel NDJSON replay (`lean4export` + Lean 4.35.0 kernel + 5 independent checkers) over the full renderer proof closure (`BaseIndex` + `CompleteDiff` + `FastPlacement` + `FastPlacementProof` + `Placement` + `Correctness`, ≥243 declarations) and verify all **62 `FastInitialRegression` + 48 `FastPlacementRegression`** `#print axioms` outputs contain only `{propext, Classical.choice, Quot.sound}` (addressing Finding #7).
   - Run compiled `FastInitialRegression` and `FastPlacementRegression` native executables.
4. **Gate C — Incremental 221-module SDK closure rebuild (84 dirty / 137 hash-verified reuse):**
   - Rebuild the 84 dirty modules from `LakeportHost.Renderer.Diff.BaseIndex` forward, hash-verifying the 137 unchanged modules against baseline receipt `7c1c9858...`, and emit a fresh closure receipt (preserving the baseline closure untouched).
5. **Gate D — Native + real 1 MiB Wasm (`-sSTACK_SIZE=1048576`) stress & control verification:**
   - Run hardened `tools/benchmarks/run-renderer-tailrec-stress.py` across Modes 4 (`adversarial`), 0 (`compare`, with `@[noinline]`/`IO.Ref`/checksum/raw samples), 1 (`flat` at `1000, 5000, 10000` — explicitly reproducing and passing the previously trapping `flat n=10000 text-edit-10pct`!), 5 (`flat-baseindex` at `10000, 25000, 50000`), 2 (`deep` up to `5000` with fixed `drop-tail-deep`), and 3 (`branch` up to `100` groups with fixed `newMix`).
   - Verify linked `tailrec_stress_wasm.wasm` 1 MiB stack global, post-`--gc-sections` `tailrec_stress_wasm.mjs.symbols` containing the 6 patched symbols, and non-regression of Mode 0 median latency vs baseline.
6. **Gate E — Real Wasm consumer rebuild & serialized Node/SSG/browser reacceptance:**
   - Rebuild real Wasm consumers (`workspace-board`, `benchmark-conformance`, `KeyedReorderRoot`) against the new 221-module closure and run serialized Node, SSG, and real headless Chrome acceptance checks matching `docs/implementation/renderer-indexed-base-diff-replay-and-sdk-acceptance.md`.

Only after **Gates A–E** all pass with fresh receipts may the renderer tail-recursion repair be declared runtime-accepted.

## Parent integration and next-wave qualification

The parent integrated this review as `792d7d62` and independently verified the
companion patch SHA-256 `ec2c566b1380528f862af76b880d69808721048841eccc7fe8e3e21346ad6b5c`.
The original author patch followed by the companion applies cleanly to scratch
copies; resulting source digests are retained in the parent task directory.
Neither patch is applied to repository Lean files, and neither has been compiled.

The report's compile-blocker classification is a static reduction concern, not
an observed Lean diagnostic: the helper calls a well-founded implementation
where its structural reference was intended, and the proposed bare `rfl`
witnesses need actual kernel checking. The companion addresses that source
concern and several harness cases; its presence does not establish success.
Likewise, the 3,000-trial Python model is source-review evidence, not execution
of Lean or compiled Wasm.

The serialized queue remains combined CLI, Linux password lifecycle repair,
then renderer author-plus-companion acceptance. Before final stress admission,
the renderer runner must isolate its Emscripten cache, bind all lowered and
compiled inputs/outputs, verify linked stack/symbol evidence, and check each
expected workload result. Flag-derived stack size and a single trailing success
marker remain insufficient for a current runtime acceptance claim.
