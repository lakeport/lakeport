import LakeportSession.Supervisor.Fixtures
import LakeportSession.Supervisor.Proofs
namespace LakeportSession.Supervisor.Witnesses
open Fixtures
set_option maxRecDepth 12000
set_option maxHeartbeats 2000000

theorem productive_serving_go :
    (step copying (.copied (copy copying))).directives =
      [.dispatchGo ⟨id⟩ (copy copying).token.nonce] := by decide

/-- Hand-written normal forms; the fixtures are never defined from these expectations. -/
def compactCompleted : State :=
  {initial with broker := {budget := ⟨10,60,80⟩, table := [⟨id,payload⟩], released := [id], handedOut := [id], completions := [⟨id,resultPayload⟩]}, owned := [⟨id,grant⟩], nextNonce := 4, appCommit := ⟨1⟩, presentation := ⟨1⟩, generation := 1}
def candidateBinding : Binding := ⟨⟨1⟩,11,⟨1⟩,7⟩
def activeBinding : Binding := ⟨⟨1⟩,11,⟨2⟩,7⟩
def compactReload : Reload := ⟨candidate,none,none,[],binding,artifact,[grant],none,none⟩
def compactOffered : State :=
  {compactCompleted with phase := .offered, usedCandidates := [17], usedInstances := [10,11], reload := some compactReload, flight := some ⟨⟨candidateBinding,4,.load⟩,grant,⟨0,0,0⟩,ByteArray.empty,none⟩, nextNonce := 5}
def compactLoaded : State := {compactOffered with phase := .loaded, flight := none}
def compactCutToken : Cut := ⟨5,binding,17,⟨1,0,0⟩,[id]⟩
def cutReload : Reload := {compactReload with cut := some compactCutToken}
def compactCut : State :=
  {compactLoaded with phase := .cut, reload := some cutReload, flight := some ⟨⟨binding,5,.checkpoint⟩,grant,⟨0,0,0⟩,ByteArray.empty,none⟩, nextNonce := 6}
def compactCheckpoint : Checkpoint := ⟨⟨1⟩,5,17,candidate.artifact,⟨#[30,31]⟩⟩
def checkpointReload : Reload := {cutReload with checkpoint := some compactCheckpoint}
def compactCheckpointed : State :=
  {compactCut with phase := .checkpointed, flight := some ⟨⟨candidateBinding,6,.rebuild⟩,grant,⟨0,0,0⟩,compactCheckpoint.bytes,none⟩, nextNonce := 7, reload := some checkpointReload}
def reseedClaim : RebuildClaim := ⟨true,0,0,[]⟩
def validatedReload : Reload :=
  {checkpointReload with dispositions := [.rebind id grant], patchBuffer := some 66, rebuildClaim := some reseedClaim}
def compactValidated : State :=
  {compactCheckpointed with phase := .validated, flight := none, reload := some validatedReload}
def patchGrant : Grant := ⟨0,0,0,0,ByteArray.empty,ByteArray.empty,0,0,0⟩
def compactActivated : State :=
  {compactValidated with binding := activeBinding, artifact := candidate.artifact, grants := [grant], phase := .activePendingPatch, activations := [(⟨1⟩,5,17)], flight := some ⟨⟨activeBinding,7,.rebuild⟩,patchGrant,⟨0,0,0⟩,ByteArray.empty,none⟩, nextNonce := 8}
def compactSealed : State :=
  {compactActivated with phase := .sealed, reload := none, flight := none, lastRebuildClaim := some reseedClaim, dispositions := [.rebind id grant], retiredInstances := [10]}

theorem completed_normal_form : completed = compactCompleted := by rfl

theorem edge_offered : (step compactCompleted (.offer candidate)).state = compactOffered := by rfl
theorem edge_loaded : (step compactOffered (.loaded (token compactOffered) [])).state = compactLoaded := by rfl
theorem edge_cut : (step compactLoaded .turnEnd).state = compactCut := by rfl
theorem edge_checkpointed :
    (step compactCut (.checkpoint (token compactCut) compactCheckpoint)).state = compactCheckpointed := by rfl
theorem edge_validated :
    (step compactCheckpointed (.validate (token compactCheckpointed) receipts [.rebind id grant] [] 66)).state = compactValidated := by rfl
theorem edge_activated : (step compactValidated (.activate 17 66)).state = compactActivated := by rfl
theorem edge_sealed :
    (step compactActivated (.activationAck (token compactActivated))).state = compactSealed := by rfl

theorem offered_normal_form : offered = compactOffered := by
  unfold offered reloadInitial
  rw [completed_normal_form]
  exact edge_offered

theorem loaded_normal_form : loaded = compactLoaded := by
  unfold loaded
  rw [offered_normal_form]
  exact edge_loaded

theorem cut_normal_form : cut = compactCut := by
  unfold cut
  rw [loaded_normal_form]
  exact edge_cut

theorem checkpoint_normal_form : checkpoint = compactCheckpoint := by
  unfold checkpoint
  rw [cut_normal_form]
  rfl

theorem checkpointed_normal_form : checkpointed = compactCheckpointed := by
  unfold checkpointed
  rw [cut_normal_form,checkpoint_normal_form]
  exact edge_checkpointed

theorem validated_normal_form : validated = compactValidated := by
  unfold validated
  rw [checkpointed_normal_form]
  exact edge_validated

theorem activated_normal_form : activated = compactActivated := by
  unfold activated
  rw [validated_normal_form]
  exact edge_activated

theorem sealed_normal_form : sealed = compactSealed := by
  unfold sealed
  rw [activated_normal_form]
  exact edge_sealed

def compactMessages : List Message := [
  .offer candidate, .loaded (token compactOffered) [], .turnEnd,
  .checkpoint (token compactCut) compactCheckpoint,
  .validate (token compactCheckpointed) receipts [.rebind id grant] [] 66,
  .activate 17 66, .activationAck (token compactActivated)]

theorem compact_trace : trace compactCompleted compactMessages = compactSealed := by
  simp only [compactMessages,trace,edge_offered,edge_loaded,edge_cut,
    edge_checkpointed,edge_validated,edge_activated,edge_sealed]

theorem productive_reload_phase : sealed.phase = .sealed := by rw [sealed_normal_form]; rfl
theorem productive_reload_route : sealed.binding.route.value = 2 := by rw [sealed_normal_form]; rfl

theorem productive_reload_payload : lookup sealed.broker id = some payload := by
  have initialPayload : lookup compactCompleted.broker id = some payload := by rfl
  have retained := trace_payload_retained compactCompleted compactMessages id payload initialPayload
  rw [compact_trace] at retained
  rw [sealed_normal_form]
  exact retained

/-- The original productive end-to-end proposition is unchanged. -/
theorem productive_reload_sealed : sealed.phase = .sealed ∧
    sealed.binding.route.value = 2 ∧ lookup sealed.broker id = some payload :=
  ⟨productive_reload_phase,productive_reload_route,productive_reload_payload⟩

theorem invalid_copy_exact_old :
    (step copying (.copied {copy copying with payload := resultPayload})).state = copying ∧
    (step copying (.copied {copy copying with payload := resultPayload})).directives = [] := by
  have error : (step copying (.copied {copy copying with payload := resultPayload})).error = some .stale := by decide
  have rejected : Rejected (step copying (.copied {copy copying with payload := resultPayload})) := by
    unfold Rejected
    constructor <;> simp [error]
  exact ⟨(rejection_exact_old _ _ rejected).1,(rejection_exact_old _ _ rejected).2.1⟩
end LakeportSession.Supervisor.Witnesses
