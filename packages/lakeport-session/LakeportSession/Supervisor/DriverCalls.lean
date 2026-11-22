import LakeportSession.Supervisor.DriverState
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def deliveryHead (s : Supervisor.State) : Option OriginId :=
  (s.broker.completions.find? fun entry => deliveryLive s entry.origin).map Completion.origin

def startAck (s : State) (pub : Publication) (remount : Option Token := none) : Result :=
  if s.retries.ack.isSome then denied s
  else if match remount with | none => s.core.remountBarrier | some t => !firstLeg s t then denied s
  else
    let result := publish s (ackCore s.core pub)
    if result.error.isSome then result
    else match result.state.core.flight with
    | none => result
    | some f =>
      let source := match remount with | none => AckSource.hostAck pub f.token | some t => .remounted t pub f.token
      {result with state := {result.state with retries := {result.state.retries with ack := some ⟨source,pub,f.token,1,.flying⟩},         remountLeg := if remount.isSome then .evidenced else result.state.remountLeg}}

def retryAck (s : State) : Result :=
  match s.retries.ack with
  | none => denied s .wrongPhase
  | some previous =>
    if previous.status != .ready || previous.attemptsIssued ≥ s.profile.maxAckAttempts || !keyLive s previous.key then denied s
    else
      let result := publish s (ackCore s.core previous.publication)
      if result.error.isSome then result
      else match result.state.core.flight with
      | none => result
      | some f => {result with state := {result.state with retries := {result.state.retries with           ack := some {previous with attempt := f.token,attemptsIssued := previous.attemptsIssued + 1,status := .flying}}}}

def startDrain (s : State) : Result :=
  if s.drainsLeft == 0 then {denied s .denied with progress := .park .observerOverrun}
  else
    let issued := match s.retries.drain with
      | none => some 1
      | some previous =>
        if previous.status == .ready && previous.attemptsIssued < s.profile.maxDrainAttempts && keyLive s previous.key then
          some (previous.attemptsIssued + 1) else none
    match issued with
    | none => denied s .busy
    | some count =>
      let result := publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))
      if result.error.isSome then result
      else match result.state.core.flight with
      | none => result
      | some f => {result with state := {result.state with drainsLeft := s.drainsLeft - 1,           retries := {result.state.retries with drain := some ⟨f.token,count,.flying⟩}}}

def startDelivery (s : State) (id : OriginId) : Result :=
  let issued := match s.retries.delivery with
    | none => if deliveryHead s.core == some id then some 1 else none
    | some previous =>
      if previous.origin == id && previous.status == .ready &&
          previous.attemptsIssued < s.profile.maxDeliveryAttempts && keyLive s previous.deliveryKey then
        some (previous.attemptsIssued + 1) else none
  match issued with
  | none => denied s .busy
  | some count =>
    let result := publish s (deliveryCore s.core id)
    if result.error.isSome then result
    else match result.state.core.flight with
    | none => result
    | some f => {result with state := {result.state with retries := {result.state.retries with         delivery := some ⟨id,f.token,count,.flying⟩}}}

def startCopy (s : State) (id : OriginId) : Result :=
  let issued := match s.retries.copy with
    | none => some 1
    | some previous =>
      if previous.origin == id && previous.status == .ready && previous.attemptsIssued < s.profile.maxCopyAttempts &&
          keyLive s previous.copyKey then some (previous.attemptsIssued + 1) else none
  match issued with
  | none => denied s .busy
  | some count =>
    let result := publish s (requestCopy s.core id)
    if result.error.isSome then result
    else match result.state.core.copying with
    | none => result
    | some c => {result with state := {result.state with retries := {result.state.retries with         copy := some ⟨id,c.token,count,.flying⟩}}}

def rejectCall (s : State) (token : Token) : Result :=
  let result := publish s (Supervisor.prepare s.core (.rejected token))
  if result.error.isSome || result.state.core.binding != s.core.binding ||
      barredInstance result.state.core result.state.core.binding.instanceId then result
  else
    let ack := s.retries.ack.map fun r =>
      if r.status == .flying && r.attempt == token then
        {r with status := afterRejection r.attemptsIssued s.profile.maxAckAttempts} else r
    let drain := s.retries.drain.map fun r =>
      if r.status == .flying && r.attempt == token then
        {r with status := afterRejection r.attemptsIssued s.profile.maxDrainAttempts} else r
    let delivery := s.retries.delivery.map fun r =>
      if r.status == .flying && r.attempt == token then
        {r with status := afterRejection r.attemptsIssued s.profile.maxDeliveryAttempts} else r
    {result with state := {result.state with retries := {result.state.retries with ack := ack,drain := drain,delivery := delivery}}}

def failCopy (s : State) (token : Token) : Result :=
  let result := publish s (Supervisor.prepare s.core (.copyFailed token))
  if result.error.isSome then result
  else match s.retries.copy with
  | none => result
  | some previous =>
    if previous.status != .flying || previous.attempt != token then result
    else {result with state := {result.state with retries := {result.state.retries with copy := some       {previous with status := afterRejection previous.attemptsIssued s.profile.maxCopyAttempts}}}}

def acceptCall (s : State) (reply : Accepted) : Result :=
  let result := publish s (acceptCore s.core reply)
  if result.error.isSome then result
  else
    {result with state := {result.state with retries := {result.state.retries with       drain := result.state.retries.drain.filter (fun r => r.attempt != reply.token),       delivery := result.state.retries.delivery.filter (fun r => r.attempt != reply.token)}}}
end LakeportSession.Supervisor.Driver
