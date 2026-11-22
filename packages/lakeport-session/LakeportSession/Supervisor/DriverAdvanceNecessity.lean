import LakeportSession.Supervisor.DriverAdvanceSeam
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Necessary conditions: whenever an intent executes without error, its kernel
guards held. These inversions underlie `stop_is_maximal`. All states. -/

theorem reject_error (c : Supervisor.State) (e : Error) : (reject c e).error = some e := rfl
theorem denied_error (s : State) (e : Error) : (denied s e).error = some e := rfl

theorem begin_inv (c : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (g : Grant)
    (h : (beginCall c purpose bytes g).error = none) :
    c.flight = none ∧ c.copying = none ∧ (c.remountBarrier && purpose != .presentationAck) = false ∧ paused c = false ∧
    barredInstance c c.binding.instanceId = false ∧
    capacity c (if purpose == .input || purpose == .delivery || purpose == .drainObserver then grantReservation g else ⟨0,0,0⟩) = true := by
  unfold beginCall at h
  by_cases busy : (c.flight.isSome || c.copying.isSome || (c.remountBarrier && purpose != .presentationAck) || paused c ||
      barredInstance c c.binding.instanceId) = true
  · rw [ite_eq_left busy,reject_error] at h
    cases h
  · rw [ite_eq_right busy] at h
    by_cases full : (!capacity c (if purpose == .input || purpose == .delivery || purpose == .drainObserver then grantReservation g else ⟨0,0,0⟩)) = true
    · rw [ite_eq_left full,reject_error] at h
      cases h
    · simp only [Bool.or_eq_true,not_or,Bool.not_eq_true] at busy
      obtain ⟨⟨⟨⟨nf,nc⟩,nbar⟩,np⟩,nb⟩ := busy
      refine ⟨?_,?_,nbar,np,nb,by simpa using full⟩
      · cases hf : c.flight with
        | none => rfl
        | some _ => rw [hf] at nf; cases nf
      · cases hc : c.copying with
        | none => rfl
        | some _ => rw [hc] at nc; cases nc

/-- Generic driver wrapper: a clean wrapper result implies a clean publication. -/
theorem wrapped_error (r : Result) (k : Result → Result) (h : (if r.error.isSome then r else k r).error = none)
    (keep : (k r).error = r.error) : r.error = none := by
  split at h
  · exact h
  · rw [keep] at h; exact h

theorem ack_inv (s : State) (h : (executeInternal s .ack).error = none) :
    ∃ retry, s.retries.ack = some retry ∧ retry.status = .ready ∧ retry.attemptsIssued < s.profile.maxAckAttempts ∧
      keyLive s retry.key = true ∧ s.core.flight = none ∧ s.core.copying = none ∧ capacity s.core ⟨0,0,0⟩ = true := by
  simp only [executeInternal,retryAck] at h
  split at h
  · rw [denied_error] at h; cases h
  · rename_i retry stored
    split at h
    · rw [denied_error] at h; cases h
    · rename_i guard
      simp only [Bool.or_eq_true,not_or,bne_iff_ne,ne_eq,Classical.not_not,decide_eq_true_eq,Bool.not_eq_true,
        Nat.not_le] at guard
      have published : (publish s (ackCore s.core retry.publication)).error = none := by
        split at h
        · exact h
        · split at h <;> exact h
      have kernel := publish_error_none s _ 0 published
      unfold ackCore at kernel
      split at kernel
      · rw [reject_error] at kernel; cases kernel
      · obtain ⟨nf,nc,_,_,_,cap⟩ := begin_inv _ _ _ _ kernel
        refine ⟨retry,stored,guard.1.1,guard.1.2,?_,nf,nc,?_⟩
        · simpa using guard.2
        · simpa using cap

theorem drain_inv (s : State) (h : (executeInternal s .drain).error = none) :
    s.drainsLeft ≠ 0 ∧
    (s.retries.drain = none ∨ ∃ retry, s.retries.drain = some retry ∧ retry.status = .ready ∧
      retry.attemptsIssued < s.profile.maxDrainAttempts ∧ keyLive s retry.key = true) ∧
    s.core.grants.contains s.profile.observerGrant = true ∧ s.core.awaiting = none ∧ s.core.observerQueueEmpty = false ∧
    s.core.flight = none ∧ s.core.copying = none ∧ s.core.remountBarrier = false ∧ paused s.core = false ∧
    barredInstance s.core s.core.binding.instanceId = false ∧
    capacity s.core (grantReservation s.profile.observerGrant) = true := by
  simp only [executeInternal,startDrain] at h
  split at h
  · rw [denied_error] at h; cases h
  · rename_i budget
    split at h
    · rw [denied_error] at h; cases h
    · rename_i count issued
      have slot : s.retries.drain = none ∨ ∃ retry, s.retries.drain = some retry ∧ retry.status = .ready ∧
          retry.attemptsIssued < s.profile.maxDrainAttempts ∧ keyLive s retry.key = true := by
        cases hd : s.retries.drain with
        | none => exact Or.inl rfl
        | some retry =>
          rw [hd] at issued
          simp only at issued
          split at issued
          · rename_i guard
            simp only [Bool.and_eq_true,beq_iff_eq,decide_eq_true_eq] at guard
            exact Or.inr ⟨retry,rfl,guard.1.1,guard.1.2,guard.2⟩
          · cases issued
      have published : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).error = none := by
        split at h
        · exact h
        · split at h <;> exact h
      have kernel := publish_error_none s _ 0 published
      simp only [Supervisor.prepare,bne_self_eq_false,Bool.false_eq_true,ite_false] at kernel
      split at kernel
      · rw [reject_error] at kernel; cases kernel
      · rename_i guards
        simp only [Bool.or_eq_true,not_or,Bool.not_eq_true',Option.isSome_iff_ne_none,ne_eq,Classical.not_not] at guards
        have begun : (beginCall s.core .drainObserver ByteArray.empty s.profile.observerGrant).error = none := by
          split at kernel
          · exact kernel
          · exact kernel
        obtain ⟨nf,nc,nbar,np,nb,cap⟩ := begin_inv _ _ _ _ begun
        refine ⟨by simpa using budget,slot,?_,guards.1.2,by simpa using guards.2,nf,nc,?_,np,nb,by simpa using cap⟩
        · simpa using guards.1.1
        · simpa using nbar

theorem delivery_inv (s : State) (id : OriginId) (h : (executeInternal s (.delivery id)).error = none) :
    ((s.retries.delivery = none ∧ deliveryHead s.core = some id) ∨ ∃ retry, s.retries.delivery = some retry ∧
      retry.origin = id ∧ retry.status = .ready ∧ retry.attemptsIssued < s.profile.maxDeliveryAttempts ∧
      keyLive s retry.deliveryKey = true) ∧
    s.core.awaiting = none ∧ s.core.observerQueueEmpty = true ∧
    (∃ o, s.core.owned.find? (fun o => o.origin == id) = some o ∧ capacity s.core (grantReservation o.grant) = true) ∧
    s.core.flight = none ∧ s.core.copying = none ∧ s.core.remountBarrier = false ∧ paused s.core = false ∧
    barredInstance s.core s.core.binding.instanceId = false := by
  simp only [executeInternal,startDelivery] at h
  split at h
  · rw [denied_error] at h; cases h
  · rename_i count issued
    have slot : (s.retries.delivery = none ∧ deliveryHead s.core = some id) ∨ ∃ retry, s.retries.delivery = some retry ∧
        retry.origin = id ∧ retry.status = .ready ∧ retry.attemptsIssued < s.profile.maxDeliveryAttempts ∧
        keyLive s retry.deliveryKey = true := by
      cases hd : s.retries.delivery with
      | none =>
        rw [hd] at issued
        simp only at issued
        split at issued
        · rename_i head
          exact Or.inl ⟨rfl,by simpa using head⟩
        · cases issued
      | some retry =>
        rw [hd] at issued
        simp only at issued
        split at issued
        · rename_i guard
          simp only [Bool.and_eq_true,beq_iff_eq,decide_eq_true_eq] at guard
          exact Or.inr ⟨retry,rfl,guard.1.1.1,guard.1.1.2,guard.1.2,guard.2⟩
        · cases issued
    have published : (publish s (deliveryCore s.core id)).error = none := by
      split at h
      · exact h
      · split at h <;> exact h
    have kernel := publish_error_none s _ 0 published
    unfold deliveryCore at kernel
    split at kernel
    · rw [reject_error] at kernel; cases kernel
    · rename_i busy
      split at kernel
      · rw [reject_error] at kernel; cases kernel
      · split at kernel
        · rename_i o p owner completion
          split at kernel
          · rw [reject_error] at kernel; cases kernel
          · have begun : (beginCall s.core .delivery p.body o.grant).error = none := by
              dsimp only at kernel
              split at kernel
              · exact kernel
              · exact kernel
            obtain ⟨nf,nc,nbar,np,nb,cap⟩ := begin_inv _ _ _ _ begun
            simp only [Bool.or_eq_true,not_or,Option.isSome_iff_ne_none,ne_eq,Classical.not_not,Bool.not_eq_true] at busy
            refine ⟨slot,busy.1,by simpa using busy.2,⟨o,owner,by simpa using cap⟩,nf,nc,by simpa using nbar,np,nb⟩
        · rw [reject_error] at kernel; cases kernel

theorem copy_inv (s : State) (id : OriginId) (h : (executeInternal s (.copy id)).error = none) :
    (s.retries.copy = none ∨ ∃ retry, s.retries.copy = some retry ∧ retry.origin = id ∧ retry.status = .ready ∧
      retry.attemptsIssued < s.profile.maxCopyAttempts ∧ keyLive s retry.copyKey = true) ∧
    copyHead s.core = some id ∧ paused s.core = false ∧ barredInstance s.core s.core.binding.instanceId = false ∧
    s.core.flight = none ∧ s.core.copying = none ∧ s.core.awaiting = none ∧ s.core.remountBarrier = false := by
  simp only [executeInternal,startCopy] at h
  split at h
  · rw [denied_error] at h; cases h
  · rename_i count issued
    have slot : s.retries.copy = none ∨ ∃ retry, s.retries.copy = some retry ∧ retry.origin = id ∧ retry.status = .ready ∧
        retry.attemptsIssued < s.profile.maxCopyAttempts ∧ keyLive s retry.copyKey = true := by
      cases hd : s.retries.copy with
      | none => exact Or.inl rfl
      | some retry =>
        rw [hd] at issued
        simp only at issued
        split at issued
        · rename_i guard
          simp only [Bool.and_eq_true,beq_iff_eq,decide_eq_true_eq] at guard
          exact Or.inr ⟨retry,rfl,guard.1.1.1,guard.1.1.2,guard.1.2,guard.2⟩
        · cases issued
    have published : (publish s (requestCopy s.core id)).error = none := by
      split at h
      · exact h
      · split at h <;> exact h
    have kernel := publish_error_none s _ 0 published
    unfold requestCopy at kernel
    split at kernel
    · rw [reject_error] at kernel; cases kernel
    · rename_i busy
      split at kernel
      · rw [reject_error] at kernel; cases kernel
      · rename_i head
        simp only [Bool.or_eq_true,not_or,Bool.not_eq_true,Bool.not_eq_false,idle,Bool.and_eq_true,Bool.not_eq_true',Option.isNone_iff_eq_none] at busy
        obtain ⟨⟨nb,np⟩,⟨⟨nf,nc⟩,aw⟩,nbar⟩ := busy
        simp only [Bool.not_eq_true,bne_eq_false_iff_eq] at head
        exact ⟨slot,head,np,nb,nf,nc,aw,nbar⟩

theorem cut_inv (s : State) (id : Nat) (h : (executeInternal s (.cut id)).error = none) :
    ∃ r snapshot, s.core.reload = some r ∧ s.profileSnapshot = some snapshot ∧ id = r.candidate.id ∧
      snapshotMatches s snapshot = true ∧ barredInstance s.core s.core.binding.instanceId = false ∧
      barredInstance s.core r.candidate.instanceId = false ∧ s.core.phase = .loaded ∧ s.core.flight = none ∧
      s.core.copying = none ∧ s.core.awaiting = none ∧ s.core.remountBarrier = false ∧ s.core.observerQueueEmpty = true ∧
      s.core.hostIdle = true ∧ s.core.composing = false ∧ s.core.transient = false := by
  simp only [executeInternal] at h
  split at h
  · rename_i r snapshot stored snap
    split at h
    · rw [denied_error] at h; cases h
    · rename_i guard
      simp only [Bool.or_eq_true,not_or,bne_iff_ne,ne_eq,Classical.not_not,Bool.not_eq_true] at guard
      have kernel := publish_error_none s _ 0 h
      unfold cutCore at kernel
      rw [stored] at kernel
      simp only at kernel
      split at kernel
      · rw [reject_error] at kernel; cases kernel
      · rename_i busy
        simp only [Bool.or_eq_true,not_or,Bool.not_eq_true,Bool.not_eq_false,bne_iff_ne,ne_eq,Classical.not_not,idle,Bool.and_eq_true,Bool.not_eq_true',Option.isNone_iff_eq_none] at busy
        obtain ⟨⟨⟨⟨⟨⟨⟨nb,nbc⟩,phase⟩,⟨⟨⟨nf,nc⟩,aw⟩,nbar⟩⟩,queue⟩,host⟩,comp⟩,tr⟩ := busy
        exact ⟨r,snapshot,stored,snap,guard.1.symm,(by simpa using guard.2),nb,nbc,phase,nf,nc,aw,nbar,queue,host,comp,tr⟩
  · rw [denied_error] at h; cases h

theorem activate_inv (s : State) (id buffer : Nat) (h : (executeInternal s (.activate id buffer)).error = none) :
    ∃ r snapshot cut, s.core.reload = some r ∧ s.profileSnapshot = some snapshot ∧ r.cut = some cut ∧
      r.patchBuffer = some buffer ∧ id = r.candidate.id ∧ snapshotMatches s snapshot = true ∧
      snapshot.offeredFrom = s.core.binding ∧ snapshot.oldProfile = s.profile ∧
      snapshot.candidateProfile.valid r.candidate.grants = true ∧
      barredInstance s.core s.core.binding.instanceId = false ∧ barredInstance s.core r.candidate.instanceId = false ∧
      s.core.phase = .validated ∧ cut.binding = s.core.binding ∧ cut.watermark = watermark s.core ∧
      cut.openOrigins = openOrigins s.core ∧
      s.core.activations.contains (s.core.binding.session,cut.nonce,r.candidate.id) = false ∧
      s.core.flight = none ∧ s.core.copying = none ∧ s.core.awaiting = none ∧ s.core.remountBarrier = false ∧
      s.core.composing = false ∧ s.core.hostIdle = true ∧ s.core.transient = false ∧ s.core.observerQueueEmpty = true := by
  simp only [executeInternal] at h
  split at h
  · rename_i r snapshot stored snap
    split at h
    · rw [denied_error] at h; cases h
    · rename_i guard
      simp only [Bool.or_eq_true,not_or,bne_iff_ne,ne_eq,Classical.not_not,Bool.not_eq_true,Bool.not_eq_false'] at guard
      obtain ⟨⟨⟨⟨hid,hmatch⟩,offered⟩,oldProfile⟩,valid⟩ := guard
      have kernel := publish_error_none s _ 0 h
      simp only [reloadStep,stored] at kernel
      split at kernel
      · rw [reject_error] at kernel; cases kernel
      · rename_i cut hcut
        split at kernel
        · rw [reject_error] at kernel; cases kernel
        · rename_i stale
          simp only [Bool.or_eq_true,not_or,Bool.not_eq_true,Bool.not_eq_false,bne_iff_ne,ne_eq,Classical.not_not,idle,Bool.and_eq_true,Bool.not_eq_true',Option.isNone_iff_eq_none] at stale
          obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨nb,nbc⟩,phase⟩,hbuf⟩,_⟩,cb⟩,wm⟩,oo⟩,fresh⟩,⟨⟨⟨nf,nc⟩,aw⟩,nbar⟩⟩,comp⟩,host⟩,tr⟩,queue⟩ := stale
          exact ⟨r,snapshot,cut,stored,snap,hcut,hbuf,hid.symm,hmatch,offered,oldProfile,valid,nb,nbc,phase,cb,wm,oo,
            (by simpa [hid] using fresh),nf,nc,aw,nbar,comp,host,tr,queue⟩
  · rw [denied_error] at h; cases h

theorem revert_inv (s : State) (id : Nat) (h : (executeInternal s (.revertPending id)).error = none) :
    ∃ r snapshot, s.core.reload = some r ∧ s.profileSnapshot = some snapshot ∧ id = r.candidate.id ∧
      snapshotMatches s snapshot = true ∧ s.core.phase = .activePendingPatch ∧
      barredInstance s.core r.oldBinding.instanceId = false := by
  simp only [executeInternal] at h
  split at h
  · cases h
  · rename_i snapshot snap
    split at h
    · cases h
    · rename_i hmatch
      have kernel := publish_error_none s _ 0 h
      simp only [reloadStep] at kernel
      split at kernel
      · rw [reject_error] at kernel; cases kernel
      · rename_i r stored
        split at kernel
        · rw [reject_error] at kernel; cases kernel
        · rename_i guard
          split at kernel
          · rw [reject_error] at kernel; cases kernel
          · rename_i nbo
            simp only [Bool.or_eq_true,not_or,bne_iff_ne,ne_eq,Classical.not_not] at guard
            exact ⟨r,snapshot,stored,snap,guard.2,(by simpa using hmatch),guard.1,(by simpa using nbo)⟩

theorem abandon_inv (s : State) (id : Nat) (h : (executeInternal s (.abandonCut id)).error = none) :
    ∃ r, s.core.reload = some r ∧ id = r.candidate.id ∧ s.core.phase = .cut ∧ s.core.flight = none := by
  simp only [executeInternal] at h
  split at h
  · rw [denied_error] at h; cases h
  · rename_i guard
    simp only [Bool.or_eq_true,not_or,bne_iff_ne,ne_eq,Classical.not_not,Option.isSome_iff_ne_none] at guard
    have kernel := publish_error_none s _ 0 h
    simp only [reloadStep] at kernel
    split at kernel
    · rw [reject_error] at kernel; cases kernel
    · rename_i r stored
      split at kernel
      · rw [reject_error] at kernel; cases kernel
      · rename_i ok
        simp only [Bool.or_eq_true,not_or,bne_iff_ne,ne_eq,Classical.not_not] at ok
        exact ⟨r,stored,ok.1.symm,guard.1,guard.2⟩

end LakeportSession.Supervisor.Driver
