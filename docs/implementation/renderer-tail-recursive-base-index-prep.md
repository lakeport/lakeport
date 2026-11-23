# Renderer Tail-Recursive `BaseIndex.lean` Repair — Source-Only Preparation Note

> **Status: SOURCE-ONLY PREPARATION (NO COMPILATION OR RUNTIME VERIFICATION RUN)**
>
> Prepared while Linux task `1c18b1f7-4ae2-416a-8adc-eca539deff03` owns the exclusive local compiler/GUI wave.
> **UNRUN in this pass:** Lean compilation, generated-C inspection, 6-kernel proof-audit replay, 221-module SDK rebuild, native/Wasm (`-sSTACK_SIZE=1048576`) stress execution, and Node/SSG/browser reacceptance.
> **Working tree purity:** No uncompiled `.lean` changes are modified or committed on git. All Lean implementation, proof, and stress-harness changes are preserved in the SHA-256-bound unapplied patch below and verified with `git apply --check`. All prior accepted 221-module receipts, exports, and benchmark artifacts remain untouched.

---

## 1. Exact Baseline & Patch SHA-256 Bindings

- **Worktree / branch:** `/home/ubuntu/.t3/worktrees/lakeport/t3-7ef89120` (`t3/tail-recursive-renderer-repair-1`)
- **Base commit (pre-prep HEAD):** `79bd36ad348204a7a5d810416a0fb7ad647c9ed7`
- **Owned disk task directory:** `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-prep-20261123/`
- **Unapplied Lean patch:** `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-prep-20261123/renderer_tailrec_repair.patch`
  - **Patch SHA-256:** `ead4b8fe3dd7715bddf6263f3882891b0b9e6dd982024a76ca354966d24923a8`
  - **Patch size / diffstat:** 1,426 lines across 3 files (`+1181 / -37`); `CompleteDiff.lean` has **0 diff**.

| File | Baseline SHA-256 (unchanged in git) | Post-Patch SHA-256 (after `git apply`) |
| --- | --- | --- |
| `packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean` | `ba952ea4f786f513f2f6f5d49a2a9fe842e4e079fba9a2f1498c7cf980bcf36d` | `3b587abb65f9cd6763b628801d1e7e5121d967d4da6f4c1173e39738fdf6cb8f` |
| `packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean` | `6cb3940bc78974af42a8fc785804f9d6010e25bd00b72372ecec43ce987e173a` | `6cb3940bc78974af42a8fc785804f9d6010e25bd00b72372ecec43ce987e173a` (unchanged) |
| `packages/lakeport-host/tests/FastInitialRegression.lean` | `8aaa762f63118ccaddd74229b0be1e1fccb153fa03bd0890960a2e142d05f6eb` | `798656acfec3d29ce212d588a39373b5bcc08f954bc5a5b3f60290328fc51d7b` |
| `packages/lakeport-host/tests/RendererTailRecStress.lean` | *(new file in patch)* | `827e97ddcd35331e925c5443fb864760a08a8edb6981d0071314bed82e608752` |

Committed lightweight artifacts (verified without Lean/C/emcc/browser):
- `tools/benchmarks/run-renderer-tailrec-stress.py` (guarded native + Wasm 1 MiB stress runner with `--dry-run`)
- `docs/implementation/renderer-tail-recursive-base-index-prep.md` (this note)

---

## 2. Root Cause & Static C Recursion Audit

In the prior Gate 4 Wasm stress run (`-sSTACK_SIZE=1048576`), flat `n = 10000` `text-edit-10pct` (1,000 `setProps` ops > 4 threshold) trapped with `Maximum call stack size exceeded` inside `wasm-function[1050]` (`Lakeport.Host.Renderer.updatePropsIndexed`).

A static recursion audit of the retained Lean 4.35.0 generated C (`closure/c/LakeportHost.Renderer.Diff.BaseIndex.c` and `bench_wasm.mjs.symbols` under `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/`) identified the exact **4 non-tail recursive functions** (`tail_loop=False`) in `BaseIndex.lean` — all 4 live in the Wasm binary (`wasm-function[801, 1050, 1051, 1053]`):

1. `updatePropsIndexed` — 2 non-tail self-calls (`kids` and `rest`); overflows on flat `n = 10000` `text-edit-10pct`.
2. `trimCheckedIndexed` — 2 non-tail self-calls (`kids` and `rest`); would overflow on flat `n = 10000` with removals.
3. `concatSiblings` — 1 non-tail self-call (`rest`); would overflow on flat `n = 10000` when appending fresh leaves.
4. `ofLeafList` — 1 non-tail self-call (list tail); would overflow on 10,000 fresh nodes.

All other `BaseIndex.c` traversals (`labelsRev`, `forestEq`, `indexForestAcc`, `indexForestCountAcc`, `indexAndLabelsAcc`, `checkSerialsAndLegal`, `removeAbsentRev`, `allAbsentIndexed`) already compiled with `goto _start;` (`tail_loop=True`) on the sibling (`rest`) chain and 1 recursive call on `kids`. `allAbsentIndexed` was also upgraded to an explicit-workstack single tail loop (`O(1)` C stack in both flat and deep dimensions). `CompleteDiff.c` and `FastPlacement.c` sibling traversals already compile to tail loops (`tail_loop=True`).

---

## 3. Summary of Patched Changes & Proofs

### 3.1 `packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean`

- **Logical/runtime purity:** Zero `partial`, `unsafe`, `implemented_by`, `extern`, `csimp`, `sorry`, `admit`, `native_decide`, `axiom`, `opaque`, or new imports. All 81 original public declarations and all 56 original theorem signatures are preserved byte-for-byte.
- **Erased termination measures (`private def`):** `forestWeight`, `forestListWeight`, `trimFrameWeight`, `trimStackWeight`, `trimMeasure`, `updateFrameWeight`, `updateStackWeight`, `updateMeasure` are referenced strictly in `termination_by` clauses (erased in Lean 4.35.0 C codegen; no runtime `sizeOf` or fuel recursion).
- **`updatePropsIndexed` (primary failure fix):**
  - Replaced with single self-tail-recursive `updatePropsLoop` over explicit `UpdateFrame` zipper (`enterKids` / `doneKids`) + unboxed `descending : Bool` phase and `.nil`-kids/`.nil`-rest shortcuts.
  - Properties: `O(1)` C stack in both flat and deep dimensions; exact 1 `TreeMap` lookup per node (`O(N log N)` time); flat sibling leaf chains push only 1 `doneKids` frame per node before linear unwinding.
  - Preserved old recursive definition as `updatePropsIndexedRef` and proved `updatePropsLoop_eq`, `updatePropsIndexed_eq_ref`, `updatePropsIndexed_nil`, `updatePropsIndexed_node`.
- **`trimCheckedIndexed` & `allAbsentIndexed`:**
  - `allAbsentIndexed` replaced with single self-tail-recursive `allAbsentLoop` over explicit `List HostForest` workstack + `allAbsentIndexedRef` + `allAbsentIndexed_eq_ref`.
  - `trimCheckedIndexed` replaced with single self-tail-recursive `trimCheckedLoop` over explicit `TrimFrame` continuation stack (`enterKids` / `doneKids` / `dropFalse`) + unboxed `descending : Bool` + `.nil`-kids/`.nil`-rest/kept-closed-drop shortcuts + `trimCheckedIndexedRef` + `trimCheckedIndexed_eq_ref`. Uses `.1`/`.2` projections in `trimCheckedIndexedRef` and `applyTrimStack` to avoid `Prod` match stuckness in proofs.
- **`ofLeafList` & `concatSiblings`:**
  - `ofLeafList` replaced with structurally tail-recursive `ofLeafListRevAux (a :: rest).reverse .nil` (preserving definitional `ofLeafList [] = .nil` so `CompleteDiff.lean` requires **0 edits**) + `ofLeafList_nil`, `ofLeafList_cons`.
  - `concatSiblings` replaced with structurally tail-recursive `collectSiblingsRev` + `rebuildSiblings` + `concatSiblingsRef` + `concatSiblings_eq_ref`.

### 3.2 Kernel-Reduction (`rfl`) Impact & `FastInitialRegression.lean`

- Because `WellFounded.wf` is a `theorem` (opaque to kernel `rfl`) in Lean 4.35.0, functions defined via `termination_by` (`updatePropsIndexed`, `trimCheckedIndexed`, `allAbsentIndexed`) cannot reduce by bare `rfl` in the kernel.
- Static audit across `packages/{lakeport-host,lakeport-web,lakeport-style}` confirmed **0** downstream `rfl`/`decide` witnesses enter `trimCheckedIndexed` or `updatePropsIndexed` (`FastPlacementProof.lean`'s two `Complete.emit` `decide` witnesses have `initial = []` and bypass both).
- Exactly **6** witnesses in `FastInitialRegression.lean` enter `trimCheckedIndexed` or `updatePropsIndexed` (`witness_root_nested_insert_delete_reparent`, `witness_malformed_broken_keptClosed`, `witness_gt4_guard_refusal_keptClosed_false`, `witness_gt4_combined_rem_fresh_and_setOps`, `witness_gt4_combined_rem_fresh_alloc_exhausted`, `witness_emit_eq_prior_placeFast_separate_from_emitReference`). Their proofs are rewritten via `Complete.emit_eq_unoptimized`, `Complete.emitFastCore_fst`, and `Complete.emitFastCore_snd` while keeping all 17 original theorem signatures byte-for-byte identical.
- Added 7 `#print axioms` for the new `BaseIndex` equivalence theorems + 3 concrete branching/helper kernel witnesses (`witness_tailrec_updateProps_deep_and_branching`, `witness_tailrec_trim_allAbsent_branching`, `witness_tailrec_concat_ofLeafList_dup_fallback`) + their 3 `#print axioms` (62 total axiom subjects, up from 52), plus runtime helper-parity checks on flat `n = 500`, deep `depth = 200`, and 3-level branching trees.

### 3.3 `packages/lakeport-host/tests/RendererTailRecStress.lean`

- Self-contained durable native + Wasm (`-sSTACK_SIZE=1048576`) harness importing only `LakeportHost.Renderer.CompleteDiff`, exporting `@[export bench_run_mode] def runMode (mode : UInt32) (arg : UInt32) : IO UInt32`, with `O(1)` C-stack tree builders (`Array.foldr`, `ofLeafList`, tail-recursive loops).
- Six modes:
  - `0` (`compare`): reference-checked parity + comparable timings (`n = 100, 500, 1000`) + direct `*_eq_ref` parity.
  - `1` (`flat`): all 4 original Gate 4 flat workloads (`noop`, `text-edit-1`, `text-edit-10pct`, `head-to-tail`) + `text-edit-100pct`, `del+prepend-10pct`, `root-rem-cre-upd-10pct`.
  - `2` (`deep`): `noop`, `edit-1`, `edit-gt4` (`updatePropsIndexed` at full depth), `drop-tail-deep` (`trimCheckedIndexed`/`allAbsentIndexed` at full depth) up to `depth = 5000`.
  - `3` (`branch`): 3-level branching (`groups × 10 × 10` leaves: `noop`, `edit-gt4`, `mixed-rem-cre-upd`).
  - `4` (`adversarial`): duplicates, `nextId > capacity`, illegal text child, broken `KeptClosed`, kind mismatch, allocation exhaustion, 4-way input physical-policy parity.
  - `5` (`flat-baseindex`): pure `BaseIndex`-repaired flat workloads (`noop`, `text-edit-10pct`, `text-edit-100pct`, `root-rem-cre-upd-10pct`, direct helper stress) scaling to `n = 25000, 50000`.

---

## 4. Static Cost Reasoning, Residual Boundaries & Compile-Wave Unknowns

1. **Out-of-Ownership Residual Boundary (`Operations.lean` / `Operations.c`):**
   - Static audit of out-of-ownership `Operations.c` shows `HostForest.changeProps`, `HostForest.detach`, `HostForest.insertBelow`, `HostForest.insertSibling`, `HostForest.rootIds`, and `HostForest.append` remain non-tail recursive (`tail_loop=False`).
   - Consequently, while `BaseIndex.lean` now has `O(1)` C stack on flat siblings for all `>4` prop updates, removals, and creations, `text-edit-1` (`setOps.length = 1 ≤ 4` → `runBatch` → `changeProps`) and `head-to-tail` / `del+prepend-10pct` (`placeFast` → `validatePlacement` → `detach` / `insertBelow`) may still reach a 1 MiB Wasm C-stack ceiling at `n = 25000` or `50000` (at `n = 10000`, `text-edit-1` and `head-to-tail` already passed).
   - `Operations.lean`, `FastPlacement.lean`, and the `>4` threshold in `CompleteDiff.lean` were intentionally **not** modified (out of ownership). Mode 1 tests full workloads at `n = 1000..10000` while Mode 5 isolates pure `BaseIndex` flat scaling up to `n = 50000`.
2. **Unknowns Requiring Actual Compile-Wave Inspection:**
   - Verify regenerated `BaseIndex.c` compiles `updatePropsLoop`, `trimCheckedLoop`, `allAbsentLoop`, `ofLeafListRevAux`, `collectSiblingsRev`, `rebuildSiblings` with `goto _start;` (`tail_loop=True`), 0 non-tail self-calls, and 0 emitted references to `forestWeight` / `updateMeasure` / `trimMeasure` / `sizeOf`.
   - Measure actual native & Wasm throughput impact of zipper heap-frame allocation at `n = 100..1000` vs prior `BaseIndex` baseline and verify `n = 10000` `text-edit-10pct` passes cleanly in Wasm (`-sSTACK_SIZE=1048576`).
   - Confirm Lean 4.35.0 elaborates `allAbsentLoop_eq`, `trimCheckedLoop_eq`, `updatePropsLoop_eq`, and the 6 rewritten `FastInitialRegression.lean` witnesses with zero warnings/errors and only standard axioms (`propext`, `Classical.choice`, `Quot.sound` — or fewer).
3. **Exact 221-Module Dirty Closure:**
   - Computed from `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/receipt.json`: exactly **84 of 221** modules lie in the reverse-dependency closure of `LakeportHost.Renderer.Diff.BaseIndex` (137 unchanged modules eligible for hash-verified olean reuse; 84 must rebuild fresh).
   - **0** other modules in the 221 closure changed between `c7268ef6` and `79bd36ad`.

---

## 5. Verification Performed in This Source-Only Pass

- **Static Lean audit (Python tokenizer):** PASS — 0 diff on `CompleteDiff.lean`; balanced delimiters across `BaseIndex.lean` (1,255 lines), `FastInitialRegression.lean` (908 lines), `RendererTailRecStress.lean` (531 lines); 0 forbidden tokens (`sorry`, `admit`, `partial`, `unsafe`, `implemented_by`, `extern`, `csimp`, `native_decide`, `axiom`, `opaque`, `ofReduceBool`, `trustCompiler`); 0 `rw+rfl` in added lines; identical imports and all 56+17 original theorem signatures byte-for-byte preserved; 62 `#print axioms` subjects.
- **Patch apply & revert check:** PASS — `git apply --check /home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-prep-20261123/renderer_tailrec_repair.patch` exits `0` against clean baseline HEAD (`79bd36ad`) and against post-commit HEAD; baseline file SHA-256s verified restored.
- **Runner fixture checks:** PASS — `python3 -m py_compile tools/benchmarks/run-renderer-tailrec-stress.py` and `--dry-run` exit `0`.
- **UNRUN gates (deferred to next exclusive compiler wave):** Lean `-j1` compile, `BaseIndex.c` codegen check, `FastInitialRegression.lean` runtime run, 6-kernel proof-audit replay + v2 receipt, 221-module SDK rebuild, native + Wasm (`-sSTACK_SIZE=1048576`) stress execution, serialized real Wasm Node/SSG/browser reacceptance.

---

## 6. Repeatable Next-Wave Commands (When Compiler Slot Is Free)

Run sequentially (`-j1`, nonblocking compile lock, disk `TMPDIR`, never `/dev/shm`), keeping all outputs in a fresh task directory (e.g. `WAVE=/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-wave-20261123`) so prior accepted artifacts under `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/` remain untouched:

```bash
export WAVE=/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-wave-20261123
export PATCH=/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-prep-20261123/renderer_tailrec_repair.patch
export TC_CFG=/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/wasm-apps/workspace-board-task/toolchain.json
export CLI_OLEAN=/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/semantic-integration-20261117T1635/cli-build/olean
export LEAN_TC=/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux
mkdir -p "$WAVE/tmp"

# 0. Verify patch SHA-256 and apply cleanly
echo "ead4b8fe3dd7715bddf6263f3882891b0b9e6dd982024a76ca354966d24923a8  $PATCH" | sha256sum -c -
git apply --check "$PATCH" && git apply "$PATCH"

# 1. Fresh 221-module SDK closure rebuild (recompiles 84-module dirty closure + emits fresh C/w32/o/archives/receipt)
python3 tools/build-runtime-closure.py \
  --config "$TC_CFG" \
  --out "$WAVE/closure" \
  --cli-olean "$CLI_OLEAN"
python3 tools/verify-runtime-closure.py "$WAVE/closure/receipt.json"

# 1b. Static C codegen verification on freshly emitted BaseIndex.c
python3 -c '
import pathlib, re
c = pathlib.Path("'"$WAVE"'/closure/c/LakeportHost.Renderer.Diff.BaseIndex.c").read_text()
for fn in ["updatePropsLoop", "trimCheckedLoop", "allAbsentLoop", "ofLeafListRevAux", "collectSiblingsRev", "rebuildSiblings"]:
    assert fn in c, f"missing {fn}"
for erased in ["forestWeight", "forestListWeight", "updateMeasure", "trimMeasure", "sizeOf"]:
    assert erased not in c, f"erased measure leaked into C: {erased}"
print("BaseIndex.c erased-measure check OK; inspect goto _start per loop function.")
'

# 2. 6-kernel proof-audit replay + v2 receipt (borrowing read-only oleans, fresh evidence dir)
python3 tools/proof-audit/audit.py \
  --toolchain "$LEAN_TC" \
  --cache-dir "$WAVE/proof-audit-cache" \
  --borrow-olean-dir "$WAVE/closure/lib" \
  --evidence-dir "tools/proof-audit/evidence/renderer-tailrec-repair" \
  --bundle renderer_indexed_base_diff \
  --test-harnesses \
  --rss-limit-mb 3072
python3 tools/proof-audit/verify_receipt.py --require-transitive-sources \
  tools/proof-audit/evidence/renderer-tailrec-repair/bundles/renderer_indexed_base_diff.json
# Expected fail-closed on AppArmor userns-restricted hosts:
python3 tools/proof-audit/verify_receipt.py --require-transitive-sources --require-sandbox \
  tools/proof-audit/evidence/renderer-tailrec-repair/bundles/renderer_indexed_base_diff.json || true

# 3. Compile & run FastInitialRegression.lean native executable (exhaustive 4!/5!, adversarial, tailrec helpers)
LEAN_PATH="$WAVE/closure/lib" "$LEAN_TC/bin/lean" -j1 \
  --root=packages/lakeport-host/tests \
  -o "$WAVE/FastInitialRegression.olean" \
  -c "$WAVE/FastInitialRegression.c" \
  packages/lakeport-host/tests/FastInitialRegression.lean
cc -O2 "-I$LEAN_TC/include" "$WAVE/FastInitialRegression.c" \
  "$WAVE/closure/archives/libComponentEntry2Closure_linux.a" \
  "-L$LEAN_TC/lib/lean" "-Wl,-rpath,$LEAN_TC/lib/lean" \
  -lleanshared -lm -lpthread -ldl -o "$WAVE/FastInitialRegression_native"
"$WAVE/FastInitialRegression_native"

# 4. Native + Wasm (-sSTACK_SIZE=1048576) tail-recursive stress & regression suite
python3 tools/benchmarks/run-renderer-tailrec-stress.py \
  --closure-dir "$WAVE/closure" \
  --out-dir "$WAVE/stress" \
  --toolchain-config "$TC_CFG" \
  --cli-olean-dir "$CLI_OLEAN" \
  --stack-size 1048576

# 5. Serialized real Wasm Node/SSG/browser reacceptance (rebuilt 221-SDK + final CLI when available)
# Rebuild workspace-board-task / representative Wasm apps against "$WAVE/closure" and run serialized Node/SSG/browser checks.
```
