import Lakeport.Core.Transition

namespace Lakeport.Host

/-- Nominal handle; allocation is the only public constructor. No routing payload. -/
structure NodeId where
  private mk ::
  serial : Nat
  deriving Repr, DecidableEq

abbrev Segment := ViewApi.ChildAddress
abbrev Address := List Segment

structure InputMetadata where
  label : String
  enabled : Bool
  error : Option String
  deriving Repr, DecidableEq
inductive Props where
  | text (value : String)
  | element (props : ViewApi.ElementProps Unit Unit)
  deriving Repr, DecidableEq
inductive Kind where
  | text | element (key : ViewApi.MountKey)
  deriving Repr, DecidableEq

def elementCategory (c : ViewApi.ElementContent F) : ViewApi.MountKey := c.mountKey

def Props.kind : Props → Kind
  | .text _ => .text
  | .element p => .element (elementCategory p.content)

/-- Input and image are leaves; native fallbacks and SVG own ordinary children. -/
def Props.allowsChildren : Props → Bool
  | .element p => match p.content with
    | .input .. | .image _ | .text .. => false
    | _ => true
  | _ => false

theorem Props.same_kind_allowsChildren (a b : Props) (h : a.kind = b.kind) :
    a.allowsChildren = b.allowsChildren := by
  cases a <;> cases b <;> simp [Props.kind] at h <;>
    try rfl
  all_goals try omega
  all_goals
    rename_i a b
    cases ha : a.content <;> cases hb : b.content <;>
      simp_all [elementCategory, ViewApi.ElementContent.mountKey, Props.allowsChildren]

def Props.valid : Props → Bool
  | .element p => p.valid
  | _ => true

structure Node where
  id : NodeId
  props : Props
  children : List NodeId := []
  deriving Repr, DecidableEq

/-- A forest permits detached subtrees during a batch. The frontier never decreases. -/
structure HostTree where
  epoch : Lakeport.Epoch
  nodes : List Node := []
  roots : List NodeId := []
  nextId : Nat := 0
  /-- Exclusive natural bound; exhaustion is explicit, never modular wrap. -/
  capacity : Nat
  deriving Repr, DecidableEq

def nextNodeId (s : HostTree) : Option NodeId :=
  if s.nextId < s.capacity then some ⟨s.nextId⟩ else none

def findNode (s : HostTree) (id : NodeId) : Option Node :=
  s.nodes.find? (fun n => n.id == id)

def ids (s : HostTree) : List NodeId := s.nodes.map Node.id
def references (s : HostTree) : List NodeId := s.roots ++ s.nodes.flatMap Node.children

def reachable (s : HostTree) : Nat → List NodeId → NodeId → Bool
  | 0, _, _ => false
  | fuel + 1, starts, target => starts.contains target ||
      reachable s fuel (starts.flatMap fun id => (findNode s id).toList.flatMap Node.children) target

/-- Unique IDs/references, exact live references, allocated handles, group-only edges,
    and root reachability. Unique incoming references plus reachability exclude cycles. -/
def wellFormed (s : HostTree) : Bool :=
  decide (ids s).Nodup && decide (references s).Nodup &&
  s.nextId ≤ s.capacity &&
  s.nodes.all (fun n => n.props.valid && n.id.serial < s.nextId &&
    (n.props.allowsChildren || n.children.isEmpty) &&
    reachable s (s.nodes.length + 1) s.roots n.id) &&
  (references s).all (fun id => (ids s).contains id) &&
  (ids s).all (fun id => (references s).contains id)

structure CheckedTree where
  tree : HostTree
  valid : wellFormed tree = true

def checkTree (s : HostTree) : Option CheckedTree :=
  if h : wellFormed s = true then some ⟨s, h⟩ else none

inductive HostErr where
  | invalidInitial | missingTarget | missingParent | wrongKind
  | duplicateReference | danglingReference | unreachableNode | illegalChildren
  | duplicateId | nonFreshId | allocationExhausted | invalidPlacement | cycle | invalidGraph
  deriving Repr, DecidableEq

/-- Diagnostics never turn traversal exhaustion into success. -/
def graphError (s : HostTree) : HostErr :=
  if !(decide (ids s).Nodup) then .duplicateId
  else if !(decide (references s).Nodup) then .duplicateReference
  else if !(references s).all (fun id => (ids s).contains id) then .danglingReference
  else if s.nodes.any (fun n => !n.props.allowsChildren && !n.children.isEmpty) then .illegalChildren
  else if s.nodes.any (fun n => reachable s (s.nodes.length + 1) n.children n.id) then .cycle
  else if !s.nodes.all (fun n => reachable s (s.nodes.length + 1) s.roots n.id) then .unreachableNode
  else .invalidGraph

inductive Op where
  | create (id : NodeId) (props : Props)
  | remove (id : NodeId)
  /-- Position is in destination siblings AFTER detaching the moving node. -/
  | place (id : NodeId) (parent : Option NodeId) (index : Nat)
  | setText (id : NodeId) (value : String)
  | setElement (id : NodeId) (props : ViewApi.ElementProps Unit Unit) (policy : ViewApi.ValueWrite)
  deriving Repr, DecidableEq

/-- A write witness is checked against the complete committed props. -/
def validValueWrite (props : ViewApi.ElementProps Unit Unit) : ViewApi.ValueWrite → Bool
  | .preserve => true
  | .write value => match props.input? with
    | some input => input.value == value
    | none => false

/-- Canonical physical setter footprint, shared by accounting and interpreters. -/
def physicalWrites : Op → List (NodeId × String)
  | .setElement id _ (.write value) => [(id, value)]
  | _ => []

def physicalInitializations : Op → List (NodeId × String)
  | .create id (.element props) =>
    match props.input? with | some input => [(id, input.value)] | none => []
  | _ => []

def physicalMutations (op : Op) : List (NodeId × String) :=
  physicalInitializations op ++ physicalWrites op

def replaceNode (s : HostTree) (node : Node) : HostTree :=
  {s with nodes := s.nodes.map (fun old => if old.id == node.id then node else old)}

def detach (s : HostTree) (id : NodeId) : HostTree :=
  {s with
    roots := s.roots.filter (· != id)
    nodes := s.nodes.map (fun n => {n with children := n.children.filter (· != id)})}

def insertAt (xs : List α) (index : Nat) (value : α) : List α :=
  xs.take index ++ [value] ++ xs.drop index

def prepareOp (s : HostTree) : Op → Except HostErr HostTree
  | .create id props => do
    if (ids s).contains id then throw .duplicateId
    if s.nextId ≥ s.capacity then throw .allocationExhausted
    if id.serial ≠ s.nextId then throw .nonFreshId
    return {s with nodes := s.nodes ++ [⟨id, props, []⟩], roots := s.roots ++ [id], nextId := s.nextId + 1}
  | .remove id => do
    if (findNode s id).isNone then throw .missingTarget
    let gone := fun target => reachable s (s.nodes.length + 1) [id] target
    return {s with
      roots := s.roots.filter (fun k => !gone k)
      nodes := (s.nodes.filter (fun n => !gone n.id)).map
        (fun n => {n with children := n.children.filter (fun k => !gone k)})}
  | .place id parent index => do
    if (findNode s id).isNone then throw .missingTarget
    let detached := detach s id
    match parent with
    | none =>
      if index > detached.roots.length then throw .invalidPlacement
      return {detached with roots := insertAt detached.roots index id}
    | some p =>
      let parentNode ← match findNode detached p with
        | none => throw .missingParent
        | some n => pure n
      if !parentNode.props.allowsChildren then throw .wrongKind
      if reachable s (s.nodes.length + 1) [id] p then throw .cycle
      if index > parentNode.children.length then throw .invalidPlacement
      return replaceNode detached {parentNode with children := insertAt parentNode.children index id}
  | .setText id value => do
    let node ← (match findNode s id with | none => .error .missingTarget | some n => .ok n)
    match node.props with
    | .text _ => return replaceNode s {node with props := .text value}
    | _ => throw .wrongKind
  | .setElement id props policy => do
    let node ← (match findNode s id with | none => .error .missingTarget | some n => .ok n)
    match node.props with
    | .element prior =>
      if prior.content.mountKey != props.content.mountKey then throw .wrongKind
      if !validValueWrite props policy then throw .wrongKind
      return replaceNode s {node with props := .element props}
    | _ => throw .wrongKind
/-- No observable intermediate state escapes an error. -/
def checkedOp (s : HostTree) (op : Op) : Except HostErr HostTree :=
  if wellFormed s then
    match prepareOp s op with
    | .error err => .error err
    | .ok next => if wellFormed next then .ok next else .error .invalidGraph
  else .error (graphError s)

def prepareBatch : HostTree → List Op → Except HostErr HostTree
  | s, [] => if wellFormed s then .ok s else .error (graphError s)
  | s, op :: ops => do prepareBatch (← checkedOp s op) ops

structure Result where
  state : HostTree
  error : Option HostErr
  deriving Repr, DecidableEq

def finish (old : HostTree) : Except HostErr HostTree → Result
  | .error e => ⟨old, some e⟩
  | .ok next => ⟨next, none⟩
def applyOp (s : HostTree) (op : Op) : Result := finish s (checkedOp s op)
def applyBatch (s : HostTree) (ops : List Op) : Result := finish s (prepareBatch s ops)

theorem checkedOp_valid (s next : HostTree) (op : Op)
    (h : checkedOp s op = .ok next) : wellFormed next = true := by
  unfold checkedOp at h
  split at h
  · cases hp : prepareOp s op with
    | error err => simp [hp] at h
    | ok candidate =>
      simp only [hp] at h
      split at h <;> simp_all
  · simp at h

theorem prepareBatch_valid (s next : HostTree) (ops : List Op)
    (h : prepareBatch s ops = .ok next) : wellFormed next = true := by
  induction ops generalizing s with
  | nil => simp only [prepareBatch] at h; split at h <;> simp_all
  | cons op ops ih =>
    simp only [prepareBatch, bind, Except.bind] at h
    cases hc : checkedOp s op <;> simp [hc] at h
    exact ih _ h

theorem finish_error_atomic (s : HostTree) (r : Except HostErr HostTree)
    (h : (finish s r).error ≠ none) : (finish s r).state = s := by
  cases r <;> simp_all [finish]

theorem batch_error_atomic (s : HostTree) (ops : List Op)
    (h : (applyBatch s ops).error ≠ none) : (applyBatch s ops).state = s :=
  finish_error_atomic s _ h

theorem batch_success_valid (s : HostTree) (ops : List Op)
    (h : (applyBatch s ops).error = none) : wellFormed (applyBatch s ops).state = true := by
  unfold applyBatch at *
  cases hp : prepareBatch s ops with
  | error e => simp [hp, finish] at h
  | ok next => simpa [hp, finish] using prepareBatch_valid s next ops hp

end Lakeport.Host
