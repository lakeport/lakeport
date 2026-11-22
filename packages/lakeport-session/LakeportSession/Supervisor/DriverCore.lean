import LakeportSession.Supervisor.DriverProfile
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Actual serving publication boundary, with the selected finite action list as
the only authority for the broker and journal-derived Go directives. -/
def finishCore (old : Supervisor.State) (proposal : Supervisor.Result) (copyNonce : Nat := 0) : Supervisor.Result :=
  if proposal.error.isSome && proposal.error != some .appContractFault then
    ⟨old,proposal.error,[],[]⟩
  else
    let selected := admitProposal old proposal
    {selected with state := {selected.state with broker := LakeportSession.run old.broker selected.actions},       directives := ordinaryDirectives selected.directives ++ journalDirectives old.broker copyNonce selected.actions}

def offerCore (s : Supervisor.State) (c : Candidate) : Supervisor.Result :=
  if s.policy.isNone then reject s .policyUnavailable
  else if s.reload.isSome || paused s || barredInstance s s.binding.instanceId || s.usedCandidates.contains c.id ||
      s.usedInstances.contains c.instanceId || barredInstance s c.instanceId || c.artifact.schema != s.artifact.schema ||
      c.artifact.abi != s.artifact.abi || c.instanceId == s.binding.instanceId then reject s .denied
  else if !idle s then reject s .busy
  else
    let t : Token := ⟨{s.binding with instanceId := c.instanceId},s.nextNonce,.load⟩
    ok {s with phase := .offered,usedCandidates := s.usedCandidates ++ [c.id],usedInstances := s.usedInstances ++ [c.instanceId],       reload := some ⟨c,none,none,[],s.binding,s.artifact,s.grants,none,none⟩,       flight := some ⟨t,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩,nextNonce := s.nextNonce + 1} [.call t]

def cutCore (s : Supervisor.State) : Supervisor.Result :=
  match s.reload with
  | none => reject s .wrongPhase
  | some r =>
    if barredInstance s s.binding.instanceId || barredInstance s r.candidate.instanceId || s.phase != .loaded ||
        !idle s || !s.observerQueueEmpty || !s.hostIdle || s.composing || s.transient then reject s .busy
    else
      let cut : Cut := ⟨s.nextNonce,s.binding,r.candidate.id,watermark s,openOrigins s⟩
      let t : Token := ⟨s.binding,s.nextNonce,.checkpoint⟩
      ok {s with phase := .cut,reload := some {r with cut := some cut},         flight := some ⟨t,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩,nextNonce := s.nextNonce + 1} [.call t]

def checkpointCore (s : Supervisor.State) (t : Token) (cp : Checkpoint) : Supervisor.Result :=
  if !matching s t || t.purpose != .checkpoint then reject s .stale
  else match s.reload with
  | none => reject s .wrongPhase
  | some r => match r.cut with
    | none => reject s .wrongPhase
    | some cut =>
      if barredInstance s r.candidate.instanceId then candidateFault s r.candidate.instanceId
      else if s.phase != .cut || cp.session != s.binding.session || cp.cut != cut.nonce || cp.candidate != r.candidate.id ||
          cp.artifact != r.candidate.artifact || cp.bytes.size > s.checkpointByteLimit then reject s .denied
      else
        let target : Token := ⟨{s.binding with instanceId := r.candidate.instanceId},s.nextNonce,.rebuild⟩
        ok {s with phase := .checkpointed,flight := some ⟨target,controlGrant,⟨0,0,0⟩,cp.bytes,none⟩,           nextNonce := s.nextNonce + 1,reload := some {r with checkpoint := some cp}} [.call target]

def ackCore (s : Supervisor.State) (pub : Publication) : Supervisor.Result :=
  if s.awaiting != some pub || pub.binding != s.binding || paused s then reject s .stale
  else beginCall s .presentationAck ByteArray.empty controlGrant

def presentationFailedCore (s : Supervisor.State) (pub : Publication) : Supervisor.Result :=
  if s.remountBarrier || pub.binding != s.binding || s.awaiting != some pub || paused s then reject s .stale
  else if s.remountAttempted then fault s
  else beginCall s .remount ByteArray.empty controlGrant

def sealedOrphanRebindAbsent (s : Supervisor.State) (ds : List Disposition) : Bool :=
  ds.all fun d => match d with
    | .orphan _ => true
    | .rebind id _ => !s.dispositions.contains (.orphan id)
def dispositionsAdmitted (s : Supervisor.State) (candidate : Candidate) (ds : List Disposition) : Bool :=
  dispositionsOK s candidate ds && sealedOrphanRebindAbsent s ds

/-- Exact whole-token attribution for the adopted Accepted-only candidate case.
Other reply kinds retain their existing handlers. -/
def precandidatePending (s : Supervisor.State) (token : Token) : Option Candidate :=
  match s.reload,s.flight with
  | some reload,some flight =>
    if flight.token == token && !paused s && reload.oldBinding == s.binding &&
        reload.candidate.instanceId != s.binding.instanceId &&
        token.binding == {s.binding with instanceId := reload.candidate.instanceId} &&
        ((s.phase == .offered && token.purpose == .load) ||
         (s.phase == .checkpointed && token.purpose == .rebuild)) then some reload.candidate else none
  | _,_ => none

def acceptCore (s : Supervisor.State) (reply : Accepted) : Supervisor.Result :=
  match precandidatePending s reply.token with
  | some candidate => candidateFault s candidate.instanceId
  | none => acceptReply s reply

def deliveryCore (s : Supervisor.State) (id : OriginId) : Supervisor.Result :=
  if s.awaiting.isSome || !s.observerQueueEmpty then reject s .busy
  else if s.dispositions.contains (.orphan id) then reject s .denied
  else match s.owned.find? (fun o => o.origin == id), completionFor s.broker id with
  | some o,some p =>
    if s.broker.deliveries.any (fun d => d.origin == id) then reject s .denied
    else
      let r := beginCall s .delivery p.body o.grant
      if r.error.isSome then r else
        {r with state := invalidateCut {r.state with flight := r.state.flight.map (fun f => {f with delivery := some id})}}
  | _,_ => reject s .denied

theorem finish_broker (s : Supervisor.State) (r : Supervisor.Result) (nonce : Nat) :
    (finishCore s r nonce).state.broker = LakeportSession.run s.broker (finishCore s r nonce).actions := by
  unfold finishCore
  split
  · rfl
  · rfl

theorem dispositions_admitted_old (s : Supervisor.State) (candidate : Candidate) (ds : List Disposition)
    (admitted : dispositionsAdmitted s candidate ds = true) : dispositionsOK s candidate ds = true := by
  simp only [dispositionsAdmitted, Bool.and_eq_true] at admitted
  exact admitted.1
end LakeportSession.Supervisor.Driver
