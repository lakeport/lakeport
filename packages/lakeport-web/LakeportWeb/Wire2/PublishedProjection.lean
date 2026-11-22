import LakeportWeb.Wire2.ProjectionLaws
import LakeportWeb.Wire2.HeaderProjection
import LakeportWeb.Wire2.OpProjection
import LakeportWeb.Wire2.SnapshotLaws
import LakeportWeb.Session2.AppPublic
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer

theorem reply_header_exact (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (message : Reply2.Structural.Message)
    (projected : replyFields metadata spec request candidate = .ok message) :
    wideHeader message.header = headerView candidate :=
  header_exact candidate message.header (reply_fields metadata spec request candidate message projected).1

private theorem mapped_meaning (forward : α → Except ε β) (source : α → γ) (wire : β → γ)
    (one : ∀ value image, forward value = .ok image → wire image = source value)
    (values : List α) (images : List β) (done : values.mapM forward = .ok images) :
    images.map wire = values.map source := by
  induction values generalizing images with
  | nil => change Except.ok [] = .ok images at done; cases done; rfl
  | cons value values ih =>
      simp only [List.mapM_cons] at done
      obtain ⟨image,first,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      obtain ⟨tail,rest,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      change Except.ok (image::tail) = .ok images at finished
      cases finished
      simp [one value image first,ih tail rest]

theorem reply_ops_exact (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (message : Reply2.Structural.Message)
    (projected : replyFields metadata spec request candidate = .ok message) :
    message.ops.map wideOp = candidate.ops.map opView :=
  mapped_meaning op opView wideOp op_exact _ _ (reply_fields metadata spec request candidate message projected).2.1

theorem op_list_injective (left right : List Host.Op) (same : left.map opView = right.map opView) : left = right := by
  induction left generalizing right with
  | nil => cases right <;> simp_all
  | cons left tail ih => cases right with
    | nil => contradiction
    | cons right rest =>
        have pieces := List.cons.inj same
        have first := opView_injective left right pieces.1
        have last := ih rest pieces.2
        simp [first,last]

theorem reply_header_consumption (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (message : Reply2.Structural.Message)
    (projected : replyFields metadata spec request candidate = .ok message) :
    message.header.inputConsumed = candidate.inputConsumed := by
  exact congrArg HeaderView.inputConsumed (reply_header_exact metadata spec request candidate message projected)

theorem installed_reply_readiness (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (verdict : Session2.EncodeVerdict) (candidate : Session2.Prepared spec)
    (message : Reply2.Structural.Message) (installed : Session2.step spec prior request verdict = .installed candidate)
    (projected : replyFields metadata spec request candidate = .ok message) :
    wideReadiness message.header.readiness = spec.producer.readiness candidate.next.machine.domain := by
  have fields := congrArg HeaderView.readiness (reply_header_exact metadata spec request candidate message projected)
  exact fields.trans (Session2.step_readiness spec prior request verdict candidate installed)

theorem snapshotOptional_some (candidate : Session2.Prepared spec) (image : Snapshot.Message)
    (done : snapshotOptional candidate = .ok (some image)) :
    ∃ value, candidate.snapshot = some value ∧ snapshot value = .ok image := by
  unfold snapshotOptional at done
  cases present : candidate.snapshot with
  | none => simp [present,Option.mapM] at done
  | some value =>
      rw [present,Option.mapM_some] at done
      cases projected : snapshot value with
      | error error => simp [projected,Except.map] at done
      | ok result =>
          rw [projected] at done
          change Except.ok (some result) = .ok (some image) at done
          cases done
          exact ⟨value,rfl,projected⟩

theorem installed_snapshot_code_valid (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (verdict : Session2.EncodeVerdict) (candidate : Session2.Prepared spec)
    (image : Snapshot.Message) (installed : Session2.step spec prior request verdict = .installed candidate)
    (projected : snapshotOptional candidate = .ok (some image)) : Snapshot.Valid image := by
  obtain ⟨value,present,mapped⟩ := snapshotOptional_some candidate image projected
  have valid := installed_snapshot_valid spec prior request verdict candidate value installed present
  have wide := snapshot_exact value image mapped
  rw [← wide] at valid
  exact valid

/-- Exact original request coordinates and canonical installed held images;
    no caller-supplied Images premise or originating-class lookup occurs. -/
theorem installed_snapshot_projection (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (verdict : Session2.EncodeVerdict) (candidate : Session2.Prepared spec)
    (image : Snapshot.Message) (commit : Nat) (mode : spec.mode = .coordinator)
    (installed : Session2.step spec prior request verdict = .installed candidate)
    (committed : candidate.outcome = .committed commit)
    (projected : snapshotOptional candidate = .ok (some image)) :
    ∃ held, candidate.next.machine.held = some held ∧ held.commitId = commit ∧
      Session2.commonImages spec.assignedImage (Session2.assignedTerms held.commitId held.commands) = .ok image.images ∧
      wideBinding image.binding = ⟨request.epoch,request.transportSeq,candidate.next.machine.generation,commit,
        spec.appCommit candidate.next.machine.domain,held.commands.length,Producer.CommandBytes.byteTotal image.images⟩ := by
  obtain ⟨value,present,mapped⟩ := snapshotOptional_some candidate image projected
  obtain ⟨actual,held,actualPresent,heldEq,commitEq,images,binding⟩ :=
    Session2.step_committed_snapshot_original spec prior request verdict candidate commit mode installed committed
  have same : actual = value := Option.some.inj (actualPresent.symm.trans present)
  subst actual
  have wide := snapshot_exact value image mapped
  have imageEq : image.images = value.images := congrArg Session2.Snapshot.images wide
  have bindingEq : wideBinding image.binding = value.binding := congrArg Session2.Snapshot.binding wide
  refine ⟨held,heldEq,commitEq,?_,?_⟩
  · simpa only [imageEq] using images
  · rw [bindingEq,binding,imageEq]

theorem installed_public_snapshot_absent (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (verdict : Session2.EncodeVerdict) (candidate : Session2.Prepared spec)
    (mode : spec.mode = .publicOnly) (installed : Session2.step spec prior request verdict = .installed candidate) :
    snapshotOptional candidate = .ok none ∧ Snapshot.encodeOptional none = .ok [] := by
  have absent := Session2.step_public_snapshot_absent spec prior request verdict candidate mode installed
  exact ⟨by simp [snapshotOptional,absent,Option.mapM],rfl⟩

section ConcreteApp
variable {s : App.Schema} {plan : App.RuntimePlan s} {companion : Producer.Companion s plan}
  {mounted : Producer.CommandBytes.Mounted s} {descriptor : DataCodec.Bytes} {profile : Session2.Profile}
  {fuel : Nat} {selectedMode : Session2.Mode}
local notation "configured" => Session2.App.specification s plan companion mounted descriptor profile fuel selectedMode

theorem app_named_header_consumed (old : Session2.Ready configured) (request : Session2.Request)
    (verdict : Session2.EncodeVerdict) (id : Nat) (bytes : DataCodec.Bytes)
    (payload : request.payload = .named id bytes) (candidate : Session2.Prepared configured) (message : Reply2.Structural.Message)
    (installed : Session2.step configured (.ready old) request verdict = .installed candidate)
    (projected : replyFields appMetadata configured request candidate = .ok message) : message.header.inputConsumed = true :=
  (reply_header_consumption appMetadata configured request candidate message projected).trans
    (Session2.App.public_named_consumed old request verdict id bytes payload candidate installed)

theorem app_drain_header_unconsumed (old : Session2.Ready configured) (request : Session2.Request)
    (verdict : Session2.EncodeVerdict) (payload : request.payload = .drain)
    (candidate : Session2.Prepared configured) (message : Reply2.Structural.Message)
    (installed : Session2.step configured (.ready old) request verdict = .installed candidate)
    (projected : replyFields appMetadata configured request candidate = .ok message) : message.header.inputConsumed = false :=
  (reply_header_consumption appMetadata configured request candidate message projected).trans
    (Session2.App.public_drain_unconsumed old request verdict payload candidate installed)
end ConcreteApp
end Lakeport.Web.Wire2.Model
