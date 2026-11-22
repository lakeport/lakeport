# LP2 dual-output ABI v4 and production root — parent disposition

Current authority: [214 — pre-release unfreeze](214-pre-release-unfreeze-plan.md).
This is the historical ABI4 disposition. Its interface freezes and constructor
layout restrictions do not constrain current work. The current runtime uses
`host/lakeport.h`, per-instance `lp_*` handles, Raw frame version 2, and a
56-byte minimum refusal. Historical receipts below retain their original subjects;
they do not establish conformance of the new runtime.

2026-11-11. Adopt the Fable 5.2 counsel following measured generated-C Report 127 (`entry2-classified-probe-codegen-verification-v1.json`). Preserve accepted Report 126 pure receipts, Report 127 static probe receipts, `ABI-PROPOSAL.md`, `status-table-v1.json`, and `host/renderer_host.c` (ABI 3) unchanged.

## 1. Three-layer production root and external equality boundary

`AppEvidence.plan`, `AppEvidence.initial`, and `AppEvidence.send` live in `AppEvidenceFixtures.lean` (`import Lean`), which `FirstPath` imports. Moving them would disturb accepted receipts; importing `FirstPath` pulls 1,227 `Lean.*` modules and `lean_initialize()` into the closure. Adopt the three-layer split:

1. **Generic Lean-free root glue (`packages/lakeport-web/LakeportWeb/Entry2/Root.lean`):**
   - Imports only `LakeportWeb.Entry2.Classified` and `LakeportSession.Session2.AppComposition` (zero `Lean.*`).
   - Defines two-constructor `InitStage` (`mount | genesis`, `uint8_t` `0` / `1`) and flat `Stepped (Ctx : Type)` with fields declared in exact FFI layout order (`next : Ctx`, `pub : ByteArray`, `held : ByteArray`, `kind : ResultClass`), compiling to `lean_alloc_ctor(0, 3, 1)` (`obj[0..2]` = `next, pub, held`; `uint8_t kind` at `sizeof(void*) * 3`).
   - Defines generic `contextWith` (mount-first precedence returning `Except InitStage Ctx`) and `stepWith` flattening one `Classified.enter` without re-running `Entry2.enter`.
   - Proves C-preflight soundness (`52 ≤ p ≤ publicCap ∧ h ≤ heldCap → allowed ⟨p, h⟩`), `ResultClass` scalar encodings `0..4`, and `InitStage` scalar encodings `0..1`.
2. **Thin per-app production root (`examples/wire2-app/Entry2BringupRoot.lean` for bring-up; later swapped to the `ComponentViewProducer` root):**
   - Restates the concrete FirstPath configuration without `AppEvidenceFixtures` or any top-level test/witness constants (preventing eager `_init_` witness allocation).
   - Exports fixed C entry symbols `@[export lakeport_lp2_create] create (_ : Unit) : Except InitStage Ctx` and `@[export lakeport_lp2_step] step : Ctx → ByteArray → UInt32 → UInt32 → Stepped Ctx`.
3. **External proof-only laws module (`examples/wire2-app/Entry2BringupRootLaws.lean`, outside the runtime closure):**
   - Imports `Entry2BringupRoot`, `Entry2FirstPathProbe`, and `FirstPath`.
   - Proves definitional (`rfl`) equality of the restated `plan`, `initial`, and `send` to `AppEvidence.plan 0`, `AppEvidence.initial 0`, and `AppEvidence.send`.
   - Proves exact agreement of `create ()` with `Entry2FirstPathProbe.createContext ()` (errors mapped to `InitStage`) and `step` with flattened `Entry2FirstPathProbe.stepClassified`.
   - Proves mount-first precedence on genuine failing inputs (`decide +kernel`, never `native_decide`) and instantiates C-preflight and code-projection laws.

**Mandatory static closure gates on every production root:**
- Zero `Lean.*` modules in transitive closure.
- Zero modules matching `FirstPath`, `*Fixtures*`, `*Witnesses*`, `*Evidence*`, `*Counterexamples*`, or `*Laws` (including absence of `Entry2BringupRootLaws`).
- Emitted root C calls `lean_initialize_runtime_module` and contains zero calls to `lean_initialize(`.
- Pin emitted `Stepped` constructor layout (`lean_alloc_ctor(0, 3, 1)`, `kind` at `sizeof(void*) * 3`) and exact C prototypes of `lakeport_lp2_create` and `lakeport_lp2_step`.
- Inventory all eager `_init_` allocations and `lean_panic_fn` call sites across Lakeport-owned closure C, plus static inspection of `ByteArrayBridge.c` (`List.toByteArray` loop tail-recursiveness / stack behavior) and SHA-256 verification of `lean/lean.h` between codegen toolchain and web-runtime headers.

`lp2_shim.c` binds exactly three root symbols: `lakeport_lp2_create`, `lakeport_lp2_step`, and `-DLP2_ROOT_INIT=initialize_<Module>`. `Ctx` remains opaque to C, preventing two roots from linking simultaneously while keeping shim bytes identical across root swaps.

## 2. Extraction, once-cell ownership, and panic discipline

- **Direct flat extraction:** Production C reads `Stepped` directly under the live parent (`c`) with a heap-free runtime tripwire (`!lean_is_scalar(c)`, `lean_ptr_tag(c) == 0`, `lean_ctor_num_objs(c) == 3`, `kind <= 4`), validates `sarray` tags/element sizes and widened `size_t` lengths, copies `pub` and `held` into C-owned buffers, calls `lean_inc(next)` only when `kind == 3` (`installed`), and releases `c` once (`lean_dec(c)`). No production getter calls are used; mangled borrowed getters remain native-test equivalence oracles only.
- **Once-cell (`lean_obj_once_cold`) contract:** Keep `create (_ : Unit)`. `lean_obj_once_cold` marks its cached result persistent (`m_rc = 0`), making `lean_inc`/`lean_dec` benign no-ops and `lean_is_exclusive` false on the initial context. C treats `create`'s return as an ordinary owned `Except`: borrow `ctx`, `lean_inc(ctx)`, `lean_dec(res)` once, never asserting `rc` or exclusivity. Leak checks whitelist the persistent initial context, and the dropped pre-step `lean_inc(g_context)` mutant in Stage 2 must execute after at least one installed transition has produced a heap-allocated `g_context` (killing via ASan use-after-free).
- **Single-shot `lp2_init`:** At most once per instance. `READY` returns `ALREADY_READY` (`-5`) without state change; `INIT_FAILED` repeats its sticky failure code (`-4`, `-12`, or `-13`); `DISPOSED` returns `DISPOSED` (`-6`); `RETIRED` returns `RETIRED` (`-7`). Re-initialization after disposal is forbidden.
- **Panic trap:** Call `lean_set_exit_on_panic(true)` before invoking `LP2_ROOT_INIT`, preventing default-value continuation after `lean_panic_fn`. Do not print initializer errors through JS stdout.

## 3. Historical `lp2_*` ABI v4 contract (`host/lp2.h` and `status-table-v2.json`)

Adopt the 18-function `lp2_*` export surface from `ABI-PROPOSAL.md` (`lp2_glue_abi` = `4`, `lp2_wire_schema` = `2`, `lp2_ptr_bytes` = `sizeof(void*)` (`4` on wasm32, `8` on native 64-bit), `lp2_in_cap`, `lp2_public_cap`, `lp2_held_cap`, `lp2_min_public_cap` = `52`, `lp2_in_buf`, `lp2_lifecycle`, `lp2_init`, `lp2_dispose`, `lp2_dispatch`, `lp2_call_token`, `lp2_output_status`, `lp2_public_len`, `lp2_held_len`, `lp2_public_buf`, `lp2_held_buf`). Capacities are instance-reported via `lp2_*_cap()` rather than hardcoded in callers; provisional `65,536` / `1,048,576` / `1,048,576` byte buffers remain gated on Stage 2/3 max-size stack/memory runs.

- **Lifecycle numerals:** `0 = LP2_UNINIT`, `1 = LP2_READY`, `2 = LP2_DISPOSED`, `3 = LP2_INIT_FAILED`, `4 = LP2_RETIRED` (no `BUSY` state; `lp2_lifecycle()` retires the instance if observed while `g_busy != 0`).
- **Status codes:**
  - `0 = LP2_OK` (`lp2_init` / `lp2_dispose` success only)
  - `1 = LP2_FRAME_REFUSED` (`ResultClass` `1 = undecoded` or `2 = refused`; exact `pub == 52 && held == 0` enforced in C; `READY`)
  - `2 = LP2_FRAME_INSTALLED` (`ResultClass` `3 = installed`, including installed `NoCommit` and protocol-retired replies; `1 <= pub <= publicCap && held <= heldCap`; `READY`)
  - `-1 = LP2_E_NOT_READY` (`UNINIT` only; unchanged)
  - `-2 = LP2_E_BAD_INPUT_LENGTH` (`inputLength > lp2_in_cap()`; `READY`, prior context untouched)
  - `-3 = LP2_E_BAD_CAPS` (`publicCap < 52 || publicCap > lp2_public_cap() || heldCap > lp2_held_cap()`; `READY`, prior context untouched)
  - `-4 = LP2_E_INIT_FAILED` (module initializer failure; sticky `INIT_FAILED`)
  - `-5 = LP2_E_ALREADY_READY` (`lp2_init` when `READY`; unchanged)
  - `-6 = LP2_E_DISPOSED` (`DISPOSED`; unchanged)
  - `-7 = LP2_E_RETIRED` (already retired, reentry observed, or trapped call; sticky `RETIRED` — wins over every other outcome if reentry occurs mid-call)
  - `-8 = LP2_E_CONTRACT` (impossible `kind == 0`, bad constructor/sarray tag, or output size contract violation; abandon references, sticky `RETIRED`)
  - `-9 = LP2_E_STALE_TOKEN` (`lp2_output_status(token)` mismatch or no published packet; unchanged)
  - `-10 = LP2_E_TOKEN_EXHAUSTED` (dispatch arriving at `token == UINT32_MAX` retires once with `-10`, subsequent calls return `-7`; never wraps)
  - `-11 = LP2_E_TERMINAL` (`ResultClass` `4 = terminal` with `(0, 0)` outputs; clean return from Entry2 internal fault, abandon references, sticky `RETIRED`)
  - `-12 = LP2_E_CONTEXT_MOUNT` (`create () = .error .mount`; sticky `INIT_FAILED`)
  - `-13 = LP2_E_CONTEXT_GENESIS` (`create () = .error .genesis`; sticky `INIT_FAILED`)
- **Token & packet publication:** Token starts at `0` (never valid). Every `lp2_dispatch` passing the busy guard in `READY` invalidates the previous packet, zeroes previously published C ranges, and increments the token (or retires with `-10` at `UINT32_MAX`) *before* input/cap preflight (`-2`/`-3`) and before any Lean operation. Host2 checks `lp2_output_status(token)` before and after copying both buffers. Protocol-retired replies remain ordinary `LP2_FRAME_INSTALLED` (`2`); Host2 decodes protocol retirement and invokes `lp2_dispose()`.

## 4. Staged authorization

Authorize **Stage 1 (Static Production Root, Laws, Full Closure C Emission, and Frozen `lp2.h` / `status-table-v2.json`)** immediately, with zero C compiler, linker, native binary, Wasm, or initializer execution in Stage 1. Stages 2–5 (`lp2_shim.c` native plain + ASan/UBSan conformance with fault roots & post-install UAF mutant kill → Wasm32/Node shadow-stack/memory-growth conformance → Host2 + browser integration → root swap to `ComponentViewProducer`) proceed sequentially as each prior checkpoint is parent-verified.

Basis: full Fable 5.2 counsel delivered in `fable-lp2-abi-v4-production-root-counsel-v1`; parent read `127-entry2-codegen-probe-disposition.md`, `ABI-PROPOSAL.md`, `status-table-v1.json`, `host/renderer_host.c`, `tooling/env.sh`, and Report 127 verification artifacts.
