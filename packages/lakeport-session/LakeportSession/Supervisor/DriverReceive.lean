import LakeportSession.Supervisor.DriverCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def receive (s : State) : External → Result
  | .input binding bytes =>
    let result := publish s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant))
    if result.error.isSome then result
    else {result with state := {result.state with drainsLeft := s.profile.maxDrainChain}}
  | .rejected token => rejectCall s token
  | .accepted reply => acceptCall s reply
  | .trapped token failure => publish s (Supervisor.prepare s.core (.trapped token failure))
  | .presentationFailed pub => publish s (presentationFailedCore s.core pub)
  | .remountPrepared token generation buffer => publish s (Supervisor.prepare s.core (.remountPrepared token generation buffer))
  | .hostAck pub => startAck s pub
  | .presented token commit count empty => publish s (presentedReply s.core token commit count empty)
  | .copied copy => publish s (copied s.core copy) copy.token.nonce
  | .copyFailed token => failCopy s token
  | .completion binding origin principal payload => publish s (Supervisor.prepare s.core (.completion binding origin principal payload))
  | .observeHost binding idle transient => publish s (Supervisor.prepare s.core (.observeHost binding idle transient))
  | .composition binding node incarnation sequence started => publish s (Supervisor.prepare s.core (.composition binding node incarnation sequence started))
  | .dispatchUnknown binding origin => publish s (Supervisor.prepare s.core (.dispatchUnknown binding origin))
  | .remounted token =>
    if !firstLeg s token then denied s
    else match s.core.awaiting with
    | none => denied s
    | some pub => startAck s pub (some token)
  | .remountFailed token failure => firstRemountFailure s token failure
  | .resume key => resume s key
  | .typedPlan bytes => publish s (Supervisor.prepare s.core (.typedPlan bytes))
  | .abortCandidate id => publish s (reloadStep s.core (.abortCandidate id))
  | .offer candidate profile =>
    match offerProfile s candidate profile with
    | .error error => denied s error
    | .ok snapshot =>
      let result := publish s (offerCore s.core candidate)
      if result.error.isSome then result
      else {result with state := {result.state with profileSnapshot := some snapshot}}
  | .loaded token effects => publish s (reloadStep s.core (.loaded token effects))
  | .checkpoint token checkpoint => publish s (checkpointCore s.core token checkpoint)
  | .validate token receipts dispositions commands buffer claim =>
    match s.core.reload with
    | none => denied s .wrongPhase
    | some reload =>
      if !dispositionsAdmitted s.core reload.candidate dispositions then denied s .denied
      else publish s (reloadStep s.core (.validate token receipts dispositions commands buffer claim))
  | .activationAck token => publish s (reloadStep s.core (.activationAck token))

/-- Internal intents remain checked even if a raw constructor is called directly;
in particular occupied delivery intent cannot be bypassed with another origin. -/
def executeInternal (s : State) : Internal → Result
  | .ack => retryAck s
  | .drain => startDrain s
  | .delivery origin => startDelivery s origin
  | .copy origin => startCopy s origin
  | .cut id =>
    match s.core.reload,s.profileSnapshot with
    | some reload,some snapshot =>
      if reload.candidate.id != id || !snapshotMatches s snapshot then denied s
      else publish s (cutCore s.core)
    | _,_ => denied s .wrongPhase
  | .activate id buffer =>
    match s.core.reload,s.profileSnapshot with
    | some reload,some snapshot =>
      if reload.candidate.id != id || !snapshotMatches s snapshot || snapshot.offeredFrom != s.core.binding ||
          snapshot.oldProfile != s.profile || !snapshot.candidateProfile.valid reload.candidate.grants then denied s
      else publish s (reloadStep s.core (.activate id buffer))
    | _,_ => denied s .wrongPhase
  | .revertPending id =>
    match s.profileSnapshot with
    | none => {denied s .restartNeeded with progress := .park .restartNeeded}
    | some snapshot =>
      if !snapshotMatches s snapshot then {denied s .restartNeeded with progress := .park .restartNeeded}
      else publish s (reloadStep s.core (.revert id))
  | .abandonCut id =>
    if s.core.phase != .cut || s.core.flight.isSome then denied s .wrongPhase
    else publish s (reloadStep s.core (.abortCandidate id))
end LakeportSession.Supervisor.Driver
