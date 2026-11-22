import LakeportSession.Supervisor.Kernel
namespace LakeportSession.Supervisor.Stage2Fixtures

-- Independent closed model corpus. No production proof module is imported.
def binding : Binding := ⟨⟨1⟩,10,⟨1⟩,7⟩
def artifact : Artifact := ⟨⟨#[1]⟩,⟨#[2]⟩,⟨#[3]⟩⟩
def grant : Grant := ⟨4,5,6,7,⟨#[8]⟩,⟨#[9]⟩,1,4,4⟩
def payload : Payload := ⟨⟨#[8]⟩,⟨#[1,2]⟩⟩
def resultPayload : Payload := ⟨⟨#[9]⟩,⟨#[3]⟩⟩
def id : OriginId := ⟨⟨1⟩,⟨1⟩,⟨1⟩,0⟩
def secondId : OriginId := ⟨⟨1⟩,⟨1⟩,⟨2⟩,0⟩
def subjects : List (PropertyKind × ByteArray) :=
  [(.invariant,⟨#[1]⟩),(.migration,⟨#[2]⟩),(.activation,⟨#[3]⟩),(.presenter,⟨#[4]⟩)]
def initial (budget : Budget) : State :=
  bootstrap binding artifact [grant] budget ⟨0⟩ ⟨0⟩ 0 true true (some ⟨subjects⟩)
def token (s : State) : Token := (s.flight.map Flight.token).getD ⟨binding,999,.input⟩
def publication (s : State) : Publication := s.awaiting.getD ⟨binding,⟨0⟩,⟨0⟩,0,0,0,[]⟩
def copy (s : State) : Copy := s.copying.getD ⟨⟨binding,999,.input⟩,id,payload⟩
def remountToken (s : State) : Token := s.remountToken.getD ⟨binding,999,.remount⟩
def called (s : State) : State := (step s (.input s.binding ⟨#[20]⟩ grant)).state
def answer (s : State) (commit presentation generation buffer : Nat) (commands : List Command) : Accepted :=
  ⟨token s,⟨commit⟩,⟨presentation⟩,buffer,commands,generation,true,true,true,0⟩
def held (s : State) : State :=
  let c := called s
  (step c (.accepted (answer c 1 1 1 42 [⟨payload,grant⟩]))).state
def ack (s : State) : State := (step s (.hostAck (publication s))).state
def presented (s : State) (commit count : Nat) : State := (step s (.presented (token s) ⟨commit⟩ count true)).state
def released (s : State) : State := presented (ack (held s)) 1 1
def copying (s : State) : State := (step (released s) (.requestCopy id)).state
def sent (s : State) : State :=
  let c := copying s
  (step c (.copied (copy c))).state

def tight : State := initial ⟨1,6,8⟩
def dual : State := initial ⟨2,12,16⟩
def recordShort : State := initial ⟨1,5,8⟩
def byteShort : State := initial ⟨1,6,7⟩
def tightAck : Result := step (held tight) (.hostAck (publication (held tight)))
def tightAckDenied : State := (step tightAck.state (.rejected (token tightAck.state))).state
def tightAckRetried : Result := step tightAckDenied (.hostAck (publication (held tight)))
def tightReady : State := presented tightAckRetried.state 1 1

def oldSent : State := sent dual
def pending : State := called oldSent
def completionWhilePending : State := (step pending (.completion binding id 4 resultPayload)).state
def newAccepted : Result :=
  step completionWhilePending (.accepted (answer pending 2 2 2 52 [⟨payload,grant⟩]))
def unknown : State := (step oldSent (.dispatchUnknown binding id)).state
def unknownCompleted : State := (step unknown (.completion binding id 4 resultPayload)).state
def delivery : State := (step unknownCompleted (.requestDelivery id)).state
def delivered : State := (step delivery (.accepted (answer delivery 2 2 2 53 []))).state
def deliveryReady : State := presented (ack delivered) 2 0

def completed : State := (step oldSent (.completion binding id 4 resultPayload)).state
def conflictPayload : Payload := ⟨grant.completionSchema,⟨#[4]⟩⟩
def oversized : Payload := ⟨grant.completionSchema,⟨#[1,2,3,4,5]⟩⟩
def conflict : Result := step completed (.completion binding id 4 conflictPayload)
def oversizeKnown : Result := step completed (.completion binding id 4 oversized)

def candidate : Candidate := ⟨17,11,{artifact with identity := ⟨#[10]⟩},[grant]⟩
def receipts (c : Candidate) : List Receipt := subjects.map fun (k,s) => ⟨k,s,c.artifact⟩
def loaded (s : State) (c : Candidate) : State :=
  let offered := (step s (.offer c)).state
  (step offered (.loaded (token offered) [])).state
def cut (s : State) (c : Candidate) : State := (step (loaded s c) .turnEnd).state
def checkpointed (s : State) (c : Candidate) : State :=
  let cutoff := cut s c
  let cp : Checkpoint := ⟨s.binding.session,(token cutoff).nonce,c.id,c.artifact,⟨#[30,31]⟩⟩
  (step cutoff (.checkpoint (token cutoff) cp)).state
def validated (s : State) (c : Candidate) (ds : List Disposition) (buffer : Nat) : State :=
  let built := checkpointed s c
  (step built (.validate (token built) (receipts c) ds [] buffer)).state
def activate (s : State) (c : Candidate) (ds : List Disposition) (buffer : Nat) : State :=
  (step (validated s c ds buffer) (.activate c.id buffer)).state
def sealedState (s : State) (c : Candidate) (ds : List Disposition) (buffer : Nat) : State :=
  let active := activate s c ds buffer
  (step active (.activationAck (token active))).state

def activeSent : State := activate oldSent candidate [.rebind id grant] 66
def pausedUnknown : State := (step activeSent (.dispatchUnknown activeSent.binding id)).state
def revertedUnknown : State := (step pausedUnknown (.revert candidate.id)).state

def activeOrphan : State := activate (released dual) candidate [.orphan id] 66
def orphanReverted : State := (step activeOrphan (.revert candidate.id)).state

def handedOrphan : State := sealedState completed candidate [.orphan id] 66
def candidate2 : Candidate := ⟨18,12,{artifact with identity := ⟨#[11]⟩},[grant]⟩
def rebound : State := sealedState handedOrphan candidate2 [.rebind id grant] 67

def afterCut : State := validated completed candidate [.rebind id grant] 66
def postcutInput : Result := step afterCut (.input afterCut.binding ⟨#[21]⟩ grant)
def postcutNoCommit : Result :=
  step postcutInput.state (.accepted ⟨token postcutInput.state,afterCut.appCommit,afterCut.presentation,0,[],afterCut.generation,false,false,true,0⟩)

def reverted : State := (step activeSent (.revert candidate.id)).state
def firstRemountTimeout : Result := step reverted (.trapped (remountToken reverted) .timeout)
def firstRemountRejected : Result := step reverted (.rejected (remountToken reverted))
def firstRemountPresentationFailed : Result := step reverted (.presentationFailed (publication reverted))
def lateRemounted : Result := step firstRemountTimeout.state (.remounted (remountToken reverted))

def spare (s : State) : Bool := recordCount s.broker < s.broker.budget.records &&
  retainedPayloadBytes s.broker < s.broker.budget.retainedPayloadBytes && s.broker.table.length < s.broker.budget.entries

def cases : List (String × Bool) := [
  ("precall-exact-fit", let r := step tight (.input binding ⟨#[20]⟩ grant);
    r.error.isNone && decide (r.directives = [.call ⟨binding,0,.input⟩]) &&
    r.state.flight.any (fun f => f.reservation.records == 6 && f.reservation.bytes == 8 && f.reservation.entries == 1)),
  ("precall-record-one-short", let r := step recordShort (.input binding ⟨#[20]⟩ grant);
    r.error == some .restartNeeded && r.directives.isEmpty && decide (r.state = recordShort)),
  ("precall-byte-one-short", let r := step byteShort (.input binding ⟨#[20]⟩ grant);
    r.error == some .restartNeeded && r.directives.isEmpty && decide (r.state = byteShort)),
  ("full-reservation-ack-retry", tightAck.error.isNone && tightAck.state.flight.any (fun f => f.reservation == ⟨0,0,0⟩) &&
    tightAckDenied.awaiting == (held tight).awaiting && tightAckDenied.flight.isNone && tightAckRetried.error.isNone &&
    (token tightAck.state).nonce == 1 && (token tightAckRetried.state).nonce == 2 &&
    decide (tightReady.broker.released = [id]) && tightReady.awaiting.isNone),
  ("completion-preserves-pending-loan-token", pending.flight.isSome && decide (completionWhilePending.flight = pending.flight) &&
    completionWhilePending.nextNonce == pending.nextNonce && decide (completionFor completionWhilePending.broker id = some resultPayload)),
  ("pending-loan-accepted-batch", newAccepted.error.isNone && newAccepted.state.flight.isNone &&
    newAccepted.state.owned.length == 2 && decide (lookup newAccepted.state.broker secondId = some payload) &&
    decide (completionFor newAccepted.state.broker id = some resultPayload)),
  ("unknown-completion-coexist", decide (unknownCompleted.broker.unknown = [id]) &&
    decide (completionFor unknownCompleted.broker id = some resultPayload) && recordCount unknownCompleted.broker == 5),
  ("six-lifecycle-channels-after-admission", delivery.flight.isSome && delivered.awaiting.isSome &&
    deliveryReady.awaiting.isNone && deliveryReady.broker.table.length == 1 && recordCount deliveryReady.broker == 6 &&
    decide (deliveryReady.broker.handedOut = [id]) && decide (deliveryReady.broker.unknown = [id]) &&
    decide (deliveryReady.broker.deliveries = [⟨id,⟨2⟩⟩])),
  ("tight-delivery-extra-loan-denied", let s := (step (sent tight) (.completion binding id 4 resultPayload)).state;
    let r := step s (.requestDelivery id);
    r.error == some .restartNeeded && r.directives.isEmpty && decide (r.state = s)),
  ("conflicting-completion-semantic-not-capacity", spare completed &&
    (complete completed.broker id conflictPayload).error == some LakeportSession.Error.conflict &&
    conflict.error == some .restartNeeded && conflict.directives.isEmpty && decide (conflict.state = completed)),
  ("oversize-known-semantic-not-capacity", spare completed &&
    (markUnknown completed.broker id).error == some LakeportSession.Error.wrongPhase &&
    oversizeKnown.error == some .restartNeeded && oversizeKnown.directives.isEmpty && decide (oversizeKnown.state = completed)),
  ("paused-unknown-survives-revert", activeSent.phase == .activePendingPatch && activeSent.broker.unknown.isEmpty &&
    decide (pausedUnknown.broker.unknown = [id]) && revertedUnknown.binding.route.value == 3 &&
    decide (revertedUnknown.broker = pausedUnknown.broker)),
  ("switch-relative-unknown-equality-false", decide (revertedUnknown.broker.unknown ≠ activeSent.broker.unknown)),
  ("dispositions-deferred-until-seal", activeOrphan.phase == .activePendingPatch && activeOrphan.broker.withdrawn.isEmpty &&
    activeOrphan.dispositions.isEmpty && decide (orphanReverted.broker = activeOrphan.broker) && orphanReverted.broker.withdrawn.isEmpty),
  ("unhanded-orphan-seal-withdrawn", let s := sealedState (released dual) candidate [.orphan id] 66;
    s.phase == .sealed && decide (s.broker.withdrawn = [id]) && s.broker.handedOut.isEmpty &&
    decide (lookup s.broker id = some payload) && s.dispositions.contains (.orphan id)),
  ("handed-orphan-seal-visible-known", handedOrphan.phase == .sealed && handedOrphan.broker.withdrawn.isEmpty &&
    handedOrphan.broker.unknown.isEmpty && handedOrphan.dispositions.contains (.orphan id) &&
    decide (handedOrphan.broker.handedOut = [id]) && decide (completionFor handedOrphan.broker id = some resultPayload)),
  ("known-orphan-rebind-delivery-denied", rebound.phase == .sealed && rebound.binding.instanceId == 12 &&
    rebound.dispositions.contains (.rebind id grant) && rebound.dispositions.contains (.orphan id) && spare rebound &&
    (step rebound (.requestDelivery id)).error == some .denied && (step rebound (.requestDelivery id)).directives.isEmpty),
  ("postcut-input-invalidates-before-nocommit", postcutInput.error.isNone && postcutInput.state.reload.isNone &&
    postcutInput.directives.contains (.retire candidate.instanceId) && postcutNoCommit.error.isNone &&
    postcutNoCommit.state.reload.isNone && postcutNoCommit.state.appCommit == afterCut.appCommit),
  ("cut-control-legs-denied", let s := cut completed candidate;
    [step s (.hostAck (publication s)),step s (.presentationFailed (publication s)),step s (.remounted (remountToken s))].all
      (fun r => r.error == some .stale && r.directives.isEmpty && decide (r.state = s))),
  ("schema-replacement-offer-denied", let r := step dual (.offer {candidate with artifact := {candidate.artifact with schema := ⟨#[99]⟩}});
    r.error == some .denied && r.directives.isEmpty && decide (r.state = dual)),
  ("abi-replacement-offer-denied", let r := step dual (.offer {candidate with artifact := {candidate.artifact with abi := ⟨#[99]⟩}});
    r.error == some .denied && r.directives.isEmpty && decide (r.state = dual)),
  ("known-remount-first-timeout-stale", reverted.flight.isNone && reverted.remountBarrier &&
    firstRemountTimeout.error == some .stale && firstRemountTimeout.directives.isEmpty && decide (firstRemountTimeout.state = reverted)),
  ("known-remount-first-rejection-stale", firstRemountRejected.error == some .stale && firstRemountRejected.directives.isEmpty && decide (firstRemountRejected.state = reverted)),
  ("known-remount-first-presentation-failure-busy", firstRemountPresentationFailed.error == some .busy &&
    firstRemountPresentationFailed.directives.isEmpty && decide (firstRemountPresentationFailed.state = reverted)),
  ("known-remount-late-success-still-admitted", lateRemounted.error.isNone &&
    decide (lateRemounted.directives = [.call (token lateRemounted.state)]) && (token lateRemounted.state).purpose == .presentationAck)
]

def run : IO Unit := do
  for (name,passed) in cases do
    IO.println s!"{if passed then "PASS" else "FAIL"} {name}"

end LakeportSession.Supervisor.Stage2Fixtures
