import AppCodec
namespace ReactiveApp
open Lakeport Lakeport.App Lakeport.Signals ViewApi

def source (code : DataCode) (get : AppSlice.State → Val [] code) : Option (SourceSpec [] AppSlice.State) :=
  some ⟨code, fun s => some (get s)⟩
def sources : Nat → Option (SourceSpec [] AppSlice.State)
  | 0 => source .nat (fun s => ⟨.nat s.counter.count, .nat⟩)
  | 1 => source .string (fun s => ⟨.string s.form.draft, .string⟩)
  | 2 => source (.option .string) (fun s => ⟨optionName s.form.submitted, name_typed _⟩)
  | 3 => source (.list (.prod .nat .string)) (fun s => ⟨rowsTerm s.rows, rows_typed _⟩)
  | 4 => source .nat (fun s => ⟨.nat s.nextKey, .nat⟩)
  | 5 => source .bool (fun s => ⟨.bool s.pending, .bool⟩)
  | 6 => source (.option .nat) (fun s => ⟨optionNat s.answer, nat_typed _⟩)
  | 7 => source .nat (fun s => ⟨.nat s.epoch.owner, .nat⟩)
  | 8 => source .nat (fun s => ⟨.nat s.epoch.lifetime, .nat⟩)
  | 9 => source .nat (fun s => ⟨.nat s.epoch.reload, .nat⟩)
  | 10 => source .nat (fun s => ⟨.nat s.serial, .nat⟩)
  | id => if id ≥ 100 then
      some ⟨.prod .nat .string, fun s =>
        (s.rows.find? (fun row => row.key == id - 100)).map
          (fun row => ⟨.pair (.nat row.key) (.string row.label), .pair .nat .string⟩)⟩
    else none

def commandCode : DataCode := .prod .nat (.prod .nat (.prod .nat (.prod .nat .string)))
def commandEncode : AppSlice.Command → Term
  | .fetch t query => .pair (.nat t.epoch.owner) (.pair (.nat t.epoch.lifetime)
      (.pair (.nat t.epoch.reload) (.pair (.nat t.request) (.string query))))
def commandDecode : Term → Option AppSlice.Command
  | .pair (.nat owner) (.pair (.nat lifetime) (.pair (.nat reload) (.pair (.nat request) (.string query)))) =>
      some (.fetch ⟨⟨owner, lifetime, reload⟩, request⟩ query)
  | _ => none

def commandRepresentation : UserTypeRepr [] AppSlice.Command commandCode where
  toTerm := commandEncode
  ofTerm := commandDecode
  roundtrip := by intro command; cases command; rfl
  wellTyped := by intro command; cases command; exact .pair .nat (.pair .nat (.pair .nat (.pair .nat .string)))

def errorCode : AppSlice.Error → DomainDiagnostic
  | .staleEpoch => .staleEpoch
  | .staleReply => .staleReply
  | .unsupportedSchema => .unsupportedSchema
  | .keyReuse => .keyReuse
  | .viewInvalid => .denied
  | .counter .cap => .counterCap
  | .form .required => .formRequired
  | .rows .duplicate => .duplicate

def natValue (value : Val [] .nat) : Nat := by
  rcases value with ⟨term, typed⟩
  cases term
  case nat n => exact n
  all_goals exact False.elim (by cases typed)

def natHandle (value : Val [] (.handle .nat)) : TypedHandle .nat := by
  rcases value with ⟨term, typed⟩
  cases term
  case handle h => exact ⟨h, by cases typed; assumption⟩
  all_goals exact False.elim (by cases typed)

def countTextSpec : CodeSpec [] :=
  ⟨0, .handle .nat, .string, fun parameter =>
    .read (natHandle parameter) (fun value => .pure ⟨.string (toString (natValue value)), .string⟩)⟩
def registry : CheckedRegistry [] 0 :=
  ⟨by decide, [countTextSpec], by simp [Registry.valid], by decide⟩


def handle (index : Nat) (code : DataCode) : RawHandle := ⟨0, 0, 7, 7, index, 0, code⟩
def countHandle : TypedHandle .nat := ⟨handle 0 .nat, rfl⟩
def textHandle : TypedHandle .string := ⟨handle 11 .string, rfl⟩
def textNode : NodeInstance [] :=
  ⟨0, .handle .nat, ⟨.handle countHandle.val, .handle rfl⟩, 7, 0, 0⟩
def sourceBinding (id : Nat) (code : DataCode) : Binding [] := ⟨handle id code, .source id⟩
def bindings : List (Binding []) :=
  [sourceBinding 0 .nat, sourceBinding 1 .string, sourceBinding 2 (.option .string),
   sourceBinding 3 (.list (.prod .nat .string)), sourceBinding 4 .nat,
   sourceBinding 5 .bool, sourceBinding 6 (.option .nat), sourceBinding 7 .nat,
   sourceBinding 8 .nat, sourceBinding 9 .nat, sourceBinding 10 .nat,
   ⟨textHandle.val, .node textNode⟩]
def rebaseHandle (epoch : Nat) (h : RawHandle) : RawHandle := {h with graphEpoch := epoch}
def baseTable (epoch : Nat) : IdentityTable [] :=
  let bs := bindings.map (fun b =>
    ⟨rebaseHandle epoch b.handle, match b.recipe with
      | .source p => .source p
      | .node _ => .node {textNode with parameter :=
          ⟨.handle (rebaseHandle epoch countHandle.val), .handle rfl⟩}⟩)
  ⟨⟨epoch, 0, 7, 12, bs.map Binding.handle, []⟩, bs⟩

def rowPresent (s : AppSlice.State) (key : Nat) : Bool := s.rows.any (fun row => row.key == key)
def retireMissing (s : AppSlice.State) (table : IdentityTable []) : IdentityTable [] :=
  {table with authority := table.bindings.foldl (fun authority b =>
    match b.recipe with
    | .source p => if p ≥ 100 && !rowPresent s (p - 100) && !(b.handle ∈ authority.disposed) then
        markDisposed authority b.handle else authority
    | .node _ => authority) table.authority}

def addRows (rows : List KeyedList.Row) (table : IdentityTable []) : IdentityTable [] :=
  rows.foldl (fun table row =>
    if table.bindings.any (fun b =>
      match b.recipe with
      | .source p => p == 100 + row.key && !(b.handle ∈ table.authority.disposed)
      | .node _ => false) then table
    else (allocate table (row.key + 8) 0 (.prod .nat .string) (.source (100 + row.key))).1) table

def reconcile (old : AppSlice.State) (table : IdentityTable []) (next : AppSlice.State) :
    Except Nat (IdentityTable []) :=
  if next.epoch.reload = old.epoch.reload then .ok (addRows next.rows (retireMissing next table))
  else .ok (addRows next.rows (baseTable (table.authority.graphEpoch + 1)))

def table : IdentityTable [] := addRows AppSlice.initial.rows (baseTable 0)

/-- This adapter supports the existing AppSlice owner/lifetime; reload changes
    graph epoch, while the compiled module registry remains epoch zero. -/
def tableValid (s : AppSlice.State) (table : IdentityTable []) : Bool :=
  s.epoch.owner == 7 && s.epoch.lifetime == 0 && table.authority.namespaceId == 7 &&
  table.authority.moduleEpoch == 0 &&
  (baseTable table.authority.graphEpoch).bindings.all (fun b => b ∈ table.bindings) &&
  table.bindings.all (fun b => if Live table b.handle then
    b.handle.generation == s.epoch.lifetime &&
    match b.recipe with
    | .node _ => b.handle.owner == s.epoch.owner
    | .source p => if p ≥ 100 then
        rowPresent s (p - 100) && b.handle.owner == p - 100 + 8
      else b.handle.owner == s.epoch.owner
    else true) &&
  s.rows.all (fun row => table.bindings.any (fun b =>
    match b.recipe with
    | .node _ => false
    | .source p => p == 100 + row.key && decide (Live table b.handle)))

theorem tableValid_epoch_supported (s : AppSlice.State) (table : IdentityTable [])
    (checked : tableValid s table = true) : s.epoch.owner = 7 ∧ s.epoch.lifetime = 0 := by
  simp only [tableValid, Bool.and_eq_true, beq_iff_eq] at checked
  exact ⟨checked.1.1.1.1.1.1, checked.1.1.1.1.1.2⟩

theorem tableValid_live_row (s : AppSlice.State) (table : IdentityTable [])
    (checked : tableValid s table = true) (binding : Binding [])
    (member : binding ∈ table.bindings) (live : Live table binding.handle)
    (p : Nat) (recipe : binding.recipe = .source p) (row : p ≥ 100) :
    rowPresent s (p - 100) = true := by
  simp only [tableValid, Bool.and_eq_true] at checked
  have good := List.all_eq_true.mp checked.1.2 binding member
  simp only [live, ↓reduceIte, recipe, row, Bool.and_eq_true] at good
  exact good.2.1

abbrev schema : Schema where
  Domain := AppSlice.State
  Event := AppSlice.Event
  Command := AppSlice.Command
  Error := AppSlice.Error
  declarations := []
  domainCode := domainCode
  domainRepr := representation
  moduleEpoch := ⟨0⟩
  registry := registry
  sources := sources
  commandCode := commandCode
  commandRepr := commandRepresentation
  errorCode := errorCode
  reconcile := reconcile
  tableValid := tableValid
  maxSubscriptions := 4
  reactions := fun id => if id = 0 then some ⟨.nat, .nat⟩ else none
  prepare := AppSlice.prepare

def canonical (s : AppSlice.State) : Canonical schema := encoded schema s table

theorem table_wf : TableWF table := by decide

theorem graph_structural (s : AppSlice.State) : (graphOf schema (canonical s)).WF :=
  graphOf_wf schema (canonical s) table_wf

theorem graph_activated (s : AppSlice.State) : ActivatedGraph (graphOf schema (canonical s)) registry := by
  apply activationCheck_sound
  rfl

theorem initial_owners : tableValid AppSlice.initial table = true := by decide

theorem initial_schema_wf : SchemaWF schema (canonical AppSlice.initial) := by
  refine ⟨?_, graph_structural _, graph_activated _⟩
  change tableValid (encoded schema AppSlice.initial table).decoded table = true
  rw [decoded_encoded]
  exact initial_owners

theorem initialize_success : ∃ checked, checkProjection schema (canonical AppSlice.initial) = .ok checked := by
  have known : projectionsKnown schema (canonical AppSlice.initial) = true := by decide
  have structuralProof := (structural_iff _).mpr initial_schema_wf.2.1
  have activated : activationCheck (graphOf schema (canonical AppSlice.initial)) registry = true := rfl
  simp only [checkProjection, known, structuralProof, activated, ↓reduceDIte]
  exact ⟨_, rfl⟩

theorem concrete_activation : ∃ body, Activates registry textHandle textNode body :=
  ⟨_, activate_sound registry textHandle textNode _ rfl⟩
end ReactiveApp
