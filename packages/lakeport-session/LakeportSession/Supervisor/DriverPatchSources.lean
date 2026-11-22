import LakeportSession.Supervisor.DriverPatchFreeCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_patch_absent_other (s : State) (message : External)
    (notAccepted : ∀ reply, message ≠ .accepted reply)
    (notRemount : ∀ token generation buffer, message ≠ .remountPrepared token generation buffer) : PatchAbsent (receive s message) := by
  cases message with
  | input binding bytes =>
    have safe := publish_patch_absent s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 (by apply patch_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_patch_absent s token
  | accepted reply =>
    exact False.elim (notAccepted reply rfl)
  | trapped token failure =>
    have safe := publish_patch_absent s (Supervisor.prepare s.core (.trapped token failure)) 0 (by apply patch_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_patch_absent s (presentationFailedCore s.core pub) 0 (patch_free_presentation_failure_core s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    exact False.elim (notRemount token generation buffer rfl)
  | hostAck pub =>
    exact start_ack_patch_absent s pub none
  | presented token commit count empty =>
    have safe := publish_patch_absent s (presentedReply s.core token commit count empty) 0 (patch_free_presented s.core _ _ _ _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_patch_absent s (copied s.core copy) copy.token.nonce (patch_free_copied s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_patch_absent s token
  | completion binding origin principal payload =>
    have safe := publish_patch_absent s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 (by apply patch_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_patch_absent s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 (by apply patch_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_patch_absent s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 (by apply patch_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_patch_absent s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 (by apply patch_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact denied_patch_absent s .stale | exact start_ack_patch_absent s _ _ | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_patch_absent s token failure
  | resume key =>
    exact resume_patch_absent s key
  | typedPlan bytes =>
    have safe := publish_patch_absent s (Supervisor.prepare s.core (.typedPlan bytes)) 0 (by apply patch_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_patch_absent s (reloadStep s.core (.abortCandidate id)) 0 (patch_free_reload s.core _ (by intros; simp))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_patch_absent s (offerCore s.core candidate) 0 (patch_free_offer_core s.core _)
    simp only [receive]
    repeat' first | exact denied_patch_absent s .stale | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_patch_absent s (reloadStep s.core (.loaded token effects)) 0 (patch_free_reload s.core _ (by intros; simp))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_patch_absent s (checkpointCore s.core token checkpoint) 0 (patch_free_checkpoint_core s.core _ _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact denied_patch_absent s .wrongPhase
    | some reload =>
      have safe := publish_patch_absent s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 (patch_free_reload s.core _ (by intros; simp))
      simp only [receive,hr]
      repeat' first | exact denied_patch_absent s .denied | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_patch_absent s (reloadStep s.core (.activationAck token)) 0 (patch_free_reload s.core _ (by intros; simp))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_patch_absent_other (s : State) (intent : Internal) (notActivate : ∀ id buffer, intent ≠ .activate id buffer) : PatchAbsent (executeInternal s intent) := by
  cases intent with
  | ack => exact retry_ack_patch_absent s
  | drain => exact drain_patch_absent s
  | delivery origin => exact delivery_patch_absent s origin
  | copy origin => exact copy_patch_absent s origin
  | cut id =>
    have safe := publish_patch_absent s (cutCore s.core) 0 (patch_free_cut_core s.core)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_patch_absent s .stale | dsimp only | split
  | activate id buffer => exact False.elim (notActivate id buffer rfl)
  | revertPending id =>
    have safe := publish_patch_absent s (reloadStep s.core (.revert id)) 0 (patch_free_reload s.core _ (by intros; simp))
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_patch_absent s .restartNeeded | dsimp only | split
  | abandonCut id =>
    have safe := publish_patch_absent s (reloadStep s.core (.abortCandidate id)) 0 (patch_free_reload s.core _ (by intros; simp))
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_patch_absent s .wrongPhase | dsimp only | split

theorem receive_patch_source (s : State) (message : External) (key : PatchKey)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈ (receive s message).directives) :
    (∃ reply, message = .accepted reply) ∨ (∃ token generation buffer, message = .remountPrepared token generation buffer) := by
  cases message with
  | accepted reply => exact Or.inl ⟨reply,rfl⟩
  | remountPrepared token generation buffer => exact Or.inr ⟨token,generation,buffer,rfl⟩
  | _ =>
    refine False.elim (receive_patch_absent_other s _ ?_ ?_ key emitted) <;> intros <;> simp

theorem internal_patch_source (s : State) (intent : Internal) (key : PatchKey)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈ (executeInternal s intent).directives) :
    ∃ id buffer, intent = .activate id buffer := by
  cases intent with
  | activate id buffer => exact ⟨id,buffer,rfl⟩
  | _ => refine False.elim (internal_patch_absent_other s _ ?_ key emitted) <;> intros <;> simp

end LakeportSession.Supervisor.Driver
