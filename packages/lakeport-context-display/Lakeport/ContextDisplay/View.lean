import Lakeport.Context.Bundle

namespace Lakeport.ContextDisplay
open Lean Lakeport.Context

def obj := Json.mkObj
def js := Json.str
def jn (n : Nat) : Json := js (toString n)
def field (j : Json) (k : String) : Except String Json := j.getObjVal? k
def nat (j : Json) : Except String Nat := do Canon.natString (← j.getStr?)
def require (b : Bool) (s : String) : Except String Unit := if b then pure () else .error s
def exact (j : Json) (ks : List String) : Except String Unit := do
  let o ← j.getObj?
  require (o.size == ks.length && ks.all o.contains) "unexpected or missing display fields"
def encoded (j : Json) : Except String String := Canon.encode j

def pathJson (p : Array Nat) : Json := .arr (p.map jn)
def pathFrom (j : Json) : Except String (Array Nat) := do (← j.getArr?).mapM nat

private def getIdx {α : Type} (arr : Array α) (idx : Nat) (msg : String) : Except String α :=
  match arr[idx]? with
  | some v => pure v
  | none => .error msg

def children (row : Array Json) : Except String (Array (Nat × Nat)) := do
  let tagJson ← getIdx row 0 "missing row tag"
  let tag ← tagJson.getStr?
  let slots := match tag with
    | "app" => #[1,2] | "lam" | "forall" => #[2,3]
    | "let" => #[2,3,4] | "mdata" => #[2] | "proj" => #[3] | _ => #[]
  slots.mapM fun slot => do
    let cell ← getIdx row slot "missing row child slot"
    pure (slot, ← nat cell)

structure Binder where
  name : Json
  path : Array Nat
  deriving Inhabited

def binding (row : Array Json) (scope : Array Binder) : Except String Json := do
  let tagJson ← getIdx row 0 "missing row tag"
  if tagJson != js "bvar" then return .null
  let i ← nat (← getIdx row 1 "missing bvar index")
  require (i < scope.size) "out-of-scope display bvar"
  let level := scope.size - 1 - i
  let b ← getIdx scope level "out-of-scope display binder"
  pure <| obj [("index", jn i), ("level", jn level), ("name", b.name),
    ("binderPath", pathJson b.path)]

def childScope (row : Array Json) (slot : Nat) (path : Array Nat)
    (scope : Array Binder) : Array Binder :=
  let tag := row.getD 0 .null
  if ((tag == js "lam" || tag == js "forall") && slot == 3) ||
      (tag == js "let" && slot == 4) then
    scope.push ⟨row.getD 1 .null, path⟩
  else scope

/-- Flatten only already-metered direct function-child occurrences.
    An omitted head remains an anchored omission, never an invented constant. -/
def spineView : Nat → Json → Except String Json
  | 0, _ => .error "app view fuel exhausted"
  | fuel+1, v => do
    let head := obj [("node", ← field v "node"), ("path", ← field v "path")]
    if (← field v "tag") != js "app" then
      return obj [("head", head), ("steps", .arr #[])]
    let cs ← (← field v "children").getArr?
    require (cs.size == 2) "app child arity mismatch"
    let row ← (← field v "exact").getArr?
    require (row.size == 3) "app row arity mismatch"
    let c0 ← getIdx cs 0 "missing app function child"
    let c1 ← getIdx cs 1 "missing app argument child"
    let r1 ← getIdx row 1 "missing app function row slot"
    let r2 ← getIdx row 2 "missing app argument row slot"
    let inner ← spineView fuel c0
    let steps ← (← field inner "steps").getArr?
    pure <| obj [("head", ← field inner "head"), ("steps", .arr <| steps.push <|
      obj [("node", ← field v "node"), ("path", ← field v "path"),
        ("function", r1), ("argument", r2),
        ("argumentPath", ← field c1 "path")])]

structure Limits where
  occurrences : Nat
  outputBytes : Nat
  inputBytes : Nat
  deriving Repr

def limitsFrom (j : Json) : Except String Limits := do
  exact j ["occurrences", "outputBytes", "inputBytes"]
  pure ⟨← nat (← field j "occurrences"), ← nat (← field j "outputBytes"),
    ← nat (← field j "inputBytes")⟩

structure Meter where
  left : Nat
  bytes : Nat
  visits : Nat := 0
  partialView : Bool := false
  deriving Inhabited

private def anchor (i : Nat) (path : Array Nat) (depth : Nat) : List (String × Json) :=
  [("node", jn i), ("path", pathJson path), ("depth", jn depth)]

/-- Source-table dynamic program; counts direct app steps without expanding occurrences. -/
def applicationHeights (nodes : Array Json) : Except String (Array Nat) := do
  let mut heights := #[]
  for source in nodes do
    let row ← source.getArr?
    let tagJson ← getIdx row 0 "missing source row tag"
    let h ← if tagJson == js "app" then do
      let f ← nat (← getIdx row 1 "missing app function slot")
      require (f < heights.size) "invalid app source reference"
      let hf ← getIdx heights f "invalid app source height index"
      pure (hf + 1)
      else pure 0
    heights := heights.push h
  pure heights

/-- Pre-descent serialized-output reservation. A direct app chain has at most h
    steps; each step has at most three index strings and two paths, and each
    path has at most p+h+1 one-digit row slots. Eight times this ASCII bound
    pays for annotation both as JSON and escaped text. Other payloads are paid
    at sixteen times exact canonical bytes (including inherited binder Names).
    The 4096 base pays fixed fields and up to three anchored child omissions. -/
def charge (row : Json) (path : Array Nat) (bind : Json) (height indexDigits : Nat) : Except String Nat := do
  let appBound := if height == 0 then 0 else
    8 * (height + 1) * (1024 + 16 * (path.size + height + 1) + 16 * indexDigits)
  pure (4096 + 16 * ((← encoded row).utf8ByteSize + (← encoded bind).utf8ByteSize) +
    32 * (← encoded (pathJson path)).utf8ByteSize + appBound)

private def omission (i : Nat) (path : Array Nat) (depth : Nat) (reason : String) : Json :=
  obj <| anchor i path depth ++ [("tag", js "omitted"), ("reason", js reason)]

/-- Walk occurrences, never infer declaration meaning and never cache scoped binder labels. -/
def renderNode (nodes : Array Json) (heights : Array Nat) : Nat → Nat → Array Nat → Array Binder →
    StateT Meter (Except String) Json
  | 0, i, path, scope => do
    modify fun s => {s with partialView := true}
    pure <| omission i path scope.size "occurrence_limit"
  | fuel+1, i, path, scope => do
    let rowJson ← getIdx nodes i "source node index out of bounds"
    let row ← rowJson.getArr?
    let tagJson ← getIdx row 0 "missing source row tag"
    let bind ← binding row scope
    let nodeHeight ← getIdx heights i "application height index out of bounds"
    let cost ← charge rowJson path bind nodeHeight (toString nodes.size).length
    let s ← get
    let reason := if s.left == 0 then "occurrence_limit" else "byte_limit"
    if s.left == 0 || s.bytes < cost then
      modify fun s => {s with partialView := true}
      return omission i path scope.size reason
    set {s with left := s.left - 1, bytes := s.bytes - cost, visits := s.visits + 1}
    let mut views := #[]
    for (slot, child) in (← children row) do
      views := views.push (← renderNode nodes heights fuel child (path.push slot)
        (childScope row slot path scope))
    let base := obj <| anchor i path scope.size ++ [("tag", tagJson), ("exact", rowJson),
      ("children", .arr views)]
    let app ← if tagJson == js "app" then spineView (fuel+2) base else pure .null
    pure <| obj <| anchor i path scope.size ++ [("tag", tagJson), ("exact", rowJson),
      ("children", .arr views), ("binding", bind), ("application", app)]

/-- Text is a deterministic, fully bracketed serialization of structural information.
    exactJSON Names retain components, hygienic suffixes and escaping. -/
def textNode : Nat → Json → Except String String
  | 0, _ => .error "text fuel exhausted"
  | fuel+1, v => do
    let tag ← (← field v "tag").getStr?
    let anchor := "[node=" ++ (← encoded (← field v "node")) ++ " path=" ++
      (← encoded (← field v "path")) ++ " depth=" ++ (← encoded (← field v "depth")) ++ "]"
    if tag == "omitted" then return "[omitted " ++ anchor ++ " reason=" ++
      (← encoded (← field v "reason")) ++ "]"
    let row ← (← field v "exact").getArr?
    let cs ← (← field v "children").getArr?
    if tag == "app" then
      let rec parts : Nat → Json → Except String (String × Array String)
        | 0, _ => .error "app text fuel exhausted"
        | remaining+1, x => do
          if (← field x "tag") != js "app" then
            return (← textNode fuel x, #[])
          let children ← (← field x "children").getArr?
          let c0 ← getIdx children 0 "missing app function child in textNode"
          let c1 ← getIdx children 1 "missing app argument child in textNode"
          let (head,args) ← parts remaining c0
          pure (head, args.push (← textNode fuel c1))
      let (head,args) ← parts (fuel+1) v
      return "[app " ++ anchor ++ " applicationExactJSON=" ++
        (← encoded (← field v "application")) ++ " head=" ++ head ++
        " arguments=[" ++ String.intercalate " " args.toList ++ "]]"
    let texts ← cs.mapM (textNode fuel)
    let bind ← field v "binding"
    let payload := " exactJSON=" ++ (← encoded (.arr row))
    let bindText ← if bind == .null then pure "" else do pure (" binding=" ++ (← encoded bind))
    pure <| "[" ++ tag ++ " " ++ anchor ++ payload ++ bindText ++
      String.join (texts.toList.map (" " ++ ·)) ++ "]"

def telescope : Nat → Json → Except String (Array Json)
  | 0, _ => pure #[]
  | fuel+1, v => do
    if (← field v "tag") != js "forall" then return #[]
    let cs ← (← field v "children").getArr?
    let row ← (← field v "exact").getArr?
    let c0 ← getIdx cs 0 "missing forall type child"
    let c1 ← getIdx cs 1 "missing forall body child"
    let r1 ← getIdx row 1 "missing forall binder name"
    let r4 ← getIdx row 4 "missing forall binderInfo"
    pure <| #[obj [("node", ← field v "node"), ("path", ← field v "path"),
      ("depth", ← field v "depth"), ("name", r1), ("binderInfo", r4),
      ("typePath", ← field c0 "path"), ("bodyPath", ← field c1 "path")]] ++
      (← telescope fuel c1)

structure Checked where
  rows : Array (Nat × Json) := #[]
  partialView : Bool := false
  count : Nat := 0
  deriving Inhabited

/-- Local correspondence checker has its own walk; it does not call renderNode.
    Child order, full anchors, exact payload, binder identities and app nesting checked. -/
def checkNode (nodes : Array Json) : Nat → Nat → Array Nat → Array Binder → Json →
    StateT Checked (Except String) Unit
  | 0, _, _, _, _ => throw "checker fuel exhausted"
  | fuel+1, i, path, scope, v => do
    require ((← field v "node") == jn i && (← field v "path") == pathJson path &&
      (← field v "depth") == jn scope.size) "incorrect occurrence anchor"
    let tag ← field v "tag"
    if tag == js "omitted" then
      exact v ["node", "path", "depth", "tag", "reason"]
      let reason ← (← field v "reason").getStr?
      require (reason == "occurrence_limit" || reason == "byte_limit") "invalid omission reason"
      modify fun s => {s with partialView := true}
      return
    exact v ["node", "path", "depth", "tag", "exact", "children", "binding", "application"]
    let source ← getIdx nodes i "source node index out of bounds"
    let row ← source.getArr?
    let rowTag ← getIdx row 0 "missing source row tag"
    require (tag == rowTag && (← field v "exact") == source) "tag/payload/reference mismatch"
    require ((← field v "binding") == (← binding row scope)) "bvar binding mismatch"
    let refs ← children row
    let cs ← (← field v "children").getArr?
    require (refs.size == cs.size) "child arity mismatch"
    modify fun s => {s with rows := s.rows.push (i,source), count := s.count + 1}
    for (ref, childView) in refs.zip cs do
      let (slot, child) := ref
      checkNode nodes fuel child (path.push slot) (childScope row slot path scope) childView
    let app ← if tag == js "app" then spineView (fuel+2) v else pure .null
    require ((← field v "application") == app) "app chain mismatch"

/-- Reconstruct all source rows from checked complete occurrences in original index order. -/
def reconstruct (source : Json) (rows : Array (Nat × Json)) : Except String Json := do
  let nodes ← (← field source "nodes").getArr?
  let mut recovered := #[]
  for i in [:nodes.size] do
    let some (_, row) := rows.find? (fun p => p.1 == i) | throw "complete view lacks source node"
    recovered := recovered.push row
  pure <| obj [("nodes", .arr recovered), ("levels", ← field source "levels"),
    ("root", ← field source "root")]

/-- Executable canonical-byte equality gate, with a small kernel-checked soundness
    theorem. This does not prove the unsafe checker or its execution correct. -/
def canonicalEqualityGate (actual expected : String) : Except String Unit :=
  if actual == expected then .ok () else .error "canonical reconstruction differs"

theorem canonicalEqualityGate_sound (actual expected : String)
    (h : canonicalEqualityGate actual expected = .ok ()) : actual = expected := by
  unfold canonicalEqualityGate at h
  split at h
  · rename_i equal
    exact eq_of_beq equal
  · cases h

def checkedReconstruction (source : Json) (rows : Array (Nat × Json)) : Except String Json := do
  let recovered ← reconstruct source rows
  require (recovered == source) "complete reconstruction differs"
  canonicalEqualityGate (← encoded recovered) (← encoded source)
  pure recovered

/-- This identity theorem concerns only checked reconstruction equality, not semantics,
    compiler execution or hash collision resistance. -/
theorem reconstructed_statement_identity (name universes source recovered : Json)
    (h : recovered = source) :
    obj [("name",name),("universes",universes),("type",recovered)] =
    obj [("name",name),("universes",universes),("type",source)] := by
  cases h
  rfl

unsafe def checkView (statement : Json) (strings : Array (String × String))
    (sid : String) (view : Json) : Except String Unit := do
  exact view ["status", "tree", "telescope", "levels", "text", "textFormat", "visits"]
  let source ← field statement "type"
  let nodes ← (← field source "nodes").getArr?
  let root ← nat (← field source "root")
  let tree ← field view "tree"
  let visits ← nat (← field view "visits")
  let (_, checked) ← (checkNode nodes (visits+2) root #[] #[] tree).run {}
  require (checked.count == visits) "visit count mismatch"
  require ((← field view "status") == js (if checked.partialView then "partial" else "complete"))
    "omission/status mismatch"
  require ((← field view "levels") == (← field source "levels")) "universe table mismatch"
  require ((← field view "telescope") == .arr (← telescope (visits+2) tree)) "telescope mismatch"
  require ((← field view "textFormat") == js "notLeanSyntax") "invalid text format"
  let text := "[notLeanSyntax levelsExactJSON=" ++ (← encoded (← field view "levels")) ++
    " " ++ (← textNode (visits+2) tree) ++ "]"
  require ((← field view "text") == js text) "text mismatch"
  if !checked.partialView then
    let recovered ← checkedReconstruction source checked.rows
    let params ← (← (← field statement "universes").getArr?).mapM Codec.nameFromJson
    let expr ← Codec.decodeExprFromBundle recovered strings params.toList
    let re ← Codec.encodeExpr expr
    require (re.json == source) "canonical reinterning differs"
    let recoveredStatement := obj [("name", ← field statement "name"),
      ("universes", ← field statement "universes"), ("type", re.json)]
    require ((← Canon.hashJson "statement" recoveredStatement) == sid) "reconstructed statement ID differs"

unsafe def makeView (statement : Json) (strings : Array (String × String))
    (sid : String) (limits : Limits) : Except String Json := do
  let source ← field statement "type"
  let nodes ← (← field source "nodes").getArr?
  let root ← nat (← field source "root")
  let heights ← applicationHeights nodes
  let levelBytes := (← encoded (← field source "levels")).utf8ByteSize
  let baseReservation := 4096 + 16 * levelBytes
  require (baseReservation <= limits.outputBytes) "boundedFailure: view metadata reservation exceeds output byte budget"
  let (tree,meter) ← (renderNode nodes heights (limits.occurrences+1) root #[] #[]).run
    ⟨limits.occurrences, limits.outputBytes - baseReservation, 0, false⟩
  let text := "[notLeanSyntax levelsExactJSON=" ++ (← encoded (← field source "levels")) ++
    " " ++ (← textNode (meter.visits+2) tree) ++ "]"
  let view := obj [("status", js (if meter.partialView then "partial" else "complete")),
    ("tree",tree), ("telescope", .arr (← telescope (meter.visits+2) tree)),
    ("levels", ← field source "levels"), ("text", js text),
    ("textFormat", js "notLeanSyntax"), ("visits",jn meter.visits)]
  checkView statement strings sid view
  pure view

end Lakeport.ContextDisplay
