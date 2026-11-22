# Independent review: copied-message ABI 2

2026-11-10, Sol; no children. Source review and small Node-only experiments. Ownership limited to this document and `experiments/web-abi-review/`. No implementation, existing evidence or review 08 scripts changed; no rebuild, download, browser repeat, host access, commit or PR. Read AGENTS, architecture, roadmap, decisions/counsel, contract 10, historical review 08, current Lean/C/JS, generated app C, scripts, tests, manifest and browser records.

**Disposition:** the current callback-free counter is suitable for bounded experimental app integration with the stated capacity, retirement and evidence limits. No high-severity defect found in its current transaction path. Do not promote this to a stable general ABI, a clean-build receipt, runtime refinement, or W2–W6 completion. Findings below distinguish current build tooling defects from future callback risks.

## Findings

1. **Medium — advertised fresh build fails when the object cache is empty.** `experiments/web-runtime/scripts/40-build-init.sh:13` uses `reused_before=$(ls $B/*.o 2>/dev/null | wc -l)` under `set -euo pipefail`. With no `.o` files, `ls` exits 2; the assignment exits 2 and the script stops before compilation. This is precisely the state after `FRESH=1` clears `build`. An isolated reproduction of that counting pipeline exited 2, with no build run (`fresh-count-result.json`). Count with a successful empty-directory operation such as `find`, or explicitly handle the no-match result. This does not invalidate the cached incremental outputs or their honest `fresh: false` receipt; it blocks the proposed fresh-output follow-up until repaired.

2. **Medium for callback reuse — retirement does not stop an already running outer operation.** `lp_enter` and `lp_lifecycle` set `g_life = LP_RETIRED` when busy, but the outer `lp_dispatch` never checks that state after `lakeport_step` returns. A callback that re-enters and catches/ignores `-6` can let the outer dispatch copy and commit a candidate and return a positive length despite retirement. During `lp_init`, an analogous observation can be overwritten by `g_life = LP_READY`; dispose can overwrite it with disposed. Thus “retired is sticky” is not a general reentry guarantee. No JS callback into these exports exists in the current app, so this is a source-derived reuse finding, not a reproduced current-Wasm failure. The post-trap case is different: the outer call has unwound and does not resume; that path passes fresh tests. Before exposing callbacks, define the outer-call outcome and preserve retirement through every outer path, then test actual reentry. Do not infer that coverage from the fault fixture.

3. **Low — the historical verifier remains wired to current paths.** `experiments/web-runtime-review/verify.py` reads current manifest/dist/app/host/scripts and later expects the removed v1 browser path and v1 manifest aggregate keys. It cannot currently produce a successful full JSON verification (it fails rather than silently greenlighting v2), but its initial checks can validate current bytes before encountering historical assumptions. Review 08's command block is historical, not a current reproduction recipe. Keep it historical and mark/retarget or explicitly guard that harness in a separately authorized change. This review leaves it unchanged and adds a v2 verifier with explicit historical checksum checks. Nothing here transfers old browser observations to current bytes.

## Ownership, status and size review

Parent follow-up: replaced the empty-cache `ls` count with `find`; an isolated
empty-directory check now exits successfully with zero objects. The historical v1
verifier now stops immediately with an explicit subject/version message before
reading current artifacts. Source changes require updated build manifests; this
does not create a fresh-build receipt. Outer-call retirement remains assigned for
implementation and targeted reentry verification.

The generated `lakeport_step` consumes its state reference and releases the request. C's extra `lean_inc(orig)` leaves `g_state` owning the original across that call. Candidate and reply fields are retained before releasing their pair. On `n > cap`, C releases candidate and reply, keeps the held original, and returns `-5`; otherwise it copies the bytes before releasing the original and installing the candidate. Alias cases (render/rejection/reset) have matching retained references. Current State is compiled as its Nat field; the code does not assume a hand-made structure layout. No heap object pointer crosses the message boundary.

Lean discards the candidate when the reply does not fit; malformed/version/op errors return the original, and cap 4 can encode only overflow. Nat byte fuel is sufficient by the stated log2 argument; the generated loop and full-byte probes agree. Size arithmetic is Nat, and conversion to u32 occurs only after the full size fits a UInt32 cap. The public glue restricts cap to 4–4096 and request length to 64 before copying. The output limit is a wire limit, not an allocation budget: count bytes and decimal text are allocated before the fit decision. Real OOM remains retirement, with no heap rollback guarantee.

Dispose/re-init reference handling is consistent on ordinary returns. Initializer error goes to sticky init-failed and is not retried; no current failing initializer was executed. `-5` is still an unrun defensive contract-violation branch. Inspection supports its ordinary rollback sequence, not a conformance-test claim. The two stated Lean properties (nonzero-status state preservation; encoded-size/fit correctness) have executable/test evidence, **not theorem proofs**. The natLE fuel comment is also an argument, not a theorem receipt. No runtime refinement follows from these tests.

JS keeps the last committed view for protocol rejection and trap, disables sending after retirement, and starts fresh at zero in a new instance. The test-arm hook is conditional on the fixture export; all three normal Wasm instances lack that export. Its presence in shared host JS is not a new production capability. The fault fixture is never a production variant (it was deliberately served for browser testing). Boot catches factory/export/init failures visibly; a trapping init retires. Ordinary negative dispatch codes reject without rendering. Malformed deployed replies or future hostile modules are outside the current trusted-artifact contract; decoder checks are not an independent runtime proof.

## Independent checks and provenance

Review outputs are in `experiments/web-abi-review/`:

- `verify.py` / `hash-checks.json`: **1444 checks, zero failures**. Recomputed every inventoried current script/patch/host/app/dist hash, all dist SHA256SUMS, individual 653 source and 653 generated-C receipts and their aggregates, compiler/header hashes, local source commit pins and three intermediate archive hashes. Root `Init.lean` is present. Current archives equal historical v1 archive hashes. All historical files match `HISTORICAL-SHA256SUMS`. Current browser recorded file hashes match current artifacts. Existing Node/oracle evidence carrying loader/Wasm hashes matches current artifacts.
- Fresh existing Node suites: **43/43 each** for step1, step3 and stepbig, **16/16** bigcount and **12/12** fault. Zero failures; JSON retained separately here. This rerun does not alter original evidence.
- `independent.mjs` / `independent.json`: **31 grouped checks, zero failures**, Node v22.23.4. Uses the existing loader helper only; constructs expected full reply bytes independently, without the shared decoder. Checks 257 increments per variant (including step1's 255/256 byte-length boundary), nonzero rejection, original-state overflow, exact-fit commit, cap extremes, disposal/re-init and absence of production fault exports. Executes actual host JS against a tiny DOM stub to check rejection/trap last-view retention, disabled buttons, refused subsequent sends and fresh-instance reset. A separate trapped instance receives dispatch as its first post-trap export and returns `-6`, without a prior lifecycle probe. This is Node plus a DOM stub, not browser evidence or actual callback reentry.

Reproduction from repository root: `python3 experiments/web-abi-review/verify.py`; `node experiments/web-abi-review/independent.mjs`. Existing smoke commands are the corresponding `tests/node-smoke.mjs`, `bigcount-smoke.mjs` and `fault-smoke.mjs`, with output redirected into this review directory. Do not run `tests/run-all.sh` as a read-only review command: it overwrites original evidence and compiles native oracles.

Manifest pins stock Lean 4.35.0/eb6cafb, wasm32 and Emscripten 3.1.44 with the disclosed runtime stub patch and threadless configuration. This review confirms local hashes/pins, not an independently downloaded toolchain or hermetic derivation. C-locale input lists and en_US.UTF-8 archive ordering are explicit. The receipt honestly records all 653 C files and objects reused. Current hash consistency establishes the present artifacts; it does not independently establish the claimed second app build's execution or byte equality across time. No build was repeated here.

Saved native/Wasm records each report 3000 steps, zero mismatches and matching reply-stream hashes for three variants. The oracle source folds the same Lean definition using the same compiler family; it is useful runtime differential evidence, not independent specification or C-lifecycle coverage. This review did not recompile/rerun it. Browser evidence is read-only: Chrome 156 observations attach to current hashes, explicitly exclude the earlier pre-hook host, retain the re-fetch-versus-original-response limitation and do not claim offline reload. Six offline clicks end at 1; subsequent probes/commit end at 2. No new browser attestation is made.

W2 remains incomplete: Unicode/NUL, higher-order data, memory growth/pressure/OOM, real callbacks, current init failure and `-5` are still missing. W3–W6 remain incomplete. Proceed only as an experimental bounded counter slice; address the fresh-build defect before requesting that receipt and the outer-call retirement contract before adding callbacks or claiming a reusable stable ABI.
# Post-reentry receipt binding

The subsequent defensive oversize guard is covered by
`experiments/web-abi-review/post-oversize-guard-hash-checks.json` and the
current verifier now binds the v4 browser record. The earlier post-reentry
receipt is retained for its pre-guard subject. Runtime behavioral evidence and
its limits are in implementation 14; hash checks do not add behavioral claims.

After implementation 14, the parent retained the original verifier as
`experiments/web-abi-review/verify-prefix-historical.py` and updated `verify.py`
to check the current manifest and the two variants actually covered by the v3
browser record. The new result is
`experiments/web-abi-review/post-reentry-hash-checks.json`; historical review
results below remain about their original bytes. This update verifies artifact
binding only, not a fresh browser run or an independent reentry behavior review.

