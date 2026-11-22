import LakeportSession.Supervisor.DriverCopyJournalCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety CopySafety

theorem copy_journal_fault (s : Supervisor.State) : CopyJournalActions (fault s) := by
  unfold fault
  dsimp only
  split <;> exact copy_journal_empty _ rfl

theorem copy_journal_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    CopyJournalActions (beginCall s purpose bytes grant) := by
  unfold beginCall
  repeat' first | exact copy_journal_no_actions _ rfl | split | dsimp only

theorem copy_journal_request (s : Supervisor.State) (origin : OriginId) : CopyJournalActions (requestCopy s origin) := by
  unfold requestCopy
  repeat' first | exact copy_journal_no_actions _ rfl | split | dsimp only

theorem copy_journal_copied (s : Supervisor.State) (copy : Copy) : CopyJournalActions (copied s copy) := by
  unfold copied
  repeat' first | exact copy_journal_no_actions _ rfl | exact copy_journal_empty _ rfl | split | dsimp only

theorem copy_journal_completion (s : Supervisor.State) (origin : OriginId) (principal : Nat) (payload : Payload) :
    CopyJournalActions (completion s origin principal payload) := by
  intro copy pending
  exact completion_pause_actions s origin principal payload

theorem copy_journal_single (next : Supervisor.State) (directives : List Directive) (action : Action)
    (allowed : PauseAction action) : CopyJournalActions (ok next directives [action]) := by
  intro copy pending actual member
  simp only [ok,List.mem_singleton] at member
  subst actual
  exact allowed

theorem copy_journal_accepted (s : State) (support : CopyTargetSupport s) (reply : Accepted) :
    CopyJournalActions (acceptReply s.core reply) := by
  cases stored : s.core.copying with
  | none => exact copy_journal_delta_absent s.core _ stored (delta_accepted s.core (.typedPlan ByteArray.empty) reply)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    simp only [acceptReply,matching,empty,Option.any_none,Bool.false_and,Bool.not_false,ite_true]
    exact copy_journal_no_actions _ rfl

theorem copy_journal_presented (s : State) (support : CopyTargetSupport s) (token : Token) (commit : PresentationCommitId) (count : Nat) (ready : Bool) :
    CopyJournalActions (presentedReply s.core token commit count ready) := by
  cases stored : s.core.copying with
  | none => exact copy_journal_delta_absent s.core _ stored (delta_presented s.core (.typedPlan ByteArray.empty) token commit count ready)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    simp only [presentedReply,matching,empty,Option.any_none,Bool.false_and,Bool.not_false,ite_true]
    exact copy_journal_no_actions _ rfl

theorem copy_journal_reload (s : State) (support : CopyTargetSupport s) (message : Message) :
    CopyJournalActions (reloadStep s.core message) := by
  cases stored : s.core.copying with
  | none => exact copy_journal_delta_absent s.core _ stored (delta_reload s.core (.typedPlan ByteArray.empty) message)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have blocked : idle s.core = false := by simp only [idle,stored,Option.isNone_some,Bool.and_false,Bool.false_and]
    have notPaused : (s.core.phase != .activePendingPatch) = true := by cases phase : s.core.phase <;> simp_all [paused]
    cases message <;> simp only [reloadStep,matching,empty,Option.any_none,blocked,notPaused,
      Bool.false_and,Bool.not_false,Bool.true_or,Bool.or_true,ite_true]
    all_goals repeat' first | exact copy_journal_no_actions _ rfl | split | dsimp only
end LakeportSession.Supervisor.Driver
