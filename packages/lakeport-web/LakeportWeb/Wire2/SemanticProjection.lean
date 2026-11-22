import LakeportWeb.Wire2.SemanticHeader
import LakeportWeb.Session2.AckCausality
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer Session2

theorem prepare_ops_valid (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request)
    (candidate : Session2.Prepared spec) (message : Reply2.Structural.Message)
    (prepared : Session2.prepare spec prior request = .prepared candidate)
    (mapped : replyFields metadata spec request candidate = .ok message) :
    (match message.header.outcome with
     | .presented | .retired => message.ops.isEmpty
     | .noCommit _ => message.ops.isEmpty == (message.header.phase == .idle)
     | _ => true) = true := by
  have fields := reply_fields metadata spec request candidate message mapped
  have header := header_exact candidate message.header fields.1
  have out := congrArg HeaderView.outcome header
  have ph := congrArg HeaderView.phase header
  have len := CodecSupport.mapM_length op candidate.ops message.ops fields.2.1
  have empty : message.ops = [] ↔ candidate.ops = [] := by
    constructor <;> intro h
    · simpa [h] using len.symm
    · simpa [h] using len
  have shaped := prepare_candidate_shape spec prior request candidate prepared
  unfold ResultShape at shaped
  simp only [wideHeader,headerView] at out ph
  rw [← out,← ph] at shaped
  clear out ph header fields mapped prepared
  cases ho : message.header.outcome <;> cases hp : message.header.phase <;>
    simp_all [wideOutcome,widePhase,List.isEmpty_iff,empty]
  all_goals cases hOps : message.ops <;> simp_all [List.isEmpty,hp]


/-- Canonical stamping earns every raw command index through the exact projection. -/
theorem stamp_order (images : List Reply2.Structural.Presented) (commit : Nat) (bytes : List DataCodec.Bytes)
    (mapped : images.map widePresented = stampedImages commit bytes) :
    ∀ image index, (image,index) ∈ images.zipIdx → image.commitId.toNat = commit ∧ image.index.toNat = index := by
  intro image index member
  have position := List.mem_zipIdx member
  have bound : index < images.length := by omega
  have lengths := congrArg List.length mapped
  simp only [List.length_map,stampedImages,List.length_zipIdx] at lengths
  have byteBound : index < bytes.length := by omega
  have point := congrArg (fun values => values[index]?) mapped
  simp only [List.getElem?_map,stampedImages,List.getElem?_zipIdx] at point
  rw [List.getElem?_eq_getElem bound,List.getElem?_eq_getElem byteBound] at point
  simp only [Option.map_some] at point
  have exactPoint := Option.some.inj point
  have same : image = images[index] := by simpa using position.2.2
  rw [← same] at exactPoint
  have cid := congrArg (fun v : CommandImage => v.id.commitId) exactPoint
  have ix := congrArg (fun v : CommandImage => v.id.index) exactPoint
  exact ⟨cid,by simpa [widePresented] using ix⟩
end Lakeport.Web.Wire2.Model
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer Session2

theorem prepare_presented_valid (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request)
    (candidate : Session2.Prepared spec) (message : Reply2.Structural.Message)
    (prepared : Session2.prepare spec prior request = .prepared candidate)
    (mapped : replyFields metadata spec request candidate = .ok message) :
    (message.presented.isEmpty || message.header.outcome == .presented) = true ∧
    message.presented.zipIdx.all (fun (cmd,index) =>
      cmd.commitId == message.header.hostDeliveryCommit && cmd.commitId != 0 &&
      cmd.index.toNat == index && message.header.hostDeliveryCommit ≤ message.header.releasedThrough) = true := by
  have installed : Session2.step spec prior request .ok = .installed candidate := by
    simp [Session2.step,prepared,Session2.deliver]
  have exactImages := reply_presented_exact metadata spec request candidate message mapped
  by_cases empty : message.presented = []
  · simp [empty]
  have nonempty : candidate.presented ≠ [] := by
    intro emptyCandidate
    rw [emptyCandidate] at exactImages
    exact empty (List.map_eq_nil_iff.mp exactImages)
  obtain ⟨old,priorEq,generation,cid,held,_,_,_,current,outcome,_,_,watermark⟩ :=
    step_commands_only_matching_ack spec prior request .ok candidate installed nonempty
  obtain ⟨old',_,bytes,_,stamped⟩ := step_presented_images spec prior request .ok candidate cid installed outcome
  have order := stamp_order message.presented cid bytes (exactImages.trans stamped)
  obtain ⟨_,before,input,found,stateEq,outcomeEq,_,idsEq⟩ := step_installed_mirror spec prior request .ok candidate installed
  have beforeEq := projected_ready_before spec old request candidate before input (by simpa [priorEq] using found)
  have machineNonempty : (Machine.step before input).issued ≠ [] := by
    intro emptyIssued
    rw [emptyIssued] at idsEq
    exact nonempty (List.map_eq_nil_iff.mp idsEq.symm)
  have fresh := Machine.step_issued_fresh_commit before input (by rw [beforeEq]; exact old.machineInvariant) machineNonempty
  have positive : 0 < cid := by
    rw [beforeEq] at fresh
    rw [current]
    exact Nat.lt_of_le_of_lt (Nat.zero_le _) fresh
  have fields := reply_fields metadata spec request candidate message mapped
  have h := header_exact candidate message.header fields.1
  have out := congrArg HeaderView.outcome h
  have commit := congrArg HeaderView.hostDeliveryCommit h
  have released := congrArg HeaderView.releasedThrough h
  simp only [wideHeader,headerView] at out commit released
  have normal := prepare_outcome_image spec prior request candidate prepared
  have sameCommit : cid = candidate.next.machine.commitId := by simpa [outcome,normalOutcome] using normal
  have wireOutcome : message.header.outcome = .presented := by
    rw [outcome] at out
    cases ho : message.header.outcome <;> simp_all [wideOutcome]
  refine ⟨by simp [wireOutcome],List.all_eq_true.mpr ?_⟩
  intro pair member
  obtain ⟨image,index⟩ := pair
  obtain ⟨imageCommit,imageIndex⟩ := order image index member
  have eqCommit : image.commitId = message.header.hostDeliveryCommit := UInt32.toNat_inj.mp (by omega)
  have notZero : image.commitId ≠ 0 := by intro zero; rw [zero] at imageCommit; simp at imageCommit; omega
  have water : message.header.hostDeliveryCommit ≤ message.header.releasedThrough := UInt32.le_iff_toNat_le.mpr (by rw [commit,released,watermark,← sameCommit]; exact Nat.le_max_right _ _)
  have headerNotZero : message.header.hostDeliveryCommit ≠ 0 := by simpa [eqCommit] using notZero
  simp [eqCommit,headerNotZero,imageIndex,water]
end Lakeport.Web.Wire2.Model
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer Session2

theorem prepare_reply_valid (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request)
    (candidate : Session2.Prepared spec) (message : Reply2.Structural.Message)
    (prepared : Session2.prepare spec prior request = .prepared candidate)
    (mapped : replyFields metadata spec request candidate = .ok message) : message.valid = true := by
  have head := prepare_header_valid spec prior request candidate message.header prepared
    (reply_fields metadata spec request candidate message mapped).1
  have ops := prepare_ops_valid metadata spec prior request candidate message prepared mapped
  have commands := prepare_presented_valid metadata spec prior request candidate message prepared mapped
  have info : (message.appInfo.isNone || message.presented.isEmpty) = true := by
    cases hi : message.appInfo with
    | none => simp [hi]
    | some value =>
      have init := (reply_appInfo_initialize metadata spec request candidate message value mapped hi).1
      have installed : Session2.step spec prior request .ok = .installed candidate := by simp [Session2.step,prepared,Session2.deliver]
      obtain ⟨pending,_,outcome,_,_⟩ := installed_initialize_pending spec prior request .ok candidate init installed
      have bytes := (step_installed_bytes spec prior request .ok candidate installed).2.1
      have empty : candidate.presented = [] := by simpa [PublicImages,outcome] using bytes
      have rawEmpty : message.presented = [] := List.map_eq_nil_iff.mp
        ((reply_presented_exact metadata spec request candidate message mapped).trans empty)
      simp [hi,rawEmpty]
  simp only [Reply2.Structural.Message.valid,Bool.and_eq_true]
  exact ⟨⟨⟨⟨head,ops⟩,commands.1⟩,commands.2⟩,info⟩
end Lakeport.Web.Wire2.Model
