import LakeportHost.Renderer.Candidate

namespace Lakeport.Host.Renderer.LegacyDomain
/-- Independent historical specimen records, never production constructors. -/
structure ButtonProps where
  label : String
  enabled : Bool
  deriving Repr, DecidableEq
structure InputProps (F : Type) where
  label : String
  value : String
  field : F
  error : Option String
  deriving Repr
structure SourceButtonProps (E : Type) where
  label : String
  enabled : Bool
  press : E
  deriving Repr

inductive Node (E F : Type) where
  | text (value : String)
  | button (props : ButtonProps) (event : E)
  | input (metadata : Host.InputMetadata) (value : String) (field : F)
  | group

def buttonElement (p : ButtonProps) (e : E) : ViewApi.ElementProps E F :=
  {content := .button, label := p.label, enabled := p.enabled,
   bindings := .ofList [⟨.click, e⟩]}
def inputElement (m : InputMetadata) (v : String) (f : F) : ViewApi.ElementProps E F :=
  {content := .input { value := v, field := f, error := m.error, placeholder := "", mode := .singleLine }, label := m.label, enabled := m.enabled}

def Node.embed : Node E F → TargetNode E F
  | .text s => .text s
  | .button p e => .element (buttonElement p e)
  | .input m v f => .element (inputElement m v f)
  | .group => .element {}

def embed (source : Forest (NodeId × Segment × Node E F)) : Mounted E F :=
  source.map fun (id, seg, node) => (id, seg, node.embed)

/-- The specimen's physical observation is separate from committed semantics. -/
def physicalObservation (records : List TextRecord)
    (source : Forest (NodeId × Segment × Node E F)) : Mounted E F :=
  effectiveNew records (embed source)

theorem committed_eq_source (source : Forest (NodeId × Segment × Node E F))
    (records : List TextRecord) : committedNew records (embed source) = embed source := by
  change (embed source).map id = embed source
  exact Forest.map_id _

theorem exact_candidate_host (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (exact : TextRecordsExact old.replica.mounted staged)
    (consistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (prepared : prepareViewChecked old next staged exact consistent generation = .ok (candidate, ops))
    (source : Forest (NodeId × Segment × Node E F))
    (provenance : candidate.replica.mounted = embed source) :
    runBatch (hostState old.replica.allocation (observedOld staged old.replica.mounted)) ops =
      .ok (hostState candidate.replica.allocation (embed source)) := by
  have h := prepareViewChecked_exact_candidate_host old next staged exact consistent generation candidate ops prepared
  simpa [provenance, committed_eq_source] using h
end Lakeport.Host.Renderer.LegacyDomain
