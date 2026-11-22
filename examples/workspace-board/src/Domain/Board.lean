/-!
# `Domain.Board` — the Workspace Board domain model (pure Lean)

Tasks in three columns, a quick-add draft, search, filters, a selected task and save tracking.
Every transition is a total function `BoardState → … → BoardState × List Nat`; the list holds the
revisions to save (at most one per persistent change). No IO, no Lakeport imports: the view
(`App.lp`) and the session wiring live elsewhere, and `Domain.BoardLaws` proves properties of these
functions directly.
-/
namespace Domain.Board

/-! ## Data -/

inductive Column where
  | todo | doing | done
  deriving DecidableEq

inductive Priority where
  | high | medium | low
  deriving DecidableEq

inductive FilterMode where
  | all | active | highOnly
  deriving DecidableEq

structure Task where
  id : Nat
  title : String
  notes : String
  priority : Priority
  column : Column

structure BoardState where
  tasks : List Task
  nextId : Nat
  draftTitle : String
  draftPriority : Priority
  draftError : Option String
  searchQuery : String
  filter : FilterMode
  selectedId : Option Nat
  commitRev : Nat
  savedRev : Nat

inductive BoardEvent where
  | setDraftPriority (p : Priority)
  | addTask
  | setFilter (f : FilterMode)
  | clearDone
  | move (id : Nat) (c : Column)
  | openDetails (id : Nat)
  | closeDetails
  | setTaskPriority (p : Priority)
  | setTaskColumn (c : Column)
  | deleteTask

inductive BoardField where
  | newTitle | search | taskTitle | taskNotes
  deriving DecidableEq

/-! ## Names, codes and presentation slugs -/

def Column.all : List Column := [.todo, .doing, .done]
def Column.name : Column → String
  | .todo => "To Do" | .doing => "In Progress" | .done => "Done"
def Column.code : Column → Nat
  | .todo => 0 | .doing => 1 | .done => 2
def Column.ofCode : Nat → Option Column
  | 0 => some .todo | 1 => some .doing | 2 => some .done | _ => none
def Column.slug : Column → String
  | .todo => "todo" | .doing => "doing" | .done => "done"

def Priority.all : List Priority := [.high, .medium, .low]
def Priority.name : Priority → String
  | .high => "High" | .medium => "Medium" | .low => "Low"
def Priority.code : Priority → Nat
  | .high => 0 | .medium => 1 | .low => 2
def Priority.slug : Priority → String
  | .high => "high" | .medium => "medium" | .low => "low"
/-- `UiKit.Badge` tone. -/
def Priority.tone : Priority → String
  | .high => "danger" | .medium => "warning" | .low => "success"

theorem Column.ofCode_code (c : Column) : Column.ofCode c.code = some c := by cases c <;> rfl
/-! ## Text helpers (List Char based; no locale) -/

def isSpace (c : Char) : Bool := c == ' ' || c == '\t' || c == '\n' || c == '\r'

def trimChars (cs : List Char) : List Char :=
  ((cs.dropWhile isSpace).reverse.dropWhile isSpace).reverse

def trim (s : String) : String := String.ofList (trimChars s.toList)

/-- Only whitespace (or empty). -/
def isBlank (s : String) : Bool := s.toList.all isSpace

def lowerChars (s : String) : List Char := s.toList.map Char.toLower

def isPrefixChars : List Char → List Char → Bool
  | [], _ => true
  | _ :: _, [] => false
  | a :: as, b :: bs => a == b && isPrefixChars as bs

def infixChars (needle : List Char) : List Char → Bool
  | [] => needle.isEmpty
  | h :: t => isPrefixChars needle (h :: t) || infixChars needle t

/-- Case-insensitive substring test. -/
def containsCI (hay needle : String) : Bool := infixChars (lowerChars needle) (lowerChars hay)

def preview (s : String) : String :=
  let cs := s.toList
  if cs.length ≤ 110 then s else String.ofList (cs.take 108) ++ "…"

def displayTitle (t : Task) : String := if isBlank t.title then "Untitled task" else t.title

/-! ## Queries -/

def countIn (c : Column) (ts : List Task) : Nat := (ts.filter (fun t => t.column == c)).length

def matchesSearch (q : String) (t : Task) : Bool :=
  let q := trim q
  q.isEmpty || containsCI t.title q || containsCI t.notes q

def matchesFilter (f : FilterMode) (t : Task) : Bool :=
  match f with
  | .all => true
  | .active => t.column != .done
  | .highOnly => t.priority == .high

def visible (s : BoardState) (c : Column) : List Task :=
  s.tasks.filter (fun t => t.column == c && matchesFilter s.filter t && matchesSearch s.searchQuery t)

def filtering (s : BoardState) : Bool := !(trim s.searchQuery).isEmpty || s.filter != .all

def selected (s : BoardState) : Option Task :=
  match s.selectedId with
  | none => none
  | some id => s.tasks.find? (fun t => t.id == id)

def activeCount (s : BoardState) : Nat := (s.tasks.filter (fun t => t.column != .done)).length
def highCount (s : BoardState) : Nat := (s.tasks.filter (fun t => t.priority == .high)).length
def saving (s : BoardState) : Bool := s.savedRev < s.commitRev

def summary (s : BoardState) : String :=
  s!"{countIn .todo s.tasks} to do · {countIn .doing s.tasks} in progress · {countIn .done s.tasks} done"

/-! ## Transitions -/

/-- One persistent change: bump the revision and emit exactly one save for it. -/
def commit (s : BoardState) : BoardState × List Nat :=
  let rev := s.commitRev + 1
  ({ s with commitRev := rev }, [rev])

def keep (s : BoardState) : BoardState × List Nat := (s, [])

def updateTask (s : BoardState) (id : Nat) (f : Task → Task) : BoardState :=
  { s with tasks := s.tasks.map (fun t => if t.id == id then f t else t) }

/-- Move every task with `id` to the end of the list (the bottom of its new column). -/
def relocate (s : BoardState) (id : Nat) (c : Column) : BoardState :=
  { s with tasks := s.tasks.filter (fun t => t.id != id) ++
      (s.tasks.filter (fun t => t.id == id)).map (fun t => { t with column := c }) }

def addTask (s : BoardState) : BoardState × List Nat :=
  if isBlank s.draftTitle then keep { s with draftError := some "Please enter a task title" }
  else
    let item : Task := ⟨s.nextId, trim s.draftTitle, "", s.draftPriority, .todo⟩
    commit { s with tasks := s.tasks ++ [item], nextId := s.nextId + 1, draftTitle := "", draftError := none }

def move (s : BoardState) (id : Nat) (c : Column) : BoardState × List Nat :=
  match s.tasks.find? (fun t => t.id == id) with
  | none => keep s
  | some t => if t.column == c then keep s else commit (relocate s id c)

def clearDone (s : BoardState) : BoardState × List Nat :=
  if countIn .done s.tasks == 0 then keep s
  else
    let tasks := s.tasks.filter (fun t => t.column != .done)
    let sel := s.selectedId.bind (fun id => if tasks.any (fun t => t.id == id) then some id else none)
    commit { s with tasks := tasks, selectedId := sel }

def applyEvent (s : BoardState) : BoardEvent → BoardState × List Nat
  | .setDraftPriority p => keep { s with draftPriority := p }
  | .addTask => addTask s
  | .setFilter f => keep { s with filter := f }
  | .clearDone => clearDone s
  | .move id c => move s id c
  | .openDetails id => if s.tasks.any (fun t => t.id == id) then keep { s with selectedId := some id } else keep s
  | .closeDetails => keep { s with selectedId := none }
  | .setTaskPriority p =>
    match selected s with
    | none => keep s
    | some t => if t.priority == p then keep s else commit (updateTask s t.id (fun t => { t with priority := p }))
  | .setTaskColumn c =>
    match selected s with
    | none => keep s
    | some t => move s t.id c
  | .deleteTask =>
    match selected s with
    | none => keep s
    | some t => commit { s with tasks := s.tasks.filter (fun u => u.id != t.id), selectedId := none }

def applyEdit (s : BoardState) : BoardField → String → Option (BoardState × List Nat)
  | .newTitle, text => some (keep { s with draftTitle := text, draftError := none })
  | .search, text => some (keep { s with searchQuery := text })
  | .taskTitle, text =>
    (selected s).map fun t => if t.title == text then keep s else commit (updateTask s t.id (fun t => { t with title := text }))
  | .taskNotes, text =>
    (selected s).map fun t => if t.notes == text then keep s else commit (updateTask s t.id (fun t => { t with notes := text }))

/-- The host saved revision `rev` (never beyond the latest commit). -/
def ack (s : BoardState) (rev : Nat) : BoardState := { s with savedRev := max s.savedRev (min rev s.commitRev) }

/-- Drag and drop: task `taskId` dropped on the column whose code is `zone`. -/
def drop (s : BoardState) (taskId zone : Nat) : BoardState × List Nat :=
  match Column.ofCode zone with
  | some c => move s taskId c
  | none => keep s

/-! ## Initial board -/

def starter : List Task := [
  ⟨1, "Finalize Q4 product roadmap", "Align milestones with design and mobile leads before Thursday", .high, .todo⟩,
  ⟨2, "Book dentist checkup", "Morning slot preferred", .low, .todo⟩,
  ⟨3, "Write onboarding checklist for new hires", "", .medium, .todo⟩,
  ⟨4, "Redesign checkout shipping step", "Test address autocomplete on small screens", .high, .doing⟩,
  ⟨5, "Review vendor security questionnaire", "2 sections remaining", .medium, .doing⟩,
  ⟨6, "Send October client invoices", "All 4 confirmed paid", .high, .done⟩,
  ⟨7, "Order espresso beans for office", "", .low, .done⟩]

def initial : BoardState :=
  ⟨starter, 8, "", .medium, none, "", .all, none, 0, 0⟩

end Domain.Board
