import LakeportSession.Supervisor.DriverCopyFreeCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem copy_free_revert (s : Supervisor.State) (id : Nat) : CopyFree (reloadStep s (.revert id)) :=
  copy_free_reload s _

theorem copy_free_ack_core (s : Supervisor.State) (pub : Publication) : CopyFree (ackCore s pub) := by
  unfold ackCore
  repeat' first
    | exact copy_free_fault s
    | exact copy_free_begin s _ _ _
    | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only

theorem copy_free_presentation_failure_core (s : Supervisor.State) (pub : Publication) : CopyFree (presentationFailedCore s pub) := by
  unfold presentationFailedCore
  repeat' first
    | exact copy_free_fault s
    | exact copy_free_begin s _ _ _
    | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only

theorem copy_free_offer_core (s : Supervisor.State) (candidate : Candidate) : CopyFree (offerCore s candidate) := by
  unfold offerCore
  repeat' first
    | exact copy_free_fault s
    | exact copy_free_begin s _ _ _
    | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only

theorem copy_free_cut_core (s : Supervisor.State)  : CopyFree (cutCore s) := by
  unfold cutCore
  repeat' first
    | exact copy_free_fault s
    | exact copy_free_begin s _ _ _
    | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only

theorem copy_free_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) : CopyFree (checkpointCore s token checkpoint) := by
  unfold checkpointCore
  repeat' first
    | exact copy_free_fault s
    | exact copy_free_begin s _ _ _
    | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only

theorem copy_free_delivery_core (s : Supervisor.State) (id : OriginId) : CopyFree (deliveryCore s id) := by
  unfold deliveryCore
  repeat' first
    | exact copy_free_fault s
    | exact copy_free_begin s _ _ _
    | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only

theorem copy_free_ack (s : Supervisor.State) (pub : Publication) : CopyFree (ack s pub) := by
  unfold ack
  repeat' first
    | exact copy_free_fault s
    | exact copy_free_begin s _ _ _
    | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only

theorem copy_free_quarantine_append (result : Supervisor.Result) (targetId : Nat) (old : CopyFree result) :
    CopyFree {result with error := some .appContractFault,directives := result.directives ++ [.quarantine targetId]} := by
  intro copy member
  rcases List.mem_append.mp member with previous | teardown
  · exact old copy previous
  · simp only [List.mem_singleton,reduceCtorEq] at teardown

theorem copy_free_prepare (s : Supervisor.State) (message : Message)
    (notRequest : ∀ origin, message ≠ .requestCopy origin) : CopyFree (Supervisor.prepare s message) := by
  cases message with
  | accepted reply => exact copy_free_accepted s reply
  | remountPrepared token generation buffer =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact copy_free_fault s
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | activate id buffer => exact copy_free_reload s (.activate id buffer)
  | drainObserver binding grant =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact copy_free_begin s _ _ _
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | input binding bytes grant =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact copy_free_begin s _ _ _
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | rejected token =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact copy_free_revert s _
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | trapped token failure =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact copy_free_revert s _
      | exact copy_free_fault s
      | exact copy_free_quarantine_append _ _ (copy_free_revert s _)
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | presentationFailed pub =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact copy_free_begin s _ _ _
      | exact copy_free_fault s
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | hostAck pub =>
    exact copy_free_ack s pub
  | presented token commit count empty =>
    exact copy_free_presented s token commit count empty
  | requestCopy origin =>
    exact False.elim (notRequest origin rfl)
  | copied copy =>
    exact copy_free_copied s copy
  | copyFailed token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | completion binding origin principal payload =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact copy_free_completion s _ _ _
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | requestDelivery origin =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact copy_free_begin s _ _ _
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | delivered token origin commit =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | observeHost binding idle transient =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | composition binding node incarnation sequence started =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | dispatchUnknown binding origin =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | remounted token =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact copy_free_begin s _ _ _
      | (solve | intro key member; dsimp only [ok,reject,candidateFault] at member; simp at member)
      | split
      | dsimp only
  | typedPlan bytes => exact copy_free_reload s _
  | abortCandidate id => exact copy_free_reload s _
  | offer candidate => exact copy_free_reload s _
  | loaded token effects => exact copy_free_reload s _
  | turnEnd => exact copy_free_reload s _
  | checkpoint token checkpoint => exact copy_free_reload s _
  | validate token receipts dispositions commands buffer claim => exact copy_free_reload s _
  | activationAck token => exact copy_free_reload s _
  | revert id => exact copy_free_reload s _

theorem copy_free_accept_core (s : Supervisor.State) (reply : Accepted) : CopyFree (acceptCore s reply) := by
  unfold acceptCore
  split
  · intro copy member
    simp only [candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member
  · exact copy_free_accepted s reply

theorem publish_copy_free (s : State) (result : Supervisor.Result) (nonce : Nat) (free : CopyFree result) :
    ∀ copy, .copyPayload copy ∉ (publish s result nonce).directives := by
  intro copy member
  exact free copy (finish_authority_source s.core result nonce (.copyPayload copy) copy.token.binding member rfl)
end LakeportSession.Supervisor.Driver
