import LakeportSession.Supervisor.Kernel
namespace LakeportSession.Supervisor.Fixtures

def binding : Binding := ⟨⟨1⟩,10,⟨1⟩,7⟩
def artifact : Artifact := ⟨⟨#[1]⟩,⟨#[2]⟩,⟨#[3]⟩⟩
def grant : Grant := ⟨4,5,6,7,⟨#[8]⟩,⟨#[9]⟩,1,4,4⟩
def payload : Payload := ⟨⟨#[8]⟩,⟨#[1,2]⟩⟩
def resultPayload : Payload := ⟨⟨#[9]⟩,⟨#[3]⟩⟩
def requirements : List (PropertyKind × ByteArray) :=
  [(.invariant,⟨#[1]⟩),(.migration,⟨#[2]⟩),(.activation,⟨#[3]⟩),(.presenter,⟨#[4]⟩)]
def initial : State := bootstrap binding artifact [grant] ⟨10,60,80⟩ ⟨0⟩ ⟨0⟩ 0 true true (some ⟨requirements⟩)

def token (s : State) : Token := (s.flight.map Flight.token).getD ⟨binding,999,.input⟩
def pub (s : State) : Publication := s.awaiting.getD ⟨binding,⟨0⟩,⟨0⟩,0,0,0,[]⟩
def copy (s : State) : Copy := s.copying.getD ⟨⟨binding,999,.input⟩,⟨⟨1⟩,⟨1⟩,⟨1⟩,0⟩,payload⟩
def called : State := (step initial (.input binding ⟨#[20]⟩ grant)).state
def accepted : Accepted := ⟨token called,⟨1⟩,⟨1⟩,42,[⟨payload,grant⟩],1,true,true,true,0⟩
def held : State := (step called (.accepted accepted)).state
def id : OriginId := ⟨⟨1⟩,⟨1⟩,⟨1⟩,0⟩
def ackCalled : State := (step held (.hostAck (pub held))).state
def ackDenied : State := (step ackCalled (.rejected (token ackCalled))).state
def ackRetried : State := (step ackDenied (.hostAck (pub held))).state
def ready : State := (step ackRetried (.presented (token ackRetried) ⟨1⟩ 1 true)).state
def copying : State := (step ready (.requestCopy id)).state
def sent : State := (step copying (.copied (copy copying))).state
def completed : State := (step sent (.completion binding id 4 resultPayload)).state

def candidate : Candidate := ⟨17,11,{artifact with identity := ⟨#[10]⟩},[grant]⟩

def reloadInitial : State := completed
def offered : State := (step reloadInitial (.offer candidate)).state
def loaded : State := (step offered (.loaded (token offered) [])).state
def cut : State := (step loaded .turnEnd).state
def checkpoint : Checkpoint := ⟨binding.session,(token cut).nonce,17,candidate.artifact,⟨#[30,31]⟩⟩
def checkpointed : State := (step cut (.checkpoint (token cut) checkpoint)).state
def receipts : List Receipt := requirements.map fun (k,s) => ⟨k,s,candidate.artifact⟩
def validated : State := (step checkpointed (.validate (token checkpointed) receipts [.rebind id grant] [] 66)).state
def activated : State := (step validated (.activate 17 66)).state
def sealed : State := (step activated (.activationAck (token activated))).state

def reverted : State := (step activated (.revert 17)).state
def remountHost : State := (step reverted (.remounted (reverted.remountToken.getD ⟨binding,999,.remount⟩))).state
def resumed : State := (step remountHost (.presented (token remountHost) ⟨1⟩ 0 true)).state
def deliverCalled : State := (step completed (.requestDelivery id)).state
def deliverAccepted : Accepted := ⟨token deliverCalled,⟨2⟩,⟨2⟩,50,[],2,true,true,true,0⟩
def delivered : State := (step deliverCalled (.accepted deliverAccepted)).state

def drainCalled : State := (step {initial with observerQueueEmpty := false} (.drainObserver binding grant)).state
def drained : State := (step drainCalled (.accepted ⟨token drainCalled,⟨1⟩,⟨1⟩,99,[],1,true,true,true,0⟩)).state
def drainAck : State := (step drained (.hostAck (pub drained))).state
def drainReady : State := (step drainAck (.presented (token drainAck) ⟨1⟩ 0 true)).state

def twice : State := Id.run do
  let c := {candidate with id := 18, instanceId := 12}
  let offered := (step sealed (.offer c)).state
  let loaded := (step offered (.loaded (token offered) [])).state
  let cut := (step loaded .turnEnd).state
  let cp : Checkpoint := ⟨binding.session,(token cut).nonce,18,c.artifact,⟨#[31]⟩⟩
  let built := (step cut (.checkpoint (token cut) cp)).state
  let valid := (step built (.validate (token built) receipts [.rebind id grant] [] 67)).state
  let active := (step valid (.activate 18 67)).state
  return (step active (.activationAck (token active))).state

def remountCall : State := (step held (.presentationFailed (pub held))).state
def remountPatch : State := (step remountCall (.remountPrepared (token remountCall) 2 71)).state
def remountAck : State := (step remountPatch (.hostAck (pub remountPatch))).state
def remountReady : State := (step remountAck (.presented (token remountAck) ⟨1⟩ 1 true)).state

-- Reachable target-admission regressions; no raw State is used for this chain.
def loadedInputCalled : State := (step loaded (.input binding ⟨#[21]⟩ grant)).state
def malformedLoaded : Accepted :=
  {accepted with token := token loadedInputCalled, appCommit := ⟨2⟩, presentation := ⟨2⟩, generation := 2, commands := [⟨resultPayload,grant⟩]}
def loadedFaultResult : Result := step loadedInputCalled (.accepted malformedLoaded)
def loadedFault : State := loadedFaultResult.state
def afterLoadedFault : Result := step loadedFault .turnEnd

def readyInputCalled : State := (step ready (.input binding ⟨#[22]⟩ grant)).state
def readyFault : State := (step readyInputCalled (.accepted {malformedLoaded with token := token readyInputCalled})).state

def timeoutRollback : Result := step activated (.trapped (token activated) .timeout)
def timeoutRemounted : Result :=
  step timeoutRollback.state (.remounted (timeoutRollback.state.remountToken.getD ⟨binding,999,.remount⟩))
def timeoutPresented : State :=
  (step timeoutRemounted.state (.presented (token timeoutRemounted.state) ⟨1⟩ 0 true)).state

/-- Independent fault-output whitelist; operational constructors are explicit. -/
def faultOutput : Directive → Bool
  | .quarantine _ | .retire _ | .targetRefused _ | .unknownOutcome _ => true
  | .call _ | .patch _ _ _ _ _ | .copyPayload _ | .dispatchGo _ _ | .remount _ _ => false

def unsafeQuarantineProposal : Result :=
  admitProposal loadedFault (ok loadedFault [.call ⟨binding,999,.input⟩])
def unsafeRetiredProposal : Result :=
  let old : Token := ⟨binding,999,.input⟩
  admitProposal sealed (ok sealed [.call old,.patch binding ⟨1⟩ 1 42 999,.remount old [],
    .copyPayload ⟨old,id,payload⟩])

def ackTrapped : Result := step ackCalled (.trapped (token ackCalled) .trap)
def ackTimedOut : Result := step ackCalled (.trapped (token ackCalled) .timeout)
def ackAfterTimeout : Result := step ackTimedOut.state (.hostAck (pub held))
def latePresentedAfterTimeout : Result :=
  step ackAfterTimeout.state (.presented (token ackCalled) ⟨1⟩ 1 true)

-- Stage1 discriminators follow real step traces; fixtures import Kernel only.
def nonceNoop : State := (step called (.accepted ⟨token called,⟨0⟩,⟨0⟩,0,[],0,false,false,true,0⟩)).state
def nonceSecondResult : Result := step nonceNoop (.input binding ⟨#[21]⟩ grant)
def nonceSecondRejected : State := (step nonceSecondResult.state (.rejected (token nonceSecondResult.state))).state
def nonceThirdResult : Result := step nonceSecondRejected (.input binding ⟨#[22]⟩ grant)
def wrongRemountToken : Token :=
  let current := reverted.remountToken.getD ⟨binding,999,.remount⟩
  {current with nonce := current.nonce + 1}
def wrongRemountResult : Result := step reverted (.remounted wrongRemountToken)
def remountAckTimeout : Result := step remountHost (.trapped (token remountHost) .timeout)
def remountAckAfterTimeout : Result :=
  step remountAckTimeout.state (.remounted (reverted.remountToken.getD ⟨binding,999,.remount⟩))

def cases : List (String × Bool) := [
  ("serving-directed-call", called.flight.isSome && called.nextNonce == 1),
  ("positive-enroll-held", decide (lookup held.broker id = some payload) && !eligible held.broker id),
  ("host-ack-not-release", !eligible ackCalled.broker id),
  ("failed-ack-second-leg-retained", decide (ackDenied.awaiting = held.awaiting) && ackDenied.flight.isNone && !eligible ackDenied.broker id),
  ("failed-ack-fresh-nonce", (token ackRetried).nonce != (token ackCalled).nonce),
  ("presented-release", eligible ready.broker id && ready.awaiting.isNone),
  ("omitted-copy-no-go", decide ((step ready (.copied (copy copying))).state = ready) && (step ready (.copied (copy copying))).directives.isEmpty),
  ("wrong-copy-exact-old", decide ((step copying (.copied {copy copying with payload := resultPayload})).state = copying) && (step copying (.copied {copy copying with payload := resultPayload})).directives.isEmpty),
  ("productive-copy-go", sent.broker.handedOut.contains id && sent.copying.isNone && decide ((step copying (.copied (copy copying))).directives = [.dispatchGo ⟨id⟩ (copy copying).token.nonce])),
  ("duplicate-copy-no-go", decide ((step sent (.copied (copy copying))).state = sent) && (step sent (.copied (copy copying))).directives.isEmpty),
  ("copy-failure-no-handout", (step copying (.copyFailed (copy copying).token)).state.broker.handedOut.isEmpty),
  ("stale-session", decide ((step initial (.input {binding with session := ⟨2⟩} ByteArray.empty grant)).state = initial)),
  ("stale-instance", decide ((step initial (.input {binding with instanceId := 99} ByteArray.empty grant)).state = initial)),
  ("stale-route", decide ((step initial (.input {binding with route := ⟨99⟩} ByteArray.empty grant)).state = initial)),
  ("stale-host-epoch", decide ((step initial (.input {binding with hostEpoch := 99} ByteArray.empty grant)).state = initial)),
  ("stale-reply-nonce", decide ((step called (.accepted {accepted with token := {accepted.token with nonce := 99}})).state = called)),
  ("wrong-ack-generation", decide ((step held (.hostAck {pub held with generation := 99})).state = held)),
  ("zero-ack-reservation", let start := bootstrap binding artifact [grant] ⟨1,6,8⟩ ⟨0⟩ ⟨0⟩ 0 true true;
    let call := (step start (.input binding ByteArray.empty grant)).state;
    let tight := (step call (.accepted {accepted with token := token call})).state;
    (step tight (.hostAck (pub tight))).state.flight.isSome),
  ("postgo-unknown", (step sent (.dispatchUnknown binding id)).state.broker.unknown.contains id),
  ("productive-completion", decide (completionFor completed.broker id = some resultPayload)),
  ("completion-schema-denied", decide ((step sent (.completion binding id 4 payload)).state = sent)),
  ("productive-reload-cut", cut.phase == .cut),
  ("checkpoint-exact-transfer", checkpointed.flight.any fun f => f.input == checkpoint.bytes),
  ("productive-reload-validated", validated.phase == .validated),
  ("productive-reload-seal", sealed.phase == .sealed && sealed.binding.route.value == 2 &&
    decide (lookup sealed.broker id = some payload) && sealed.dispositions.contains (.rebind id grant)),
  ("pending-patch-copy-paused", decide ((step activated (.requestCopy id)).state = activated)),
  ("pending-patch-revert-barrier", let r := (step activated (.revert 17)).state;
    r.remountBarrier && r.binding.route.value == 3 && decide (r.broker = activated.broker)),
  ("postseal-revert-denied", decide ((step sealed (.revert 17)).state = sealed)),
  ("candidate-trap-isolated", let r := (step offered (.trapped (token offered))).state;
    r.binding == binding && r.quarantined.contains 11 && !r.quarantined.contains 10),
  ("policy-absent-denied", let noPolicy := {checkpointed with policy := none};
    decide ((step noPolicy (.validate (token checkpointed) receipts [.rebind id grant] [] 66)).state = noPolicy)),
  ("candidate-effects-denied", (step offered (.loaded (token offered) [⟨payload,grant⟩])).state.quarantined.contains 11 && decide ((step offered (.loaded (token offered) [⟨payload,grant⟩])).state.binding = binding)),
  ("productive-delivery-call", (step completed (.requestDelivery id)).state.flight.isSome),
  ("productive-delivery-record", delivered.broker.deliveries.contains ⟨id,⟨2⟩⟩),
  ("revert-resumed-old-input", (step resumed (.input resumed.binding ByteArray.empty grant)).state.flight.isSome),
  ("noop-nocommit", let r := step called (.accepted ⟨token called,⟨0⟩,⟨0⟩,0,[],0,false,false,true,0⟩);
    r.error.isNone && r.state.awaiting.isNone && r.state.generation == 0),
  ("offer-policy-unavailable", (step {initial with policy := none} (.offer candidate)).error == some .policyUnavailable),
  ("wrong-activation-buffer", decide ((step validated (.activate 17 999)).state = validated)),
  ("observer-drain-resumes-input", (step drainReady (.input binding ByteArray.empty grant)).state.flight.isSome && drainReady.broker.table.isEmpty),
  ("two-consecutive-reloads", twice.phase == .sealed && twice.binding.route.value == 3 && twice.binding.instanceId == 12 && twice.activations.length == 2 && decide (lookup twice.broker id = some payload)),
  ("remount-same-origins", decide ((pub remountPatch).origins = [id]) && remountPatch.broker.table.length == 1 && eligible remountReady.broker id),
  ("authentic-oversize-unknown", let r := step sent (.completion binding id 4 ⟨grant.completionSchema,⟨#[1,2,3,4,5]⟩⟩);
    r.state.broker.unknown.contains id && decide (r.directives = [.unknownOutcome id])),
  ("committed-empty-needs-ack", (step called (.accepted {accepted with commands := [], needsAck := false})).error == some .appContractFault),
  ("candidate-instance-never-reused", let trapped := (step offered (.trapped (token offered))).state;
    (step trapped (.offer candidate)).error.isSome),
  ("rebuild-no-fresh-budget", decide ((step checkpointed (.validate (token checkpointed) receipts [.rebind id grant] [] 66 {newJobsLeft := 1})).state = checkpointed)),
  ("reseed-diagnostics-retained", sealed.lastRebuildClaim.isSome),
  ("stale-composition-end-blocks-cut", let s1 := (step loaded (.composition binding 4 1 1 true)).state;
    let s2 := (step s1 (.composition binding 4 1 1 false)).state;
    let s3 := (step s2 (.composition binding 4 1 2 true)).state;
    let s4 := (step s3 (.composition binding 4 1 1 false)).state;
    s4.composing && decide (s4 = s3) && (step s4 .turnEnd).error == some .busy),
  ("candidate-id-never-reused", (step sealed (.offer {candidate with instanceId := 99})).error.isSome),
  ("loaded-app-call-token-bound", decide ((step loaded (.input binding ⟨#[21]⟩ grant)).directives = [.call (token loadedInputCalled)]) && loadedInputCalled.reload.isSome),
  ("loaded-malformed-quarantine-cleanup", loadedFaultResult.error == some .appContractFault &&
    loadedFault.quarantined.contains 10 && loadedFault.retiredInstances.contains 11 &&
    loadedFault.reload.isNone && decide (loadedFaultResult.directives = [.quarantine 10,.retire 11])),
  ("loaded-quarantine-turnend-no-call", afterLoadedFault.directives.isEmpty && decide (afterLoadedFault.state = loadedFault)),
  ("quarantined-eligible-copy-denied", eligible readyFault.broker id && (step readyFault (.requestCopy id)).directives.isEmpty &&
    decide ((step readyFault (.requestCopy id)).state = readyFault)),
  ("checkpoint-call-token-bound", decide ((step cut (.checkpoint (token cut) checkpoint)).directives = [.call (token checkpointed)]) &&
    (token checkpointed).binding.instanceId == 11 && (checkpointed.flight.any fun f => f.input == checkpoint.bytes)),
  ("timeout-rollback-keeps-bars", timeoutRollback.error == some .appContractFault && timeoutRollback.state.binding.instanceId == 10 &&
    timeoutRollback.state.quarantined.contains 11 && timeoutRollback.state.retiredInstances.contains 11 &&
    timeoutRollback.state.binding.route.value == 3),
  ("timeout-old-ack-token-bound", decide (timeoutRemounted.directives = [.call (token timeoutRemounted.state)]) &&
    (token timeoutRemounted.state).binding.instanceId == 10 && (token timeoutRemounted.state).purpose == .presentationAck &&
    timeoutRemounted.state.quarantined.contains 11 && timeoutRemounted.state.retiredInstances.contains 11),
  ("timeout-resumed-live-old", (step timeoutPresented (.input timeoutPresented.binding ByteArray.empty grant)).state.flight.isSome),
  ("central-quarantine-target-denied", unsafeQuarantineProposal.error == some .appContractFault &&
    unsafeQuarantineProposal.directives.all faultOutput && unsafeQuarantineProposal.state.quarantined.contains 10),
  ("central-retired-operations-denied", unsafeRetiredProposal.error == some .appContractFault &&
    unsafeRetiredProposal.directives.all faultOutput && unsafeRetiredProposal.state.retiredInstances.contains 10),
  ("final-history-rejects-erasure", let r := admitProposal loadedFault (ok {loadedFault with quarantined := [], retiredInstances := []});
    r.state.quarantined.contains 10 && r.state.retiredInstances.contains 11),
  ("ack-trap-timeout-withdraw-no-release", [ackTrapped,ackTimedOut].all (fun r =>
    r.error == some .appContractFault && r.state.quarantined.contains 10 &&
    r.state.broker.withdrawn.contains id && r.state.broker.released.isEmpty && r.state.broker.handedOut.isEmpty)),
  ("ack-timeout-first-leg-retry-denied", ackAfterTimeout.directives.isEmpty &&
    decide (ackAfterTimeout.state = ackTimedOut.state) && ackAfterTimeout.state.quarantined.contains 10),
  ("ack-timeout-late-presented-denied", latePresentedAfterTimeout.directives.isEmpty &&
    decide (latePresentedAfterTimeout.state = ackTimedOut.state) && latePresentedAfterTimeout.state.broker.released.isEmpty),
  ("copying-input-exact-old", let r := step copying (.input binding ⟨#[23]⟩ grant);
    copying.copying.isSome && r.error == some .busy && r.directives.isEmpty && decide (r.state = copying)),
  ("sequential-call-nonces-fresh", (token called).nonce == 0 && (token nonceSecondResult.state).nonce == 1 &&
    (token nonceThirdResult.state).nonce == 2 && nonceThirdResult.state.nextNonce == 3 &&
    decide (nonceSecondResult.directives = [.call (token nonceSecondResult.state)]) &&
    decide (nonceThirdResult.directives = [.call (token nonceThirdResult.state)])),
  ("wrong-remount-nonce-exact-old", wrongRemountResult.error == some .stale &&
    wrongRemountResult.directives.isEmpty && decide (wrongRemountResult.state = reverted)),
  ("rollback-remount-ack-token-bound", let current := reverted.remountToken.getD ⟨binding,999,.remount⟩;
    decide ((step reverted (.remounted current)).directives = [.call (token remountHost)]) &&
    (token remountHost).purpose == .presentationAck && (pub remountHost).callNonce == current.nonce &&
    decide ((pub remountHost).binding = reverted.binding) && (pub remountHost).origins.isEmpty),
  ("remount-ack-timeout-barred-without-publication", remountAckTimeout.state.remountBarrier &&
    remountAckTimeout.state.awaiting.isNone && remountAckTimeout.state.quarantined.contains 10 &&
    remountAckAfterTimeout.directives.isEmpty && decide (remountAckAfterTimeout.state = remountAckTimeout.state)),
  ("empty-awaiting-host-ack-denied", let r := step initial (.hostAck (pub initial));
    r.error == some .stale && r.directives.isEmpty && decide (r.state = initial))
 ]
end LakeportSession.Supervisor.Fixtures

def main : IO Unit := do
  for (name,passed) in LakeportSession.Supervisor.Fixtures.cases do
    IO.println s!"{if passed then "PASS" else "FAIL"} {name}"
