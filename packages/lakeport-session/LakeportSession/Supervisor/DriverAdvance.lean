import LakeportSession.Supervisor.DriverReceive
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Internal driver selector and one-transition `advance` (adopted counsel D1–D5).
Theorem-free runtime surface: definitions only. Guards that campaign mutants
target keep one conjunct per line so anchors are unique. -/

/-- One ordinary class: no demand, an admissible intent, or a visible blocker. -/
inductive Lane where
  | quiet
  | run (intent : Internal)
  | blocked (reason : Park)
  deriving DecidableEq

def Internal.cleanup : Internal → Bool
  | .abandonCut _ | .revertPending _ => true
  | _ => false

/-- Exactly the head tested by kernel `requestCopy`. -/
def copyHead (s : Supervisor.State) : Option OriginId :=
  (s.broker.table.find? fun entry => eligible s.broker entry.origin).map Entry.origin

def copyLane (s : State) : Lane :=
  match copyHead s.core with
  | none => .quiet
  | some id =>
    match s.retries.copy with
    | none => .run (.copy id)
    | some retry =>
      match retry.status with
      | .waiting => .blocked .retryWaiting
      | .exhausted => .blocked .retryExhausted
      | .ready =>
        if retry.origin == id &&
            decide (retry.attemptsIssued < s.profile.maxCopyAttempts) &&
            keyLive s retry.copyKey then
          .run (.copy id)
        else .blocked .restartNeeded
      | .flying => .blocked .restartNeeded

def drainIssue (s : State) : Lane :=
  if s.core.grants.contains s.profile.observerGrant &&
      capacity s.core (grantReservation s.profile.observerGrant) then
    .run .drain
  else .blocked .restartNeeded

def drainLane (s : State) : Lane :=
  if s.core.observerQueueEmpty then .quiet
  else if s.drainsLeft == 0 then .blocked .observerOverrun
  else
    match s.retries.drain with
    | none => drainIssue s
    | some retry =>
      match retry.status with
      | .waiting => .blocked .retryWaiting
      | .exhausted => .blocked .retryExhausted
      | .ready =>
        if decide (retry.attemptsIssued < s.profile.maxDrainAttempts) &&
            keyLive s retry.key then
          drainIssue s
        else .blocked .restartNeeded
      | .flying => .blocked .restartNeeded

def deliveryIssue (s : State) (id : OriginId) : Lane :=
  match s.core.owned.find? (fun owner => owner.origin == id) with
  | some owner =>
    if capacity s.core (grantReservation owner.grant) then .run (.delivery id)
    else .blocked .restartNeeded
  | none => .blocked .restartNeeded

def deliveryLane (s : State) : Lane :=
  if !s.core.observerQueueEmpty then .quiet
  else
    match s.retries.delivery with
    | none =>
      match deliveryHead s.core with
      | none => .quiet
      | some id => deliveryIssue s id
    | some retry =>
      match retry.status with
      | .waiting => .blocked .retryWaiting
      | .exhausted => .blocked .retryExhausted
      | .ready =>
        if decide (retry.attemptsIssued < s.profile.maxDeliveryAttempts) &&
            keyLive s retry.deliveryKey then
          deliveryIssue s retry.origin
        else .blocked .restartNeeded
      | .flying => .blocked .restartNeeded

def ordinaryLanes (s : State) : List Lane := [copyLane s, drainLane s, deliveryLane s]

def firstRun : List Lane → Option Internal
  | [] => none
  | .run intent :: _ => some intent
  | _ :: rest => firstRun rest

def firstBlock (lanes : List Lane) : Option Park :=
  if lanes.contains (.blocked .retryWaiting) then some .retryWaiting
  else lanes.findSome? fun lane => match lane with
    | .blocked reason => some reason
    | _ => none

/-- Evaluated only in the idle tier, which supplies `idle` and the live active instance. -/
def activateTarget (s : State) : Option (Nat × Nat) :=
  match s.core.reload, s.profileSnapshot with
  | some reload, some snapshot =>
    match reload.cut, reload.patchBuffer with
    | some cut, some buffer =>
      if s.core.phase == .validated &&
          snapshotMatches s snapshot &&
          snapshot.offeredFrom == s.core.binding &&
          snapshot.oldProfile == s.profile &&
          snapshot.candidateProfile.valid reload.candidate.grants &&
          !barredInstance s.core reload.candidate.instanceId &&
          cut.binding == s.core.binding &&
          cut.watermark == watermark s.core &&
          cut.openOrigins == openOrigins s.core &&
          !s.core.activations.contains (s.core.binding.session, cut.nonce, reload.candidate.id) &&
          !s.core.composing &&
          s.core.hostIdle &&
          !s.core.transient &&
          s.core.observerQueueEmpty then
        some (reload.candidate.id, buffer)
      else none
    | _, _ => none
  | _, _ => none

def cutTarget (s : State) : Option Nat :=
  match s.core.reload, s.profileSnapshot with
  | some reload, some snapshot =>
    if s.core.phase == .loaded &&
        snapshotMatches s snapshot &&
        !barredInstance s.core reload.candidate.instanceId &&
        s.core.observerQueueEmpty &&
        s.core.hostIdle &&
        !s.core.composing &&
        !s.core.transient then
      some reload.candidate.id
    else none
  | _, _ => none

def seamStop (s : State) : Selection :=
  match s.core.reload with
  | none => .wait .noWork
  | some _ =>
    if s.core.phase == .loaded || s.core.phase == .validated then
      if !s.core.hostIdle || s.core.transient then .wait .host
      else if s.core.composing then .wait .composition
      else .park .restartNeeded
    else .park .restartNeeded

def idleSelect (s : State) : Selection :=
  match activateTarget s with
  | some (id, buffer) => .run (.activate id buffer)
  | none =>
    match firstRun (ordinaryLanes s) with
    | some intent => .run intent
    | none =>
      match cutTarget s with
      | some id => .run (.cut id)
      | none =>
        match firstBlock (ordinaryLanes s) with
        | some reason => .park reason
        | none => seamStop s

def pausedSelect (s : State) : Selection :=
  match s.core.reload, s.profileSnapshot with
  | some reload, some snapshot =>
    if snapshotMatches s snapshot &&
        !barredInstance s.core reload.oldBinding.instanceId then
      .run (.revertPending reload.candidate.id)
    else .park .restartNeeded
  | _, _ => .park .restartNeeded

def deadCut (s : State) : Option Nat :=
  if s.core.phase == .cut then s.core.reload.map (fun reload => reload.candidate.id) else none

def rollbackSelect (s : State) : Selection :=
  match s.remountLeg with
  | .issued =>
    match s.core.remountToken with
    | some token => .wait (.remountReply token)
    | none => .park .restartNeeded
  | .refused => .park .remountRefused
  | .failed => .park .authorityFault
  | .none | .evidenced => .park .restartNeeded

def ackSelect (s : State) : Selection :=
  match s.retries.ack with
  | none => if s.core.remountBarrier then .park .restartNeeded else .wait .presentation
  | some retry =>
    match retry.status with
    | .waiting => .park .retryWaiting
    | .exhausted => .park .retryExhausted
    | .ready =>
      if decide (retry.attemptsIssued < s.profile.maxAckAttempts) &&
          keyLive s retry.key &&
          capacity s.core ⟨0, 0, 0⟩ then
        .run .ack
      else .park .restartNeeded
    | .flying => .park .restartNeeded

def nextInternal (s : State) : Selection :=
  if s.core.flight.isSome || s.core.copying.isSome then .wait .pending
  else if paused s.core then pausedSelect s
  else
    match deadCut s with
    | some id => .run (.abandonCut id)
    | none =>
      if barredInstance s.core s.core.binding.instanceId then .park .authorityFault
      else if s.core.remountBarrier && s.remountLeg != .evidenced then rollbackSelect s
      else if s.core.awaiting.isSome || s.core.remountBarrier then ackSelect s
      else idleSelect s

def advance (s : State) : Result :=
  match nextInternal s with
  | .run intent => executeInternal s intent
  | .wait reason => {unchanged s with progress := .wait reason}
  | .park reason => {unchanged s with progress := .park reason}

def internalMeasure (s : State) : Nat :=
  if s.core.flight.isSome || s.core.copying.isSome then 0
  else if paused s.core || s.core.phase == .cut then 2
  else 1

inductive Step where
  | receive (message : External)
  | advance
  deriving DecidableEq

def stepResult (s : State) : Step → Result
  | .receive message => receive s message
  | .advance => advance s

def drive (s : State) : List Step → State
  | [] => s
  | step :: rest => drive (stepResult s step).state rest

end LakeportSession.Supervisor.Driver
