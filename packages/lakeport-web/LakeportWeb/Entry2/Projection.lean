import LakeportWeb.Entry2.Types
import LakeportWeb.Wire2.Productivity
import LakeportWeb.Wire2.PublishedProjection
import LakeportWeb.Wire2.OutcomeLaws
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2

variable {D Msg Meta Ref CE IE : Type} {spec : Session2.Spec D Msg Meta Ref CE IE E F C}

def shape (candidate : Session2.Prepared spec) : Except Model.Error Unit := do
  let state := candidate.next.machine
  let _ ← Model.outcome candidate.outcome state.commitId state.generation state.phase
  match candidate.snapshot with
  | none => pure ()
  | some value =>
      if value.binding.count ≠ value.images.length then .error .invalidSnapshot else
      if value.binding.imageBytes ≠ Snapshot.byteTotal value.images then .error .invalidSnapshot else
      pure ()

/-- Interaction identifiers retain Nat semantics; admission earns exact u32 range. -/
def interactionIdsFit (p : ViewApi.ElementProps Unit Unit) : Bool :=
  (p.draggable.all (fun id => decide (id.value < 2^32))) &&
  (p.dropZone.all (fun id => decide (id.value < 2^32)))
def opInteractionIdsFit : Reply2.Structural.Op → Bool
  | .createElement _ p | .setElement _ p _ => interactionIdsFit p
  | _ => true

/-- Validate the actual typed payloads before a projected reply can be installed. -/
def checkPayload (message : Reply2.Structural.Message) : Except Model.Error Unit :=
  match Reply2.Structural.records message with
  | .error _ => .error .outOfRange
  | .ok rows => if rows.all (fun row => decide (Wire.Raw.payloadAdmitted row.payload)) &&
      message.ops.all opInteractionIdsFit then
      .ok () else .error .outOfRange

theorem checkPayload_admitted (message : Reply2.Structural.Message)
    (done : checkPayload message = .ok ()) : Reply2.Structural.PayloadAdmitted message := by
  intro rows encoded
  simp only [checkPayload,encoded] at done
  split at done
  · rename_i valid
    simpa only [List.all_eq_true,decide_eq_true_eq] using (Bool.and_eq_true_iff.mp valid).1
  · contradiction

theorem checkPayload_interactionIds (message : Reply2.Structural.Message)
    (done : checkPayload message = .ok ()) :
    ∀ op ∈ message.ops, opInteractionIdsFit op = true := by
  unfold checkPayload at done
  split at done
  · contradiction
  · split at done
    · rename_i valid
      exact List.all_eq_true.mp (Bool.and_eq_true_iff.mp valid).2
    · contradiction

def project (adapter : Adapter Meta Ref CE IE) (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
    (request : Session2.Request) (candidate : Session2.Prepared spec) : Except Model.Error Projected := do
  let publicMessage ← Model.replyFields adapter.metadata spec request candidate
  let snapshot ← Model.snapshotOptional candidate
  let _ ← checkPayload publicMessage
  let publicMessage ← (Reply2.check publicMessage).mapError (fun _ => Model.Error.invalidReply)
  pure ⟨publicMessage,snapshot⟩

def needs (value : Projected) : Needs :=
  ⟨Reply2.frameSize value.publicMessage,
    match value.snapshot with | none => 0 | some snapshot => Snapshot.frameSize snapshot⟩

def narrowNeeds (value : Needs) : Except Model.Error Needs32 := do
  let publicWord ← Model.narrow value.needPublic
  let heldWord ← Model.narrow value.needHeld
  pure ⟨publicWord,heldWord⟩

theorem shape_ok_iff (candidate : Session2.Prepared spec) :
    shape candidate = .ok () ↔
      Model.normalOutcome candidate.outcome candidate.next.machine.commitId
        candidate.next.machine.generation candidate.next.machine.phase ∧
      ∀ value, candidate.snapshot = some value → Model.ModelSnapshotValid value := by
  cases checked : Model.outcome candidate.outcome candidate.next.machine.commitId
      candidate.next.machine.generation candidate.next.machine.phase with
  | error error =>
      have impossible : ¬Model.normalOutcome candidate.outcome candidate.next.machine.commitId
          candidate.next.machine.generation candidate.next.machine.phase := by
        intro normal
        obtain ⟨wire,done⟩ := (Model.outcome_success_iff _ _ _ _).mpr normal
        rw [checked] at done
        contradiction
      simp [shape,checked,impossible,bind,Except.bind]
  | ok wire =>
      have normal := (Model.outcome_success_iff _ _ _ _).mp ⟨wire,checked⟩
      cases present : candidate.snapshot with
      | none => simp [shape,checked,present,normal,bind,Except.bind]
      | some value =>
          by_cases count : value.binding.count = value.images.length
          · by_cases total : value.binding.imageBytes = Snapshot.byteTotal value.images <;>
              simp [shape,checked,present,normal,Model.ModelSnapshotValid,count,total,bind,Except.bind]
          · simp [shape,checked,present,normal,Model.ModelSnapshotValid,count,bind,Except.bind]

theorem shape_from_prepare (prior : Session2.State spec) (request : Session2.Request)
    (candidate : Session2.Prepared spec)
    (prepared : Session2.prepare spec prior request = .prepared candidate) : shape candidate = .ok () := by
  apply (shape_ok_iff candidate).mpr
  exact ⟨Model.prepare_outcome_image spec prior request candidate prepared,
    fun value present => Model.prepare_snapshot_valid spec prior request candidate value prepared present⟩

theorem snapshot_ok_valid (value : Session2.Snapshot) (message : Snapshot.Message)
    (done : Model.snapshot value = .ok message) : Snapshot.Valid message := by
  have count : value.binding.count = value.images.length := by
    by_cases equal : value.binding.count = value.images.length
    · exact equal
    · have failed := Model.snapshot_invalid_count value equal
      rw [failed] at done
      contradiction
  have total : value.binding.imageBytes = Snapshot.byteTotal value.images := by
    by_cases equal : value.binding.imageBytes = Snapshot.byteTotal value.images
    · exact equal
    · have failed := Model.snapshot_invalid_sum value count equal
      rw [failed] at done
      contradiction
  have wide := Model.snapshot_exact value message done
  have countEq := congrArg (fun value : Session2.Snapshot => value.binding.count) wide
  have totalEq := congrArg (fun value : Session2.Snapshot => value.binding.imageBytes) wide
  have imagesEq := congrArg Session2.Snapshot.images wide
  change message.binding.count.toNat = value.binding.count at countEq
  change message.binding.imageBytes.toNat = value.binding.imageBytes at totalEq
  change message.images = value.images at imagesEq
  exact ⟨countEq.trans (count.trans (congrArg List.length imagesEq).symm),
    totalEq.trans (total.trans (congrArg Snapshot.byteTotal imagesEq).symm)⟩

theorem snapshotOptional_ok_valid (candidate : Session2.Prepared spec) (message : Snapshot.Message)
    (done : Model.snapshotOptional candidate = .ok (some message)) : Snapshot.Valid message := by
  obtain ⟨value,_,mapped⟩ := Model.snapshotOptional_some candidate message done
  exact snapshot_ok_valid value message mapped

theorem project_snapshot_valid (adapter : Adapter Meta Ref CE IE)
    (request : Session2.Request) (candidate : Session2.Prepared spec) (value : Projected)
    (message : Snapshot.Message) (done : project adapter spec request candidate = .ok value)
    (present : value.snapshot = some message) : Snapshot.Valid message := by
  unfold project at done
  obtain ⟨publicMessage,_,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
  obtain ⟨snapshot,mapped,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨unit,_,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp finished
  obtain ⟨checkedMessage,_,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp finished
  change Except.ok (Projected.mk checkedMessage snapshot) = .ok value at finished
  cases finished
  change snapshot = some message at present
  rw [present] at mapped
  exact snapshotOptional_ok_valid candidate message mapped

theorem project_success_payloadAdmitted (adapter : Adapter Meta Ref CE IE)
    (request : Session2.Request) (candidate : Session2.Prepared spec) (value : Projected)
    (done : project adapter spec request candidate = .ok value) :
    Reply2.PayloadAdmitted value.publicMessage := by
  unfold project at done
  obtain ⟨message,_,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
  obtain ⟨snapshot,_,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨unit,checked,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  cases unit
  obtain ⟨semantic,semanticDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp finished
  cases finished
  have equal : semantic.fields = message := Reply2.check_sound message semantic (by
    cases h : Reply2.check message <;> simp_all [Except.mapError])
  change Reply2.Structural.PayloadAdmitted semantic.fields
  rw [equal]
  exact checkPayload_admitted message checked

theorem project_success_interactionIds (adapter : Adapter Meta Ref CE IE)
    (request : Session2.Request) (candidate : Session2.Prepared spec) (value : Projected)
    (done : project adapter spec request candidate = .ok value) :
    ∀ op ∈ value.publicMessage.fields.ops, opInteractionIdsFit op = true := by
  unfold project at done
  obtain ⟨message,_,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
  obtain ⟨snapshot,_,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨unit,checked,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  cases unit
  obtain ⟨semantic,semanticDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp finished
  cases finished
  have equal : semantic.fields = message := Reply2.check_sound message semantic (by
    cases h : Reply2.check message <;> simp_all [Except.mapError])
  change ∀ op ∈ semantic.fields.ops, opInteractionIdsFit op = true
  rw [equal]
  exact checkPayload_interactionIds message checked

theorem needs_public (value : Projected) : (needs value).needPublic = Reply2.frameSize value.publicMessage := rfl

theorem needs_absent (value : Projected) (absent : value.snapshot = none) : (needs value).needHeld = 0 := by
  simp [needs,absent]

theorem needs_present (value : Projected) (message : Snapshot.Message) (present : value.snapshot = some message) :
    (needs value).needHeld = Snapshot.frameSize message := by simp [needs,present]

theorem narrow_error_outOfRange (value : Nat) (error : Model.Error)
    (done : Model.narrow value = .error error) : error = .outOfRange := by
  unfold Model.narrow at done
  split at done <;> cases done <;> rfl

theorem narrowNeeds_exact (value : Needs) (words : Needs32) (done : narrowNeeds value = .ok words) :
    words.publicWord.toNat = value.needPublic ∧ words.heldWord.toNat = value.needHeld := by
  unfold narrowNeeds at done
  obtain ⟨publicWord,publicDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
  obtain ⟨heldWord,heldDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  change Except.ok (Needs32.mk publicWord heldWord) = .ok words at finished
  cases finished
  exact ⟨Model.narrow_exact _ _ publicDone,Model.narrow_exact _ _ heldDone⟩

theorem narrowNeeds_error_outOfRange (value : Needs) (error : Model.Error)
    (done : narrowNeeds value = .error error) : error = .outOfRange := by
  cases first : Model.narrow value.needPublic with
  | error actual =>
      have same := narrow_error_outOfRange _ _ first
      simp only [narrowNeeds,first,bind,Except.bind] at done
      cases done
      exact same
  | ok publicWord =>
      cases second : Model.narrow value.needHeld with
      | error actual =>
          have same := narrow_error_outOfRange _ _ second
          simp only [narrowNeeds,first,second,bind,Except.bind] at done
          cases done
          exact same
      | ok heldWord => simp [narrowNeeds,first,second,bind,Except.bind] at done

theorem narrowNeeds_words (publicWord heldWord : UInt32) :
    narrowNeeds ⟨publicWord.toNat,heldWord.toNat⟩ = .ok ⟨publicWord,heldWord⟩ := by
  simp [narrowNeeds,Model.narrow_word,bind,Except.bind]

theorem narrowNeeds_overflow (value : Needs)
    (large : 2^32 ≤ value.needPublic ∨ 2^32 ≤ value.needHeld) : narrowNeeds value = .error .outOfRange := by
  cases first : Model.narrow value.needPublic with
  | error error =>
      have same := narrow_error_outOfRange _ _ first
      simp [narrowNeeds,first,same,bind,Except.bind]
  | ok publicWord =>
      have publicRange : value.needPublic < 2^32 := by
        rw [← Model.narrow_exact _ _ first]
        exact UInt32.toNat_lt publicWord
      have heldLarge : 2^32 ≤ value.needHeld := large.resolve_left (by omega)
      simp [narrowNeeds,first,Model.narrow_outOfRange _ heldLarge,bind,Except.bind]
end Lakeport.Web.Entry2
