import LakeportSession.Supervisor.DriverRemountRequests
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem rejected_remount_query_frame (s : State) (token query : Token) :
    peekRemount (receive s (.rejected token)).state query =
      peekRemount (publish s (Supervisor.prepare s.core (.rejected token))).state query := by
  simp only [receive,rejectCall]
  split <;> rfl

theorem rejected_remount_directives (s : State) (token : Token) :
    (receive s (.rejected token)).directives =
      (publish s (Supervisor.prepare s.core (.rejected token))).directives := by
  simp only [receive,rejectCall]
  split <;> rfl

theorem rejected_remount_source (s : State) (response token : Token) (origins : List OriginId)
    (emitted : .remount token origins ∈ (receive s (.rejected response)).directives) :
    paused s.core = true ∧ matching s.core response = true ∧ ∃ reload, s.core.reload = some reload := by
  rw [rejected_remount_directives] at emitted
  have source := finish_authority_source s.core (Supervisor.prepare s.core (.rejected response)) 0
    (.remount token origins) token.binding emitted rfl
  simp only [Supervisor.prepare] at source
  split at source
  · rename_i correlated
    simp only [Bool.and_eq_true] at correlated
    cases retained : s.core.reload with
    | none => simp only [retained,reject,List.not_mem_nil] at source
    | some reload => exact ⟨correlated.1,correlated.2,reload,rfl⟩
  · split at source
    · cases source
    · split at source <;> cases source

/-- The implicit negative activation-response path exposes the same exact
rollback request as the explicit revert. This does not claim physical remount. -/
theorem paused_rejected_remount_request (s : State) (response token : Token) (reload : Reload)
    (inPause : paused s.core = true) (matched : matching s.core response = true)
    (retained : s.core.reload = some reload) (origins : List OriginId)
    (emitted : .remount token origins ∈ (receive s (.rejected response)).directives) :
    ∃ pub, peekRemount (receive s (.rejected response)).state token = some ⟨token,pub,[]⟩ ∧
      pub.origins = [] ∧ origins = [] := by
  have raw : Supervisor.prepare s.core (.rejected response) = reloadStep s.core (.revert reload.candidate.id) := by
    simp only [Supervisor.prepare,inPause,matched,Bool.true_and,ite_true,retained]
  rw [rejected_remount_directives,raw] at emitted
  obtain ⟨pub,query,empty,same⟩ := publish_revert_remount_request s reload.candidate.id token origins emitted
  exact ⟨pub,by rw [rejected_remount_query_frame,raw]; exact query,empty,same⟩
theorem receive_rejected_remount_request (s : State) (response token : Token) (origins : List OriginId)
    (emitted : .remount token origins ∈ (receive s (.rejected response)).directives) :
    ∃ pub, peekRemount (receive s (.rejected response)).state token = some ⟨token,pub,[]⟩ ∧
      pub.origins = [] ∧ origins = [] := by
  obtain ⟨inPause,matched,reload,retained⟩ := rejected_remount_source s response token origins emitted
  exact paused_rejected_remount_request s response token reload inPause matched retained origins emitted
end LakeportSession.Supervisor.Driver
