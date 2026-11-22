import LakeportSession.Supervisor.DriverAdvanceMaximal
import LakeportSession.Supervisor.DriverAdvanceEmbedding
import LakeportSession.Supervisor.DriverAdvanceAckBound
import LakeportSession.Supervisor.DriverWholeWitness
namespace LakeportSession.Supervisor.Driver.AdvanceWitness
set_option autoImplicit false
open WholeWitness

/-! Concrete checked-boot `drive` witnesses (`decide +kernel` over the actual
Driver functions). Values are protocol literals (echoed tokens follow the nonce
frontier rule), never read back from implementation state. -/

def aCandidate : Candidate := ⟨17,11,{wArtifact with identity := ⟨#[10]⟩},[wGrant]⟩
def aProfile : Profile := {wProfile with maxAckAttempts := 3}
def aCandBinding : Binding := {wBinding with instanceId := 11}
def aActiveBinding : Binding := ⟨⟨1⟩,11,⟨2⟩,7⟩
def aCheckpoint (cutNonce : Nat) : Checkpoint := ⟨⟨1⟩,cutNonce,17,aCandidate.artifact,⟨#[30,31]⟩⟩
def aReceipts : List Receipt := wRequirements.map fun p => ⟨p.1,p.2,aCandidate.artifact⟩
def aClaim : RebuildClaim := ⟨true,0,0,[]⟩
def aResult : Payload := ⟨⟨#[9]⟩,⟨#[3]⟩⟩

/-! ## Full seam lifecycle: offer, loaded, automatic cut, checkpoint, validate,
automatic activation, then the driver waits on the activation patch. -/

def seamPrefixLoaded : List Step := [.receive (.offer aCandidate aProfile), .receive (.loaded ⟨aCandBinding,0,.load⟩ [])]
def seamPrefixValidated : List Step := seamPrefixLoaded ++ [.advance,
  .receive (.checkpoint ⟨wBinding,1,.checkpoint⟩ (aCheckpoint 1)),
  .receive (.validate ⟨aCandBinding,2,.rebuild⟩ aReceipts [] [] 66 aClaim)]
def seamSteps : List Step := seamPrefixValidated ++ [.advance, .advance]

theorem seam_cut_selected : nextInternal (drive wInitial seamPrefixLoaded) = .run (.cut 17) := by decide +kernel

theorem seam_cut_issued : Calls.emittedCalls (advance (drive wInitial seamPrefixLoaded)).directives = [⟨wBinding,1,.checkpoint⟩] ∧
    (advance (drive wInitial seamPrefixLoaded)).state.core.phase = .cut := by decide +kernel

theorem seam_activate_selected : nextInternal (drive wInitial seamPrefixValidated) = .run (.activate 17 66) := by decide +kernel

theorem seam_activation_settles : nextInternal (drive wInitial (seamPrefixValidated ++ [.advance])) = .wait .pending ∧
    (drive wInitial (seamPrefixValidated ++ [.advance])).core.phase = .activePendingPatch ∧
    (drive wInitial (seamPrefixValidated ++ [.advance])).core.binding = aActiveBinding ∧
    (drive wInitial (seamPrefixValidated ++ [.advance])).profile = aProfile ∧
    (advance (drive wInitial (seamPrefixValidated ++ [.advance]))).progress = .wait .pending ∧
    drive wInitial seamSteps = drive wInitial (seamPrefixValidated ++ [.advance]) := by decide +kernel

/-- Non-vacuity of the explicit seam structures on an actual checked-boot drive. -/
theorem seam_witness_cut : CutSeam (drive wInitial seamPrefixLoaded) 17 := cut_only_at_seam _ _ seam_cut_selected
theorem seam_witness_activation : ActivationSeam (drive wInitial seamPrefixValidated) 17 66 :=
  activation_only_at_seam _ _ _ seam_activate_selected

theorem seam_witness_drive_trace :
    driveEvents wInitial seamSteps = [.external (.offer aCandidate aProfile), .external (.loaded ⟨aCandBinding,0,.load⟩ []),
      .internal (.cut 17), .external (.checkpoint ⟨wBinding,1,.checkpoint⟩ (aCheckpoint 1)),
      .external (.validate ⟨aCandBinding,2,.rebuild⟩ aReceipts [] [] 66 aClaim), .internal (.activate 17 66)] := by
  decide +kernel

/-! ## D-AD8: tight two-step cleanup. GO, loaded, automatic cut, completion,
checkpoint rejected (dead cut), abandon (measure 2 → 1), delivery (1 → 0), wait. -/

/-- The existing whole-driver witness, now driven: each `.advance` selects exactly
the internal intent the caller-chosen trace used. -/
def goSteps : List Step := [.receive (.input wBinding ⟨#[20]⟩), .receive (.accepted wAccepted), .receive (.hostAck wPub),
  .receive (.rejected ⟨wBinding,1,.presentationAck⟩), .receive (.resume (.ack wBinding 1 wPub)), .advance,
  .receive (.presented ⟨wBinding,2,.presentationAck⟩ ⟨1⟩ 1 true), .advance, .receive (.copyFailed ⟨wBinding,3,.input⟩),
  .receive (.resume (.copy wBinding 3 wId)), .advance, .receive (.copied wCopy)]

theorem go_drive_events : driveEvents wInitial goSteps = wEvents := by decide +kernel

def tightSteps : List Step := goSteps ++ [.receive (.offer aCandidate aProfile), .receive (.loaded ⟨aCandBinding,5,.load⟩ []),
  .advance, .receive (.completion wBinding wId 4 aResult), .receive (.rejected ⟨wBinding,6,.checkpoint⟩)]

def tightState : State := drive wInitial tightSteps

theorem tight_dead_cut : nextInternal tightState = .run (.abandonCut 17) ∧ internalMeasure tightState = 2 := by decide +kernel

theorem tight_abandon_then_delivery :
    nextInternal (advance tightState).state = .run (.delivery wId) ∧ internalMeasure (advance tightState).state = 1 ∧
    (advance tightState).state.core.reload = none := by decide +kernel

theorem tight_settles :
    nextInternal (advance (advance tightState).state).state = .wait .pending ∧
    internalMeasure (advance (advance tightState).state).state = 0 ∧
    Calls.emittedCalls (advance (advance tightState).state).directives = [⟨wBinding,7,.delivery⟩] := by decide +kernel

/-- Two consecutive continuing `advance` steps on an actual checked-boot drive. -/
theorem tight_two_continues :
    (advance tightState).progress = .continue ∧ (advance (advance tightState).state).progress = .continue ∧
    (advance (advance (advance tightState).state).state).progress = .wait .pending := by decide +kernel

/-- Unconditional one-step settling is false: the bound of two is tight. -/
theorem internal_settles_false :
    ¬ ∀ s, (advance s).progress = .continue → (advance (advance s).state).progress ≠ .continue := by
  intro settles
  exact settles tightState tight_two_continues.1 tight_two_continues.2.1

/-! ## Failed activation patch: a reply on the activation token faults the
candidate; the driver reverts (measure 2 → 1) and waits on the remount reply. -/

def revertSteps : List Step := seamPrefixValidated ++ [.advance,
  .receive (.accepted ⟨⟨aActiveBinding,3,.rebuild⟩,⟨0⟩,⟨0⟩,0,[],0,false,false,true,0⟩)]

def revertToken : Token := ⟨⟨⟨1⟩,10,⟨3⟩,7⟩,4,.remount⟩

theorem revert_selected : nextInternal (drive wInitial revertSteps) = .run (.revertPending 17) ∧
    internalMeasure (drive wInitial revertSteps) = 2 ∧ paused (drive wInitial revertSteps).core = true := by decide +kernel

theorem revert_waits_remount :
    nextInternal (drive wInitial (revertSteps ++ [.advance])) = .wait (.remountReply revertToken) ∧
    internalMeasure (drive wInitial (revertSteps ++ [.advance])) = 1 ∧
    Directive.remount revertToken [] ∈ (advance (drive wInitial revertSteps)).directives ∧
    (drive wInitial (revertSteps ++ [.advance])).profile = wProfile ∧
    (drive wInitial (revertSteps ++ [.advance, .advance])) = drive wInitial (revertSteps ++ [.advance]) := by decide +kernel

/-! ## Checked boot and public theorem non-vacuity -/

theorem witnesses_checked : CheckedBoot wInitial := w_checked

/-- The public M11 theorem fires on the actual ready ack record of the driven trace. -/
theorem ack_bound_nonvacuous : ∃ retry, (trace wInitial [eInput,eAccepted,eHostAck,eRejectAck,eResumeAck]).retries.ack = some retry ∧
    retry.status = .ready ∧
    retry.attemptsIssued < (trace wInitial [eInput,eAccepted,eHostAck,eRejectAck,eResumeAck]).profile.maxAckAttempts := by
  have ready : (trace wInitial [eInput,eAccepted,eHostAck,eRejectAck,eResumeAck]).retries.ack.map (fun r => r.status) =
      some .ready := by decide +kernel
  obtain ⟨retry,stored,status⟩ := Option.map_eq_some_iff.mp ready
  exact ⟨retry,stored,status,ack_waiting_or_ready_below_max wInitial _ w_checked retry stored (Or.inr status)⟩

/-- Every drive in these witnesses keeps logical non-barred pending targets. -/
theorem witness_targets_live : (∀ flight, (drive wInitial tightSteps).core.flight = some flight →
      barredInstance (drive wInitial tightSteps).core flight.token.binding.instanceId = false) ∧
    (∀ copy, (drive wInitial tightSteps).core.copying = some copy →
      barredInstance (drive wInitial tightSteps).core copy.token.binding.instanceId = false) :=
  drive_targets_live wInitial tightSteps w_checked

end LakeportSession.Supervisor.Driver.AdvanceWitness
