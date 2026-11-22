import LakeportWeb.Session2.StepPreparation
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem step_command_failure_independent (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (error : BatchFailure CE)
    (failed : prepare spec prior request = .rejected (.command error))
    (verdict : EncodeVerdict) (notPreflight : verdict ≠ .preflight) :
    step spec prior request verdict = .rejected prior (.command error) := by
  cases verdict <;> simp_all [step,deliver]

theorem step_fault_independent (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (fault : Fault CE)
    (failed : prepare spec prior request = .internalFault fault)
    (verdict : EncodeVerdict) (notPreflight : verdict ≠ .preflight) :
    step spec prior request verdict = .internalFault prior fault := by
  cases verdict <;> simp_all [step,deliver]

/-- The actual accepted-decision path preserves the full HostErr and gives
    renderer preparation precedence over any simultaneous command-image failure. -/
theorem accepted_renderer_failure (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord) (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (domain : D) (commands : List C) (metadata : Meta) (consumed : Bool) (error : HostErr)
    (failed : prepareViewChecked old.machine.replica (spec.producer.view domain) records recordsExact consistent
      (old.machine.generation+1) = .error error) :
    prepareDecision spec old records recordsExact consistent idle seq kind (.accepted domain commands metadata consumed) =
      rendererFailure error := by
  dsimp only [prepareDecision]
  split
  · rename_i actualError actual
    have same := Except.error.inj (actual.symm.trans failed)
    cases same
    rfl
  · rename_i replica ops actual
    rw [failed] at actual
    contradiction
end Lakeport.Web.Session2
