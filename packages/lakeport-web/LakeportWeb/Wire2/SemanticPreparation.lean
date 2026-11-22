import LakeportWeb.Wire2.ReplySemanticDecode
import LakeportWeb.Wire2.PublishedProjection
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer Session2

/-- Outcome-dependent facts earned from accepted transitions, independent of
    domain state, producer metadata, or command encoding. -/
def ResultShape (r : Machine.Result D C P) : Prop :=
  match r.outcome with
  | .committed _ => r.state.phase = .awaitAck r.state.generation
  | .presented _ => r.state.phase = .idle ∧ r.ops = []
  | .remounting _ => r.state.phase = .awaitRemountAck r.state.generation
  | .retired => r.state.phase = .retired ∧ r.ops = []
  | .noCommit _ =>
    (r.ops = [] ↔ r.state.phase = .idle) ∧
    (r.state.phase = .idle ∨ r.state.phase = .awaitAck r.state.generation ∧
      ∃ held, r.state.held = some held ∧ held.commands = [])
  | _ => True

theorem payload_shape (s : Machine.State D C P) (p : Machine.Payload D C P) :
    ∀ r, Machine.preparePayload s p = .ok r → ResultShape r := by
  cases p <;> intro r h <;> simp only [Machine.preparePayload,Machine.stageNoCommit] at h
  all_goals repeat first
    | split at h
    | cases h
    | simp_all [ResultShape, Machine.stageCommit, Machine.stageNoCommit,
        Machine.stageAck, Machine.stageAckEmpty, Machine.stageRemount, Machine.stageRetire]

private def ShapeImage (v : Except Machine.Outcome (Machine.Result D C P)) : Prop :=
  match v with
  | .error error => error.rejected = true
  | .ok result => ResultShape result

theorem payload_shape_image (s : Machine.State D C P) (p : Machine.Payload D C P) :
    ShapeImage (Machine.preparePayload s p) := by
  cases p <;> simp only [Machine.preparePayload,Machine.stageNoCommit]
  all_goals repeat first
    | split
    | simp_all [ShapeImage,ResultShape,Machine.Outcome.rejected,Machine.stageCommit,
        Machine.stageAck,Machine.stageAckEmpty,Machine.stageRemount,Machine.stageRetire]

theorem step_shape (s : Machine.State D C P) (i : Machine.Input D C P) :
    ResultShape (Machine.step s i) := by
  have image : ShapeImage (Machine.prepare s i) := by
    unfold Machine.prepare
    split
    · rfl
    · split
      · rfl
      · split
        · rfl
        · exact payload_shape_image s i.payload
  cases h : Machine.prepare s i with
  | error error =>
    simp only [h,ShapeImage] at image
    cases error <;> simp_all [Machine.step,Machine.reject,ResultShape,Machine.Outcome.rejected]
  | ok result =>
    simp only [h,ShapeImage] at image
    cases fit : i.envelope.fits <;> simp_all [Machine.step,Machine.deliver,Machine.reject,ResultShape]
end Lakeport.Web.Wire2.Model
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer Session2

theorem prepare_candidate_shape (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (candidate : Session2.Prepared spec)
    (done : prepare spec prior request = .prepared candidate) :
    ResultShape (⟨candidate.next.machine,candidate.outcome,candidate.ops,[]⟩ : Machine.Result D C (ConsistentReplica E F)) := by
  have mirror := prepare_mirror spec prior request
  rw [done] at mirror
  obtain ⟨before,input,_,state,outcome,ops,_⟩ := mirror
  have shape := step_shape before input
  unfold ResultShape at shape ⊢
  rw [state,outcome,ops] at shape
  exact shape
end Lakeport.Web.Wire2.Model
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer Session2

theorem step_summary (s : Machine.State D C P) (i : Machine.Input D C P)
    (live : (Machine.step s i).outcome.rejected = false)
    (nonretired : (Machine.step s i).state.phase ≠ .retired) :
    (Machine.step s i).state.undispatched = none := by
  cases h : Machine.prepare s i with
  | error error =>
    have image : error.rejected = true := by
      have property : ShapeImage (Machine.prepare s i) := by
        unfold Machine.prepare
        split
        · rfl
        · split
          · rfl
          · split
            · rfl
            · exact payload_shape_image s i.payload
      simpa only [h,ShapeImage] using property
    simp [Machine.step,h,Machine.reject,image] at live
  | ok result =>
    cases fit : i.envelope.fits with
    | false => simp [Machine.step,h,Machine.deliver,fit,Machine.reject,Machine.Outcome.rejected] at live
    | true =>
      have phase : result.state.phase ≠ .retired := by simpa [Machine.step,h,Machine.deliver,fit] using nonretired
      have summary : result.state.undispatched = none := by
        unfold Machine.prepare at h
        split at h
        · contradiction
        · split at h
          · contradiction
          · split at h
            · contradiction
            · exact Machine.preparePayload_undispatched s i.payload result h phase
      simpa [Machine.step,h,Machine.deliver,fit] using summary
end Lakeport.Web.Wire2.Model
