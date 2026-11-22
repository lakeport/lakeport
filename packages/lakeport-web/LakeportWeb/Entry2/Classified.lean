import LakeportWeb.Entry2.ResultClass
import LakeportWeb.Entry2.ByteArrayBridge
import LakeportWeb.Entry2.ByteArrayBridgeLaws
import LakeportWeb.Entry2.PublishedLaws
namespace Lakeport.Web.Entry2
open Lakeport Wire2

/-! Generic report127 classified glue. One actual `Entry2.enter` result is projected into its
constructor class and the accepted `ByteArrayBridge.erase` of that same result. No verdict,
pointer comparison, caller law field or second list entry is consulted. Layout is not fixed here. -/

/-- Constructor class plus the accepted erased ByteArray image of one actual Result. -/
structure Classified {D Msg Meta Ref CE IE : Type} (spec : Session2.Spec D Msg Meta Ref CE IE E F C) where
  kind : ResultClass
  next : Session2.State spec
  outputs : ByteArray × ByteArray

variable {D Msg Meta Ref CE IE : Type}

namespace Classified

/-- One source binding of the actual list Result; class and erase both read that same `r`. -/
def enter (adapter : Adapter Meta Ref CE IE) (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
    (prior : Session2.State spec) (request : ByteArray) (caps : Caps) : Classified spec :=
  let r := Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps
  let out := ByteArrayBridge.erase prior r
  { kind := r.resultClass, next := out.1, outputs := out.2 }

section Getters
variable {spec : Session2.Spec D Msg Meta Ref CE IE E F C}
/-- Borrowed-argument projection getters (private probe observation path, not an ABI). -/
def getKind (c : @& Classified spec) : ResultClass := c.kind
def getNext (c : @& Classified spec) : Session2.State spec := c.next
def getPublic (c : @& Classified spec) : ByteArray := c.outputs.1
def getHeld (c : @& Classified spec) : ByteArray := c.outputs.2
end Getters

section Laws
variable (adapter : Adapter Meta Ref CE IE) (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
  (prior : Session2.State spec) (request : ByteArray) (caps : Caps)

/-- The single actual list Result read by `enter`. -/
abbrev result : Result spec := Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps

theorem enter_def :
    enter adapter spec prior request caps =
      { kind := (result adapter spec prior request caps).resultClass,
        next := (ByteArrayBridge.erase prior (result adapter spec prior request caps)).1,
        outputs := (ByteArrayBridge.erase prior (result adapter spec prior request caps)).2 } := rfl

/-- Exact erased correspondence to the accepted ByteArray bridge. -/
theorem enter_erased :
    ((enter adapter spec prior request caps).next, (enter adapter spec prior request caps).outputs) =
      ByteArrayBridge.enter adapter spec prior request caps := rfl

theorem enter_kind :
    (enter adapter spec prior request caps).kind = (result adapter spec prior request caps).resultClass := rfl

theorem getKind_eq (c : Classified spec) : getKind c = c.kind := rfl
theorem getNext_eq (c : Classified spec) : getNext c = c.next := rfl
theorem getPublic_eq (c : Classified spec) : getPublic c = c.outputs.1 := rfl
theorem getHeld_eq (c : Classified spec) : getHeld c = c.outputs.2 := rfl

/-! Exact constructor inversions on the actual Result. -/

theorem kind_preflight_iff :
    (enter adapter spec prior request caps).kind = .preflight ↔
      result adapter spec prior request caps = .preflight :=
  resultClass_preflight_iff _

theorem kind_undecoded_iff :
    (enter adapter spec prior request caps).kind = .undecoded ↔
      ∃ error wire, result adapter spec prior request caps = .undecoded error wire :=
  resultClass_undecoded_iff _

theorem kind_refused_iff :
    (enter adapter spec prior request caps).kind = .refused ↔
      ∃ reason wire, result adapter spec prior request caps = .refused reason wire :=
  resultClass_refused_iff _

theorem kind_installed_iff :
    (enter adapter spec prior request caps).kind = .installed ↔
      ∃ candidate output, result adapter spec prior request caps = .installed candidate output :=
  resultClass_installed_iff _

theorem kind_terminal_iff :
    (enter adapter spec prior request caps).kind = .terminal ↔
      ∃ cause, result adapter spec prior request caps = .terminal cause :=
  resultClass_terminal_iff _

/-! State laws. -/

/-- Exact original `prior` on every noninstalled class. -/
theorem next_prior_of_not_installed
    (notInstalled : (enter adapter spec prior request caps).kind ≠ .installed) :
    (enter adapter spec prior request caps).next = prior := by
  show (ByteArrayBridge.erase prior (result adapter spec prior request caps)).1 = prior
  revert notInstalled
  show (result adapter spec prior request caps).resultClass ≠ .installed → _
  cases result adapter spec prior request caps <;>
    simp [Result.resultClass, ByteArrayBridge.erase, Lakeport.Web.Entry2.erase, Result.state]

/-- Installed candidate state and exact bridged outputs of that same candidate. -/
theorem installed_candidate (installed : (enter adapter spec prior request caps).kind = .installed) :
    ∃ candidate output, result adapter spec prior request caps = .installed candidate output ∧
      (enter adapter spec prior request caps).next = .ready candidate.next ∧
      (enter adapter spec prior request caps).outputs =
        (output.publicBytes.toByteArray, output.heldBytes.toByteArray) := by
  obtain ⟨candidate, output, actual⟩ := (kind_installed_iff adapter spec prior request caps).mp installed
  refine ⟨candidate, output, actual, ?_, ?_⟩
  · show (ByteArrayBridge.erase prior (result adapter spec prior request caps)).1 = _
    rw [actual]; rfl
  · show (ByteArrayBridge.erase prior (result adapter spec prior request caps)).2 = _
    rw [actual]; rfl

/-! Class-specific ByteArray sizes. -/

theorem sizes_undecoded (undecoded : (enter adapter spec prior request caps).kind = .undecoded) :
    (enter adapter spec prior request caps).outputs.1.size = 56 ∧
      (enter adapter spec prior request caps).outputs.2.size = 0 := by
  obtain ⟨error, wire, actual⟩ := (kind_undecoded_iff adapter spec prior request caps).mp undecoded
  show (ByteArrayBridge.erase prior (result adapter spec prior request caps)).2.1.size = 56 ∧
    (ByteArrayBridge.erase prior (result adapter spec prior request caps)).2.2.size = 0
  rw [actual]
  simp [ByteArrayBridge.erase, Lakeport.Web.Entry2.erase, Result.outputs, List.size_toByteArray,
    fixedBytes_length]

theorem sizes_refused (refused : (enter adapter spec prior request caps).kind = .refused) :
    (enter adapter spec prior request caps).outputs.1.size = 56 ∧
      (enter adapter spec prior request caps).outputs.2.size = 0 := by
  obtain ⟨reason, wire, actual⟩ := (kind_refused_iff adapter spec prior request caps).mp refused
  show (ByteArrayBridge.erase prior (result adapter spec prior request caps)).2.1.size = 56 ∧
    (ByteArrayBridge.erase prior (result adapter spec prior request caps)).2.2.size = 0
  rw [actual]
  simp [ByteArrayBridge.erase, Lakeport.Web.Entry2.erase, Result.outputs, List.size_toByteArray,
    fixedBytes_length]

theorem sizes_preflight (preflight : (enter adapter spec prior request caps).kind = .preflight) :
    (enter adapter spec prior request caps).outputs.1.size = 0 ∧
      (enter adapter spec prior request caps).outputs.2.size = 0 := by
  have actual := (kind_preflight_iff adapter spec prior request caps).mp preflight
  show (ByteArrayBridge.erase prior (result adapter spec prior request caps)).2.1.size = 0 ∧
    (ByteArrayBridge.erase prior (result adapter spec prior request caps)).2.2.size = 0
  rw [actual]
  simp [ByteArrayBridge.erase, Lakeport.Web.Entry2.erase, Result.outputs]

theorem sizes_terminal (terminal : (enter adapter spec prior request caps).kind = .terminal) :
    (enter adapter spec prior request caps).outputs.1.size = 0 ∧
      (enter adapter spec prior request caps).outputs.2.size = 0 := by
  obtain ⟨cause, actual⟩ := (kind_terminal_iff adapter spec prior request caps).mp terminal
  show (ByteArrayBridge.erase prior (result adapter spec prior request caps)).2.1.size = 0 ∧
    (ByteArrayBridge.erase prior (result adapter spec prior request caps)).2.2.size = 0
  rw [actual]
  simp [ByteArrayBridge.erase, Lakeport.Web.Entry2.erase, Result.outputs]

/-! Allowed-cap laws (`Entry2.allowed caps`), on ByteArray sizes. -/

/-- Disallowed caps: exact preflight class, exact prior, both outputs empty. -/
theorem gated_preflight (gated : allowed caps = false) :
    (enter adapter spec prior request caps).kind = .preflight ∧
      (enter adapter spec prior request caps).next = prior ∧
      (enter adapter spec prior request caps).outputs = (ByteArray.empty, ByteArray.empty) := by
  have actual : result adapter spec prior request caps = .preflight :=
    Lakeport.Web.Entry2.enter_preflight adapter spec prior request.data.toList caps gated
  refine ⟨(kind_preflight_iff adapter spec prior request caps).mpr actual, ?_, ?_⟩
  · show (ByteArrayBridge.erase prior (result adapter spec prior request caps)).1 = prior
    rw [actual]; rfl
  · show (ByteArrayBridge.erase prior (result adapter spec prior request caps)).2 = _
    rw [actual]; rfl

theorem finish_ne_preflight (base : Session2.State spec) (request' : Session2.Request) (preparation : Session2.Preparation spec) :
    finish adapter spec request' preparation caps ≠ .preflight := by
  obtain ⟨verdict, computed, nonpreflight, _⟩ :=
    finish_computed_delivery adapter spec base request' preparation caps
  intro same
  rw [same] at computed
  simp [Result.verdict] at computed
  exact nonpreflight computed.symm

/-- Allowed caps never classify preflight. -/
theorem nonpreflight (validCaps : allowed caps = true) :
    (enter adapter spec prior request caps).kind ≠ .preflight := by
  rw [Ne, kind_preflight_iff]
  cases decodedRaw : Request2.decode request.data.toList with
  | error error =>
    obtain ⟨wire, _, actual, _, _⟩ :=
      enter_decode_error adapter spec prior request.data.toList caps error validCaps decodedRaw
    show Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps ≠ .preflight
    rw [actual]; simp
  | ok decoded =>
    show Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps ≠ .preflight
    rw [enter_decoded adapter spec prior request.data.toList caps decoded validCaps decodedRaw]
    exact finish_ne_preflight adapter spec caps prior _ _

/-- Allowed caps: both returned ByteArrays fit their caps for every class. -/
theorem output_fit (validCaps : allowed caps = true) :
    (enter adapter spec prior request caps).outputs.1.size ≤ caps.publicCap.toNat ∧
      (enter adapter spec prior request caps).outputs.2.size ≤ caps.heldCap.toNat := by
  have bound : 56 ≤ caps.publicCap.toNat ∧ caps.publicCap.toNat ≤ Wire.Raw.maxBytes ∧
      caps.heldCap.toNat ≤ Wire.Raw.maxBytes := of_decide_eq_true validCaps
  cases hk : (enter adapter spec prior request caps).kind with
  | preflight => have := sizes_preflight adapter spec prior request caps hk; omega
  | undecoded => have := sizes_undecoded adapter spec prior request caps hk; omega
  | refused => have := sizes_refused adapter spec prior request caps hk; omega
  | terminal => have := sizes_terminal adapter spec prior request caps hk; omega
  | installed =>
    obtain ⟨candidate, output, actual, _, outputs⟩ := installed_candidate adapter spec prior request caps hk
    obtain ⟨_, _, _, _, _, _, _, _, publicFit, heldFit, _, _, publicSize, heldSize⟩ :=
      enter_installed_bytes adapter spec prior request.data.toList caps candidate output validCaps actual
    rw [outputs]
    simp only [List.size_toByteArray]
    omega

/-- Allowed caps: the public ByteArray is empty exactly on the terminal class. -/
theorem terminal_image (validCaps : allowed caps = true) :
    (enter adapter spec prior request caps).outputs.1.size = 0 ↔
      (enter adapter spec prior request caps).kind = .terminal := by
  rw [kind_terminal_iff, ← ByteArrayBridge.enter_public_empty_iff_terminal adapter spec prior request caps validCaps,
    ← ByteArray.size_eq_zero_iff]
  rfl

/-! Rejection of a verdict-derived classifier. -/

/-- Allowed caps and a malformed request: actual class is undecoded, never installed, with exact
prior and the fixed 56/0 byte sizes. No verdict convention is consulted. -/
theorem malformed_undecoded (error : Request2.Error) (validCaps : allowed caps = true)
    (malformed : Request2.decode request.data.toList = .error error) :
    (enter adapter spec prior request caps).kind = .undecoded ∧
      (enter adapter spec prior request caps).kind ≠ .installed ∧
      (enter adapter spec prior request caps).next = prior ∧
      (enter adapter spec prior request caps).outputs.1.size = 56 ∧
      (enter adapter spec prior request caps).outputs.2.size = 0 := by
  obtain ⟨wire, _, actual, _, _⟩ :=
    enter_decode_error adapter spec prior request.data.toList caps error validCaps malformed
  have undecoded : (enter adapter spec prior request caps).kind = .undecoded :=
    (kind_undecoded_iff adapter spec prior request caps).mpr ⟨error, wire, actual⟩
  have notInstalled : (enter adapter spec prior request caps).kind ≠ .installed := by
    rw [undecoded]; decide
  exact ⟨undecoded, notInstalled, next_prior_of_not_installed adapter spec prior request caps notInstalled,
    sizes_undecoded adapter spec prior request caps undecoded⟩

end Laws

section Verdict
variable {spec : Session2.Spec D Msg Meta Ref CE IE E F C}

/-- Undecoded and requestMapping share verdict `none` but differ in class. -/
theorem verdict_none_ambiguous (error : Request2.Error) (wire : Wire2.Reject.RequestDecode)
    (mapping : Request2.Error) :
    Result.verdict (.undecoded error wire : Result spec) = Result.verdict (.terminal (.requestMapping mapping) : Result spec) ∧
      (Result.undecoded error wire : Result spec).resultClass ≠
        (Result.terminal (.requestMapping mapping) : Result spec).resultClass := by
  simp [Result.verdict, Result.resultClass]

/-- A fault terminal and an installation share verdict `some .ok` but differ in class. -/
theorem verdict_ok_ambiguous (fault : Session2.Fault CE) (candidate : Session2.Prepared spec) (output : Outputs) :
    Result.verdict (.terminal (.fault fault) : Result spec) = Result.verdict (.installed candidate output) ∧
      (Result.terminal (.fault fault) : Result spec).resultClass ≠ (Result.installed candidate output).resultClass := by
  simp [Result.verdict, Result.resultClass]

/-- No classifier that reads only `Result.verdict` agrees with the actual constructor class,
whenever a fault and a prepared candidate exist. -/
theorem no_verdict_classifier (classify : Option Session2.EncodeVerdict → ResultClass)
    (fault : Session2.Fault CE) (candidate : Session2.Prepared spec) (output : Outputs) :
    ¬ ∀ r : Result spec, classify r.verdict = r.resultClass := by
  intro agrees
  obtain ⟨same, differ⟩ := verdict_ok_ambiguous fault candidate output
  have left := agrees (.terminal (.fault fault))
  have right := agrees (.installed candidate output)
  rw [same] at left
  exact differ (left.symm.trans right)
end Verdict

end Classified
end Lakeport.Web.Entry2
