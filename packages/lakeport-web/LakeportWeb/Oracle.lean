import LakeportWeb.Entry

namespace Lakeport.Web.Oracle

open Lakeport.Host Lakeport.Host.Renderer
open Lakeport.Web.Session2
open Lakeport.Web.Entry

/-- Semantic projection independent of emitted operations and browser caches.
    It follows the mounted tree's own child order. -/
abbrev Props := Lakeport.Host.Props

structure Node where
  id : Nat
  kind : String
  props : Props
  children : List Nat
  deriving Repr, DecidableEq

structure Projection where
  roots : List Nat
  nodes : List Node
  deriving Repr, DecidableEq

def Props.kind : Props → String
  | .text _ => "text"
  | .element _ => "element"

def nodes : HostForest → List Node
  | .nil => []
  | .node (id, props) kids rest =>
      let semantic := props
      ⟨id.serial, Props.kind semantic, semantic,
        (HostForest.rootIds kids).map NodeId.serial⟩ ::
        (nodes kids ++ nodes rest)

def projectForest (forest : HostForest) : Projection :=
  ⟨(HostForest.rootIds forest).map NodeId.serial, nodes forest⟩

def effectiveForest (ready : Ready spec) : HostForest :=
  (hostState ready.machine.replica.replica.allocation
    (effectiveNew ready.machine.replica.replica.textRecords
      ready.machine.replica.replica.mounted)).forest

def projectState : State spec → Projection
  | .pending _ => ⟨[], []⟩
  | .ready ready => projectForest (effectiveForest ready)

theorem projectState_pending (pending : Pending spec) :
    projectState (.pending pending) = ⟨[], []⟩ := rfl

theorem projectState_ready (ready : Ready spec) :
    projectState (.ready ready) = projectForest (effectiveForest ready) := rfl

theorem nodes_length (forest : HostForest) :
    (nodes forest).length = (HostForest.ids forest).length := by
  induction forest with
  | nil => rfl
  | node label kids rest ihKids ihRest =>
      simp [nodes, HostForest.ids, Forest.labels, ihKids, ihRest,
        List.length_append]

private def hexDigit (n : Nat) : Char :=
  if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

/-- JSON.stringify-compatible escaping for a valid Unicode scalar string.
    Lean String excludes unpaired UTF-16 surrogates. -/
def quoteString (value : String) : String :=
  let body := value.foldl (fun out ch =>
    let code := ch.toNat
    out ++
      if code == 34 then "\\\""
      else if code == 92 then "\\\\"
      else if code == 8 then "\\b"
      else if code == 12 then "\\f"
      else if code == 10 then "\\n"
      else if code == 13 then "\\r"
      else if code == 9 then "\\t"
      else if code < 32 then
        "\\u00" ++ String.singleton (hexDigit (code / 16)) ++
          String.singleton (hexDigit (code % 16))
      else String.singleton ch) ""
  "\"" ++ body ++ "\""

private def boolJSON (value : Bool) : String :=
  if value then "true" else "false"

private def listJSON (render : α → String) (items : List α) : String :=
  "[" ++ String.intercalate "," (items.map render) ++ "]"

def Props.toJSON : Props → String
  | .text value => "{\"value\":" ++ quoteString value ++ "}"
  | .element props => "{\"element\":" ++ quoteString (reprStr props) ++ "}"

def Node.toJSON (node : Node) : String :=
  "{\"id\":" ++ toString node.id ++ ",\"kind\":" ++
    quoteString node.kind ++ ",\"props\":" ++ node.props.toJSON ++
    ",\"children\":" ++ listJSON toString node.children ++ "}"

def Projection.toJSON (projection : Projection) : String :=
  "{\"roots\":" ++ listJSON toString projection.roots ++
    ",\"nodes\":" ++ listJSON Node.toJSON projection.nodes ++ "}"

def projectBytes (state : State spec) : ByteArray :=
  (projectState state).toJSON.toUTF8

def appProjectState (state : AppState) : ByteArray := projectBytes state

def candidateProjectState (state : CandidateState) : ByteArray :=
  projectBytes state

end Lakeport.Web.Oracle
