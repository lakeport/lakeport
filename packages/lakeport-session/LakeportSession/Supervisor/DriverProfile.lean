import LakeportSession.Supervisor.DriverQueries
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def boot (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) : Except Error State :=
  if profile.valid grants then
    .ok {core := bootstrap binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft,
         profile := profile, drainsLeft := profile.maxDrainChain}
  else .error .denied

def offerProfile (s : State) (candidate : Candidate) (profile : Profile) : Except Error ProfileSnapshot :=
  if profile.valid candidate.grants then
    .ok ⟨s.core.binding,candidate,s.profile,profile,none⟩
  else .error .denied

def snapshotMatches (s : State) (snapshot : ProfileSnapshot) : Bool :=
  s.core.reload.any fun reload =>
    reload.candidate == snapshot.candidate && reload.oldBinding == snapshot.offeredFrom &&
    reload.cut == snapshot.cut

def authorityFor (flight : Flight) : CallAuthority :=
  match flight.token.purpose with
  | .input | .drainObserver | .delivery => .domain flight.grant
  | .presentationAck | .checkpoint | .load | .rebuild | .remount => .effectsDenied

/-- Future bridge accessor: authority is derived in Lean from the retained call,
not chosen by the bridge. Controls must carry the actual zero-command grant. -/
def peekCall (s : State) (token : Token) : Option CallView :=
  match Supervisor.peekCall s.core token with
  | none => none
  | some flight =>
    match authorityFor flight with
    | .domain grant =>
      if s.core.grants.contains grant then some ⟨flight,.domain grant⟩ else none
    | .effectsDenied =>
      if flight.grant.maxCommands == 0 then some ⟨flight,.effectsDenied⟩ else none

theorem boot_profile_valid (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (s : State)
    (admitted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok s) :
    profile.valid grants = true ∧ s.profile = profile ∧ s.drainsLeft = profile.maxDrainChain := by
  unfold boot at admitted
  split at admitted
  · simp only [Except.ok.injEq] at admitted
    subst s
    simp_all
  · simp at admitted

theorem offer_profile_exact (s : State) (candidate : Candidate) (profile : Profile) (snapshot : ProfileSnapshot)
    (admitted : offerProfile s candidate profile = .ok snapshot) :
    profile.valid candidate.grants = true ∧ snapshot.offeredFrom = s.core.binding ∧
    snapshot.candidate = candidate ∧ snapshot.oldProfile = s.profile ∧ snapshot.candidateProfile = profile ∧ snapshot.cut = none := by
  unfold offerProfile at admitted
  split at admitted
  · simp only [Except.ok.injEq] at admitted
    subst snapshot
    simp_all
  · simp at admitted
end LakeportSession.Supervisor.Driver
