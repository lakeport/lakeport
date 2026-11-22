import FirstPath
import LakeportWeb.Entry2.Classified
import LakeportWeb.Entry2.AppComposition
/-! report127 FirstPath observation root. TEST-HEAVY and BARRED FROM EXECUTION: it imports the
existing FirstPath example (AppEvidenceFixtures -> Lean, top-level test sessions). Its imports and
possible initializer computations are positive inventory controls, never production closure
evidence. Export symbols are private probe labels, not an adopted lp2 ABI. -/
namespace Entry2FirstPathProbe
open Lakeport Lakeport.App Lakeport.Signals
open Lakeport.DataCodec (Limits)
open Lakeport.Web Lakeport.Web.Entry2

abbrev ProgramSpec := FirstPath.TestSpec
abbrev AppContext := Sigma (fun spec : ProgramSpec => Session2.State spec)
abbrev Genesis := Aggregate (AppEvidence.plan 0)

inductive InitError where
  | mount (error : Session2.App.MountError)
  | genesis (error : ExternalAbort)

/-- Actual FirstPath mount, parameterized only by its command/descriptor limits. -/
def mountWith (commandLimits descriptorLimits : Limits) : Except Session2.App.MountError ProgramSpec :=
  Session2.App.mount ReactiveApp.schema (AppEvidence.plan 0) FirstPath.companion
    commandLimits descriptorLimits FirstPath.profile 128 .coordinator

/-- Actual AppEvidence genesis, parameterized only by its initial domain term. -/
def genesisWith (term : Term) : Except ExternalAbort Genesis :=
  initializeApp (AppEvidence.plan 0) term ReactiveApp.table {} 128

/-- Context factory with frozen MOUNT-FIRST precedence. Errors are the actual mount/genesis errors.
This intentionally differs from `FirstPath.withSession`, which evaluates genesis first. -/
def contextWith (commandLimits descriptorLimits : Limits) (term : Term) : Except InitError AppContext :=
  match mountWith commandLimits descriptorLimits with
  | .error error => .error (.mount error)
  | .ok spec =>
    match genesisWith term with
    | .error error => .error (.genesis error)
    | .ok genesis => .ok ⟨spec, .pending ⟨FirstPath.host, 256, genesis⟩⟩

/-- Exact FirstPath configuration. Pure `Except`; distinct from any module-initializer IO result. -/
@[export lakeport_probe127_create_context]
def createContext (_ : Unit) : Except InitError AppContext :=
  contextWith FirstPath.limits FirstPath.limits (ReactiveApp.encode AppSlice.initial)

/-- Accepted erased ByteArray bridge on the earned context; same spec rewrapped. -/
@[export lakeport_probe127_step_erased]
def stepErased (context : AppContext) (request : ByteArray) (publicCap heldCap : UInt32) :
    AppContext × (ByteArray × ByteArray) :=
  let out := ByteArrayBridge.enter appAdapter context.1 context.2 request ⟨publicCap, heldCap⟩
  (⟨context.1, out.1⟩, out.2)

structure ProbeClassified where
  kind : ResultClass
  next : AppContext
  outputs : ByteArray × ByteArray

/-- One `Classified.enter` (hence one `Entry2.enter`) call; kind, next and outputs all read it. -/
@[export lakeport_probe127_step_classified]
def stepClassified (context : AppContext) (request : ByteArray) (publicCap heldCap : UInt32) :
    ProbeClassified :=
  let c := Classified.enter appAdapter context.1 context.2 request ⟨publicCap, heldCap⟩
  { kind := c.kind, next := ⟨context.1, c.next⟩, outputs := c.outputs }

/-- Borrowed-argument getters. Lean 4.35 rejects `@&` parameters on `@[export]` declarations
("marked as `export` but some of its parameters have borrow annotations"), so these borrowed getters are
NOT exported; their generated (mangled) C symbols are the borrowed observation path. -/
def classifiedKind (c : @& ProbeClassified) : ResultClass := c.kind
def classifiedNext (c : @& ProbeClassified) : AppContext := c.next
def classifiedPublic (c : @& ProbeClassified) : ByteArray := c.outputs.1
def classifiedHeld (c : @& ProbeClassified) : ByteArray := c.outputs.2

/-- Separately named OWNED exported getters, a contrasting path only: each consumes its argument. -/
@[export lakeport_probe127_classified_kind_owned]
def classifiedKindOwned (c : ProbeClassified) : ResultClass := c.kind
@[export lakeport_probe127_classified_next_owned]
def classifiedNextOwned (c : ProbeClassified) : AppContext := c.next
@[export lakeport_probe127_classified_public_owned]
def classifiedPublicOwned (c : ProbeClassified) : ByteArray := c.outputs.1
@[export lakeport_probe127_classified_held_owned]
def classifiedHeldOwned (c : ProbeClassified) : ByteArray := c.outputs.2

/-! Initialization laws. -/

theorem mountWith_exact :
    mountWith FirstPath.limits FirstPath.limits =
      Session2.App.mount ReactiveApp.schema (AppEvidence.plan 0) FirstPath.companion
        FirstPath.limits FirstPath.limits FirstPath.profile 128 .coordinator := rfl

theorem genesisWith_exact : genesisWith (ReactiveApp.encode AppSlice.initial) = AppEvidence.initial 0 := rfl

theorem createContext_def :
    createContext () = contextWith FirstPath.limits FirstPath.limits (ReactiveApp.encode AppSlice.initial) := rfl

/-- Exact createContext in terms of the exact FirstPath mount and `AppEvidence.initial 0`. -/
theorem createContext_exact :
    createContext () =
      match Session2.App.mount ReactiveApp.schema (AppEvidence.plan 0) FirstPath.companion
          FirstPath.limits FirstPath.limits FirstPath.profile 128 .coordinator with
      | .error error => .error (.mount error)
      | .ok spec =>
        match AppEvidence.initial 0 with
        | .error error => .error (.genesis error)
        | .ok genesis => .ok ⟨spec, .pending ⟨FirstPath.host, 256, genesis⟩⟩ := rfl

/-- Mount-first: any actual mount error wins, whatever genesis does. -/
theorem mount_first (commandLimits descriptorLimits : Limits) (term : Term)
    (error : Session2.App.MountError) (failed : mountWith commandLimits descriptorLimits = .error error) :
    contextWith commandLimits descriptorLimits term = .error (.mount error) := by
  simp [contextWith, failed]

theorem genesis_second (commandLimits descriptorLimits : Limits) (term : Term) (spec : ProgramSpec)
    (error : ExternalAbort) (mounted : mountWith commandLimits descriptorLimits = .ok spec)
    (failed : genesisWith term = .error error) :
    contextWith commandLimits descriptorLimits term = .error (.genesis error) := by
  simp [contextWith, mounted, failed]

theorem context_success (commandLimits descriptorLimits : Limits) (term : Term) (spec : ProgramSpec)
    (genesis : Genesis) (mounted : mountWith commandLimits descriptorLimits = .ok spec)
    (initialized : genesisWith term = .ok genesis) :
    contextWith commandLimits descriptorLimits term = .ok ⟨spec, .pending ⟨FirstPath.host, 256, genesis⟩⟩ := by
  simp [contextWith, mounted, initialized]

/-- Genuine failing mount input: depth limit 0 (otherwise FirstPath limits). -/
def shallowLimits : Limits := ⟨512, 0, 16, by decide⟩
/-- Genuine failing genesis input: a non-canonical domain term. -/
def malformedGenesis : Term := .unit

theorem shallow_mount_fails :
    mountWith shallowLimits FirstPath.limits = .error (.command (.envelope .tooDeep)) := by rfl

theorem malformed_genesis_fails :
    genesisWith malformedGenesis = .error ⟨.schema, 0, .none⟩ := by rfl

/-- Both actual inputs fail; the actual mount error is returned. -/
theorem mount_first_on_genuine_failures :
    mountWith shallowLimits FirstPath.limits = .error (.command (.envelope .tooDeep)) ∧
      genesisWith malformedGenesis = .error ⟨.schema, 0, .none⟩ ∧
      contextWith shallowLimits FirstPath.limits malformedGenesis =
        .error (.mount (.command (.envelope .tooDeep))) :=
  ⟨shallow_mount_fails, malformed_genesis_fails,
    mount_first _ _ _ _ shallow_mount_fails⟩

/-- Kernel-reduced check (`decide +kernel`, no `native_decide`): actual FirstPath mount succeeds and
the actual malformed genesis fails, so the genesis error is returned. -/
theorem genesis_error_after_actual_mount_check :
    (match contextWith FirstPath.limits FirstPath.limits malformedGenesis with
      | .error (.genesis error) => decide (error = ⟨.schema, 0, .none⟩)
      | _ => false) = true := by
  decide +kernel

theorem genesis_error_after_actual_mount :
    contextWith FirstPath.limits FirstPath.limits malformedGenesis = .error (.genesis ⟨.schema, 0, .none⟩) := by
  have checked := genesis_error_after_actual_mount_check
  split at checked
  · next error actual => rw [actual, of_decide_eq_true checked]
  · contradiction

/-! Step laws. -/

section Step
variable (context : AppContext) (request : ByteArray) (publicCap heldCap : UInt32)

/-- Exact correspondence of the classified step to the erased step. -/
theorem stepClassified_erased :
    ((stepClassified context request publicCap heldCap).next,
      (stepClassified context request publicCap heldCap).outputs) =
      stepErased context request publicCap heldCap := rfl

/-- The exact same Spec is retained. -/
theorem stepClassified_spec : (stepClassified context request publicCap heldCap).next.1 = context.1 := rfl

theorem stepErased_spec : (stepErased context request publicCap heldCap).1.1 = context.1 := rfl

theorem stepClassified_kind :
    (stepClassified context request publicCap heldCap).kind =
      (Entry2.enter appAdapter context.1 context.2 request.data.toList ⟨publicCap, heldCap⟩).resultClass := rfl

theorem stepClassified_glue :
    (stepClassified context request publicCap heldCap).kind =
        (Classified.enter appAdapter context.1 context.2 request ⟨publicCap, heldCap⟩).kind ∧
      (stepClassified context request publicCap heldCap).next.2 =
        (Classified.enter appAdapter context.1 context.2 request ⟨publicCap, heldCap⟩).next ∧
      (stepClassified context request publicCap heldCap).outputs =
        (Classified.enter appAdapter context.1 context.2 request ⟨publicCap, heldCap⟩).outputs := ⟨rfl, rfl, rfl⟩

/-- Exact original context on every noninstalled class. -/
theorem next_context_of_not_installed
    (notInstalled : (stepClassified context request publicCap heldCap).kind ≠ .installed) :
    (stepClassified context request publicCap heldCap).next = context := by
  obtain ⟨spec, prior⟩ := context
  have same := Classified.next_prior_of_not_installed appAdapter spec prior request ⟨publicCap, heldCap⟩ notInstalled
  show (⟨spec, (Classified.enter appAdapter spec prior request ⟨publicCap, heldCap⟩).next⟩ : AppContext) = ⟨spec, prior⟩
  rw [same]

/-- Allowed caps, App terminal image: only an actual internal fault of an actually decoded request. -/
theorem terminal_app_fault (validCaps : allowed ⟨publicCap, heldCap⟩ = true)
    (terminal : (stepClassified context request publicCap heldCap).kind = .terminal) :
    ∃ cause decoded fault,
      Entry2.enter appAdapter context.1 context.2 request.data.toList ⟨publicCap, heldCap⟩ = .terminal cause ∧
      Wire2.Request2.decode request.data.toList = .ok decoded ∧
      Session2.prepare context.1 context.2 (Wire2.Model.request decoded) = .internalFault fault ∧
      cause = .fault fault := by
  obtain ⟨cause, actual⟩ :=
    (Classified.kind_terminal_iff appAdapter context.1 context.2 request ⟨publicCap, heldCap⟩).mp terminal
  obtain ⟨decoded, fault, decodedRaw, prepared, equal⟩ :=
    app_enter_terminal context.1 context.2 request.data.toList ⟨publicCap, heldCap⟩ cause validCaps actual
  exact ⟨cause, decoded, fault, actual, decodedRaw, prepared, equal⟩

/-- Allowed caps and a malformed request: undecoded, never installed, exact original context. -/
theorem malformed_undecoded (error : Wire2.Request2.Error) (validCaps : allowed ⟨publicCap, heldCap⟩ = true)
    (malformed : Wire2.Request2.decode request.data.toList = .error error) :
    (stepClassified context request publicCap heldCap).kind = .undecoded ∧
      (stepClassified context request publicCap heldCap).kind ≠ .installed ∧
      (stepClassified context request publicCap heldCap).next = context ∧
      (stepClassified context request publicCap heldCap).outputs.1.size = 56 ∧
      (stepClassified context request publicCap heldCap).outputs.2.size = 0 := by
  obtain ⟨undecoded, notInstalled, _, publicSize, heldSize⟩ :=
    Classified.malformed_undecoded appAdapter context.1 context.2 request ⟨publicCap, heldCap⟩ error validCaps malformed
  exact ⟨undecoded, notInstalled,
    next_context_of_not_installed context request publicCap heldCap notInstalled, publicSize, heldSize⟩

/-- Allowed caps: output fit on ByteArray sizes. -/
theorem output_fit (validCaps : allowed ⟨publicCap, heldCap⟩ = true) :
    (stepClassified context request publicCap heldCap).outputs.1.size ≤ publicCap.toNat ∧
      (stepClassified context request publicCap heldCap).outputs.2.size ≤ heldCap.toNat :=
  Classified.output_fit appAdapter context.1 context.2 request ⟨publicCap, heldCap⟩ validCaps

theorem nonpreflight (validCaps : allowed ⟨publicCap, heldCap⟩ = true) :
    (stepClassified context request publicCap heldCap).kind ≠ .preflight :=
  Classified.nonpreflight appAdapter context.1 context.2 request ⟨publicCap, heldCap⟩ validCaps

theorem getters (c : ProbeClassified) :
    classifiedKind c = c.kind ∧ classifiedNext c = c.next ∧
      classifiedPublic c = c.outputs.1 ∧ classifiedHeld c = c.outputs.2 ∧
      classifiedKindOwned c = c.kind ∧ classifiedNextOwned c = c.next ∧
      classifiedPublicOwned c = c.outputs.1 ∧ classifiedHeldOwned c = c.outputs.2 :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩
end Step

end Entry2FirstPathProbe
