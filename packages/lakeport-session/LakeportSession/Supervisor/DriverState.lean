import LakeportSession.Supervisor.DriverCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def denied (s : State) (error : Error := .stale) : Result :=
  ⟨s,some error,[],[],.continue⟩
def unchanged (s : State) : Result := ⟨s,none,[],[],.continue⟩

def deliveryLive (s : Supervisor.State) (id : OriginId) : Bool :=
  s.owned.any (fun o => o.origin == id) && (completionFor s.broker id).isSome &&
  !s.dispositions.contains (.orphan id) && !(s.broker.deliveries.any fun d => d.origin == id)

def profileAfter (s : State) (next : Supervisor.State) : Profile :=
  match s.profileSnapshot with
  | none => s.profile
  | some snapshot =>
    if next.binding != s.core.binding then
      if next.binding.instanceId == snapshot.candidate.instanceId then snapshot.candidateProfile
      else if next.binding.instanceId == snapshot.offeredFrom.instanceId then snapshot.oldProfile
      else s.profile
    else s.profile

def snapshotAfter (s : State) (next : Supervisor.State) : Option ProfileSnapshot :=
  match s.profileSnapshot,next.reload with
  | some snapshot,some reload =>
    if reload.candidate == snapshot.candidate && reload.oldBinding == snapshot.offeredFrom then
      some {snapshot with cut := reload.cut}
    else none
  | _,_ => none

/-- Route changes invalidate old intent tokens. Candidate-only faults retain live
old-binding restrictions. This is coordinator scheduling state, not app state. -/
def adoptCore (s : State) (result : Supervisor.Result) : State :=
  if result.error.isSome && result.error != some .appContractFault then s
  else
    let next := result.state
    let profile := profileAfter s next
    let routeChanged := next.binding != s.core.binding
    let barred := barredInstance next next.binding.instanceId
    let retries :=
      if routeChanged || barred then {}
      else {s.retries with         ack := s.retries.ack.filter (fun r => next.awaiting == some r.publication),         delivery := s.retries.delivery.filter (fun r => deliveryLive next r.origin),         copy := s.retries.copy.filter (fun r => eligible next.broker r.origin)}
    let leg :=
      if routeChanged then (if next.remountBarrier && next.remountToken.isSome then .issued else .none)
      else if barred && next.remountBarrier then .failed
      else if !next.remountBarrier then .none
      else s.remountLeg
    {s with core := next,profile := profile,retries := retries,remountLeg := leg,       drainsLeft := min s.drainsLeft profile.maxDrainChain,profileSnapshot := snapshotAfter s next}

def publish (s : State) (proposal : Supervisor.Result) (nonce : Nat := 0) : Result :=
  let result := finishCore s.core proposal nonce
  ⟨adoptCore s result,result.error,result.directives,result.actions,.continue⟩

def firstLeg (s : State) (t : Token) : Bool :=
  s.remountLeg == .issued && s.core.remountToken == some t && t.binding == s.core.binding &&
  t.purpose == .remount && !barredInstance s.core s.core.binding.instanceId &&
  s.core.remountBarrier && s.core.awaiting.any (fun pub =>
    pub.binding == t.binding && pub.callNonce == t.nonce && pub.origins.isEmpty)

def firstRemountFailure (s : State) (t : Token) (failure : RemountFailure) : Result :=
  if !firstLeg s t then denied s
  else match failure with
  | .refused => {unchanged s with state := {s with remountLeg := .refused},progress := .park .remountRefused}
  | .trap | .timeout | .applyFailed =>
    let result := publish s (fault s.core)
    {result with state := {result.state with remountLeg := .failed},progress := .park .authorityFault}

def afterRejection (attempts maximum : Nat) : RetryStatus :=
  if attempts < maximum then .waiting else .exhausted

def resume (s : State) (key : RetryKey) : Result :=
  if !(pendingRetryKeys s).contains key then denied s
  else
    let retries := match key with
      | .ack _ _ _ => {s.retries with ack := s.retries.ack.map (fun r => {r with status := .ready})}
      | .drain _ _ => {s.retries with drain := s.retries.drain.map (fun r => {r with status := .ready})}
      | .delivery _ _ _ => {s.retries with delivery := s.retries.delivery.map (fun r => {r with status := .ready})}
      | .copy _ _ _ => {s.retries with copy := s.retries.copy.map (fun r => {r with status := .ready})}
    {unchanged s with state := {s with retries := retries}}
end LakeportSession.Supervisor.Driver
