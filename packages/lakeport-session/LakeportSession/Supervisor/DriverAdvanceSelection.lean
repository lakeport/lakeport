import LakeportSession.Supervisor.DriverAdvanceReloadRuns
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Exact inversion of the selector: every `.run` selection carries the full
conditions under which the selected intent is issued. All states, no boot premise. -/

/-- The selector conditions of each selectable intent (besides no pending call/copy). -/
inductive Selected (s : State) : Internal → Prop where
  | revert (r : Reload) (snapshot : ProfileSnapshot) (stored : s.core.reload = some r)
      (snap : s.profileSnapshot = some snapshot) (hmatch : snapshotMatches s snapshot = true)
      (phase : s.core.phase = .activePendingPatch) (nbo : barredInstance s.core r.oldBinding.instanceId = false) :
      Selected s (.revertPending r.candidate.id)
  | abandon (r : Reload) (stored : s.core.reload = some r) (phase : s.core.phase = .cut) :
      Selected s (.abandonCut r.candidate.id)
  | ack (retry : AckRetry) (stored : s.retries.ack = some retry) (ready : retry.status = .ready)
      (within : retry.attemptsIssued < s.profile.maxAckAttempts) (live : keyLive s retry.key = true)
      (cap : capacity s.core ⟨0,0,0⟩ = true) : Selected s .ack
  | activate (r : Reload) (snapshot : ProfileSnapshot) (cut : Cut) (buffer : Nat)
      (stored : s.core.reload = some r) (snap : s.profileSnapshot = some snapshot) (hcut : r.cut = some cut)
      (hbuf : r.patchBuffer = some buffer) (hmatch : snapshotMatches s snapshot = true)
      (offered : snapshot.offeredFrom = s.core.binding) (oldProfile : snapshot.oldProfile = s.profile)
      (valid : snapshot.candidateProfile.valid r.candidate.grants = true)
      (nb : barredInstance s.core s.core.binding.instanceId = false) (nbc : barredInstance s.core r.candidate.instanceId = false)
      (phase : s.core.phase = .validated) (cb : cut.binding = s.core.binding) (wm : cut.watermark = watermark s.core)
      (oo : cut.openOrigins = openOrigins s.core)
      (fresh : s.core.activations.contains (s.core.binding.session,cut.nonce,r.candidate.id) = false)
      (aw : s.core.awaiting = none) (nbar : s.core.remountBarrier = false)
      (comp : s.core.composing = false) (host : s.core.hostIdle = true) (tr : s.core.transient = false)
      (queue : s.core.observerQueueEmpty = true) : Selected s (.activate r.candidate.id buffer)
  | cut (r : Reload) (snapshot : ProfileSnapshot)
      (stored : s.core.reload = some r) (snap : s.profileSnapshot = some snapshot) (hmatch : snapshotMatches s snapshot = true)
      (nb : barredInstance s.core s.core.binding.instanceId = false) (nbc : barredInstance s.core r.candidate.instanceId = false)
      (phase : s.core.phase = .loaded) (aw : s.core.awaiting = none)
      (nbar : s.core.remountBarrier = false) (queue : s.core.observerQueueEmpty = true) (host : s.core.hostIdle = true)
      (comp : s.core.composing = false) (tr : s.core.transient = false)
      (ordinary : firstRun (ordinaryLanes s) = none) : Selected s (.cut r.candidate.id)
  | drain
      (slot : s.retries.drain = none ∨ ∃ retry, s.retries.drain = some retry ∧ retry.status = .ready ∧
        retry.attemptsIssued < s.profile.maxDrainAttempts ∧ keyLive s retry.key = true)
      (budget : s.drainsLeft ≠ 0) (member : s.core.grants.contains s.profile.observerGrant = true)
      (aw : s.core.awaiting = none) (queue : s.core.observerQueueEmpty = false) (nbar : s.core.remountBarrier = false)
      (np : paused s.core = false) (nb : barredInstance s.core s.core.binding.instanceId = false)
      (cap : capacity s.core (grantReservation s.profile.observerGrant) = true) : Selected s .drain
  | delivery (id : OriginId) (o : Owned)
      (slot : (s.retries.delivery = none ∧ deliveryHead s.core = some id) ∨ ∃ retry, s.retries.delivery = some retry ∧
        retry.origin = id ∧ retry.status = .ready ∧ retry.attemptsIssued < s.profile.maxDeliveryAttempts ∧
        keyLive s retry.deliveryKey = true)
      (live : deliveryLive s.core id = true) (aw : s.core.awaiting = none) (queue : s.core.observerQueueEmpty = true)
      (owner : s.core.owned.find? (fun o => o.origin == id) = some o) (nbar : s.core.remountBarrier = false)
      (np : paused s.core = false) (nb : barredInstance s.core s.core.binding.instanceId = false)
      (cap : capacity s.core (grantReservation o.grant) = true) : Selected s (.delivery id)
  | copy (id : OriginId)
      (slot : s.retries.copy = none ∨ ∃ retry, s.retries.copy = some retry ∧ retry.origin = id ∧ retry.status = .ready ∧
        retry.attemptsIssued < s.profile.maxCopyAttempts ∧ keyLive s retry.copyKey = true)
      (head : copyHead s.core = some id) (np : paused s.core = false) (nb : barredInstance s.core s.core.binding.instanceId = false)
      (aw : s.core.awaiting = none) (nbar : s.core.remountBarrier = false) : Selected s (.copy id)

/-! ## Lane inversion -/

theorem copy_lane_run (s : State) (intent : Internal) (h : copyLane s = .run intent) :
    ∃ id, intent = .copy id ∧ copyHead s.core = some id ∧
      (s.retries.copy = none ∨ ∃ retry, s.retries.copy = some retry ∧ retry.origin = id ∧ retry.status = .ready ∧
        retry.attemptsIssued < s.profile.maxCopyAttempts ∧ keyLive s retry.copyKey = true) := by
  unfold copyLane at h
  split at h
  · cases h
  · rename_i id head
    split at h
    · rename_i stored
      cases h
      exact ⟨id,rfl,head,Or.inl stored⟩
    · rename_i retry stored
      split at h
      · cases h
      · cases h
      · rename_i status
        split at h
        · rename_i guard
          cases h
          simp only [Bool.and_eq_true,beq_iff_eq,decide_eq_true_eq] at guard
          exact ⟨id,rfl,head,Or.inr ⟨retry,stored,guard.1.1,status,guard.1.2,guard.2⟩⟩
        · cases h
      · cases h

theorem drain_issue_run (s : State) (intent : Internal) (h : drainIssue s = .run intent) :
    intent = .drain ∧ s.core.grants.contains s.profile.observerGrant = true ∧
      capacity s.core (grantReservation s.profile.observerGrant) = true := by
  unfold drainIssue at h
  split at h
  · rename_i guard
    cases h
    simp only [Bool.and_eq_true] at guard
    exact ⟨rfl,guard.1,guard.2⟩
  · cases h

theorem drain_lane_run (s : State) (intent : Internal) (h : drainLane s = .run intent) :
    intent = .drain ∧ s.core.observerQueueEmpty = false ∧ s.drainsLeft ≠ 0 ∧
      s.core.grants.contains s.profile.observerGrant = true ∧
      capacity s.core (grantReservation s.profile.observerGrant) = true ∧
      (s.retries.drain = none ∨ ∃ retry, s.retries.drain = some retry ∧ retry.status = .ready ∧
        retry.attemptsIssued < s.profile.maxDrainAttempts ∧ keyLive s retry.key = true) := by
  unfold drainLane at h
  split at h
  · cases h
  · rename_i queue
    split at h
    · cases h
    · rename_i budget
      have q : s.core.observerQueueEmpty = false := by simpa using queue
      have b : s.drainsLeft ≠ 0 := by simpa using budget
      split at h
      · rename_i stored
        obtain ⟨i,m,c⟩ := drain_issue_run s intent h
        exact ⟨i,q,b,m,c,Or.inl stored⟩
      · rename_i retry stored
        split at h
        · cases h
        · cases h
        · rename_i status
          split at h
          · rename_i guard
            obtain ⟨i,m,c⟩ := drain_issue_run s intent h
            simp only [Bool.and_eq_true,decide_eq_true_eq] at guard
            exact ⟨i,q,b,m,c,Or.inr ⟨retry,stored,status,guard.1,guard.2⟩⟩
          · cases h
        · cases h

theorem delivery_issue_run (s : State) (id : OriginId) (intent : Internal) (h : deliveryIssue s id = .run intent) :
    intent = .delivery id ∧ ∃ o, s.core.owned.find? (fun o => o.origin == id) = some o ∧
      capacity s.core (grantReservation o.grant) = true := by
  unfold deliveryIssue at h
  split at h
  · rename_i o owner
    split at h
    · rename_i cap
      cases h
      exact ⟨rfl,o,owner,cap⟩
    · cases h
  · cases h

theorem delivery_lane_run (s : State) (intent : Internal) (h : deliveryLane s = .run intent) :
    ∃ id o, intent = .delivery id ∧ s.core.observerQueueEmpty = true ∧
      s.core.owned.find? (fun o => o.origin == id) = some o ∧ capacity s.core (grantReservation o.grant) = true ∧
      ((s.retries.delivery = none ∧ deliveryHead s.core = some id) ∨ ∃ retry, s.retries.delivery = some retry ∧
        retry.origin = id ∧ retry.status = .ready ∧ retry.attemptsIssued < s.profile.maxDeliveryAttempts ∧
        keyLive s retry.deliveryKey = true) := by
  unfold deliveryLane at h
  split at h
  · cases h
  · rename_i queue
    have q : s.core.observerQueueEmpty = true := by simpa using queue
    split at h
    · rename_i stored
      split at h
      · cases h
      · rename_i id head
        obtain ⟨i,o,owner,cap⟩ := delivery_issue_run s id intent h
        exact ⟨id,o,i,q,owner,cap,Or.inl ⟨stored,head⟩⟩
    · rename_i retry stored
      split at h
      · cases h
      · cases h
      · rename_i status
        split at h
        · rename_i guard
          obtain ⟨i,o,owner,cap⟩ := delivery_issue_run s retry.origin intent h
          simp only [Bool.and_eq_true,decide_eq_true_eq] at guard
          exact ⟨retry.origin,o,i,q,owner,cap,Or.inr ⟨retry,stored,rfl,status,guard.1,guard.2⟩⟩
        · cases h
      · cases h

theorem first_run_cases (lanes : List Lane) (intent : Internal) (h : firstRun lanes = some intent) :
    Lane.run intent ∈ lanes := by
  induction lanes with
  | nil => cases h
  | cons lane rest ih =>
    cases lane with
    | quiet => exact List.mem_cons_of_mem _ (ih h)
    | run i =>
      simp only [firstRun,Option.some.injEq] at h
      subst h
      exact List.mem_cons_self
    | blocked reason => exact List.mem_cons_of_mem _ (ih h)

theorem first_run_of_mem (lanes : List Lane) (intent : Internal) (h : Lane.run intent ∈ lanes) :
    ∃ i, firstRun lanes = some i := by
  induction lanes with
  | nil => cases h
  | cons lane rest ih =>
    cases lane with
    | quiet =>
      rcases List.mem_cons.mp h with equal | tail
      · cases equal
      · exact ih tail
    | run i => exact ⟨i,rfl⟩
    | blocked reason =>
      rcases List.mem_cons.mp h with equal | tail
      · cases equal
      · exact ih tail

theorem ordinary_run (s : State) (intent : Internal) (h : firstRun (ordinaryLanes s) = some intent) :
    copyLane s = .run intent ∨ drainLane s = .run intent ∨ deliveryLane s = .run intent := by
  have member := first_run_cases _ intent h
  simp only [ordinaryLanes,List.mem_cons,List.not_mem_nil,or_false] at member
  rcases member with c | d | v
  · exact Or.inl c.symm
  · exact Or.inr (Or.inl d.symm)
  · exact Or.inr (Or.inr v.symm)

/-! ## Seam targets -/

theorem activate_target_some (s : State) (id buffer : Nat) (h : activateTarget s = some (id,buffer)) :
    ∃ r snapshot cut, s.core.reload = some r ∧ s.profileSnapshot = some snapshot ∧ r.cut = some cut ∧
      r.patchBuffer = some buffer ∧ id = r.candidate.id ∧ s.core.phase = .validated ∧
      snapshotMatches s snapshot = true ∧ snapshot.offeredFrom = s.core.binding ∧ snapshot.oldProfile = s.profile ∧
      snapshot.candidateProfile.valid r.candidate.grants = true ∧ barredInstance s.core r.candidate.instanceId = false ∧
      cut.binding = s.core.binding ∧ cut.watermark = watermark s.core ∧ cut.openOrigins = openOrigins s.core ∧
      s.core.activations.contains (s.core.binding.session,cut.nonce,r.candidate.id) = false ∧
      s.core.composing = false ∧ s.core.hostIdle = true ∧ s.core.transient = false ∧ s.core.observerQueueEmpty = true := by
  unfold activateTarget at h
  split at h
  · rename_i r snapshot stored snap
    split at h
    · rename_i cut buf hcut hbuf
      split at h
      · rename_i guard
        simp only [Option.some.injEq,Prod.mk.injEq] at h
        obtain ⟨hid,hb⟩ := h
        subst hid hb
        simp only [Bool.and_eq_true,beq_iff_eq,Bool.not_eq_true'] at guard
        obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨phase,hmatch⟩,offered⟩,oldProfile⟩,valid⟩,nbc⟩,cb⟩,wm⟩,oo⟩,fresh⟩,comp⟩,host⟩,tr⟩,queue⟩ := guard
        exact ⟨r,snapshot,cut,stored,snap,hcut,hbuf,rfl,phase,hmatch,offered,oldProfile,valid,nbc,cb,wm,oo,fresh,comp,host,tr,queue⟩
      · cases h
    · cases h
  · cases h

theorem cut_target_some (s : State) (id : Nat) (h : cutTarget s = some id) :
    ∃ r snapshot, s.core.reload = some r ∧ s.profileSnapshot = some snapshot ∧ id = r.candidate.id ∧
      s.core.phase = .loaded ∧ snapshotMatches s snapshot = true ∧ barredInstance s.core r.candidate.instanceId = false ∧
      s.core.observerQueueEmpty = true ∧ s.core.hostIdle = true ∧ s.core.composing = false ∧ s.core.transient = false := by
  unfold cutTarget at h
  split at h
  · rename_i r snapshot stored snap
    split at h
    · rename_i guard
      simp only [Option.some.injEq] at h
      subst h
      simp only [Bool.and_eq_true,beq_iff_eq,Bool.not_eq_true'] at guard
      obtain ⟨⟨⟨⟨⟨⟨phase,hmatch⟩,nbc⟩,queue⟩,host⟩,comp⟩,tr⟩ := guard
      exact ⟨r,snapshot,stored,snap,rfl,phase,hmatch,nbc,queue,host,comp,tr⟩
    · cases h
  · cases h

theorem seam_stop_not_run (s : State) (intent : Internal) : seamStop s ≠ .run intent := by
  unfold seamStop
  split
  · intro h; cases h
  · split
    · split
      · intro h; cases h
      · split
        · intro h; cases h
        · intro h; cases h
    · intro h; cases h

theorem first_block_not_run (s : State) (intent : Internal) :
    (match firstBlock (ordinaryLanes s) with
      | some reason => Selection.park reason
      | none => seamStop s) ≠ .run intent := by
  split
  · intro h; cases h
  · exact seam_stop_not_run s intent

/-! ## Tier inversion -/

theorem idle_select_run (s : State) (intent : Internal) (h : idleSelect s = .run intent)
    (np : paused s.core = false) (nb : barredInstance s.core s.core.binding.instanceId = false)
    (aw : s.core.awaiting = none) (nbar : s.core.remountBarrier = false) : Selected s intent := by
  unfold idleSelect at h
  split at h
  · rename_i id buffer target
    cases h
    obtain ⟨r,snapshot,cut,stored,snap,hcut,hbuf,hid,phase,hmatch,offered,oldProfile,valid,nbc,cb,wm,oo,fresh,comp,host,tr,queue⟩ :=
      activate_target_some s id buffer target
    subst hid
    exact .activate r snapshot cut buffer stored snap hcut hbuf hmatch offered oldProfile valid nb nbc phase cb wm oo fresh aw nbar
      comp host tr queue
  · split at h
    · rename_i i ordinary
      simp only [Selection.run.injEq] at h
      subst h
      rcases ordinary_run s i ordinary with c | d | v
      · obtain ⟨id,hi,head,slot⟩ := copy_lane_run s i c
        subst hi
        exact .copy id slot head np nb aw nbar
      · obtain ⟨hi,queue,budget,member,cap,slot⟩ := drain_lane_run s i d
        subst hi
        exact .drain slot budget member aw queue nbar np nb cap
      · obtain ⟨id,o,hi,queue,owner,cap,slot⟩ := delivery_lane_run s i v
        subst hi
        have live : deliveryLive s.core id = true := by
          rcases slot with ⟨_,head⟩ | ⟨retry,_,origin,_,_,keyOk⟩
          · exact delivery_head_live s.core id head
          · rw [←origin]; exact (key_live_delivery s retry keyOk).1
        exact .delivery id o slot live aw queue owner nbar np nb cap
    · rename_i ordinary
      split at h
      · rename_i id target
        cases h
        obtain ⟨r,snapshot,stored,snap,hid,phase,hmatch,nbc,queue,host,comp,tr⟩ := cut_target_some s id target
        subst hid
        exact .cut r snapshot stored snap hmatch nb nbc phase aw nbar queue host comp tr ordinary
      · exact absurd h (first_block_not_run s intent)

theorem paused_select_run (s : State) (intent : Internal) (h : pausedSelect s = .run intent)
    (phase : s.core.phase = .activePendingPatch) : Selected s intent := by
  unfold pausedSelect at h
  split at h
  · rename_i r snapshot stored snap
    split at h
    · rename_i guard
      cases h
      simp only [Bool.and_eq_true,Bool.not_eq_true'] at guard
      exact .revert r snapshot stored snap guard.1 phase guard.2
    · cases h
  · cases h

theorem rollback_select_not_run (s : State) (intent : Internal) : rollbackSelect s ≠ .run intent := by
  unfold rollbackSelect
  split
  · split <;> (intro h; cases h)
  all_goals (intro h; cases h)

theorem ack_select_run (s : State) (intent : Internal) (h : ackSelect s = .run intent) : Selected s intent := by
  unfold ackSelect at h
  split at h
  · split at h <;> cases h
  · rename_i retry stored
    split at h
    · cases h
    · cases h
    · rename_i status
      split at h
      · rename_i guard
        cases h
        simp only [Bool.and_eq_true,decide_eq_true_eq] at guard
        exact .ack retry stored status guard.1.1 guard.1.2 guard.2
      · cases h
    · cases h

theorem paused_phase (c : Supervisor.State) (h : paused c = true) : c.phase = .activePendingPatch := by
  simpa [paused] using h

theorem not_paused (c : Supervisor.State) (h : ¬ paused c = true) : paused c = false := by
  simpa using h

/-- Exact inversion of the selector over all states. -/
theorem selected_of_next (s : State) (intent : Internal) (h : nextInternal s = .run intent) :
    s.core.flight = none ∧ s.core.copying = none ∧ Selected s intent := by
  unfold nextInternal at h
  split at h
  · cases h
  · rename_i pending
    have nf : s.core.flight = none := by
      cases hf : s.core.flight with
      | none => rfl
      | some _ => simp [hf] at pending
    have nc : s.core.copying = none := by
      cases hc : s.core.copying with
      | none => rfl
      | some _ => simp [hc] at pending
    refine ⟨nf,nc,?_⟩
    split at h
    · rename_i hp
      exact paused_select_run s intent h (paused_phase _ hp)
    · rename_i hp
      have np := not_paused _ hp
      split at h
      · rename_i id dead
        cases h
        unfold deadCut at dead
        split at dead
        · rename_i phase
          obtain ⟨r,stored,hid⟩ := Option.map_eq_some_iff.mp dead
          subst hid
          exact .abandon r stored (by simpa using phase)
        · cases dead
      · split at h
        · cases h
        · rename_i nb
          have nb' : barredInstance s.core s.core.binding.instanceId = false := by simpa using nb
          split at h
          · exact absurd h (rollback_select_not_run s intent)
          · split at h
            · exact ack_select_run s intent h
            · rename_i rollback ackTier
              have aw : s.core.awaiting = none := by
                cases ha : s.core.awaiting with
                | none => rfl
                | some _ => simp [ha] at ackTier
              have nbar : s.core.remountBarrier = false := by
                cases hb : s.core.remountBarrier with
                | false => rfl
                | true => simp [hb] at ackTier
              exact idle_select_run s intent h np nb' aw nbar

end LakeportSession.Supervisor.Driver
