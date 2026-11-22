import LakeportWeb.Wire2.SemanticProjection
import LakeportWeb.Entry2.Projection
import LakeportWeb.Wire2.MetadataLaws
import LakeportWeb.Wire2.ModelRejectLaws
namespace Lakeport.Web.Entry2
open Lakeport Host Host.Renderer Wire2

/-- A proof helper about concrete Except values, never a field of Adapter. -/
def ErrorImage (value : Except Model.Error α) (allowed : Model.Error → Prop) : Prop :=
  ∀ error, value = .error error → allowed error

theorem errorImage_ok (value : α) (allowed : Model.Error → Prop) : ErrorImage (.ok value) allowed := by
  intro error impossible
  contradiction

theorem errorImage_bind {first : Except Model.Error α} {next : α → Except Model.Error β}
    {allowed : Model.Error → Prop} (head : ErrorImage first allowed)
    (tail : ∀ value, ErrorImage (next value) allowed) : ErrorImage (first >>= next) allowed := by
  cases first with
  | error actual =>
      intro error done
      have same : actual = error := by simpa only [bind,Except.bind,Except.error.injEq] using done
      exact same ▸ head actual rfl
  | ok value => exact tail value

theorem errorImage_map {first : Except Model.Error α} {allowed : Model.Error → Prop}
    (head : ErrorImage first allowed) (f : α → β) : ErrorImage (first.map f) allowed := by
  cases first with
  | error actual =>
      intro error done
      have same : actual = error := by simpa only [Except.map,Except.error.injEq] using done
      exact same ▸ head actual rfl
  | ok value => exact errorImage_ok (f value) allowed

theorem errorImage_list (f : α → Except Model.Error β) (values : List α)
    (allowed : Model.Error → Prop) (one : ∀ value, ErrorImage (f value) allowed) :
    ErrorImage (values.mapM f) allowed := by
  induction values with
  | nil => exact errorImage_ok [] allowed
  | cons value values ih =>
      simp only [List.mapM_cons]
      exact errorImage_bind (one value) (fun image =>
        errorImage_bind ih (fun rest => errorImage_ok (image::rest) allowed))

theorem errorImage_option (f : α → Except Model.Error β) (value : Option α)
    (allowed : Model.Error → Prop)
    (one : ∀ item, value = some item → ErrorImage (f item) allowed) :
    ErrorImage (value.mapM f) allowed := by
  cases value with
  | none => exact errorImage_ok none allowed
  | some item => exact errorImage_map (one item rfl) some

theorem errorImage_narrow (value : Nat) (allowed : Model.Error → Prop)
    (range : allowed .outOfRange) : ErrorImage (Model.narrow value) allowed := by
  intro error done
  have same := narrow_error_outOfRange value error done
  rw [same]
  exact range

theorem errorImage_epoch (value : Wire.Request.HostEpoch Nat) (allowed : Model.Error → Prop)
    (range : allowed .outOfRange) : ErrorImage (Model.epoch value) allowed := by
  unfold Model.epoch
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro owner
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro lifetime
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro reload
  exact errorImage_ok _ allowed

theorem errorImage_summary (cid count : Nat) (allowed : Model.Error → Prop)
    (range : allowed .outOfRange) : ErrorImage (Model.summary cid count) allowed := by
  unfold Model.summary
  exact errorImage_bind (errorImage_narrow _ allowed range) (fun cid =>
    errorImage_bind (errorImage_narrow _ allowed range) (fun count => errorImage_ok (⟨cid,count⟩ : Reply2.Structural.Summary) allowed))

theorem errorImage_header (candidate : Session2.Prepared spec) (allowed : Model.Error → Prop)
    (range : allowed .outOfRange)
    (normal : Model.normalOutcome candidate.outcome candidate.next.machine.commitId
      candidate.next.machine.generation candidate.next.machine.phase) :
    ErrorImage (Model.header candidate) allowed := by
  obtain ⟨wire,outcome⟩ := (Model.outcome_success_iff _ _ _ _).mpr normal
  dsimp only [Model.header]
  rw [outcome]
  change ErrorImage ((do
    let epoch ← Model.epoch (Wire.Request.HostEpoch.ofCore candidate.next.machine.epoch)
    let generation ← Model.narrow candidate.next.machine.generation
    let cid ← Model.narrow candidate.next.machine.commitId
    let seq ← Model.narrow candidate.next.machine.nextTransportSeq
    let released ← Model.narrow candidate.next.machine.releasedThrough
    let held ← match candidate.next.machine.held with
      | none => pure none
      | some h => do pure (some (← Model.summary h.commitId h.commands.length))
    let undispatched ← match candidate.next.machine.undispatched with
      | none => pure none
      | some h => do pure (some (← Model.summary h.commitId h.count))
    pure ⟨wire,epoch,generation,cid,seq,Model.phase candidate.next.machine.phase,released,
      held,undispatched,candidate.inputConsumed,Model.readiness candidate.readiness⟩ : Except Model.Error Reply2.Structural.Header)) allowed
  apply errorImage_bind (errorImage_epoch _ allowed range)
  intro epoch
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro generation
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro cid
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro seq
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro released
  cases candidate.next.machine.held <;> cases candidate.next.machine.undispatched
  all_goals
    dsimp only
    repeat first
      | exact errorImage_ok _ allowed
      | apply errorImage_bind (errorImage_summary _ _ allowed range)
      | intro

theorem errorImage_op (value : Host.Op) (allowed : Model.Error → Prop)
    (range : allowed .outOfRange) : ErrorImage (Model.op value) allowed := by
  cases value with
  | create id props =>
      unfold Model.op
      apply errorImage_bind (errorImage_narrow _ allowed range)
      intro id
      cases props <;> exact errorImage_ok _ allowed
  | place id parent index =>
      unfold Model.op
      apply errorImage_bind (errorImage_narrow _ allowed range)
      intro id
      apply errorImage_bind (errorImage_option _ _ allowed (fun node _ => errorImage_narrow _ allowed range))
      intro parent
      apply errorImage_bind (errorImage_narrow _ allowed range)
      intro index
      exact errorImage_ok _ allowed
  | remove id | setText id _ | setElement id _ _ =>
      unfold Model.op
      exact errorImage_bind (errorImage_narrow _ allowed range) (fun _ => errorImage_ok _ allowed)

theorem errorImage_presented (value : Session2.CommandImage) (allowed : Model.Error → Prop)
    (range : allowed .outOfRange) : ErrorImage (Model.presented value) allowed := by
  unfold Model.presented
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro cid
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro index
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro _length
  exact errorImage_ok (⟨cid,index,value.bytes⟩ : Reply2.Structural.Presented) allowed

theorem errorImage_appInfo (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (allowed : Model.Error → Prop) (range : allowed .outOfRange) : ErrorImage (Model.appInfo spec request) allowed := by
  unfold Model.appInfo
  cases request.payload <;> first
    | exact errorImage_ok none allowed
    | exact errorImage_bind (errorImage_narrow _ allowed range) (fun _ => errorImage_ok _ allowed)

theorem errorImage_snapshot (value : Session2.Snapshot) (allowed : Model.Error → Prop)
    (range : allowed .outOfRange) (valid : Model.ModelSnapshotValid value) :
    ErrorImage (Model.snapshot value) allowed := by
  simp only [Model.snapshot,valid.1,valid.2,ne_eq,not_true_eq_false,ite_false]
  apply errorImage_bind (errorImage_epoch _ allowed range)
  intro epoch
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro seq
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro generation
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro commit
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro appCommit
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro count
  apply errorImage_bind (errorImage_narrow _ allowed range)
  intro total
  apply errorImage_bind (errorImage_list _ _ allowed (fun bytes =>
    errorImage_bind (errorImage_narrow _ allowed range) (fun _ => errorImage_ok bytes allowed)))
  intro images
  exact errorImage_ok _ allowed

theorem errorImage_reply (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (allowed : Model.Error → Prop)
    (range : allowed .outOfRange)
    (normal : Model.normalOutcome candidate.outcome candidate.next.machine.commitId
      candidate.next.machine.generation candidate.next.machine.phase)
    (metadata : ∀ item, candidate.app = some item → ErrorImage (adapter.metadata item) allowed) :
    ErrorImage (Model.replyFields adapter.metadata spec request candidate) allowed := by
  unfold Model.replyFields
  apply errorImage_bind (errorImage_header _ allowed range normal)
  intro header
  apply errorImage_bind (errorImage_list _ _ allowed (fun op => errorImage_op op allowed range))
  intro ops
  apply errorImage_bind (errorImage_list _ _ allowed (fun image => errorImage_presented image allowed range))
  intro images
  apply errorImage_bind (errorImage_option _ _ allowed metadata)
  intro metadata
  apply errorImage_bind (errorImage_appInfo spec request allowed range)
  intro info
  exact errorImage_ok (⟨header,ops,images,metadata,info⟩ : Reply2.Structural.Message) allowed

theorem project_error_of_shape_ok (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (error : Model.Error)
    (shaped : shape candidate = .ok ()) (done : project adapter spec request candidate = .error error) :
    error = .outOfRange ∨ error = .invalidReply ∨ ∃ metadata, candidate.app = some metadata ∧ adapter.metadata metadata = .error error := by
  obtain ⟨normal,valid⟩ := (shape_ok_iff candidate).mp shaped
  let allowed := fun error => error = .outOfRange ∨ error = .invalidReply ∨
    ∃ metadata, candidate.app = some metadata ∧ adapter.metadata metadata = .error error
  have publicImage := errorImage_reply adapter spec request candidate allowed (Or.inl rfl) normal
    (fun metadata present error failed => Or.inr (Or.inr ⟨metadata,present,failed⟩))
  have held : ErrorImage (Model.snapshotOptional candidate) allowed := by
    unfold Model.snapshotOptional
    exact errorImage_option _ _ allowed (fun value present =>
      errorImage_snapshot value allowed (Or.inl rfl) (valid value present))
  have image : ErrorImage (project adapter spec request candidate) allowed :=
    errorImage_bind publicImage (fun message => errorImage_bind held (fun _ => by
      unfold checkPayload
      split
      · intro error failed
        cases failed
        exact Or.inl rfl
      · split
        · apply errorImage_bind (errorImage_ok () allowed)
          intro _
          apply errorImage_bind
          · intro error failed
            cases h : Reply2.check message with
            | error reason =>
              simp only [h, Except.mapError] at failed
              cases failed
              exact Or.inr (Or.inl rfl)
            | ok value => simp [h, Except.mapError] at failed
          · intro checked
            exact errorImage_ok _ allowed
        · intro error failed
          cases failed
          exact Or.inl rfl))
  exact image error done

/-- Stronger positional sufficiency: no shape premise is needed, since the
    metadata error occurs before snapshot projection. Earlier successes are real. -/
theorem project_metadata_error (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (metadata : Meta) (error : Model.Error)
    (header : Reply2.Structural.Header) (ops : List Reply2.Structural.Op) (images : List Reply2.Structural.Presented)
    (headDone : Model.header candidate = .ok header)
    (opsDone : candidate.ops.mapM Model.op = .ok ops)
    (imagesDone : candidate.presented.mapM Model.presented = .ok images)
    (present : candidate.app = some metadata) (failed : adapter.metadata metadata = .error error) :
    project adapter spec request candidate = .error error := by
  simp [project,Model.replyFields,headDone,opsDone,imagesDone,present,failed,Option.mapM,bind,Except.bind]
end Lakeport.Web.Entry2
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

theorem project_error_of_prepared (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (candidate : Session2.Prepared spec) (error : Model.Error)
    (prepared : Session2.prepare spec prior request = .prepared candidate)
    (done : project adapter spec request candidate = .error error) :
    error = .outOfRange ∨ ∃ metadata, candidate.app = some metadata ∧ adapter.metadata metadata = .error error := by
  obtain ⟨normal,validSnapshot⟩ := (shape_ok_iff candidate).mp (shape_from_prepare prior request candidate prepared)
  let allowed := fun error => error = .outOfRange ∨
    ∃ metadata, candidate.app = some metadata ∧ adapter.metadata metadata = .error error
  have publicImage := errorImage_reply adapter spec request candidate allowed (Or.inl rfl) normal
    (fun metadata present error failed => Or.inr ⟨metadata,present,failed⟩)
  have held : ErrorImage (Model.snapshotOptional candidate) allowed := by
    unfold Model.snapshotOptional
    exact errorImage_option _ _ allowed (fun value present =>
      errorImage_snapshot value allowed (Or.inl rfl) (validSnapshot value present))
  unfold project at done
  cases reply : Model.replyFields adapter.metadata spec request candidate with
  | error reason =>
    simp only [reply,bind,Except.bind] at done
    cases done
    exact publicImage error reply
  | ok message =>
    have valid := Model.prepare_reply_valid adapter.metadata spec prior request candidate message prepared reply
    have checked : Reply2.check message = .ok ⟨message,valid⟩ := by simp [Reply2.check,valid]
    simp only [reply,bind,Except.bind,checked,Except.mapError] at done
    have image : ErrorImage (do
      let snapshot ← Model.snapshotOptional candidate
      let _ ← checkPayload message
      pure (Projected.mk ⟨message,valid⟩ snapshot)) allowed :=
      errorImage_bind held (fun snapshot => by
        unfold checkPayload
        split
        · intro error failed; cases failed; exact Or.inl rfl
        · split
          · exact errorImage_ok _ allowed
          · intro error failed; cases failed; exact Or.inl rfl)
    exact image error done
end Lakeport.Web.Entry2
