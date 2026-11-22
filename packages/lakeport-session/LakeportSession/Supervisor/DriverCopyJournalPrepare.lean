import LakeportSession.Supervisor.DriverCopyJournalPlans
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open CopySafety

theorem copy_journal_prepare (s : State) (support : CopyTargetSupport s) (message : Message) :
    CopyJournalActions (Supervisor.prepare s.core message) := by
  cases stored : s.core.copying with
  | none =>
    cases message
    case requestCopy origin => exact copy_journal_request s.core origin
    all_goals
      intro copy pending
      rcases prepare_copy_delta s.core _ copy pending with inherited | fresh
      · rw [stored] at inherited
        cases inherited
      · cases fresh.1
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    cases message <;> simp only [Supervisor.prepare,matching,empty,Option.any_none,unpaused,ack,beginCall,busy,
      Bool.false_and,Bool.not_false,Bool.true_or,Bool.or_true,ite_true,Bool.false_eq_true,ite_false]
    all_goals repeat' first
      | exact copy_journal_no_actions _ rfl
      | exact copy_journal_empty _ rfl
      | exact copy_journal_fault s.core
      | exact copy_journal_accepted s support _
      | exact copy_journal_presented s support _ _ _ _
      | exact copy_journal_request s.core _
      | exact copy_journal_copied s.core _
      | exact copy_journal_completion s.core _ _ _
      | exact copy_journal_reload s support _
      | (solve | exact copy_journal_single _ _ (.markUnknown _) True.intro)
      | split
      | dsimp only
end LakeportSession.Supervisor.Driver
