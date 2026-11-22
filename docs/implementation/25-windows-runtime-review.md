# Independent Windows Lean runtime pilot review

2026-11-10. **Accept the narrow console execution claim on the preserved Windows receipts.** Fresh independent Linux inspection additionally confirms that the retained x64 PE files contain and call the distinct generated handler implementations. This review did not execute Windows code, rebuild the toolchain, contact remote machines, or independently authenticate the upstream release over the network. No material implementation defect was found within the two-input console probe.

Review inputs: [implementation report](23-windows-runtime.md), all probe sources, build/upload/extract scripts, generated C, saved command records, archive/tool/source/object hashes, symbols, failure/state receipts, and both retained executables in [windows-runtime](../../experiments/windows-runtime/README.md). Read project AGENTS.md; this review makes no architectural changes. Original evidence is preserved.

## Independent reproduction and results

Run from the repository root with Python 3 and GNU objdump installed:

```sh
python3 experiments/windows-runtime-review/check.py
```

The checker writes only its own review directory. It runs the original verifier on a disposable complete copy because that verifier writes `receipt-summary.json`; original files remain untouched. [checks.json](../../experiments/windows-runtime-review/checks.json) and the adjacent `step{1,3}-{headers,symbols,main,handler}.txt` record fresh local static inspection. These are independent artifact checks, **not independent fresh runtime evidence**.

The original verifier passes. Additional checks require unique 14 stage labels, exact complete saved stdout for both successful runs, and identical actual control stdout for the negative run with exit 4. Saved Windows results are baseline 42/wrap 0/exit 0, Lean control 46/wrap 2/exit 0, and the control under baseline expectations 46/wrap 2/exit 4. They remain observations reported by the original execution receipts.

Both executable hashes match saved Windows hashes. Fresh objdump disassembly shows at `0x140001440`:

- Baseline: `lea (%rcx,%rdx,1),%eax; ret`.
- Control: `lea (%rdx,%rdx,2),%eax; add %ecx,%eax; ret`.

Those are Windows x64 register arguments and 32-bit result arithmetic, including truncation modulo 2^32. In each PE, main directly calls the handler twice, with 40/2 and UINT32_MAX/1, and calls the real runtime initialization, both module initializers, initialization flag/end function, string allocation and reporting functions. This rules out a retained executable that merely contains an unused changed handler alongside hardcoded output glue. Generated C signatures agree with harness declarations, and generated baseline/control C agree with their Lean definitions.

Fresh import inspection finds the same 12 OS DLLs listed in report 23 and no Lean DLL. The handler is present in COFF symbols but absent from PE dynamic exports. This is a statically linked console executable, not evidence for a DLL ABI. Retained PE main bodies are consistent with shared glue; exact driver.o/Report.o identity is supported by the single common compile stages, identical relative link arguments and saved object hashes. Objects and full archives are not retained locally, so their bytes could not be independently rehashed here.

## Provenance, initialization and ownership

Saved release API metadata identifies the official Lean v4.35.0 Windows asset, published SHA-256 `893fde3f52b48c647e3edcf33844cbb61f8ef70fcd88e0536bfc83f29844081e`, size 622724192, and the matching Windows archive receipt. Recorded tool output identifies Lean commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`, target x86_64-w64-windows-gnu, Clang/LLD 23.1.0. Link logs select bundled Init/runtime/dependency archives. This is internally consistent official-release provenance with a binary trust boundary, not a fresh source build or an independent archive checksum today: the archive remains on Windows and captured metadata is itself trusted evidence.

The harness checks/releases each module initialization IO result, ends initialization and checks the flag, retains a second string reference before the consuming report call, then releases returned IO result and original string. Generated reporting code consumes its input via string append and performs actual Lean stdout IO. Error results use the same ownership release before exits 2/5. The generated initialization guard becomes true before dependency initialization; the harness exits on failure rather than retrying, so no retry guarantee is implied. Runtime initialization/allocation have no recoverable error return tested here. Failure exits 1/2/3/5 are present in code but unexercised; exit 4 alone is exercised. There is no OOM, leak, teardown, repeated initialization or concurrency evidence.

## Findings and minimal remedies

**Low — saved-evidence verifier coverage is narrower than its PASS wording.** `verify.py` checks negative exit 4 but not negative stdout; it extracts imports only from saved baseline dumpbin text and does not compare actual PE import/export tables or handler instructions. A disposable-copy mutation removing negative stdout still passes; [mutation receipt](../../experiments/windows-runtime-review/verifier-negative-output-gap.json) preserves that fresh check. Actual original negative stdout is correct, and the independent checker passes stricter output, imports, dynamic-export and handler-call/instruction checks. No pilot result is invalidated. Minimal remedy: add exact negative stdout agreement and actual PE import/export validation to the maintained verifier, or document those as manual/static-review checks. Retain the distinction between log verification and runtime execution.

**Low — verifier invocation has avoidable audit ergonomics risks.** It overwrites the original summary and uses Python `assert`, which disappears under `python -O`/`PYTHONOPTIMIZE`. The documented ordinary `python3` invocation passed here. Minimal remedy: explicit failing checks instead of assertions and an optional output destination or read-only default. The review checker uses explicit failures and isolates the original verifier. No changes to worker scripts were made.

**Informational — broader failure/lifecycle gates remain open.** To claim initialization-error or print-error handling actually works, add a separate controlled failure fixture and record its exit/ownership behavior; do not relabel current source inspection as execution evidence. No such extension is required for this bounded success/control pilot.

## Accepted claim and limits

Preserved evidence supports native Windows console execution of Lean-generated UInt32 addition, wraparound, real runtime/module initialization, string allocation/Lean IO and a discriminating Lean-only implementation control with common C driver and Report objects. Fresh local machine-code inspection strengthens source/output linkage but does not independently reproduce the Windows run or establish compiler/runtime refinement.

Official release archives remain trusted binaries. UI/framework integration, DLL plugins, supported Windows version/deployment matrix, memory stress, performance, OOM, threading/callbacks, general bignum behavior and distribution compliance remain unproven. No remote Windows, macOS, device or bare-metal access, downloads, child agents, commits, or changes outside this report and its new review directory were used for this review.
