import LakeportSession.Supervisor.DriverAwaitBindingMessages
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem admitted_await_binding (s : Supervisor.State) (result : Supervisor.Result)
    (old : AwaitBinding s) (proposed : AwaitBinding result.state) : AwaitBinding (admitProposal s result).state := by
  unfold admitProposal
  dsimp only
  split
  · exact await_binding_frame result.state _ proposed rfl rfl
  · exact await_binding_frame (fault s).state _ (await_binding_fault s old) rfl rfl

theorem finish_await_binding (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (old : AwaitBinding s) (proposed : AwaitBinding result.state) : AwaitBinding (finishCore s result nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact old
  · exact await_binding_frame (admitProposal s result).state _ (admitted_await_binding s result old proposed) rfl rfl

theorem publish_await_binding (s : State) (result : Supervisor.Result) (nonce : Nat)
    (old : AwaitBinding s.core) (proposed : AwaitBinding result.state) : AwaitBinding (publish s result nonce).state.core := by
  rw [publish_core]
  exact finish_await_binding s.core result nonce old proposed

theorem resume_await_binding (s : State) (key : RetryKey) (old : AwaitBinding s.core) :
    AwaitBinding (resume s key).state.core := by
  unfold resume
  split
  · exact old
  · cases key <;> exact old

theorem remount_failure_await_binding (s : State) (token : Token) (failure : RemountFailure) (old : AwaitBinding s.core) :
    AwaitBinding (firstRemountFailure s token failure).state.core := by
  have published := publish_await_binding s (fault s.core) 0 old (await_binding_fault s.core old)
  simp only [firstRemountFailure]
  repeat' first | exact old | exact published | split | dsimp only

end LakeportSession.Supervisor.Driver
