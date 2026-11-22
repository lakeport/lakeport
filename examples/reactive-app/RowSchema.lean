import RowCodec
import RowRouteCodec
namespace ReactiveApp.Rows
open Lakeport Lakeport.App Lakeport.Signals ViewApi AuthoringTrial

def source (code : DataCode) (get : State → Val [] code) : Option (SourceSpec [] State) :=
  some ⟨code, fun s => some (get s)⟩
/-- Full resource projections. All base projections are rebuilt from the same
    decoded canonical state; row pending/answer lists have no separate store. -/
def sources (id : Nat) : Option (SourceSpec [] State) :=
  if id = 20 then source .nat (fun s => ⟨.nat s.serial, .nat⟩)
  else if id = 21 then source (.list RowCodec.ticketCode) (fun s => ⟨RowCodec.ticketsTerm s.pending, RowCodec.tickets_typed _⟩)
  else if id = 22 then source (.list (.prod .nat .nat)) (fun s => ⟨RowCodec.answersTerm s.answers, RowCodec.answers_typed _⟩)
  else if id = 23 then source RowCodec.code (fun s => ⟨RowCodec.encode s, RowCodec.typed s⟩)
  else (ReactiveApp.sources id).map (fun spec => ⟨spec.code, fun s => spec.get s.base⟩)

def extraBindings : List (Binding []) :=
  [⟨handle 12 .nat, .source 20⟩,
   ⟨handle 13 (.list RowCodec.ticketCode), .source 21⟩,
   ⟨handle 14 (.list (.prod .nat .nat)), .source 22⟩,
   ⟨handle 15 RowCodec.code, .source 23⟩]
def baseTable (epoch : Nat) : IdentityTable [] :=
  let base := ReactiveApp.baseTable epoch
  let extra := extraBindings.map (fun b => {b with handle := rebaseHandle epoch b.handle})
  {base with bindings := base.bindings ++ extra
             authority := {base.authority with nextIndex := 16, issued := base.authority.issued ++ extra.map Binding.handle}}
def rowHandle (value : Val [] (.handle (.prod .nat .string))) : TypedHandle (.prod .nat .string) := by
  rcases value with ⟨term, typed⟩
  cases term
  case handle h => exact ⟨h, by cases typed; assumption⟩
  all_goals exact False.elim (by cases typed)
def answersHandle (value : Val [] (.handle (.list (.prod .nat .nat)))) : TypedHandle (.list (.prod .nat .nat)) := by
  rcases value with ⟨term, typed⟩
  cases term
  case handle h => exact ⟨h, by cases typed; assumption⟩
  all_goals exact False.elim (by cases typed)
def rowKey (value : Val [] (.prod .nat .string)) : Nat := by
  rcases value with ⟨term, typed⟩
  cases term
  case pair first second => exact natValue ⟨first, by cases typed; assumption⟩
  all_goals exact False.elim (by cases typed)
def splitParameter (value : Val [] (.prod (.handle (.prod .nat .string)) (.handle (.list (.prod .nat .nat))))) :
    TypedHandle (.prod .nat .string) × TypedHandle (.list (.prod .nat .nat)) := by
  rcases value with ⟨term, typed⟩
  cases term
  case pair first second =>
    exact (rowHandle ⟨first, by cases typed; assumption⟩, answersHandle ⟨second, by cases typed; assumption⟩)
  all_goals exact False.elim (by cases typed)
def answerParameterCode : DataCode := .prod (.handle (.prod .nat .string)) (.handle (.list (.prod .nat .nat)))
def rowAnswerSpec : CodeSpec [] :=
  ⟨1, answerParameterCode, .option .nat, fun parameter =>
    let targets := splitParameter parameter
    .read targets.1 fun row =>
    .read targets.2 fun answers =>
    let answer := (RowCodec.answersDecode answers.val).bind (fun values => (values.find? (fun entry => entry.1 == rowKey row)).map Prod.snd)
    .pure ⟨optionNat answer, nat_typed answer⟩⟩
def registry : CheckedRegistry [] 0 :=
  ⟨by decide, [countTextSpec,rowAnswerSpec], by simp [Registry.valid]; decide, by decide⟩
def addRowNodes (rows : List KeyedList.Row) (table : IdentityTable []) : IdentityTable [] :=
  rows.foldl (fun table row =>
    if table.bindings.any (fun b => b.handle.owner == row.key + 8 && b.handle.outputCode == .option .nat && decide (Live table b.handle)) then table
    else match table.bindings.find? (fun b => b.recipe == .source (100 + row.key) && decide (Live table b.handle)) with
    | none => table
    | some binding =>
      if typed : binding.handle.outputCode = .prod .nat .string then
      let root := rebaseHandle table.authority.graphEpoch (handle 14 (.list (.prod .nat .nat)))
      let node : NodeInstance [] := ⟨1,answerParameterCode,
        ⟨.pair (.handle binding.handle) (.handle root), by
          apply WT.pair
          · exact .handle typed
          · exact .handle rfl⟩, row.key + 8,0,0⟩
      (allocate table (row.key + 8) 0 (.option .nat) (.node node)).1
      else table) table

def retireRows (s : State) (table : IdentityTable []) : IdentityTable [] :=
  let table := retireMissing s.base table
  {table with authority := table.bindings.foldl (fun authority b =>
    if b.handle.owner ≥ 8 && !rowPresent s.base (b.handle.owner - 8) && !(b.handle ∈ authority.disposed)
    then markDisposed authority b.handle else authority) table.authority}
def table : IdentityTable [] := addRowNodes AuthoringCandidate.initial.base.rows
  (addRows AuthoringCandidate.initial.base.rows (baseTable 0))
def reconcile (old : State) (table : IdentityTable []) (next : State) : Except Nat (IdentityTable []) :=
  let base := if next.base.epoch.reload = old.base.epoch.reload then retireRows next table
    else baseTable (table.authority.graphEpoch + 1)
  .ok (addRowNodes next.base.rows (addRows next.base.rows base))
/-- A row-owned answer node must name that same row's live source and the
    shared canonical answer root; ownership cannot be borrowed from another row. -/
def rowNodeValid (table : IdentityTable []) (binding : Binding []) (node : NodeInstance []) : Bool :=
  node.codeId == 1 && binding.handle.owner ≥ 8 &&
  table.bindings.any (fun source => source.recipe == .source (100 + (binding.handle.owner - 8)) &&
    decide (Live table source.handle) &&
    node.parameter.val == .pair (.handle source.handle)
      (.handle (rebaseHandle table.authority.graphEpoch (handle 14 (.list (.prod .nat .nat))))))
theorem rowNodeValid_source (table : IdentityTable []) (binding : Binding []) (node : NodeInstance [])
    (checked : rowNodeValid table binding node = true) :
    ∃ source ∈ table.bindings,
      source.recipe = .source (100 + (binding.handle.owner - 8)) ∧ Live table source.handle ∧
      node.parameter.val = .pair (.handle source.handle)
        (.handle (rebaseHandle table.authority.graphEpoch (handle 14 (.list (.prod .nat .nat))))) := by
  simp only [rowNodeValid,Bool.and_eq_true] at checked
  obtain ⟨source,member,entry⟩ := List.any_eq_true.mp checked.2
  simp only [Bool.and_eq_true,beq_iff_eq,decide_eq_true_eq] at entry
  exact ⟨source,member,entry.1.1,entry.1.2,entry.2⟩

def tableValid (s : State) (table : IdentityTable []) : Bool :=
  s.base.epoch.owner == 7 && s.base.epoch.lifetime == 0 && table.authority.namespaceId == 7 &&
  table.authority.moduleEpoch == 0 &&
  (baseTable table.authority.graphEpoch).bindings.all (fun b => b ∈ table.bindings) &&
  table.bindings.all (fun b => if Live table b.handle then
    b.handle.generation == s.base.epoch.lifetime &&
    match b.recipe with
    | .node node => if node.codeId = 0 then b.handle.owner == s.base.epoch.owner
        else rowNodeValid table b node && rowPresent s.base (b.handle.owner - 8)
    | .source p => if p ≥ 100 then rowPresent s.base (p - 100) && b.handle.owner == p - 100 + 8
        else b.handle.owner == s.base.epoch.owner
    else true) &&
  s.base.rows.all (fun row => table.bindings.any (fun b =>
    b.recipe == .source (100 + row.key) && decide (Live table b.handle)))


def commandCode : DataCode := .sum ReactiveApp.commandCode (.prod RowCodec.ticketCode .string)
def commandEncode : Command → Term
  | .base command => .left (ReactiveApp.commandEncode command)
  | .fetch ticket query => .right (.pair (RowCodec.ticketTerm ticket) (.string query))
def commandDecode : Term → Option Command
  | .left command => (ReactiveApp.commandDecode command).map Command.base
  | .right (.pair ticket (.string query)) => do return .fetch (← RowCodec.ticketDecode ticket) query
  | _ => none
theorem command_roundtrip (command : Command) : commandDecode (commandEncode command) = some command := by
  cases command with
  | base command => cases command; rfl
  | fetch ticket query => simp [commandDecode, commandEncode, RowCodec.ticket_roundtrip]
def commandRepresentation : UserTypeRepr [] Command commandCode :=
  ⟨commandEncode,commandDecode,command_roundtrip,fun command => by
    cases command with
    | base command => exact .left (ReactiveApp.commandRepresentation.wellTyped command)
    | fetch ticket query => exact .right (.pair (RowCodec.ticket_typed ticket) .string)⟩
def errorCode : Error → DomainDiagnostic
  | .base error => ReactiveApp.errorCode error
  | .missingRow => .missingOwner
  | .staleReply => .staleReply
  | .viewInvalid => .denied
abbrev schema : Schema where
  Domain := State
  Event := Event
  Command := Command
  Error := Error
  declarations := []
  domainCode := RowCodec.code
  domainRepr := RowCodec.representation
  moduleEpoch := ⟨0⟩
  registry := registry
  sources := sources
  commandCode := commandCode
  commandRepr := commandRepresentation
  errorCode := errorCode
  reconcile := reconcile
  tableValid := tableValid
  maxSubscriptions := 8
  reactions := fun id => if id = 0 then some ⟨RowRoutes.eventCode, .option .nat⟩ else none
  prepare := RowAdapter.prepare

def canonical (s : State) : Canonical schema := encoded schema s table

theorem table_wf : TableWF table := by decide

theorem graph_structural (s : State) : (graphOf schema (canonical s)).WF :=
  graphOf_wf schema (canonical s) table_wf

theorem graph_activated (s : State) : ActivatedGraph (graphOf schema (canonical s)) registry := by
  apply activationCheck_sound
  rfl

theorem initial_owners : tableValid AuthoringCandidate.initial table = true := by decide

theorem initial_schema_wf : SchemaWF schema (canonical AuthoringCandidate.initial) := by
  refine ⟨?_, graph_structural _, graph_activated _⟩
  change tableValid (encoded schema AuthoringCandidate.initial table).decoded table = true
  rw [decoded_encoded]
  exact initial_owners

theorem initialize_success : ∃ checked, checkProjection schema (canonical AuthoringCandidate.initial) = .ok checked := by
  have known : projectionsKnown schema (canonical AuthoringCandidate.initial) = true := by decide
  have structuralProof := (structural_iff _).mpr initial_schema_wf.2.1
  have activated : activationCheck (graphOf schema (canonical AuthoringCandidate.initial)) registry = true := rfl
  simp only [checkProjection, known, structuralProof, activated, ↓reduceDIte]
  exact ⟨_, rfl⟩
end ReactiveApp.Rows
