import LakeportSession.Supervisor.Targets
namespace LakeportSession.Supervisor

/-- External bootstrap data is a port claim; raw constructors are not trusted.
This constructor owns the fresh journal and all supervisor serial histories. -/
def bootstrap (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (observerQueueEmpty hostIdle : Bool) (policy : Option Policy := none) (jobsLeft : Nat := 0) : State :=
  {binding := binding,artifact := artifact,grants := grants,broker := init budget,usedInstances := [binding.instanceId], appCommit := commit,presentation := presentation,generation := generation, observerQueueEmpty := observerQueueEmpty,hostIdle := hostIdle,policy := policy,observerJobsLeft := jobsLeft}

def reject (s : State) (e : Error) : Result := ⟨s, some e, [], []⟩
def ok (s : State) (ds : List Directive := []) (as : List Action := []) : Result :=
  ⟨s, none, ds, as⟩
def watermark (s : State) : Watermark :=
  ⟨s.broker.table.length, s.broker.withdrawn.length, s.broker.deliveries.length⟩
def openOrigins (s : State) : List OriginId :=
  (s.broker.table.map Entry.origin).filter fun id =>
    !s.broker.withdrawn.contains id && !(s.broker.deliveries.any fun d => d.origin == id)
def paused (s : State) : Bool := s.phase == .activePendingPatch
def idle (s : State) : Bool := s.flight.isNone && s.copying.isNone && s.awaiting.isNone && !s.remountBarrier

def grantReservation (g : Grant) : Reservation :=
  ⟨g.maxCommands * 6, g.maxCommands * (g.maxCommandBytes + g.maxCompletionBytes), g.maxCommands⟩
/-- Conservative lifetime reservation. Never reclaim: exhaustion requests a new session.
The actual broker can use fewer records; this intentionally keeps terminal slack. -/
def reserved (s : State) : Reservation :=
  s.owned.foldl (fun r o => ⟨r.records + 6,
    r.bytes + o.grant.maxCommandBytes + o.grant.maxCompletionBytes, r.entries + 1⟩) ⟨0,0,0⟩
def capacity (s : State) (r : Reservation) : Bool :=
  let old := reserved s
  old.records + r.records ≤ s.broker.budget.records &&
  old.bytes + r.bytes ≤ s.broker.budget.retainedPayloadBytes &&
  old.entries + r.entries ≤ s.broker.budget.entries

def beginCall (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant) : Result :=
  if s.flight.isSome || s.copying.isSome || (s.remountBarrier && purpose != .presentationAck) || paused s || barredInstance s s.binding.instanceId then
    reject s .busy
  else if !capacity s (if purpose == .input || purpose == .delivery || purpose == .drainObserver then grantReservation g else ⟨0,0,0⟩) then reject s .restartNeeded
  else
    let t : Token := ⟨s.binding, s.nextNonce, purpose⟩
    ok {s with flight := some ⟨t,g,(if purpose == .input || purpose == .delivery || purpose == .drainObserver then grantReservation g else ⟨0,0,0⟩),bytes,none⟩, nextNonce := s.nextNonce + 1}
      [.call t]
def matching (s : State) (t : Token) : Bool :=
  s.flight.any (fun f => f.token == t) && t.binding == s.binding

def batch (b : Broker) : List Action → Option Broker
  | [] => some b
  | a :: rest =>
    let r := LakeportSession.step b a
    if r.error.isSome then none else batch r.state rest

def publishActions (s : State) (as : List Action) : Option State :=
  (batch s.broker as).map fun b => {s with broker := b}
def fault (s : State) : Result :=
  let ids := s.awaiting.toList.flatMap Publication.origins
  let as := ids.filterMap fun id =>
    if s.broker.handedOut.contains id then none else some (.withdraw id)
  match publishActions s as with
  | none => ⟨{s with flight := none, copying := none, quarantined := s.quarantined ++ [s.binding.instanceId], reload := (if paused s then s.reload else none), phase := (if paused s then s.phase else .serving)}, some .appContractFault,
      [.quarantine s.binding.instanceId], []⟩
  | some next => ⟨{next with flight := none, copying := none, awaiting := none, quarantined := s.quarantined ++ [s.binding.instanceId], reload := (if paused s then s.reload else none), phase := (if paused s then s.phase else .serving)}, some .appContractFault,
      [.quarantine s.binding.instanceId], as⟩

def commandsOK (s : State) (f : Flight) (cs : List Command) : Bool :=
  cs.length ≤ f.grant.maxCommands && cs.all (fun c =>
    s.grants.contains c.grant && c.grant == f.grant &&
    c.payload.schema == c.grant.commandSchema &&
    payloadBytes c.payload ≤ c.grant.maxCommandBytes)
def origins (s : State) (p : PresentationCommitId) (cs : List Command) : List OriginId :=
  cs.zipIdx |>.map fun (_,i) => ⟨s.binding.session,s.binding.route,p,i⟩
def acceptReply (s : State) (a : Accepted) : Result :=
  if !matching s a.token then reject s .stale
  else match s.flight with
  | none => reject s .stale
  | some f =>
    if f.token.purpose != .input && f.token.purpose != .delivery && f.token.purpose != .drainObserver then fault s
    else if s.awaiting.isSome || !commandsOK s f a.commands ||
        (if a.needsAck then a.generation ≤ s.generation else a.generation != s.generation) ||
        (if a.committed then a.presentation.value ≤ s.presentation.value || a.appCommit.value ≤ s.appCommit.value
         else a.presentation != s.presentation || a.appCommit != s.appCommit || !a.commands.isEmpty) ||
        (!a.needsAck && (a.committed || !a.commands.isEmpty)) then fault s
    else
      let ids := origins s a.presentation a.commands
      if !(ids.all fun id => (lookup s.broker id).isNone) then fault s
      else
        let enrolls := (ids.zip a.commands).map fun (id,c) => Action.enroll id c.payload
        let as := enrolls ++ (f.delivery.toList.map fun id => Action.deliveredAppCommit id a.appCommit)
        match publishActions s as with
        | none => fault s
        | some next =>
          let owned := (ids.zip a.commands).map fun (id,c) => Owned.mk id c.grant
          ok {next with flight := none, owned := s.owned ++ owned, appCommit := a.appCommit, presentation := a.presentation, observerQueueEmpty := a.observerQueueEmpty, observerJobsLeft := a.jobsLeft, generation := a.generation, awaiting := (if a.needsAck then some ⟨s.binding,a.appCommit,a.presentation,a.buffer,a.generation,a.token.nonce,ids⟩ else none), reload := (if s.phase == .offered || s.phase == .loaded then s.reload else none), phase := (if s.phase == .offered || s.phase == .loaded then s.phase else .serving)}
            (if a.needsAck then [.patch s.binding a.presentation a.generation a.buffer a.token.nonce] else []) as

def ack (s : State) (publication : Publication) : Result :=
  if publication.binding != s.binding || paused s then reject s .stale
  else if s.awaiting != some publication then reject s .stale
  else match s.grants.head? with
  | none => reject s .denied
  | some g => beginCall s .presentationAck ByteArray.empty g

def presentedReply (s : State) (t : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) : Result :=
  if !matching s t then reject s .stale
  else match s.awaiting with
  | none => fault s
  | some a =>
    if t.purpose != .presentationAck || a.presentation != commit || a.origins.length != count then fault s
    else
      let as := a.origins.map Action.releaseRecorded
      match publishActions s as with
      | none => fault s
      | some next => ok {next with flight := none, awaiting := none, remountBarrier := false, remountToken := none, remountAttempted := false, observerQueueEmpty := observerQueueEmpty} [] as

def requestCopy (s : State) (id : OriginId) : Result :=
  if barredInstance s s.binding.instanceId || paused s || !idle s then reject s .busy
  else if ((s.broker.table.find? (fun e => eligible s.broker e.origin)).map Entry.origin) != some id then reject s .denied
  else match peek s.broker id with
  | none => reject s .denied
  | some p =>
    let c : Copy := ⟨⟨s.binding,s.nextNonce,.input⟩,id,p⟩
    ok {s with copying := some c, nextNonce := s.nextNonce + 1} [.copyPayload c]
def copied (s : State) (c : Copy) : Result :=
  if barredInstance s s.binding.instanceId || paused s || s.copying != some c || c.token.binding != s.binding then reject s .stale
  else
    let r := commitBegin s.broker c.origin
    match r.go with
    | none => reject s .restartNeeded
    | some g => ok {s with broker := r.state, copying := none}
        [.dispatchGo g c.token.nonce] [.commitBegin c.origin]

def completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) : Result :=
  match s.owned.find? (fun o => o.origin == id) with
  | none => reject s .denied
  | some o =>
    if o.grant.principal != principal || p.schema != o.grant.completionSchema then reject s .denied
    else if payloadBytes p > o.grant.maxCompletionBytes then
      match publishActions s [.markUnknown id] with
      | none => reject s .restartNeeded
      | some next => ok next [.unknownOutcome id] [.markUnknown id]
    else match publishActions s [.complete id p] with
    | none => reject s .restartNeeded
    | some next => ok next [] [.complete id p]

/-- External deployment policy is explicit trust input; mandatory kinds cannot be omitted. -/
def policyOK (s : State) (c : Candidate) (rs : List Receipt) : Bool :=
  match s.policy with
  | none => false
  | some p =>
    [PropertyKind.invariant,.migration,.activation,.presenter].all
      (fun k => p.subjects.any fun pair => pair.1 == k) &&
    decide p.subjects.Nodup && decide ((rs.map fun r => (r.kind,r.subject)).Nodup) &&
    rs.length == p.subjects.length &&
    p.subjects.all (fun (k,subject) =>
      (rs.filter fun r => r.kind == k && r.subject == subject && r.artifact == c.artifact).length == 1)
def dispositionsOK (s : State) (c : Candidate) (ds : List Disposition) : Bool :=
  let ids := openOrigins s
  ds.length == ids.length && ids.all (fun id =>
    (ds.filter fun d => d.origin == id).length == 1) &&
    ds.all (fun d => match d with
      | .orphan _ => true
      | .rebind id g => c.grants.contains g && s.owned.any (fun o => o.origin == id && o.grant == g))

def candidateFault (s : State) (target : Nat) : Result :=
  ⟨{s with flight := none, reload := none, phase := .serving, quarantined := s.quarantined ++ [target]},some .appContractFault,[.quarantine target],[]⟩

def reloadStep (s : State) : Message → Result
  | .offer c =>
    if s.policy.isNone then reject s .policyUnavailable
    else if s.reload.isSome || paused s || barredInstance s s.binding.instanceId || s.usedCandidates.contains c.id || s.usedInstances.contains c.instanceId || barredInstance s c.instanceId || c.artifact.schema != s.artifact.schema ||
        c.artifact.abi != s.artifact.abi || c.instanceId == s.binding.instanceId then reject s .denied
    else if !idle s then reject s .busy
    else match c.grants.head? with
    | none => reject s .denied
    | some g =>
      let t : Token := ⟨{s.binding with instanceId := c.instanceId},s.nextNonce,.load⟩
      ok {s with phase := .offered, usedCandidates := s.usedCandidates ++ [c.id], usedInstances := s.usedInstances ++ [c.instanceId], reload := some ⟨c,none,none,[],s.binding,s.artifact,s.grants,none,none⟩, flight := some ⟨t,g,⟨0,0,0⟩,ByteArray.empty,none⟩, nextNonce := s.nextNonce + 1} [.call t]
  | .loaded t effects =>
    match s.reload with
    | none => reject s .wrongPhase
    | some r =>
      if s.phase != .offered || !(s.flight.any fun f => f.token == t) || t.binding.instanceId != r.candidate.instanceId then reject s .stale
      else if !effects.isEmpty then candidateFault s r.candidate.instanceId
      else ok {s with phase := .loaded, flight := none}
  | .turnEnd =>
    match s.reload with
    | none => reject s .wrongPhase
    | some r =>
      if barredInstance s s.binding.instanceId || barredInstance s r.candidate.instanceId || s.phase != .loaded || !idle s || !s.observerQueueEmpty || !s.hostIdle ||
        s.composing || s.transient then reject s .busy
      else
        let cut : Cut := ⟨s.nextNonce,s.binding,r.candidate.id,watermark s,openOrigins s⟩
        match s.grants.head? with
        | none => reject s .denied
        | some g =>
          let t : Token := ⟨s.binding,s.nextNonce,.checkpoint⟩
          ok {s with phase := .cut, reload := some {r with cut := some cut}, flight := some ⟨t,g,⟨0,0,0⟩,ByteArray.empty,none⟩, nextNonce := s.nextNonce + 1}
            [.call t]
  | .checkpoint t cp =>
    if !matching s t || t.purpose != .checkpoint then reject s .stale
    else match s.reload with
    | none => reject s .wrongPhase
    | some r => match r.cut with
      | none => reject s .wrongPhase
      | some cut =>
        if barredInstance s r.candidate.instanceId then candidateFault s r.candidate.instanceId
        else if s.phase != .cut || cp.session != s.binding.session || cp.cut != cut.nonce ||
          cp.candidate != r.candidate.id || cp.artifact != r.candidate.artifact ||
          cp.bytes.size > s.checkpointByteLimit then reject s .denied
        else match r.candidate.grants.head? with
        | none => reject s .denied
        | some g =>
          let target : Token := ⟨{s.binding with instanceId := r.candidate.instanceId},s.nextNonce,.rebuild⟩
          ok {s with phase := .checkpointed, flight := some ⟨target,g,⟨0,0,0⟩,cp.bytes,none⟩, nextNonce := s.nextNonce + 1, reload := some {r with checkpoint := some cp}} [.call target]
  | .validate t rs ds commands buffer claim =>
    match s.reload with
    | none => reject s .wrongPhase
    | some r =>
      if s.phase != .checkpointed || !(s.flight.any fun f => f.token == t) || t.binding.instanceId != r.candidate.instanceId ||
        !policyOK s r.candidate rs || !dispositionsOK s r.candidate ds ||
        !claim.reseed || claim.oldJobsLeft != s.observerJobsLeft || claim.newJobsLeft != claim.oldJobsLeft ||
        (claim.diagnostics.map (fun d => d.oldBaseline.size + d.newBaseline.size)).sum > s.checkpointByteLimit then reject s .denied
      else if !commands.isEmpty then candidateFault s r.candidate.instanceId
      else ok {s with phase := .validated, flight := none, reload := some {r with dispositions := ds, patchBuffer := some buffer, rebuildClaim := some claim}}
  | .activate id buffer =>
    match s.reload with
    | none => reject s .wrongPhase
    | some r => match r.cut with
      | none => reject s .wrongPhase
      | some cut =>
        let key := (s.binding.session,cut.nonce,id)
        if barredInstance s s.binding.instanceId || barredInstance s r.candidate.instanceId || s.phase != .validated || r.patchBuffer != some buffer || id != r.candidate.id || cut.binding != s.binding ||
          cut.watermark != watermark s || cut.openOrigins != openOrigins s ||
          s.activations.contains key || !idle s || s.composing || !s.hostIdle || s.transient || !s.observerQueueEmpty then reject s .stale
        else
          let b := {s.binding with instanceId := r.candidate.instanceId, route := ⟨s.binding.route.value + 1⟩}
          ok {s with binding := b, artifact := r.candidate.artifact, grants := r.candidate.grants, phase := .activePendingPatch, activations := s.activations ++ [key], flight := some ⟨⟨b,s.nextNonce,.rebuild⟩,⟨0,0,0,0,ByteArray.empty,ByteArray.empty,0,0,0⟩,⟨0,0,0⟩,ByteArray.empty,none⟩, nextNonce := s.nextNonce + 1}
            [.patch b s.presentation s.generation buffer s.nextNonce]
  | .activationAck t =>
    match s.reload with
    | none => reject s .wrongPhase
    | some r =>
      if barredInstance s s.binding.instanceId || s.phase != .activePendingPatch || !matching s t || t.purpose != .rebuild then reject s .stale
      else
        let as := r.dispositions.filterMap fun d => match d with
          | .orphan origin => if s.broker.handedOut.contains origin then none else some (.withdraw origin)
          | .rebind _ _ => none
        match publishActions s as with
        | none => reject s .restartNeeded
        | some next => ok {next with phase := .sealed, reload := none, lastRebuildClaim := r.rebuildClaim, flight := none, dispositions := s.dispositions ++ r.dispositions} [.retire r.oldBinding.instanceId] as
  | .revert id =>
    match s.reload with
    | none => reject s .wrongPhase
    | some r =>
      if s.phase != .activePendingPatch || id != r.candidate.id then reject s .wrongPhase
      else if barredInstance s r.oldBinding.instanceId then reject s .restartNeeded
      else
        let b := {r.oldBinding with route := ⟨s.binding.route.value + 1⟩}
        ok {s with binding := b, artifact := r.oldArtifact, grants := r.oldGrants, phase := .serving, reload := none, flight := none, remountBarrier := true, remountToken := some ⟨b,s.nextNonce,.remount⟩, awaiting := some ⟨b,s.appCommit,s.presentation,0,s.generation + 1,s.nextNonce,[]⟩, generation := s.generation + 1, nextNonce := s.nextNonce + 1, observerQueueEmpty := false, hostIdle := false}
          [.remount ⟨b,s.nextNonce,.remount⟩ []]
  | .abortCandidate id =>
    match s.reload with
    | none => reject s .wrongPhase
    | some r =>
      if r.candidate.id != id || paused s then reject s .wrongPhase
      else ok {s with reload := none, flight := s.flight.filter (fun f => f.token.binding.instanceId != r.candidate.instanceId), phase := .serving}
  | _ => reject s .unsupported

/-- Pure request accessor; effect-denied load/rebuild is encoded by purpose.
The host must copy these bytes before making the directed top-level call. -/
def peekCall (s : State) (t : Token) : Option Flight :=
  s.flight.filter (fun f => f.token == t)
def invalidateCut (s : State) : State :=
  if s.phase == .offered || s.phase == .loaded then s else {s with reload := none, phase := .serving}

def prepare (s : State) (m : Message) : Result :=
  match m with
  | .drainObserver b g =>
    if b != s.binding then reject s .stale
    else if !s.grants.contains g || s.awaiting.isSome || s.observerQueueEmpty then reject s .denied
    else
      let r := beginCall s .drainObserver ByteArray.empty g
      if r.error.isSome then r else {r with state := invalidateCut r.state}
  | .input b bytes g =>
    if b != s.binding then reject s .stale
    else if !s.grants.contains g || s.awaiting.isSome || !s.observerQueueEmpty then reject s .denied
    else
      let r := beginCall s .input bytes g
      if r.error.isSome then r else {r with state := invalidateCut r.state}
  | .rejected t =>
    if paused s && matching s t then
      match s.reload with
      | some r => reloadStep s (.revert r.candidate.id)
      | none => reject s .wrongPhase
    else if matching s t then ok {s with flight := none}
    else if s.flight.any (fun f => f.token == t) then
      ok {s with flight := none, reload := none, phase := .serving}
    else reject s .stale
  | .accepted a => acceptReply s a
  | .trapped t _ =>
    if paused s && matching s t then
      match s.reload with
      | some r =>
        let reverted := reloadStep s (.revert r.candidate.id)
        if reverted.error.isSome then fault s
        else {reverted with error := some .appContractFault, directives := reverted.directives ++ [.quarantine t.binding.instanceId]}
      | none => fault s
    else if matching s t then fault s
    else if s.flight.any (fun f => f.token == t) then
      ok {s with flight := none, reload := none, phase := .serving, quarantined := s.quarantined ++ [t.binding.instanceId]} [.quarantine t.binding.instanceId]
    else reject s .stale
  | .presentationFailed publication =>
    if publication.binding != s.binding || s.awaiting != some publication || paused s then reject s .stale
    else if s.remountAttempted then fault s
    else match s.grants.head? with
    | none => reject s .denied
    | some g => beginCall s .remount ByteArray.empty g
  | .remountPrepared t generation buffer =>
    if !matching s t then reject s .stale
    else match s.awaiting with
    | none => fault s
    | some publication =>
      if t.purpose != .remount || generation ≤ s.generation then fault s
      else
        let rebound := {publication with generation := generation, buffer := buffer, callNonce := t.nonce}
        ok {s with flight := none, generation := generation, awaiting := some rebound, remountAttempted := true}
          [.patch s.binding publication.presentation generation buffer t.nonce]
  | .hostAck publication => ack s publication
  | .presented t c n empty => presentedReply s t c n empty
  | .requestCopy id => requestCopy s id
  | .copied c => copied s c
  | .copyFailed t =>
    if s.copying.any (fun c => c.token == t) then ok {s with copying := none} else reject s .stale
  | .completion b id principal p => if b != s.binding then reject s .stale else completion s id principal p
  | .observeHost b h t =>
    if b != s.binding then reject s .stale
    else ok {s with hostIdle := h, transient := t}
  | .composition b node incarnation sequence started =>
    if b != s.binding then reject s .stale
    else
      let key := (node,incarnation)
      let last := ((s.compositionFrontiers.find? fun p => p.1 == key).map Prod.snd).getD 0
      if started then
        if sequence != last + 1 then reject s .stale
        else
          let nodes := (s.compositionNodes.filter fun p => p.1 != key) ++ [(key,sequence)]
          let frontiers := (s.compositionFrontiers.filter fun p => p.1 != key) ++ [(key,sequence)]
          ok {s with compositionNodes := nodes, compositionFrontiers := frontiers, composing := true}
      else if !s.compositionNodes.contains (key,sequence) then reject s .stale
      else
        let nodes := s.compositionNodes.filter fun p => p.1 != key
        ok {s with compositionNodes := nodes, composing := !nodes.isEmpty}
  | .dispatchUnknown b id =>
    if b != s.binding then reject s .stale else match publishActions s [.markUnknown id] with
    | none => reject s .restartNeeded
    | some next => ok next [] [.markUnknown id]
  | .remounted t =>
    if s.remountToken != some t || t.binding != s.binding || !s.remountBarrier then reject s .stale
    else match s.grants.head? with
    | none => reject s .denied
    | some g => beginCall s .presentationAck ByteArray.empty g
  | .requestDelivery id =>
    if s.awaiting.isSome || !s.observerQueueEmpty then reject s .busy
    else if s.dispositions.any (fun d => d == .orphan id) then reject s .denied
    else match s.owned.find? (fun o => o.origin == id), completionFor s.broker id with
    | some o, some p =>
      if s.broker.deliveries.any (fun d => d.origin == id) then reject s .denied
      else
        let r := beginCall s .delivery p.body o.grant
        if r.error.isSome then r else
          {r with state := {r.state with flight := r.state.flight.map (fun f => {f with delivery := some id}), reload := none, phase := .serving}}
    | _, _ => reject s .denied
  | .delivered _ _ _ => reject s .unsupported
  | _ => reloadStep s m
def dispatchIds (ds : List Directive) : List OriginId :=
  ds.filterMap fun d => match d with
    | .dispatchGo g _ => some g.origin
    | _ => none

def ordinaryDirectives : List Directive → List Directive
  | [] => []
  | .dispatchGo _ _ :: rest => ordinaryDirectives rest
  | d :: rest => d :: ordinaryDirectives rest

def journalDirectives (b : Broker) (nonce : Nat) : List Action → List Directive
  | [] => []
  | a :: rest =>
    let r := LakeportSession.step b a
    (r.go.toList.map fun g => Directive.dispatchGo g nonce) ++ journalDirectives r.state nonce rest

def candidateRetirement (old next : State) : List Directive :=
  match old.reload with
  | none => []
  | some r =>
    if next.reload.isNone && next.phase != .sealed && next.binding.instanceId != r.candidate.instanceId then
      [.retire r.candidate.instanceId]
    else []

/-- Complete preparation, including candidate teardown, before authority admission. -/
def withRetirements (s : State) (r : Result) : Result :=
  let ds := r.directives ++ candidateRetirement s r.state
  {r with state := recordTargetHistories s r.state ds, directives := ds}

/-- Internal/port fault after possible app publication. No normal app rollback is
claimed. All proposed instance authorities are isolated; operational output is
replaced as a whole, never silently filtered with committed proposal metadata. -/
def targetAdmissionFault (s : State) (ds : List Directive) : Result :=
  let failed := fault s
  let authorities := ds.filterMap Directive.admissionAuthority
  {failed with directives := failed.directives ++
    authorities.flatMap (fun b => [.quarantine b.instanceId,.targetRefused b.instanceId])}

def admitProposal (s : State) (r : Result) : Result :=
  let proposed := withRetirements s r
  if targetsAllowed proposed.state proposed.directives then proposed
  else withRetirements s (targetAdmissionFault s proposed.directives)

/-- Single authoritative journal interpreter. Batch preflight in prepare is pure;
only this boundary publishes broker instructions and derives Go directives from
actual interpreter replies. Duplicate candidate Go directives are discarded. -/
def step (s : State) (m : Message) : Result :=
  let r := prepare s m
  if r.error.isSome && r.error != some .appContractFault then
    ⟨s,r.error,[],[]⟩
  else
    let selected := admitProposal s r
    let nonce := match m with | .copied c => c.token.nonce | _ => 0
    {selected with state := {selected.state with broker := LakeportSession.run s.broker selected.actions}, directives := ordinaryDirectives selected.directives ++ journalDirectives s.broker nonce selected.actions}
end LakeportSession.Supervisor
