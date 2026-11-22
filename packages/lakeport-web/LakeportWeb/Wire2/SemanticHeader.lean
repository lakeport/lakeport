import LakeportWeb.Wire2.SemanticPreparation
import LakeportWeb.Wire2.ReplySemanticDecode
import LakeportWeb.Wire2.HeaderProjection
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer Session2

def HeaderView.Valid (v : HeaderView) : Prop :=
 v.releasedThrough ≤ v.hostDeliveryCommit ∧
 (match v.held with
 | none => Model.phase v.phase ≠ .awaitAck
 | some held => (Model.phase v.phase = .awaitAck ∨ Model.phase v.phase = .awaitRemountAck) ∧
   held.commitId = v.hostDeliveryCommit ∧ (held.count = 0 ∨ v.releasedThrough < held.commitId)) ∧
 (v.undispatched = none ∨ Model.phase v.phase = .retired) ∧
 (match v.outcome with
 | .committed _ => Model.phase v.phase = .awaitAck
 | .presented _ => Model.phase v.phase = .idle
 | .remounting _ => Model.phase v.phase = .awaitRemountAck
 | .retired => Model.phase v.phase = .retired
 | .noCommit _ => Model.phase v.phase = .idle ∨ Model.phase v.phase = .awaitAck ∧
    (match v.held with | some held => held.count = 0 | none => False)
 | _ => False)

 theorem semantic_header_valid_iff (h : Reply2.Structural.Header) :
    h.valid = true ↔ (wideHeader h).Valid := by
  have zero (x : UInt32) : x.toNat = 0 ↔ x = 0 := by simpa only [UInt32.toNat_zero] using (UInt32.toNat_inj (a := x) (b := 0))
  cases out : h.outcome <;> cases ph : h.phase <;>
    cases held : h.held <;> cases und : h.undispatched <;>
    simp [Reply2.Structural.Header.valid, HeaderView.Valid, wideHeader, wideOutcome, widePhase,
      phase,wideSummary,out,ph,held,und,UInt32.le_iff_toNat_le,UInt32.lt_iff_toNat_lt,
      UInt32.toNat_inj,zero,and_assoc]
end Lakeport.Web.Wire2.Model
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer Session2

theorem ready_header_rules (candidate : Session2.Prepared spec)
    (shape : match candidate.outcome with
      | .committed _ => candidate.next.machine.phase = .awaitAck candidate.next.machine.generation
      | .presented _ => candidate.next.machine.phase = .idle
      | .remounting _ => candidate.next.machine.phase = .awaitRemountAck candidate.next.machine.generation
      | .retired => candidate.next.machine.phase = .retired
      | .noCommit _ => candidate.next.machine.phase = .idle ∨
        candidate.next.machine.phase = .awaitAck candidate.next.machine.generation ∧
          ∃ held, candidate.next.machine.held = some held ∧ held.commands = []
      | _ => False)
    (summary : candidate.next.machine.phase ≠ .retired → candidate.next.machine.undispatched = none) :
    (headerView candidate).Valid := by
  have inv := candidate.next.machineInvariant
  cases ph : candidate.next.machine.phase <;> cases held : candidate.next.machine.held <;>
    cases out : candidate.outcome <;>
    simp_all [HeaderView.Valid,headerView,Machine.Invariant,phase,List.length_eq_zero_iff]
  all_goals by_cases released : candidate.next.machine.releasedThrough < candidate.next.machine.commitId <;> simp_all
  all_goals
    apply Or.inl
    apply Classical.byContradiction
    intro notEmpty
    have lower := inv.2.1.2 notEmpty
    rw [inv.2.1.1] at lower
    exact (Nat.not_lt_of_ge released) lower
end Lakeport.Web.Wire2.Model
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer Session2

theorem prepare_header_valid (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (candidate : Session2.Prepared spec) (image : Reply2.Structural.Header)
    (prepared : Session2.prepare spec prior request = .prepared candidate)
    (mapped : header candidate = .ok image) : image.valid = true := by
  apply (semantic_header_valid_iff image).mpr
  rw [header_exact candidate image mapped]
  have normal := prepare_outcome_image spec prior request candidate prepared
  have shaped := prepare_candidate_shape spec prior request candidate prepared
  have live : candidate.outcome.rejected = false := by
    cases out : candidate.outcome <;> simp_all [normalOutcome,Machine.Outcome.rejected]
  apply ready_header_rules candidate
  · cases out : candidate.outcome <;> simp_all [ResultShape,normalOutcome]
  · intro nonretired
    have mirror := prepare_mirror spec prior request
    rw [prepared] at mirror
    obtain ⟨before,input,_,state,outcome,_,_⟩ := mirror
    rw [← state]
    exact step_summary before input (by rw [outcome]; exact live) (by rw [state]; exact nonretired)
end Lakeport.Web.Wire2.Model
