import Entry2BringupRoot
import Entry2FirstPathProbe
import FirstPath
/-! LP2 Stage 1 (report128) external PROOF-ONLY laws for `Entry2BringupRoot`.

This module is outside the runtime closure: `Entry2BringupRoot` does not import it. It imports the
test-heavy `FirstPath` (via `AppEvidenceFixtures`, which imports `Lean`) and the report127 probe only
to state equalities against them. It exports no symbols and must never be linked or initialized. -/
namespace Entry2BringupRootLaws
open Lakeport Lakeport.App Lakeport.Signals
open Lakeport.DataCodec (Limits)
open Lakeport.Web Lakeport.Web.Entry2

/-! Definitional equality of the restated configuration. -/

theorem reactions_eq : Entry2BringupRoot.reactions = ReactiveApp.Fixtures.appReactions := rfl
theorem plan_eq : Entry2BringupRoot.plan = AppEvidence.plan 0 := rfl
theorem send_eq : Entry2BringupRoot.send = AppEvidence.send := rfl
theorem initial_eq : Entry2BringupRoot.initial () = AppEvidence.initial 0 := rfl
theorem limits_eq : Entry2BringupRoot.limits = FirstPath.limits := rfl
theorem companion_eq : Entry2BringupRoot.companion = FirstPath.companion := rfl
theorem profile_eq : Entry2BringupRoot.profile = FirstPath.profile := rfl
theorem host_eq : Entry2BringupRoot.host = FirstPath.host := rfl

theorem mountWith_eq (commandLimits descriptorLimits : Limits) :
    Entry2BringupRoot.mountWith commandLimits descriptorLimits =
      Entry2FirstPathProbe.mountWith commandLimits descriptorLimits := rfl

theorem genesisWith_eq (term : Term) :
    Entry2BringupRoot.genesisWith term = Entry2FirstPathProbe.genesisWith term := rfl

/-! Context agreement with the report127 probe, errors mapped to their stage. -/

def stageOf : Entry2FirstPathProbe.InitError → InitStage
  | .mount _ => .mount
  | .genesis _ => .genesis

theorem contextWith_eq (commandLimits descriptorLimits : Limits) (term : Term) :
    Entry2BringupRoot.contextWith commandLimits descriptorLimits term =
      (Entry2FirstPathProbe.contextWith commandLimits descriptorLimits term).mapError stageOf := by
  rw [Entry2BringupRoot.contextWith, mountWith_eq, genesisWith_eq]
  unfold Entry2FirstPathProbe.contextWith Root.contextWith
  cases Entry2FirstPathProbe.mountWith commandLimits descriptorLimits with
  | error error => rfl
  | ok spec =>
    cases Entry2FirstPathProbe.genesisWith term with
    | error error => rfl
    | ok genesis => rfl

/-- Exact agreement of the production `create` with the probe's `createContext`. -/
theorem create_eq :
    Entry2BringupRoot.create () = (Entry2FirstPathProbe.createContext ()).mapError stageOf :=
  contextWith_eq FirstPath.limits FirstPath.limits (ReactiveApp.encode AppSlice.initial)

section Stage
variable {α : Type} (x : Except Entry2FirstPathProbe.InitError α)

theorem mapError_stage_mount : x.mapError stageOf = .error .mount ↔ ∃ error, x = .error (.mount error) := by
  cases x with
  | error error => cases error <;> simp [Except.mapError, stageOf]
  | ok _ => simp [Except.mapError]

theorem mapError_stage_genesis :
    x.mapError stageOf = .error .genesis ↔ ∃ error, x = .error (.genesis error) := by
  cases x with
  | error error => cases error <;> simp [Except.mapError, stageOf]
  | ok _ => simp [Except.mapError]

theorem mapError_stage_ok (value : α) : x.mapError stageOf = .ok value ↔ x = .ok value := by
  cases x with
  | error error => cases error <;> simp [Except.mapError, stageOf]
  | ok _ => simp [Except.mapError]
end Stage

theorem create_mount_iff :
    Entry2BringupRoot.create () = .error .mount ↔
      ∃ error, Entry2FirstPathProbe.createContext () = .error (.mount error) := by
  have same := mapError_stage_mount (Entry2FirstPathProbe.createContext ())
  rw [← create_eq] at same
  exact same

theorem create_genesis_iff :
    Entry2BringupRoot.create () = .error .genesis ↔
      ∃ error, Entry2FirstPathProbe.createContext () = .error (.genesis error) := by
  have same := mapError_stage_genesis (Entry2FirstPathProbe.createContext ())
  rw [← create_eq] at same
  exact same

theorem create_ok_iff (ctx : Entry2BringupRoot.Ctx) :
    Entry2BringupRoot.create () = .ok ctx ↔ Entry2FirstPathProbe.createContext () = .ok ctx := by
  have same := mapError_stage_ok (Entry2FirstPathProbe.createContext ()) ctx
  rw [← create_eq] at same
  exact same

/-! Step agreement with the flattened report127 classified step. -/

section Step
variable (ctx : Entry2BringupRoot.Ctx) (req : ByteArray) (publicCap heldCap : UInt32)

theorem step_eq :
    Entry2BringupRoot.step ctx req publicCap heldCap =
      { next := (Entry2FirstPathProbe.stepClassified ctx req publicCap heldCap).next,
        pub := (Entry2FirstPathProbe.stepClassified ctx req publicCap heldCap).outputs.1,
        held := (Entry2FirstPathProbe.stepClassified ctx req publicCap heldCap).outputs.2,
        kind := (Entry2FirstPathProbe.stepClassified ctx req publicCap heldCap).kind } := rfl

theorem step_fields :
    (Entry2BringupRoot.step ctx req publicCap heldCap).next =
        (Entry2FirstPathProbe.stepClassified ctx req publicCap heldCap).next ∧
      (Entry2BringupRoot.step ctx req publicCap heldCap).pub =
        (Entry2FirstPathProbe.stepClassified ctx req publicCap heldCap).outputs.1 ∧
      (Entry2BringupRoot.step ctx req publicCap heldCap).held =
        (Entry2FirstPathProbe.stepClassified ctx req publicCap heldCap).outputs.2 ∧
      (Entry2BringupRoot.step ctx req publicCap heldCap).kind =
        (Entry2FirstPathProbe.stepClassified ctx req publicCap heldCap).kind :=
  ⟨rfl, rfl, rfl, rfl⟩

theorem step_erased :
    ((Entry2BringupRoot.step ctx req publicCap heldCap).next,
      ((Entry2BringupRoot.step ctx req publicCap heldCap).pub,
        (Entry2BringupRoot.step ctx req publicCap heldCap).held)) =
      Entry2FirstPathProbe.stepErased ctx req publicCap heldCap := rfl

/-- Instantiated C-preflight soundness. -/
theorem step_c_preflight (low : 56 ≤ publicCap) (high : publicCap ≤ 1048576) (held : heldCap ≤ 1048576) :
    (Entry2BringupRoot.step ctx req publicCap heldCap).kind ≠ .preflight :=
  Root.stepWith_c_preflight_nonpreflight appAdapter ctx req low high held

theorem step_installed_fit (low : 56 ≤ publicCap) (high : publicCap ≤ 1048576) (held : heldCap ≤ 1048576)
    (installed : (Entry2BringupRoot.step ctx req publicCap heldCap).kind = .installed) :
    1 ≤ (Entry2BringupRoot.step ctx req publicCap heldCap).pub.size ∧
      (Entry2BringupRoot.step ctx req publicCap heldCap).pub.size ≤ publicCap.toNat ∧
      (Entry2BringupRoot.step ctx req publicCap heldCap).held.size ≤ heldCap.toNat :=
  Root.stepWith_installed_fit appAdapter ctx req publicCap heldCap
    (Root.allowed_of_c_preflight_u32 low high held) installed

theorem step_next_of_not_installed
    (notInstalled : (Entry2BringupRoot.step ctx req publicCap heldCap).kind ≠ .installed) :
    (Entry2BringupRoot.step ctx req publicCap heldCap).next = ctx :=
  Root.stepWith_next_of_not_installed appAdapter ctx req publicCap heldCap notInstalled

/-- Code agreement: the production kind byte equals the probe kind byte, within `0..4`. -/
theorem step_code :
    (Entry2BringupRoot.step ctx req publicCap heldCap).kind.toUInt8 =
        (Entry2FirstPathProbe.stepClassified ctx req publicCap heldCap).kind.toUInt8 ∧
      (Entry2BringupRoot.step ctx req publicCap heldCap).kind.toUInt8 ≤ 4 :=
  ⟨rfl, Root.resultClass_code_le _⟩
end Step

/-- InitStage code agreement for `create` failures. -/
theorem create_code (stage : InitStage) (failed : Entry2BringupRoot.create () = .error stage) :
    stage.toUInt8 ≤ 1 ∧
      (stage.toUInt8 = 0 ↔ ∃ error, Entry2FirstPathProbe.createContext () = .error (.mount error)) ∧
      (stage.toUInt8 = 1 ↔ ∃ error, Entry2FirstPathProbe.createContext () = .error (.genesis error)) := by
  refine ⟨Root.initStage_code_le stage, ?_, ?_⟩
  · rw [← create_mount_iff, failed]
    cases stage <;> simp [InitStage.toUInt8]
  · rw [← create_genesis_iff, failed]
    cases stage <;> simp [InitStage.toUInt8]

/-! Mount-first precedence on genuine failing inputs. -/

open Entry2FirstPathProbe (shallowLimits malformedGenesis)

theorem shallow_mount_fails :
    Entry2BringupRoot.mountWith shallowLimits FirstPath.limits = .error (.command (.envelope .tooDeep)) :=
  Entry2FirstPathProbe.shallow_mount_fails

theorem malformed_genesis_fails :
    Entry2BringupRoot.genesisWith malformedGenesis = .error ⟨.schema, 0, .none⟩ :=
  Entry2FirstPathProbe.malformed_genesis_fails

/-- Both inputs genuinely fail; the mount stage is returned. -/
theorem mount_first_on_genuine_failures :
    Entry2BringupRoot.mountWith shallowLimits FirstPath.limits = .error (.command (.envelope .tooDeep)) ∧
      Entry2BringupRoot.genesisWith malformedGenesis = .error ⟨.schema, 0, .none⟩ ∧
      Entry2BringupRoot.contextWith shallowLimits FirstPath.limits malformedGenesis = .error .mount :=
  ⟨shallow_mount_fails, malformed_genesis_fails,
    Root.contextWith_mount_error _ _ _ _ shallow_mount_fails⟩

/-- Kernel-reduced (`decide +kernel`, no `native_decide`): mount-failing input yields `.mount`. -/
theorem mount_stage_check :
    (match Entry2BringupRoot.contextWith shallowLimits FirstPath.limits malformedGenesis with
      | .error .mount => true
      | _ => false) = true := by
  decide +kernel

/-- Kernel-reduced: the actual FirstPath mount succeeds. -/
theorem actual_mount_check :
    (match Entry2BringupRoot.mountWith FirstPath.limits FirstPath.limits with
      | .ok _ => true
      | .error _ => false) = true := by
  decide +kernel

/-- Kernel-reduced: after that actual mount, the malformed genesis yields `.genesis`. -/
theorem genesis_stage_check :
    (match Entry2BringupRoot.contextWith FirstPath.limits FirstPath.limits malformedGenesis with
      | .error .genesis => true
      | _ => false) = true := by
  decide +kernel

theorem mount_stage : Entry2BringupRoot.contextWith shallowLimits FirstPath.limits malformedGenesis = .error .mount := by
  have checked := mount_stage_check
  split at checked
  · next actual => exact actual
  · contradiction

theorem actual_mount_succeeds :
    ∃ spec, Entry2BringupRoot.mountWith FirstPath.limits FirstPath.limits = .ok spec := by
  have checked := actual_mount_check
  split at checked
  · next spec mounted => exact ⟨spec, mounted⟩
  · contradiction

theorem genesis_after_actual_mount :
    Entry2BringupRoot.contextWith FirstPath.limits FirstPath.limits malformedGenesis = .error .genesis := by
  have checked := genesis_stage_check
  split at checked
  · next actual => exact actual
  · contradiction

/-- Genuine actual mount followed by a genuine genesis failure yields the genesis stage. -/
theorem genesis_second_on_actual_mount :
    (∃ spec, Entry2BringupRoot.mountWith FirstPath.limits FirstPath.limits = .ok spec) ∧
      Entry2BringupRoot.genesisWith malformedGenesis = .error ⟨.schema, 0, .none⟩ ∧
      Entry2BringupRoot.contextWith FirstPath.limits FirstPath.limits malformedGenesis = .error .genesis :=
  ⟨actual_mount_succeeds, malformed_genesis_fails, genesis_after_actual_mount⟩

end Entry2BringupRootLaws
