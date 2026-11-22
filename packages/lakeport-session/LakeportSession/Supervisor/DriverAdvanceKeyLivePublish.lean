import LakeportSession.Supervisor.DriverAdvanceKeyLiveCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Publication keeps only identical pre-step records, and only on the same live
binding; the remount leg is carried while the barrier stays up. -/

structure PubProps (s : State) (R : State) : Prop where
  ack : ∀ r, R.retries.ack = some r → s.retries.ack = some r
  drain : ∀ r, R.retries.drain = some r → s.retries.drain = some r
  delivery : ∀ r, R.retries.delivery = some r → s.retries.delivery = some r
  copy : ∀ r, R.retries.copy = some r → s.retries.copy = some r
  kept : AnyRecord R → R.core.binding = s.core.binding ∧ barredInstance R.core R.core.binding.instanceId = false
  leg : R.core.remountBarrier = true → R.core.binding = s.core.binding →
    barredInstance R.core R.core.binding.instanceId = false → R.remountLeg = s.remountLeg

theorem pub_props (s : State) (P : Supervisor.Result) (n : Nat) (old : RecordFrame s) :
    PubProps s (publish s P n).state := by
  unfold publish adoptCore
  dsimp only
  split
  · exact ⟨fun _ h => h,fun _ h => h,fun _ h => h,fun _ h => h,fun any => ⟨rfl,(old.live any).1⟩,fun _ _ _ => rfl⟩
  · by_cases changed : ((finishCore s.core P n).state.binding != s.core.binding ||
        barredInstance (finishCore s.core P n).state (finishCore s.core P n).state.binding.instanceId) = true
    · simp only [changed,ite_true]
      refine ⟨(fun _ h => by cases h),(fun _ h => by cases h),(fun _ h => by cases h),(fun _ h => by cases h),?_,?_⟩
      · intro any; simp [AnyRecord] at any
      · intro _ same live
        have s' : (finishCore s.core P n).state.binding = s.core.binding := same
        have l' : barredInstance (finishCore s.core P n).state (finishCore s.core P n).state.binding.instanceId = false := live
        rw [s'] at l'
        simp only [Bool.or_eq_true,bne_iff_ne,ne_eq,s',not_true_eq_false,false_or,l',Bool.false_eq_true] at changed
    · simp only [changed,Bool.false_eq_true,ite_false]
      simp only [Bool.or_eq_true,not_or,bne_iff_ne,ne_eq,Classical.not_not,Bool.not_eq_true] at changed
      obtain ⟨same,live⟩ := changed
      refine ⟨fun r h => (Option.filter_eq_some_iff.mp h).1,fun _ h => h,fun r h => (Option.filter_eq_some_iff.mp h).1,
        fun r h => (Option.filter_eq_some_iff.mp h).1,fun _ => ⟨same,live⟩,?_⟩
      intro barrier _ _
      have b : (finishCore s.core P n).state.remountBarrier = true := barrier
      have live' := live
      rw [same] at live'
      simp only [same,bne_self_eq_false,Bool.false_eq_true,ite_false,live',Bool.false_and,b,Bool.not_true]

theorem pub_kframe (s : State) (P : Supervisor.Result) (n : Nat) (k : KFrame s.core P.state none) :
    KFrame s.core (publish s P n).state.core none := by
  rw [publish_core]
  exact kf_finish s.core P n none k

/-- Publish-only events preserve the record frame. -/
theorem rf_pub (s : State) (P : Supervisor.Result) (n : Nat) (old : RecordFrame s) (k : KFrame s.core P.state none)
    (ctx : PostCtx (publish s P n).state) : RecordFrame (publish s P n).state := by
  have pp := pub_props s P n old
  have kk := pub_kframe s P n k
  apply rf_post s _ old none kk ctx (fun _ _ _ h _ => by cases h)
  · intro r h; exact Or.inr ⟨r,pp.ack r h,rfl⟩
  · intro r h; exact Or.inr ⟨r,pp.drain r h,rfl⟩
  · intro r h; exact Or.inr ⟨r,pp.delivery r h,rfl⟩
  · intro r h; exact Or.inr ⟨r,pp.copy r h,rfl⟩
  · exact fun any => (pp.kept any).1
  · exact fun any => (pp.kept any).2
  · intro bar some'
    obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp some'
    have any : AnyRecord (publish s P n).state := Or.inl some'
    obtain ⟨same,live⟩ := pp.kept any
    rw [pp.leg bar same live]
    have preBar : s.core.remountBarrier = true := by
      rcases kk.barrier bar with pre | moved
      · exact pre
      · exact absurd same moved
    exact (old.barrier preBar).2.2.2 (by simp [pp.ack r hr])
  · intro _
    refine ⟨fun h => ?_,fun h => ?_,fun h => ?_⟩
    · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h; simp [pp.drain r hr]
    · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h; simp [pp.delivery r hr]
    · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h; simp [pp.copy r hr]
  · intro h none'
    obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h
    rw [pp.drain r hr] at none'
    cases none'

end LakeportSession.Supervisor.Driver
