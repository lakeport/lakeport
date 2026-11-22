import LakeportSession.Supervisor.DriverAdvanceKeyLive
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! M09 public checked-boot theorem. -/

/-- Every waiting retry key on a checked-boot trace is live. -/
theorem boot_trace_waiting_keys_live (initial : State) (events : List Event) (checked : CheckedBoot initial)
    (key : RetryKey) (waiting : key ∈ waitingKeys (trace initial events)) : keyLive (trace initial events) key = true := by
  have rf := boot_trace_record_frame initial events checked
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  have slots := boot_trace_slots_live b a g bu c p ge q h po j pr initial events booted
  have await := boot_trace_await_binding b a g bu c p ge q h po j pr initial events booted
  simp only [waitingKeys,List.mem_append,List.mem_map,List.mem_filter,Option.mem_toList,beq_iff_eq] at waiting
  rcases waiting with ((⟨r,⟨hr,_⟩,rfl⟩ | ⟨r,⟨hr,_⟩,rfl⟩) | ⟨r,⟨hr,_⟩,rfl⟩) | ⟨r,⟨hr,_⟩,rfl⟩
  · obtain ⟨nb,np⟩ := rf.live (Or.inl (by simp [hr]))
    have bind := rf.ack r hr
    have nonce := (boot_trace_ack_history_bounds b a g bu c p ge q h po j pr initial events booted r hr).2.2
    have aw := slots.ack r hr
    have pb := await r.publication aw
    have leg : (!(trace initial events).core.remountBarrier || (trace initial events).remountLeg == .evidenced) = true := by
      cases hb : (trace initial events).core.remountBarrier
      · rfl
      · simp [(rf.barrier hb).2.2.2 (by simp [hr])]
    simp [keyLive,AckRetry.key,RetryKey.binding,RetryKey.nonce,bind,nonce,nb,np,aw,pb,leg]
  · obtain ⟨nb,np⟩ := rf.live (Or.inr (Or.inl (by simp [hr])))
    have bind := rf.drain r hr
    have nonce := (boot_trace_managed_history_bounds b a g bu c p ge q h po j pr initial events booted .observer
      (observerRetryRecord r) (by simp [managedRetry,hr])).2
    have nbar : (trace initial events).core.remountBarrier = false := by
      cases hb : (trace initial events).core.remountBarrier
      · rfl
      · rw [(rf.barrier hb).1] at hr; cases hr
    have queue := (rf.drainCtx (by simp [hr])).1
    simp [keyLive,DrainRetry.key,RetryKey.binding,RetryKey.nonce,bind,nb,np,nbar,queue]
    simpa [observerRetryRecord] using nonce
  · obtain ⟨nb,np⟩ := rf.live (Or.inr (Or.inr (Or.inl (by simp [hr]))))
    have bind := (rf.delivery r hr).1
    have nonce := (boot_trace_managed_history_bounds b a g bu c p ge q h po j pr initial events booted .delivery
      (originRetryRecord r) (by simp [managedRetry,hr])).2
    have nbar : (trace initial events).core.remountBarrier = false := by
      cases hb : (trace initial events).core.remountBarrier
      · rfl
      · rw [(rf.barrier hb).2.1] at hr; cases hr
    have dl := slots.delivery r hr
    simp only [deliveryLive,Bool.and_eq_true,Bool.not_eq_true'] at dl
    simp [keyLive,OriginRetry.deliveryKey,RetryKey.binding,RetryKey.nonce,bind,nb,np,nbar,dl]
    exact ⟨by simpa [originRetryRecord] using nonce,by simpa using dl.1.2⟩
  · obtain ⟨nb,np⟩ := rf.live (Or.inr (Or.inr (Or.inr (by simp [hr]))))
    have bind := rf.copy r hr
    have nonce := (boot_trace_managed_history_bounds b a g bu c p ge q h po j pr initial events booted .copy
      (originRetryRecord r) (by simp [managedRetry,hr])).2
    have nbar : (trace initial events).core.remountBarrier = false := by
      cases hb : (trace initial events).core.remountBarrier
      · rfl
      · rw [(rf.barrier hb).2.2.1] at hr; cases hr
    have el := slots.copy r hr
    simp [keyLive,OriginRetry.copyKey,RetryKey.binding,RetryKey.nonce,bind,nb,np,nbar,el]
    simpa [originRetryRecord] using nonce

/-- M09 equivalence: on every checked-boot trace the readiness port's liveness
filter is the identity, so dropping it (`M09`) cannot change any reachable result. -/
theorem boot_trace_pending_keys_exact (initial : State) (events : List Event) (checked : CheckedBoot initial) :
    pendingRetryKeys (trace initial events) = waitingKeys (trace initial events) := by
  unfold pendingRetryKeys
  exact List.filter_eq_self.mpr (fun key member => boot_trace_waiting_keys_live initial events checked key member)

end LakeportSession.Supervisor.Driver
