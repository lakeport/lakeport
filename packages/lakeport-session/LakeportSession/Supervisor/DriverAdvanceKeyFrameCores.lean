import LakeportSession.Supervisor.DriverAdvanceKeyFrameKernel
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! `KFrame` for the driver cores that consult awaited publications, observer
queue or reply tokens, and transfer of `KFrame` through `finishCore`. -/

theorem kf_ack (c : Supervisor.State) (pub : Publication) (tok : Option Token) : KFrame c (ackCore c pub).state tok := by
  simp only [ackCore]
  split
  · exact kf_refl _ _
  · rename_i guard
    have aw : c.awaiting = some pub := by
      simp only [Bool.or_eq_true,not_or,bne_iff_ne,ne_eq,Classical.not_not] at guard
      exact guard.1.1
    apply kf_begin
    refine ⟨?_,?_,fun _ => by simp [aw]⟩ <;> intro e <;> cases e

theorem kf_presentation_failed (c : Supervisor.State) (pub : Publication) (tok : Option Token) :
    KFrame c (presentationFailedCore c pub).state tok := by
  simp only [presentationFailedCore]
  split
  · exact kf_refl _ _
  · split
    · exact kf_fault _ _
    · apply kf_begin
      refine ⟨?_,?_,?_⟩ <;> intro e <;> cases e

theorem kf_presented (c : Supervisor.State) (t : Token) (commit : PresentationCommitId) (count : Nat) (empty : Bool)
    (tok : Option Token) : KFrame c (presentedReply c t commit count empty).state tok := by
  simp only [presentedReply]
  split
  · exact kf_refl _ _
  · rename_i hm
    split
    · exact kf_fault _ _
    · split
      · exact kf_fault _ _
      · rename_i guard
        split
        · exact kf_fault _ _
        · rename_i next h
          obtain ⟨b,rfl⟩ := pa_eq _ next _ h
          have hmatch : matching c t = true := by simpa using hm
          simp only [matching,Bool.and_eq_true,Option.any_eq_true,beq_iff_eq] at hmatch
          obtain ⟨⟨f,hf,ft⟩,_⟩ := hmatch
          have purpose : t.purpose = .presentationAck := by
            simp only [Bool.or_eq_true,not_or,bne_iff_ne,ne_eq,Classical.not_not] at guard
            exact guard.1.1
          refine ⟨fun h => Or.inl h,fun h => by simp [ok] at h,fun _ => Or.inr (Or.inl ⟨f,hf,by rw [ft,purpose]⟩),
            fun h => by simp [ok] at h,fun g hg => by simp [ok] at hg⟩

theorem kf_accept (c : Supervisor.State) (reply : Accepted) : KFrame c (acceptCore c reply).state (some reply.token) := by
  simp only [acceptCore]
  split
  · exact kf_candidate_fault _ _ _
  · simp only [acceptReply]
    repeat' split
    all_goals first
      | exact kf_refl _ _
      | exact kf_fault _ _
      | (obtain ⟨b,rfl⟩ := pa_eq _ _ _ ‹publishActions _ _ = some _›
         refine ⟨?_,?_,?_,?_,?_⟩ <;> intros <;> (try simp_all [ok,paused,matching,QPurpose]) <;>
           (by_cases i : reply.token.purpose = .input <;> by_cases d : reply.token.purpose = .delivery <;> simp_all))

theorem kf_map_delivery (c x : Supervisor.State) (id : OriginId) (tok : Option Token) (k : KFrame c x tok) :
    KFrame c {x with flight := x.flight.map (fun f => {f with delivery := some id})} tok := by
  refine ⟨k.phase,k.barrier,k.queue,k.await,?_⟩
  intro f hf
  obtain ⟨f0,h0,equal⟩ := Option.map_eq_some_iff.mp hf
  subst equal
  exact k.fresh f0 h0

theorem kf_delivery (c : Supervisor.State) (id : OriginId) (tok : Option Token) : KFrame c (deliveryCore c id).state tok := by
  simp only [deliveryCore]
  split
  · exact kf_refl _ _
  · rename_i busy
    have queue : c.observerQueueEmpty = true := by
      simp only [Bool.or_eq_true,not_or] at busy
      simpa using busy.2
    have ok : FreshOK c .delivery := by
      refine ⟨?_,fun _ => queue,?_⟩ <;> intro e <;> cases e
    split
    · exact kf_refl _ _
    · split
      · split
        · exact kf_refl _ _
        · split
          · exact kf_begin c _ _ _ tok ok
          · exact kf_trans_invalidate _ _ _ (kf_map_delivery _ _ id tok (kf_begin c _ _ _ tok ok))
      · exact kf_refl _ _

theorem kf_broker (c x : Supervisor.State) (b : Broker) (tok : Option Token) (k : KFrame c x tok) :
    KFrame c {x with broker := b} tok := ⟨k.phase,k.barrier,k.queue,k.await,k.fresh⟩

theorem admit_cases (c : Supervisor.State) (p : Supervisor.Result) :
    (admitProposal c p).state = (withRetirements c p).state ∨
    (admitProposal c p).state = (withRetirements c (targetAdmissionFault c (withRetirements c p).directives)).state := by
  unfold admitProposal
  dsimp only
  split
  · exact Or.inl rfl
  · exact Or.inr rfl

theorem kf_finish (c : Supervisor.State) (p : Supervisor.Result) (n : Nat) (tok : Option Token) (k : KFrame c p.state tok) :
    KFrame c (finishCore c p n).state tok := by
  unfold finishCore
  split
  · exact kf_refl _ _
  · apply kf_broker
    rcases admit_cases c p with h | h <;> rw [h]
    · exact ⟨k.phase,k.barrier,k.queue,k.await,k.fresh⟩
    · have f := kf_fault c tok
      exact ⟨f.phase,f.barrier,f.queue,f.await,f.fresh⟩

end LakeportSession.Supervisor.Driver
