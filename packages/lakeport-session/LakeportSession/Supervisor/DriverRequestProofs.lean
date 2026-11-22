import LakeportSession.Supervisor.DriverRequests
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem bytearray_beq_eq (a b : ByteArray) (checked : (a == b) = true) : a = b := by
  apply ByteArray.ext
  change (a.data == b.data) = true at checked
  exact beq_iff_eq.mp checked


theorem request_retained (s : State) (token : Token) (request : DirectedRequest)
    (reported : peekRequest s token = some request) :
    ∃ flight, s.core.flight = some flight ∧ flight.token = token ∧
      request.token = token ∧ request.authority = authorityFor flight ∧
      requestArgs s flight = some request.args ∧ barredInstance s.core token.binding.instanceId = false := by
  unfold peekRequest at reported
  split at reported
  · cases reported
  · rename_i flight stored
    split at reported
    · cases reported
    · rename_i checked
      dsimp only at reported
      cases authority : authorityFor flight <;> simp only [authority] at reported
      all_goals
        split at reported
        · cases reported
        · rcases Option.map_eq_some_iff.mp reported with ⟨args,found,equal⟩
          subst request
          have tokenEqual : flight.token = token := by simp_all
          have live : barredInstance s.core token.binding.instanceId = false := by simp_all
          exact ⟨flight,stored,tokenEqual,rfl,authority.symm,found,live⟩

theorem paused_rebuild_not_request (s : State) (flight : Flight)
    (pause : paused s.core = true) (purpose : flight.token.purpose = .rebuild) :
    requestArgs s flight = none := by
  have phase : s.core.phase = .activePendingPatch := beq_iff_eq.mp pause
  simp only [requestArgs,purpose]
  repeat' first | rfl | (solve | simp [phase]) | split | dsimp only

theorem activation_response_not_call (s : State) (token : Token)
    (pause : paused s.core = true) (purpose : token.purpose = .rebuild) :
    peekRequest s token = none := by
  cases result : peekRequest s token with
  | none => rfl
  | some request =>
    rcases request_retained s token request result with ⟨flight,_,same,_,_,args,_⟩
    have flightPurpose : flight.token.purpose = .rebuild := by rw [same,purpose]
    rw [paused_rebuild_not_request s flight pause flightPurpose] at args
    cases args

theorem remount_retained (s : State) (token : Token) (request : RemountRequest)
    (reported : peekRemount s token = some request) :
    firstLeg s token = true ∧ request.token = token ∧ s.core.awaiting = some request.publication ∧
      request.origins = request.publication.origins := by
  unfold peekRemount at reported
  split at reported
  · cases reported
  · rename_i live
    rcases Option.map_eq_some_iff.mp reported with ⟨publication,found,equal⟩
    subst request
    exact ⟨by cases h : firstLeg s token <;> simp_all,rfl,found,rfl⟩

theorem remount_terminal_no_request (s : State) (token : Token)
    (terminal : s.remountLeg = .refused ∨ s.remountLeg = .failed ∨ s.remountLeg = .evidenced) :
    peekRemount s token = none := by
  rcases terminal with refused | failed | evidenced <;> simp_all [peekRemount,firstLeg]

theorem patch_receipt_source (s : State) (key : PatchKey) (receipt : PatchReceipt)
    (reported : peekPatch s key = some receipt) :
    (∃ pub, s.core.awaiting = some pub ∧ receipt = .publication pub ∧ publicationKey pub = key ∧ paused s.core = false) ∨
    (∃ flight reload, s.core.flight = some flight ∧ s.core.reload = some reload ∧ receipt = .activation flight.token ∧
      flight.token = ⟨key.binding,key.nonce,.rebuild⟩ ∧ reload.patchBuffer = some key.buffer ∧
      key.presentation = s.core.presentation ∧ key.generation = s.core.generation ∧ paused s.core = true) := by
  unfold peekPatch at reported
  split at reported
  · cases reported
  · split at reported
    · rename_i pause
      cases stored : s.core.flight with
      | none => simp only [stored] at reported; cases reported
      | some flight =>
        cases retained : s.core.reload with
        | none => simp only [stored,retained] at reported; cases reported
        | some reload =>
          simp only [stored,retained] at reported
          split at reported
          · rename_i checked
            have equal := Option.some.inj reported
            subst receipt
            simp only [Bool.and_eq_true,beq_iff_eq] at checked
            rcases checked with ⟨⟨⟨⟨_,token⟩,buffer⟩,presentation⟩,generation⟩
            exact Or.inr ⟨flight,reload,rfl,rfl,rfl,token,buffer,presentation,generation,pause⟩
          · cases reported
    · rename_i pause
      cases stored : s.core.awaiting with
      | none => simp only [stored] at reported; cases reported
      | some pub =>
        simp only [stored] at reported
        split at reported
        · rename_i checked
          have equal := Option.some.inj reported
          subst receipt
          have unpaused : paused s.core = false := by cases h : paused s.core <;> simp_all
          exact Or.inl ⟨pub,rfl,rfl,beq_iff_eq.mp checked,unpaused⟩
        · cases reported

theorem patch_publication_unpaused (s : State) (key : PatchKey) (pub : Publication)
    (reported : peekPatch s key = some (.publication pub)) :
    s.core.awaiting = some pub ∧ publicationKey pub = key ∧ paused s.core = false := by
  rcases patch_receipt_source s key _ reported with ⟨other,stored,equal,keyEqual,unpaused⟩ | ⟨flight,reload,_,_,equal,_⟩
  · cases equal
    exact ⟨stored,keyEqual,unpaused⟩
  · cases equal

theorem patch_activation_paused (s : State) (key : PatchKey) (token : Token)
    (reported : peekPatch s key = some (.activation token)) :
    token = ⟨key.binding,key.nonce,.rebuild⟩ ∧ paused s.core = true := by
  rcases patch_receipt_source s key _ reported with ⟨pub,_,equal,_⟩ | ⟨flight,reload,_,_,equal,tokenEqual,_,_,_,pause⟩
  · cases equal
  · cases equal
    exact ⟨tokenEqual,pause⟩

theorem patch_kinds_disjoint (s : State) (publicationKey activationKey : PatchKey)
    (pub : Publication) (token : Token)
    (publication : peekPatch s publicationKey = some (.publication pub))
    (activation : peekPatch s activationKey = some (.activation token)) : False := by
  have unpaused := (patch_publication_unpaused s publicationKey pub publication).2.2
  have pause := (patch_activation_paused s activationKey token activation).2
  rw [unpaused] at pause
  cases pause

theorem remount_has_no_origins (s : State) (token : Token) (request : RemountRequest)
    (reported : peekRemount s token = some request) : request.origins = [] := by
  have source := remount_retained s token request reported
  have leg := source.1
  simp only [firstLeg,source.2.2.1,Option.any_some,Bool.and_eq_true] at leg
  have empty : request.publication.origins.isEmpty = true := leg.2.2
  exact source.2.2.2.trans (List.isEmpty_iff.mp empty)

/-- The closed rebuild request denotes fixed default reseed. There is no
selectable reseed flag. Baseline correctness is an external rebuild claim. -/
theorem rebuild_args_source (s : State) (flight : Flight) (candidate : Candidate)
    (checkpoint : Checkpoint) (jobs diagnosticLimit : Nat)
    (purpose : flight.token.purpose = .rebuild)
    (reported : requestArgs s flight = some (.rebuild candidate checkpoint jobs diagnosticLimit)) :
    ∃ reload, s.core.reload = some reload ∧ reload.candidate = candidate ∧
      reload.checkpoint = some checkpoint ∧ flight.input = checkpoint.bytes ∧
      jobs = s.core.observerJobsLeft ∧ diagnosticLimit = s.core.checkpointByteLimit ∧ s.core.phase = .checkpointed := by
  simp only [requestArgs,purpose] at reported
  cases retained : s.core.reload with
  | none => simp only [retained] at reported; cases reported
  | some reload =>
    simp only [retained] at reported
    cases cutStored : reload.cut with
    | none => simp only [cutStored] at reported; cases reported
    | some cut =>
      cases checkpointStored : reload.checkpoint with
      | none => simp only [cutStored,checkpointStored] at reported; cases reported
      | some cp =>
        simp only [cutStored,checkpointStored] at reported
        split at reported
        · rename_i checked
          simp only [Option.some.injEq,RequestArgs.rebuild.injEq] at reported
          rcases reported with ⟨candidateEqual,checkpointEqual,jobsEqual,limitEqual⟩
          subst candidate
          subst checkpoint
          subst jobs
          subst diagnosticLimit
          refine ⟨reload,rfl,rfl,checkpointStored,?_,rfl,rfl,?_⟩ <;> simp_all
          exact bytearray_beq_eq _ _ checked.1.2
        · cases reported

end LakeportSession.Supervisor.Driver
