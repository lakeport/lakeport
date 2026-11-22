import LakeportWeb.Entry2.Classified
import LakeportWeb.Entry2.AppComposition
namespace Lakeport.Web.Entry2
open Lakeport Wire2

/-! LP2 Stage 1 (report128) generic production-root glue. No `Lean.*` import.

* `InitStage` is the erased context-construction failure stage (`uint8_t`: mount 0, genesis 1).
* `Stepped` is the flat C-facing step image. Its fields are declared in FFI order
  (`next, pub, held, kind`): three object fields then one `uint8_t` scalar.
* `Root.contextWith` fixes MOUNT-FIRST precedence; genesis is only evaluated after a successful mount.
* `Root.stepWith` makes exactly one `Classified.enter` call (hence one `Entry2.enter` call) and rewraps
  the same Spec.

Nothing here is a runtime conformance claim; layout is measured from the emitted C separately. -/

/-- Which actual context-construction stage failed. C wire values: `mount = 0`, `genesis = 1`. -/
inductive InitStage where
  | mount | genesis
  deriving DecidableEq, Repr

/-- Explicit `uint8_t` wire projection of `InitStage`. -/
def InitStage.toUInt8 : InitStage → UInt8
  | .mount => 0
  | .genesis => 1

/-- Explicit `uint8_t` wire projection of the actual Result constructor class. -/
def ResultClass.toUInt8 : ResultClass → UInt8
  | .preflight => 0
  | .undecoded => 1
  | .refused => 2
  | .installed => 3
  | .terminal => 4

/-- Flat step image, fields in exact FFI order. -/
structure Stepped (Ctx : Type) where
  next : Ctx
  pub : ByteArray
  held : ByteArray
  kind : ResultClass

/-- An earned session context: the actual mounted Spec and its current State. -/
abbrev Context (D Msg Meta Ref CE IE E F C : Type) :=
  Σ spec : Session2.Spec D Msg Meta Ref CE IE E F C, Session2.State spec

namespace Root
variable {D Msg Meta Ref CE IE : Type}

/-- Mount-first context construction. Errors are erased to the failing stage. -/
def contextWith {S G Ctx ME GE : Type} (mount : Except ME S) (genesis : S → Except GE G)
    (build : S → G → Ctx) : Except InitStage Ctx :=
  match mount with
  | .error _ => .error .mount
  | .ok spec =>
    match genesis spec with
    | .error _ => .error .genesis
    | .ok value => .ok (build spec value)

/-- One `Classified.enter` call; every field reads that same classified result. -/
def stepWith (adapter : Adapter Meta Ref CE IE) (context : Context D Msg Meta Ref CE IE E F C)
    (request : ByteArray) (publicCap heldCap : UInt32) : Stepped (Context D Msg Meta Ref CE IE E F C) :=
  let c := Classified.enter adapter context.1 context.2 request ⟨publicCap, heldCap⟩
  { next := ⟨context.1, c.next⟩, pub := c.outputs.1, held := c.outputs.2, kind := c.kind }

/-! Scalar encodings. -/

theorem initStage_mount_code : InitStage.mount.toUInt8 = 0 := rfl
theorem initStage_genesis_code : InitStage.genesis.toUInt8 = 1 := rfl
theorem initStage_code_le (s : InitStage) : s.toUInt8 ≤ 1 := by cases s <;> decide
theorem initStage_code_injective (s t : InitStage) (same : s.toUInt8 = t.toUInt8) : s = t := by
  cases s <;> cases t <;> first | rfl | exact absurd same (by decide)
theorem initStage_code_ctorIdx (s : InitStage) : s.toUInt8.toNat = s.ctorIdx := by cases s <;> rfl

theorem resultClass_preflight_code : ResultClass.preflight.toUInt8 = 0 := rfl
theorem resultClass_undecoded_code : ResultClass.undecoded.toUInt8 = 1 := rfl
theorem resultClass_refused_code : ResultClass.refused.toUInt8 = 2 := rfl
theorem resultClass_installed_code : ResultClass.installed.toUInt8 = 3 := rfl
theorem resultClass_terminal_code : ResultClass.terminal.toUInt8 = 4 := rfl
theorem resultClass_code_le (r : ResultClass) : r.toUInt8 ≤ 4 := by cases r <;> decide
theorem resultClass_code_injective (r s : ResultClass) (same : r.toUInt8 = s.toUInt8) : r = s := by
  cases r <;> cases s <;> first | rfl | exact absurd same (by decide)
theorem resultClass_code_ctorIdx (r : ResultClass) : r.toUInt8.toNat = r.ctorIdx := by cases r <;> rfl

/-! Mount-first context construction. -/

section Context
variable {S G Ctx ME GE : Type} (mount : Except ME S) (genesis : S → Except GE G) (build : S → G → Ctx)

/-- Any actual mount error wins, whatever genesis would do. -/
theorem contextWith_mount_error (error : ME) (failed : mount = .error error) :
    contextWith mount genesis build = .error .mount := by
  subst failed; rfl

theorem contextWith_genesis_error (spec : S) (error : GE) (mounted : mount = .ok spec)
    (failed : genesis spec = .error error) :
    contextWith mount genesis build = .error .genesis := by
  subst mounted; simp [contextWith, failed]

theorem contextWith_ok (spec : S) (value : G) (mounted : mount = .ok spec)
    (initialized : genesis spec = .ok value) :
    contextWith mount genesis build = .ok (build spec value) := by
  subst mounted; simp [contextWith, initialized]

theorem contextWith_mount_iff :
    contextWith mount genesis build = .error .mount ↔ ∃ error, mount = .error error := by
  constructor
  · intro actual
    cases mounted : mount with
    | error error => exact ⟨error, rfl⟩
    | ok spec =>
      rw [mounted] at actual
      cases initialized : genesis spec <;> simp [contextWith, initialized] at actual
  · rintro ⟨error, failed⟩
    exact contextWith_mount_error mount genesis build error failed

theorem contextWith_genesis_iff :
    contextWith mount genesis build = .error .genesis ↔
      ∃ spec error, mount = .ok spec ∧ genesis spec = .error error := by
  constructor
  · intro actual
    cases mounted : mount with
    | error error => rw [mounted] at actual; simp [contextWith] at actual
    | ok spec =>
      rw [mounted] at actual
      cases initialized : genesis spec with
      | error error => exact ⟨spec, error, rfl, initialized⟩
      | ok value => simp [contextWith, initialized] at actual
  · rintro ⟨spec, error, mounted, failed⟩
    exact contextWith_genesis_error mount genesis build spec error mounted failed

theorem contextWith_ok_iff (ctx : Ctx) :
    contextWith mount genesis build = .ok ctx ↔
      ∃ spec value, mount = .ok spec ∧ genesis spec = .ok value ∧ build spec value = ctx := by
  constructor
  · intro actual
    cases mounted : mount with
    | error error => rw [mounted] at actual; simp [contextWith] at actual
    | ok spec =>
      rw [mounted] at actual
      cases initialized : genesis spec with
      | error error => simp [contextWith, initialized] at actual
      | ok value =>
        simp [contextWith, initialized] at actual
        exact ⟨spec, value, rfl, initialized, actual⟩
  · rintro ⟨spec, value, mounted, initialized, built⟩
    rw [contextWith_ok mount genesis build spec value mounted initialized, built]
end Context

/-! Step correspondence. -/

section Step
variable (adapter : Adapter Meta Ref CE IE) (context : Context D Msg Meta Ref CE IE E F C)
  (request : ByteArray) (publicCap heldCap : UInt32)

/-- Exact field correspondence to one `Classified.enter`. -/
theorem stepWith_glue :
    (stepWith adapter context request publicCap heldCap).next =
        ⟨context.1, (Classified.enter adapter context.1 context.2 request ⟨publicCap, heldCap⟩).next⟩ ∧
      (stepWith adapter context request publicCap heldCap).pub =
        (Classified.enter adapter context.1 context.2 request ⟨publicCap, heldCap⟩).outputs.1 ∧
      (stepWith adapter context request publicCap heldCap).held =
        (Classified.enter adapter context.1 context.2 request ⟨publicCap, heldCap⟩).outputs.2 ∧
      (stepWith adapter context request publicCap heldCap).kind =
        (Classified.enter adapter context.1 context.2 request ⟨publicCap, heldCap⟩).kind :=
  ⟨rfl, rfl, rfl, rfl⟩

/-- The exact same Spec is retained. -/
theorem stepWith_spec : (stepWith adapter context request publicCap heldCap).next.1 = context.1 := rfl

/-- Single `Entry2.enter` projection: class and the erased state/outputs all read one actual Result. -/
theorem stepWith_single_enter :
    (stepWith adapter context request publicCap heldCap).kind =
        (Lakeport.Web.Entry2.enter adapter context.1 context.2 request.data.toList
          ⟨publicCap, heldCap⟩).resultClass ∧
      ((stepWith adapter context request publicCap heldCap).next.2,
        ((stepWith adapter context request publicCap heldCap).pub,
          (stepWith adapter context request publicCap heldCap).held)) =
        ByteArrayBridge.erase context.2
          (Lakeport.Web.Entry2.enter adapter context.1 context.2 request.data.toList ⟨publicCap, heldCap⟩) :=
  ⟨rfl, rfl⟩

/-- Exact erased correspondence to the accepted ByteArray bridge. -/
theorem stepWith_erased :
    ((stepWith adapter context request publicCap heldCap).next.2,
      ((stepWith adapter context request publicCap heldCap).pub,
        (stepWith adapter context request publicCap heldCap).held)) =
      ByteArrayBridge.enter adapter context.1 context.2 request ⟨publicCap, heldCap⟩ := rfl

/-- Exact prior context on every noninstalled class. -/
theorem stepWith_next_of_not_installed
    (notInstalled : (stepWith adapter context request publicCap heldCap).kind ≠ .installed) :
    (stepWith adapter context request publicCap heldCap).next = context := by
  obtain ⟨spec, prior⟩ := context
  have same := Classified.next_prior_of_not_installed adapter spec prior request ⟨publicCap, heldCap⟩
    notInstalled
  show (⟨spec, (Classified.enter adapter spec prior request ⟨publicCap, heldCap⟩).next⟩ :
    Context D Msg Meta Ref CE IE E F C) = ⟨spec, prior⟩
  rw [same]

/-- Installed: the installed candidate state and exactly its bridged outputs. -/
theorem stepWith_installed
    (installed : (stepWith adapter context request publicCap heldCap).kind = .installed) :
    ∃ candidate output,
      Lakeport.Web.Entry2.enter adapter context.1 context.2 request.data.toList ⟨publicCap, heldCap⟩ =
          .installed candidate output ∧
        (stepWith adapter context request publicCap heldCap).next = ⟨context.1, .ready candidate.next⟩ ∧
        (stepWith adapter context request publicCap heldCap).pub = output.publicBytes.toByteArray ∧
        (stepWith adapter context request publicCap heldCap).held = output.heldBytes.toByteArray := by
  obtain ⟨candidate, output, actual, next, outputs⟩ :=
    Classified.installed_candidate adapter context.1 context.2 request ⟨publicCap, heldCap⟩ installed
  refine ⟨candidate, output, actual, ?_, ?_, ?_⟩
  · show (⟨context.1, (Classified.enter adapter context.1 context.2 request ⟨publicCap, heldCap⟩).next⟩ :
      Context D Msg Meta Ref CE IE E F C) = _
    rw [next]
  · show (Classified.enter adapter context.1 context.2 request ⟨publicCap, heldCap⟩).outputs.1 = _
    rw [outputs]
  · show (Classified.enter adapter context.1 context.2 request ⟨publicCap, heldCap⟩).outputs.2 = _
    rw [outputs]

theorem stepWith_sizes_undecoded
    (undecoded : (stepWith adapter context request publicCap heldCap).kind = .undecoded) :
    (stepWith adapter context request publicCap heldCap).pub.size = 56 ∧
      (stepWith adapter context request publicCap heldCap).held.size = 0 :=
  Classified.sizes_undecoded adapter context.1 context.2 request ⟨publicCap, heldCap⟩ undecoded

theorem stepWith_sizes_refused
    (refused : (stepWith adapter context request publicCap heldCap).kind = .refused) :
    (stepWith adapter context request publicCap heldCap).pub.size = 56 ∧
      (stepWith adapter context request publicCap heldCap).held.size = 0 :=
  Classified.sizes_refused adapter context.1 context.2 request ⟨publicCap, heldCap⟩ refused

theorem stepWith_sizes_terminal
    (terminal : (stepWith adapter context request publicCap heldCap).kind = .terminal) :
    (stepWith adapter context request publicCap heldCap).pub.size = 0 ∧
      (stepWith adapter context request publicCap heldCap).held.size = 0 :=
  Classified.sizes_terminal adapter context.1 context.2 request ⟨publicCap, heldCap⟩ terminal

theorem stepWith_sizes_preflight
    (preflight : (stepWith adapter context request publicCap heldCap).kind = .preflight) :
    (stepWith adapter context request publicCap heldCap).pub.size = 0 ∧
      (stepWith adapter context request publicCap heldCap).held.size = 0 :=
  Classified.sizes_preflight adapter context.1 context.2 request ⟨publicCap, heldCap⟩ preflight

/-- Disallowed caps: preflight class, exact prior context, both outputs empty. -/
theorem stepWith_gated (gated : allowed ⟨publicCap, heldCap⟩ = false) :
    (stepWith adapter context request publicCap heldCap).kind = .preflight ∧
      (stepWith adapter context request publicCap heldCap).next = context ∧
      (stepWith adapter context request publicCap heldCap).pub = ByteArray.empty ∧
      (stepWith adapter context request publicCap heldCap).held = ByteArray.empty := by
  obtain ⟨kind, _, outputs⟩ :=
    Classified.gated_preflight adapter context.1 context.2 request ⟨publicCap, heldCap⟩ gated
  have notInstalled : (stepWith adapter context request publicCap heldCap).kind ≠ .installed := by
    show (Classified.enter adapter context.1 context.2 request ⟨publicCap, heldCap⟩).kind ≠ .installed
    rw [kind]; decide
  refine ⟨kind, stepWith_next_of_not_installed adapter context request publicCap heldCap notInstalled, ?_, ?_⟩
  · show (Classified.enter adapter context.1 context.2 request ⟨publicCap, heldCap⟩).outputs.1 = _
    rw [outputs]
  · show (Classified.enter adapter context.1 context.2 request ⟨publicCap, heldCap⟩).outputs.2 = _
    rw [outputs]

theorem stepWith_nonpreflight (validCaps : allowed ⟨publicCap, heldCap⟩ = true) :
    (stepWith adapter context request publicCap heldCap).kind ≠ .preflight :=
  Classified.nonpreflight adapter context.1 context.2 request ⟨publicCap, heldCap⟩ validCaps

theorem stepWith_output_fit (validCaps : allowed ⟨publicCap, heldCap⟩ = true) :
    (stepWith adapter context request publicCap heldCap).pub.size ≤ publicCap.toNat ∧
      (stepWith adapter context request publicCap heldCap).held.size ≤ heldCap.toNat :=
  Classified.output_fit adapter context.1 context.2 request ⟨publicCap, heldCap⟩ validCaps

theorem stepWith_terminal_image (validCaps : allowed ⟨publicCap, heldCap⟩ = true) :
    (stepWith adapter context request publicCap heldCap).pub.size = 0 ↔
      (stepWith adapter context request publicCap heldCap).kind = .terminal :=
  Classified.terminal_image adapter context.1 context.2 request ⟨publicCap, heldCap⟩ validCaps

/-- Allowed caps and installed: nonempty public bytes within both caps. -/
theorem stepWith_installed_fit (validCaps : allowed ⟨publicCap, heldCap⟩ = true)
    (installed : (stepWith adapter context request publicCap heldCap).kind = .installed) :
    1 ≤ (stepWith adapter context request publicCap heldCap).pub.size ∧
      (stepWith adapter context request publicCap heldCap).pub.size ≤ publicCap.toNat ∧
      (stepWith adapter context request publicCap heldCap).held.size ≤ heldCap.toNat := by
  have fit := stepWith_output_fit adapter context request publicCap heldCap validCaps
  have nonzero : (stepWith adapter context request publicCap heldCap).pub.size ≠ 0 := by
    intro zero
    have terminal := (stepWith_terminal_image adapter context request publicCap heldCap validCaps).mp zero
    exact absurd (installed.symm.trans terminal) (by decide)
  exact ⟨Nat.pos_of_ne_zero nonzero, fit.1, fit.2⟩

/-- Allowed caps and a malformed request: undecoded, never installed, exact prior, 56/0 sizes. -/
theorem stepWith_malformed (error : Request2.Error) (validCaps : allowed ⟨publicCap, heldCap⟩ = true)
    (malformed : Request2.decode request.data.toList = .error error) :
    (stepWith adapter context request publicCap heldCap).kind = .undecoded ∧
      (stepWith adapter context request publicCap heldCap).next = context ∧
      (stepWith adapter context request publicCap heldCap).pub.size = 56 ∧
      (stepWith adapter context request publicCap heldCap).held.size = 0 := by
  obtain ⟨undecoded, notInstalled, _, publicSize, heldSize⟩ :=
    Classified.malformed_undecoded adapter context.1 context.2 request ⟨publicCap, heldCap⟩ error validCaps
      malformed
  exact ⟨undecoded, stepWith_next_of_not_installed adapter context request publicCap heldCap notInstalled,
    publicSize, heldSize⟩
end Step

/-! C preflight soundness: the shim's pre-Lean cap check implies `Entry2.allowed`. -/

theorem allowed_iff (publicCap heldCap : UInt32) :
    allowed ⟨publicCap, heldCap⟩ = true ↔
      56 ≤ publicCap.toNat ∧ publicCap.toNat ≤ Wire.Raw.maxBytes ∧ heldCap.toNat ≤ Wire.Raw.maxBytes := by
  simp [allowed]

theorem allowed_of_bounds {publicCap heldCap : UInt32} (low : 56 ≤ publicCap.toNat)
    (high : publicCap.toNat ≤ Wire.Raw.maxBytes) (held : heldCap.toNat ≤ Wire.Raw.maxBytes) :
    allowed ⟨publicCap, heldCap⟩ = true :=
  (allowed_iff publicCap heldCap).mpr ⟨low, high, held⟩

theorem maxBytes_eq : Wire.Raw.maxBytes = 2147483647 := by decide

/-- Concrete C preflight (`56 ≤ publicCap ≤ 1048576`, `heldCap ≤ 1048576`) implies `allowed`. -/
theorem allowed_of_c_preflight {publicCap heldCap : UInt32} (low : 56 ≤ publicCap.toNat)
    (high : publicCap.toNat ≤ 1048576) (held : heldCap.toNat ≤ 1048576) :
    allowed ⟨publicCap, heldCap⟩ = true :=
  allowed_of_bounds low (by rw [maxBytes_eq]; omega) (by rw [maxBytes_eq]; omega)

/-- The same preflight stated on the C `uint32_t` comparisons themselves. -/
theorem allowed_of_c_preflight_u32 {publicCap heldCap : UInt32} (low : 56 ≤ publicCap)
    (high : publicCap ≤ 1048576) (held : heldCap ≤ 1048576) :
    allowed ⟨publicCap, heldCap⟩ = true := by
  rw [UInt32.le_iff_toNat_le] at low high held
  exact allowed_of_c_preflight low high held

theorem stepWith_c_preflight_nonpreflight (adapter : Adapter Meta Ref CE IE)
    (context : Context D Msg Meta Ref CE IE E F C) (request : ByteArray) {publicCap heldCap : UInt32}
    (low : 56 ≤ publicCap) (high : publicCap ≤ 1048576) (held : heldCap ≤ 1048576) :
    (stepWith adapter context request publicCap heldCap).kind ≠ .preflight :=
  stepWith_nonpreflight adapter context request publicCap heldCap (allowed_of_c_preflight_u32 low high held)

/-- Dynamic per-instance reservations use the same physical wire limit as Lean.
    The preflight checks the actual requested capacities, independently of the
    initial buffer reservation. -/
theorem allowed_of_runtime_preflight_u32 {publicCap heldCap : UInt32}
    (low : 56 ≤ publicCap) (high : publicCap ≤ 2147483647)
    (held : heldCap ≤ 2147483647) : allowed ⟨publicCap, heldCap⟩ = true := by
  rw [UInt32.le_iff_toNat_le] at low high held
  apply allowed_of_bounds low
  · simpa [maxBytes_eq] using high
  · simpa [maxBytes_eq] using held

theorem stepWith_runtime_preflight_nonpreflight (adapter : Adapter Meta Ref CE IE)
    (context : Context D Msg Meta Ref CE IE E F C) (request : ByteArray) {publicCap heldCap : UInt32}
    (low : 56 ≤ publicCap) (high : publicCap ≤ 2147483647) (held : heldCap ≤ 2147483647) :
    (stepWith adapter context request publicCap heldCap).kind ≠ .preflight :=
  stepWith_nonpreflight adapter context request publicCap heldCap
    (allowed_of_runtime_preflight_u32 low high held)

end Root
end Lakeport.Web.Entry2
namespace Lakeport.Web.Entry2.Root
open Lakeport Wire2
variable {D Msg Meta Ref CE IE : Type}

theorem stepWith_semantic_malformed (adapter : Adapter Meta Ref CE IE)
    (context : Context D Msg Meta Ref CE IE E F C) (request : ByteArray)
    (publicCap heldCap : UInt32) (fields : Request2.Structural.Request)
    (validCaps : allowed ⟨publicCap,heldCap⟩ = true)
    (encoded : Request2.Structural.encode fields = .ok request.data.toList)
    (invalid : fields.payload.valid = false) :
    (stepWith adapter context request publicCap heldCap).kind = .undecoded ∧
    (stepWith adapter context request publicCap heldCap).next = context ∧
    (stepWith adapter context request publicCap heldCap).pub.size = 56 ∧
    (stepWith adapter context request publicCap heldCap).held.size = 0 :=
  stepWith_malformed adapter context request publicCap heldCap .invalidRecord validCaps
    (Request2.decode_semantic_invalid fields request.data.toList encoded invalid)
end Lakeport.Web.Entry2.Root
