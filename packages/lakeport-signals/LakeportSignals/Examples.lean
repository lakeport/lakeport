import LakeportSignals.Read
namespace Lakeport.Signals.Examples

def auth : Authority := ⟨1, 2, 3, 0, [], []⟩
def h : TypedHandle .nat := (issue auth 4 0 .nat).2
def active : Authority := (issue auth 4 0 .nat).1
example : resolve active h.val .nat = .ok () := by rfl
example : resolve active {h.val with owner := 99} .nat = .error .unknownHandle := by rfl
example : resolve active {h.val with generation := 99} .nat = .error .unknownHandle := by rfl
example : resolve active {h.val with index := 99} .nat = .error .unknownHandle := by rfl
example : resolve active {h.val with namespaceId := 99} .nat = .error .namespaceId := by rfl
example : resolve active {h.val with moduleEpoch := 99} .nat = .error .moduleEpoch := by rfl
example : resolve active {h.val with graphEpoch := 99} .nat = .error .graphEpoch := by rfl
example : resolve active h.val .bool = .error .outputCode := by rfl
example : resolve (markDisposed active h.val) h.val .nat = .error .disposed := by rfl
example : typed Witness.treeDecls (.named 7) (.ctor 7 0 (.cons (.bool true) .nil)) = false := by
  apply Bool.eq_false_iff.mpr
  intro ht
  have hw := (typed_iff _ _ _).mp ht
  cases hw with
  | ctor hf hw =>
    simp [fields?, Witness.treeDecls] at hf
    subst_vars
    cases hw with
    | cons hx _ => cases hx
example : typed [] (.named 999) (.ctor 999 0 .nil) = false := by
  apply Bool.eq_false_iff.mpr
  intro ht
  have hw := (typed_iff _ _ _).mp ht
  cases hw with
  | ctor hf _ => simp [fields?] at hf
example : schemaValid [⟨1, [[]]⟩, ⟨1, [[]]⟩] = false := by rfl
example : schemaValid [⟨1, [[.named 2]]⟩] = false := by rfl
example : durableCheck Witness.treeDecls Witness.treeCode = true := by rfl
example : durableCheck [⟨8, [[.handle .nat]]⟩] .nat = false := by rfl
/-- The conservative helper rejects this durable code because of an unrelated declaration. -/
theorem unrelated_is_durable : Durable [⟨8, [[.handle .nat]]⟩] .nat := by
  intro target reach
  have ht : target = .nat := by
    induction reach with
    | refl => rfl
    | step _ edge ih => subst_vars; cases edge
  subst target
  intro output he
  cases he

/-- Resolution is checked before a partial typed snapshot lookup. -/
def guarded (a : Authority) (oracle : Snapshot ds) : Snapshot ds :=
  fun {c} handle => match resolve a handle.val c with
    | .ok _ => oracle handle
    | .error _ => none

def natOracle : Snapshot [] := fun {c} _ =>
  match c with
  | .nat => some ⟨.nat 12, .nat⟩
  | _ => none

/-- Runtime-sized lists of typed references, not a statically enumerated read set. -/
def readList : List (TypedHandle .nat) → ReadM [] (List Term)
  | [] => .pure []
  | handle :: rest => .read handle (fun v =>
      (readList rest).bind (fun vs => .pure (v.val :: vs)))

example : replay (guarded active natOracle) (readList [h, h]) =
    .ok ([.nat 12, .nat 12], [⟨.nat, h.val, .nat 12⟩, ⟨.nat, h.val, .nat 12⟩]) := by rfl
example : replay (guarded (markDisposed active h.val) natOracle) (readList [h]) =
    .error (.unavailable h.val) := by rfl
def stale : TypedHandle .nat := ⟨{h.val with generation := 1}, rfl⟩
example : replay (guarded active natOracle) (readList [h, stale]) =
    .error (.unavailable stale.val) := by rfl
example : replay (guarded active natOracle) (readList []) = .ok ([], []) := by rfl

def unknown : TypedHandle (.named 999) := ⟨{h.val with outputCode := .named 999}, rfl⟩
example : replay natOracle (.read unknown (fun _ => ReadM.pure ())) =
    .error (.unavailable unknown.val) := by rfl

def emptyDecls : DataDecls := [⟨10, []⟩]
def emptyHandle : TypedHandle (.named 10) := ⟨{h.val with outputCode := .named 10}, rfl⟩
def noValues : Snapshot emptyDecls := fun _ => none
example : replay noValues (.read emptyHandle (fun _ => ReadM.pure ())) =
    .error (.unavailable emptyHandle.val) := by rfl

/-- Branch independence is conditional on agreement at the branch actually observed. -/
def branch (choose : Bool) (yes no : ReadM ds α) : ReadM ds α := if choose then yes else no
 theorem unread_branch_independent (a b : Snapshot ds) (yes no : ReadM ds α)
    (success : replay a yes = .ok (result, trace)) (agree : AgreesOn a b trace) :
    replay b (branch true yes no) = .ok (result, trace) :=
  replay_frame a b yes success agree
end Lakeport.Signals.Examples
